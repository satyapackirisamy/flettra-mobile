import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'session.dart';
import 'usage_data_posthog.dart';

/// The actions Flettra counts. The name in brackets is what PostHog shows.
///
/// An action says THAT something happened, never what was written, where it
/// was, or who else was there. Add one here, never as a loose string.
enum UsageEvent {
  signedUp('signed_up'),
  signedIn('signed_in'),
  onboardingCompleted('onboarding_completed'),
  rideCreated('ride_created'),
  joinRequested('join_requested'),
  joinAnswered('join_answered'),
  rideStarted('ride_started'),
  rideEnded('ride_ended'),
  rideCancelled('ride_cancelled'),
  rideLeft('ride_left'),
  rideRated('ride_rated'),
  signalSent('signal_sent'),
  sosSent('sos_sent'),
  hazardReported('hazard_reported'),
  packingItemAdded('packing_item_added'),
  packingItemClaimed('packing_item_claimed'),
  medicalCardSaved('medical_card_saved'),
  passwordChanged('password_changed'),
  pollAsked('poll_asked'),
  pollVoted('poll_voted'),
  expenseAdded('expense_added'),
  postCreated('post_created'),
  commentAdded('comment_added'),
  groupCreated('group_created'),
  groupJoined('group_joined'),
  buddyRequested('buddy_requested'),
  buddyAccepted('buddy_accepted'),
  vehicleAdded('vehicle_added'),
  tourFinished('tour_finished'),
  tourSkipped('tour_skipped'),
  themeChanged('theme_changed');

  const UsageEvent(this.wire);
  final String wire;
}

/// The few details an action may carry. Each holds a yes or no, a small whole
/// number, or one short code word such as `car`: see [UsageData.clean].
enum UsageDetail {
  transport('transport'),
  visibility('visibility'),
  kind('kind'),
  accepted('accepted'),
  page('page'),
  theme('theme');

  const UsageDetail(this.wire);
  final String wire;
}

/// The screens counted when they open.
enum UsageScreen {
  rides('rides'),
  feed('feed'),
  clubs('clubs'),
  messages('messages'),
  you('you'),
  rideDetails('ride_details'),
  createRide('create_ride'),
  editRide('edit_ride'),
  ridePlan('ride_plan'),
  rideSearch('ride_search'),
  liveMap('live_map'),
  rideTalk('ride_talk'),
  rideRecap('ride_recap'),
  routeWeather('route_weather'),
  chat('chat'),
  notifications('notifications'),
  expenses('expenses'),
  settleUp('settle_up'),
  packingList('packing_list'),
  medicalCard('medical_card'),
  createPost('create_post'),
  postDetail('post_detail'),
  riderProfile('rider_profile'),
  garage('garage'),
  passport('passport'),
  yourStats('your_stats'),
  leaderboard('leaderboard'),
  featuresTour('features_tour'),
  welcomeTour('welcome_tour'),
  usageData('usage_data'),
  changePassword('change_password');

  const UsageScreen(this.wire);
  final String wire;
}

/// Who is signed in, as far as counting goes: an account number and whether
/// the account is left out. Read from the sign-in token; the name and email
/// in that token are never looked at.
@immutable
class UsageAccount {
  const UsageAccount(this.id, {required this.leftOut});

  final String id;

  /// Admins and test accounts are not riders: nothing of theirs is counted.
  final bool leftOut;

  static UsageAccount? fromToken(String? token) {
    if (token == null) return null;
    final parts = token.split('.');
    if (parts.length != 3) return null;
    try {
      final body = jsonDecode(
          utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))));
      if (body is! Map) return null;
      final id = body['sub'];
      if (id is! String || id.isEmpty) return null;
      final admin = body['role']?.toString().toLowerCase() == 'admin';
      return UsageAccount(id, leftOut: admin || body['test'] == true);
    } catch (_) {
      return null;
    }
  }
}

/// Where the counts go. The app talks to this, so a test can stand in for
/// PostHog and nothing else in the app imports the PostHog package.
abstract class UsageSink {
  /// Sets the service up. Called once, and only when there is something to
  /// count: until then the service is never started.
  Future<void> start({required bool testBuild});
  Future<void> resume();
  Future<void> pause();
  Future<void> identify(String accountId);
  Future<void> forget();
  Future<void> count(String name, Map<String, Object> details);
  Future<void> screen(String name);
}

/// Usage data: which screens are opened and which actions are taken, so the
/// team can see what riders use and where they get stuck.
///
/// On for every rider unless they turn it off in Settings. Counted only:
///  - in a release build (or one built with `--dart-define=USAGE_DATA=true`),
///  - for a signed-in rider who is not an admin or a test account,
///  - while the Settings switch is on.
/// Outside that the service is not even started. Nothing here can throw into
/// the app: a failure to count is dropped.
class UsageData {
  UsageData._();
  static final UsageData instance = UsageData._();

  static const String _prefKey = 'usage_data_enabled';

  static const bool _buildCounts =
      kReleaseMode || bool.fromEnvironment('USAGE_DATA');

  /// The Settings switch. On until the rider turns it off.
  final ValueNotifier<bool> enabled = ValueNotifier<bool>(true);

  UsageSink _sink = PostHogSink();
  bool _counts = _buildCounts;

  bool _ready = false;
  bool _started = false;
  bool? _paused;
  bool _running = false;
  String? _known;
  UsageAccount? _who;
  Future<void> _line = Future<void>.value();

  /// Reads the rider's choice and who is signed in, then starts counting if
  /// it should. Called once from `main`, not awaited.
  Future<void> start() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      enabled.value = prefs.getBool(_prefKey) ?? true;
    } catch (_) {}
    try {
      const storage = FlutterSecureStorage();
      _who = UsageAccount.fromToken(await storage.read(key: Session.accessKey));
    } catch (_) {}
    _ready = true;
    return _queue(_sync);
  }

  /// A sign-in token was saved: a sign-in, a new account, or a renewal.
  void tokenSaved(Object? token) {
    final who = UsageAccount.fromToken(token is String ? token : null);
    if (who == null) return;
    _who = who;
    _queue(_sync);
  }

  /// The session ended, by the rider or because the server refused it.
  void signedOut() {
    _who = null;
    _queue(_sync);
  }

  /// The Settings switch was moved.
  Future<void> setEnabled(bool on) async {
    enabled.value = on;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefKey, on);
    } catch (_) {}
    return _queue(_sync);
  }

  void count(UsageEvent event,
      [Map<UsageDetail, Object?> details = const {}]) {
    _queue(() async {
      if (_running) await _sink.count(event.wire, clean(details));
    });
  }

  void screen(UsageScreen screen) {
    _queue(() async {
      if (_running) await _sink.screen(screen.wire);
    });
  }

  /// A server call finished well. Counts the action it stands for, if any.
  void requestDone(String method, String path, Object? data) {
    final action = actionFor(method, path, data);
    if (action != null) count(action.$1, action.$2);
  }

  Future<void> _sync() async {
    if (!_ready) return;
    final who = _who;
    final run = _counts && enabled.value && who != null && !who.leftOut;
    if (run) {
      if (!_started) {
        await _sink.start(testBuild: !kReleaseMode);
        _started = true;
      }
      // Always after a start: a pause from an earlier launch is remembered by
      // the service itself.
      if (_paused != false) {
        await _sink.resume();
        _paused = false;
      }
      if (_known != who.id) {
        if (_known != null) await _sink.forget();
        await _sink.identify(who.id);
        _known = who.id;
      }
      _running = true;
    } else {
      _running = false;
      if (_started && _paused != true) {
        await _sink.forget();
        _known = null;
        await _sink.pause();
        _paused = true;
      }
    }
  }

  /// One thing at a time, in the order asked, and never an error out.
  Future<void> _queue(Future<void> Function() job) {
    return _line = _line.then((_) async {
      try {
        await job();
      } catch (e) {
        debugPrint('[UsageData] dropped: $e');
      }
    });
  }

  static final RegExp _codeWord = RegExp(r'^[a-z][a-z0-9_]{0,31}$');

  /// Keeps a yes or no, a whole number from 0 to 999, or one lower-case code
  /// word. Anything else is dropped: free text, names, addresses, amounts and
  /// positions cannot pass, whatever a caller hands in.
  @visibleForTesting
  static Map<String, Object> clean(Map<UsageDetail, Object?> details) {
    final out = <String, Object>{};
    details.forEach((key, value) {
      if (value is bool) {
        out[key.wire] = value;
      } else if (value is int && value >= 0 && value <= 999) {
        out[key.wire] = value;
      } else if (value is String && _codeWord.hasMatch(value)) {
        out[key.wire] = value;
      }
    });
    return out;
  }

  static final List<(String, RegExp, UsageEvent)> _actions = [
    ('POST', RegExp(r'^/rides$'), UsageEvent.rideCreated),
    ('POST', RegExp(r'^/rides/[^/]+/request$'), UsageEvent.joinRequested),
    ('POST', RegExp(r'^/rides/requests/[^/]+/respond$'),
        UsageEvent.joinAnswered),
    ('POST', RegExp(r'^/rides/[^/]+/start$'), UsageEvent.rideStarted),
    ('POST', RegExp(r'^/rides/[^/]+/complete$'), UsageEvent.rideEnded),
    ('POST', RegExp(r'^/rides/[^/]+/cancel$'), UsageEvent.rideCancelled),
    ('POST', RegExp(r'^/rides/[^/]+/leave$'), UsageEvent.rideLeft),
    ('POST', RegExp(r'^/ratings$'), UsageEvent.rideRated),
    ('POST', RegExp(r'^/rides/[^/]+/signals$'), UsageEvent.signalSent),
    ('POST', RegExp(r'^/rides/[^/]+/sos$'), UsageEvent.sosSent),
    ('POST', RegExp(r'^/road-hazards$'), UsageEvent.hazardReported),
    ('POST', RegExp(r'^/rides/[^/]+/packing$'), UsageEvent.packingItemAdded),
    ('POST', RegExp(r'^/rides/[^/]+/packing/[^/]+/claim$'),
        UsageEvent.packingItemClaimed),
    ('PUT', RegExp(r'^/users/me/medical-card$'), UsageEvent.medicalCardSaved),
    ('POST', RegExp(r'^/auth/change-password$'), UsageEvent.passwordChanged),
    // Only that it happened: never the question, the answers or the pick.
    ('POST', RegExp(r'^/chat/polls$'), UsageEvent.pollAsked),
    ('POST', RegExp(r'^/chat/polls/[^/]+/vote$'), UsageEvent.pollVoted),
    ('POST', RegExp(r'^/expenses$'), UsageEvent.expenseAdded),
    ('POST', RegExp(r'^/timeline$'), UsageEvent.postCreated),
    ('POST', RegExp(r'^/timeline/[^/]+/comments$'), UsageEvent.commentAdded),
    ('POST', RegExp(r'^/groups$'), UsageEvent.groupCreated),
    ('POST', RegExp(r'^/groups/[^/]+/join$'), UsageEvent.groupJoined),
    ('POST', RegExp(r'^/users/buddies/requests/[^/]+$'),
        UsageEvent.buddyRequested),
    ('POST', RegExp(r'^/users/buddies/requests/[^/]+/accept$'),
        UsageEvent.buddyAccepted),
    ('POST', RegExp(r'^/users/me/vehicles$'), UsageEvent.vehicleAdded),
    ('PATCH', RegExp(r'^/users/onboarding/complete$'),
        UsageEvent.onboardingCompleted),
  ];

  /// The action a finished server call stands for. Only the shape of the
  /// address is read (never the ids in it), and from what was sent only the
  /// few code words named here.
  @visibleForTesting
  static (UsageEvent, Map<UsageDetail, Object?>)? actionFor(
      String method, String path, Object? data) {
    final verb = method.toUpperCase();
    final query = path.indexOf('?');
    final where = query < 0 ? path : path.substring(0, query);
    for (final (m, shape, event) in _actions) {
      if (m != verb || !shape.hasMatch(where)) continue;
      final sent = data is Map ? data : const <Object?, Object?>{};
      return (
        event,
        switch (event) {
          UsageEvent.rideCreated => {
              UsageDetail.transport: sent['transportMode'],
              UsageDetail.visibility: sent['visibility'],
            },
          UsageEvent.joinAnswered => {
              UsageDetail.accepted: sent['status'] == 'accepted',
            },
          UsageEvent.signalSent => {UsageDetail.kind: sent['kind']},
          _ => const <UsageDetail, Object?>{},
        },
      );
    }
    return null;
  }

  /// Waits for everything asked so far.
  @visibleForTesting
  Future<void> get settled => _line;

  /// Puts a stand-in service in place and forgets everything, for a test.
  @visibleForTesting
  void debugReset({UsageSink? sink, bool counts = true}) {
    _sink = sink ?? PostHogSink();
    _counts = counts;
    enabled.value = true;
    _ready = false;
    _started = false;
    _paused = null;
    _running = false;
    _known = null;
    _who = null;
    _line = Future<void>.value();
  }
}
