/// Which part of a ride's packing list an item is in.
enum PackingScope {
  /// The group needs one; a rider says they will bring it.
  shared('shared'),

  /// Each rider brings their own and ticks it off.
  everyone('everyone');

  const PackingScope(this.wire);

  final String wire;

  static PackingScope? parse(Object? value) {
    for (final scope in values) {
      if (scope.wire == value) return scope;
    }
    return null;
  }
}

/// The longest an item's name can be.
const int packingLabelMax = 80;

/// The rider bringing a shared item.
class PackingClaimer {
  const PackingClaimer({required this.id, required this.name, this.profilePicture});

  final String id;
  final String name;
  final String? profilePicture;

  /// The first word of the name, for the chip on the row.
  String get firstName {
    final first = name.trim().split(RegExp(r'\s+')).first;
    return first.isEmpty ? 'A rider' : first;
  }

  static PackingClaimer? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    if (id == null || '$id'.isEmpty) return null;
    final picture = json['profilePicture'];
    return PackingClaimer(
      id: '$id',
      name: '${json['name'] ?? ''}'.trim(),
      profilePicture: picture is String && picture.isNotEmpty ? picture : null,
    );
  }
}

class PackingItem {
  const PackingItem({
    required this.id,
    required this.scope,
    required this.label,
    this.starter = false,
    this.claimedBy,
    this.claimedByMe = false,
    this.checked = false,
    this.checkedCount = 0,
    this.canRemove = false,
  });

  final String id;
  final PackingScope scope;
  final String label;

  /// Part of the list every ride starts with.
  final bool starter;

  /// Who is bringing it. Shared items only.
  final PackingClaimer? claimedBy;
  final bool claimedByMe;

  /// My own tick. Everyone items only.
  final bool checked;

  /// How many riders on the ride have ticked it.
  final int checkedCount;

  /// Whether the reader may take it off the list.
  final bool canRemove;

  bool get claimed => claimedBy != null || claimedByMe;

  static PackingItem? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final scope = PackingScope.parse(json['scope']);
    final label = '${json['label'] ?? ''}'.trim();
    if (id == null || '$id'.isEmpty || scope == null || label.isEmpty) return null;
    final count = json['checkedCount'];
    return PackingItem(
      id: '$id',
      scope: scope,
      label: label,
      starter: json['starter'] == true,
      claimedBy: PackingClaimer.fromJson(json['claimedBy']),
      claimedByMe: json['claimedByMe'] == true,
      checked: json['checked'] == true,
      checkedCount: count is num ? count.toInt() : 0,
      canRemove: json['canRemove'] == true,
    );
  }
}

/// A ride's whole packing list, as every packing route answers.
class PackingList {
  const PackingList({
    this.rideId = '',
    this.riderCount = 0,
    this.isHost = false,
    this.maxItems = 60,
    this.items = const [],
  });

  final String rideId;

  /// The host and the accepted riders: what a tick count is out of.
  final int riderCount;
  final bool isHost;
  final int maxItems;

  /// Shared items first, then everyone items, each in the order added.
  final List<PackingItem> items;

  List<PackingItem> get shared =>
      [for (final item in items) if (item.scope == PackingScope.shared) item];

  List<PackingItem> get everyone =>
      [for (final item in items) if (item.scope == PackingScope.everyone) item];

  int get sharedTaken => shared.where((item) => item.claimed).length;

  int get myTicks => everyone.where((item) => item.checked).length;

  bool get isFull => items.length >= maxItems;

  bool get canRemoveAny => items.any((item) => item.canRemove);

  /// "3 of 5 taken", or null when the group part is empty.
  String? get sharedLine {
    final all = shared.length;
    return all == 0 ? null : '$sharedTaken of $all taken';
  }

  /// "You: 2 of 4", or null when there is nothing for everyone to bring.
  String? get mineLine {
    final all = everyone.length;
    return all == 0 ? null : 'You: $myTicks of $all';
  }

  /// The one line under "Packing list" on the ride's page.
  String get summary {
    final parts = [sharedLine, mineLine].whereType<String>().toList();
    return parts.isEmpty ? 'Nothing on the list yet' : parts.join(' · ');
  }

  static PackingList fromJson(Object? json) {
    if (json is! Map) throw const FormatException('No packing list in the answer');
    final raw = json['items'];
    final riders = json['riderCount'];
    final max = json['maxItems'];
    return PackingList(
      rideId: '${json['rideId'] ?? ''}',
      riderCount: riders is num ? riders.toInt() : 0,
      isHost: json['isHost'] == true,
      maxItems: max is num && max > 0 ? max.toInt() : 60,
      items: [
        if (raw is List)
          for (final entry in raw)
            if (PackingItem.fromJson(entry) case final item?) item,
      ],
    );
  }
}

/// What the rider typed as an item's name, tidied the way the server tidies
/// it: trimmed, runs of spaces made one.
String tidyPackingLabel(String text) => text.trim().replaceAll(RegExp(r'\s+'), ' ');
