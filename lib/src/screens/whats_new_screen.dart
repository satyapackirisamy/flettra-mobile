import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_spacing.dart';
import '../theme/app_theme.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../theme/theme_controller.dart';
import '../widgets/motion.dart';

/// The "What's new" guide for the theme choice: an opening page, a page to
/// pick Light, Dark or System with the screen itself changing as a preview,
/// and a last page that says where the choice lives afterwards.
///
/// Nothing is saved until "Apply theme": tapping a theme only changes how
/// this guide is drawn, so Skip leaves the app as it was.
///
/// With [pickerOnly] it is just the middle page, for Settings > Appearance.
class WhatsNewScreen extends StatefulWidget {
  const WhatsNewScreen({super.key, this.pickerOnly = false, this.controller});

  final bool pickerOnly;

  /// Where the choice is read and saved. Null uses the app's own; a test
  /// passes its own.
  final ThemeController? controller;

  static const String heroAsset = 'assets/whats_new/theme_hero.jpg';

  /// What the line under the three theme tiles says for each choice.
  static String hintFor(ThemeMode mode) => switch (mode) {
        ThemeMode.light => 'Keeps Flettra light, even after sunset.',
        ThemeMode.dark => 'Keeps Flettra dark, even in daylight.',
        ThemeMode.system => "Follows your phone's light and dark setting.",
      };

  @override
  State<WhatsNewScreen> createState() => _WhatsNewScreenState();
}

class _WhatsNewScreenState extends State<WhatsNewScreen> {
  late final ThemeController _controller = widget.controller ?? themeController;
  final PageController _pages = PageController();

  // Built once: each read of AppTheme.light builds a whole theme.
  late final ThemeData _lightTheme = AppTheme.light;
  late final ThemeData _darkTheme = AppTheme.dark;

  /// The theme being previewed. Saved only by "Apply theme".
  late ThemeMode _choice = _controller.value;
  int _page = 0;

  static const int _pageCount = 3;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _go(int page) {
    if (page < 0 || page >= _pageCount) return;
    setState(() => _page = page);
    if (prefersReducedMotion(context)) {
      _pages.jumpToPage(page);
    } else {
      _pages.animateToPage(page,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic);
    }
  }

  void _close() => Navigator.of(context).maybePop();

  void _pick(ThemeMode mode) {
    if (mode == _choice) return;
    setState(() => _choice = mode);
  }

  Future<void> _primary() async {
    if (widget.pickerOnly) {
      await _controller.set(_choice);
      if (mounted) Navigator.of(context).pop();
      return;
    }
    switch (_page) {
      case 0:
        _go(1);
      case 1:
        await _controller.set(_choice);
        if (mounted) _go(2);
      default:
        Navigator.of(context).pop();
    }
  }

  String get _primaryLabel {
    if (widget.pickerOnly) return 'Apply theme';
    return switch (_page) { 0 => 'Try it out', 1 => 'Apply theme', _ => 'Got it' };
  }

  @override
  Widget build(BuildContext context) {
    final phoneDark =
        MediaQuery.platformBrightnessOf(context) == Brightness.dark;
    final dark = switch (_choice) {
      ThemeMode.light => false,
      ThemeMode.dark => true,
      ThemeMode.system => phoneDark,
    };
    final reduced = prefersReducedMotion(context);
    // The opening page has the picture under the status bar, which needs
    // light icons whatever the theme.
    final lightIcons = dark || (!widget.pickerOnly && _page == 0);

    return AnimatedTheme(
      data: dark ? _darkTheme : _lightTheme,
      duration: reduced ? Duration.zero : const Duration(milliseconds: 260),
      child: Builder(builder: (context) {
        final c = context.c;
        final pick = _PickPage(
          choice: _choice,
          onPick: _pick,
          onBack: widget.pickerOnly ? _close : () => _go(0),
          onSkip: widget.pickerOnly ? null : _close,
        );
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness:
                lightIcons ? Brightness.light : Brightness.dark,
            statusBarBrightness:
                lightIcons ? Brightness.dark : Brightness.light,
            systemNavigationBarColor: c.surfaceSunken,
            systemNavigationBarIconBrightness:
                dark ? Brightness.light : Brightness.dark,
          ),
          child: PopScope(
            canPop: widget.pickerOnly || _page == 0,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop) _go(_page - 1);
            },
            child: Scaffold(
              backgroundColor: c.surfaceSunken,
              body: Column(
                children: [
                  Expanded(
                    child: widget.pickerOnly
                        ? pick
                        : PageView(
                            controller: _pages,
                            // The buttons move between pages: a swipe past
                            // the picker would say "Theme applied" with
                            // nothing applied.
                            physics: const NeverScrollableScrollPhysics(),
                            children: [
                              _IntroPage(onSkip: _close),
                              pick,
                              _DonePage(
                                mode: _controller.value,
                                onBack: () => _go(1),
                                onClose: _close,
                              ),
                            ],
                          ),
                  ),
                  SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(
                          AppSpacing.xl, AppSpacing.sm, AppSpacing.xl, AppSpacing.md),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!widget.pickerOnly) ...[
                            _Dots(count: _pageCount, index: _page),
                            const SizedBox(height: AppSpacing.xl),
                          ],
                          _PrimaryButton(label: _primaryLabel, onTap: _primary),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }),
    );
  }
}

// ─── Page 1: the opening ─────────────────────────────────────────────────────

class _IntroPage extends StatelessWidget {
  const _IntroPage({required this.onSkip});

  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final ground = c.surfaceSunken;
    // The picture takes a fixed share of the page and the words get the
    // rest, scrolling on a small phone with large text instead of spilling.
    return LayoutBuilder(
      builder: (context, box) => Column(
      children: [
        SizedBox(
          height: box.maxHeight * 0.6,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image.asset(
                WhatsNewScreen.heroAsset,
                fit: BoxFit.cover,
                alignment: const Alignment(0, -0.1),
                excludeFromSemantics: true,
              ),
              // The picture melts into the page instead of ending on an edge.
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 110,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [ground.withValues(alpha: 0), ground],
                    ),
                  ),
                ),
              ),
              Align(
                alignment: Alignment.topCenter,
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                        AppSpacing.lg, AppSpacing.xs, AppSpacing.md, 0),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            // Without this the row grows to the picture's
                            // height and the logo sits in its middle.
                            heightFactor: 1,
                            child: FittedBox(
                                fit: BoxFit.scaleDown, child: _Wordmark()),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Semantics(
                          button: true,
                          label: 'Skip',
                          excludeSemantics: true,
                          child: Pressable(
                            onTap: onSkip,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.md, vertical: 10),
                              decoration: BoxDecoration(
                                color: c.photoChip,
                                borderRadius:
                                    BorderRadius.circular(AppRadius.pill),
                              ),
                              child: Text('Skip',
                                  style: AppTypography.callout.copyWith(
                                      color: c.onPhotoChip,
                                      fontWeight: FontWeight.w700)),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: Center(
          child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.xl, 0, AppSpacing.xl, AppSpacing.xs),
          child: Column(
            children: [
              const _Eyebrow(icon: Icons.auto_awesome_outlined, label: "WHAT'S NEW"),
              const SizedBox(height: AppSpacing.sm),
              Semantics(
                header: true,
                label: 'Light or dark? Your call.',
                excludeSemantics: true,
                child: Column(
                  children: [
                    Text('Light or dark?',
                        textAlign: TextAlign.center,
                        style: AppTypography.hero.copyWith(color: c.ink)),
                    const _Stroked('Your call.'),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                'Flettra now has Dark Mode. Pick a look you love or let it '
                'match your phone.',
                textAlign: TextAlign.center,
                style: AppTypography.body.copyWith(color: c.ink2, height: 1.45),
              ),
            ],
          ),
          ),
          ),
        ),
      ],
      ),
    );
  }
}

/// The logo and name over the picture.
class _Wordmark extends StatelessWidget {
  const _Wordmark();

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Image.asset('assets/branding/logo_mark.png',
            width: 34, height: 34, excludeFromSemantics: true),
        const SizedBox(width: AppSpacing.xxs),
        Text(
          'FLETTRA',
          style: AppTypography.dmSans(
            fontSize: 19,
            fontWeight: FontWeight.w800,
            fontStyle: FontStyle.italic,
            letterSpacing: 0.6,
            color: Colors.white,
            shadows: const [Shadow(color: Color(0x66000000), blurRadius: 8)],
          ),
        ),
      ],
    );
  }
}

/// A headline line with the lime drawn through it: a highlighter stroke
/// behind the word in Daylight, an underline in Nightshift where a stroke
/// would hide a pale word. The same treatment as Home's headline.
class _Stroked extends StatelessWidget {
  const _Stroked(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: -AppSpacing.xxs,
          right: -AppSpacing.xxs,
          bottom: dark ? -2 : 3,
          height: dark ? 4 : 13,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: c.highlight,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
        Text(text,
            textAlign: TextAlign.center,
            style: AppTypography.hero.copyWith(color: c.accentText)),
      ],
    );
  }
}

/// The small spaced-out label above a headline.
class _Eyebrow extends StatelessWidget {
  const _Eyebrow({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 18, color: c.brand),
        const SizedBox(width: AppSpacing.xxs + 2),
        Text(label,
            style: AppTypography.footnote.copyWith(
                color: c.brand, fontWeight: FontWeight.w700, letterSpacing: 1.6)),
      ],
    );
  }
}

// ─── Page 2: pick a theme ────────────────────────────────────────────────────

class _PickPage extends StatelessWidget {
  const _PickPage({
    required this.choice,
    required this.onPick,
    required this.onBack,
    required this.onSkip,
  });

  final ThemeMode choice;
  final ValueChanged<ThemeMode> onPick;
  final VoidCallback onBack;

  /// Null hides Skip: there is nothing to skip to from Settings.
  final VoidCallback? onSkip;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Column(
      children: [
        _TopBar(onBack: onBack, action: onSkip == null ? null : 'Skip', onAction: onSkip),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.xl, AppSpacing.md, AppSpacing.xl, AppSpacing.xs),
            child: Column(
              children: [
                Text('Pick your theme',
                    textAlign: TextAlign.center,
                    style: AppTypography.hero.copyWith(color: c.ink, fontSize: 30)),
                const SizedBox(height: AppSpacing.xs),
                Text('Tap a theme to see how it looks.',
                    textAlign: TextAlign.center,
                    style: AppTypography.body.copyWith(color: c.ink2)),
                const SizedBox(height: AppSpacing.xl),
                const _SampleRideCard(),
                const SizedBox(height: AppSpacing.lg),
                Row(
                  children: [
                    Expanded(
                      child: _ThemeTile(
                        icon: Icons.light_mode_outlined,
                        label: 'Light',
                        selected: choice == ThemeMode.light,
                        onTap: () => onPick(ThemeMode.light),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: _ThemeTile(
                        icon: Icons.dark_mode_outlined,
                        label: 'Dark',
                        selected: choice == ThemeMode.dark,
                        onTap: () => onPick(ThemeMode.dark),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: _ThemeTile(
                        icon: Icons.smartphone_rounded,
                        label: 'System',
                        selected: choice == ThemeMode.system,
                        onTap: () => onPick(ThemeMode.system),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                Text(WhatsNewScreen.hintFor(choice),
                    textAlign: TextAlign.center,
                    style: AppTypography.callout.copyWith(color: c.ink2)),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ThemeTile extends StatelessWidget {
  const _ThemeTile({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final ink = selected ? c.brand : c.ink;
    return Semantics(
      button: true,
      selected: selected,
      label: '$label theme',
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        child: AnimatedContainer(
          duration: prefersReducedMotion(context)
              ? Duration.zero
              : const Duration(milliseconds: 180),
          height: 104,
          decoration: BoxDecoration(
            color: selected ? c.brandWash : c.surface,
            borderRadius: BorderRadius.circular(AppRadius.sheet),
            border: Border.all(
                color: selected ? c.brand : c.rule, width: selected ? 1.5 : 1),
          ),
          child: Stack(
            children: [
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 28, color: ink),
                    const SizedBox(height: AppSpacing.xs),
                    Text(label,
                        style: AppTypography.bodyStrong
                            .copyWith(color: ink, fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
              if (selected)
                Positioned(
                  top: AppSpacing.xs,
                  right: AppSpacing.xs,
                  child: Container(
                    width: 20,
                    height: 20,
                    decoration:
                        BoxDecoration(color: c.brand, shape: BoxShape.circle),
                    child: Icon(Icons.check_rounded, size: 14, color: c.onBrand),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A ride card with made-up details, drawn like the ones on Home, so the
/// theme being tried shows on something familiar.
class _SampleRideCard extends StatelessWidget {
  const _SampleRideCard();

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return ExcludeSemantics(
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(AppRadius.sheet),
          border: Border.all(color: c.rule),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(
              aspectRatio: 16 / 9.4,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Image.asset(WhatsNewScreen.heroAsset,
                      fit: BoxFit.cover, alignment: const Alignment(0, 0.35)),
                  Positioned(
                    top: AppSpacing.sm,
                    left: AppSpacing.sm,
                    child: _PhotoPill(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.near_me_outlined, size: 14, color: c.ink),
                          const SizedBox(width: AppSpacing.xxs),
                          Text('In Delhi', style: _pillText(c)),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    top: AppSpacing.sm,
                    right: AppSpacing.sm,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
                      decoration: BoxDecoration(
                        color: c.surface,
                        borderRadius: BorderRadius.circular(AppRadius.card),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('27',
                              style: AppTypography.title
                                  .copyWith(color: c.ink, height: 1)),
                          const SizedBox(height: 2),
                          Text('DEC',
                              style: AppTypography.caption.copyWith(
                                  color: c.brand, letterSpacing: 1.2)),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    left: AppSpacing.sm,
                    bottom: AppSpacing.sm,
                    child: _PhotoPill(
                      padding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 24,
                            height: 24,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                                color: c.brandWash, shape: BoxShape.circle),
                            child: Text('S',
                                style: AppTypography.caption
                                    .copyWith(color: c.brand)),
                          ),
                          const SizedBox(width: AppSpacing.xxs + 2),
                          Text('Sathya hosts', style: _pillText(c)),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    right: AppSpacing.sm,
                    bottom: AppSpacing.sm,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.sm, vertical: 7),
                      decoration: BoxDecoration(
                        color: c.highlight,
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                      ),
                      child: Text('5 seats left',
                          style: AppTypography.footnote.copyWith(
                              color: c.onHighlight,
                              fontWeight: FontWeight.w700)),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md, AppSpacing.md, AppSpacing.md, AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Expanded(
                        flex: 3,
                        child: Text('Ladakh Adventures',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.title.copyWith(color: c.ink)),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Expanded(
                        flex: 2,
                        child: Text.rich(
                          TextSpan(children: [
                            const TextSpan(text: '₹12,000 '),
                            TextSpan(
                                text: 'budget',
                                style: AppTypography.callout
                                    .copyWith(color: c.ink2)),
                          ]),
                          maxLines: 1,
                          textAlign: TextAlign.right,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.title.copyWith(color: c.ink),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Row(
                    children: [
                      Icon(Icons.two_wheeler_rounded, size: 18, color: c.ink2),
                      const SizedBox(width: AppSpacing.xs),
                      Flexible(
                        child: Text('Delhi',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.body.copyWith(color: c.ink2)),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      // The line gives way first, the names after it.
                      Expanded(
                        flex: 2,
                        child: SizedBox(
                          height: 8,
                          child: CustomPaint(
                              painter: _RoutePainter(color: c.brand)),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Flexible(
                        child: Text('Leh',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.body.copyWith(color: c.ink2)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static TextStyle _pillText(FlettraColors c) => AppTypography.footnote
      .copyWith(color: c.ink, fontWeight: FontWeight.w700);
}

/// A chip that sits on the sample card's photo, in the theme's own surface.
class _PhotoPill extends StatelessWidget {
  const _PhotoPill({
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
  });

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: context.c.surface.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: child,
    );
  }
}

/// The dotted line between the two places: an open ring where the ride
/// starts, a filled dot where it ends.
class _RoutePainter extends CustomPainter {
  const _RoutePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    final line = Paint()
      ..color = color.withValues(alpha: 0.55)
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(
        Offset(3, y),
        2.6,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2);
    canvas.drawCircle(Offset(size.width - 3, y), 3, Paint()..color = color);
    for (var x = 9.0; x < size.width - 8; x += 4) {
      canvas.drawLine(Offset(x, y), Offset(x + 1.2, y), line);
    }
  }

  @override
  bool shouldRepaint(_RoutePainter old) => old.color != color;
}

// ─── Page 3: where it lives ──────────────────────────────────────────────────

class _DonePage extends StatelessWidget {
  const _DonePage({
    required this.mode,
    required this.onBack,
    required this.onClose,
  });

  /// The theme that was applied, shown on the Appearance row.
  final ThemeMode mode;
  final VoidCallback onBack;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final strong = AppTypography.body
        .copyWith(color: c.ink, fontWeight: FontWeight.w700, height: 1.45);
    return Column(
      children: [
        _TopBar(onBack: onBack, action: 'Close', onAction: onClose),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.xl, AppSpacing.xl, AppSpacing.xl, AppSpacing.xs),
            child: Column(
              children: [
                _SettingsPicture(mode: mode),
                const SizedBox(height: AppSpacing.xxl),
                const _Eyebrow(
                    icon: Icons.check_circle_outline_rounded,
                    label: 'THEME APPLIED'),
                const SizedBox(height: AppSpacing.sm),
                Text('Change it anytime',
                    textAlign: TextAlign.center,
                    style: AppTypography.hero.copyWith(color: c.ink, fontSize: 30)),
                const SizedBox(height: AppSpacing.sm),
                Text.rich(
                  TextSpan(
                    children: [
                      const TextSpan(text: 'Go to '),
                      TextSpan(text: 'You', style: strong),
                      const TextSpan(text: ', open '),
                      TextSpan(text: 'Settings', style: strong),
                      const TextSpan(text: ' and tap '),
                      TextSpan(text: 'Appearance', style: strong),
                      const TextSpan(text: ' to switch themes.'),
                    ],
                  ),
                  textAlign: TextAlign.center,
                  style: AppTypography.body.copyWith(color: c.ink2, height: 1.45),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// A drawing of the Settings sheet with the Appearance row picked out. The
/// rows are the ones the real sheet has, in its order.
class _SettingsPicture extends StatelessWidget {
  const _SettingsPicture({required this.mode});

  final ThemeMode mode;

  /// How far the picked-out row reaches past the card on each side.
  static const double _reach = 10;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final modeIcon = switch (mode) {
      ThemeMode.light => Icons.light_mode_outlined,
      ThemeMode.dark => Icons.dark_mode_outlined,
      ThemeMode.system => Icons.smartphone_rounded,
    };

    Widget row(IconData icon, String label) => Padding(
          padding: const EdgeInsets.symmetric(
              horizontal: _reach + AppSpacing.lg, vertical: AppSpacing.sm + 2),
          child: Row(
            children: [
              Icon(icon, size: 22, color: c.ink2),
              const SizedBox(width: AppSpacing.sm),
              Flexible(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.body.copyWith(color: c.ink2, fontSize: 16)),
              ),
            ],
          ),
        );

    return ExcludeSemantics(
      child: Stack(
        children: [
          Positioned.fill(
            left: _reach,
            right: _reach,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius: BorderRadius.circular(AppRadius.sheet),
                border: Border.all(color: c.rule),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(_reach + AppSpacing.lg,
                      AppSpacing.xs, _reach + AppSpacing.lg, AppSpacing.xs),
                  child: Row(
                    children: [
                      Icon(Icons.settings_outlined, size: 24, color: c.ink),
                      const SizedBox(width: AppSpacing.sm),
                      Flexible(
                        child: Text('Settings',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.title.copyWith(color: c.ink)),
                      ),
                    ],
                  ),
                ),
                row(Icons.support_agent_rounded, 'Help and support'),
                Container(
                  margin: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
                  padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.lg, vertical: AppSpacing.md),
                  decoration: BoxDecoration(
                    color: c.brandWash,
                    borderRadius: BorderRadius.circular(AppRadius.sheet),
                    border: Border.all(color: c.brand, width: 1.5),
                  ),
                  child: Row(
                    children: [
                      Icon(modeIcon, size: 22, color: c.brand),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text('Appearance',
                            style: AppTypography.bodyStrong.copyWith(
                                color: c.ink,
                                fontSize: 16,
                                fontWeight: FontWeight.w700)),
                      ),
                      Text(ThemeController.label(mode),
                          style: AppTypography.callout.copyWith(
                              color: c.brand, fontWeight: FontWeight.w700)),
                      const SizedBox(width: AppSpacing.xxs),
                      Icon(Icons.chevron_right_rounded, size: 20, color: c.brand),
                    ],
                  ),
                ),
                row(Icons.manage_accounts_outlined, 'Account'),
                Padding(
                  padding: const EdgeInsets.symmetric(
                      horizontal: _reach + AppSpacing.lg),
                  child: Divider(height: 1, thickness: 1, color: c.rule),
                ),
                row(Icons.auto_awesome_outlined, "What's new"),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Shared pieces ───────────────────────────────────────────────────────────

/// A round back button on the left and, when given, one word on the right.
class _TopBar extends StatelessWidget {
  const _TopBar({required this.onBack, this.action, this.onAction});

  final VoidCallback onBack;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final word = action;
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.md, AppSpacing.xs, AppSpacing.xs, 0),
        child: Row(
          children: [
            Semantics(
              button: true,
              label: 'Back',
              excludeSemantics: true,
              child: Pressable(
                onTap: onBack,
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: c.surface,
                    shape: BoxShape.circle,
                    border: Border.all(color: c.rule),
                  ),
                  child: Icon(Icons.chevron_left_rounded, size: 26, color: c.ink),
                ),
              ),
            ),
            const Spacer(),
            if (word != null)
              TextButton(
                onPressed: onAction,
                style: TextButton.styleFrom(
                  foregroundColor: c.ink,
                  minimumSize: const Size(48, 44),
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                ),
                child: Text(word,
                    style: AppTypography.bodyStrong
                        .copyWith(color: c.ink, fontWeight: FontWeight.w700)),
              ),
          ],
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
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < count; i++)
            AnimatedContainer(
              duration:
                  reduced ? Duration.zero : const Duration(milliseconds: 220),
              margin: const EdgeInsets.symmetric(horizontal: 3),
              width: i == index ? 24 : 7,
              height: 7,
              decoration: BoxDecoration(
                color: i == index ? c.brand : c.ink3.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(AppRadius.pill),
              ),
            ),
        ],
      ),
    );
  }
}

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({required this.label, required this.onTap});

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
        scale: 0.98,
        child: Container(
          height: 58,
          width: double.infinity,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: c.brand,
            borderRadius: BorderRadius.circular(AppRadius.pill),
          ),
          child: Text(label,
              style: AppTypography.heading.copyWith(
                  color: c.onBrand, fontSize: 17, fontWeight: FontWeight.w700)),
        ),
      ),
    );
  }
}
