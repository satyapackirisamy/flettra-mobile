import 'package:posthog_flutter/posthog_flutter.dart';

import 'usage_data.dart';

/// PostHog, behind [UsageSink]. The only file that imports the package.
///
/// The token below only lets a client WRITE events into the Flettra project:
/// PostHog calls it safe to ship in public apps, and it cannot read anything
/// back. It is not a secret.
class PostHogSink implements UsageSink {
  static const String _projectToken =
      'phc_tjLuVPsPN4uQ7yDuT7MZYdsx26vRMGUanRtuC7MkVCaD';

  /// PostHog Cloud, United States. The privacy page says so.
  static const String _host = 'https://us.i.posthog.com';

  @override
  Future<void> start({required bool testBuild}) async {
    final config = PostHogConfig(_projectToken)
      ..host = _host
      // App opened, installed, updated, sent to the background.
      ..captureApplicationLifecycleEvents = true
      // A profile only for a signed-in rider, by account number.
      ..personProfiles = PostHogPersonProfiles.identifiedOnly
      // Everything below is something PostHog would do by itself. Flettra
      // counts screens and named actions and nothing else: no recordings of
      // the screen, no surveys, no push token, no feature flags.
      ..sessionReplay = false
      ..surveys = false
      ..preloadFeatureFlags = false
      ..sendFeatureFlagEvent = false
      ..capturePushNotificationSubscriptions = false
      ..capturePushNotificationOpened = false
      // PostHog's own log, on a developer's build only.
      ..debug = testBuild;
    config.rageClickConfig.enabled = false;
    config.errorTrackingConfig
      ..captureFlutterErrors = false
      ..captureSilentFlutterErrors = false;
    await Posthog().setup(config);
    // A build made on a developer's machine is marked, so its counts can be
    // told apart from riders' in PostHog.
    if (testBuild) await Posthog().register('test_build', true);
  }

  @override
  Future<void> resume() => Posthog().optIn();

  @override
  Future<void> pause() => Posthog().optOut();

  /// The account number alone: no name, email, phone or anything else.
  @override
  Future<void> identify(String accountId) =>
      Posthog().identify(userId: accountId);

  @override
  Future<void> forget() => Posthog().reset();

  @override
  Future<void> count(String name, Map<String, Object> details) =>
      Posthog().capture(eventName: name, properties: details);

  @override
  Future<void> screen(String name) => Posthog().screen(screenName: name);
}
