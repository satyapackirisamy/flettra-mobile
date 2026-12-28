import 'package:flutter/material.dart';

import '../services/app_update.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/app_version.dart';
import 'motion.dart';

/// "Update available", at the top of Home, for a rider whose Flettra is older
/// than the newest one in their store.
///
/// Takes no room otherwise. "Update" opens the store; "Not now" and the close
/// button put the card away for a few days, or until a newer version is out.
class UpdateCard extends StatelessWidget {
  const UpdateCard({
    super.key,
    this.update,
    this.padding = const EdgeInsets.fromLTRB(
        AppSpacing.md, AppSpacing.xs, AppSpacing.md, 0),
  });

  /// The app's own by default; a test passes one it controls.
  final AppUpdate? update;
  final EdgeInsets padding;

  static const String title = 'Update available';
  static const String updateLabel = 'Update';
  static const String notNowLabel = 'Not now';

  @override
  Widget build(BuildContext context) {
    final source = update ?? AppUpdate.instance;
    return ValueListenableBuilder<AppUpdateState>(
      valueListenable: source.state,
      builder: (context, state, _) {
        final card = state.showCard && state.latest != null
            ? _Card(state: state, update: source, padding: padding)
            : const SizedBox(width: double.infinity);
        if (prefersReducedMotion(context)) return card;
        // Leaves the list by closing up, not by a jump.
        return AnimatedSize(
          duration: AppDuration.base,
          curve: Curves.easeOut,
          alignment: Alignment.topCenter,
          child: card,
        );
      },
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({
    required this.state,
    required this.update,
    required this.padding,
  });

  final AppUpdateState state;
  final AppUpdate update;
  final EdgeInsets padding;

  Future<void> _openStore(BuildContext context) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final opened = await update.openStore();
    if (opened || messenger == null) return;
    messenger.showSnackBar(const SnackBar(
        content: Text(MustUpdateWords.storeDidNotOpen)));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final words = updateCardWords(state.latest!, state.note);
    return Padding(
      padding: padding,
      child: Container(
        key: const Key('update-card'),
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.md, AppSpacing.xxs, 0, AppSpacing.sm),
        decoration: BoxDecoration(
          color: c.surfaceRaised,
          borderRadius: AppRadius.panelR,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xs),
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: c.brandWash,
                      borderRadius: AppRadius.cardR,
                    ),
                    child: Icon(Icons.download_rounded,
                        size: 22, color: c.brand),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xs),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(UpdateCard.title,
                            style: AppTypography.bodyStrong
                                .copyWith(color: c.ink)),
                        const SizedBox(height: 2),
                        Text(words,
                            style: AppTypography.footnote
                                .copyWith(color: c.ink2, height: 1.4)),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  tooltip: UpdateCard.notNowLabel,
                  constraints: const BoxConstraints(
                      minWidth: AppTouch.min, minHeight: AppTouch.min),
                  icon: Icon(Icons.close_rounded, size: 18, color: c.ink3),
                  onPressed: update.notNow,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Row(
              children: [
                Semantics(
                  container: true,
                  button: true,
                  label: UpdateCard.updateLabel,
                  excludeSemantics: true,
                  child: Pressable(
                    onTap: () => _openStore(context),
                    child: Container(
                      key: const Key('update-card-update'),
                      constraints: const BoxConstraints(
                          minHeight: AppTouch.iosMin, minWidth: 96),
                      padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.xl),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: c.highlight,
                        borderRadius: AppRadius.pillR,
                      ),
                      child: Text(UpdateCard.updateLabel,
                          style: AppTypography.callout.copyWith(
                              fontWeight: FontWeight.w700,
                              color: c.onHighlight)),
                    ),
                  ),
                ),
                TextButton(
                  key: const Key('update-card-not-now'),
                  onPressed: update.notNow,
                  style: TextButton.styleFrom(
                    foregroundColor: c.ink2,
                    minimumSize: const Size(AppTouch.iosMin, AppTouch.iosMin),
                    padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md),
                    textStyle: AppTypography.footnote,
                  ),
                  child: const Text(UpdateCard.notNowLabel),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Words shared by the card and the screen that cannot be skipped.
abstract final class MustUpdateWords {
  static const String title = 'Time to update';
  static const String body =
      'This version of Flettra is too old to keep working. Update to carry '
      'on with your rides. It takes a minute.';
  static const String button = 'Update Flettra';
  static const String storeDidNotOpen =
      "Couldn't open the store. Search for Flettra there and tap Update.";

  /// "You have 1.0.19 · newest is 1.0.23", with what is known.
  static String versions(String? installed, String? latest) => [
        if (installed != null) 'You have $installed',
        if (latest != null) 'newest is $latest',
      ].join(' · ');
}
