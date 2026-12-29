import 'dart:async';

import 'package:flutter/material.dart';

import 'src/app.dart';
import 'src/services/api_service.dart';
import 'src/services/app_update.dart';
import 'src/services/push_service.dart';
import 'src/services/session.dart';
import 'src/services/offline_rides.dart';
import 'src/services/usage_data.dart';
import 'src/theme/theme_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Rides saved for offline live on the phone's own storage from here on.
  // Before the session is read, so a reinstall clears them with the login.
  OfflineRides.start();

  // Start waking the server now, while the app is still drawing its first
  // screen. Not awaited: nothing here depends on the answer.
  unawaited(ApiService.warmUp());

  // Before anything reads the session: a reinstall must not inherit the last
  // install's login.
  await Session.clearIfFreshInstall();

  await themeController.load();

  // Usage data: reads the rider's choice and starts counting only if it
  // should. Not awaited: the first screen does not wait for it.
  unawaited(UsageData.instance.start());

  // Is a newer Flettra in the store? Not awaited: a rider with no signal is
  // never kept waiting, and never blocked, by the question.
  unawaited(AppUpdate.instance.check());

  // Firebase has to be up before anything touches messaging. A failure here
  // only switches push off; the app starts regardless.
  await PushService.instance.init();

  runApp(const FlettraApp());
}
