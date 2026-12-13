import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flettra_mobile/src/screens/group_live_map_screen.dart';
import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/services/live_ride_session.dart';
import 'package:flettra_mobile/src/services/nearby_poi_service.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/theme/flettra_colors.dart';
import 'package:flettra_mobile/src/widgets/avatar.dart';
import 'package:flettra_mobile/src/widgets/live/live_map_view.dart';
import 'package:flettra_mobile/src/widgets/live/live_photo_pin.dart';
import 'package:flettra_mobile/src/widgets/live/poi_pin.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' show BitmapDescriptor;
import 'package:shared_preferences/shared_preferences.dart';

import 'live_fakes.dart';

/// Answers the map's own reread of the ride.
class _Server implements HttpClientAdapter {
  _Server(this.ride);

  final Map<String, dynamic> ride;

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final path = options.uri.path;
    final data = path == '/rides/${ride['id']}'
        ? ride
        : path == '/places/nearby'
            ? {
                'source': 'google',
                'places': [
                  {'id': 'g:1', 'name': 'Indian Oil', 'lat': 12.01, 'lng': 77.0},
                ],
              }
            : null;
    final ok = data != null;
    return ResponseBody.fromString(
      jsonEncode(ok
          ? {'success': true, 'data': data, 'timestamp': 'now'}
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

double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

LiveMapMarker _rider({String? photo, bool isMe = false, bool alert = false}) =>
    LiveMapMarker(
      id: isMe ? 'me-1' : 'r-1',
      lat: 12.97,
      lng: 77.59,
      label: isMe ? 'You' : 'VS',
      color: isMe ? FlettraColors.light.brand : FlettraColors.light.route,
      isMe: isMe,
      alert: alert,
      photoUrl: photo,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    TestWidgetsFlutterBinding.instance.platformDispatcher
            .accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    ApiService.wakeRetryPause = Duration.zero;
    debugClearPoiPins();
    LivePhotoPins.debugClear();
  });

  tearDown(() {
    TestWidgetsFlutterBinding.instance.platformDispatcher
        .clearAccessibilityFeaturesTestValue();
    ApiService.debugAdapter = null;
    ApiService.wakeRetryPause = const Duration(seconds: 2);
    LiveRideSession.debugInstance = null;
    LivePhotoPins.loader = loadNetworkPhoto;
    LivePhotoPins.debugClear();
  });

  group('place kinds', () {
    test('all six have an icon, each its own', () {
      final cats = NearbyPoiService.categories.values.toList();
      expect(cats, hasLength(6));
      expect({for (final c in cats) c.icon}, hasLength(6));
      expect(NearbyPoiService.categories['fuel']!.icon,
          Icons.local_gas_station_rounded);
      expect(NearbyPoiService.categories['medical']!.icon,
          Icons.local_hospital_rounded);
    });

    test('white on every kind colour reads at 3:1 or better', () {
      for (final cat in NearbyPoiService.categories.values) {
        expect(
          _contrast(Color(cat.colorValue), const Color(PoiCategory.onColorValue)),
          greaterThanOrEqualTo(3),
          reason: cat.label,
        );
      }
    });

    test('one pin bitmap per look, however many places', () async {
      final fuel = NearbyPoiService.categories['fuel']!;
      final first = poiPin(fuel, pixelRatio: 3);
      for (var i = 0; i < 19; i++) {
        expect(identical(poiPin(fuel, pixelRatio: 3), first), isTrue);
      }
      expect(poiPinCacheSize, 1);
      expect(await first, isA<BitmapDescriptor>());

      // The next one ahead, another density and another kind are their own.
      poiPin(fuel, highlight: true, pixelRatio: 3);
      poiPin(fuel, pixelRatio: 2);
      poiPin(NearbyPoiService.categories['food']!, pixelRatio: 3);
      expect(poiPinCacheSize, 4);
    });

    testWidgets('chips and result rows show icons, not emoji', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _openMap(tester);
      for (final cat in NearbyPoiService.categories.values) {
        expect(find.byKey(ValueKey('poi-chip-icon-${cat.key}')), findsOneWidget);
        expect(find.text(cat.emoji), findsNothing);
      }
      final lastKnown = GroupLiveMapScreen.lastKnownPosition;
      addTearDown(() => GroupLiveMapScreen.lastKnownPosition = lastKnown);
      GroupLiveMapScreen.lastKnownPosition = () async => (lat: 12.0, lng: 77.0);
      await tester.tap(find.text('Fuel'));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Indian Oil'), findsOneWidget);
      // The chip's icon, and the row's.
      expect(find.byIcon(Icons.local_gas_station_rounded), findsNWidgets(2));
      expect(find.text('⛽'), findsNothing);
      await _closeMap(tester);
    });
  });

  group('rider photos', () {
    test('the ride gives each rider their photo', () {
      final ride = fakeRide(passengers: [
        {'id': 'me-1', 'name': 'Me Rider', 'profilePicture': 'https://cdn/me.jpg'},
        {'id': 'r-2', 'name': 'No Photo', 'profilePicture': ''},
      ], extra: {
        'driver': {'id': 'host-1', 'name': 'Vikram S', 'profilePicture': '/p/v.jpg'},
      });
      expect(LiveRideSession.photosOf(ride),
          {'me-1': 'https://cdn/me.jpg', 'host-1': '/p/v.jpg'});
      expect(Avatar.resolveUrl('/uploads/old.jpg'), isNull);
    });

    test('initials at once, the photo once it has loaded', () async {
      final photo = Completer<ui.Image>();
      final asked = <(String, int)>[];
      LivePhotoPins.loader = (url, px) {
        asked.add((url, px));
        return photo.future;
      };
      var ready = 0;
      final pins = LiveRiderPins(onPhoto: () => ready++);
      const c = FlettraColors.light;
      final m = _rider(photo: 'https://cdn/v.jpg');
      final initials = await liveInitialsPin(m, c: c, pixelRatio: 3);

      expect(await pins.pinFor(m, c: c, pixelRatio: 3), same(initials));
      // Asked again while loading: still the initials, still one fetch.
      expect(await pins.pinFor(m, c: c, pixelRatio: 3), same(initials));
      expect(asked, [('https://cdn/v.jpg', 108)]);
      expect(ready, 0);

      photo.complete(await createTestImage(width: 120, height: 160));
      await pumpEventQueue();
      expect(ready, 1);

      final now = await pins.pinFor(m, c: c, pixelRatio: 3);
      expect(now, isNot(same(initials)));
      expect(now, same(LivePhotoPins.ready(
          livePhotoSpecFor(m, c: c, pixelRatio: 3)!)));
      expect(asked, hasLength(1));
    });

    test('a photo that fails leaves the initials, and is not asked again',
        () async {
      var calls = 0;
      LivePhotoPins.loader = (url, px) async {
        calls++;
        throw Exception('404');
      };
      var ready = 0;
      final pins = LiveRiderPins(onPhoto: () => ready++);
      const c = FlettraColors.dark;
      final m = _rider(photo: 'https://cdn/gone.jpg', alert: true);
      final initials = await liveInitialsPin(m, c: c, pixelRatio: 2);

      expect(await pins.pinFor(m, c: c, pixelRatio: 2), same(initials));
      await pumpEventQueue();
      expect(ready, 0);
      expect(await pins.pinFor(m, c: c, pixelRatio: 2), same(initials));
      await pumpEventQueue();
      expect(calls, 1);
    });

    test('no photo, or the small floating window: initials only', () async {
      var calls = 0;
      LivePhotoPins.loader = (url, px) async {
        calls++;
        return createTestImage(width: 4, height: 4);
      };
      final pins = LiveRiderPins(onPhoto: () {});
      const c = FlettraColors.light;
      final bare = _rider(isMe: true);
      expect(await pins.pinFor(bare, c: c, pixelRatio: 2),
          same(await liveInitialsPin(bare, c: c, pixelRatio: 2)));
      final small = _rider(photo: 'https://cdn/v.jpg');
      expect(await pins.pinFor(small, c: c, pixelRatio: 2, compact: true),
          same(await liveInitialsPin(small, c: c, pixelRatio: 2, compact: true)));
      expect(calls, 0);
    });

    test('photo pins are a little larger, ringed in the rider colour', () {
      const c = FlettraColors.light;
      final me = livePhotoSpecFor(_rider(photo: 'u', isMe: true),
          c: c, pixelRatio: 3)!;
      final other = livePhotoSpecFor(_rider(photo: 'u', alert: true),
          c: c, pixelRatio: 3)!;
      expect(me.size, 40);
      expect(me.ring, c.brand);
      expect(other.size, 36);
      expect(other.ring, c.route);
      expect(other.alertRing, c.warnWash);
    });
  });

  testWidgets('the riders strip draws each rider with Avatar', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _openMap(tester);
    expect(find.byKey(const ValueKey('live-strip-avatar-host-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('live-strip-avatar-me-1')), findsOneWidget);
    final avatars = tester.widgetList<Avatar>(find.byType(Avatar)).toList();
    expect(avatars.map((a) => a.name), containsAll(['Vikram S', 'Me Rider']));
    expect(avatars.every((a) => a.size == 34), isTrue);

    // No photo: initials on the rider's own map colour, "You" on brand.
    const c = FlettraColors.light;
    final ids = ['host-1', 'me-1'];
    final host = tester.widget<Avatar>(
        find.byKey(const ValueKey('live-strip-face-host-1')));
    expect(host.fallbackFill, liveColorFor(c, 'host-1', ids, isMe: false));
    expect(host.fallbackText, c.onInk);
    final me =
        tester.widget<Avatar>(find.byKey(const ValueKey('live-strip-face-me-1')));
    expect(me.fallbackFill, c.brand);
    expect(me.fallbackText, c.onBrand);
    expect(me.fallbackLabel, 'You');
    final hostFace = find.descendant(
        of: find.byKey(const ValueKey('live-strip-face-host-1')),
        matching: find.text('VS'));
    expect(tester.widget<Text>(hostFace).style!.color, c.onInk);
    final fill = tester
        .widgetList<Container>(find.descendant(
            of: find.byKey(const ValueKey('live-strip-face-host-1')),
            matching: find.byType(Container)))
        .map((w) => (w.decoration as BoxDecoration?)?.color)
        .whereType<Color>();
    expect(fill, contains(liveColorFor(c, 'host-1', ids, isMe: false)));
    expect(find.descendant(
            of: find.byKey(const ValueKey('live-strip-face-me-1')),
            matching: find.text('You')),
        findsOneWidget);
    await _closeMap(tester);
  });
}

Future<void> _openMap(WidgetTester tester) async {
  GroupLiveMapScreen.showGoogleMap = false;
  addTearDown(() => GroupLiveMapScreen.showGoogleMap = true);
  final ride = fakeRide(status: 'paused');
  final session = fakeSession(
      location: FakeLocation(), channels: [], rides: () => [ride]);
  LiveRideSession.debugInstance = session;
  ApiService.debugAdapter = _Server(ride);
  await session.start();
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.light,
    home: GroupLiveMapScreen(
        rideId: 'ride-1', ride: ride, currentUserId: 'me-1', session: session),
  ));
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  addTearDown(session.stop);
}

Future<void> _closeMap(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}
