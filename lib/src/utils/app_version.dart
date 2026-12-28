/// The rules of the "Update available" prompt: how two versions compare,
/// what the server's answer means for this install, and how long the card
/// stays away after "Not now". No network, no storage and no clock.
library;

/// What a rider on this install should be told.
enum UpdateNeed {
  /// Up to date, or nothing is known: say nothing.
  none,

  /// A newer version is in the store: the card on Home.
  available,

  /// This version is too old to carry on: the screen that cannot be skipped.
  required,
}

/// How long "Not now" keeps the card away. A newer version than the one that
/// was waved off brings it back at once.
const Duration updateCardSnooze = Duration(days: 3);

/// "1.0.23" as [1, 0, 23]. A build number ("1.0.23+34") is ignored. Null when
/// it is not three numbers.
List<int>? versionParts(String? value) {
  if (value == null) return null;
  final match =
      RegExp(r'^(\d{1,4})\.(\d{1,4})\.(\d{1,4})(?:\+\d+)?$').firstMatch(value.trim());
  if (match == null) return null;
  return [for (var i = 1; i <= 3; i++) int.parse(match.group(i)!)];
}

/// Below zero when [a] is older than [b]; null when either is not a version.
int? compareAppVersions(String? a, String? b) {
  final left = versionParts(a);
  final right = versionParts(b);
  if (left == null || right == null) return null;
  for (var i = 0; i < 3; i++) {
    if (left[i] != right[i]) return left[i] - right[i];
  }
  return 0;
}

/// What the server says about this phone's store.
class StoreVersion {
  const StoreVersion({this.latest, this.minimum, this.note});

  /// The newest version in the store, or null when nobody is to be prompted.
  final String? latest;

  /// Installs below this version must update. Null for nobody.
  final String? minimum;

  /// One line about the newest version, for the card.
  final String? note;

  /// Reads `GET /app/version`. Anything that is not a version is dropped, so
  /// a wrong value on the server can never lock a rider out.
  static StoreVersion fromJson(Object? json) {
    if (json is! Map) return const StoreVersion();
    String? version(Object? v) =>
        v is String && versionParts(v) != null ? v.trim() : null;
    final note = json['note'];
    return StoreVersion(
      latest: version(json['latest']),
      minimum: version(json['minimum']),
      note: note is String && note.trim().isNotEmpty ? note.trim() : null,
    );
  }
}

/// What [installed] should be told, given the store's [store] answer.
///
/// Unsure always means [UpdateNeed.none]: an install whose own version cannot
/// be read is never blocked.
UpdateNeed updateNeed(String? installed, StoreVersion store) {
  final belowMinimum = compareAppVersions(installed, store.minimum);
  if (belowMinimum != null && belowMinimum < 0) {
    // Only when the store really holds something to update to. A minimum
    // above the newest version would leave the rider with no way back in.
    final reachable = compareAppVersions(store.minimum, store.latest);
    if (reachable != null && reachable <= 0) return UpdateNeed.required;
  }
  final behind = compareAppVersions(installed, store.latest);
  if (behind != null && behind < 0) return UpdateNeed.available;
  return UpdateNeed.none;
}

/// Whether "Not now" still keeps the card for [latest] away at [now].
bool updateCardSnoozed({
  required String latest,
  required String? dismissedVersion,
  required DateTime? dismissedAt,
  required DateTime now,
}) {
  if (dismissedVersion == null || dismissedAt == null) return false;
  // Waved off an older version: this one is news.
  final newer = compareAppVersions(dismissedVersion, latest);
  if (newer == null || newer < 0) return false;
  // A clock that was set back must not hide the card for ever.
  if (dismissedAt.isAfter(now)) return false;
  return now.difference(dismissedAt) < updateCardSnooze;
}

/// The card's second line: "Flettra 1.0.23 is ready." and the note, if any.
String updateCardWords(String latest, String? note) {
  final ready = 'Flettra $latest is ready.';
  return note == null ? ready : '$ready $note';
}

/// Flettra's page in each store.
const String playStoreUrl =
    'https://play.google.com/store/apps/details?id=com.flettra.app';
const String appStoreUrl = 'https://apps.apple.com/app/id6803868977';
