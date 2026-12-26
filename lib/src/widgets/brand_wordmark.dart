import 'package:flutter/material.dart';

import '../theme/app_typography.dart';

/// The Flettra lockup: the road "F" mark and the name beside it, written the
/// way the logo writes it: upright, heavy and widely spaced. Never slanted.
///
/// The mark is pale lime, so it belongs on a dark ground: a picture, or a
/// dark panel. [color] is the name's colour.
class BrandWordmark extends StatelessWidget {
  const BrandWordmark({
    super.key,
    required this.color,
    this.markSize = 32,
    this.onPicture = false,
  });

  static const String markAsset = 'assets/branding/logo_mark.png';

  /// The logo's own letter spacing, as a share of the letter size.
  static const double spacing = 0.18;

  final Color color;

  /// The mark's width and height. The name is sized from it.
  final double markSize;

  /// Adds a soft shadow so the name holds over a busy picture.
  final bool onPicture;

  @override
  Widget build(BuildContext context) {
    final letter = markSize * 0.56;
    return Semantics(
      container: true,
      label: 'Flettra',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Image.asset(
            markAsset,
            width: markSize,
            height: markSize,
            filterQuality: FilterQuality.medium,
            excludeFromSemantics: true,
          ),
          SizedBox(width: markSize * 0.28),
          Text(
            'FLETTRA',
            style: AppTypography.dmSans(
              fontSize: letter,
              fontWeight: FontWeight.w800,
              letterSpacing: letter * spacing,
              height: 1,
              color: color,
              shadows: onPicture
                  ? const [Shadow(color: Color(0x66000000), blurRadius: 8)]
                  : null,
            ),
          ),
        ],
      ),
    );
  }
}
