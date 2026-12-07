import 'package:url_launcher/url_launcher.dart';

/// Where Flettra's legal pages live.
///
/// Registration asks people to agree to both, and the stores require that an
/// app with user content shows its terms — so "Terms of Service" and "Privacy
/// Policy" must open a real page wherever they appear. Keep these in step with
/// the routes in `frontend/src/App.tsx`.
const String termsUrl = 'https://flettra.com/terms';
const String privacyUrl = 'https://flettra.com/privacy';

/// Opens a legal page in a browser sheet over the app, so someone half-way
/// through signing up comes back to the form they were filling in.
///
/// Returns false when the page could not be opened (no browser, or the
/// platform refused) so the caller can tell the user where to find it.
Future<bool> openLegalPage(String url) async {
  try {
    return await launchUrl(Uri.parse(url), mode: LaunchMode.inAppBrowserView);
  } catch (_) {
    return false;
  }
}
