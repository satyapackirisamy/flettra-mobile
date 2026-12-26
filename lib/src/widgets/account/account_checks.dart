/// The checks behind the emergency contact fields, kept apart from the sheet
/// so they can be tested without one. The server holds the same rules.
library;

/// A phone number with the spaces, dashes, dots and brackets people type
/// taken out: `+91 98400 12345` → `+919840012345`.
String normalisePhone(String raw) => raw.trim().replaceAll(RegExp(r'[\s\-().]'), '');

final RegExp _phonePattern = RegExp(r'^\+?\d{8,15}$');

/// Why [raw] cannot be saved as a phone number, or null when it can: an
/// optional leading `+`, then 8 to 15 digits. A 10-digit Indian mobile number
/// is fine as typed.
String? phoneError(String raw) {
  final phone = normalisePhone(raw);
  if (phone.isEmpty) return 'Enter a phone number';
  if (!_phonePattern.hasMatch(phone)) return 'Enter a phone number of 8 to 15 digits';
  return null;
}

/// Why [raw] cannot be saved as a contact's name, or null when it can.
String? contactNameError(String raw) {
  final name = raw.trim();
  if (name.isEmpty) return 'Enter a name';
  if (name.length > 60) return 'Keep the name to 60 characters or fewer';
  return null;
}
