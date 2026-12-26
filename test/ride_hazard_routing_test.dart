import 'package:flettra_mobile/src/theme/flettra_colors.dart';
import 'package:flettra_mobile/src/utils/notification_target.dart';
import 'package:flettra_mobile/src/utils/push_routing.dart';
import 'package:flettra_mobile/src/widgets/notification_detail_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// A hazard reported on the road ahead is told to the riders of that ride,
/// as a `ride_hazard` notification whose related id is the ride.
void main() {
  group('a push about a hazard', () {
    test("opens that ride's live map", () {
      expect(pushTargetFor({'type': 'ride_hazard', 'relatedId': 'r1'}),
          const PushTarget(PushDestination.liveMap, 'r1'));
    });

    test('is not taken for a ride chat when it also carries the ride id', () {
      expect(pushTargetFor({'type': 'ride_hazard', 'relatedId': 'r1', 'rideId': 'r1'}),
          const PushTarget(PushDestination.liveMap, 'r1'));
      expect(pushTargetFor({'type': 'ride_hazard', 'rideId': 'r1'}),
          const PushTarget(PushDestination.liveMap, 'r1'));
    });

    test('goes nowhere without a ride', () {
      expect(pushTargetFor({'type': 'ride_hazard'}),
          const PushTarget(PushDestination.none));
      expect(pushTargetFor({'type': 'ride_hazard', 'relatedId': '  '}).destination,
          PushDestination.none);
    });
  });

  group('a hazard in the notifications list', () {
    Map<String, dynamic> row({Object? relatedId = 'r1'}) => {
          'type': rideHazardType,
          'title': 'Landslide reported 12 km ahead by Vikram',
          'message': 'Coorg coffee run. Open the live map to see where it is.',
          'relatedId': relatedId,
        };

    test("opens that ride's live map, and its button says so", () {
      final target = notificationTarget(row());
      expect(target, isNotNull);
      expect(target!.destination, NotificationDestination.liveMap);
      expect(target.id, 'r1');
      expect(target.label, 'Open live map');
    });

    test('is not taken for a group, whatever its words', () {
      final n = row()..['message'] = 'Group ride. Open the live map.';
      expect(notificationTarget(n)!.destination, NotificationDestination.liveMap);
    });

    test('has nowhere to go once the ride is gone', () {
      expect(notificationTarget(row(relatedId: null)), isNull);
      expect(notificationTarget(row(relatedId: '')), isNull);
    });

    test('wears the warning triangle in amber, not the lime', () {
      const c = FlettraColors.light;
      final style = notificationIconStyle(c, row());
      expect(style.icon, Icons.warning_amber_rounded);
      expect(style.iconColor, c.warn);
      expect(style.bgColor, c.warnWash);
      expect(style.iconColor, isNot(c.highlight));
    });
  });
}
