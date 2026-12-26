import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../services/api_service.dart';
import '../services/rides_changed.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/deep_links.dart';
import '../utils/destination_page.dart';
import '../utils/share_sheet.dart';
import '../utils/snackbar_helper.dart';
import '../widgets/motion.dart';
import '../widgets/network_image_widget.dart';
import '../widgets/skeleton.dart';
import 'create_ride_screen.dart';
import 'post_detail_screen.dart';
import 'ride_details_screen.dart';

/// A destination's page: what makes it worth the ride, how to get there, what
/// to know first, the rides going and what riders posted from it.
///
/// Opened by [destinationId] for a place the admin has listed, or by [name]
/// alone for any other place, which still gets its rides and photos.
/// [name] and [imageUrl] are what the tapped tile already showed, so the top
/// of the page is drawn before the server answers.
class DestinationDetailScreen extends StatefulWidget {
  const DestinationDetailScreen({
    super.key,
    this.destinationId,
    this.name = '',
    this.imageUrl = '',
    this.client,
  }) : assert(destinationId != null || name != '');

  final String? destinationId;
  final String name;
  final String imageUrl;

  /// The connection to ask through. Tests pass their own.
  final Dio? client;

  @override
  State<DestinationDetailScreen> createState() =>
      _DestinationDetailScreenState();
}

class _DestinationDetailScreenState extends State<DestinationDetailScreen> {
  static const double _heroHeight = 320;
  static const int _photosShown = 6;

  final _ridesKey = GlobalKey();
  final _scroll = ScrollController();
  DestinationPageData? _page;
  bool _loading = true;
  bool _failed = false;

  /// True once the cover has scrolled away: the compact bar then takes over
  /// Back and Share, and keeps the page text out from under the status bar.
  bool _barShown = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    ridesChanged.addListener(_onRidesChanged);
    _load();
  }

  /// A ride changed somewhere else: refresh "Rides going here", quietly.
  void _onRidesChanged() {
    if (mounted) _load(quiet: true);
  }

  @override
  void dispose() {
    ridesChanged.removeListener(_onRidesChanged);
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    final cleared =
        _heroHeight - MediaQuery.paddingOf(context).top - _TopBar.height;
    final shown = _scroll.offset > cleared;
    if (shown != _barShown) setState(() => _barShown = shown);
  }

  /// [quiet] refreshes a page that is already showing: no loading state, and
  /// a failure leaves what is on screen alone.
  Future<void> _load({bool quiet = false}) async {
    if (!quiet) {
      setState(() {
        _loading = true;
        _failed = false;
      });
    }
    try {
      final dio = widget.client ?? ApiService().client;
      final id = widget.destinationId;
      final res = id != null && id.isNotEmpty
          ? await dio.get('/destinations/$id/page')
          : await dio.get('/destinations/page',
              queryParameters: {'name': widget.name});
      final page = DestinationPageData.from(
        res.data,
        fallbackName: widget.name,
        fallbackImage: widget.imageUrl,
      );
      if (!mounted) return;
      if (quiet && page == null) return;
      setState(() {
        _page = page;
        _failed = page == null;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || quiet) return;
      setState(() {
        _failed = true;
        _loading = false;
      });
    }
  }

  String get _name => _page?.name ?? widget.name;

  Future<void> _share(BuildContext buttonContext) async {
    final tagline = _page?.tagline ?? '';
    final text = [
      '$_name on Flettra${tagline.isEmpty ? '' : ': $tagline'}',
      'Find a ride there or host your own: ${placeShareUrl(_name)}',
    ].join('\n');
    final origin = shareOriginOf(buttonContext);
    try {
      await Share.share(text, sharePositionOrigin: origin);
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) showSuccess(context, 'Copied');
    }
  }

  Future<void> _planRide() async {
    await Navigator.push(
      context,
      slideUpRoute(CreateRideScreen(initialDestination: _name)),
    );
    // A ride just hosted from here belongs under "Rides going here".
    if (mounted) _load(quiet: true);
  }

  void _showRides() {
    final target = _ridesKey.currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      duration: AppDuration.slow,
      curve: Curves.easeOutCubic,
      alignment: 0.1,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final page = _page;
    return Scaffold(
      backgroundColor: c.surface,
      body: Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                ListView(
                  controller: _scroll,
                  padding: EdgeInsets.zero,
                  children: [
                    _Hero(
                      height: _heroHeight,
                      name: _name,
                      whereLine: page?.whereLine ?? '',
                      season: page?.seasonLabel,
                      imageUrl: page?.imageUrl ?? widget.imageUrl,
                      onBack: () => Navigator.maybePop(context),
                      onShare: _share,
                    ),
                    StateSwitcher(
                      child: _loading
                          ? const _Loading(key: ValueKey('loading'))
                          : (_failed || page == null)
                              ? _Failed(
                                  key: const ValueKey('failed'), onRetry: _load)
                              : _body(page),
                    ),
                  ],
                ),
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: _TopBar(
                    shown: _barShown,
                    name: _name,
                    onBack: () => Navigator.maybePop(context),
                    onShare: _share,
                  ),
                ),
              ],
            ),
          ),
          if (page != null && !_failed)
            _BottomBar(
              ridesLabel: page.ridesCount > 0 ? page.ridesGoingLabel : null,
              onRides: _showRides,
              onPlan: _planRide,
            ),
        ],
      ),
    );
  }

  Widget _body(DestinationPageData page) {
    final c = context.c;
    final facts = page.facts;
    var order = 0;
    Widget section(Widget child) =>
        FadeSlideIn(index: (order++).clamp(0, 8), child: child);

    return Column(
      key: const ValueKey('page'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (facts.isNotEmpty)
          section(Padding(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.md, AppSpacing.md, AppSpacing.md, 0),
            child: _Facts(facts: facts),
          )),
        if (page.tagline.isNotEmpty || page.description.isNotEmpty)
          section(Padding(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.md, AppSpacing.md, AppSpacing.md, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (page.tagline.isNotEmpty)
                  Text(page.tagline,
                      style: AppTypography.heading.copyWith(color: c.ink)),
                if (page.tagline.isNotEmpty && page.description.isNotEmpty)
                  const SizedBox(height: AppSpacing.xs),
                if (page.description.isNotEmpty)
                  Text(page.description,
                      style: AppTypography.body
                          .copyWith(color: c.ink2, height: 1.5)),
              ],
            ),
          )),
        if (!page.hasGuide)
          section(Padding(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.md, AppSpacing.md, AppSpacing.md, 0),
            child: Text(
              'No guide for ${page.name} yet. Here is what riders are doing there.',
              style: AppTypography.callout.copyWith(color: c.ink2),
            ),
          )),
        if (page.highlights.isNotEmpty) ...[
          section(const _SectionTitle("Don't miss")),
          section(_Highlights(highlights: page.highlights)),
        ],
        if (page.routes.isNotEmpty) ...[
          section(const _SectionTitle('Getting there')),
          section(_Routes(routes: page.routes)),
        ],
        if (page.notes.isNotEmpty) ...[
          section(const _SectionTitle('Good to know')),
          section(_Notes(notes: page.notes)),
        ],
        section(_SectionTitle('Rides going here', key: _ridesKey)),
        section(_Rides(
          rides: page.rides,
          more: page.ridesCount - page.rides.length,
          onOpen: (ride, row) => Navigator.push(
              context,
              openCardRoute(RideDetailsScreen(rideId: ride.id),
                  from: row, radius: AppRadius.card)),
        )),
        if (page.photos.isNotEmpty) ...[
          section(const _SectionTitle('From riders')),
          section(_Photos(
            photos: page.photos.take(_photosShown).toList(),
            more: page.photosCount - _photosShown,
            onOpen: (photo) => Navigator.push(context,
                fadeThroughRoute(PostDetailScreen(postId: photo.postId))),
          )),
        ],
        const SizedBox(height: AppSpacing.xl),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Cover
// ─────────────────────────────────────────────────────────────────────────────

class _Hero extends StatelessWidget {
  const _Hero({
    required this.height,
    required this.name,
    required this.whereLine,
    required this.season,
    required this.imageUrl,
    required this.onBack,
    required this.onShare,
  });

  final double height;
  final String name;
  final String whereLine;
  final String? season;
  final String imageUrl;
  final VoidCallback onBack;
  final void Function(BuildContext buttonContext) onShare;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final top = MediaQuery.paddingOf(context).top;
    return SizedBox(
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          SafeNetworkImage(
            url: ApiService.getFullImageUrl(imageUrl),
            height: height,
            errorWidget: ColoredBox(
              color: c.brand,
              child: Icon(Icons.landscape_rounded,
                  size: 72, color: c.onBrand.withValues(alpha: 0.25)),
            ),
          ),
          // Keeps the name readable over any photo.
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0, 0.35, 1],
                colors: [
                  c.photoChip.withValues(alpha: 0.35),
                  c.photoChip.withValues(alpha: 0),
                  c.photoChip.withValues(alpha: 0.82),
                ],
              ),
            ),
          ),
          Positioned(
            top: top + AppSpacing.xs,
            left: AppSpacing.md,
            child: _RoundButton(
              icon: Icons.arrow_back_ios_new_rounded,
              label: 'Back',
              onTap: (_) => onBack(),
            ),
          ),
          Positioned(
            top: top + AppSpacing.xs,
            right: AppSpacing.md,
            child: _RoundButton(
              icon: Icons.ios_share_rounded,
              label: 'Share $name',
              onTap: onShare,
            ),
          ),
          Positioned(
            left: AppSpacing.md,
            right: AppSpacing.md,
            bottom: AppSpacing.md,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (season != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm, vertical: AppSpacing.xxs),
                    decoration: BoxDecoration(
                      color: c.highlight,
                      borderRadius: AppRadius.pillR,
                    ),
                    child: Text(season!,
                        style: AppTypography.footnote.copyWith(
                            color: c.onHighlight, fontWeight: FontWeight.w600)),
                  ),
                const SizedBox(height: AppSpacing.xs),
                Semantics(
                  header: true,
                  child: Text(name,
                      style: AppTypography.hero.copyWith(color: c.onPhotoChip)),
                ),
                if (whereLine.isNotEmpty)
                  Text(whereLine,
                      style: AppTypography.callout
                          .copyWith(color: c.onPhotoChip.withValues(alpha: 0.86))),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Back, the place's name and Share, shown once the cover has scrolled away.
class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.shown,
    required this.name,
    required this.onBack,
    required this.onShare,
  });

  static const double height = 56;

  final bool shown;
  final String name;
  final VoidCallback onBack;
  final void Function(BuildContext buttonContext) onShare;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final top = MediaQuery.paddingOf(context).top;
    return IgnorePointer(
      ignoring: !shown,
      child: ExcludeSemantics(
        excluding: !shown,
        child: AnimatedOpacity(
          opacity: shown ? 1 : 0,
          duration: AppDuration.fast,
          child: Container(
            height: top + height,
            padding: EdgeInsets.only(
                top: top, left: AppSpacing.xxs, right: AppSpacing.xxs),
            decoration: BoxDecoration(
              color: c.surface,
              border: Border(bottom: BorderSide(color: c.rule)),
            ),
            child: Row(
              children: [
                IconButton(
                  onPressed: onBack,
                  tooltip: 'Back',
                  icon: Icon(Icons.arrow_back_ios_new_rounded,
                      size: 20, color: c.ink),
                ),
                Expanded(
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: AppTypography.heading.copyWith(color: c.ink),
                  ),
                ),
                Builder(
                  builder: (buttonContext) => IconButton(
                    onPressed: () => onShare(buttonContext),
                    tooltip: 'Share $name',
                    icon: Icon(Icons.ios_share_rounded, size: 20, color: c.ink),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton(
      {required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final void Function(BuildContext buttonContext) onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      label: label,
      child: Pressable(
        onTap: () => onTap(context),
        child: Container(
          width: AppTouch.min,
          height: AppTouch.min,
          decoration:
              BoxDecoration(color: c.surfaceRaised, shape: BoxShape.circle),
          child: ExcludeSemantics(child: Icon(icon, size: 20, color: c.ink)),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// States
// ─────────────────────────────────────────────────────────────────────────────

class _Loading extends StatelessWidget {
  const _Loading({super.key});

  @override
  Widget build(BuildContext context) {
    // The page's opening: a tagline, a paragraph, then a section of rows.
    return Semantics(
      label: 'Loading',
      child: const Padding(
        padding: EdgeInsets.fromLTRB(
            AppSpacing.md, AppSpacing.md, AppSpacing.md, AppSpacing.xl),
        child: SkeletonGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SkeletonLine(widthFactor: 0.6, height: 18),
              SizedBox(height: AppSpacing.sm),
              SkeletonLine(),
              SizedBox(height: AppSpacing.xs),
              SkeletonLine(),
              SizedBox(height: AppSpacing.xs),
              SkeletonLine(widthFactor: 0.7),
              SizedBox(height: AppSpacing.xl),
              SkeletonLine(widthFactor: 0.35, height: 16),
              SizedBox(height: AppSpacing.sm),
              SkeletonBox(height: 64, radius: AppRadius.card),
              SizedBox(height: AppSpacing.xs),
              SkeletonBox(height: 64, radius: AppRadius.card),
            ],
          ),
        ),
      ),
    );
  }
}

class _Failed extends StatelessWidget {
  const _Failed({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: Column(
        children: [
          Icon(Icons.cloud_off_rounded, size: 40, color: c.ink3),
          const SizedBox(height: AppSpacing.sm),
          Text("Couldn't load this place",
              style: AppTypography.heading.copyWith(color: c.ink)),
          const SizedBox(height: AppSpacing.xxs),
          Text('Check your connection and try again.',
              textAlign: TextAlign.center,
              style: AppTypography.callout.copyWith(color: c.ink2)),
          const SizedBox(height: AppSpacing.md),
          FilledButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Sections
// ─────────────────────────────────────────────────────────────────────────────

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.md, AppSpacing.xl, AppSpacing.md, AppSpacing.sm),
      child: Semantics(
        header: true,
        child: Text(title,
            style: AppTypography.title.copyWith(color: context.c.ink)),
      ),
    );
  }
}

class _Facts extends StatelessWidget {
  const _Facts({required this.facts});

  final List<(String, String)> facts;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        borderRadius: AppRadius.cardR,
        border: Border.all(color: c.rule),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < facts.length; i++) ...[
              if (i > 0)
                VerticalDivider(width: 1, thickness: 1, color: c.ruleSoft),
              Expanded(
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
                  child: MergeSemantics(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(facts[i].$1,
                            textAlign: TextAlign.center,
                            style:
                                AppTypography.footnote.copyWith(color: c.ink3)),
                        const SizedBox(height: 2),
                        Text(facts[i].$2,
                            textAlign: TextAlign.center,
                            style: AppTypography.callout.copyWith(
                                color: c.ink, fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Highlights extends StatelessWidget {
  const _Highlights({required this.highlights});

  final List<PlaceHighlight> highlights;

  static const double _width = 156;
  static const double _photo = 100;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final scale = MediaQuery.textScalerOf(context);
    // Photo, a one-line name and up to three lines of text, at the rider's text size.
    final height = _photo +
        AppSpacing.xs +
        scale.scale(13.5) * 1.4 +
        scale.scale(12) * 1.4 * 3 +
        AppSpacing.xxs;
    return SizedBox(
      height: height,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        itemCount: highlights.length,
        separatorBuilder: (_, __) => const SizedBox(width: AppSpacing.sm),
        itemBuilder: (context, i) {
          final item = highlights[i];
          return SizedBox(
            width: _width,
            child: MergeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: AppRadius.cardR,
                    child: SizedBox(
                      width: _width,
                      height: _photo,
                      child: item.imageUrl.isEmpty
                          ? _HighlightBlank(index: i)
                          : SafeNetworkImage(
                              url: ApiService.getFullImageUrl(item.imageUrl),
                              width: _width,
                              height: _photo,
                              errorWidget: _HighlightBlank(index: i),
                            ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.callout
                          .copyWith(color: c.ink, fontWeight: FontWeight.w600)),
                  if (item.text.isNotEmpty)
                    Text(item.text,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.footnote.copyWith(color: c.ink2)),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Stands in for a highlight with no photo: its number on a wash.
class _HighlightBlank extends StatelessWidget {
  const _HighlightBlank({required this.index});

  final int index;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return ColoredBox(
      color: c.brandWash,
      child: Center(
        child: ExcludeSemantics(
          child: Text('${index + 1}',
              style: AppTypography.hero
                  .copyWith(color: c.brand.withValues(alpha: 0.45))),
        ),
      ),
    );
  }
}

class _Routes extends StatelessWidget {
  const _Routes({required this.routes});

  final List<PlaceRoute> routes;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        borderRadius: AppRadius.cardR,
        border: Border.all(color: c.rule),
      ),
      child: Column(
        children: [
          for (var i = 0; i < routes.length; i++) ...[
            if (i > 0) Divider(height: 1, thickness: 1, color: c.ruleSoft),
            Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm, vertical: AppSpacing.sm),
              child: MergeSemantics(
                child: Row(
                  children: [
                    ExcludeSemantics(
                        child: Icon(Icons.route_rounded,
                            size: 20, color: c.brand)),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      flex: 3,
                      child: Text('From ${routes[i].from}',
                          style:
                              AppTypography.bodyStrong.copyWith(color: c.ink)),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    // Wraps under large text instead of pushing off the card.
                    Flexible(
                      flex: 2,
                      child: Text(routes[i].label,
                          textAlign: TextAlign.end,
                          style: AppTypography.callout.copyWith(color: c.ink2)),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Notes extends StatelessWidget {
  const _Notes({required this.notes});

  final List<PlaceNote> notes;

  static IconData _icon(String kind) => switch (kind) {
        'fuel' => Icons.local_gas_station_rounded,
        'weather' => Icons.cloud_rounded,
        'network' => Icons.signal_cellular_alt_rounded,
        'permit' => Icons.badge_rounded,
        'safety' => Icons.shield_rounded,
        _ => Icons.info_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration:
          BoxDecoration(color: c.warnWash, borderRadius: AppRadius.cardR),
      child: Column(
        children: [
          for (var i = 0; i < notes.length; i++)
            Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : AppSpacing.xs),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExcludeSemantics(
                      child:
                          Icon(_icon(notes[i].kind), size: 18, color: c.warn)),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(notes[i].text,
                        style: AppTypography.callout.copyWith(color: c.ink)),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Rides extends StatelessWidget {
  const _Rides({required this.rides, required this.more, required this.onOpen});

  final List<PlaceRide> rides;

  /// Rides going beyond the ones listed here.
  final int more;
  /// [row] is the tapped row's context: the ride page grows out of it.
  final void Function(PlaceRide ride, BuildContext row) onOpen;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    if (rides.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        child: Text('No rides going yet. Host the first one.',
            style: AppTypography.body.copyWith(color: c.ink2)),
      );
    }
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        borderRadius: AppRadius.cardR,
        border: Border.all(color: c.rule),
      ),
      child: Column(
        children: [
          for (var i = 0; i < rides.length; i++) ...[
            if (i > 0) Divider(height: 1, thickness: 1, color: c.ruleSoft),
            Semantics(
              button: true,
              child: Builder(builder: (row) => Pressable(
                onTap: () => onOpen(rides[i], row),
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  child: Row(
                    children: [
                      if (rides[i].day.isNotEmpty) ...[
                        Container(
                          constraints: const BoxConstraints(
                              minWidth: AppTouch.min, minHeight: AppTouch.min),
                          padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.xs,
                              vertical: AppSpacing.xxs),
                          decoration: BoxDecoration(
                              color: c.brandWash,
                              borderRadius: AppRadius.chipR),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(rides[i].day,
                                  style: AppTypography.bodyStrong
                                      .copyWith(color: c.ink, height: 1.1)),
                              Text(rides[i].month,
                                  style: AppTypography.caption
                                      .copyWith(color: c.brand, height: 1.1)),
                            ],
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(rides[i].title,
                                style: AppTypography.bodyStrong
                                    .copyWith(color: c.ink)),
                            Text(rides[i].detail,
                                style: AppTypography.footnote
                                    .copyWith(color: c.ink2)),
                          ],
                        ),
                      ),
                      ExcludeSemantics(
                          child: Icon(Icons.chevron_right_rounded,
                              size: 20, color: c.ink3)),
                    ],
                  ),
                ),
              )),
            ),
          ],
          if (more > 0) ...[
            Divider(height: 1, thickness: 1, color: c.ruleSoft),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.sm),
              child: Text(
                  'and $more more. Search the Rides tab to see them all.',
                  style: AppTypography.footnote.copyWith(color: c.ink2)),
            ),
          ],
        ],
      ),
    );
  }
}

class _Photos extends StatelessWidget {
  const _Photos(
      {required this.photos, required this.more, required this.onOpen});

  final List<PlacePhoto> photos;

  /// Photos beyond the ones in the grid; shown as "+N" on the last tile.
  final int more;
  final void Function(PlacePhoto photo) onOpen;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          crossAxisSpacing: AppSpacing.xs,
          mainAxisSpacing: AppSpacing.xs,
        ),
        itemCount: photos.length,
        itemBuilder: (context, i) {
          final last = i == photos.length - 1 && more > 0;
          return Semantics(
            button: true,
            label: last
                ? 'Photo from a rider, and $more more'
                : 'Photo from a rider',
            child: Pressable(
              onTap: () => onOpen(photos[i]),
              child: ClipRRect(
                borderRadius: AppRadius.chipR,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    SafeNetworkImage(
                      url: ApiService.getFullImageUrl(photos[i].imageUrl),
                      errorWidget: ColoredBox(color: c.surfaceSunken),
                    ),
                    if (last)
                      ColoredBox(
                        color: c.photoChip.withValues(alpha: 0.55),
                        child: Center(
                          child: ExcludeSemantics(
                            child: Text('+$more',
                                style: AppTypography.heading
                                    .copyWith(color: c.onPhotoChip)),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Bottom bar
// ─────────────────────────────────────────────────────────────────────────────

class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.ridesLabel,
    required this.onRides,
    required this.onPlan,
  });

  /// "3 rides going"; null when none are, and the button is left out.
  final String? ridesLabel;
  final VoidCallback onRides;
  final VoidCallback onPlan;

  /// Whether both buttons' labels fit on one line in [width].
  bool _fitsInARow(BuildContext context, double width) {
    final style =
        Theme.of(context).textTheme.labelLarge ?? AppTypography.bodyStrong;
    double measure(String label) {
      final painter = TextPainter(
        text: TextSpan(text: label, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      final w = painter.width;
      painter.dispose();
      // A stadium button pads its label by 24 on each side.
      return w + AppSpacing.xl * 2;
    }

    return measure(ridesLabel!) + AppSpacing.xs + measure('Plan a ride here') <=
        width;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        border: Border(top: BorderSide(color: c.rule)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.md, AppSpacing.sm, AppSpacing.md, AppSpacing.sm),
          child: LayoutBuilder(
            builder: (context, box) {
              final rides = ridesLabel == null
                  ? null
                  : OutlinedButton(
                      onPressed: onRides,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, AppTouch.min),
                        foregroundColor: c.ink,
                        side: BorderSide(color: c.rule),
                        shape: const StadiumBorder(),
                      ),
                      child: Text(ridesLabel!),
                    );
              final plan = FilledButton(
                onPressed: onPlan,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, AppTouch.min),
                  shape: const StadiumBorder(),
                ),
                child: const Text('Plan a ride here'),
              );
              if (rides == null) {
                return SizedBox(width: double.infinity, child: plan);
              }
              // Side by side when both labels fit at the rider's text size;
              // one above the other on a narrow phone or with large text.
              if (_fitsInARow(context, box.maxWidth)) {
                return Row(
                  children: [
                    rides,
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(child: plan),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [plan, const SizedBox(height: AppSpacing.xs), rides],
              );
            },
          ),
        ),
      ),
    );
  }
}
