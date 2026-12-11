import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/utils/vehicle.dart';

void main() {
  group('Vehicle.fromJson', () {
    test('reads every field', () {
      final v = Vehicle.fromJson({
        'id': 'v1',
        'type': 'car',
        'make': 'Mahindra',
        'model': 'Thar',
        'nickname': 'Rocky',
        'year': 2023,
        'engine': '2184 cc',
        'photoUrl': 'https://example.test/p.jpg',
        'isMain': true,
        'createdAt': '2026-12-01T10:00:00.000Z',
      })!;
      expect(v.type, VehicleType.car);
      expect(v.nickname, 'Rocky');
      expect(v.year, 2023);
      expect(v.isMain, isTrue);
      expect(v.createdAt, isNotNull);
    });

    test('tolerates missing and odd optionals', () {
      final v = Vehicle.fromJson({
        'id': 7,
        'make': ' Royal Enfield ',
        'model': 'Himalayan 450',
        'nickname': '',
        'year': '2024',
        'engine': null,
      })!;
      expect(v.id, '7');
      expect(v.type, VehicleType.bike);
      expect(v.make, 'Royal Enfield');
      expect(v.nickname, isNull);
      expect(v.year, 2024);
      expect(v.engine, isNull);
      expect(v.photoUrl, isNull);
      expect(v.isMain, isFalse);
      expect(v.createdAt, isNull);
    });

    test('skips what cannot be shown', () {
      expect(Vehicle.fromJson(null), isNull);
      expect(Vehicle.fromJson({'make': 'X'}), isNull);
      expect(Vehicle.fromJson({'id': 'a'}), isNull);
    });

    test('lists accept null, a bare list or {data: [...]}', () {
      expect(Vehicle.listFromJson(null), isEmpty);
      final list = [
        {'id': 'a', 'make': 'KTM', 'model': 'Duke'},
        'junk',
        {'id': 'b', 'make': 'Honda', 'model': 'City', 'type': 'car'},
      ];
      expect(Vehicle.listFromJson(list).map((v) => v.id), ['a', 'b']);
      expect(Vehicle.listFromJson({'data': list}).length, 2);
    });
  });

  test('MainVehicle reads the ride payload and tolerates absence', () {
    expect(MainVehicle.fromJson(null), isNull);
    expect(MainVehicle.fromJson({'make': '', 'model': ''}), isNull);
    final m = MainVehicle.fromJson(
        {'type': 'bike', 'make': 'Royal Enfield', 'model': 'Himalayan 450'})!;
    expect(m.line, 'Himalayan 450');
    expect(
        MainVehicle.fromJson({'type': 'car', 'make': 'Tata', 'model': null})!
            .line,
        'Tata');
  });

  group('card words', () {
    const plain = Vehicle(
        id: '1',
        type: VehicleType.bike,
        make: 'Royal Enfield',
        model: 'Himalayan 450');
    const named = Vehicle(
        id: '2',
        type: VehicleType.bike,
        make: 'Royal Enfield',
        model: 'Himalayan 450',
        nickname: 'Kaala',
        year: 2024,
        engine: '452 cc');

    test('title is the nickname, else make and model', () {
      expect(vehicleTitle(plain), 'Royal Enfield Himalayan 450');
      expect(vehicleTitle(named), 'Kaala');
    });

    test('subtitle only under a nickname', () {
      expect(vehicleSubtitle(plain), isNull);
      expect(vehicleSubtitle(named), 'Royal Enfield Himalayan 450');
    });

    test('details join whichever of year and engine exist', () {
      expect(vehicleDetails(plain), isNull);
      expect(vehicleDetails(named), '2024 · 452 cc');
      expect(
          vehicleDetails(const Vehicle(
              id: '3',
              type: VehicleType.car,
              make: 'a',
              model: 'b',
              engine: '1.2 l')),
          '1.2 l');
      expect(
          vehicleDetails(const Vehicle(
              id: '3',
              type: VehicleType.car,
              make: 'a',
              model: 'b',
              year: 2019)),
          '2019');
    });
  });

  group('form checks', () {
    final now = DateTime(2026, 12, 12);
    test('year', () {
      expect(checkVehicleYear('', now: now), isNull);
      expect(checkVehicleYear('1950', now: now), isNull);
      expect(checkVehicleYear('2027', now: now), isNull);
      expect(checkVehicleYear('2028', now: now),
          'Enter a year between 1950 and 2027');
      expect(checkVehicleYear('1949', now: now),
          'Enter a year between 1950 and 2027');
    });

    test('make and model', () {
      expect(checkVehicleMake('  '), 'Enter the make');
      expect(checkVehicleModel(''), 'Enter the model');
      expect(checkVehicleMake('KTM'), isNull);
    });
  });

  group('vehiclePayload', () {
    test('a new vehicle leaves out empty optionals', () {
      expect(
        vehiclePayload(
            type: VehicleType.car,
            make: ' Tata ',
            model: 'Nexon',
            year: '2022'),
        {'type': 'car', 'make': 'Tata', 'model': 'Nexon', 'year': 2022},
      );
    });

    test('an edit sends null to clear, and isMain only as true', () {
      expect(
        vehiclePayload(
            type: VehicleType.bike,
            make: 'KTM',
            model: 'Duke',
            nickname: '',
            update: true,
            isMain: true),
        {
          'type': 'bike',
          'make': 'KTM',
          'model': 'Duke',
          'nickname': null,
          'year': null,
          'engine': null,
          'photoUrl': null,
          'isMain': true,
        },
      );
    });
  });
}
