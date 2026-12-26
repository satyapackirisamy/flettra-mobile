import 'package:intl/intl.dart';

import 'ride_status.dart';

/// The day after a rest, as `GET /rides/:id` describes it.
class RestNextDay {
  const RestNextDay({required this.day, this.title, this.plannedStart});

  final int day;
  final String? title;
  final String? plannedStart;
}

/// A rider who was far behind when the ride rested.
class RestNote {
  const RestNote({required this.name, this.kmBack, this.lastSeenAt});

  final String name;
  final double? kmBack;
  final DateTime? lastSeenAt;

  /// "Priya" from "Priya Raman".
  String get firstName {
    final parts = name.trim().split(RegExp(r'\s+'));
    return parts.isEmpty || parts.first.isEmpty ? name : parts.first;
  }

  /// "Priya was last seen 40 km back at 6:10 pm." Parts that are missing
  /// are left out.
  String get line {
    final km = kmBack;
    final at = lastSeenAt;
    final words = [
      '$firstName was last seen',
      if (km != null) '${km.round()} km back',
      if (at != null) 'at ${indiaClock(at)}',
    ].join(' ');
    return '$words.';
  }
}

/// A ride resting for the night: the `rest` block of `GET /rides/:id`.
class RideRest {
  const RideRest({
    this.since,
    this.place,
    this.day,
    this.totalDays,
    this.nextDay,
    this.note,
  });

  final DateTime? since;
  final String? place;
  final int? day;
  final int? totalDays;
  final RestNextDay? nextDay;
  final RestNote? note;

  /// The rest of a resting ride; null for any other ride. A resting ride
  /// whose `rest` block is missing still gets an empty one.
  static RideRest? of(Object? ride) {
    if (!rideIsResting(ride)) return null;
    final raw = (ride as Map)['rest'];
    if (raw is! Map) return const RideRest();
    final next = raw['nextDay'];
    final note = raw['note'];
    final nextNum = next is Map ? _int(next['day']) : null;
    final noteName = note is Map ? _text(note['name']) : null;
    return RideRest(
      since: _time(raw['since']),
      place: _text(raw['place']),
      day: _int(raw['day']),
      totalDays: _int(raw['totalDays']),
      nextDay: nextNum == null
          ? null
          : RestNextDay(
              day: nextNum,
              title: _text((next as Map)['title']),
              plannedStart: _text(next['plannedStart'])),
      note: noteName == null
          ? null
          : RestNote(
              name: noteName,
              kmBack: _double((note as Map)['kmBack']),
              lastSeenAt: _time(note['lastSeenAt'])),
    );
  }

  /// Within the first hour of resting the first button reads "Still
  /// riding": the group may only have stopped for a long break.
  static const Duration stillRidingFor = Duration(minutes: 60);

  bool justRested(DateTime now) {
    final at = since;
    return at != null && now.difference(at) < stillRidingFor;
  }

  /// "Day 1 of 5 · done", "Day 1 · done", or null.
  String? get dayLabel {
    final d = day;
    if (d == null) return null;
    final t = totalDays;
    return t == null ? 'Day $d · done' : 'Day $d of $t · done';
  }

  /// "Resting in Madikeri", or "Resting".
  String get headline => place == null ? 'Resting' : 'Resting in $place';

  /// The moon line under the headline.
  String get sharingLine {
    final next = nextDay;
    return next == null
        ? 'Sharing is off.'
        : 'Sharing is off. Day ${next.day} starts by itself when the group moves.';
  }
}

/// "6:10 pm" in India time, whatever zone the phone is set to.
String indiaClock(DateTime t) {
  final ist = t.toUtc().add(const Duration(hours: 5, minutes: 30));
  return DateFormat('h:mm a').format(ist).toLowerCase();
}

String? _text(Object? v) {
  final s = v?.toString().trim();
  return s == null || s.isEmpty || s == 'null' ? null : s;
}

int? _int(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');

double? _double(Object? v) =>
    v is num ? v.toDouble() : double.tryParse('${v ?? ''}');

DateTime? _time(Object? v) => v == null ? null : DateTime.tryParse('$v');
