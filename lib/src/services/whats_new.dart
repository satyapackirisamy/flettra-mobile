import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../screens/features_tour.dart';
import '../screens/whats_new_screen.dart';
import '../widgets/motion.dart';

/// Decides when the "What's new" guide opens by itself. The guide this
/// version carries is [FeaturesTour]: clubs, offline rides, the message
/// button and chat groups, polls in chat, and Change password with update
/// reminders.
///
/// It opens once, on the first launch after an update, for a rider who was
/// already signed in. Someone who signs in or registers on this version is
/// new to all of it, so the guide is marked as seen for them without being
/// shown. Settings > What's new opens it again at any time.
abstract final class WhatsNew {
  /// Names the guide this version carries. Give it a new value when the guide
  /// changes, and riders who saw the old one get the new one once.
  static const String guide = 'clubs-groups-offline-2027-01';

  static const String _key = 'whats_new_seen';

  /// Whether this rider has yet to see the current guide.
  static Future<bool> isDue() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(_key) != guide;
    } catch (_) {
      // Preferences could not be read: say nothing rather than show the
      // guide on every launch.
      return false;
    }
  }

  static Future<void> markSeen() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, guide);
    } catch (_) {
      // The guide is a courtesy; a lost marker is not worth an error.
    }
  }

  /// Opens the guide over [context] if it is due. It is marked as seen as it
  /// opens, so leaving the app half way through does not bring it back.
  static Future<void> showIfDue(BuildContext context) async {
    if (!await isDue()) return;
    await markSeen();
    if (!context.mounted) return;
    await showFeaturesTour(context);
  }

  /// Opens the guide whether or not it was seen: the Settings row.
  static Future<void> open(BuildContext context) =>
      showFeaturesTour(context);

  /// Opens only the theme picker: Settings > Appearance.
  static Future<void> openAppearance(BuildContext context) =>
      Navigator.of(context)
          .push(slideUpRoute<void>(const WhatsNewScreen(pickerOnly: true)));
}
