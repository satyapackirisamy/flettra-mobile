/// The checks behind the emergency contact and password fields, kept apart
/// from their sheets and screens so they can be tested without one. The
/// server holds the same rules.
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

/// The shortest and longest password the server takes.
const int passwordMin = 8;
const int passwordMax = 72;

/// Why [next] cannot be the new password, or null when it can. [current] is
/// what was typed as the password in use now.
///
/// A space at either end is refused because the sign-in screen trims what is
/// typed there: a password saved with one could never be typed back.
String? newPasswordError(String next, {String current = ''}) {
  if (next.isEmpty) return 'Enter a new password';
  if (next != next.trim()) return 'A password cannot start or end with a space';
  if (next.length < passwordMin) return 'Use at least $passwordMin characters';
  if (next.length > passwordMax) return 'Keep it to $passwordMax characters or fewer';
  if (current.isNotEmpty && next == current) {
    return 'Choose a password different from your current one';
  }
  return null;
}

/// Why [again] does not confirm [next], or null when it does.
String? repeatPasswordError(String next, String again) {
  if (again.isEmpty) return 'Type the new password again';
  if (again != next) return 'The two new passwords do not match';
  return null;
}

final RegExp _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

/// Why [raw] cannot be used as an email address, or null when it can.
String? emailError(String raw) {
  final email = raw.trim();
  if (email.isEmpty) return 'Enter your email';
  if (!_emailPattern.hasMatch(email)) return 'Enter a valid email address';
  return null;
}
