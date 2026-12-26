import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/utils/social_handles.dart';
import 'package:flettra_mobile/src/utils/vehicle.dart';
import 'package:flettra_mobile/src/widgets/garage/garage_source.dart';
import 'package:flettra_mobile/src/widgets/garage/garage_tab.dart';
import 'package:flettra_mobile/src/widgets/garage/vehicle_card.dart';
import 'package:flettra_mobile/src/widgets/profile/profile_links.dart';
import 'package:flettra_mobile/src/widgets/you_page_parts.dart';

Future<void> _loadDmSans() async {
  final loader = FontLoader('DMSans');
  for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
    final bytes = File('assets/fonts/DMSans-$weight.ttf').readAsBytesSync();
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();
}

/// Holds a garage in memory and keeps what each call was sent.
class _FakeGarage {
  _FakeGarage([List<Vehicle>? vehicles]) : vehicles = vehicles ?? [];

  List<Vehicle> vehicles;
  final List<Map<String, dynamic>> added = [];
  final List<(String, Map<String, dynamic>)> updated = [];
  final List<String> removed = [];
  int lists = 0;

  GarageSource mine() => GarageSource(
        list: () async {
          lists++;
          return List.of(vehicles);
        },
        add: (body) async {
          added.add(body);
          final v = Vehicle.fromJson(
              {...body, 'id': 'n${added.length}', 'isMain': vehicles.isEmpty});
          vehicles.add(v!);
          return v;
        },
        update: (id, body) async {
          updated.add((id, body));
          return null;
        },
        remove: (id) async {
          removed.add(id);
          vehicles.removeWhere((v) => v.id == id);
        },
        pickPhoto: (_) async => null,
      );

  GarageSource theirs() => GarageSource(list: () async => List.of(vehicles));
}

const _himalayan = Vehicle(
  id: 'v1',
  type: VehicleType.bike,
  make: 'Royal Enfield',
  model: 'Himalayan 450',
  nickname: 'Kaala',
  year: 2024,
  engine: '452 cc',
  isMain: true,
);
const _thar =
    Vehicle(id: 'v2', type: VehicleType.car, make: 'Mahindra', model: 'Thar');

Future<void> _pump(WidgetTester tester, Widget child,
    {ThemeData? theme}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: theme ?? AppTheme.light,
    home: Scaffold(body: child),
  ));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(_loadDmSans);

  group('profile tabs', () {
    for (final theme
        in {'Daylight': AppTheme.light, 'Nightshift': AppTheme.dark}.entries) {
      testWidgets('four tabs fit at 320 wide with 1.4x text (${theme.key})',
          (tester) async {
        tester.view.physicalSize = const Size(320, 568);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final controller = TabController(length: 4, vsync: const TestVSync());
        addTearDown(controller.dispose);
        await tester.pumpWidget(MaterialApp(
          theme: theme.value,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.4)),
            child: child!,
          ),
          home: Scaffold(
            body: YouSegments(
                controller: controller,
                labels: const ['Posts', 'Rides', 'Buddies', 'Garage']),
          ),
        ));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        for (final label in ['Posts', 'Rides', 'Buddies', 'Garage']) {
          final paragraph =
              tester.renderObject<RenderParagraph>(find.text(label));
          expect(paragraph.didExceedMaxLines, isFalse, reason: label);
          // Whole label inside its segment.
          final text = tester.getRect(find.text(label));
          expect(text.left, greaterThanOrEqualTo(0));
          expect(text.right, lessThanOrEqualTo(320));
        }
        final segments = find.descendant(
            of: find.byType(YouSegments), matching: find.byType(SizedBox));
        expect(tester.getSize(segments.first).height, greaterThanOrEqualTo(48));
      });
    }
  });

  group('Garage tab', () {
    testWidgets('own garage: cards, Main pill, and Add', (tester) async {
      final garage = _FakeGarage([_himalayan, _thar]);
      await _pump(
          tester, GarageTab(source: garage.mine(), inNestedScroll: false));
      expect(find.text('Kaala'), findsOneWidget);
      expect(find.text('Royal Enfield Himalayan 450'), findsOneWidget);
      expect(find.text('2024 · 452 cc'), findsOneWidget);
      expect(find.text('Mahindra Thar'), findsOneWidget);
      expect(find.text('Main'), findsOneWidget);
      expect(find.text('Add'), findsOneWidget);
    });

    testWidgets("another rider's garage has no Add and no editor",
        (tester) async {
      final garage = _FakeGarage([_himalayan]);
      await _pump(
          tester, GarageTab(source: garage.theirs(), inNestedScroll: false));
      expect(find.text('Kaala'), findsOneWidget);
      expect(find.text('Add'), findsNothing);
      await tester.tap(find.text('Kaala'));
      await tester.pumpAndSettle();
      expect(find.text('Edit vehicle'), findsNothing);
    });

    testWidgets('empty states differ for own and other', (tester) async {
      await _pump(tester,
          GarageTab(source: _FakeGarage().mine(), inNestedScroll: false));
      expect(find.text('No vehicles yet'), findsOneWidget);
      expect(find.text('Add your bike or car so riders know what you ride.'),
          findsOneWidget);
      expect(find.text('Add a vehicle'), findsOneWidget);

      await _pump(
          tester,
          GarageTab(
              key: UniqueKey(),
              source: _FakeGarage().theirs(),
              inNestedScroll: false));
      expect(find.text('No vehicles added yet.'), findsOneWidget);
      expect(find.text('Add a vehicle'), findsNothing);
    });

    testWidgets('a failed load says so and tries again', (tester) async {
      var calls = 0;
      final source = GarageSource(list: () async {
        calls++;
        if (calls == 1) throw Exception('offline');
        return [_thar];
      });
      await _pump(tester, GarageTab(source: source, inNestedScroll: false));
      expect(find.text("Couldn't load the garage"), findsOneWidget);
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Mahindra Thar'), findsOneWidget);
    });

    testWidgets('add flow: checks, then sends only bike or car, then reloads',
        (tester) async {
      final garage = _FakeGarage();
      await _pump(
          tester, GarageTab(source: garage.mine(), inNestedScroll: false));
      await tester.tap(find.text('Add a vehicle'));
      await tester.pumpAndSettle();
      expect(find.text('Add a vehicle'), findsWidgets);
      expect(find.text('Bike'), findsOneWidget);
      expect(find.text('Car'), findsOneWidget);

      // The first vehicle is the main one, and that cannot be switched off.
      final main =
          tester.widget<SwitchListTile>(find.byKey(const Key('vehicle-main')));
      expect(main.value, isTrue);
      expect(main.onChanged, isNull);

      await tester.enterText(find.byKey(const Key('vehicle-year')), '1900');
      await tester.ensureVisible(find.text('Save vehicle'));
      await tester.tap(find.text('Save vehicle'));
      await tester.pumpAndSettle();
      expect(find.text('Enter the make'), findsOneWidget);
      expect(find.text('Enter the model'), findsOneWidget);
      expect(
          find.text('Enter a year between 1950 and ${DateTime.now().year + 1}'),
          findsOneWidget);
      expect(garage.added, isEmpty);

      await tester.tap(find.text('Car'));
      await tester.enterText(
          find.byKey(const Key('vehicle-make')), ' Mahindra ');
      await tester.enterText(find.byKey(const Key('vehicle-model')), 'Thar');
      await tester.enterText(find.byKey(const Key('vehicle-year')), '2023');
      await tester.ensureVisible(find.text('Save vehicle'));
      await tester.tap(find.text('Save vehicle'));
      await tester.pumpAndSettle();

      expect(garage.added, [
        {
          'type': 'car',
          'make': 'Mahindra',
          'model': 'Thar',
          'year': 2023,
          'isMain': true
        },
      ]);
      expect(find.text('Mahindra Thar'), findsOneWidget);
      expect(garage.lists, 2);
    });

    testWidgets('the main switch is free for a second vehicle', (tester) async {
      final garage = _FakeGarage([_himalayan]);
      await _pump(
          tester, GarageTab(source: garage.mine(), inNestedScroll: false));
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      final main =
          tester.widget<SwitchListTile>(find.byKey(const Key('vehicle-main')));
      expect(main.value, isFalse);
      expect(main.onChanged, isNotNull);
    });

    testWidgets('remove asks first, and Cancel keeps it', (tester) async {
      final garage = _FakeGarage([_himalayan, _thar]);
      await _pump(
          tester, GarageTab(source: garage.mine(), inNestedScroll: false));
      await tester.tap(find.text('Mahindra Thar'));
      await tester.pumpAndSettle();
      expect(find.text('Edit vehicle'), findsOneWidget);

      await tester.ensureVisible(find.text('Remove vehicle'));
      await tester.tap(find.text('Remove vehicle'));
      await tester.pumpAndSettle();
      expect(find.text('Remove this vehicle?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(garage.removed, isEmpty);

      await tester.tap(find.text('Remove vehicle'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      expect(garage.removed, ['v2']);
      expect(find.text('Mahindra Thar'), findsNothing);
      expect(find.text('Kaala'), findsOneWidget);
    });

    testWidgets(
        'editing the main vehicle keeps it main and clears emptied fields',
        (tester) async {
      final garage = _FakeGarage([_himalayan]);
      await _pump(
          tester, GarageTab(source: garage.mine(), inNestedScroll: false));
      await tester.tap(find.text('Kaala'));
      await tester.pumpAndSettle();
      final main =
          tester.widget<SwitchListTile>(find.byKey(const Key('vehicle-main')));
      expect(main.onChanged, isNull);
      await tester.enterText(find.byKey(const Key('vehicle-nickname')), '');
      await tester.ensureVisible(find.text('Save vehicle'));
      await tester.tap(find.text('Save vehicle'));
      await tester.pumpAndSettle();
      expect(garage.updated.single.$1, 'v1');
      expect(garage.updated.single.$2, {
        'type': 'bike',
        'make': 'Royal Enfield',
        'model': 'Himalayan 450',
        'nickname': null,
        'year': 2024,
        'engine': '452 cc',
        'photoUrl': null,
      });
    });
  });

  group('link pills', () {
    testWidgets('tapping opens the right link outside the app', (tester) async {
      final opened = <Uri>[];
      await _pump(
        tester,
        ProfileLinkPills(
          links: const ProfileLinks(
              instagram: 'kaala.rides', youtube: 'KaalaRides'),
          launcher: (uri) async {
            opened.add(uri);
            return true;
          },
        ),
      );
      await tester.tap(find.text('@kaala.rides'));
      await tester.tap(find.text('@KaalaRides'));
      await tester.pumpAndSettle();
      expect(opened.map((u) => '$u'), [
        'https://instagram.com/kaala.rides',
        'https://youtube.com/@KaalaRides'
      ]);
      expect(find.text("Couldn't open the link"), findsNothing);
      expect(tester.getSize(find.byType(ProfileLinkPills)).height,
          greaterThanOrEqualTo(48));
    });

    testWidgets('a launcher that throws or refuses shows a quiet message',
        (tester) async {
      await _pump(
        tester,
        ProfileLinkPills(
          links: const ProfileLinks(instagram: 'kaala.rides'),
          launcher: (_) async => throw PlatformException(code: 'no-app'),
        ),
      );
      await tester.tap(find.text('@kaala.rides'));
      await tester.pumpAndSettle();
      expect(find.text("Couldn't open the link"), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('nothing at all when neither is set', (tester) async {
      await _pump(tester, const ProfileLinkPills(links: ProfileLinks()));
      expect(find.byType(Wrap), findsNothing);
    });
  });

  group('riders list', () {
    testWidgets('shows the main vehicle model, and nothing when absent',
        (tester) async {
      await _pump(
        tester,
        Column(children: [
          RiderVehicleLine.fromJson(const {
            'type': 'bike',
            'make': 'Royal Enfield',
            'model': 'Himalayan 450',
            'nickname': null
          }, key: const Key('with')),
          RiderVehicleLine.fromJson(null, key: const Key('without')),
          RiderVehicleLine.fromJson(
              const {'type': 'car', 'make': 'Tata', 'model': 'Nexon'},
              key: const Key('car')),
        ]),
      );
      expect(find.text('Himalayan 450'), findsOneWidget);
      expect(
          find.descendant(
              of: find.byKey(const Key('with')),
              matching: find.byIcon(Icons.two_wheeler_rounded)),
          findsOneWidget);
      expect(
          find.descendant(
              of: find.byKey(const Key('car')),
              matching: find.byIcon(Icons.directions_car_rounded)),
          findsOneWidget);
      expect(
          find.descendant(
              of: find.byKey(const Key('without')),
              matching: find.byType(Text)),
          findsNothing);
    });
  });

  testWidgets('a card reads in Nightshift too', (tester) async {
    await _pump(
      tester,
      const SizedBox(width: 170, child: VehicleCard(vehicle: _himalayan)),
      theme: AppTheme.dark,
    );
    expect(find.text('Main'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
