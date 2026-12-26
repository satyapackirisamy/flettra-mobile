import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../services/live_ride_session.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../motion.dart';

/// "Just now", "4 min ago", or the time of day after an hour.
String liveAgo(DateTime at, DateTime now) {
  final d = now.difference(at);
  if (d.inMinutes < 1) return 'Just now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  return 'At ${DateFormat('h:mm a').format(at)}';
}

/// "SOS from Priya": red, with the time and a way to see them on the map.
class LiveSosBanner extends StatelessWidget {
  const LiveSosBanner({
    super.key,
    required this.sos,
    required this.onShow,
    this.onDismiss,
    this.now,
    this.mine = false,
  });

  final LiveSos sos;

  /// The SOS is my own: it says so, and has nothing to show on the map.
  final bool mine;
  final VoidCallback onShow;
  final VoidCallback? onDismiss;

  /// For tests.
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final first = sos.name.split(RegExp(r'\s+')).first;
    final when = liveAgo(sos.at, now ?? DateTime.now());
    final title = mine ? 'You sent an SOS' : 'SOS from $first';
    return Semantics(
      liveRegion: true,
      container: true,
      label: '$title. $when',
      child: Container(
        padding: const EdgeInsetsDirectional.fromSTEB(
            AppSpacing.sm, AppSpacing.xxs, AppSpacing.xxs, AppSpacing.xxs),
        decoration: BoxDecoration(color: c.bad, borderRadius: AppRadius.cardR),
        child: Row(
          children: [
            ExcludeSemantics(
              child: Icon(Icons.sos_rounded, size: 22, color: c.onInk),
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: ExcludeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.callout
                            .copyWith(color: c.onInk, fontWeight: FontWeight.w700)),
                    Text(when,
                        style: AppTypography.footnote
                            .copyWith(color: c.onInk.withValues(alpha: 0.86))),
                  ],
                ),
              ),
            ),
            if (!mine)
              _BannerAction(label: 'Show on map', color: c.onInk, onTap: onShow),
            if (onDismiss != null)
              _BannerClose(color: c.onInk, label: 'Dismiss SOS', onTap: onDismiss!),
          ],
        ),
      ),
    );
  }
}

/// "Rahul has fallen behind": amber, with a way to message the ride.
class LiveLaggingBanner extends StatelessWidget {
  const LiveLaggingBanner({
    super.key,
    required this.title,
    this.detail,
    this.onMessage,
    required this.onDismiss,
  });

  final String title;
  final String? detail;

  /// Opens the ride chat. Null hides it, as when it is me who is behind.
  final VoidCallback? onMessage;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        padding: const EdgeInsetsDirectional.fromSTEB(
            AppSpacing.sm, AppSpacing.xxs, AppSpacing.xxs, AppSpacing.xxs),
        decoration:
            BoxDecoration(color: c.warnWash, borderRadius: AppRadius.cardR),
        child: Row(
          children: [
            ExcludeSemantics(
              child: Icon(Icons.warning_amber_rounded, size: 20, color: c.warn),
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.callout
                          .copyWith(color: c.warn, fontWeight: FontWeight.w700)),
                  if (detail != null)
                    Text(detail!,
                        style: AppTypography.footnote.copyWith(color: c.warn)),
                ],
              ),
            ),
            if (onMessage != null)
              _BannerAction(label: 'Message', color: c.warn, onTap: onMessage!),
            _BannerClose(color: c.warn, label: 'Dismiss', onTap: onDismiss),
          ],
        ),
      ),
    );
  }
}

/// "Landslide 3 km ahead": the heads-up for the nearest hazard coming up on
/// the route. Amber; red for a closed road.
class LiveHazardBanner extends StatelessWidget {
  const LiveHazardBanner({
    super.key,
    required this.title,
    this.detail,
    this.closed = false,
    required this.onShow,
    required this.onDismiss,
  });

  final String title;

  /// The rider's note, or who reported it and when.
  final String? detail;

  /// A closed road: drawn in red.
  final bool closed;

  /// Opens the hazard's card on the map.
  final VoidCallback onShow;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final fg = closed ? c.bad : c.warn;
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        padding: const EdgeInsetsDirectional.fromSTEB(
            AppSpacing.sm, AppSpacing.xxs, AppSpacing.xxs, AppSpacing.xxs),
        decoration: BoxDecoration(
            color: closed ? c.badWash : c.warnWash, borderRadius: AppRadius.cardR),
        child: Row(
          children: [
            ExcludeSemantics(
              child: Icon(
                  closed ? Icons.remove_road_rounded : Icons.warning_amber_rounded,
                  size: 20,
                  color: fg),
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.callout
                          .copyWith(color: fg, fontWeight: FontWeight.w700)),
                  if (detail != null)
                    Text(detail!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.footnote.copyWith(color: fg)),
                ],
              ),
            ),
            _BannerAction(label: 'Show', color: fg, onTap: onShow),
            _BannerClose(color: fg, label: 'Dismiss', onTap: onDismiss),
          ],
        ),
      ),
    );
  }
}

class _BannerAction extends StatelessWidget {
  const _BannerAction({required this.label, required this.color, required this.onTap});

  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppTouch.min, minWidth: AppTouch.min),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            child: Center(
              widthFactor: 1,
              child: Text(label,
                  style: AppTypography.footnote
                      .copyWith(color: color, fontWeight: FontWeight.w700)),
            ),
          ),
        ),
      ),
    );
  }
}

class _BannerClose extends StatelessWidget {
  const _BannerClose({required this.color, required this.label, required this.onTap});

  final Color color;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        scale: 0.9,
        child: SizedBox(
          width: AppTouch.min,
          height: AppTouch.min,
          child: Icon(Icons.close_rounded, size: 18, color: color),
        ),
      ),
    );
  }
}
