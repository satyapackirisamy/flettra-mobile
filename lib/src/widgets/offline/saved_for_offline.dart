import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../services/offline_ride_saver.dart';
import '../../services/offline_rides.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../motion.dart';
import '../settle/pill_button.dart';

/// "Just now", "10 min ago", "3 h ago", or the day.
String savedAgo(DateTime at, DateTime now) {
  final d = now.difference(at);
  if (d.inMinutes < 1) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  if (d.inHours < 24) return '${d.inHours} h ago';
  return DateFormat('d MMM').format(at);
}

/// "840 KB", "1.2 MB".
String savedSize(int bytes) {
  if (bytes < 1024 * 1024) {
    final kb = (bytes / 1024).ceil();
    return '${kb < 1 ? 1 : kb} KB';
  }
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

/// The ride page's "Saved for offline" card, for the riders on the ride.
///
/// Takes no room until the ride is kept on the phone. Lists what is saved,
/// reads "Ready" once the route, the packing list and the weather are all
/// there, and "Update now" fetches the lot again.
///
/// Carries its own space above, so a hidden card leaves no gap.
class SavedForOfflineCard extends StatefulWidget {
  const SavedForOfflineCard({
    super.key,
    required this.rideId,
    this.halts,
    this.clock,
    this.save,
  });

  final String rideId;

  /// How many halts the route has, when the ride page knows.
  final int? halts;

  /// The time, for a test.
  final DateTime Function()? clock;

  /// Fetches the ride again; true when it all came from the server. Null
  /// uses [OfflineRideSaver.save]; a test passes its own.
  final Future<bool> Function(String rideId)? save;

  static const String title = 'Saved for offline';
  static const String caption =
      'The ride saves by itself when you open it within two days of the '
      'start. This button is for doing it early.';
  static const String couldNotUpdate =
      "Couldn't reach Flettra just now. What was saved before is still here.";

  @override
  State<SavedForOfflineCard> createState() => _SavedForOfflineCardState();
}

class _SavedForOfflineCardState extends State<SavedForOfflineCard> {
  SavedRideSummary? _summary;
  int _asked = 0;
  bool _busy = false;
  String? _failed;

  DateTime get _now => (widget.clock ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    OfflineRides.instance.revision.addListener(_load);
    OfflineRideSaver.saving.addListener(_changed);
    _load();
  }

  @override
  void didUpdateWidget(SavedForOfflineCard old) {
    super.didUpdateWidget(old);
    if (old.rideId != widget.rideId) {
      _summary = null;
      _failed = null;
      _load();
    }
  }

  @override
  void dispose() {
    OfflineRides.instance.revision.removeListener(_load);
    OfflineRideSaver.saving.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    final asked = ++_asked;
    SavedRideSummary? summary;
    try {
      summary = await OfflineRides.instance.summary(widget.rideId);
    } catch (_) {}
    if (!mounted || asked != _asked) return;
    setState(() => _summary = summary);
  }

  /// Being fetched now, by this button or by the page as it opened.
  bool get _saving =>
      _busy || OfflineRideSaver.saving.value.contains(widget.rideId);

  Future<void> _update() async {
    if (_saving) return;
    setState(() {
      _busy = true;
      _failed = null;
    });
    var ok = false;
    try {
      ok = await (widget.save ?? OfflineRideSaver.save)(widget.rideId);
    } catch (_) {}
    if (!mounted) return;
    if (ok) {
      Haptic.success();
    } else {
      Haptic.warning();
    }
    setState(() {
      _busy = false;
      _failed = ok ? null : SavedForOfflineCard.couldNotUpdate;
    });
  }

  String get _routeLabel {
    final halts = widget.halts;
    if (halts == null) return 'Route and halts';
    if (halts == 0) return 'Route';
    return 'Route and $halts ${halts == 1 ? 'halt' : 'halts'}';
  }

  @override
  Widget build(BuildContext context) {
    final summary = _summary;
    final Widget child = summary == null
        ? const SizedBox(width: double.infinity)
        : _card(context, summary);
    if (prefersReducedMotion(context)) return child;
    return AnimatedSize(
      duration: AppDuration.base,
      curve: Curves.easeOut,
      alignment: Alignment.topCenter,
      child: child,
    );
  }

  Widget _card(BuildContext context, SavedRideSummary summary) {
    final c = context.c;
    final at = summary.updatedAt;
    final parts = summary.parts;
    final hasRide = parts.containsKey(RidePart.ride);
    final weatherAt = parts[RidePart.weather];
    final failed = _failed;
    final ready = summary.complete && !_saving;

    final rows = <({String label, String? detail, bool saved})>[
      (label: _routeLabel, detail: null, saved: hasRide),
      (label: 'Ride plan and fuel stops', detail: null, saved: hasRide),
      (
        label: 'Packing list',
        detail: null,
        saved: parts.containsKey(RidePart.packing)
      ),
      (label: 'Riders and their bikes', detail: null, saved: hasRide),
      (
        label: 'Weather',
        detail: weatherAt == null
            ? null
            : 'as of ${DateFormat('h:mm a').format(weatherAt).toLowerCase()}',
        saved: weatherAt != null
      ),
      if (summary.hasMedicalCard)
        (label: 'Your medical card', detail: null, saved: true),
    ];

    final line = _saving
        ? 'Saving the ride to your phone'
        : [
            if (at != null) 'Updated ${savedAgo(at, _now)}',
            '${savedSize(summary.bytes)} on this phone',
          ].join(' · ');

    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xs),
      child: Container(
        key: const ValueKey('saved-for-offline'),
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: c.surfaceSunken,
          borderRadius: AppRadius.cardR,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.cloud_download_outlined, color: c.ink, size: 22),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(SavedForOfflineCard.title,
                        style:
                            AppTypography.bodyStrong.copyWith(color: c.ink)),
                  ),
                ),
                if (ready) const _ReadyPill(),
              ],
            ),
            const SizedBox(height: AppSpacing.xxs),
            Text(line, style: AppTypography.footnote.copyWith(color: c.ink2)),
            const SizedBox(height: AppSpacing.xs),
            for (final row in rows)
              _PartRow(label: row.label, detail: row.detail, saved: row.saved),
            if (failed != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Semantics(
                liveRegion: true,
                child: Text(failed,
                    style: AppTypography.footnote.copyWith(color: c.bad)),
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            PillButton(
              key: const Key('offline-update-now'),
              label: 'Update now',
              style: PillStyle.outline,
              busy: _saving,
              onTap: _update,
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(SavedForOfflineCard.caption,
                style: AppTypography.caption.copyWith(color: c.ink2)),
          ],
        ),
      ),
    );
  }
}

class _ReadyPill extends StatelessWidget {
  const _ReadyPill();

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    // Lime is a fill: the word on it is the dark ink made for it.
    return Container(
      key: const ValueKey('offline-ready'),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs, vertical: 2),
      decoration: BoxDecoration(color: c.brand, borderRadius: AppRadius.pillR),
      child: Text('Ready',
          style: AppTypography.caption
              .copyWith(color: c.onBrand, fontWeight: FontWeight.w700)),
    );
  }
}

class _PartRow extends StatelessWidget {
  const _PartRow({required this.label, required this.saved, this.detail});

  final String label;
  final String? detail;
  final bool saved;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      label: [label, if (detail != null) detail!, saved ? 'saved' : 'not saved yet']
          .join(', '),
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Icon(saved ? Icons.check_rounded : Icons.remove_rounded,
                size: 18, color: saved ? c.ok : c.ink3),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(label,
                  style: AppTypography.callout
                      .copyWith(color: saved ? c.ink : c.ink2)),
            ),
            if (detail != null)
              Text(detail!,
                  style: AppTypography.footnote.copyWith(color: c.ink2)),
            if (!saved)
              Text('Not yet',
                  style: AppTypography.footnote.copyWith(color: c.ink3)),
          ],
        ),
      ),
    );
  }
}
