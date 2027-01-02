import 'package:flutter/material.dart';

import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';

/// Whether Flettra marked this ride as a test ride (set from the admin
/// portal). Riders still see the ride, with a small "Test" by its name.
bool rideIsTest(Object? ride) => ride is Map && ride['isTest'] == true;

/// The small "TEST" word shown beside a test ride's name.
///
/// [onDark] is for a name that sits on a dark ground in both themes, such as
/// the best-match card: the mark then takes the Nightshift colour.
class TestRideMark extends StatelessWidget {
  const TestRideMark({super.key, this.onDark = false});

  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final color = onDark ? FlettraColors.dark.testMark : context.c.testMark;
    return Semantics(
      label: 'Test ride',
      child: ExcludeSemantics(
        child: Text(
          'TEST',
          maxLines: 1,
          softWrap: false,
          style: AppTypography.caption.copyWith(
            color: color,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.9,
          ),
        ),
      ),
    );
  }
}

/// Puts the "TEST" mark after a ride's name when the ride is a test ride,
/// and is just [child] when it is not.
///
/// The name keeps its own line count and ellipsis; the mark never shrinks or
/// drops off, and sits on the name's first line.
class WithTestMark extends StatelessWidget {
  const WithTestMark({
    super.key,
    required this.ride,
    required this.child,
    this.onDark = false,
  });

  final Object? ride;

  /// The ride's name, as the screen already draws it.
  final Widget child;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    if (!rideIsTest(ride)) return child;
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Flexible(child: child),
        const SizedBox(width: 6),
        TestRideMark(onDark: onDark),
      ],
    );
  }
}
