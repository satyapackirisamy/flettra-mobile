import 'package:flutter/material.dart';

import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/signal_models.dart';
import '../widgets/brand_wordmark.dart';
import '../widgets/motion.dart';

/// The "What's new" tour for quick signals, the medical card and the shared
/// packing list: an opening page and one page for each, with a small sample
/// of the feature to try on every page.
///
/// It is a card over the dimmed app, not a page of its own, so it reads as a
/// note about the app and not as one of its screens. Open it with
/// [showFeaturesTour].
///
/// It is drawn from the app's own theme, so a rider on Light gets the light
/// tour and a rider on Dark gets the dark one, and "System" follows the
/// phone. Nothing on these pages is saved or sent: the samples are pictures
/// that answer a tap.
class FeaturesTour extends StatefulWidget {
  const FeaturesTour({super.key});

  static const int pageCount = 4;

  /// The card's largest size. A small phone gets a smaller card, and the
  /// samples shrink to fit it.
  static const double maxWidth = 400;
  static const double maxHeight = 640;

  @override
  State<FeaturesTour> createState() => _FeaturesTourState();
}

/// Opens the tour as a card over [context]'s screen.
Future<void> showFeaturesTour(BuildContext context) => Navigator.of(context)
    .push(FeaturesTourRoute(scrim: context.c.scrim));

/// The tour's route: a card that fades and grows in over a dimmed scrim.
///
/// A [PopupRoute], not a page: the screen behind stays visible, and the
/// floating live-map window steps aside as it does for a sheet. A tap on the
/// scrim, the close button and the system back all close it.
class FeaturesTourRoute extends PopupRoute<void> {
  FeaturesTourRoute({required Color scrim}) : _scrim = scrim;

  final Color _scrim;

  @override
  Color? get barrierColor => _scrim;

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => "Close what's new";

  @override
  Duration get transitionDuration => const Duration(milliseconds: 260);

  @override
  Widget buildPage(BuildContext context, Animation<double> animation,
          Animation<double> secondaryAnimation) =>
      const FeaturesTour();

  @override
  Widget buildTransitions(BuildContext context, Animation<double> animation,
      Animation<double> secondaryAnimation, Widget child) {
    final fade = FadeTransition(opacity: animation, child: child);
    if (prefersReducedMotion(context)) return fade;
    return ScaleTransition(
      scale: Tween<double>(begin: 0.94, end: 1).animate(
          CurvedAnimation(parent: animation, curve: Curves.easeOutCubic)),
      child: fade,
    );
  }
}

class _FeaturesTourState extends State<FeaturesTour> {
  final PageController _pages = PageController();
  int _page = 0;

  // The samples' state. It lives here so a page keeps its answer when the
  // rider swipes away and back.
  SignalKind _signal = SignalKind.fuelStop;
  bool _shared = true;
  bool _claimed = false;
  bool _helmet = true;
  bool _rainGear = false;

  bool get _last => _page == FeaturesTour.pageCount - 1;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _go(int page) {
    if (page < 0 || page >= FeaturesTour.pageCount) return;
    if (prefersReducedMotion(context)) {
      _pages.jumpToPage(page);
    } else {
      _pages.animateToPage(page,
          duration: AppDuration.slow, curve: Curves.easeOutCubic);
    }
  }

  void _close() => Navigator.of(context).pop();

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final dark = Theme.of(context).brightness == Brightness.dark;

    return SafeArea(
      minimum: const EdgeInsets.all(AppSpacing.lg),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
              maxWidth: FeaturesTour.maxWidth,
              maxHeight: FeaturesTour.maxHeight),
          child: Material(
            key: const ValueKey('features-tour-card'),
            color: dark ? c.surface : c.surfaceSunken,
            borderRadius: BorderRadius.circular(AppRadius.feature),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                Expanded(
                  child: PageView(
                    controller: _pages,
                    onPageChanged: (i) => setState(() => _page = i),
                    children: [
                      _TourPage(
                        onClose: _close,
                        line: 'Three new things',
                        marked: 'for group rides.',
                        words: 'Talk less, ride safer, pack smarter.',
                        sample: const _IntroSample(),
                      ),
                      _TourPage(
                        onClose: _close,
                        line: 'Say it with',
                        marked: 'one tap.',
                        words: 'Tap Signal on the live map. Your group sees it '
                          'and hears it.',
                        sample: _SignalSample(
                          kind: _signal,
                          onPick: (k) => setState(() => _signal = k),
                        ),
                      ),
                      _TourPage(
                        onClose: _close,
                        line: 'Your medical card,',
                        marked: 'when it matters.',
                        words: 'Add it in You, Settings. You choose if riders '
                          'with you can see it.',
                        sample: _MedicalSample(
                          shared: _shared,
                          onToggle: () => setState(() => _shared = !_shared),
                        ),
                      ),
                      _TourPage(
                        onClose: _close,
                        line: 'Who brings the',
                        marked: 'puncture kit?',
                        words: 'Claim what the group needs one of, and tick off '
                          'your own gear.',
                        sample: _PackingSample(
                          claimed: _claimed,
                          helmet: _helmet,
                          rainGear: _rainGear,
                          onClaim: () => setState(() => _claimed = !_claimed),
                          onHelmet: () => setState(() => _helmet = !_helmet),
                          onRainGear: () =>
                              setState(() => _rainGear = !_rainGear),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg, AppSpacing.xs, AppSpacing.lg, AppSpacing.lg),
                  child: Row(
                    children: [
                      _Dots(count: FeaturesTour.pageCount, index: _page),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerRight,
                            child: _NextButton(
                              label: switch (_page) {
                                0 => "See what's new",
                                3 => 'Got it',
                                _ => 'Next',
                              },
                              onTap: _last ? _close : () => _go(_page + 1),
                            ),
                          ),
                        ),
                      ),
                    ],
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

// ─── One page ────────────────────────────────────────────────────────────────

/// A dark panel with the logo and a sample on it, and the words below.
class _TourPage extends StatelessWidget {
  const _TourPage({
    required this.onClose,
    required this.line,
    required this.marked,
    required this.words,
    required this.sample,
  });

  final VoidCallback onClose;
  final String line;
  final String marked;
  final String words;
  final Widget sample;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    // A narrow phone gets a smaller headline, so two lines stay two lines.
    final narrow = MediaQuery.sizeOf(context).width < 360;
    final headline = _headline(narrow ? 21 : 24);
    return Column(
      children: [
        Expanded(
          flex: 13,
          child: ColoredBox(
            color: c.strong,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md, AppSpacing.sm, AppSpacing.sm, AppSpacing.md),
              child: Column(
                children: [
                  SizedBox(
                    height: 44,
                    child: Row(
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: BrandWordmark(
                                  color: c.onStrong, markSize: 28),
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        _CloseButton(onTap: onClose),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  // The sample keeps its own size on a tall phone and
                  // shrinks as one piece on a short one or at large text.
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(right: AppSpacing.xxs),
                      child: LayoutBuilder(
                        builder: (context, box) => FittedBox(
                          fit: BoxFit.scaleDown,
                          child: SizedBox(width: box.maxWidth, child: sample),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          flex: 7,
          child: Align(
            alignment: Alignment.topLeft,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    label: '$line $marked',
                    excludeSemantics: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(line, style: headline.copyWith(color: c.ink)),
                        const SizedBox(height: 2),
                        _Marked(marked, style: headline),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(words,
                      style: AppTypography.dmSans(
                          fontSize: 15, height: 1.4, color: c.ink2)),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

TextStyle _headline(double size) => AppTypography.dmSans(
      fontSize: size,
      fontWeight: FontWeight.w800,
      height: 1.12,
      letterSpacing: -0.4,
    );

/// The second headline line with the lime drawn through it: a highlighter
/// stroke in Light, an underline in Dark where a stroke would hide the words.
class _Marked extends StatelessWidget {
  const _Marked(this.text, {required this.style});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final dark = Theme.of(context).brightness == Brightness.dark;
    if (dark) {
      return DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: c.highlight, width: 3)),
        ),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: Text(text, style: style.copyWith(color: c.ink)),
        ),
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.highlight,
        borderRadius: BorderRadius.circular(AppRadius.chip),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Text(text, style: style.copyWith(color: c.onHighlight)),
      ),
    );
  }
}

// ─── The samples ─────────────────────────────────────────────────────────────

TextStyle _title(FlettraColors c) => AppTypography.dmSans(
    fontSize: 15, fontWeight: FontWeight.w700, height: 1.25, color: c.onStrong);

TextStyle _note(FlettraColors c) => AppTypography.dmSans(
    fontSize: 13,
    fontWeight: FontWeight.w500,
    height: 1.3,
    color: c.onStrong.withValues(alpha: 0.64));

/// A slightly lifted tile on the dark panel.
class _Tile extends StatelessWidget {
  const _Tile({required this.child, this.padding});

  final Widget child;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.onStrong.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppRadius.card),
      ),
      child: Padding(
        padding: padding ?? const EdgeInsets.all(AppSpacing.sm),
        child: child,
      ),
    );
  }
}

/// A round lime well with an icon in it.
class _Well extends StatelessWidget {
  const _Well(this.icon);

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(color: c.highlight, shape: BoxShape.circle),
      child: Icon(icon, size: 21, color: c.onHighlight),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        child: Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.xs),
          child: Text(text, style: _note(context.c)),
        ),
      );
}

/// Page 1: the three features, named.
class _IntroSample extends StatelessWidget {
  const _IntroSample();

  @override
  Widget build(BuildContext context) {
    Widget row(IconData icon, String title, String note) => Semantics(
          container: true,
          label: '$title. $note',
          excludeSemantics: true,
          child: Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.xs),
          child: _Tile(
            child: Row(
              children: [
                _Well(icon),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: _title(context.c)),
                      Text(note, style: _note(context.c)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const _Label('New in this update'),
        row(Icons.campaign_rounded, 'Quick signals', 'One tap on the live map'),
        row(Icons.medical_services_outlined, 'Medical card',
            'For riders with you'),
        row(Icons.backpack_outlined, 'Packing list', 'Shared with the group'),
      ],
    );
  }
}

/// Page 2: the banner a ride mate sees, and the six signals to try.
class _SignalSample extends StatelessWidget {
  const _SignalSample({required this.kind, required this.onPick});

  final SignalKind kind;
  final ValueChanged<SignalKind> onPick;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    Widget tile(SignalKind k) {
      final picked = k == kind;
      final (Color fill, Color on) = switch (k) {
        SignalKind.allGood => (c.highlight, c.onHighlight),
        SignalKind.needHelp => (c.bad.withValues(alpha: 0.26), c.onStrong),
        _ => (c.onStrong.withValues(alpha: 0.08), c.onStrong),
      };
      return Expanded(
        child: Semantics(
          button: true,
          selected: picked,
          label: k.label,
          excludeSemantics: true,
          child: Pressable(
            onTap: () => onPick(k),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
              decoration: BoxDecoration(
                color: fill,
                borderRadius: BorderRadius.circular(AppRadius.card),
                border: Border.all(
                  color: picked ? c.onStrong : c.onStrong.withValues(alpha: 0),
                  width: 2,
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(k.icon, size: 22, color: on),
                  const SizedBox(height: 4),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(k.label,
                        maxLines: 1,
                        style: AppTypography.dmSans(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: on)),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    Widget line(List<SignalKind> kinds) => Row(
          children: [
            for (var i = 0; i < kinds.length; i++) ...[
              if (i > 0) const SizedBox(width: AppSpacing.xs),
              tile(kinds[i]),
            ],
          ],
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          container: true,
          liveRegion: true,
          label: 'Sample: Arjun sent ${kind.label}, 2 km ahead of you',
          excludeSemantics: true,
          child: _Tile(
            child: Row(
              children: [
                _Well(kind.icon),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Arjun: ${kind.label}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _title(c)),
                      Text('2 km ahead of you · Just now',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _note(c)),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: c.highlight,
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                  ),
                  child: Text('Got it',
                      style: AppTypography.dmSans(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: c.onHighlight)),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        const _Label('Try one'),
        line(const [
          SignalKind.fuelStop,
          SignalKind.regroup,
          SignalKind.takeBreak,
        ]),
        const SizedBox(height: AppSpacing.xs),
        line(const [
          SignalKind.slowDown,
          SignalKind.allGood,
          SignalKind.needHelp,
        ]),
      ],
    );
  }
}

/// Page 3: a filled-in card and the switch that shows it to ride mates.
class _MedicalSample extends StatelessWidget {
  const _MedicalSample({required this.shared, required this.onToggle});

  final bool shared;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    Widget field(String label, String value) => Padding(
          padding: const EdgeInsets.only(top: AppSpacing.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: _note(c)),
              const SizedBox(height: 2),
              Text(value, style: _title(c).copyWith(fontWeight: FontWeight.w500)),
            ],
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          container: true,
          label: 'Sample medical card: blood group O positive, allergic to '
              'penicillin, carries an inhaler in the tank bag',
          excludeSemantics: true,
          child: _Tile(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 56,
                      height: 56,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: c.highlight,
                        borderRadius: BorderRadius.circular(AppRadius.card),
                      ),
                      child: Text('O+',
                          style: AppTypography.dmSans(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              color: c.onHighlight)),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Medical card', style: _title(c)),
                          Text('Blood group O positive', style: _note(c)),
                        ],
                      ),
                    ),
                  ],
                ),
                field('Allergies', 'Penicillin'),
                field('Medicines I carry', 'Inhaler in the tank bag'),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Semantics(
          button: true,
          enabled: true,
          toggled: shared,
          label: 'Show to riders on my rides',
          excludeSemantics: true,
          child: Pressable(
            onTap: onToggle,
            child: _Tile(
              padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md, vertical: AppSpacing.sm),
              child: Row(
                children: [
                  Expanded(
                    child: Text('Show to riders on my rides',
                        style: _title(c)),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  _Switch(on: shared),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// A small switch drawn for the dark panel in both themes.
class _Switch extends StatelessWidget {
  const _Switch({required this.on});

  final bool on;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return AnimatedContainer(
      duration: prefersReducedMotion(context) ? Duration.zero : AppDuration.base,
      width: 46,
      height: 26,
      padding: const EdgeInsets.all(3),
      alignment: on ? Alignment.centerRight : Alignment.centerLeft,
      decoration: BoxDecoration(
        color: on ? c.highlight : c.onStrong.withValues(alpha: 0.22),
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Container(
        width: 20,
        height: 20,
        decoration: BoxDecoration(
          color: on ? c.onHighlight : c.onStrong,
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

/// Page 4: two things the group needs one of, two things everyone brings.
class _PackingSample extends StatelessWidget {
  const _PackingSample({
    required this.claimed,
    required this.helmet,
    required this.rainGear,
    required this.onClaim,
    required this.onHelmet,
    required this.onRainGear,
  });

  final bool claimed;
  final bool helmet;
  final bool rainGear;
  final VoidCallback onClaim;
  final VoidCallback onHelmet;
  final VoidCallback onRainGear;

  @override
  Widget build(BuildContext context) {
    final c = context.c;

    Widget row({
      required IconData icon,
      required String label,
      required Widget trailing,
      Color? iconColor,
    }) =>
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.xs),
          child: _Tile(
            padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm, vertical: 10),
            child: Row(
              children: [
                Icon(icon, size: 20, color: iconColor ?? c.onStrong),
                const SizedBox(width: AppSpacing.xs),
                Expanded(child: Text(label, style: _title(c))),
                const SizedBox(width: AppSpacing.xs),
                // At the largest text sizes the note shrinks instead of
                // pushing the row past the tile.
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: FittedBox(fit: BoxFit.scaleDown, child: trailing),
                  ),
                ),
              ],
            ),
          ),
        );

    Widget ticked({
      required String label,
      required bool mine,
      required int others,
      required VoidCallback onTap,
    }) =>
        Semantics(
          button: true,
          enabled: true,
          checked: mine,
          label: '$label, ${others + (mine ? 1 : 0)} of 6 riders have it',
          excludeSemantics: true,
          child: Pressable(
            onTap: onTap,
            child: row(
              icon: mine
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              iconColor: mine ? c.highlight : null,
              label: label,
              trailing: Text('${others + (mine ? 1 : 0)} of 6', style: _note(c)),
            ),
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const _Label('One for the group'),
        Semantics(
          container: true,
          label: 'Puncture kit, Arjun brings it',
          excludeSemantics: true,
          child: row(
            icon: Icons.build_outlined,
            label: 'Puncture kit',
            trailing: Text('Arjun brings it', style: _note(c)),
          ),
        ),
        Semantics(
          button: true,
          label: claimed
              ? 'First aid kit, you bring it. Tap to release'
              : "First aid kit. I'll bring it",
          excludeSemantics: true,
          child: Pressable(
            onTap: onClaim,
            child: row(
              icon: Icons.medical_services_outlined,
              label: 'First aid kit',
              trailing: claimed
                  ? Text('You bring it',
                      style: _note(c).copyWith(color: c.highlight))
                  : Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 5),
                      decoration: BoxDecoration(
                        color: c.highlight,
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                      ),
                      child: Text("I'll bring it",
                          style: AppTypography.dmSans(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: c.onHighlight)),
                    ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xxs),
        const _Label('Everyone brings'),
        ticked(label: 'Helmet', mine: helmet, others: 3, onTap: onHelmet),
        ticked(label: 'Rain gear', mine: rainGear, others: 2, onTap: onRainGear),
      ],
    );
  }
}

// ─── Fixed pieces ────────────────────────────────────────────────────────────

class _CloseButton extends StatelessWidget {
  const _CloseButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      container: true,
      button: true,
      label: 'Close',
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        // A 44-point target around a smaller round button.
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: c.onStrong.withValues(alpha: 0.14),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.close_rounded, size: 20, color: c.onStrong),
            ),
          ),
        ),
      ),
    );
  }
}

class _Dots extends StatelessWidget {
  const _Dots({required this.count, required this.index});

  final int count;
  final int index;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final reduced = prefersReducedMotion(context);
    return Semantics(
      label: 'Page ${index + 1} of $count',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < count; i++)
            AnimatedContainer(
              duration: reduced ? Duration.zero : AppDuration.base,
              margin: const EdgeInsets.only(right: 6),
              width: i == index ? 28 : 8,
              height: 8,
              decoration: BoxDecoration(
                color: i == index ? c.brand : c.rule,
                borderRadius: BorderRadius.circular(AppRadius.pill),
              ),
            ),
        ],
      ),
    );
  }
}

class _NextButton extends StatelessWidget {
  const _NextButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: c.highlight,
            borderRadius: BorderRadius.circular(AppRadius.pill),
          ),
          child: Text(label,
              style: AppTypography.dmSans(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: c.onHighlight)),
        ),
      ),
    );
  }
}
