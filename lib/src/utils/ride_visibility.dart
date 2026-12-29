/// Who can see a ride, as its host chose when posting it.
///
/// The server keeps a ride to these people: an "Anyone" ride is listed to
/// everyone, a "Buddies and clubs" ride (stored as `circle`, its name from
/// before clubs) to the host's buddies, its riders and the members of the club
/// it was planned for, and a "Just me" ride to its host alone (nobody else can
/// find it, open it or ask to join).
library;

import 'package:flutter/material.dart';

enum RideVisibility {
  anyone,
  circle,
  solo;

  /// The value the API stores and accepts.
  String get apiValue => name;

  /// For the choice and the summary row.
  String get label => switch (this) {
        anyone => 'Anyone',
        circle => 'Buddies and clubs',
        solo => 'Just me',
      };

  /// One line under the choice.
  String get explanation => switch (this) {
        anyone => 'All riders on Flettra can find it and ask to join.',
        circle => 'Your buddies, and the club it is planned for, can find it and ask to join.',
        solo => 'Only you can see this ride. Nobody can find it or ask to join.',
      };

  IconData get icon => switch (this) {
        anyone => Icons.public_rounded,
        circle => Icons.group_outlined,
        solo => Icons.lock_outline_rounded,
      };

  /// The value as the API sends it, or null for one this app does not know
  /// (a newer server's). Callers that edit a ride keep an unknown value by
  /// not sending one.
  static RideVisibility? tryParse(dynamic value) => switch ('${value ?? ''}') {
        'anyone' => anyone,
        'circle' => circle,
        'solo' => solo,
        _ => null,
      };
}

/// Reads a ride's visibility off the API's map. A ride with none stored
/// predates the choice and is open to anyone.
RideVisibility rideVisibilityOf(dynamic ride) {
  if (ride is! Map) return RideVisibility.anyone;
  return RideVisibility.tryParse(ride['visibility']) ?? RideVisibility.anyone;
}
