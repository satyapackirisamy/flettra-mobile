/// Instagram and YouTube handles on a rider's profile.
///
/// The server stores handles only, never links, and the app builds the link
/// itself. Riders paste all sorts of things into these fields (a full link
/// copied from the app, a link with a tracking query, "@name"), so the input
/// is reduced to the bare handle before it is checked or saved.
library;

/// Instagram usernames: letters, digits, dots and underscores, up to 30.
final RegExp instagramHandlePattern = RegExp(r'^[A-Za-z0-9._]{1,30}$');

/// YouTube channel handles, without the "@": 3 to 30 of letters, digits,
/// dots, underscores and hyphens.
final RegExp youtubeHandlePattern = RegExp(r'^[A-Za-z0-9._-]{3,30}$');

const String instagramError = 'Enter just your Instagram username';
const String youtubeError = 'Enter just your YouTube handle';

/// First path parts of Instagram links that are not a profile.
const _instagramNotProfiles = {
  'p',
  'reel',
  'reels',
  'stories',
  'explore',
  'tv',
  'accounts',
  'direct',
};

/// Reduces what was typed or pasted to an Instagram username.
///
/// "https://www.instagram.com/kaala.rides/?hl=en", "instagram.com/kaala.rides"
/// and "@kaala.rides" all become "kaala.rides". A link that is not to a
/// profile (a post, a reel) is returned trimmed but otherwise unchanged, so
/// it fails [isInstagramHandle] rather than saving the wrong thing.
String cleanInstagram(String input) {
  final text = input.trim();
  final path = _pathAfterHost(text, const ['instagram.com', 'instagr.am']);
  if (path != null) {
    final first = path.isEmpty ? '' : path.first;
    if (first.isEmpty || _instagramNotProfiles.contains(first.toLowerCase())) {
      return text;
    }
    return _dropAt(first);
  }
  return _dropAt(text);
}

/// Reduces what was typed or pasted to a YouTube handle, without the "@".
///
/// "https://www.youtube.com/@KaalaRides/videos?si=x", "youtube.com/@KaalaRides"
/// and "@KaalaRides" all become "KaalaRides". Links that are not to a handle
/// (a video, "/channel/UC…", "/c/…") are returned trimmed but otherwise
/// unchanged, so they fail [isYoutubeHandle].
String cleanYoutube(String input) {
  final text = input.trim();
  final path = _pathAfterHost(text, const ['youtube.com', 'youtu.be']);
  if (path != null) {
    final first = path.isEmpty ? '' : path.first;
    if (!first.startsWith('@')) return text;
    return first.substring(1);
  }
  return _dropAt(text);
}

bool isInstagramHandle(String handle) =>
    instagramHandlePattern.hasMatch(handle);

bool isYoutubeHandle(String handle) => youtubeHandlePattern.hasMatch(handle);

/// The message to show under the Instagram field, or null when it is fine.
/// Empty is fine: it clears the link.
String? checkInstagram(String input) {
  final handle = cleanInstagram(input);
  if (handle.isEmpty || isInstagramHandle(handle)) return null;
  return instagramError;
}

/// The message to show under the YouTube field, or null when it is fine.
/// Empty is fine: it clears the link.
String? checkYoutube(String input) {
  final handle = cleanYoutube(input);
  if (handle.isEmpty || isYoutubeHandle(handle)) return null;
  return youtubeError;
}

Uri instagramUri(String handle) => Uri.parse('https://instagram.com/$handle');

Uri youtubeUri(String handle) => Uri.parse('https://youtube.com/@$handle');

/// A rider's links as the profile shows them: only handles that are set and
/// well formed. A server that predates links sends neither, and nothing shows.
class ProfileLinks {
  const ProfileLinks({this.instagram, this.youtube});

  final String? instagram;
  final String? youtube;

  bool get isEmpty => instagram == null && youtube == null;

  static ProfileLinks fromUser(Map<String, dynamic>? user) {
    String? read(Object? raw, String Function(String) clean,
        bool Function(String) valid) {
      if (raw is! String) return null;
      final handle = clean(raw);
      return handle.isNotEmpty && valid(handle) ? handle : null;
    }

    return ProfileLinks(
      instagram: read(user?['instagram'], cleanInstagram, isInstagramHandle),
      youtube: read(user?['youtube'], cleanYoutube, isYoutubeHandle),
    );
  }
}

/// What the Links section of Edit profile adds to the save.
class LinkEdits {
  const LinkEdits(
      {this.instagramError, this.youtubeError, this.changes = const {}});

  final String? instagramError;
  final String? youtubeError;

  /// Only the links that changed: the handle, or null to clear it. Left out
  /// when unchanged, so a save that does not touch links sends exactly what
  /// an older server accepts.
  final Map<String, String?> changes;

  bool get ok => instagramError == null && youtubeError == null;
}

/// Checks the two fields against what is saved and works out what to send.
LinkEdits checkLinkEdits({
  required String instagram,
  required String youtube,
  Object? savedInstagram,
  Object? savedYoutube,
}) {
  final igError = checkInstagram(instagram);
  final ytError = checkYoutube(youtube);
  if (igError != null || ytError != null) {
    return LinkEdits(instagramError: igError, youtubeError: ytError);
  }
  String? orNull(String s) => s.isEmpty ? null : s;
  String? saved(Object? raw) =>
      raw is String && raw.trim().isNotEmpty ? raw.trim() : null;

  final ig = orNull(cleanInstagram(instagram));
  final yt = orNull(cleanYoutube(youtube));
  return LinkEdits(changes: {
    if (ig != saved(savedInstagram)) 'instagram': ig,
    if (yt != saved(savedYoutube)) 'youtube': yt,
  });
}

String _dropAt(String s) => s.startsWith('@') ? s.substring(1).trim() : s;

/// The path parts after one of [hosts], or null when [text] is not a link to
/// one of them. Accepts the scheme and "www."/"m." being there or not, and
/// drops any query or fragment.
List<String>? _pathAfterHost(String text, List<String> hosts) {
  var rest = text.replaceFirst(RegExp(r'^[a-zA-Z]+://'), '');
  rest = rest.replaceFirst(RegExp(r'^(www\.|m\.)', caseSensitive: false), '');
  final lower = rest.toLowerCase();
  for (final host in hosts) {
    if (lower == host ||
        lower.startsWith('$host/') ||
        lower.startsWith('$host?') ||
        lower.startsWith('$host#')) {
      var path = rest.substring(host.length);
      final cut = path.indexOf(RegExp(r'[?#]'));
      if (cut != -1) path = path.substring(0, cut);
      return path.split('/').where((p) => p.isNotEmpty).toList();
    }
  }
  return null;
}
