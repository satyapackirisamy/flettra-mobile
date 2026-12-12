import 'package:flutter/material.dart';

import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../../utils/ride_schedule.dart';
import '../chat_widget.dart';

/// A ride's group chat on its own page, titled with the ride rather than the
/// feature. Opened from the ride page and from the live map.
class RideChatPage extends StatelessWidget {
  const RideChatPage({super.key, required this.rideId, required this.ride});

  final String rideId;
  final Map<String, dynamic> ride;

  @override
  Widget build(BuildContext context) {
    final rideName = rideTitle(ride, fallback: 'Ride');
    final route = [ride['origin'], ride['destination']]
        .whereType<String>()
        .where((e) => e.isNotEmpty)
        .join(' → ');
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Text(rideName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.heading.copyWith(color: context.c.ink)),
            if (route.isNotEmpty)
              Text(route,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.footnote.copyWith(color: context.c.ink3)),
          ],
        ),
      ),
      body: ChatWidget(rideId: rideId, title: rideName),
    );
  }
}
