/// Compile-time switches for work that is built but not yet shown.
///
/// Each is read with `bool.fromEnvironment`, so it is fixed when the app is
/// compiled and there is no runtime toggle a user could reach. Release builds
/// never pass these defines, so everything behind them stays off there.
library;

/// The plans screen and its entry in Settings.
///
/// Off by default. To see it locally:
/// `flutter run --dart-define=FLETTRA_PLANS=true`
const bool plansEnabled = bool.fromEnvironment('FLETTRA_PLANS');
