/// Puts a freshly fetched chat history together with what is already on
/// screen, without showing any message twice.
///
/// [history] is the server's list, oldest first. A message from [current]
/// is kept as well when it has an id the history does not and was sent after
/// the history's last message: it came over the socket while the history was
/// on its way. Older ones are left out, since the server may only send the
/// latest page. Pending bubbles (`_pending`) are not kept; the caller adds
/// back the ones still waiting to be sent.
List<dynamic> mergeChatHistory(List<dynamic> history, List<dynamic> current) {
  String? idOf(dynamic m) => m is Map ? m['id']?.toString() : null;
  DateTime? timeOf(dynamic m) =>
      m is Map ? DateTime.tryParse('${m['createdAt'] ?? ''}') : null;

  final known = {for (final m in history) idOf(m)}..remove(null);
  final last = history.isEmpty ? null : timeOf(history.last);

  final merged = List<dynamic>.from(history);
  for (final m in current) {
    if (m is! Map || m['_pending'] == true) continue;
    final id = idOf(m);
    if (id == null || !known.add(id)) continue;
    final at = timeOf(m);
    if (last != null && (at == null || at.isBefore(last))) continue;
    merged.add(m);
  }
  return merged;
}

/// True when [message] has an id that is already in [messages].
bool chatHasMessage(List<dynamic> messages, dynamic message) {
  final id = message is Map ? message['id']?.toString() : null;
  if (id == null) return false;
  return messages.any((m) => m is Map && m['id']?.toString() == id);
}

/// Who sent [m]: the embedded sender's id, or the bare `senderId`.
String? chatSenderId(dynamic m) {
  if (m is! Map) return null;
  final sender = m['sender'];
  if (sender is Map && sender['id'] != null) return sender['id'].toString();
  return m['senderId']?.toString();
}

/// True for a photo message, as the server marks it.
bool isImageMessage(dynamic m) => m is Map && m['messageType'] == 'image';

/// The photo of a message as the server stores it, or ''.
String chatMediaUrl(dynamic m) =>
    m is Map ? (m['mediaUrl'] ?? '').toString().trim() : '';

/// The line a chat list or notification shows for a message: its text, or
/// "Photo" for a photo with no caption.
String chatPreviewText(String? content, {String? messageType}) {
  final text = (content ?? '').trim();
  if (text.isNotEmpty) return text;
  return messageType == 'image' ? 'Photo' : '';
}

/// Whether [data], a message from the server, is the copy of the pending
/// bubble [m]: same sender, same words, same photo.
bool _isEchoOf(dynamic m, Map data) =>
    m is Map &&
    m['_pending'] == true &&
    m['_uploading'] != true &&
    chatSenderId(m) == chatSenderId(data) &&
    (m['content'] ?? '').toString() == (data['content'] ?? '').toString() &&
    chatMediaUrl(m) == chatMediaUrl(data);

/// The index of the pending bubble that [data] is the server's copy of, or
/// -1. The pending copy has no server id, so it is matched on sender, text
/// and photo. A photo still uploading has no photo address yet and never
/// matches.
int indexOfPendingEcho(List<dynamic> messages, Map data) =>
    messages.indexWhere((m) => _isEchoOf(m, data));

/// The pending bubbles in [current] that [history] does not account for:
/// photos still uploading or that failed, and messages the server has not
/// saved yet. One sent and saved meanwhile is in the history, so its pending
/// copy goes.
List<dynamic> pendingStillWaiting(List<dynamic> current, List<dynamic> history) {
  final unmatched = List<dynamic>.from(history);
  final waiting = <dynamic>[];
  for (final m in current) {
    if (m is! Map || m['_pending'] != true) continue;
    if (m['_uploading'] == true || m['_failed'] == true) {
      waiting.add(m);
      continue;
    }
    final i = unmatched.indexWhere((h) => h is Map && _isEchoOf(m, h));
    if (i == -1) {
      waiting.add(m);
    } else {
      // Each saved message accounts for one pending copy only.
      unmatched.removeAt(i);
    }
  }
  return waiting;
}

/// The line of a chat notification ("Priya: See you at the toll"). A photo
/// sent with no caption leaves nothing after the name, so it says "Photo".
String chatNotificationText(String message) {
  final text = message.trim();
  return text.endsWith(':') ? '$text Photo' : text;
}

/// How close to the end of a chat, in points, still counts as "at the end".
const double chatBottomSlack = 48;

/// Whether a chat scrolled to [pixels] of [maxExtent] should follow new
/// messages down. A rider reading older messages is left where they are.
bool shouldStickToBottom(double pixels, double maxExtent) =>
    pixels >= maxExtent - chatBottomSlack;
