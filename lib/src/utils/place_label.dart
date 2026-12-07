/// Turning what the phone or a place search knows into the short label shown
/// on a post: "Valparai, Tamil Nadu".
///
/// Free of Flutter imports so the rules can be tested on their own.
library;

/// Longest place label a post may carry; the server enforces the same.
const int maxPlaceLength = 120;

String? _clean(String? value) {
  final v = (value ?? '').trim();
  return v.isEmpty ? null : v;
}

/// Indian states and union territories by the short code a phone may report.
///
/// iOS names the state "TN" where Android says "Tamil Nadu"; a post should read
/// the same whichever phone wrote it. Codes that changed over the years keep
/// both spellings.
const Map<String, String> _indianStates = {
  'AN': 'Andaman and Nicobar Islands',
  'AP': 'Andhra Pradesh',
  'AR': 'Arunachal Pradesh',
  'AS': 'Assam',
  'BR': 'Bihar',
  'CH': 'Chandigarh',
  'CG': 'Chhattisgarh',
  'CT': 'Chhattisgarh',
  'DH': 'Dadra and Nagar Haveli and Daman and Diu',
  'DN': 'Dadra and Nagar Haveli and Daman and Diu',
  'DD': 'Dadra and Nagar Haveli and Daman and Diu',
  'DL': 'Delhi',
  'GA': 'Goa',
  'GJ': 'Gujarat',
  'HR': 'Haryana',
  'HP': 'Himachal Pradesh',
  'JK': 'Jammu and Kashmir',
  'JH': 'Jharkhand',
  'KA': 'Karnataka',
  'KL': 'Kerala',
  'LA': 'Ladakh',
  'LD': 'Lakshadweep',
  'MP': 'Madhya Pradesh',
  'MH': 'Maharashtra',
  'MN': 'Manipur',
  'ML': 'Meghalaya',
  'MZ': 'Mizoram',
  'NL': 'Nagaland',
  'OD': 'Odisha',
  'OR': 'Odisha',
  'PY': 'Puducherry',
  'PB': 'Punjab',
  'RJ': 'Rajasthan',
  'SK': 'Sikkim',
  'TN': 'Tamil Nadu',
  'TG': 'Telangana',
  'TS': 'Telangana',
  'TR': 'Tripura',
  'UP': 'Uttar Pradesh',
  'UK': 'Uttarakhand',
  'UT': 'Uttarakhand',
  'WB': 'West Bengal',
};

/// A town-level label from the parts a reverse lookup returns.
///
/// Only the town and state are kept. The street, the neighbourhood and the
/// coordinates the phone reported never leave this function, so a post says
/// which town it is from and nothing finer.
///
/// [countryCode] is the two-letter country ("IN"). State codes are spelled out
/// only for India, so "GA" abroad is not turned into Goa.
String? placeLabel({
  String? town,
  String? district,
  String? state,
  String? countryCode,
}) {
  final first = _clean(town) ?? _clean(district);
  var second = _clean(state);
  if (second != null && (countryCode ?? '').toUpperCase() == 'IN') {
    second = _indianStates[second.toUpperCase()] ?? second;
  }
  if (first == null) return second;
  // "Delhi, Delhi" and "Chandigarh, Chandigarh" read as a mistake.
  if (second == null || second.toLowerCase() == first.toLowerCase())
    return first;
  return '$first, $second';
}

/// A search result without the country on the end, since every place the
/// search offers is in India: "Valparai, Tamil Nadu, India" → "Valparai, Tamil
/// Nadu".
String shortPlaceDescription(String description) {
  final parts = description
      .split(',')
      .map((p) => p.trim())
      .where((p) => p.isNotEmpty)
      .toList();
  if (parts.length > 1 && parts.last.toLowerCase() == 'india')
    parts.removeLast();
  return parts.join(', ');
}

/// What someone typed, tidied into a label, or null if there is nothing usable.
String? typedPlace(String raw) {
  final text = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (text.length < 2) return null;
  return text.length > maxPlaceLength
      ? text.substring(0, maxPlaceLength)
      : text;
}
