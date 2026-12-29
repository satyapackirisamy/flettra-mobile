import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/offline_outbox.dart';
import '../../services/offline_rides.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../motion.dart';

/// What the amber banner says for each reason a saved copy is on screen.
String offlineNoticeText(OfflineReason reason) => switch (reason) {
      OfflineReason.noSignal => 'No signal. Showing your saved ride.',
      OfflineReason.unreachable =>
        "Can't connect just now. Showing your saved ride.",
    };

/// The two banners of offline ride mode, for the top of a ride's page and
/// its live map: amber while a saved copy is on screen, and the brand fill
/// for a moment once what waited on the phone has been sent.
///
/// Takes no room while there is nothing to say.
class OfflineNotices extends StatefulWidget {
  const OfflineNotices({super.key, this.padding = EdgeInsets.zero});

  /// Around each banner, when one shows.
  final EdgeInsetsGeometry padding;

  /// How long "Back online" stays before it goes by itself.
  @visibleForTesting
  static Duration backOnlineFor = const Duration(seconds: 8);

  @override
  State<OfflineNotices> createState() => _OfflineNoticesState();
}

class _OfflineNoticesState extends State<OfflineNotices> {
  Timer? _hide;

  @override
  void initState() {
    super.initState();
    OfflineRides.instance.serving.addListener(_changed);
    OfflineOutbox.instance.lastSent.addListener(_sentChanged);
    OfflineOutbox.instance.waiting.addListener(_changed);
    if (OfflineOutbox.instance.lastSent.value != null) _startHide();
  }

  @override
  void dispose() {
    _hide?.cancel();
    OfflineRides.instance.serving.removeListener(_changed);
    OfflineOutbox.instance.lastSent.removeListener(_sentChanged);
    OfflineOutbox.instance.waiting.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _sentChanged() {
    if (OfflineOutbox.instance.lastSent.value != null) _startHide();
    _changed();
  }

  void _startHide() {
    _hide?.cancel();
    _hide = Timer(OfflineNotices.backOnlineFor, OfflineOutbox.instance.acknowledge);
  }

  @override
  Widget build(BuildContext context) {
    final reason = OfflineRides.instance.serving.value;
    final sent = OfflineOutbox.instance.lastSent.value;
    final waiting = OfflineOutbox.instance.waiting.value;
    if (reason == null && sent == null) return const SizedBox.shrink();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (reason != null)
          Padding(
            padding: widget.padding,
            child: _OfflineBanner(reason: reason, waiting: waiting),
          ),
        if (sent != null)
          Padding(
            padding: widget.padding,
            child: _BackOnlineBanner(
              report: sent,
              onClose: OfflineOutbox.instance.acknowledge,
            ),
          ),
      ],
    );
  }
}

class _OfflineBanner extends StatelessWidget {
  const _OfflineBanner({required this.reason, required this.waiting});

  final OfflineReason reason;
  final int waiting;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        key: const Key('offline-banner'),
        width: double.infinity,
        padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm, vertical: AppSpacing.xs + 2),
        decoration:
            BoxDecoration(color: c.warnWash, borderRadius: AppRadius.cardR),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: Icon(Icons.wifi_off_rounded, size: 20, color: c.warn),
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(offlineNoticeText(reason),
                      style: AppTypography.callout
                          .copyWith(color: c.warn, fontWeight: FontWeight.w700)),
                  if (waiting > 0)
                    Text(
                        waiting == 1
                            ? '1 thing waits on your phone to be sent.'
                            : '$waiting things wait on your phone to be sent.',
                        style: AppTypography.footnote.copyWith(color: c.warn)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BackOnlineBanner extends StatelessWidget {
  const _BackOnlineBanner({required this.report, required this.onClose});

  final OutboxReport report;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        key: const Key('back-online-banner'),
        width: double.infinity,
        padding: const EdgeInsetsDirectional.fromSTEB(
            AppSpacing.sm, AppSpacing.xxs, AppSpacing.xxs, AppSpacing.xxs),
        decoration: BoxDecoration(color: c.brand, borderRadius: AppRadius.cardR),
        child: Row(
          children: [
            ExcludeSemantics(
              child: Icon(Icons.cloud_done_outlined, size: 20, color: c.onBrand),
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(report.headline,
                      style: AppTypography.callout.copyWith(
                          color: c.onBrand, fontWeight: FontWeight.w700)),
                  Text(report.lines.join(', '),
                      style: AppTypography.footnote.copyWith(color: c.onBrand)),
                ],
              ),
            ),
            Semantics(
              button: true,
              label: 'Dismiss',
              excludeSemantics: true,
              child: Pressable(
                onTap: onClose,
                scale: 0.9,
                child: SizedBox(
                  width: AppTouch.min,
                  height: AppTouch.min,
                  child: Icon(Icons.close_rounded, size: 18, color: c.onBrand),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
