import 'package:flutter/foundation.dart';

/// Ticks whenever a ride was created, edited, cancelled, deleted, joined or
/// left, or changed status. Any screen that shows a list of rides listens
/// and reloads its own data, so a ride deleted on its own page does not stay
/// in the lists until a pull to refresh. The value means nothing by itself.
final ValueNotifier<int> ridesChanged = ValueNotifier<int>(0);

/// Tells every list of rides to reload.
void notifyRidesChanged() => ridesChanged.value++;
