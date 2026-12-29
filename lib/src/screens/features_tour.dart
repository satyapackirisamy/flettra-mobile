import 'package:flutter/material.dart';

import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../widgets/brand_wordmark.dart';
import '../widgets/motion.dart';
import '../services/usage_data.dart';

/// The "What's new" tour for clubs, offline rides, the message button and
/// chat groups, polls in chat, and Change password with update reminders: an
/// opening page and one page for each, with a small sample of the feature to
/// try on most pages.
///
/// It is a page of its own that fills the screen. Open it with
/// [showFeaturesTour].
///
/// It is drawn from the app's own theme, so a rider on Light gets the light
/// tour and a rider on Dark gets the dark one, and "System" follows the
/// phone. Nothing on these pages is saved or sent: the samples are pictures
/// that answer a tap.
class FeaturesTour extends StatefulWidget {
  const FeaturesTour({super.key});

  static const int pageCount = 6;

  /// The widest the pages are drawn, so a tablet gets a column and not a
  /// stretched phone.
  static const double maxWidth = 520;

  @override
  State<FeaturesTour> createState() => _FeaturesTourState();
}

/// Opens the tour over [context]'s screen. It comes up from the bottom like
/// the app's other full-screen tasks, and the floating live map stays off it.
Future<void> showFeaturesTour(BuildContext context) =>
    Navigator.of(context).push(slideUpRoute<void>(const FeaturesTour()));

class _FeaturesTourState extends State<FeaturesTour> {
  @override
  void initState() {
    super.initState();
    UsageData.instance.screen(UsageScreen.featuresTour);
  }

  final PageController _pages = PageController();
  int _page = 0;

  // The samples' state. It lives here so a page keeps its answer when the
  // rider swipes away and back.
  int _clubTab = 0;
  bool _liked = false;
  bool _noSignal = true;
  int _messagesTab = 1;
  int? _vote;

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

  void _skip() {
    UsageData.instance
        .count(UsageEvent.tourSkipped, {UsageDetail.page: _page + 1});
    _close();
  }

  void _finish() {
    UsageData.instance.count(UsageEvent.tourFinished);
    _close();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;

    return Scaffold(
      key: const ValueKey('features-tour-page'),
      backgroundColor: c.surfaceSunken,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: FeaturesTour.maxWidth),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg, AppSpacing.xs, AppSpacing.xs, 0),
                  child: SizedBox(
                    height: 48,
                    child: Row(
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child:
                                  BrandWordmark(color: c.ink, markSize: 28),
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        _SkipButton(onTap: _skip),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: PageView(
                    controller: _pages,
                    onPageChanged: (i) => setState(() => _page = i),
                    children: [
                      const _TourPage(
                        line: 'Six new things',
                        marked: 'to ride with.',
                        words: 'Clubs, groups and rides that work with no '
                            'signal. Swipe to try each one.',
                        sample: _IntroSample(),
                      ),
                      _TourPage(
                        line: 'Circles are now',
                        marked: 'Clubs.',
                        words: 'Each club has its own posts, rides, chat and '
                            'members. Admins pin what matters and approve who '
                            'joins.',
                        sample: _ClubSample(
                          tab: _clubTab,
                          liked: _liked,
                          onTab: (i) => setState(() => _clubTab = i),
                          onLike: () => setState(() => _liked = !_liked),
                        ),
                      ),
                      _TourPage(
                        line: 'No signal?',
                        marked: 'Your ride still opens.',
                        words: 'Open a ride once and it is kept on your phone. '
                            'Chat, hazards and packing ticks go out when '
                            'signal returns.',
                        sample: _OfflineSample(
                          noSignal: _noSignal,
                          onToggle: () =>
                              setState(() => _noSignal = !_noSignal),
                        ),
                      ),
                      _TourPage(
                        line: 'All your chats,',
                        marked: 'one tap away.',
                        words: 'The message button is on top of Rides, Feed '
                            'and Clubs. Make a private group with your buddies '
                            'under Groups.',
                        sample: _MessagesSample(
                          tab: _messagesTab,
                          onTab: (i) => setState(() => _messagesTab = i),
                        ),
                      ),
                      _TourPage(
                        line: 'Ask the group,',
                        marked: 'get an answer.',
                        words: 'Tap + in any ride, club or group chat and '
                            'choose Ask a poll. Everyone sees the count.',
                        sample: _PollSample(
                          vote: _vote,
                          onVote: (i) =>
                              setState(() => _vote = _vote == i ? null : i),
                        ),
                      ),
                      const _TourPage(
                        line: 'Your password,',
                        marked: 'in your hands.',
                        words: 'Change it any time in Settings. And when a new '
                            'version is out, Flettra tells you on the Rides '
                            'page.',
                        sample: _PasswordSample(),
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
                              label: _last ? 'Got it' : 'Next',
                              onTap: _last ? _finish : () => _go(_page + 1),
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

/// A sample in the upper part of the page, and the words below it.
class _TourPage extends StatelessWidget {
  const _TourPage({
    required this.line,
    required this.marked,
    required this.words,
    required this.sample,
  });

  final String line;
  final String marked;
  final String words;
  final Widget sample;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    // A narrow phone gets a smaller headline, so two lines stay two lines.
    final narrow = MediaQuery.sizeOf(context).width < 360;
    final headline = _headline(narrow ? 22 : 26);
    return LayoutBuilder(
      builder: (context, page) => Column(
        children: [
          // The sample takes the room the words leave. It keeps its own size
          // on a tall phone and shrinks as one piece on a short one or at
          // large text.
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, AppSpacing.sm),
              child: LayoutBuilder(
                builder: (context, box) => FittedBox(
                  fit: BoxFit.scaleDown,
                  child: SizedBox(width: box.maxWidth, child: sample),
                ),
              ),
            ),
          ),
          // The words sit just above the button on every page, so the eye
          // does not hunt for them. At the largest text they take at most
          // half the page and scroll.
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: page.maxHeight * 0.5),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg, AppSpacing.xs, AppSpacing.lg, AppSpacing.lg),
              child: Align(
                alignment: Alignment.centerLeft,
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
                          const SizedBox(height: 4),
                          _Marked(marked, style: headline),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(words,
                        style: AppTypography.dmSans(
                            fontSize: 16, height: 1.4, color: c.ink2)),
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

TextStyle _headline(double size) => AppTypography.dmSans(
      fontSize: size,
      fontWeight: FontWeight.w800,
      height: 1.12,
      letterSpacing: -0.4,
    );

/// The second headline line with the lime drawn behind it. Lime is a fill:
/// the words on it are always the dark ink made for it, in both themes.
class _Marked extends StatelessWidget {
  const _Marked(this.text, {required this.style});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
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
    fontSize: 15, fontWeight: FontWeight.w700, height: 1.25, color: c.ink);

TextStyle _note(FlettraColors c) => AppTypography.dmSans(
    fontSize: 13,
    fontWeight: FontWeight.w500,
    height: 1.3,
    color: c.ink2);

/// A card on the page: the app's own surface with a hairline around it.
class _Tile extends StatelessWidget {
  const _Tile({required this.child, this.padding});

  final Widget child;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: c.rule),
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

/// Page 1: the six new things, named.
class _IntroSample extends StatelessWidget {
  const _IntroSample();

  @override
  Widget build(BuildContext context) {
    Widget row(IconData icon, String title, String note) => Semantics(
          container: true,
          label: '$title. $note',
          excludeSemantics: true,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: _Tile(
              padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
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
        row(Icons.groups_outlined, 'Clubs', 'Posts, rides and chat'),
        row(Icons.wifi_off_rounded, 'Offline rides', 'Open with no signal'),
        row(Icons.chat_bubble_outline_rounded, 'Messages and groups',
            'One tap from anywhere'),
        row(Icons.poll_outlined, 'Polls in chat', 'Ask, and count the answers'),
        row(Icons.lock_outline_rounded, 'Change password', 'From Settings'),
        row(Icons.system_update_alt_rounded, 'Update reminders',
            'Know when a new version is out'),
      ],
    );
  }
}

/// A row of tabs drawn for a sample: the one showing sits on a raised pill.
/// Each tab is its own item for a screen reader.
class _SampleTabs extends StatelessWidget {
  const _SampleTabs({
    required this.labels,
    required this.index,
    required this.onPick,
    this.counts = const {},
  });

  final List<String> labels;
  final int index;
  final ValueChanged<int> onPick;

  /// What is unread on a tab, by its place in [labels].
  final Map<int, int> counts;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Row(
      children: [
        for (var i = 0; i < labels.length; i++)
          Expanded(
            child: Semantics(
              container: true,
              button: true,
              selected: i == index,
              label: (counts[i] ?? 0) > 0
                  ? '${labels[i]}, ${counts[i]} unread'
                  : labels[i],
              excludeSemantics: true,
              child: Pressable(
                onTap: () => onPick(i),
                child: Container(
                  key: ValueKey('tour-tab-${labels[i]}'),
                  constraints: const BoxConstraints(minHeight: 40),
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: i == index ? c.surface : Colors.transparent,
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                    border: Border.all(
                        color: i == index ? c.rule : Colors.transparent),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          labels[i],
                          style: AppTypography.dmSans(
                            fontSize: 13,
                            fontWeight:
                                i == index ? FontWeight.w700 : FontWeight.w500,
                            color: i == index ? c.ink : c.ink2,
                          ),
                        ),
                        if ((counts[i] ?? 0) > 0) ...[
                          const SizedBox(width: 6),
                          _Count(counts[i]!),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// An unread count: dark words on a lime pill, in both themes.
class _Count extends StatelessWidget {
  const _Count(this.count);

  final int count;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      constraints: const BoxConstraints(minWidth: 20),
      height: 20,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: c.highlight,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Text('$count',
          style: AppTypography.dmSans(
              fontSize: 12, fontWeight: FontWeight.w800, color: c.onHighlight)),
    );
  }
}

/// A square picture with a letter or a glyph: what a club or a group has
/// where a person has a round one.
class _Square extends StatelessWidget {
  const _Square({this.letter, this.icon});

  final String? letter;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: c.brandWash,
        borderRadius: BorderRadius.circular(AppRadius.card),
      ),
      child: icon != null
          ? Icon(icon, size: 21, color: c.brand)
          : Text(letter ?? '',
              style: AppTypography.dmSans(
                  fontSize: 17, fontWeight: FontWeight.w800, color: c.brand)),
    );
  }
}

/// Page 2: a club's page with its four tabs, and a post to like.
class _ClubSample extends StatelessWidget {
  const _ClubSample({
    required this.tab,
    required this.liked,
    required this.onTab,
    required this.onLike,
  });

  final int tab;
  final bool liked;
  final ValueChanged<int> onTab;
  final VoidCallback onLike;

  static const List<String> tabs = ['Posts', 'Rides', 'Chat', 'Members'];

  @override
  Widget build(BuildContext context) {
    final c = context.c;

    Widget said(String who, String words, {String? note}) => Semantics(
          container: true,
          label: note == null ? '$who: $words' : '$who, $note: $words',
          excludeSemantics: true,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: _Tile(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(note == null ? who : '$who · $note', style: _note(c)),
                  const SizedBox(height: 2),
                  Text(words,
                      style: _title(c).copyWith(fontWeight: FontWeight.w500)),
                ],
              ),
            ),
          ),
        );

    final List<Widget> body = switch (tab) {
      1 => [
          said('Sunday, 5:30 am', 'Kotagiri loop', note: '8 going'),
          said('12 January', 'Ooty night ride', note: '5 going'),
        ],
      2 => [
          said('Meera', 'Parking is behind the bakery'),
          said('Kabir', 'Noted, see you all there'),
        ],
      3 => [
          said('Arjun', '42 members', note: 'Owner'),
          said('Meera', 'Approves who joins', note: 'Admin'),
        ],
      _ => [
          said('Meera', 'Helmet and gloves on every ride.',
              note: 'Admin, pinned'),
          Semantics(
            container: true,
            button: true,
            label: liked
                ? 'Kabir: Kotagiri this Sunday? 7 likes, you like this. Tap to undo'
                : 'Kabir: Kotagiri this Sunday? 6 likes. Like',
            excludeSemantics: true,
            child: Pressable(
              onTap: onLike,
              child: _Tile(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Kabir', style: _note(c)),
                    const SizedBox(height: 2),
                    Text('Kotagiri this Sunday?',
                        style: _title(c).copyWith(fontWeight: FontWeight.w500)),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Icon(
                          liked
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          size: 20,
                          color: liked ? c.bad : c.ink2,
                        ),
                        const SizedBox(width: 6),
                        Text(liked ? '7' : '6', style: _note(c)),
                        const SizedBox(width: AppSpacing.md),
                        Icon(Icons.mode_comment_outlined,
                            size: 18, color: c.ink2),
                        const SizedBox(width: 6),
                        Text('3', style: _note(c)),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          container: true,
          label: 'Sample club: Nilgiri Riders, 42 members',
          excludeSemantics: true,
          child: Row(
            children: [
              const _Square(letter: 'N'),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Nilgiri Riders', style: _title(c)),
                    Text('42 members', style: _note(c)),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        _SampleTabs(labels: tabs, index: tab, onPick: onTab),
        const SizedBox(height: AppSpacing.xs),
        ...body,
      ],
    );
  }
}

/// Page 3: a ride kept on the phone, and a message that waits for signal.
class _OfflineSample extends StatelessWidget {
  const _OfflineSample({required this.noSignal, required this.onToggle});

  final bool noSignal;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          container: true,
          label: 'Sample ride: Chennai to Kanthalloor, Saturday 4 am, '
              '6 riding. Saved for offline',
          excludeSemantics: true,
          child: _Tile(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Chennai to Kanthalloor', style: _title(c)),
                Text('Sat 4:00 am · 6 riding', style: _note(c)),
                const SizedBox(height: AppSpacing.xs),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: c.highlight,
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.download_done_rounded,
                          size: 16, color: c.onHighlight),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text('Saved for offline',
                            style: AppTypography.dmSans(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: c.onHighlight)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Semantics(
          container: true,
          button: true,
          enabled: true,
          toggled: noSignal,
          label: 'No signal',
          excludeSemantics: true,
          child: Pressable(
            onTap: onToggle,
            child: _Tile(
              padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md, vertical: AppSpacing.sm),
              child: Row(
                children: [
                  Icon(noSignal ? Icons.wifi_off_rounded : Icons.wifi_rounded,
                      size: 20, color: c.ink),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(child: Text('No signal', style: _title(c))),
                  const SizedBox(width: AppSpacing.sm),
                  _Switch(on: noSignal),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Semantics(
          container: true,
          label: noSignal
              ? 'Your message: Fuel at Udumalpet, last pump. Waiting to send'
              : 'Your message: Fuel at Udumalpet, last pump. Sent',
          excludeSemantics: true,
          child: _Tile(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Fuel at Udumalpet, last pump',
                    style: _title(c).copyWith(fontWeight: FontWeight.w500)),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Icon(
                      noSignal
                          ? Icons.schedule_rounded
                          : Icons.done_all_rounded,
                      size: 16,
                      color: noSignal ? c.ink2 : c.brand,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        noSignal ? 'Waiting to send' : 'Sent',
                        style: _note(c).copyWith(
                          color: noSignal ? c.ink2 : c.brand,
                          fontWeight:
                              noSignal ? FontWeight.w500 : FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Page 4: the message button, and the two lists behind it.
class _MessagesSample extends StatelessWidget {
  const _MessagesSample({required this.tab, required this.onTab});

  final int tab;
  final ValueChanged<int> onTab;

  static const List<String> tabs = ['Messages', 'Groups'];

  @override
  Widget build(BuildContext context) {
    final c = context.c;

    Widget round(IconData icon, {int count = 0}) => Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: c.surface,
                shape: BoxShape.circle,
                border: Border.all(color: c.rule),
              ),
              child: Icon(icon, size: 21, color: c.ink),
            ),
            if (count > 0)
              Positioned(right: -4, top: -4, child: _Count(count)),
          ],
        );

    Widget chat({
      required Widget picture,
      required String name,
      required String last,
      required int unread,
      required String spoken,
    }) =>
        Semantics(
          container: true,
          label: spoken,
          excludeSemantics: true,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: _Tile(
              child: Row(
                children: [
                  picture,
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _title(c)),
                        Text(last,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _note(c)),
                      ],
                    ),
                  ),
                  if (unread > 0) ...[
                    const SizedBox(width: AppSpacing.xs),
                    _Count(unread),
                  ],
                ],
              ),
            ),
          ),
        );

    Widget person(String letter) => Container(
          width: 40,
          height: 40,
          alignment: Alignment.center,
          decoration:
              BoxDecoration(color: c.brandWash, shape: BoxShape.circle),
          child: Text(letter,
              style: AppTypography.dmSans(
                  fontSize: 16, fontWeight: FontWeight.w800, color: c.brand)),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          container: true,
          label: 'The message button, beside the bell: 2 unread chats',
          excludeSemantics: true,
          child: Row(
            children: [
              Expanded(
                child: Text('Top of Rides, Feed and Clubs', style: _note(c)),
              ),
              round(Icons.chat_bubble_outline_rounded, count: 2),
              const SizedBox(width: AppSpacing.xs),
              round(Icons.notifications_none_rounded),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        _SampleTabs(
          labels: tabs,
          index: tab,
          onPick: onTab,
          counts: const {0: 1, 1: 1},
        ),
        const SizedBox(height: AppSpacing.xs),
        if (tab == 0) ...[
          chat(
            picture: person('A'),
            name: 'Arjun',
            last: 'Are you bringing the tool kit?',
            unread: 2,
            spoken: 'Arjun, 2 unread. Are you bringing the tool kit?',
          ),
          chat(
            picture: person('S'),
            name: 'Sana',
            last: 'You: Thanks, got it',
            unread: 0,
            spoken: 'Sana. You: Thanks, got it',
          ),
        ] else ...[
          chat(
            picture: const _Square(icon: Icons.groups_rounded),
            name: 'Sunday breakfast gang',
            last: "Meera: Idli at Murugan's?",
            unread: 3,
            spoken:
                "Sunday breakfast gang, group, 3 unread. Meera: Idli at Murugan's?",
          ),
          chat(
            picture: const _Square(icon: Icons.groups_rounded),
            name: 'Spiti 2027 planning',
            last: 'You: Dates locked for June',
            unread: 0,
            spoken: 'Spiti 2027 planning, group. You: Dates locked for June',
          ),
        ],
      ],
    );
  }
}

/// Page 5: a poll in a chat, to vote in.
class _PollSample extends StatelessWidget {
  const _PollSample({required this.vote, required this.onVote});

  /// The answer picked: 0 or 1, or null before a vote.
  final int? vote;
  final ValueChanged<int> onVote;

  static const List<String> answers = ["I'm in", 'I have other plans'];
  static const List<int> others = [3, 1];

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return _Tile(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            container: true,
            label: 'Sample poll. Arjun asked: Anybody up for the Yelagiri ride?',
            excludeSemantics: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.poll_outlined, size: 18, color: c.ink2),
                    const SizedBox(width: 6),
                    Flexible(
                        child: Text('Poll · Arjun asked', style: _note(c))),
                  ],
                ),
                const SizedBox(height: 4),
                Text('Anybody up for the Yelagiri ride?', style: _title(c)),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          for (var i = 0; i < answers.length; i++)
            Semantics(
              container: true,
              button: true,
              enabled: true,
              checked: vote == i,
              label: '${answers[i]}, ${others[i] + (vote == i ? 1 : 0)} '
                  '${others[i] + (vote == i ? 1 : 0) == 1 ? 'vote' : 'votes'}',
              excludeSemantics: true,
              child: Pressable(
                onTap: () => onVote(i),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 44),
                  margin: const EdgeInsets.only(top: 6),
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                  decoration: BoxDecoration(
                    color: vote == i ? c.brandWash : c.surfaceSunken,
                    borderRadius: BorderRadius.circular(AppRadius.card),
                    border: Border.all(color: vote == i ? c.brand : c.rule),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        vote == i
                            ? Icons.check_circle_rounded
                            : Icons.radio_button_unchecked_rounded,
                        size: 20,
                        color: vote == i ? c.brand : c.ink2,
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Expanded(child: Text(answers[i], style: _title(c))),
                      const SizedBox(width: AppSpacing.xs),
                      Text('${others[i] + (vote == i ? 1 : 0)}',
                          style: _note(c)),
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

/// Page 6: where the password is changed, and the card that says a new
/// version is out. Pictures only: nothing here answers a tap.
class _PasswordSample extends StatelessWidget {
  const _PasswordSample();

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const _Label('You, Settings'),
        Semantics(
          container: true,
          label: 'Change password, a row in Settings',
          excludeSemantics: true,
          child: _Tile(
            padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md, vertical: AppSpacing.sm),
            child: Row(
              children: [
                Icon(Icons.lock_outline_rounded, size: 20, color: c.ink),
                const SizedBox(width: AppSpacing.xs),
                Expanded(child: Text('Change password', style: _title(c))),
                Icon(Icons.chevron_right_rounded, size: 22, color: c.ink3),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Semantics(
          container: true,
          child: Text(
            'Forgot it? "Forgot password?" on the sign-in page sends a reset '
            'link.',
            style: _note(c),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        const _Label('On the Rides page'),
        Semantics(
          container: true,
          label: 'Update available. A newer Flettra is in the store',
          excludeSemantics: true,
          child: _Tile(
            padding: const EdgeInsets.all(AppSpacing.sm),
            child: Row(
              children: [
                const _Well(Icons.system_update_alt_rounded),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Update available', style: _title(c)),
                      Text('A newer Flettra is in the store', style: _note(c)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// A small switch, drawn here so the sample needs no real control.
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
        color: on ? c.highlight : c.ink.withValues(alpha: 0.22),
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Container(
        width: 20,
        height: 20,
        decoration: BoxDecoration(
          color: on ? c.onHighlight : c.surface,
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

// ─── Fixed pieces ────────────────────────────────────────────────────────────

/// "Skip", top right on every page: a 48-point target around plain words.
class _SkipButton extends StatelessWidget {
  const _SkipButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      container: true,
      button: true,
      label: 'Skip',
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minWidth: 64, minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
          alignment: Alignment.center,
          child: Text('Skip',
              style: AppTypography.dmSans(
                  fontSize: 15, fontWeight: FontWeight.w600, color: c.ink2)),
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
      container: true,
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
