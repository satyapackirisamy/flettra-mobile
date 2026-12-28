import '../utils/medical_card.dart';
import 'api_account.dart';
import 'api_service.dart';

export '../utils/medical_card.dart';

/// The medical card calls: the rider's own card, and a ride mate's while the
/// ride lets it be read.
extension MedicalCardApi on ApiService {
  /// `GET /users/me/medical-card`.
  Future<MedicalCard> getMyMedicalCard() async {
    final res = await client.get('/users/me/medical-card');
    return MedicalCard.fromJson(res.data);
  }

  /// `PUT /users/me/medical-card`. [changes] comes from
  /// [medicalCardChanges]: only the keys in it change.
  Future<MedicalCard> saveMyMedicalCard(Map<String, dynamic> changes) async {
    final res = await client.put('/users/me/medical-card', data: changes);
    return MedicalCard.fromJson(res.data);
  }

  /// `GET /rides/:rideId/medical-cards`: whose card can be opened now.
  Future<RideMedicalCards> rideMedicalCards(String rideId) async {
    final res = await client.get('/rides/$rideId/medical-cards');
    return RideMedicalCards.fromJson(res.data);
  }

  /// `GET /rides/:rideId/riders/:userId/medical-card`. Throws when the card
  /// cannot be read: not shared, outside the ride's days, not a ride mate.
  Future<RiderMedicalCard> riderMedicalCard(String rideId, String userId) async {
    final res = await client.get('/rides/$rideId/riders/$userId/medical-card');
    final card = RiderMedicalCard.fromJson(res.data);
    if (card == null) throw const FormatException('No card in the answer');
    return card;
  }
}

/// Where the Medical card screen reads and saves, so a test can stand in for
/// the server.
class MedicalCardSource {
  const MedicalCardSource({
    required this.load,
    required this.save,
    required this.saveEmergencyContact,
  });

  factory MedicalCardSource.api([ApiService? api]) {
    final service = api ?? ApiService();
    return MedicalCardSource(
      load: service.getMyMedicalCard,
      save: service.saveMyMedicalCard,
      saveEmergencyContact: service.saveEmergencyContact,
    );
  }

  final Future<MedicalCard> Function() load;

  /// Sends only the changed keys; answers the card as the server now holds it.
  final Future<MedicalCard> Function(Map<String, dynamic> changes) save;

  /// The emergency contact is saved with the account, not with the card.
  final Future<AccountInfo> Function(EmergencyContact? contact) saveEmergencyContact;
}
