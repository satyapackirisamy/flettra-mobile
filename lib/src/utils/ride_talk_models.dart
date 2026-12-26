import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

/// Ride talk's limits and wire format, shared by the service and the screen.
///
/// The server holds the same limits (`backend/src/ride-talk/talk-rules.ts`)
/// and is the one that enforces them; these are here so the app never sends
/// what would be refused, and never plays what it should not.
abstract final class TalkLimits {
  /// The longest clip: recording stops here by itself and the clip is sent.
  static const Duration maxClip = Duration(seconds: 30);

  /// Shorter than this is a slipped thumb, not speech: nothing is sent.
  static const Duration minClip = Duration(milliseconds: 500);

  /// The server refuses a bigger file.
  static const int maxClipBytes = 200 * 1024;

  /// A clip older than this is not played: the moment has passed.
  static const Duration keep = Duration(minutes: 2);

  /// A press shorter than this is a tap, and two taps this close are a
  /// double tap.
  static const Duration tap = Duration(milliseconds: 300);
  static const Duration doubleTap = Duration(milliseconds: 450);

  /// The quiet between two clips played one after the other.
  static const Duration gap = Duration(milliseconds: 350);

  /// One loudness level is kept for each of these of a clip.
  static const Duration levelEvery = Duration(milliseconds: 100);
  static const int maxLevel = 15;
  static const int maxLevels = 320;

  /// The only format: AAC in an MPEG-4 file, 16 kHz, one channel.
  static const String codec = 'aac-m4a';
  static const int sampleRate = 16000;
  static const int bitRate = 24000;
}

/// A rider who has ride talk on.
class TalkRider {
  const TalkRider({required this.userId, required this.name});

  final String userId;
  final String name;

  static List<TalkRider> listOf(Object? raw) {
    if (raw is! List) return const [];
    final out = <TalkRider>[];
    for (final e in raw) {
      if (e is! Map) continue;
      final id = '${e['userId'] ?? ''}';
      if (id.isEmpty || out.any((r) => r.userId == id)) continue;
      out.add(TalkRider(userId: id, name: talkName(e['name'])));
    }
    return out;
  }
}

/// Who holds the floor. [userId] is null when the server will not say: the
/// talker and this rider are on either side of a block.
class TalkFloor {
  const TalkFloor({this.userId, this.name});

  final String? userId;
  final String? name;

  /// Null for "nobody is talking".
  static TalkFloor? of(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['userId'];
    final name = raw['name'];
    return TalkFloor(
      userId: id == null || '$id'.isEmpty ? null : '$id',
      name: name == null || '$name'.trim().isEmpty ? null : '$name'.trim(),
    );
  }

  /// "Arun is talking", or "Another rider is talking" with no name.
  String get line => name == null ? 'Another rider is talking' : '$name is talking';
}

/// Who is on air on this phone right now: whose photo wears the talking ring.
///
/// Two riders can be, and no others: the one whose clip is playing here,
/// and this rider while their own microphone is live. A rider who only holds
/// the floor is not, until their clip plays: nothing of theirs can be heard
/// yet. Every surface that draws the ring asks this, so the map, the riders
/// strip and the ride talk screen can never disagree.
class TalkOnAir {
  const TalkOnAir({this.heardId, this.heardName, this.me = false, this.myId});

  /// Nobody is talking: no ring anywhere.
  static const TalkOnAir nobody = TalkOnAir();

  /// The rider whose clip is playing here now, or null.
  final String? heardId;

  /// Their first name as the server sent it.
  final String? heardName;

  /// This rider is talking: their microphone is live.
  final bool me;

  /// This rider's own id, when it is known.
  final String? myId;

  bool get nobodyTalking => heardId == null && !me;

  /// Whether [userId]'s photo wears the ring.
  bool rings(String? userId) {
    if (userId == null || userId.isEmpty) return false;
    return userId == heardId || (me && userId == myId);
  }

  /// "Kabir is talking" for the rider being heard, in [TalkFloor.line]'s
  /// words; "You are talking" for this rider; null for anyone else.
  String? lineFor(String? userId) {
    if (!rings(userId)) return null;
    if (userId == myId) return 'You are talking';
    return TalkFloor(userId: heardId, name: heardName).line;
  }

  /// The words on the small tag above [userId]'s pin on the map, or null for
  /// no tag: this rider's own pin has the ring and no tag.
  String? tagFor(String? userId) =>
      userId != null && userId == myId ? null : lineFor(userId);

  @override
  bool operator ==(Object other) =>
      other is TalkOnAir &&
      other.heardId == heardId &&
      other.heardName == heardName &&
      other.me == me &&
      other.myId == myId;

  @override
  int get hashCode => Object.hash(heardId, heardName, me, myId);

  @override
  String toString() =>
      'TalkOnAir(heard: $heardId "$heardName", me: $me, myId: $myId)';
}

/// The one rule for the talking ring. [playing] is the clip playing on this
/// phone, [micLive] whether this rider's microphone is live (held or locked
/// on), [myId] who this rider is.
TalkOnAir talkOnAir({
  required TalkClip? playing,
  required bool micLive,
  required String? myId,
}) {
  if (playing == null && !micLive) return TalkOnAir.nobody;
  return TalkOnAir(
    heardId: playing?.userId,
    heardName: playing?.name,
    me: micLive,
    myId: myId,
  );
}

/// A first name as the server sent it, or "A rider".
String talkName(Object? raw) {
  final s = '${raw ?? ''}'.trim();
  return s.isEmpty ? 'A rider' : s;
}

/// A voice clip that arrived.
class TalkClip {
  TalkClip({
    required this.id,
    required this.rideId,
    required this.userId,
    required this.name,
    required this.duration,
    required this.audio,
    required this.levels,
    required this.sentAt,
    required this.replay,
  });

  final String id;
  final String rideId;
  final String userId;
  final String name;
  final Duration duration;
  final Uint8List audio;

  /// Loudness, 0 to 1, one for each [TalkLimits.levelEvery] of the clip.
  final List<double> levels;

  /// When it was said, on this phone's clock: the moment it arrived less the
  /// age the server gave it.
  final DateTime sentAt;

  /// Sent again by the server to a rider who had just joined or come back.
  final bool replay;

  bool expiredAt(DateTime now) => now.difference(sentAt) >= TalkLimits.keep;

  /// How loud the clip is [into] it, 0 to 1. Zero outside it or with no
  /// levels.
  double levelAt(Duration into) {
    if (levels.isEmpty || into.isNegative) return 0;
    final i = into.inMilliseconds ~/ TalkLimits.levelEvery.inMilliseconds;
    return i < levels.length ? levels[i] : 0;
  }

  /// Reads a `rideTalkClip` event. Null for anything that is not a playable
  /// clip: a missing id, another format, sound that does not decode, a file
  /// too big, or a length outside the limits.
  static TalkClip? parse(Object? raw, {required DateTime now}) {
    if (raw is! Map) return null;
    final id = '${raw['id'] ?? ''}';
    final rideId = '${raw['rideId'] ?? ''}';
    final userId = '${raw['userId'] ?? ''}';
    if (id.isEmpty || rideId.isEmpty || userId.isEmpty) return null;
    if (raw['codec'] != TalkLimits.codec) return null;

    final ms = raw['durationMs'];
    if (ms is! num || ms <= 0) return null;
    // A little over the cap is a recorder that stopped late; more is not ours.
    if (ms > TalkLimits.maxClip.inMilliseconds + 2000) return null;

    final text = raw['audio'];
    if (text is! String || text.isEmpty) return null;
    // Checked before decoding, so an oversized message costs nothing.
    if (text.length > (TalkLimits.maxClipBytes / 3).ceil() * 4) return null;
    Uint8List audio;
    try {
      audio = base64Decode(text);
    } catch (_) {
      return null;
    }
    if (audio.length < 16 || audio.length > TalkLimits.maxClipBytes) return null;

    final age = raw['ageMs'];
    final ageMs = age is num && age > 0 ? age.toInt() : 0;
    return TalkClip(
      id: id,
      rideId: rideId,
      userId: userId,
      name: talkName(raw['name']),
      duration: Duration(milliseconds: ms.toInt()),
      audio: audio,
      levels: _levelsOf(raw['levels']),
      sentAt: now.subtract(Duration(milliseconds: ageMs)),
      replay: raw['replay'] == true,
    );
  }

  static List<double> _levelsOf(Object? raw) {
    if (raw is! List) return const [];
    final out = <double>[];
    for (final v in raw.take(TalkLimits.maxLevels)) {
      out.add(v is num ? (v / TalkLimits.maxLevel).clamp(0.0, 1.0).toDouble() : 0);
    }
    return out;
  }
}

/// A clip this rider recorded, on its way to the server.
class OutgoingClip {
  OutgoingClip({
    required this.clipId,
    required this.rideId,
    required this.duration,
    required this.audio,
    required this.levels,
    required this.recordedAt,
  });

  final String clipId;
  final String rideId;
  final Duration duration;
  final Uint8List audio;

  /// 0 to [TalkLimits.maxLevel], one per [TalkLimits.levelEvery].
  final List<int> levels;
  final DateTime recordedAt;

  bool expiredAt(DateTime now) => now.difference(recordedAt) >= TalkLimits.keep;

  Map<String, dynamic> toPayload() => {
        'rideId': rideId,
        'clipId': clipId,
        'codec': TalkLimits.codec,
        'durationMs': duration.inMilliseconds,
        'audio': base64Encode(audio),
        'levels': levels,
      };
}

/// A microphone level in dBFS (0 is full scale, about -60 is a quiet room)
/// as a bar height from 0 to 1.
double talkLevelOf(double dbfs) {
  if (dbfs.isNaN) return 0;
  const floor = -55.0;
  if (dbfs <= floor) return 0;
  if (dbfs >= 0) return 1;
  // Speech sits in the top 35 dB; a square root lifts the quiet end so the
  // bars move for a normal voice and not only for a shout.
  return math.sqrt((dbfs - floor) / -floor).clamp(0.0, 1.0);
}

/// [level] (0 to 1) as the whole number the server carries.
int talkLevelStep(double level) =>
    (level.clamp(0.0, 1.0) * TalkLimits.maxLevel).round();

final math.Random _random = math.Random.secure();

/// An id for a clip, unique enough for the server to recognise a second send
/// of the same one.
String newTalkClipId() {
  const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
  final b = StringBuffer();
  for (var i = 0; i < 20; i++) {
    b.write(chars[_random.nextInt(chars.length)]);
  }
  return b.toString();
}

/// "0:07" for a recording or a clip.
String talkClock(Duration d) {
  final s = d.inSeconds < 0 ? 0 : d.inSeconds;
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}
