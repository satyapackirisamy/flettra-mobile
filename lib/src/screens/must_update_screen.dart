import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/app_update.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../widgets/brand_wordmark.dart';
import '../widgets/motion.dart';
import '../widgets/update_card.dart';

/// Covers the whole app, signed in or not, while this install is older than
/// the oldest version the server still works with. There is no way past it
/// but the store.
///
/// It sits above the app's navigator ([UpdateGate]), so it has no route of
/// its own: nothing can push over it and "back" cannot close it.
class MustUpdateScreen extends StatefulWidget {
  const MustUpdateScreen({super.key, required this.update});

  final AppUpdate update;

  @override
  State<MustUpdateScreen> createState() => _MustUpdateScreenState();
}

class _MustUpdateScreenState extends State<MustUpdateScreen> {
  bool _storeFailed = false;

  Future<void> _openStore() async {
    final opened = await widget.update.openStore();
    if (mounted) setState(() => _storeFailed = !opened);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final state = widget.update.state.value;
    final versions = MustUpdateWords.versions(state.installed, state.latest);
    final dark = Theme.of(context).brightness == Brightness.dark;
    // The screen underneath may have asked for the other status-bar colour
    // (the launch sequence is dark in every theme); this one covers it.
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
        statusBarBrightness: dark ? Brightness.dark : Brightness.light,
      ),
      child: Material(
      key: const Key('must-update-screen'),
      color: Theme.of(context).scaffoldBackgroundColor,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.xl, vertical: AppSpacing.xl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 112,
                    height: 112,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                        color: c.brandWash, shape: BoxShape.circle),
                    child: ClipRRect(
                      borderRadius: AppRadius.cardR,
                      child: Image.asset(BrandWordmark.markAsset,
                          width: 64, height: 64, excludeFromSemantics: true),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xl),
                  Semantics(
                    header: true,
                    child: Text(MustUpdateWords.title,
                        textAlign: TextAlign.center,
                        style: AppTypography.title.copyWith(color: c.ink)),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(MustUpdateWords.body,
                      textAlign: TextAlign.center,
                      style: AppTypography.body
                          .copyWith(color: c.ink2, height: 1.45)),
                  const SizedBox(height: AppSpacing.xl),
                  Semantics(
                    container: true,
                    button: true,
                    label: MustUpdateWords.button,
                    excludeSemantics: true,
                    child: Pressable(
                      onTap: _openStore,
                      child: Container(
                        key: const Key('must-update-button'),
                        width: double.infinity,
                        constraints: const BoxConstraints(minHeight: 52),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: c.highlight,
                          borderRadius: AppRadius.pillR,
                        ),
                        child: Text(MustUpdateWords.button,
                            style: AppTypography.dmSans(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: c.onHighlight)),
                      ),
                    ),
                  ),
                  if (_storeFailed) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Text(MustUpdateWords.storeDidNotOpen,
                        textAlign: TextAlign.center,
                        style:
                            AppTypography.footnote.copyWith(color: c.bad)),
                  ],
                  if (versions.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.md),
                    Text(versions,
                        textAlign: TextAlign.center,
                        style:
                            AppTypography.footnote.copyWith(color: c.ink3)),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
      ),
    );
  }
}

/// Puts [MustUpdateScreen] over [child], the whole app, while this install
/// must update. Otherwise it is [child] and nothing else.
class UpdateGate extends StatelessWidget {
  const UpdateGate({super.key, required this.child, this.update});

  final Widget child;

  /// The app's own by default; a test passes one it controls.
  final AppUpdate? update;

  @override
  Widget build(BuildContext context) {
    final source = update ?? AppUpdate.instance;
    return ValueListenableBuilder<AppUpdateState>(
      valueListenable: source.state,
      child: child,
      builder: (context, state, app) {
        if (!state.mustUpdate) return app!;
        // The app stays built underneath, so nothing is lost if the answer
        // changes, but it can be neither touched nor read out.
        return Stack(
          fit: StackFit.expand,
          children: [
            ExcludeSemantics(child: AbsorbPointer(child: app)),
            MustUpdateScreen(update: source),
          ],
        );
      },
    );
  }
}
