import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/money.dart';
import '../utils/ride_filters.dart';
import '../utils/ride_price.dart';
import '../utils/ride_status.dart';
import '../widgets/motion.dart';
import '../widgets/network_image_widget.dart';
import '../widgets/on_road_pill.dart';
import '../widgets/ride_cover.dart';
import '../widgets/ride_row.dart';
import '../widgets/test_ride_mark.dart';
import 'destination_detail_screen.dart';
import 'ride_details_screen.dart';
import '../services/rides_changed.dart';
import '../services/usage_data.dart';

/// Which results the search is showing.
enum _Tab { all, from, to, places }

/// Search across rides and places.
///
/// A search for "Goa" means three different things: rides going there, rides
/// leaving from there, and the place itself. The old results were one flat
/// list that mixed them. Here the closest ride is lifted out as the best
/// match, the rest are grouped by what the word matched, and tabs narrow to
/// one meaning. The matched letters are marked wherever they appear.
class RideSearchScreen extends StatefulWidget {
  const RideSearchScreen({
    super.key,
    required this.rides,
    this.places = const [],
    this.distances = const {},
    this.city,
    this.myId,
  });

  final List<dynamic> rides;

  /// Places to search by name. Each has `name`, and may have `id`, `tag` and
  /// `image`.
  final List<Map<String, String>> places;

  /// Kilometres to each ride's start, by ride id, when they are known.
  final Map<String, double> distances;

  /// The rider's own city, so a ride starting there reads as nearby.
  final String? city;
  final String? myId;

  @override
  State<RideSearchScreen> createState() => _RideSearchScreenState();
}

class _RideSearchScreenState extends State<RideSearchScreen> {
  @override
  void initState() {
    super.initState();
    UsageData.instance.screen(UsageScreen.rideSearch);
    ridesChanged.addListener(_onRidesChanged);
  }

  /// The rides came from the home screen when the search opened. One that
  /// was deleted since (from its own page, opened from here) leaves the
  /// results, rather than sit there and open a page for a ride that is gone.
  List<dynamic> get _rides => [
        for (final ride in widget.rides)
          if (!(ride is Map && rideIsGone(ride['id']))) ride,
      ];

  void _onRidesChanged() {
    if (mounted) setState(() {});
  }

  final _field = TextEditingController();
  final _focus = FocusNode();
  String _query = '';
  _Tab _tab = _Tab.all;

  @override
  void dispose() {
    ridesChanged.removeListener(_onRidesChanged);
    _field.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _search(String text) {
    _field.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    setState(() => _query = text);
  }

  /// Opens a ride's page, grown out of the card that was tapped ([from]).
  void _openRide(Object ride,
      {required BuildContext from, String? heroTag, double radius = AppRadius.sheet}) {
    _focus.unfocus();
    final map = ride as Map;
    Navigator.push(
      context,
      openCardRoute(
        RideDetailsScreen(rideId: '${map['id']}', heroTag: heroTag, preview: map),
        from: from,
        radius: radius,
      ),
    );
  }

  void _openPlace(Map<String, String> place) {
    _focus.unfocus();
    final id = place['id'] ?? '';
    Navigator.push(
      context,
      fadeThroughRoute(DestinationDetailScreen(
        destinationId: id.isEmpty ? null : id,
        name: place['name'] ?? '',
        imageUrl: place['image'] ?? '',
      )),
    );
  }

  String? _whereOf(Object ride, {required bool short}) => rideWhere(
        ride,
        km: widget.distances['${(ride as Map)['id']}'],
        city: widget.city,
        short: short,
      );

  List<Map<String, String>> _placesFor(String query) {
    final wanted = foldText(query);
    if (wanted.isEmpty) return const [];
    final seen = <String>{};
    return [
      for (final place in widget.places)
        if (foldText(place['name'] ?? '').contains(wanted) && seen.add(foldText(place['name'] ?? '')))
          place,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final hits = searchRides(_rides, _query);
    final places = _placesFor(_query);
    final searching = _query.trim().isNotEmpty;

    return Scaffold(
      backgroundColor: c.surfaceSunken,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _bar(c),
            if (searching) _tabs(c, hits, places),
            Expanded(
              child: StateSwitcher(
                child: !searching
                    ? _ideas(c)
                    : (hits.isEmpty && places.isEmpty)
                        ? _nothing(c)
                        : _results(c, hits, places),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ─── The field ──────────────────────────────────────────────────────────────

  Widget _bar(FlettraColors c) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.xxs, AppSpacing.xs, AppSpacing.md, AppSpacing.xs),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Back',
            icon: Icon(Icons.arrow_back_rounded, color: c.ink),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          Expanded(
            child: TextField(
              controller: _field,
              focusNode: _focus,
              autofocus: true,
              textInputAction: TextInputAction.search,
              textCapitalization: TextCapitalization.words,
              onChanged: (text) => setState(() => _query = text),
              style: AppTypography.body.copyWith(color: c.ink),
              cursorColor: c.brand,
              decoration: InputDecoration(
                hintText: 'A city, a place or a ride',
                hintStyle: AppTypography.body.copyWith(color: c.ink3),
                filled: true,
                fillColor: c.surfaceRaised,
                isDense: true,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm + 2),
                prefixIcon: Icon(Icons.search_rounded, color: c.ink2, size: 22),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear',
                        icon: Icon(Icons.close_rounded, color: c.ink2, size: 20),
                        onPressed: () => _search(''),
                      ),
                border: OutlineInputBorder(
                    borderRadius: AppRadius.panelR, borderSide: BorderSide(color: c.rule)),
                enabledBorder: OutlineInputBorder(
                    borderRadius: AppRadius.panelR, borderSide: BorderSide(color: c.rule)),
                focusedBorder: OutlineInputBorder(
                    borderRadius: AppRadius.panelR, borderSide: BorderSide(color: c.brand, width: 1.5)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ─── Tabs ───────────────────────────────────────────────────────────────────

  Widget _tabs(FlettraColors c, List<RideHit> hits, List<Map<String, String>> places) {
    final counts = {
      _Tab.all: hits.length + places.length,
      _Tab.from: hits.where((hit) => hit.inFrom).length,
      _Tab.to: hits.where((hit) => hit.inTo).length,
      _Tab.places: places.length,
    };
    const labels = {
      _Tab.all: 'All',
      _Tab.from: 'Leaving from',
      _Tab.to: 'Going to',
      _Tab.places: 'Places',
    };

    return SizedBox(
      height: AppTouch.iosMin,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        children: [
          for (final tab in _Tab.values) ...[
            _tabChip(c, tab, labels[tab]!, counts[tab]!),
            const SizedBox(width: AppSpacing.xs),
          ],
        ],
      ),
    );
  }

  Widget _tabChip(FlettraColors c, _Tab tab, String label, int count) {
    final selected = _tab == tab;
    return Semantics(
      button: true,
      selected: selected,
      label: '$label, $count',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() => _tab = tab);
        },
        child: Center(
          child: ExcludeSemantics(
            child: AnimatedContainer(
              duration: AppDuration.base,
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md - 2),
              decoration: BoxDecoration(
                color: selected ? c.solid : c.surfaceRaised,
                borderRadius: AppRadius.pillR,
                border: Border.all(color: selected ? c.solid : c.rule),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(label,
                      style: AppTypography.callout.copyWith(
                          color: selected ? c.onSolid : c.ink2, fontWeight: FontWeight.w600)),
                  const SizedBox(width: AppSpacing.xxs + 2),
                  Text('$count',
                      style: AppTypography.callout.copyWith(
                          color: (selected ? c.onSolid : c.ink3)
                              .withValues(alpha: selected ? 0.65 : 1))),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ─── Results ────────────────────────────────────────────────────────────────

  Widget _results(FlettraColors c, List<RideHit> hits, List<Map<String, String>> places) {
    final children = <Widget>[];

    void section(String title, int count) => children.add(_SectionTitle(title, count));
    void rides(Iterable<RideHit> list) {
      var i = 0;
      for (final hit in list) {
        children.add(Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.xs),
          child: FadeSlideIn(
            index: (i++).clamp(0, 8),
            child: Builder(builder: (card) {
              final tag = rideCoverHeroTag((hit.ride as Map)['id'], 'search-row');
              return RideRow(
                ride: hit.ride as Map,
                query: _query,
                distance: _whereOf(hit.ride, short: true),
                mine: rideIsHostedBy(hit.ride, widget.myId),
                heroTag: tag,
                onTap: () => _openRide(hit.ride, from: card, heroTag: tag),
              );
            }),
          ),
        ));
      }
    }

    void placeRows() {
      for (final place in places) {
        children.add(Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.xs),
          child: _PlaceRow(place: place, query: _query, onTap: () => _openPlace(place)),
        ));
      }
    }

    switch (_tab) {
      case _Tab.all:
        if (hits.isNotEmpty) {
          final best = hits.first;
          children.add(FadeSlideIn(
            child: Builder(
              builder: (card) => _BestMatch(
                hit: best,
                query: _query,
                distance: _whereOf(best.ride, short: false),
                onTap: () => _openRide(best.ride,
                    from: card, radius: AppRadius.feature),
              ),
            ),
          ));

          final rest = hits.skip(1).toList();
          final from = rest.where((hit) => hit.inFrom).toList();
          final to = rest.where((hit) => hit.inTo && !hit.inFrom).toList();
          final named = rest.where((hit) => !hit.inFrom && !hit.inTo).toList();

          if (from.isNotEmpty) {
            section(_placeTitle('Leaving from', from, 'origin'), from.length);
            rides(from);
          }
          if (to.isNotEmpty) {
            section(_placeTitle('Going to', to, 'destination'), to.length);
            rides(to);
          }
          if (named.isNotEmpty) {
            section('Named “${_query.trim()}”', named.length);
            rides(named);
          }
        }
        if (places.isNotEmpty) {
          section('Places', places.length);
          placeRows();
        }
      case _Tab.from:
        rides(hits.where((hit) => hit.inFrom));
      case _Tab.to:
        rides(hits.where((hit) => hit.inTo));
      case _Tab.places:
        placeRows();
    }

    if (children.isEmpty) return _nothingInTab(c);

    return ListView(
      key: ValueKey(_tab),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md,
          MediaQuery.paddingOf(context).bottom + AppSpacing.xl),
      children: children,
    );
  }

  /// "Leaving from Goa" when every ride in the group names the same place,
  /// else the words the rider typed.
  String _placeTitle(String lead, List<RideHit> hits, String key) {
    final place = sharedPlace([for (final hit in hits) '${(hit.ride as Map)[key] ?? ''}']);
    return '$lead ${place ?? '“${_query.trim()}”'}';
  }

  // ─── Before a search, and after one that found nothing ──────────────────────

  /// Before anything is typed: the places rides are actually going to and
  /// leaving from, most rides first, as one-tap searches.
  Widget _ideas(FlettraColors c) {
    List<MapEntry<String, int>> top(String key) {
      final counts = <String, int>{};
      for (final ride in _rides) {
        if (ride is! Map || rideIsOver(ride)) continue;
        final city = cityOf('${ride[key] ?? ''}');
        if (city.isNotEmpty) counts[city] = (counts[city] ?? 0) + 1;
      }
      final list = counts.entries.toList()
        ..sort((a, b) => b.value != a.value ? b.value - a.value : a.key.compareTo(b.key));
      return list.take(6).toList();
    }

    final going = top('destination');
    final leaving = top('origin');

    Widget chips(List<MapEntry<String, int>> entries, IconData icon) => Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: [
            for (final entry in entries)
              Semantics(
                button: true,
                label: '${entry.key}, ${entry.value} ${entry.value == 1 ? 'ride' : 'rides'}',
                child: Pressable(
                  onTap: () => _search(entry.key),
                  child: ExcludeSemantics(
                    child: Container(
                      constraints: const BoxConstraints(minHeight: AppTouch.iosMin),
                      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                      decoration: BoxDecoration(
                        color: c.surfaceRaised,
                        borderRadius: AppRadius.pillR,
                        border: Border.all(color: c.rule),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(icon, size: 16, color: c.brand),
                          const SizedBox(width: AppSpacing.xxs + 2),
                          Text(entry.key,
                              style: AppTypography.callout
                                  .copyWith(color: c.ink, fontWeight: FontWeight.w600)),
                          const SizedBox(width: AppSpacing.xxs + 2),
                          Text('${entry.value}',
                              style: AppTypography.callout.copyWith(color: c.ink3)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );

    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.md, AppSpacing.md, AppSpacing.xl),
      children: [
        if (going.isEmpty && leaving.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xxl),
            child: Text('Type a city, a place or the name of a ride.',
                textAlign: TextAlign.center,
                style: AppTypography.callout.copyWith(color: c.ink3)),
          ),
        if (going.isNotEmpty) ...[
          Text('Where riders are going', style: AppTypography.heading.copyWith(color: c.ink)),
          const SizedBox(height: AppSpacing.sm),
          chips(going, Icons.flag_rounded),
          const SizedBox(height: AppSpacing.xl),
        ],
        if (leaving.isNotEmpty) ...[
          Text('Leaving from', style: AppTypography.heading.copyWith(color: c.ink)),
          const SizedBox(height: AppSpacing.sm),
          chips(leaving, Icons.trip_origin_rounded),
        ],
      ],
    );
  }

  Widget _nothing(FlettraColors c) {
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(AppSpacing.xl, AppSpacing.xxxl, AppSpacing.xl, AppSpacing.xl),
      children: [
        Center(
          child: Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(color: c.brandWash, shape: BoxShape.circle),
            child: Icon(Icons.search_off_rounded, color: c.brand, size: 32),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text('Nothing for “${_query.trim()}”',
            textAlign: TextAlign.center, style: AppTypography.heading.copyWith(color: c.ink)),
        const SizedBox(height: AppSpacing.xxs),
        Text('Check the spelling, or try the nearest big city.',
            textAlign: TextAlign.center, style: AppTypography.callout.copyWith(color: c.ink3)),
      ],
    );
  }

  Widget _nothingInTab(FlettraColors c) {
    return ListView(
      key: ValueKey('empty-$_tab'),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(AppSpacing.xl, AppSpacing.xxxl, AppSpacing.xl, AppSpacing.xl),
      children: [
        Text('Nothing under this tab',
            textAlign: TextAlign.center, style: AppTypography.heading.copyWith(color: c.ink)),
        const SizedBox(height: AppSpacing.xs),
        Center(
          child: TextButton(
            onPressed: () => setState(() => _tab = _Tab.all),
            child: const Text('Show all results'),
          ),
        ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title, this.count);

  final String title;
  final int count;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.xxs, AppSpacing.lg, AppSpacing.xxs, AppSpacing.sm),
      child: Row(
        children: [
          Flexible(
            child: Text(title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.heading.copyWith(color: c.ink)),
          ),
          const SizedBox(width: AppSpacing.xs - 2),
          Text('$count', style: AppTypography.heading.copyWith(color: c.ink3)),
        ],
      ),
    );
  }
}

/// The closest ride, given the room a first answer deserves: a dark card with
/// its cover, why it matched, and everything needed to decide on it.
class _BestMatch extends StatelessWidget {
  const _BestMatch({required this.hit, required this.query, required this.onTap, this.distance});

  final RideHit hit;
  final String query;
  final String? distance;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final ride = hit.ride as Map;
    final title = rideTitle(ride);
    final origin = '${ride['origin'] ?? ''}'.trim();
    final dest = '${ride['destination'] ?? ''}'.trim();
    final date = rideDeparture(ride);
    final days = rideLengthDays(ride);
    final seats = rideSeatsOpen(ride);
    final onRoad = rideIsOnRoad(ride);
    final price = ridePrice(ride);
    final quiet = c.onStrong.withValues(alpha: 0.68);
    // On the dark card the marker is the full lime with dark letters on it.
    final mark = c.highlight;

    final why = switch (hit.field) {
      RideField.to => 'Going to',
      RideField.from => 'Leaving from',
      RideField.name => 'By name',
    };

    final facts = [
      if (date != null) DateFormat('EEE d MMM').format(date),
      if (days > 1) '$days days' else '1 day',
      rideModeLabel(ride),
      if (!onRoad && !rideIsOver(ride)) seats > 0 ? '$seats ${seats == 1 ? 'seat' : 'seats'} open' : 'Full',
    ].join(' · ');

    TextSpan marked(String text, TextStyle style) => TextSpan(children: [
          for (final part in highlightParts(text, query))
            TextSpan(
              text: part.text,
              style: part.hit
                  ? style.copyWith(
                      backgroundColor: mark, color: c.onHighlight, fontWeight: FontWeight.w700)
                  : style,
            ),
        ]);

    return Semantics(
      button: true,
      label: 'Best match, $title, ${rideIsTest(ride) ? 'Test ride, ' : ''}${rideRoute(ride)}, $facts',
      child: Pressable(
        onTap: onTap,
        scale: 0.98,
        child: ExcludeSemantics(
          child: Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(color: c.strong, borderRadius: AppRadius.featureR),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.xs + 2, vertical: AppSpacing.xxs),
                      decoration: BoxDecoration(color: c.highlight, borderRadius: AppRadius.pillR),
                      child: Text('Best match · $why',
                          style: AppTypography.caption
                              .copyWith(color: c.onHighlight, fontWeight: FontWeight.w700)),
                    ),
                    const Spacer(),
                    if (onRoad)
                      OnRoadPill(text: rideOnRoadLabel(ride))
                    else if (distance != null)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.near_me_rounded, size: 14, color: quiet),
                          const SizedBox(width: AppSpacing.xxs),
                          Text(distance!,
                              style: AppTypography.footnote.copyWith(color: quiet)),
                        ],
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          WithTestMark(
                            ride: ride,
                            onDark: true,
                            child: Text.rich(
                              marked(title, AppTypography.title.copyWith(color: c.onStrong)),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (origin.isNotEmpty && dest.isNotEmpty) ...[
                            const SizedBox(height: AppSpacing.xs),
                            _stop(Icons.trip_origin_rounded, origin, marked, quiet, c),
                            Padding(
                              padding: const EdgeInsets.only(left: 6),
                              child: SizedBox(
                                height: 10,
                                child: VerticalDivider(width: 2, thickness: 1.5, color: quiet),
                              ),
                            ),
                            _stop(Icons.flag_rounded, dest, marked, quiet, c),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    ClipRRect(
                      borderRadius: AppRadius.cardR,
                      child: RideCover(ride: ride, width: 84, height: 84),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                Divider(height: 1, thickness: 1, color: c.onStrong.withValues(alpha: 0.16)),
                const SizedBox(height: AppSpacing.sm),
                Row(
                  children: [
                    Expanded(
                      child: Text(facts,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.footnote.copyWith(color: quiet)),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Text.rich(
                      TextSpan(children: [
                        TextSpan(
                          text: price > 0 ? '₹${formatRupees(ride['pricePerSeat'])}' : 'TBD',
                          style: AppTypography.bodyStrong
                              .copyWith(color: c.onStrong, fontWeight: FontWeight.w700),
                        ),
                        TextSpan(
                          text: '  ${ridePriceType(ride).tag}',
                          style: AppTypography.footnote.copyWith(color: quiet),
                        ),
                      ]),
                      maxLines: 1,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _stop(
    IconData icon,
    String place,
    TextSpan Function(String, TextStyle) marked,
    Color quiet,
    FlettraColors c,
  ) {
    return Row(
      children: [
        Icon(icon, size: 14, color: quiet),
        const SizedBox(width: AppSpacing.xs),
        Expanded(
          child: Text.rich(
            marked(place, AppTypography.callout.copyWith(color: c.onStrong)),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

class _PlaceRow extends StatelessWidget {
  const _PlaceRow({required this.place, required this.query, required this.onTap});

  final Map<String, String> place;
  final String query;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final name = place['name'] ?? '';
    final tag = place['tag'] ?? '';
    final fallback = ColoredBox(
      color: c.brandWash,
      child: Center(
        child: Icon(Icons.landscape_rounded, size: 24, color: c.brand.withValues(alpha: 0.5)),
      ),
    );

    return Semantics(
      button: true,
      label: [name, if (tag.isNotEmpty) tag, 'place'].join(', '),
      child: Pressable(
        onTap: onTap,
        scale: 0.98,
        child: ExcludeSemantics(
          child: Container(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.xs + 1, AppSpacing.xs + 1, AppSpacing.sm, AppSpacing.xs + 1),
            decoration: BoxDecoration(color: c.surfaceRaised, borderRadius: AppRadius.panelR),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: AppRadius.cardR,
                  child: SizedBox(
                    width: 58,
                    height: 58,
                    child: (place['image'] ?? '').isEmpty
                        ? fallback
                        : SafeNetworkImage(
                            url: place['image']!, width: 58, height: 58, errorWidget: fallback),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      MatchText(name,
                          query: query, style: AppTypography.bodyStrong.copyWith(color: c.ink)),
                      if (tag.isNotEmpty)
                        Text(tag,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.callout.copyWith(color: c.ink2)),
                      Text('Rides, photos and what riders say',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.footnote.copyWith(color: c.ink3)),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: c.ink3),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
