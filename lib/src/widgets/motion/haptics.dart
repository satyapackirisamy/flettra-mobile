import 'package:flutter/services.dart';

/// The app's haptics, by meaning rather than by strength.
///
/// Use these at key moments only (a request sent, a ride started, a failed
/// action), never on scroll or on something that fires repeatedly. Under
/// `flutter test` the platform channel is mocked, so these do nothing there.
abstract final class Haptic {
  /// A tap that commits something small: a tab, a toggle, a card opening.
  static Future<void> light() => HapticFeedback.lightImpact();

  /// A choice moved between options (a segmented control, a picker).
  static Future<void> selection() => HapticFeedback.selectionClick();

  /// Something the rider asked for went through.
  static Future<void> success() => HapticFeedback.mediumImpact();

  /// Something the rider asked for did not go through.
  static Future<void> warning() => HapticFeedback.heavyImpact();
}
