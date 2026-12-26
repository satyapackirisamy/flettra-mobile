import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../widgets/motion.dart';

/// The tour a new rider sees once, right after their first sign-in: four
/// pages, each a picture, a small dark card to try, a two-line headline and a
/// few words. The cards are samples: the bookmark, "+ Join" and the stars
/// respond to a tap, and nothing they do is saved or sent anywhere.
///
/// [onFinish] runs for both "Skip" and "Explore rides". It marks the tour as
/// done and leaves; if it throws, the tour stays and says so.
class WelcomeTour extends StatefulWidget {
  const WelcomeTour({super.key, required this.onFinish});

  final Future<void> Function() onFinish;

  static const String rideAsset = 'assets/welcome/ride.webp';
  static const String crewAsset = 'assets/welcome/crew.webp';
  static const String markAsset = 'assets/welcome/mark.webp';
  static const String backAsset = 'assets/welcome/back.webp';

  static const String failedMessage =
      "Couldn't finish setting up. Check your connection and try again.";

  @override
  State<WelcomeTour> createState() => _WelcomeTourState();
}

/// What the card on a page lets the rider try.
enum _Try { bookmark, join, nothing, stars }

class _Step {
  const _Step({
    required this.asset,
    required this.picture,
    required this.icon,
    required this.cardTitle,
    required this.cardNote,
    required this.lineOne,
    required this.lineTwo,
    required this.body,
    required this.action,
  });

  final String asset;

  /// What the picture shows, for a screen reader.
  final String picture;

  /// The icon in the card's lime disc. Null leaves the disc out.
  final IconData? icon;
  final String cardTitle;
  final String cardNote;
  final String lineOne;

  /// The second headline line, the one with the lime drawn through it.
  final String lineTwo;
  final String body;
  final _Try action;
}

const List<_Step> _steps = [
  _Step(
    asset: WelcomeTour.rideAsset,
    picture: 'Riders on a hill road through tea estates',
    icon: Icons.route_rounded,
    cardTitle: 'Chennai to Munnar',
    cardNote: '3 days · 4 spots left',
    lineOne: 'Your next ride',
    lineTwo: 'starts here.',
    body: 'Join a ride from your city or create one and invite friends. '
        'Tap the bookmark to save this one.',
    action: _Try.bookmark,
  ),
  _Step(
    asset: WelcomeTour.crewAsset,
    picture: 'Riders laughing over tea at a hillside stall',
    icon: Icons.group_outlined,
    cardTitle: 'Chennai Riders',
    cardNote: '128 riders · Weekend rides',
    lineOne: 'Meet your',
    lineTwo: 'riding crew.',
    body: 'Join a Circle for riders who share your routes or interests. '
        'Pick a meeting spot and plan your next weekend together.',
    action: _Try.join,
  ),
  _Step(
    asset: WelcomeTour.markAsset,
    picture: 'Two riders on a winding road between green hills',
    icon: Icons.flag_outlined,
    cardTitle: 'First ride stamp',
    cardNote: '3 days · +250 Compass points',
    lineOne: 'Every ride',
    lineTwo: 'leaves a mark.',
    body: 'Check your kilometres in You, collect Ride Passport stamps and '
        'see where your Compass points put you on the leaderboard.',
    action: _Try.nothing,
  ),
  _Step(
    asset: WelcomeTour.backAsset,
    picture: 'A rider waving to a friend riding up at sunset',
    icon: null,
    cardTitle: 'Rate your host',
    cardNote: 'Try the stars',
    lineOne: 'Who had',
    lineTwo: 'your back?',
    body: 'After a ride, rate your companions and leave a review. '
        'A detail like “waited at every turn” helps others choose a crew.',
    action: _Try.stars,
  ),
];

class _WelcomeTourState extends State<WelcomeTour> {
  final PageController _pages = PageController();
  int _page = 0;
  bool _busy = false;
  bool _warmed = false;

  // What the rider has tried on the sample cards. Kept only while the tour
  // is open.
  bool _saved = false;
  bool _joined = false;
  int _stars = 0;

  bool get _last => _page == _steps.length - 1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_warmed) return;
    _warmed = true;
    // So the next page's picture is there when the page slides in.
    for (final step in _steps.skip(1)) {
      precacheImage(AssetImage(step.asset), context);
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _go(int page) {
    if (page < 0 || page >= _steps.length) return;
    if (prefersReducedMotion(context)) {
      _pages.jumpToPage(page);
    } else {
      _pages.animateToPage(page,
          duration: AppDuration.slow, curve: Curves.easeOutCubic);
    }
  }

  Future<void> _finish() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.onFinish();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(WelcomeTour.failedMessage)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _trailing(_Try action) => switch (action) {
        _Try.bookmark => _BookmarkButton(
            saved: _saved,
            onTap: () => setState(() => _saved = !_saved),
          ),
        _Try.join => _JoinButton(
            joined: _joined,
            onTap: () => setState(() => _joined = !_joined),
          ),
        _Try.stars => _Stars(
            value: _stars,
            onChanged: (v) => setState(() => _stars = v == _stars ? 0 : v),
          ),
        _Try.nothing => const SizedBox.shrink(),
      };

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final media = MediaQuery.of(context);
    final height = media.size.height;
    final narrow = media.size.width < 360;
    final bottomRoom = media.padding.bottom + _bottomRowRoom;
    // The picture takes a little under half of a tall phone. On a shorter
    // one, or with larger text, it gives way so the words still fit.
    final textScale =
        (media.textScaler.scale(100) / 100).clamp(1.0, 1.5).toDouble();
    final wordsRoom = _wordsHeight * textScale;
    final fits =
        height - bottomRoom - _cardHeight / 2 - wordsRoom - _minTopGap;
    // Never less than about a quarter of the screen: past that the words
    // scroll instead.
    final sheetTop =
        math.min(height * 0.48, math.max(height * 0.28, fits)).roundToDouble();
    final topGap =
        (height - bottomRoom - _cardHeight / 2 - sheetTop - wordsRoom)
            .clamp(_minTopGap, _maxTopGap)
            .toDouble();

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: PopScope(
        canPop: _page == 0,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _go(_page - 1);
        },
        child: Scaffold(
          backgroundColor: c.surface,
          body: Stack(
            children: [
              PageView.builder(
                controller: _pages,
                itemCount: _steps.length,
                onPageChanged: (i) => setState(() => _page = i),
                itemBuilder: (context, i) => _StepPage(
                  step: _steps[i],
                  sheetTop: sheetTop,
                  topGap: topGap,
                  bottomRoom: bottomRoom,
                  trailing: _trailing(_steps[i].action),
                ),
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                        AppSpacing.xl, AppSpacing.xs, AppSpacing.lg, 0),
                    child: SizedBox(
                      height: 44,
                      child: Row(
                        children: [
                          const Expanded(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              heightFactor: 1,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: _Brand(),
                              ),
                            ),
                          ),
                          if (!_last) ...[
                            const SizedBox(width: AppSpacing.sm),
                            _SkipPill(onTap: _busy ? null : _finish),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                        narrow ? AppSpacing.md : AppSpacing.xl,
                        AppSpacing.sm,
                        narrow ? AppSpacing.md : AppSpacing.xl,
                        AppSpacing.lg),
                    child: Row(
                      children: [
                        if (_page > 0) ...[
                          _BackButton(onTap: () => _go(_page - 1)),
                          SizedBox(width: narrow ? 10 : 14),
                        ],
                        _Dots(count: _steps.length, index: _page),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: _NextButton(
                              label: _last ? 'Explore rides' : 'Next',
                              busy: _busy,
                              compact: narrow,
                              onTap: _last ? _finish : () => _go(_page + 1),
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
      ),
    );
  }
}

/// Height of the bottom row with its padding, above the phone's own inset.
const double _bottomRowRoom = AppSpacing.sm + _NextButton.height + AppSpacing.lg;

const double _cardHeight = 72;

/// Room the headline and four lines of words need at the standard text size.
const double _wordsHeight = 218;
const double _minTopGap = 22;
const double _maxTopGap = 62;

// ─── One page ────────────────────────────────────────────────────────────────

class _StepPage extends StatelessWidget {
  const _StepPage({
    required this.step,
    required this.sheetTop,
    required this.topGap,
    required this.bottomRoom,
    required this.trailing,
  });

  final _Step step;

  /// Where the white sheet starts, from the top of the screen.
  final double sheetTop;

  /// Space between the card and the headline.
  final double topGap;

  /// Room kept clear at the bottom for the back button, dots and Next.
  final double bottomRoom;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Stack(
      children: [
        // The picture runs on behind the sheet's rounded corners.
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: sheetTop + AppRadius.feature + AppSpacing.xs,
          child: Semantics(
            container: true,
            image: true,
            label: step.picture,
            child: Image.asset(step.asset,
                fit: BoxFit.cover, excludeFromSemantics: true),
          ),
        ),
        // A little shade so the logo and Skip read on a bright sky.
        const Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: 150,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x59000000), Color(0x00000000)],
                ),
              ),
            ),
          ),
        ),
        Positioned(
          top: sheetTop,
          left: 0,
          right: 0,
          bottom: 0,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(AppRadius.feature)),
            ),
          ),
        ),
        Positioned(
          top: sheetTop + _cardHeight / 2,
          left: 0,
          right: 0,
          bottom: bottomRoom,
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(28, topGap, 28, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  label: '${step.lineOne} ${step.lineTwo}',
                  excludeSemantics: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(step.lineOne, style: _headline(c)),
                      ),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: _Marked(step.lineTwo),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                Text(
                  step.body,
                  style: AppTypography.dmSans(
                    fontSize: 16,
                    fontWeight: FontWeight.w400,
                    height: 1.55,
                    color: c.ink2,
                  ),
                ),
              ],
            ),
          ),
        ),
        Positioned(
          top: sheetTop - _cardHeight / 2,
          left: AppSpacing.lg,
          right: AppSpacing.lg,
          child: _SampleCard(step: step, trailing: trailing),
        ),
      ],
    );
  }
}

TextStyle _headline(FlettraColors c) => AppTypography.dmSans(
      fontSize: 41,
      fontWeight: FontWeight.w800,
      height: 1.1,
      letterSpacing: -1.4,
      color: c.ink,
    );

/// The second headline line with the lime drawn through it: a highlighter
/// stroke behind the words in Daylight, an underline in Nightshift where a
/// stroke would hide pale words. The same treatment as Home's headline.
class _Marked extends StatelessWidget {
  const _Marked(this.text);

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
          bottom: dark ? -3 : 2,
          height: dark ? 4 : 13,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: c.highlight,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
        Text(text, style: _headline(c)),
      ],
    );
  }
}

// ─── The dark card ───────────────────────────────────────────────────────────

class _SampleCard extends StatelessWidget {
  const _SampleCard({required this.step, required this.trailing});

  final _Step step;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final icon = step.icon;
    // The card has a fixed height, so very large text stops growing here.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Container(
        height: _cardHeight,
        padding: const EdgeInsets.only(left: 14, right: AppSpacing.xs),
        decoration: BoxDecoration(
          color: c.strong,
          borderRadius: BorderRadius.circular(18),
          boxShadow: const [
            BoxShadow(
                color: Color(0x33000000),
                blurRadius: 24,
                offset: Offset(0, 10)),
          ],
        ),
        child: Row(
          children: [
            if (icon != null) ...[
              Container(
                width: 40,
                height: 40,
                decoration:
                    BoxDecoration(color: c.highlight, shape: BoxShape.circle),
                child: Icon(icon, size: 21, color: c.onHighlight),
              ),
              const SizedBox(width: 14),
            ] else
              const SizedBox(width: 6),
            Expanded(
              // Read as one line, apart from the picture behind the card.
              child: Semantics(
                container: true,
                label: '${step.cardTitle}. ${step.cardNote}',
                excludeSemantics: true,
                child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      step.cardTitle,
                      maxLines: 1,
                      style: AppTypography.dmSans(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          color: c.onStrong),
                    ),
                  ),
                  const SizedBox(height: 2),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      step.cardNote,
                      maxLines: 1,
                      style: AppTypography.dmSans(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: c.onStrong.withValues(alpha: 0.68)),
                    ),
                  ),
                ],
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            trailing,
          ],
        ),
      ),
    );
  }
}

class _BookmarkButton extends StatelessWidget {
  const _BookmarkButton({required this.saved, required this.onTap});

  final bool saved;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      label: saved ? 'Saved. Tap to remove' : 'Save this ride',
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        scale: 0.88,
        child: SizedBox(
          width: 48,
          height: 48,
          child: Icon(
            saved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
            size: 25,
            color: c.highlight,
          ),
        ),
      ),
    );
  }
}

class _JoinButton extends StatelessWidget {
  const _JoinButton({required this.joined, required this.onTap});

  final bool joined;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      label: joined ? 'Joined. Tap to leave' : 'Join this Circle',
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        scale: 0.94,
        child: Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (joined) ...[
                Icon(Icons.check_rounded, size: 17, color: c.highlight),
                const SizedBox(width: 3),
              ],
              // Lime as words is fine here: the card is dark in both themes.
              Text(
                joined ? 'Joined' : '+ Join',
                style: AppTypography.dmSans(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: c.highlight),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Stars extends StatelessWidget {
  const _Stars({required this.value, required this.onChanged});

  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var n = 1; n <= 5; n++)
          Semantics(
            button: true,
            selected: n <= value,
            label: n == 1 ? '1 star' : '$n stars',
            excludeSemantics: true,
            child: Pressable(
              onTap: () => onChanged(n),
              scale: 0.85,
              child: SizedBox(
                width: 29,
                height: 48,
                child: Icon(
                  n <= value ? Icons.star_rounded : Icons.star_border_rounded,
                  size: 24,
                  color: n <= value ? c.highlight : c.onStrong,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

// ─── Fixed pieces ────────────────────────────────────────────────────────────

/// The flat lime F and the wordmark, written straight on the picture.
class _Brand extends StatelessWidget {
  const _Brand();

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      label: 'Flettra',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CustomPaint(
            size: const Size(23, 22),
            painter: _FMarkPainter(c.highlight),
          ),
          const SizedBox(width: 6),
          Text(
            'FLETTRA',
            style: AppTypography.dmSans(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              fontStyle: FontStyle.italic,
              letterSpacing: 0.6,
              color: c.onPhotoChip,
              shadows: const [Shadow(color: Color(0x66000000), blurRadius: 8)],
            ),
          ),
        ],
      ),
    );
  }
}

/// A leaning F in two pieces: the top bar, and the stem with its arm.
class _FMarkPainter extends CustomPainter {
  const _FMarkPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // Drawn upright on a 100 × 100 grid, then leaned to the right.
    const lean = 0.30;
    Offset p(double x, double y) => Offset(
        (x + (100 - y) * lean) / (100 + 100 * lean) * size.width,
        y / 100 * size.height);
    Path shape(List<Offset> points) => Path()..addPolygon(points, true);

    final paint = Paint()
      ..color = color
      ..isAntiAlias = true;
    canvas
      ..drawPath(
          shape([p(8, 6), p(100, 6), p(100, 34), p(8, 34)]), paint)
      ..drawPath(
          shape([
            p(8, 44),
            p(76, 44),
            p(76, 68),
            p(40, 68),
            p(40, 96),
            p(8, 96),
          ]),
          paint);
  }

  @override
  bool shouldRepaint(_FMarkPainter oldDelegate) => oldDelegate.color != color;
}

class _SkipPill extends StatelessWidget {
  const _SkipPill({required this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      label: 'Skip the tour',
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        child: Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: c.photoChip,
            borderRadius: BorderRadius.circular(AppRadius.pill),
          ),
          child: Text(
            'Skip',
            style: AppTypography.dmSans(
                fontSize: 14, fontWeight: FontWeight.w700, color: c.onPhotoChip),
          ),
        ),
      ),
    );
  }
}

class _BackButton extends StatelessWidget {
  const _BackButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      label: 'Back',
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        child: Container(
          width: 44,
          height: 44,
          decoration:
              BoxDecoration(color: c.surfaceSunken, shape: BoxShape.circle),
          child: Icon(Icons.chevron_left_rounded, size: 26, color: c.ink),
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
              duration: reduced ? Duration.zero : AppDuration.base,
              margin: EdgeInsets.only(left: i == 0 ? 0 : 10),
              width: i == index ? 30 : 8,
              height: 8,
              decoration: BoxDecoration(
                color: i == index ? c.brand : c.ink3.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(AppRadius.pill),
              ),
            ),
        ],
      ),
    );
  }
}

class _NextButton extends StatelessWidget {
  const _NextButton({
    required this.label,
    required this.busy,
    required this.onTap,
    this.compact = false,
  });

  final String label;
  final bool busy;

  /// A narrow phone: less padding so the label keeps its size.
  final bool compact;
  final VoidCallback onTap;

  static const double height = 54;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      label: busy ? 'Getting ready' : label,
      excludeSemantics: true,
      child: Pressable(
        onTap: busy ? null : onTap,
        scale: 0.97,
        child: Container(
          height: height,
          constraints: BoxConstraints(minWidth: compact ? 112 : 144),
          padding: EdgeInsets.symmetric(horizontal: compact ? 14 : 28),
          decoration: BoxDecoration(
            color: c.highlight,
            borderRadius: BorderRadius.circular(AppRadius.pill),
          ),
          child: Center(
            widthFactor: 1,
            child: busy
                ? SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                        strokeWidth: 2.4, color: c.onHighlight),
                  )
                : FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      maxLines: 1,
                      style: AppTypography.dmSans(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: c.onHighlight),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
