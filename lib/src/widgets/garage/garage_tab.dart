import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../../screens/photo_viewer_screen.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../../utils/vehicle.dart';
import '../motion.dart';
import '../skeleton.dart';
import 'garage_source.dart';
import 'papers_section.dart';
import 'papers_source.dart';
import 'vehicle_card.dart';
import 'vehicle_editor_screen.dart';

/// The Garage tab of a profile: a rider's vehicles in two columns.
///
/// On your own profile ([GarageSource.editable]) it adds and edits; on
/// someone else's it only shows, and a photo opens full screen.
class GarageTab extends StatefulWidget {
  const GarageTab({
    super.key,
    required this.source,
    this.papers,
    this.inNestedScroll = true,
    this.storageKey = 'garage',
  });

  final GarageSource source;

  /// The rider's own papers, listed under the vehicles. Only the rider's own
  /// Garage passes it, on the Garage page and on the You page: papers are
  /// private, so another rider's profile never does.
  final PapersSource? papers;

  /// Inside a profile's NestedScrollView, the list keeps its first row clear
  /// of the pinned tabs. A test pumps the tab on its own and turns this off.
  final bool inNestedScroll;
  final String storageKey;

  @override
  State<GarageTab> createState() => GarageTabState();
}

class GarageTabState extends State<GarageTab> {
  List<Vehicle>? _vehicles;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    reload();
  }

  /// Loads the list again. What is on screen stays until the answer comes.
  Future<void> reload() async {
    if (_failed) setState(() => _failed = false);
    try {
      final list = await widget.source.list();
      if (mounted) setState(() => _vehicles = list);
    } on DioException catch (e) {
      if (!mounted) return;
      // A server that predates the Garage has no such route: an empty garage,
      // not an error.
      if (e.response?.statusCode == 404) {
        setState(() => _vehicles = const []);
      } else {
        setState(() => _failed = _vehicles == null);
      }
    } catch (_) {
      if (mounted) setState(() => _failed = _vehicles == null);
    }
  }

  Future<void> _openEditor([Vehicle? vehicle]) async {
    final changed = await Navigator.push<bool>(
      context,
      slideUpRoute<bool>(VehicleEditorScreen(
        source: widget.source,
        vehicle: vehicle,
        isFirst: vehicle == null && (_vehicles ?? const []).isEmpty,
      )),
    );
    if (changed == true && mounted) await reload();
  }

  void _openPhoto(String url) {
    Navigator.push(context, fadeThroughRoute(PhotoViewerScreen(urls: [url])));
  }

  VoidCallback? _tapFor(Vehicle v) {
    if (widget.source.editable) return () => _openEditor(v);
    final photo = v.photoUrl;
    return photo == null ? null : () => _openPhoto(photo);
  }

  @override
  Widget build(BuildContext context) {
    final vehicles = _vehicles;
    final Widget body;
    if (vehicles == null && !_failed) {
      body = _scroll(const ValueKey('garage-loading'), [
        const SliverPadding(
          padding: EdgeInsets.fromLTRB(
              AppSpacing.md, AppSpacing.md, AppSpacing.md, AppSpacing.xl),
          sliver: SliverToBoxAdapter(child: _GarageSkeleton()),
        ),
      ]);
    } else if (vehicles == null) {
      body = _scroll(const ValueKey('garage-failed'), [
        SliverToBoxAdapter(
          child: _Notice(
            icon: Icons.cloud_off_rounded,
            title: "Couldn't load the garage",
            line: 'Check your connection and try again.',
            action:
                TextButton(onPressed: reload, child: const Text('Try again')),
          ),
        ),
      ]);
    } else if (vehicles.isEmpty) {
      final mine = widget.source.editable;
      body = _scroll(const ValueKey('garage-empty'), [
        SliverToBoxAdapter(
          child: _Notice(
            icon: Icons.two_wheeler_rounded,
            title: mine ? 'No vehicles yet' : 'No vehicles added yet.',
            line: mine
                ? 'Add your bike or car so riders know what you ride.'
                : null,
            action: mine
                ? ElevatedButton(
                    onPressed: _openEditor, child: const Text('Add a vehicle'))
                : null,
          ),
        ),
        // The driving licence is the rider's own, bike or no bike.
        if (widget.papers case final PapersSource papers)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.md, 0, AppSpacing.md, AppSpacing.xl),
            sliver: SliverToBoxAdapter(
                child: PapersSection(source: papers, vehicles: const [])),
          ),
      ]);
    } else {
      body = _scroll(const ValueKey('garage-list'), [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.md, AppSpacing.xxs, AppSpacing.md, AppSpacing.xl),
          sliver: SliverList.list(children: [
            _header(vehicles.length),
            for (var row = 0; row * 2 < vehicles.length; row++)
              FadeSlideIn(
                index: row.clamp(0, 5),
                child: Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: _card(vehicles[row * 2])),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: row * 2 + 1 < vehicles.length
                              ? _card(vehicles[row * 2 + 1])
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            if (widget.papers case final PapersSource papers)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.sm),
                child: PapersSection(source: papers, vehicles: vehicles),
              ),
          ]),
        ),
      ]);
    }
    return StateSwitcher(child: body);
  }

  Widget _card(Vehicle v) => VehicleCard(
      key: ValueKey('vehicle-${v.id}'), vehicle: v, onTap: _tapFor(v));

  /// "Garage 3", and Add on your own profile until the limit is reached.
  Widget _header(int count) {
    final c = context.c;
    final canAdd = widget.source.editable && count < VehicleLimits.maxVehicles;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AppTouch.min),
      child: Row(
        children: [
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                TextSpan(
                    text: 'Garage',
                    style: AppTypography.heading.copyWith(color: c.ink)),
                TextSpan(
                    text: '  $count',
                    style: AppTypography.callout.copyWith(color: c.ink3)),
              ]),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (canAdd)
            TextButton.icon(
              onPressed: _openEditor,
              icon: Icon(Icons.add_rounded, size: 18, color: c.brand),
              label: Text('Add',
                  style: AppTypography.bodyStrong.copyWith(color: c.brand)),
            ),
        ],
      ),
    );
  }

  Widget _scroll(Key key, List<Widget> slivers) {
    return Builder(
      key: key,
      builder: (context) => CustomScrollView(
        key: PageStorageKey(widget.storageKey),
        slivers: [
          if (widget.inNestedScroll)
            SliverOverlapInjector(
                handle:
                    NestedScrollView.sliverOverlapAbsorberHandleFor(context)),
          ...slivers,
        ],
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice(
      {required this.icon, required this.title, this.line, this.action});

  final IconData icon;
  final String title;
  final String? line;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final text = line;
    final button = action;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.xxxl, AppSpacing.xxl, AppSpacing.xxxl, AppSpacing.xl),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration:
                BoxDecoration(color: c.surfaceSunken, shape: BoxShape.circle),
            child: Icon(icon, size: 36, color: c.ink3),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(title,
              style: AppTypography.heading.copyWith(color: c.ink),
              textAlign: TextAlign.center),
          if (text != null) ...[
            const SizedBox(height: AppSpacing.xxs),
            Text(text,
                style: AppTypography.callout.copyWith(color: c.ink3),
                textAlign: TextAlign.center),
          ],
          if (button != null) ...[
            const SizedBox(height: AppSpacing.md),
            button,
          ],
        ],
      ),
    );
  }
}

/// Two rows of vehicle cards that have not arrived: a photo and two lines
/// each, in the grid the garage draws.
class _GarageSkeleton extends StatelessWidget {
  const _GarageSkeleton();

  @override
  Widget build(BuildContext context) {
    Widget card() => Expanded(
          child: Container(
            decoration: BoxDecoration(
              borderRadius: AppRadius.cardR,
              border: Border.all(color: context.c.rule),
            ),
            clipBehavior: Clip.antiAlias,
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SkeletonBox(height: VehicleCard.photoHeight, radius: 0),
                Padding(
                  padding: EdgeInsets.all(AppSpacing.sm),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SkeletonLine(widthFactor: 0.8),
                      SizedBox(height: AppSpacing.xs),
                      SkeletonLine(widthFactor: 0.5, height: 10),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
    Widget row() => Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
          child: Row(children: [
            card(),
            const SizedBox(width: AppSpacing.sm),
            card(),
          ]),
        );
    return SkeletonGroup(child: Column(children: [row(), row()]));
  }
}
