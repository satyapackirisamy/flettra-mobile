import 'package:flutter/foundation.dart';

import '../utils/rider_gender.dart';
import 'api_service.dart';
import 'session.dart';

/// What the app knows about the signed-in rider's own answer to "Which fits
/// you?", for women-only and men-only rides.
@immutable
class MyGender {
  /// Not read yet, or read from a server that does not send the field.
  const MyGender.unknown()
      : known = false,
        gender = null;

  /// Read from the profile. Null [gender] means the rider was never asked.
  const MyGender(this.gender) : known = true;

  final bool known;
  final RiderGender? gender;

  /// The one state the app asks in: the profile was read and holds no answer.
  bool get neverAsked => known && gender == null;

  @override
  bool operator ==(Object other) =>
      other is MyGender && other.known == known && other.gender == gender;

  @override
  int get hashCode => Object.hash(known, gender);
}

/// The signed-in rider's own answer, kept for as long as they are signed in.
/// Every read of `GET /users/profile` may feed it through [noteMyProfile];
/// [saveMyGender] changes it. Never anyone else's, and never drawn outside
/// Edit profile and the question sheet.
final ValueNotifier<MyGender> myGender =
    ValueNotifier<MyGender>(const MyGender.unknown());

bool _watchingSession = false;

/// A session the server ended takes the answer with it, as sign-out does.
void _watchSession() {
  if (_watchingSession) return;
  _watchingSession = true;
  Session.expired.addListener(forgetMyGender);
}

/// [profile] is my own profile as `GET /users/profile` just sent it. A server
/// that predates the field sends none: what is known stays as it was, so the
/// app never asks a question the server cannot keep the answer to.
void noteMyProfile(Object? profile) {
  if (profile is! Map || !profile.containsKey('gender')) return;
  _watchSession();
  myGender.value = MyGender(RiderGender.fromApi(profile['gender']));
}

/// Sign-out: the next rider starts with nothing of this one's.
void forgetMyGender() => myGender.value = const MyGender.unknown();

/// What is known, reading the profile first when nothing is yet. A failed
/// read answers unknown rather than throwing: the server has the last word
/// on anything that depends on it.
Future<MyGender> readMyGender({ApiService? api}) async {
  if (myGender.value.known) return myGender.value;
  try {
    final res = await (api ?? ApiService()).getProfile();
    noteMyProfile(res.data);
  } catch (_) {}
  return myGender.value;
}

/// Saves my answer with `PATCH /users/profile`, the only request that ever
/// carries it, and keeps it. Throws what the request threw.
Future<RiderGender> saveMyGender(RiderGender gender, {ApiService? api}) async {
  await (api ?? ApiService()).updateProfile({'gender': gender.apiValue});
  _watchSession();
  myGender.value = MyGender(gender);
  return gender;
}
