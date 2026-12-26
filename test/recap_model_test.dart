import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/services/api_recap.dart';
import 'package:flettra_mobile/src/services/api_service.dart';
import 'package:flettra_mobile/src/utils/polyline.dart';
import 'package:flettra_mobile/src/utils/recap_format.dart';
import 'package:flettra_mobile/src/widgets/recap/recap_route.dart';

class _Server implements HttpClientAdapter {
  _Server(this.body);
  final Object? body;
  final List<String> calls = [];

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    calls.add('${options.method} ${options.uri.path}');
    return ResponseBody.fromString(
        jsonEncode({'success': true, 'data': body}), 200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('RideRecap.fromJson', () {
    test('reads the full contract shape', () {
      final r = RideRecap.fromJson({
        'rideId': 'r1',
        'name': null,
        'origin': 'Chennai',
        'destination': 'Wayanad',
        'routeVia': 'Mysore',
        'routePolyline': '_p~iF~ps|U_ulLnnqC_mqNvxq`@',
        'startDate': '2026-12-12',
        'endDate': '2026-12-14',
        'days': 3,
        'distanceKm': 612.4,
        'distanceIsEstimate': false,
        'riders': [
          {
            'id': 'u2',
            'firstName': 'Priya',
            'lastName': 'S',
            'profilePicture': null,
            'isHost': false
          },
          {
            'id': 'u1',
            'firstName': 'Vikram',
            'lastName': 'Rao',
            'profilePicture': 'https://x/y.jpg',
            'isHost': true
          },
        ],
        'photos': [
          {
            'url': 'https://x/1.jpg',
            'senderId': 'u1',
            'createdAt': '2026-12-13T10:00:00Z'
          },
        ],
        'photoCount': 11,
        'spend': {'total': 18450, 'myShare': 3690.5},
      });
      expect(r.rideId, 'r1');
      expect(r.title, 'Chennai to Wayanad');
      expect(r.routeVia, 'Mysore');
      expect(r.days, 3);
      expect(r.distanceKm, closeTo(612.4, 0.001));
      expect(r.riders.first.firstName, 'Vikram', reason: 'host first');
      expect(r.host?.shortName, 'Vikram');
      expect(r.photos.single.url, 'https://x/1.jpg');
      expect(r.photoCount, 11);
      expect(r.spend?.total, 18450);
      expect(r.spend?.myShare, 3690.5);
      expect(r.startDate, DateTime(2026, 12, 12));
    });

    test('a rider with no last name keeps the first', () {
      final r = RideRecap.fromJson({
        'riders': [
          {'id': 'u1', 'firstName': 'Vikram', 'lastName': null, 'isHost': true}
        ],
        'photos': const [],
        'photoCount': 0,
      });
      expect(r.host?.name, 'Vikram');
      expect(r.photoCount, 0);
    });

    test('survives missing and null fields', () {
      final r = RideRecap.fromJson({
        'routePolyline': null,
        'days': null,
        'distanceKm': null,
        'riders': null,
        'photos': [
          null,
          7,
          {'url': ''},
          {'url': 'https://x/a.jpg'}
        ],
        'spend': null,
      }, fallbackId: 'r9');
      expect(r.rideId, 'r9');
      expect(r.title, 'Your ride');
      expect(r.days, 1);
      expect(r.distanceKm, isNull);
      expect(r.distanceIsEstimate, isFalse);
      expect(r.riders, isEmpty);
      expect(r.host, isNull);
      expect(r.photos, hasLength(1));
      expect(r.photoCount, 1, reason: 'never fewer than the photos sent');
      expect(r.spend, isNull);
      expect(r.startDate, isNull);
    });

    test('takes numbers sent as strings and ignores nonsense', () {
      final r = RideRecap.fromJson({
        'days': '0',
        'distanceKm': '88.6',
        'spend': {'total': 'abc'},
        'riders': [
          {'id': 'u', 'firstName': 'abcdef12:abcdef12:abcdef12', 'isHost': true}
        ],
      });
      expect(r.days, 1);
      expect(r.distanceKm, closeTo(88.6, 0.001));
      expect(r.spend, isNull);
      expect(r.host?.name, 'Rider', reason: 'a ciphertext name never shows');
    });

    test('a non-map body gives an empty recap, not an error', () {
      expect(RideRecap.fromJson('nope', fallbackId: 'x').rideId, 'x');
      expect(RideRecap.fromJson(null).riders, isEmpty);
    });

    test('a named ride keeps its name', () {
      expect(RideRecap.fromJson({'name': 'Ghats weekend', 'origin': 'A'}).title,
          'Ghats weekend');
      expect(RideRecap.fromJson({'origin': 'A'}).title, 'A');
    });
  });

  group('getRideRecap', () {
    setUp(() => FlutterSecureStorage.setMockInitialValues({}));
    tearDown(() => ApiService.debugAdapter = null);

    test('asks the recap endpoint and unwraps the envelope', () async {
      final server =
          _Server({'rideId': 'r1', 'origin': 'A', 'destination': 'B'});
      ApiService.debugAdapter = server;
      final r = await ApiService().getRideRecap('r1');
      expect(server.calls, ['GET /rides/r1/recap']);
      expect(r.title, 'A to B');
    });
  });

  group('format', () {
    test('Indian grouping', () {
      expect(indianNumber(0), '0');
      expect(indianNumber(612), '612');
      expect(indianNumber(1240), '1,240');
      expect(indianNumber(123456), '1,23,456');
      expect(indianNumber(12345678), '1,23,45,678');
    });

    test('rupees', () {
      expect(recapRupees(18450), '₹18,450');
      expect(recapRupees(620.5), '₹620.50');
      expect(recapRupees(150000), '₹1,50,000');
    });

    test('km rounds to whole', () {
      expect(recapKm(1611.6), '1,612');
      expect(recapKm(null), isNull);
    });

    test('date ranges', () {
      expect(recapDateRange(DateTime(2026, 12, 12), DateTime(2026, 12, 14)),
          '12 to 14 Dec 2026');
      expect(recapDateRange(DateTime(2026, 11, 28), DateTime(2026, 12, 2)),
          '28 Nov to 2 Dec 2026');
      expect(recapDateRange(DateTime(2026, 12, 30), DateTime(2027, 1, 2)),
          '30 Dec 2026 to 2 Jan 2027');
      expect(
          recapDateRange(DateTime(2026, 12, 12, 6), DateTime(2026, 12, 12, 20)),
          '12 Dec 2026');
      expect(recapDateRange(null, DateTime(2026, 12, 12)), '12 Dec 2026');
      expect(recapDateRange(null, null), isNull);
    });

    test('share text has no money and no names', () {
      final r = RideRecap.fromJson({
        'origin': 'Chennai',
        'destination': 'Wayanad',
        'days': 3,
        'distanceKm': 612,
        'riders': [
          {'id': 'u1', 'firstName': 'Vikram', 'isHost': true}
        ],
        'spend': {'total': 100, 'myShare': 20},
      });
      final text = recapShareText(r, link: 'https://flettra.com/ride/t');
      expect(
          text,
          'We rode Chennai to Wayanad on Flettra: 612 km in 3 days.\n'
          'https://flettra.com/ride/t');
      expect(text, isNot(contains('₹')));
      expect(text, isNot(contains('Vikram')));
    });
  });

  group('RecapRoutePainter', () {
    Future<void> paint(List<RoutePoint> points) async {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      RecapRoutePainter(
        points: points,
        color: const Color(0xFF1A56B8),
        startFill: const Color(0xFF12140F),
        endFill: const Color(0xFFFFFFFF),
        endStroke: const Color(0xFF12140F),
        casing: const Color(0xFFFFFFFF),
      ).paint(canvas, const Size(300, 140));
      recorder.endRecording().dispose();
    }

    test('does not throw on zero, one or many points', () async {
      await paint(const []);
      await paint(const [(lat: 13.08, lng: 80.27)]);
      await paint(const [(lat: 13.08, lng: 80.27), (lat: 13.08, lng: 80.27)]);
      await paint([
        for (var i = 0; i < 5000; i++)
          (lat: 11 + i / 5000 * 2, lng: 76 + (i % 37) / 100),
      ]);
      await paint(decodePolyline('_p~iF~ps|U_ulLnnqC_mqNvxq`@'));
    });

    test('fits the shape inside the box with its padding', () {
      final pts = decodePolyline('_p~iF~ps|U_ulLnnqC_mqNvxq`@');
      const size = Size(300, 140);
      final at = RecapRoutePainter.fit(pts, size, 20);
      expect(at, hasLength(pts.length));
      for (final o in at) {
        expect(o.dx, inInclusiveRange(20 - 0.001, 280 + 0.001));
        expect(o.dy, inInclusiveRange(20 - 0.001, 120 + 0.001));
        expect(o.dx.isFinite && o.dy.isFinite, isTrue);
      }
      // A single point sits in the middle.
      final one = RecapRoutePainter.fit(const [(lat: 1, lng: 1)], size, 20);
      expect(one.single, const Offset(150, 70));
      // A vertical line is not divided by zero.
      final line = RecapRoutePainter.fit(
          const [(lat: 1, lng: 5), (lat: 2, lng: 5)], size, 20);
      expect(line.every((o) => o.dx.isFinite && o.dy.isFinite), isTrue);
      expect(RecapRoutePainter.fit(pts, Size.zero, 20), isEmpty);
    });
  });
}
