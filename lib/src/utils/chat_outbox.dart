/// Messages written while a chat's connection is down, sent when it is back.
///
/// A message goes out only on a live connection. The socket library would
/// otherwise keep one written while offline and send it on reconnect by
/// itself, out of sight: a photo marked failed meanwhile and retried then
/// went out twice. Held here instead, each message is sent exactly once, by
/// [flush], and a photo already waiting cannot be queued a second time.
class ChatOutbox {
  final List<HeldMessage> _held = [];

  bool get isEmpty => _held.isEmpty;
  bool get isNotEmpty => _held.isNotEmpty;

  /// Sends [fields] now when [connected], otherwise holds them. [photo] is the
  /// photo's bubble, so the same photo is never held twice. True when it
  /// went out now.
  bool sendOrHold(
    Map<String, dynamic> fields, {
    required bool connected,
    required void Function(Map<String, dynamic> fields) emit,
    Map<String, dynamic>? photo,
  }) {
    if (photo != null && holdsPhoto(photo)) return false;
    if (!connected) {
      _held.add(HeldMessage(fields, photo));
      return false;
    }
    emit(fields);
    return true;
  }

  /// Whether this photo's bubble is already waiting to go out.
  bool holdsPhoto(Map<dynamic, dynamic> photo) =>
      _held.any((h) => identical(h.photo, photo));

  /// Whether a text message with this content is waiting.
  bool holdsText(Object? content) =>
      _held.any((h) => h.photo == null && h.fields['content'] == content);

  /// Takes everything out, in the order written, to send or give up on.
  List<HeldMessage> takeAll() {
    final all = List<HeldMessage>.from(_held);
    _held.clear();
    return all;
  }
}

/// One message waiting in a [ChatOutbox].
class HeldMessage {
  const HeldMessage(this.fields, this.photo);

  /// What the socket sends.
  final Map<String, dynamic> fields;

  /// The bubble of a photo, or null for text.
  final Map<String, dynamic>? photo;
}
