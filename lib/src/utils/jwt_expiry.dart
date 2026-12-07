import 'dart:convert';

/// When the access token stops being accepted, read from the token itself.
/// Null when it cannot be read, which callers treat as "already expired".
DateTime? jwtExpiry(String token) {
  final parts = token.split('.');
  if (parts.length != 3) return null;
  try {
    final payload = jsonDecode(
      utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
    );
    final exp = payload is Map ? payload['exp'] : null;
    if (exp is! num) return null;
    return DateTime.fromMillisecondsSinceEpoch(exp.toInt() * 1000, isUtc: true);
  } catch (_) {
    return null;
  }
}

/// True when [token] has run out, or will within [margin].
bool jwtExpiresWithin(String token, Duration margin, {DateTime? now}) {
  final expiry = jwtExpiry(token);
  if (expiry == null) return true;
  return !expiry.isAfter((now ?? DateTime.now()).toUtc().add(margin));
}
