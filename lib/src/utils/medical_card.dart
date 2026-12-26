import '../services/api_account.dart' show EmergencyContact;

/// The eight blood groups, as the server spells them.
const List<String> bloodGroups = ['A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-'];

/// The longest any of the three written lines can be.
const int medicalLineMax = 300;

/// A blood group as it is shown: a real minus sign, not a hyphen.
String bloodGroupLabel(String group) => group.replaceAll('-', '−');

/// A blood group as it is read aloud.
String bloodGroupSpoken(String group) => group
    .replaceAll('+', ' positive')
    .replaceAll('-', ' negative');

String? _line(Object? value) {
  if (value is! String) return null;
  final text = value.trim();
  return text.isEmpty ? null : text;
}

String? _group(Object? value) {
  if (value is! String) return null;
  final text = value.trim().toUpperCase();
  return bloodGroups.contains(text) ? text : null;
}

/// The rider's own medical card, as `GET /users/me/medical-card` answers.
class MedicalCard {
  const MedicalCard({
    this.bloodGroup,
    this.allergies,
    this.conditions,
    this.medicines,
    this.shared = false,
    this.emergencyContact,
  });

  /// One of [bloodGroups], or null.
  final String? bloodGroup;
  final String? allergies;
  final String? conditions;
  final String? medicines;

  /// Whether riders on the same ride can open it. Off until turned on.
  final bool shared;

  /// Saved elsewhere (Settings > Account); shown here, never sent from here.
  final EmergencyContact? emergencyContact;

  /// Whether anything is written on it.
  bool get isEmpty =>
      bloodGroup == null && allergies == null && conditions == null && medicines == null;

  static MedicalCard fromJson(Object? json) {
    if (json is! Map) return const MedicalCard();
    return MedicalCard(
      bloodGroup: _group(json['bloodGroup']),
      allergies: _line(json['allergies']),
      conditions: _line(json['conditions']),
      medicines: _line(json['medicines']),
      shared: json['shared'] == true,
      emergencyContact: EmergencyContact.fromJson(json['emergencyContact']),
    );
  }

  MedicalCard copyWith({
    Object? bloodGroup = _keep,
    Object? allergies = _keep,
    Object? conditions = _keep,
    Object? medicines = _keep,
    bool? shared,
    Object? emergencyContact = _keep,
  }) =>
      MedicalCard(
        bloodGroup: identical(bloodGroup, _keep) ? this.bloodGroup : _group(bloodGroup),
        allergies: identical(allergies, _keep) ? this.allergies : _line(allergies),
        conditions: identical(conditions, _keep) ? this.conditions : _line(conditions),
        medicines: identical(medicines, _keep) ? this.medicines : _line(medicines),
        shared: shared ?? this.shared,
        emergencyContact: identical(emergencyContact, _keep)
            ? this.emergencyContact
            : emergencyContact as EmergencyContact?,
      );
}

const Object _keep = Object();

/// What to send to `PUT /users/me/medical-card` to turn [before] into
/// [after]: only the keys that changed, null for one that was cleared. Empty
/// when nothing changed. The emergency contact is never part of it.
Map<String, dynamic> medicalCardChanges(MedicalCard before, MedicalCard after) => {
      if (before.bloodGroup != after.bloodGroup) 'bloodGroup': after.bloodGroup,
      if (before.allergies != after.allergies) 'allergies': after.allergies,
      if (before.conditions != after.conditions) 'conditions': after.conditions,
      if (before.medicines != after.medicines) 'medicines': after.medicines,
      if (before.shared != after.shared) 'shared': after.shared,
    };

/// A ride mate's card, as `GET /rides/:rideId/riders/:userId/medical-card`
/// answers while it is open to the reader.
class RiderMedicalCard {
  const RiderMedicalCard({
    required this.userId,
    required this.name,
    this.bloodGroup,
    this.allergies,
    this.conditions,
    this.medicines,
    this.emergencyContact,
  });

  final String userId;
  final String name;
  final String? bloodGroup;
  final String? allergies;
  final String? conditions;
  final String? medicines;
  final EmergencyContact? emergencyContact;

  static RiderMedicalCard? fromJson(Object? json) {
    if (json is! Map) return null;
    return RiderMedicalCard(
      userId: '${json['userId'] ?? ''}',
      name: _line(json['name']) ?? '',
      bloodGroup: _group(json['bloodGroup']),
      allergies: _line(json['allergies']),
      conditions: _line(json['conditions']),
      medicines: _line(json['medicines']),
      emergencyContact: EmergencyContact.fromJson(json['emergencyContact']),
    );
  }
}

/// Whose card the reader can open on a ride right now, as
/// `GET /rides/:rideId/medical-cards` answers.
class RideMedicalCards {
  const RideMedicalCards({this.open = false, this.riderIds = const {}});

  /// Whether the ride is inside the days its cards can be read.
  final bool open;
  final Set<String> riderIds;

  bool has(String? riderId) => open && riderId != null && riderIds.contains(riderId);

  static RideMedicalCards fromJson(Object? json) {
    if (json is! Map) return const RideMedicalCards();
    final ids = json['riderIds'];
    return RideMedicalCards(
      open: json['open'] == true,
      riderIds: {
        if (ids is List)
          for (final id in ids)
            if (id != null && '$id'.isNotEmpty) '$id',
      },
    );
  }
}
