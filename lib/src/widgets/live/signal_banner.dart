import 'package:flutter/material.dart';

import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../../utils/signal_models.dart';
import '../motion.dart';

/// A signal from someone on the ride, over the map: "Arjun: Fuel stop", where
/// they are from me and how long ago, with "Got it" and "Show on map".
///
/// On the dark card in both themes, so it reads over any map. Announced to a
/// screen reader as it appears.
class SignalBanner extends StatelessWidget {
  const SignalBanner({
    super.key,
    required this.signal,
    required this.onGotIt,
    this.where,
    this.onShow,
    this.now,
  });

  final RideSignal signal;

  /// "2 km ahead of you". Null when it cannot be known.
  final String? where;
  final VoidCallback onGotIt;

  /// Centres the map on the sender. Null hides it: nowhere to show.
  final VoidCallback? onShow;

  /// For tests.
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final when = signalAgo(signal.at, now ?? DateTime.now());
    final detail = [if (where != null) where!, when].join(' · ');
    return Semantics(
      container: true,
      liveRegion: true,
      label: '${signal.title}. ${[if (where != null) where!, when].join('. ')}',
      child: Container(
        key: const Key('signal-banner'),
        padding: const EdgeInsets.all(AppSpacing.sm),
        decoration: BoxDecoration(
          color: c.strong,
          borderRadius: AppRadius.panelR,
          boxShadow: [
            BoxShadow(color: c.scrim.withValues(alpha: 0.22), blurRadius: 16),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ExcludeSemantics(
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration:
                        BoxDecoration(color: c.highlight, shape: BoxShape.circle),
                    child: Icon(signal.kind.icon, size: 22, color: c.onHighlight),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(signal.title,
                            key: const Key('signal-banner-title'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.bodyStrong.copyWith(
                                color: c.onStrong, fontWeight: FontWeight.w700)),
                        Text(detail,
                            key: const Key('signal-banner-detail'),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.footnote.copyWith(
                                color: c.onStrong.withValues(alpha: 0.78))),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Expanded(
                  child: _BannerButton(
                    key: const Key('signal-got-it'),
                    label: 'Got it',
                    fill: c.highlight,
                    ink: c.onHighlight,
                    onTap: onGotIt,
                  ),
                ),
                if (onShow != null) ...[
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: _BannerButton(
                      key: const Key('signal-show-on-map'),
                      label: 'Show on map',
                      ink: c.onStrong,
                      outline: c.onStrong.withValues(alpha: 0.32),
                      onTap: onShow!,
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A button on the banner: the lime fill for the one that answers, an
/// outline for the other.
class _BannerButton extends StatelessWidget {
  const _BannerButton({
    super.key,
    required this.label,
    required this.ink,
    required this.onTap,
    this.fill,
    this.outline,
  });

  final String label;
  final Color ink;
  final Color? fill;
  final Color? outline;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: AppTouch.min),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: fill,
            borderRadius: AppRadius.pillR,
            border: outline == null ? null : Border.all(color: outline!),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(label,
                maxLines: 1,
                style: AppTypography.callout
                    .copyWith(color: ink, fontWeight: FontWeight.w700)),
          ),
        ),
      ),
    );
  }
}
