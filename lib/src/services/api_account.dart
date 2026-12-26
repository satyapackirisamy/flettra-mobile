import 'api_service.dart';

/// Who to tell when you send an SOS.
class EmergencyContact {
  const EmergencyContact({required this.name, required this.phone});

  final String name;
  final String phone;

  Map<String, dynamic> toJson() => {'name': name, 'phone': phone};

  static EmergencyContact? fromJson(Object? json) {
    if (json is! Map) return null;
    final name = json['name'];
    final phone = json['phone'];
    if (name is! String || phone is! String) return null;
    if (name.trim().isEmpty || phone.trim().isEmpty) return null;
    return EmergencyContact(name: name.trim(), phone: phone.trim());
  }
}

/// The private account details behind Settings > Account.
class AccountInfo {
  const AccountInfo({this.emergencyContact});

  final EmergencyContact? emergencyContact;

  /// Reads only what the app uses; any other field the server sends is
  /// ignored.
  static AccountInfo fromJson(Object? json) {
    if (json is! Map) return const AccountInfo();
    return AccountInfo(
      emergencyContact: EmergencyContact.fromJson(json['emergencyContact']),
    );
  }
}

/// `GET` and `PATCH /users/me/account`.
extension AccountApi on ApiService {
  Future<AccountInfo> getAccount() async {
    final res = await client.get('/users/me/account');
    return AccountInfo.fromJson(res.data);
  }

  /// Saves the emergency contact. Null clears it.
  Future<AccountInfo> saveEmergencyContact(EmergencyContact? contact) async {
    final res = await client.patch('/users/me/account',
        data: {'emergencyContact': contact?.toJson()});
    return AccountInfo.fromJson(res.data);
  }
}
