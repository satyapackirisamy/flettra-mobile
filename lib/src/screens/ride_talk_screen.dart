import 'dart:async';

import 'package:flutter/material.dart';

import '../services/ride_talk.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/car_ride.dart';
import '../utils/ride_talk_models.dart';
import '../widgets/avatar.dart';
import '../widgets/motion.dart';
import '../widgets/ride_talk/talk_button.dart';
import '../widgets/ride_talk/talk_level_bars.dart';
import '../widgets/ride_talk/talking_ring.dart';
import '../services/usage_data.dart';

/// Ride talk: push-to-talk between the riders of a ride in progress.
///
/// Off until the rider joins. Once on, clips from the others play by
/// themselves and holding the big button records one to send. Everything it
/// shows comes from [RideTalk]; closing the screen stops the microphone (it
/// is never live without this screen) and leaves listening on.
class RideTalkScreen extends StatefulWidget {
  const RideTalkScreen({super.key, required this.rideId, this.ride, this.talk});

  final String rideId;
  final Map<String, dynamic>? ride;

  /// For tests. The app uses [RideTalk.instance].
  final RideTalk? talk;

  @override
  State<RideTalkScreen> createState() => _RideTalkScreenState();
}

class _RideTalkScreenState extends State<RideTalkScreen> {
  late final RideTalk _talk = widget.talk ?? RideTalk.instance;

  /// The service has been pointed at this ride.
  bool _ready = false;
  TalkMine _lastMine = TalkMine.idle;
  int _lastSent = 0;

  @override
  void initState() {
    super.initState();
    UsageData.instance.screen(UsageScreen.rideTalk);
    _lastMine = _talk.mine;
    _lastSent = _talk.sentCount;
    _talk.addListener(_onTalk);
    unawaited(_open());
  }

  Future<void> _open() async {
    await _talk.view(widget.rideId, ride: widget.ride);
    if (mounted) setState(() => _ready = true);
  }

  @override
  void dispose() {
    _talk.removeListener(_onTalk);
    // The microphone never outlives the screen with the talk button on it.
    _talk.screenClosed();
    super.dispose();
  }

  /// What the hand should feel without the eyes leaving the road.
  void _onTalk() {
    final mine = _talk.mine;
    if (mine != _lastMine) {
      if (mine == TalkMine.recording && _lastMine == TalkMine.waiting) {
        Haptic.success(); // your turn
      } else if (mine == TalkMine.waiting || mine == TalkMine.failed) {
        Haptic.warning();
      }
      _lastMine = mine;
    }
    if (_talk.sentCount != _lastSent) {
      if (_talk.sentCount > _lastSent) Haptic.success();
      _lastSent = _talk.sentCount;
    }
  }

  bool get _here => _talk.rideId == widget.rideId;

  String? get _rideName {
    final name = (widget.ride ?? (_here ? _talk.ride : null))?['name'];
    final s = name?.toString().trim() ?? '';
    return s.isEmpty ? null : s;
  }

  Future<void> _join() async {
    Haptic.selection();
    await _talk.join(widget.rideId, ride: widget.ride);
  }

  void _leave() {
    Haptic.selection();
    _talk.leave();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return ListenableBuilder(
      listenable: _talk,
      builder: (context, _) {
        final on = _ready && _here && _talk.joined;
        final name = _rideName;
        return Scaffold(
          backgroundColor: c.surface,
          appBar: AppBar(
            titleSpacing: 0,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Text('Ride talk',
                    style: AppTypography.heading.copyWith(color: c.ink)),
                if (name != null)
                  Text(name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.caption.copyWith(color: c.ink2)),
              ],
            ),
            centerTitle: true,
            actions: [
              if (on)
                TextButton(
                  key: const Key('talk-leave'),
                  onPressed: _leave,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(AppTouch.min, AppTouch.min),
                    foregroundColor: c.ink,
                  ),
                  child: const Text('Leave'),
                )
              else
                // Keeps the title centred when there is nothing to leave.
                const SizedBox(width: AppTouch.min),
            ],
          ),
          body: SafeArea(child: StateSwitcher(child: _body(context))),
        );
      },
    );
  }

  Widget _body(BuildContext context) {
    if (!_ready) return const SizedBox.expand(key: Key('talk-opening'));
    final talk = _talk;
    if (_here) {
      switch (talk.rideState) {
        case TalkRideState.ended:
          return const _Closed(
            key: Key('talk-closed-ended'),
            icon: Icons.flag_rounded,
            title: 'This ride has ended',
            body: 'Ride talk closes with the ride. Voice clips are not kept.',
          );
        case TalkRideState.notStarted:
          return const _Closed(
            key: Key('talk-closed-not-started'),
            icon: Icons.schedule_rounded,
            title: 'Ride talk opens when the ride starts',
            body: 'Once the ride is on the road, you can talk to the group '
                'from here.',
          );
        case TalkRideState.notMember:
          return const _Closed(
            key: Key('talk-closed-not-member'),
            icon: Icons.lock_outline_rounded,
            title: 'Ride talk is for riders in this ride',
            body: 'Join the ride to talk to the group.',
          );
        case TalkRideState.inProgress:
          break;
      }
      if (talk.joined) {
        return _On(
            key: const Key('talk-on'),
            talk: talk,
            car: isCarRide(widget.ride));
      }
    }
    return _JoinPanel(
      key: const Key('talk-join-panel'),
      onJoin: _join,
      // On for another ride: joining here turns it off there.
      elsewhere: !_here && talk.joined,
    );
  }
}

// ── Not on yet ───────────────────────────────────────────────────────────────

class _JoinPanel extends StatelessWidget {
  const _JoinPanel({super.key, required this.onJoin, required this.elsewhere});

  final VoidCallback onJoin;
  final bool elsewhere;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.xl, AppSpacing.lg, AppSpacing.xl, AppSpacing.xl),
        child: ConstrainedBox(
          constraints: BoxConstraints(
              minHeight: box.maxHeight - AppSpacing.lg - AppSpacing.xl),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 88,
                  height: 88,
                  decoration: BoxDecoration(
                      shape: BoxShape.circle, color: c.highlight),
                  child: Icon(Icons.headset_mic_rounded,
                      size: 40, color: c.onHighlight),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              Text('Talk to your ride group',
                  textAlign: TextAlign.center,
                  style: AppTypography.title.copyWith(color: c.ink)),
              const SizedBox(height: AppSpacing.xl),
              const _Point(
                icon: Icons.touch_app_rounded,
                text: 'Hold the button and speak. Riders with ride talk on '
                    'hear you when you let go.',
              ),
              const _Point(
                icon: Icons.record_voice_over_rounded,
                text: 'One rider talks at a time.',
              ),
              const _Point(
                icon: Icons.mic_none_rounded,
                text: 'The microphone is on only while you talk, and the '
                    'screen shows when it is.',
              ),
              const _Point(
                icon: Icons.timelapse_rounded,
                text: 'Clips go to the group and are gone after two minutes.',
              ),
              const _Point(
                icon: Icons.smartphone_rounded,
                text: 'Works while Flettra is open on your screen.',
              ),
              const SizedBox(height: AppSpacing.lg),
              _FillButton(
                key: const Key('talk-join'),
                label: 'Join ride talk',
                onTap: onJoin,
                tall: true,
              ),
              if (elsewhere) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'Ride talk is on for another ride. Joining here turns it '
                  'off there.',
                  key: const Key('talk-join-elsewhere'),
                  textAlign: TextAlign.center,
                  style: AppTypography.footnote.copyWith(color: c.ink2),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Point extends StatelessWidget {
  const _Point({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: c.ink2),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(text,
                style: AppTypography.body.copyWith(color: c.ink)),
          ),
        ],
      ),
    );
  }
}

/// The ride cannot have ride talk: why, and nothing to press.
class _Closed extends StatelessWidget {
  const _Closed(
      {super.key, required this.icon, required this.title, required this.body});

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                  shape: BoxShape.circle, color: c.surfaceSunken),
              child: Icon(icon, size: 32, color: c.ink2),
            ),
            const SizedBox(height: AppSpacing.md),
            Text(title,
                textAlign: TextAlign.center,
                style: AppTypography.title.copyWith(color: c.ink)),
            const SizedBox(height: AppSpacing.xs),
            Text(body,
                textAlign: TextAlign.center,
                style: AppTypography.body.copyWith(color: c.ink2)),
          ],
        ),
      ),
    );
  }
}

// ── On ───────────────────────────────────────────────────────────────────────

class _On extends StatelessWidget {
  const _On({super.key, required this.talk, this.car = false});

  final RideTalk talk;

  /// A car trip: its wording has no helmet in it.
  final bool car;

  @override
  Widget build(BuildContext context) {
    final failed = talk.mine == TalkMine.failed && talk.pending != null;
    final above = SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.md, AppSpacing.xs, AppSpacing.md, AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
              child: _OutputChip(
                  output: talk.output, car: car)),
          const SizedBox(height: AppSpacing.sm),
          if (talk.link != TalkLink.on) ...[
            _LinkBanner(talk: talk),
            const SizedBox(height: AppSpacing.sm),
          ],
          if (failed) ...[
            _FailedCard(talk: talk),
            const SizedBox(height: AppSpacing.sm),
          ],
          if (talk.mic == TalkMic.denied) ...[
            _MicCard(talk: talk),
            const SizedBox(height: AppSpacing.sm),
          ],
          if (talk.missed.isNotEmpty) ...[
            _MissedRow(talk: talk),
            const SizedBox(height: AppSpacing.sm),
          ],
          _NowCard(talk: talk),
          const SizedBox(height: AppSpacing.md),
          _Riders(talk: talk),
        ],
      ),
    );
    // The talk button stays put, outside the scrolling part, where a thumb
    // finds it without looking and a drag that starts on it scrolls nothing.
    // It is drawn smaller only when the screen leaves it no room.
    final button = FittedBox(
      fit: BoxFit.scaleDown,
      child: TalkControl(talk: talk),
    );
    return LayoutBuilder(
      builder: (context, box) {
        // A phone lying on its side on the handlebar: button beside, not
        // below.
        final sideways = box.maxWidth > box.maxHeight && box.maxHeight < 520;
        if (sideways) {
          return Row(
            children: [
              Expanded(child: above),
              SizedBox(
                width: 232,
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.xs),
                  child: Center(child: button),
                ),
              ),
            ],
          );
        }
        return Column(
          children: [
            Expanded(child: above),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: box.maxHeight * 0.74),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md, 0, AppSpacing.md, AppSpacing.sm),
                child: Center(heightFactor: 1, child: button),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// What the rider hears through. Green with a headset only when the phone
/// says one is connected.
class _OutputChip extends StatelessWidget {
  const _OutputChip({required this.output, this.car = false});

  final TalkOutput output;

  /// A car trip: no helmet to speak of.
  final bool car;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final headset = output != TalkOutput.phone;
    final label = switch (output) {
      TalkOutput.bluetooth =>
        car ? 'Bluetooth audio connected' : 'Helmet headset connected',
      TalkOutput.wired => 'Wired headset connected',
      TalkOutput.phone => 'Phone speaker',
    };
    // On Android the headset plays the clips and the phone listens: say so,
    // or a rider talks into a helmet microphone that is not being used.
    final phoneMic = output == TalkOutput.bluetooth &&
        Theme.of(context).platform == TargetPlatform.android;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          key: const Key('talk-output'),
          padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm, vertical: AppSpacing.xxs + 2),
          decoration: BoxDecoration(
            color: headset ? c.okWash : c.surfaceSunken,
            borderRadius: AppRadius.pillR,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                headset ? Icons.headset_mic_rounded : Icons.volume_up_rounded,
                size: 16,
                color: headset ? c.ok : c.ink2,
              ),
              const SizedBox(width: AppSpacing.xxs + 2),
              Flexible(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.footnote.copyWith(
                        color: c.ink, fontWeight: FontWeight.w600)),
              ),
            ],
          ),
        ),
        if (phoneMic) ...[
          const SizedBox(height: AppSpacing.xxs),
          Text("You talk through the phone's microphone",
              key: const Key('talk-output-note'),
              textAlign: TextAlign.center,
              style: AppTypography.caption.copyWith(color: c.ink2)),
        ],
      ],
    );
  }
}

/// Connecting, or no connection with a way to try now.
class _LinkBanner extends StatelessWidget {
  const _LinkBanner({required this.talk});

  final RideTalk talk;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final connecting = talk.link == TalkLink.connecting;
    return Semantics(
      liveRegion: true,
      child: Container(
        key: const Key('talk-link'),
        padding: const EdgeInsetsDirectional.only(
            start: AppSpacing.sm, end: AppSpacing.xxs),
        constraints: const BoxConstraints(minHeight: AppTouch.min),
        decoration: BoxDecoration(
          color: connecting ? c.surfaceSunken : c.warnWash,
          borderRadius: AppRadius.cardR,
        ),
        child: Row(
          children: [
            Icon(
              connecting ? Icons.sync_rounded : Icons.cloud_off_rounded,
              size: 18,
              color: connecting ? c.ink2 : c.warn,
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Text(
                connecting
                    ? 'Connecting to ride talk'
                    : 'No connection. Trying again.',
                style: AppTypography.footnote.copyWith(color: c.ink),
              ),
            ),
            if (!connecting)
              TextButton(
                key: const Key('talk-link-retry'),
                onPressed: talk.reconnect,
                style: TextButton.styleFrom(
                  minimumSize: const Size(AppTouch.min, AppTouch.min),
                  foregroundColor: c.ink,
                ),
                child: const Text('Try now'),
              )
            else
              const SizedBox(width: AppSpacing.xs),
          ],
        ),
      ),
    );
  }
}

/// "2 voice clips while you were away": offered, never played by surprise.
class _MissedRow extends StatelessWidget {
  const _MissedRow({required this.talk});

  final RideTalk talk;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final n = talk.missed.length;
    final clips = n == 1 ? '1 voice clip' : '$n voice clips';
    final line = talk.missedWhileAway
        ? '$clips while you were away'
        : '$clips from just before you joined';
    return Container(
      key: const Key('talk-missed'),
      padding: const EdgeInsetsDirectional.only(start: AppSpacing.sm),
      constraints: const BoxConstraints(minHeight: 56),
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        borderRadius: AppRadius.cardR,
        border: Border.all(color: c.rule),
      ),
      child: Row(
        children: [
          Icon(Icons.voicemail_rounded, size: 20, color: c.ink2),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Text(line,
                style: AppTypography.callout.copyWith(color: c.ink)),
          ),
          const SizedBox(width: AppSpacing.xs),
          _FillButton(
            key: const Key('talk-missed-play'),
            label: 'Play',
            onTap: () {
              Haptic.selection();
              talk.playMissed();
            },
          ),
          Semantics(
            button: true,
            label: 'Dismiss the missed clips',
            excludeSemantics: true,
            child: Pressable(
              key: const Key('talk-missed-dismiss'),
              onTap: talk.dismissMissed,
              child: SizedBox(
                width: AppTouch.min,
                height: AppTouch.min,
                child: Icon(Icons.close_rounded, size: 20, color: c.ink2),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Who is talking, on the dark card: a name, a face, and bars that move with
/// the voice. The face wears the talking ring only for a rider who is on air
/// (see [RideTalk.onAir]): one who holds the floor and has not been heard
/// yet gets a quiet outline.
class _NowCard extends StatelessWidget {
  const _NowCard({required this.talk});

  final RideTalk talk;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final muted = c.onStrong.withValues(alpha: 0.72);
    final playing = talk.playing;
    final floor = talk.floor;
    final others = talk.others.length;
    final air = talk.onAir;

    final String title;
    final String caption;
    Widget? face;
    double Function()? level;
    var live = true;

    if (talk.micLive) {
      title = 'You are talking';
      caption = 'The group hears it when you send';
      level = () => talk.micLevel.value;
      final myId = talk.myId;
      face = _Face(
        onAir: air.me,
        // This rider's own photo, ringed like anyone else's who is on air.
        // The microphone glyph only when the app does not know who they are.
        child: myId == null
            ? Container(
                width: 64,
                height: 64,
                decoration:
                    BoxDecoration(shape: BoxShape.circle, color: c.highlight),
                child: Icon(Icons.mic_rounded, size: 30, color: c.onHighlight),
              )
            : Avatar(
                key: const Key('talk-now-me'),
                name: talk.nameOf(myId),
                imageUrl: talk.photoOf(myId),
                size: 64,
              ),
      );
    } else if (playing != null) {
      title = '${playing.name} is talking';
      final waiting = talk.queued;
      final next = floor != null && floor.userId != playing.userId
          ? '${floor.name ?? 'Another rider'} is next'
          : (waiting == 0
              ? null
              : (waiting == 1 ? '1 more waiting' : '$waiting more waiting'));
      caption = [talkClock(playing.duration), if (next != null) next]
          .join(' · ');
      level = talk.playingLevel;
      face = _Face(
        onAir: air.rings(playing.userId),
        child: Avatar(
          name: playing.name,
          imageUrl: talk.photoOf(playing.userId),
          size: 64,
        ),
      );
    } else if (floor != null) {
      title = floor.line;
      caption = 'You will hear it when they let go';
      final id = floor.userId;
      face = _Face(
        // Has the floor, not heard yet: no ring.
        onAir: air.rings(id),
        child: Avatar(
          name: floor.name,
          imageUrl: id == null ? null : talk.photoOf(id),
          size: 64,
        ),
      );
    } else {
      live = false;
      title = 'Nobody is talking';
      caption = others == 0
          ? 'You can talk once another rider joins'
          : (others == 1
              ? 'Hold the button to talk to 1 rider'
              : 'Hold the button to talk to $others riders');
    }

    return ClipRRect(
      borderRadius: AppRadius.panelR,
      child: ColoredBox(
        color: c.strong,
        child: Padding(
          padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md, vertical: AppSpacing.lg),
          child: Column(
            children: [
              SizedBox(
                height: 76,
                child: Center(
                  child: face ??
                      Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: c.onStrong.withValues(alpha: 0.10),
                        ),
                        child: Icon(Icons.graphic_eq_rounded,
                            size: 28, color: muted),
                      ),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Semantics(
                liveRegion: true,
                child: Text(
                  title,
                  key: const Key('talk-now-title'),
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.title.copyWith(color: c.onStrong),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                caption,
                key: const Key('talk-now-caption'),
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.footnote.copyWith(color: muted),
              ),
              const SizedBox(height: AppSpacing.md),
              TalkLevelBars(color: c.highlight, live: live, level: level),
              if (playing != null && !talk.micLive) ...[
                const SizedBox(height: AppSpacing.xs),
                Semantics(
                  button: true,
                  label: 'Skip this clip',
                  excludeSemantics: true,
                  child: Pressable(
                    key: const Key('talk-skip'),
                    onTap: talk.skip,
                    child: Container(
                      height: AppTouch.min,
                      padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md),
                      alignment: Alignment.center,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.skip_next_rounded, size: 20, color: muted),
                          const SizedBox(width: AppSpacing.xxs),
                          Text('Skip',
                              style: AppTypography.callout.copyWith(
                                  color: c.onStrong,
                                  fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A face on the dark card. On air it wears the talking ring, lime here
/// because the card is dark, with the halo beating behind it; otherwise a
/// quiet outline of the same size, so the face never shifts.
class _Face extends StatelessWidget {
  const _Face({required this.onAir, required this.child});

  final bool onAir;
  final Widget child;

  static const double _size = 64;
  static const double _gap = 3;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    const box = _size + 2 * (_gap + TalkRingLook.width);
    if (!onAir) {
      return Container(
        key: const Key('talk-now-face-quiet'),
        width: box,
        height: box,
        padding: const EdgeInsets.all(_gap),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
              color: c.onStrong.withValues(alpha: 0.24),
              width: TalkRingLook.width),
        ),
        child: child,
      );
    }
    return SizedBox(
      width: box,
      height: box,
      child: Center(
        child: TalkingRing(
          key: const Key('talk-now-face-ring'),
          size: _size,
          gap: _gap,
          ringColor: c.highlight,
          gapColor: c.ink,
          child: child,
        ),
      ),
    );
  }
}

/// The other riders with ride talk on: faces, "+2" past five, and a count.
/// The one being heard wears the talking ring.
class _Riders extends StatelessWidget {
  const _Riders({required this.talk});

  final RideTalk talk;

  static const int _most = 5;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final riders = talk.others;
    final shown = riders.take(_most).toList();
    final extra = riders.length - shown.length;
    final line = switch (riders.length) {
      0 => 'No one else has ride talk on yet',
      1 => '${riders.first.name} has ride talk on',
      _ => '${riders.length} riders have ride talk on',
    };
    final air = talk.onAir;
    // Said with the row, once, for the face that wears the ring.
    String? talking;
    for (final r in shown) {
      talking ??= air.lineFor(r.userId);
    }
    return Semantics(
      container: true,
      label: talking == null ? line : '$line. $talking',
      excludeSemantics: true,
      child: Column(
        key: const Key('talk-riders'),
        children: [
          if (shown.isNotEmpty) ...[
            Wrap(
              alignment: WrapAlignment.center,
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                for (final r in shown)
                  TalkingRing(
                    key: ValueKey('talk-rider-${r.userId}'),
                    on: air.rings(r.userId),
                    size: 40,
                    gapColor: c.surface,
                    child: Avatar(
                      name: r.name,
                      imageUrl: talk.photoOf(r.userId),
                      size: 40,
                    ),
                  ),
                if (extra > 0)
                  Container(
                    key: const Key('talk-riders-more'),
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                        shape: BoxShape.circle, color: c.surfaceSunken),
                    child: Text('+$extra',
                        style: AppTypography.footnote.copyWith(
                            color: c.ink, fontWeight: FontWeight.w700)),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
          ],
          Text(line,
              key: const Key('talk-riders-line'),
              textAlign: TextAlign.center,
              style: AppTypography.footnote.copyWith(color: c.ink2)),
        ],
      ),
    );
  }
}

/// The microphone was refused: how to turn it on, and that listening works.
class _MicCard extends StatelessWidget {
  const _MicCard({required this.talk});

  final RideTalk talk;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      key: const Key('talk-mic-card'),
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.sm, AppSpacing.xs, AppSpacing.xs, 0),
      decoration: BoxDecoration(
        color: c.warnWash,
        borderRadius: AppRadius.cardR,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.mic_off_rounded, size: 20, color: c.warn),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text('The microphone is off for Flettra',
                    style: AppTypography.callout.copyWith(
                        color: c.ink, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 28),
            child: Text(
                'Turn it on in Settings to talk. You can still hear '
                'the others.',
                style: AppTypography.footnote.copyWith(color: c.ink)),
          ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(
              key: const Key('talk-mic-settings'),
              onPressed: talk.openMicSettings,
              style: TextButton.styleFrom(
                minimumSize: const Size(AppTouch.min, AppTouch.min),
                foregroundColor: c.ink,
              ),
              child: const Text('Open Settings'),
            ),
          ),
        ],
      ),
    );
  }
}

/// A clip that was recorded and has not gone: why, and what can be done.
class _FailedCard extends StatelessWidget {
  const _FailedCard({required this.talk});

  final RideTalk talk;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final why = switch (talk.problem) {
      TalkProblem.busy => 'Someone else was talking. It goes when they finish.',
      TalkProblem.rateLimited =>
        'Too many clips in a minute. Try again shortly.',
      TalkProblem.offline ||
      null =>
        'No connection. It goes by itself when you are back online.',
    };
    return Semantics(
      liveRegion: true,
      child: Container(
        key: const Key('talk-failed'),
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.sm, AppSpacing.xs, AppSpacing.xs, AppSpacing.xs),
        decoration: BoxDecoration(
          color: c.badWash,
          borderRadius: AppRadius.cardR,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.error_outline_rounded, size: 20, color: c.bad),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text("Your clip hasn't been sent",
                      style: AppTypography.callout.copyWith(
                          color: c.ink, fontWeight: FontWeight.w700)),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 28),
              child: Text(why,
                  key: const Key('talk-failed-why'),
                  style: AppTypography.footnote.copyWith(color: c.ink)),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  key: const Key('talk-failed-discard'),
                  onPressed: talk.discardPending,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(AppTouch.min, AppTouch.min),
                    foregroundColor: c.ink,
                  ),
                  child: const Text('Discard'),
                ),
                const SizedBox(width: AppSpacing.xxs),
                _FillButton(
                  key: const Key('talk-failed-retry'),
                  label: 'Try again',
                  onTap: talk.retrySend,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A lime-filled pill button with dark words.
class _FillButton extends StatelessWidget {
  const _FillButton(
      {super.key, required this.label, required this.onTap, this.tall = false});

  final String label;
  final VoidCallback onTap;

  /// The one main action of a panel.
  final bool tall;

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
          height: tall ? 56 : AppTouch.min - 8,
          margin: tall ? null : const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: c.highlight,
            borderRadius: AppRadius.pillR,
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: (tall ? AppTypography.bodyStrong : AppTypography.callout)
                .copyWith(color: c.onHighlight, fontWeight: FontWeight.w700),
          ),
        ),
      ),
    );
  }
}
