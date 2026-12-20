import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'src/screens/route_film_screen.dart';
import 'src/theme/app_theme.dart';

/// Opens the route film maker on a made-up ride, with no login and no server:
///
///     flutter run -t lib/main_route_film_demo.dart
///
/// For looking at the film and trying the encoder on a simulator or a phone.
/// Nothing in the app imports this file, so it is not part of a release.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(MaterialApp(
    title: 'Route film demo',
    debugShowCheckedModeBanner: false,
    theme: AppTheme.light,
    home: kDebugMode
        ? const RouteFilmScreen.sample()
        : const Scaffold(body: Center(child: Text('Debug builds only'))),
  ));
}
