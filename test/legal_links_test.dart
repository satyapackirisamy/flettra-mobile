import 'dart:io';

import 'package:flettra_mobile/src/utils/legal_links.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('legal pages are https pages on flettra.com', () {
    for (final url in [termsUrl, privacyUrl]) {
      final uri = Uri.parse(url);
      expect(uri.scheme, 'https', reason: url);
      expect(uri.host, 'flettra.com', reason: url);
    }
    expect(Uri.parse(termsUrl).path, '/terms');
    expect(Uri.parse(privacyUrl).path, '/privacy');
  });

  // Registration shipped for months with "Terms of Service" and "Privacy
  // Policy" styled as links that did nothing, and onboarding had a "Privacy
  // Policy" button with an empty handler. A screen that names a legal page as
  // a link has to open it.
  test('every screen that names a legal page links to it', () {
    final label = RegExp(r'''['"](Terms of Service|Privacy Policy)['"]''');
    final offenders = <String>[];

    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (entity.path.endsWith('utils/legal_links.dart')) continue;
      final source = entity.readAsStringSync();
      if (!label.hasMatch(source)) continue;
      if (!source.contains('legal_links.dart')) offenders.add(entity.path);
    }

    expect(offenders, isEmpty,
        reason: 'These files show a legal page name but never import '
            'utils/legal_links.dart, so the text cannot open the page.');
  });

  test('registration consent links carry tap recognizers', () {
    final source =
        File('lib/src/screens/registration_screen.dart').readAsStringSync();
    expect(source, contains('recognizer: _termsTap'));
    expect(source, contains('recognizer: _privacyTap'));
    expect(source, contains('_termsTap.dispose()'));
    expect(source, contains('_privacyTap.dispose()'));
  });
}
