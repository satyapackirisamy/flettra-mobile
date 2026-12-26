import 'package:flutter/material.dart';

import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../../utils/vehicle.dart';
import '../motion.dart';
import '../network_image_widget.dart';

/// The icon for a kind of vehicle.
IconData vehicleIcon(VehicleType type) => switch (type) {
      VehicleType.bike => Icons.two_wheeler_rounded,
      VehicleType.car => Icons.directions_car_rounded,
    };

/// One vehicle in the Garage grid: its photo (or its kind's icon), a "Main"
/// pill on the main one, then its name, make and model, year and engine.
class VehicleCard extends StatelessWidget {
  const VehicleCard({super.key, required this.vehicle, this.onTap});

  final Vehicle vehicle;
  final VoidCallback? onTap;

  /// The height of the photo area.
  static const double photoHeight = 70;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final v = vehicle;
    final title = vehicleTitle(v);
    final subtitle = vehicleSubtitle(v);
    final details = vehicleDetails(v);
    final photo = v.photoUrl;

    final placeholder = Container(
      color: c.brandWash,
      alignment: Alignment.center,
      child: Icon(vehicleIcon(v.type), size: 30, color: c.brand),
    );

    final card = Container(
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        borderRadius: AppRadius.cardR,
        border: Border.all(color: c.rule, width: AppElevation.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: photoHeight,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (photo == null)
                  placeholder
                else
                  SafeNetworkImage(
                      url: photo,
                      height: photoHeight,
                      errorWidget: placeholder),
                if (v.isMain)
                  Positioned(
                    left: AppSpacing.xs,
                    top: AppSpacing.xs,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.xs, vertical: 2),
                      decoration: BoxDecoration(
                          color: c.highlight, borderRadius: AppRadius.pillR),
                      child: Text('Main',
                          style: AppTypography.caption
                              .copyWith(color: c.onHighlight)),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.sm, AppSpacing.xs, AppSpacing.sm, AppSpacing.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.callout
                        .copyWith(fontWeight: FontWeight.w600, color: c.ink)),
                if (subtitle != null)
                  Text(subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.footnote.copyWith(color: c.ink2)),
                if (details != null)
                  Text(details,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.caption.copyWith(
                          fontWeight: FontWeight.w500, color: c.ink3)),
              ],
            ),
          ),
        ],
      ),
    );

    final label = [
      title,
      if (subtitle != null) subtitle,
      if (details != null) details,
      if (v.isMain) 'main ride',
    ].join(', ');

    return Semantics(
      button: onTap != null,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: onTap == null
          ? card
          : Pressable(onTap: onTap, scale: 0.97, child: card),
    );
  }
}

/// A small bike or car icon and the main vehicle's model, under a rider's
/// name. Nothing at all when the rider has no vehicle (or the server is older
/// than the app and does not say).
class RiderVehicleLine extends StatelessWidget {
  const RiderVehicleLine({super.key, required this.vehicle});

  final MainVehicle? vehicle;

  /// Straight from the ride payload's `mainVehicle`, whatever it holds.
  factory RiderVehicleLine.fromJson(Object? json, {Key? key}) =>
      RiderVehicleLine(key: key, vehicle: MainVehicle.fromJson(json));

  @override
  Widget build(BuildContext context) {
    final v = vehicle;
    if (v == null) return const SizedBox.shrink();
    final c = context.c;
    return Semantics(
      label: '${v.type.label}: ${v.line}',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(vehicleIcon(v.type), size: 14, color: c.ink2),
          const SizedBox(width: AppSpacing.xxs),
          Flexible(
            child: Text(v.line,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.footnote.copyWith(color: c.ink2)),
          ),
        ],
      ),
    );
  }
}
