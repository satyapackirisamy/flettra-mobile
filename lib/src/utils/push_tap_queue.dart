/// Keeps a tapped push that cannot be opened yet, until it can.
///
/// A tap can land before there is anything to open it on: the app is still
/// starting from cold, or no rider is signed in yet. The tap is held — one at
/// a time, the latest wins — and opened once a rider reaches the main screen.
///
/// Kept free of Flutter and Firebase imports so the rules can be tested on
/// their own; [T] is the message type.
library;

/// How long a held tap stays worth opening. Signing back in after longer
/// than this is a fresh visit, not the answer to that notification.
const Duration pushTapMaxAge = Duration(minutes: 5);

class PushTapQueue<T> {
  PushTapQueue({DateTime Function()? clock, this.maxAge = pushTapMaxAge})
      : _now = clock ?? DateTime.now;

  final Duration maxAge;
  final DateTime Function() _now;

  /// The ids of taps already taken in, so the launch tap read at start-up
  /// and the same tap heard as "opened the app" are opened only once.
  final Set<String> _seen = {};

  T? _held;
  DateTime? _heldAt;

  /// Takes in a tapped message. False for one already taken in, which must
  /// not be opened again. A message without an id cannot be told apart, so
  /// it is always taken.
  bool accept(String? messageId) {
    if (messageId == null || messageId.isEmpty) return true;
    return _seen.add(messageId);
  }

  /// Holds [message] until [take]; replaces any tap held before it.
  void hold(T message) {
    _held = message;
    _heldAt = _now();
  }

  /// A tap is held and still fresh enough to open.
  bool get hasPending {
    final at = _heldAt;
    if (_held == null || at == null) return false;
    if (_now().difference(at) > maxAge) {
      clear();
      return false;
    }
    return true;
  }

  /// The held tap, if it is still fresh, and lets go of it.
  T? take() {
    final message = hasPending ? _held : null;
    clear();
    return message;
  }

  /// Drops the held tap: at sign-out, so the next rider never lands on the
  /// last one's notification.
  void clear() {
    _held = null;
    _heldAt = null;
  }
}
