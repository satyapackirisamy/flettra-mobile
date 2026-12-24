import 'dart:convert';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flettra_mobile/src/screens/group_live_map_screen.dart';
import 'package:flettra_mobile/src/screens/ride_talk_screen.dart';
import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/services/live_ride_session.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/theme/flettra_colors.dart';
import 'package:flettra_mobile/src/utils/ride_talk_models.dart';
import 'package:flettra_mobile/src/widgets/avatar.dart';
import 'package:flettra_mobile/src/widgets/live/film_map.dart';
import 'package:flettra_mobile/src/widgets/live/live_map_view.dart';
import 'package:flettra_mobile/src/widgets/live/live_photo_pin.dart';
import 'package:flettra_mobile/src/widgets/live/talk_ring_pin.dart';
import 'package:flettra_mobile/src/widgets/ride_talk/talking_ring.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import 'live_fakes.dart';
import 'ride_talk_fakes.dart';

/// The talking ring, everywhere it is drawn: round a face in the app, on the
/// ride talk screen, on the live map's riders strip, and as markers round a
/// rider's pin on the map itself.

const _roster = [
  {'userId': 'me-1', 'name': 'Arjun'},
  {'userId': 'kabir-1', 'name': 'Kabir'},
  {'userId': 'meera-1', 'name': 'Meera'},
];

Map<String, dynamic> _ride({String status = 'ongoing'}) => fakeRide(
      status: status,
      hostId: 'meera-1',
      passengers: const [
        {'id': 'me-1', 'name': 'Arjun Rao'},
        {'id': 'kabir-1', 'name': 'Kabir Khan'},
      ],
      extra: const {
        'driver': {'id': 'meera-1', 'name': 'Meera Nair'},
      },
    );

Map<String, dynamic> _kabirClip(String id) =>
    clipEvent(id: id, userId: 'kabir-1', name: 'Kabir');

const _kabirHasFloor = {
  'rideId': 'ride-1',
  'talking': {'userId': 'kabir-1', 'name': 'Kabir'},
};

/// The ring's painter under [finder], or null when no ring is drawn there.
TalkRingPainter? _ringOf(WidgetTester tester, Finder finder) {
  final ring = find.descendant(
      of: finder, matching: find.byKey(TalkingRing.ringKey));
  if (ring.evaluate().isEmpty) return null;
  return tester.widget<CustomPaint>(ring).painter! as TalkRingPainter;
}

/// Answers the map's own reread of the ride.
class _Server implements HttpClientAdapter {
  _Server(this.ride);

  final Map<String, dynamic> ride;

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final ok = options.uri.path == '/rides/${ride['id']}';
    return ResponseBody.fromString(
      jsonEncode(ok
          ? {'success': true, 'data': ride, 'timestamp': 'now'}
          : {'message': 'not in this test'}),
      ok ? 200 : 404,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

LiveMapMarker _pin(String id,
        {bool isMe = false, bool alert = false, String? photo}) =>
    LiveMapMarker(
      id: id,
      lat: 12.97,
      lng: 77.59,
      label: isMe ? 'You' : 'KK',
      color: isMe ? FlettraColors.light.brand : FlettraColors.light.route,
      isMe: isMe,
      alert: alert,
      photoUrl: photo,
    );

TalkClip _clip(String userId, String name) => TalkClip(
      id: 'clip-$userId',
      rideId: 'ride-1',
      userId: userId,
      name: name,
      duration: const Duration(seconds: 3),
      audio: Uint8List(32),
      levels: const [0.4],
      sentAt: DateTime(2026, 12, 20, 10),
      replay: false,
    );

Future<ui.Image> _draw(TalkRingPinSpec spec, int frame) {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  paintTalkRing(canvas, spec, frame);
  final side = spec.box.ceil();
  return recorder.endRecording().toImage(side, side);
}

/// The pixel [out] whole pixels right of the middle of [img], on its middle
/// row: with a box an odd number of pixels across, exactly [out] from the
/// centre.
Future<Color> _pixel(ui.Image img, int out) async {
  final data =
      (await img.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!;
  final mid = img.width ~/ 2;
  final i = (mid * img.width + mid + out) * 4;
  return Color.fromARGB(data.getUint8(i + 3), data.getUint8(i),
      data.getUint8(i + 1), data.getUint8(i + 2));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('round a face', () {
    Future<void> pump(WidgetTester tester,
        {required bool on,
        bool reduced = false,
        ThemeData? theme,
        String? label}) async {
      await tester.pumpWidget(MaterialApp(
        theme: theme ?? AppTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
          child: child!,
        ),
        home: Scaffold(
          body: Center(
            child: TalkingRing(
              on: on,
              size: 40,
              semanticLabel: label,
              child: const Avatar(key: Key('face'), name: 'Kabir Khan', size: 40),
            ),
          ),
        ),
      ));
    }

    testWidgets('on air: a ring and a halo; off air: the face alone',
        (tester) async {
      await pump(tester, on: false);
      await tester.pump();
      expect(find.byKey(TalkingRing.ringKey), findsNothing);
      expect(tester.binding.transientCallbackCount, 0);

      await pump(tester, on: true);
      expect(find.byKey(TalkingRing.ringKey), findsOneWidget);
      final painter = _ringOf(tester, find.byType(TalkingRing))!;
      const c = FlettraColors.light;
      // Dark green on a light surface, a gap in the surface's own colour,
      // and the lime only as the halo's fill.
      expect(painter.ring, c.brand);
      expect(painter.ground, c.surface);
      expect(painter.halo, c.highlight);
      expect(painter.gap, 2);
      expect(painter.face, 40);
      expect(painter.beat, isNotNull);
      expect(tester.binding.transientCallbackCount, greaterThan(0));

      await pump(tester, on: false);
      expect(find.byKey(TalkingRing.ringKey), findsNothing);
      // Once the app's own theme fade (a fresh ThemeData each pump) is
      // over, nothing is left ticking: the beat stopped with the ring.
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.binding.transientCallbackCount, 0);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('the ring takes no room: the face stays where it was',
        (tester) async {
      await pump(tester, on: false);
      final before = tester.getRect(find.byKey(const Key('face')));
      final element = tester.element(find.byKey(const Key('face')));
      expect(tester.getSize(find.byType(TalkingRing)), const Size(40, 40));

      await pump(tester, on: true);
      expect(tester.getRect(find.byKey(const Key('face'))), before);
      expect(tester.getSize(find.byType(TalkingRing)), const Size(40, 40));
      // The same face, not a new one: its photo is not loaded again.
      expect(tester.element(find.byKey(const Key('face'))), same(element));
      // The halo's own layer is as big as the halo gets.
      final halo = tester.getSize(find.byKey(TalkingRing.ringKey));
      expect(halo.width, greaterThanOrEqualTo(50 * TalkRingLook.reach));
    });

    testWidgets('the halo beats every 1.3 s: out from the ring and fading',
        (tester) async {
      await pump(tester, on: true);
      final beat = _ringOf(tester, find.byType(TalkingRing))!.beat!;
      expect(tester.binding.transientCallbackCount, greaterThan(0));

      // How far round the beat it has gone since [from], 0 to 1.
      double gone(double from) => (beat.value - from + 1) % 1.0;
      final start = beat.value;
      await tester.pump(const Duration(milliseconds: 325));
      expect(gone(start), closeTo(0.25, 0.02));
      await tester.pump(const Duration(milliseconds: 325));
      expect(gone(start), closeTo(0.5, 0.02));
      // A whole beat later it is back where it was.
      await tester.pump(const Duration(milliseconds: 975));
      expect(gone(start), closeTo(0.25, 0.02));

      // Leaves the ring at 55%, reaches 1.75 times its size at nothing, and
      // eases out: most of the way there by the middle of the beat.
      final from = TalkRingLook.haloAt(0);
      final mid = TalkRingLook.haloAt(0.5);
      final to = TalkRingLook.haloAt(1);
      expect(from.scale, 1);
      expect(from.alpha, closeTo(0.55, 0.001));
      expect(to.scale, closeTo(1.75, 0.001));
      expect(to.alpha, closeTo(0, 0.001));
      expect(mid.scale, greaterThan(1.375));
      expect(mid.scale, lessThan(1.75));
      expect(TalkRingLook.period, const Duration(milliseconds: 1300));
    });

    testWidgets('only the paint changes while it beats: nothing is rebuilt',
        (tester) async {
      var builds = 0;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Center(
            child: TalkingRing(
              size: 40,
              child: Builder(builder: (context) {
                builds++;
                return const SizedBox(width: 40, height: 40);
              }),
            ),
          ),
        ),
      ));
      final built = builds;
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 65));
      }
      expect(builds, built);
    });

    testWidgets('with reduced motion: a steady ring and no ticker',
        (tester) async {
      await pump(tester, on: true, reduced: true);
      await tester.pump();
      final painter = _ringOf(tester, find.byType(TalkingRing))!;
      expect(painter.beat, isNull);
      expect(painter.ring, FlettraColors.light.brand);
      expect(tester.binding.transientCallbackCount, 0);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('reads in the dark theme too', (tester) async {
      await pump(tester, on: true, theme: AppTheme.dark);
      final painter = _ringOf(tester, find.byType(TalkingRing))!;
      const c = FlettraColors.dark;
      expect(painter.ring, c.brand);
      expect(painter.ground, c.surface);
      expect(painter.halo, c.highlight);
    });

    testWidgets('says who is talking once, not on every beat', (tester) async {
      final handle = tester.ensureSemantics();
      await pump(tester, on: false, label: 'Kabir is talking');
      expect(find.bySemanticsLabel('Kabir is talking'), findsNothing);

      await pump(tester, on: true, label: 'Kabir is talking');
      expect(find.bySemanticsLabel('Kabir is talking'), findsOneWidget);
      // A beat and a half later nothing has been said again: no announcement
      // is queued and the label is the one node it was.
      final said = <Object?>[];
      tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<dynamic>(
          SystemChannels.accessibility, (message) async => said.add(message));
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockDecodedMessageHandler<dynamic>(
              SystemChannels.accessibility, null));
      await tester.pump(const Duration(milliseconds: 1950));
      expect(said, isEmpty);
      expect(find.bySemanticsLabel('Kabir is talking'), findsOneWidget);

      await pump(tester, on: false, label: 'Kabir is talking');
      expect(find.bySemanticsLabel('Kabir is talking'), findsNothing);
      handle.dispose();
    });
  });

  group('on the ride talk screen', () {
    Future<void> open(WidgetTester tester, TalkKit kit,
        {bool reduced = false}) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      kit.setUp = (ch) => ch.roster = [..._roster];
      await kit.talk.start();
      await kit.talk.join('ride-1', ride: _ride());
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
          child: child!,
        ),
        home: RideTalkScreen(rideId: 'ride-1', ride: _ride(), talk: kit.talk),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    final kabir = find.byKey(const ValueKey('talk-rider-kabir-1'));
    final meera = find.byKey(const ValueKey('talk-rider-meera-1'));
    final nowRing = find.byKey(const Key('talk-now-face-ring'));
    final nowQuiet = find.byKey(const Key('talk-now-face-quiet'));

    talkTest('nobody talking: no ring on anyone', (tester, kit) async {
      await open(tester, kit);
      expect(kabir, findsOneWidget);
      expect(meera, findsOneWidget);
      expect(find.byKey(TalkingRing.ringKey), findsNothing);
      expect(nowRing, findsNothing);
    });

    talkTest('the rider being heard is ringed, in the row and on the card; '
        'nobody else is', (tester, kit) async {
      await open(tester, kit);
      kit.ch.receive('rideTalkClip', _kabirClip('k1'));
      await tester.pump();

      const c = FlettraColors.light;
      final inRow = _ringOf(tester, kabir)!;
      // On the page: dark green, with a gap of the page's own surface.
      expect(inRow.ring, c.brand);
      expect(inRow.ground, c.surface);
      expect(inRow.halo, c.highlight);
      expect(_ringOf(tester, meera), isNull);
      // On the dark card the ring is the lime, which reads there.
      final onCard = _ringOf(tester, nowRing)!;
      expect(onCard.ring, c.highlight);
      expect(onCard.ground, c.ink);
      expect(nowQuiet, findsNothing);
      // Two rings, both his: the row's and the card's.
      expect(find.byKey(TalkingRing.ringKey), findsNWidgets(2));
      // The row has not moved to make room.
      expect(tester.getSize(kabir), const Size(40, 40));

      // The clip ends: the ring is gone on the next frame.
      kit.audio.finishPlayback();
      await tester.pump();
      expect(find.byKey(TalkingRing.ringKey), findsNothing);
    });

    talkTest('a rider who only holds the floor gets a quiet outline, no ring',
        (tester, kit) async {
      await open(tester, kit);
      kit.ch.receive('rideTalkTalking', _kabirHasFloor);
      await tester.pump();
      expect(find.text('Kabir is talking'), findsOneWidget);
      expect(find.byKey(TalkingRing.ringKey), findsNothing);
      expect(nowQuiet, findsOneWidget);
      final outline = tester.widget<Container>(nowQuiet).decoration!
          as BoxDecoration;
      expect((outline.border! as Border).top.color,
          isNot(FlettraColors.light.highlight));
    });

    talkTest('while I talk, my own photo wears the ring and nobody else does',
        (tester, kit) async {
      await open(tester, kit);
      final gesture = await tester
          .startGesture(tester.getCenter(find.byKey(const Key('talk-button'))));
      await tester.pump();
      expect(kit.talk.micLive, isTrue);

      final mine = find.byKey(const Key('talk-now-me'));
      expect(mine, findsOneWidget);
      expect(tester.widget<Avatar>(mine).name, 'Arjun');
      expect(
          find.ancestor(of: mine, matching: nowRing), findsOneWidget);
      expect(_ringOf(tester, nowRing), isNotNull);
      expect(_ringOf(tester, kabir), isNull);
      expect(_ringOf(tester, meera), isNull);

      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byKey(TalkingRing.ringKey), findsNothing);
    });

    talkTest('a screen reader hears who is talking with the row',
        (tester, kit) async {
      final handle = tester.ensureSemantics();
      await open(tester, kit);
      expect(find.bySemanticsLabel('2 riders have ride talk on'),
          findsOneWidget);
      kit.ch.receive('rideTalkClip', _kabirClip('k1'));
      await tester.pump();
      expect(
          find.bySemanticsLabel(
              '2 riders have ride talk on. Kabir is talking'),
          findsOneWidget);
      handle.dispose();
    });

    talkTest('with reduced motion the ring is steady', (tester, kit) async {
      await open(tester, kit, reduced: true);
      kit.ch.receive('rideTalkClip', _kabirClip('k1'));
      await tester.pump();
      expect(_ringOf(tester, kabir)!.beat, isNull);
      expect(_ringOf(tester, nowRing)!.beat, isNull);
    });
  });

  group('on the live map\'s riders strip', () {
    Future<void> openMap(WidgetTester tester, TalkKit kit) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      GroupLiveMapScreen.showGoogleMap = false;
      addTearDown(() => GroupLiveMapScreen.showGoogleMap = true);
      final ride = _ride(status: 'paused');
      final session = fakeSession(
          location: FakeLocation(), channels: [], rides: () => [ride]);
      LiveRideSession.debugInstance = session;
      addTearDown(() => LiveRideSession.debugInstance = null);
      ApiService.debugAdapter = _Server(ride);
      addTearDown(() => ApiService.debugAdapter = null);
      await session.start();
      addTearDown(session.stop);

      kit.setUp = (ch) => ch.roster = [..._roster];
      await kit.talk.start();
      await kit.talk.join('ride-1', ride: _ride());
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: GroupLiveMapScreen(
          rideId: 'ride-1',
          ride: ride,
          currentUserId: 'me-1',
          session: session,
          talk: kit.talk,
        ),
      ));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> closeMap(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Finder strip(String id) => find.byKey(ValueKey('live-strip-avatar-$id'));

    talkTest('the rider being heard is ringed; the others keep their colour',
        (tester, kit) async {
      final handle = tester.ensureSemantics();
      await openMap(tester, kit);
      for (final id in ['me-1', 'kabir-1', 'meera-1']) {
        expect(strip(id), findsOneWidget);
        expect(_ringOf(tester, strip(id)), isNull, reason: id);
      }
      final before = tester.getRect(
          find.byKey(const ValueKey('live-strip-face-kabir-1')));
      expect(find.bySemanticsLabel('Kabir is talking'), findsNothing);

      kit.ch.receive('rideTalkClip', _kabirClip('k1'));
      await tester.pump();

      const c = FlettraColors.light;
      final ring = _ringOf(tester, strip('kabir-1'))!;
      expect(ring.ring, c.brand);
      // The panel's own surface shows in the gap.
      expect(ring.ground, c.surfaceRaised);
      expect(ring.halo, c.highlight);
      expect(_ringOf(tester, strip('meera-1')), isNull);
      expect(_ringOf(tester, strip('me-1')), isNull);
      // The face has not moved, and the pill above says the same name.
      expect(
          tester.getRect(
              find.byKey(const ValueKey('live-strip-face-kabir-1'))),
          before);
      expect(find.text('Kabir is talking'), findsOneWidget);
      expect(
          find.bySemanticsLabel(RegExp(r'^Kabir is talking')), findsWidgets);

      kit.audio.finishPlayback();
      await tester.pump();
      expect(find.byKey(TalkingRing.ringKey), findsNothing);
      handle.dispose();
      await closeMap(tester);
    });

    talkTest('a rider who only holds the floor is not ringed',
        (tester, kit) async {
      await openMap(tester, kit);
      kit.ch.receive('rideTalkTalking', _kabirHasFloor);
      await tester.pump();
      // The pill says he is talking; no face wears the ring yet.
      expect(find.text('Kabir is talking'), findsOneWidget);
      expect(find.byKey(TalkingRing.ringKey), findsNothing);
      await closeMap(tester);
    });

    talkTest('while I talk, my own face in the strip is ringed',
        (tester, kit) async {
      await openMap(tester, kit);
      await kit.hold(tester, const Duration(seconds: 1));
      expect(kit.talk.micLive, isTrue);
      expect(_ringOf(tester, strip('me-1')), isNotNull);
      expect(_ringOf(tester, strip('kabir-1')), isNull);
      await kit.release(tester);
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byKey(TalkingRing.ringKey), findsNothing);
      await closeMap(tester);
    });
  });

  group('round a pin on the map', () {
    const c = FlettraColors.light;

    setUp(() {
      debugClearTalkRingPins();
      LivePhotoPins.debugClear();
    });

    test('the ring is sized from the pin as it is drawn now', () async {
      final other = _pin('kabir-1');
      // Initials: 26 across, so the ring is 2 of gap and 3 of ring outside.
      var spec = talkRingSpecFor(other, c: c, pixelRatio: 2);
      expect(spec.pin, 26);
      expect(spec.outer, 13 + 2 + 3);
      expect(spec.ring, c.highlight);
      expect(spec.ground, c.surfaceRaised);
      // Mine is larger, and an alert's own ring is inside the talking ring.
      expect(talkRingSpecFor(_pin('me-1', isMe: true), c: c, pixelRatio: 2).pin,
          30);
      expect(
          talkRingSpecFor(_pin('kabir-1', alert: true), c: c, pixelRatio: 2)
              .pin,
          34);

      // Once the photo pin is ready, the ring is the photo pin's size.
      LivePhotoPins.loader =
          (url, px) => createTestImage(width: 48, height: 48);
      addTearDown(() => LivePhotoPins.loader = loadNetworkPhoto);
      final withPhoto = _pin('kabir-1', photo: 'https://cdn.test/kabir.jpg');
      expect(talkRingSpecFor(withPhoto, c: c, pixelRatio: 2).pin, 26);
      await LivePhotoPins.load(
          livePhotoSpecFor(withPhoto, c: c, pixelRatio: 2)!);
      spec = talkRingSpecFor(withPhoto, c: c, pixelRatio: 2);
      expect(spec.pin, 36);

      // On the dark map: its own lime and its own ground.
      final film =
          talkRingSpecFor(other, c: c, pixelRatio: 2, film: true);
      expect(film.ring, filmMapColors.highlight);
      expect(film.ground, filmMapGround);
    });

    test('only riders who are on air get a ring; only others get a tag',
        () async {
      final pins = [
        _pin('me-1', isMe: true),
        _pin('kabir-1'),
        _pin('meera-1'),
      ];
      final both = talkOnAir(
          playing: _clip('kabir-1', 'Kabir'), micLive: true, myId: 'me-1');

      final rings = await loadTalkRingPins(pins, both,
          c: c, pixelRatio: 2, film: false, beat: false);
      expect(rings.map((r) => r.marker.id), ['me-1', 'kabir-1']);
      final mine = rings.first, his = rings.last;
      expect(mine.tag, isNull, reason: 'my own pin has no tag');
      expect(his.tag, isNotNull);
      expect(mine.frames, hasLength(1));

      final markers = talkRingMarkers(rings,
          frame: 0, at: (m) => LatLng(m.lat, m.lng));
      expect(markers.map((m) => m.markerId.value).toSet(),
          {'talk-ring-me-1', 'talk-ring-kabir-1', 'talk-tag-kabir-1'});
      final ring = markers
          .firstWhere((m) => m.markerId.value == 'talk-ring-kabir-1');
      final tag =
          markers.firstWhere((m) => m.markerId.value == 'talk-tag-kabir-1');
      // The ring is centred on the pin and under it; the tag hangs above.
      expect(ring.anchor, const Offset(0.5, 0.5));
      expect(ring.zIndexInt, 0);
      expect(ring.position, const LatLng(12.97, 77.59));
      expect(tag.anchor, const Offset(0.5, 1));
      expect(tag.zIndexInt, greaterThan(99));
      expect(tag.position, ring.position);
      // The tag clears the ring: its pill ends above the ring's top edge.
      final spec = talkRingSpecFor(pins[1], c: c, pixelRatio: 2);
      expect(his.tag!.size.height - talkTagHeight - 2,
          greaterThanOrEqualTo(spec.outer + 4));

      // Nobody on air: nothing at all on the map.
      expect(
          await loadTalkRingPins(pins, TalkOnAir.nobody,
              c: c, pixelRatio: 2, film: false, beat: false),
          isEmpty);
      expect(
          talkRingKey(pins, TalkOnAir.nobody,
              c: c, pixelRatio: 2, film: false, beat: true),
          isEmpty);
      // A rider on air with no pin on the map: nothing either.
      expect(
          await loadTalkRingPins([pins[2]], both,
              c: c, pixelRatio: 2, film: false, beat: false),
          isEmpty);
    });

    test('ring and tag follow the pin wherever it is drawn', () async {
      final air = talkOnAir(
          playing: _clip('kabir-1', 'Kabir'), micLive: false, myId: 'me-1');
      final rings = await loadTalkRingPins([_pin('kabir-1')], air,
          c: c, pixelRatio: 2, film: false, beat: false);
      const gliding = LatLng(12.9712, 77.5921);
      final markers = talkRingMarkers(rings, frame: 0, at: (_) => gliding);
      expect(markers.map((m) => m.position).toSet(), {gliding});
    });

    test('the beat is twenty kept pictures: none is drawn twice', () async {
      final air = talkOnAir(
          playing: _clip('kabir-1', 'Kabir'), micLive: false, myId: 'me-1');
      final pins = [_pin('kabir-1')];
      final first = await loadTalkRingPins(pins, air,
          c: c, pixelRatio: 2, film: false, beat: true);
      expect(first.single.frames, hasLength(talkRingFrames));
      expect(first.single.frames.toSet(), hasLength(talkRingFrames));
      expect(talkRingCacheSize, talkRingFrames);

      // Asked again, as it is every time someone starts talking: the same
      // pictures, and nothing new drawn.
      final again = await loadTalkRingPins(pins, air,
          c: c, pixelRatio: 2, film: false, beat: true);
      for (var i = 0; i < talkRingFrames; i++) {
        expect(again.single.frames[i], same(first.single.frames[i]));
      }
      expect(again.single.tag, same(first.single.tag));
      expect(talkRingCacheSize, talkRingFrames);

      // Each frame of the beat picks its own picture, and wraps round.
      final markers = [
        for (final f in [0, 7, talkRingFrames + 7])
          talkRingMarkers(first, frame: f, at: (m) => LatLng(m.lat, m.lng))
              .firstWhere((m) => m.markerId.value == 'talk-ring-kabir-1')
              .icon,
      ];
      expect(markers[0], same(first.single.frames[0]));
      expect(markers[1], same(first.single.frames[7]));
      expect(markers[2], same(first.single.frames[7]));
    });

    test('the pictures change only with who is on air and how it looks', () {
      final pins = [_pin('me-1', isMe: true), _pin('kabir-1')];
      String key(TalkOnAir air, {bool film = false, bool beat = true}) =>
          talkRingKey(pins, air, c: c, pixelRatio: 2, film: film, beat: beat);
      final kabir = talkOnAir(
          playing: _clip('kabir-1', 'Kabir'), micLive: false, myId: 'me-1');
      final me = talkOnAir(playing: null, micLive: true, myId: 'me-1');
      expect(key(kabir), key(kabir));
      expect(key(kabir), isNot(key(me)));
      expect(key(kabir), isNot(key(kabir, film: true)));
      expect(key(kabir), isNot(key(kabir, beat: false)));
      // A pin that moves keeps its ring's pictures.
      final moved = [
        LiveMapMarker(
            id: 'kabir-1',
            lat: 13.5,
            lng: 78.1,
            label: 'KK',
            color: c.route),
      ];
      expect(
          talkRingKey(moved, kabir,
              c: c, pixelRatio: 2, film: false, beat: true),
          talkRingKey([pins[1]], kabir,
              c: c, pixelRatio: 2, film: false, beat: true));
    });

    test('the halo leaves the ring, grows to 1.75 and fades to nothing', () {
      final spec = talkRingSpecFor(_pin('kabir-1'), c: c, pixelRatio: 2);
      // Frame 0 is the ring alone: what reduced motion shows.
      expect(talkRingFrameLook(spec, 0).alpha, 0);
      final early = talkRingFrameLook(spec, 1);
      final late = talkRingFrameLook(spec, talkRingFrames - 1);
      expect(early.radius, greaterThan(spec.outer));
      expect(early.alpha, lessThan(0.55));
      expect(early.alpha, greaterThan(0.4));
      expect(late.radius, closeTo(spec.outer * 1.75, spec.outer * 0.02));
      expect(late.alpha, lessThan(0.03));
      for (var i = 2; i < talkRingFrames; i++) {
        final a = talkRingFrameLook(spec, i - 1), b = talkRingFrameLook(spec, i);
        expect(b.radius, greaterThan(a.radius));
        expect(b.alpha, lessThan(a.alpha));
      }
      // The picture has room for the halo at its widest.
      expect(spec.box, greaterThanOrEqualTo(spec.outer * 2 * 1.75));
    });

    test('nothing is painted over the pin itself', () async {
      // A 26 pt pin: clear to 12 from the middle, the gap to 15, the ring
      // to 18, and the halo beyond.
      final spec = talkRingSpecFor(_pin('kabir-1'), c: c, pixelRatio: 1);
      expect(spec.box.toInt().isOdd, isTrue);
      for (final frame in [0, 4, 12]) {
        final img = await _draw(spec, frame);
        // The middle, and right up to the pin's edge: clear.
        for (final out in [0, 6, 11]) {
          expect((await _pixel(img, out)).a, 0, reason: 'frame $frame, $out');
        }
        // The gap in the map's ground colour, then the lime ring, with no
        // see-through seam where they meet.
        expect((await _pixel(img, 13)).toARGB32(), spec.ground.toARGB32());
        expect((await _pixel(img, 14)).toARGB32(), spec.ground.toARGB32());
        expect((await _pixel(img, 15)).a, 1);
        expect((await _pixel(img, 16)).toARGB32(), spec.ring.toARGB32());
        expect((await _pixel(img, 17)).toARGB32(), spec.ring.toARGB32());
        // Outside the ring: nothing on frame 0, a see-through lime after.
        final outside = await _pixel(img, 20);
        if (frame == 0) {
          expect(outside.a, 0);
        } else {
          expect(outside.a, greaterThan(0));
          expect(outside.a, lessThan(0.56));
        }
        img.dispose();
      }
    });

    test('the tag is the app\'s words in ink, and is kept', () async {
      final spec = talkRingSpecFor(_pin('kabir-1'), c: c, pixelRatio: 2);
      final tag = await talkTagFor('Kabir is talking', spec, c: c);
      expect(tag.anchor, const Offset(0.5, 1));
      expect(tag.size.width, lessThanOrEqualTo(talkTagMaxWidth + 2));
      expect(tag.size.width, greaterThan(40));
      expect(await talkTagFor('Kabir is talking', spec, c: c), same(tag));
      expect(await talkTagFor('Meera is talking', spec, c: c),
          isNot(same(tag)));
      // On the dark map it takes that map's ink, so it is not lost on it.
      expect(await talkTagFor('Kabir is talking', spec, c: c, film: true),
          isNot(same(tag)));
      // A very long name is cut, not let run across the map.
      final long = await talkTagFor(
          '${'Kabir' * 12} is talking', spec, c: c);
      expect(long.size.width, lessThanOrEqualTo(talkTagMaxWidth + 2));
    });

    testWidgets('the beat steps about fifteen times a second, and rests on '
        'the ring alone', (tester) async {
      final pulse = TalkRingPulse(vsync: tester);
      addTearDown(pulse.dispose);
      var steps = 0;
      pulse.addListener(() => steps++);
      expect(pulse.frame, 0);
      expect(pulse.running, isFalse);

      pulse.run(true);
      // One beat, pumped at the screen's sixty frames a second.
      for (var i = 0; i < 78; i++) {
        await tester.pump(const Duration(microseconds: 16667));
      }
      expect(steps, inInclusiveRange(talkRingFrames - 1, talkRingFrames + 1));
      expect(TalkRingPulse.frameAt(Duration.zero), 0);
      expect(TalkRingPulse.frameAt(const Duration(milliseconds: 650)),
          talkRingFrames ~/ 2);
      expect(TalkRingPulse.frameAt(const Duration(milliseconds: 1300)), 0);

      await tester.pump(const Duration(milliseconds: 300));
      expect(pulse.frame, isNot(0));
      pulse.run(false);
      expect(pulse.running, isFalse);
      expect(pulse.frame, 0);
      final rested = steps;
      await tester.pump(const Duration(seconds: 2));
      expect(steps, rested);
      expect(tester.binding.transientCallbackCount, 0);
    });
  });
}
