import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flettra_mobile/src/theme/flettra_colors.dart';
import 'package:flettra_mobile/src/utils/expenses.dart';

/// The text colour [FlettraColors.ink] turns cream in Nightshift, so a card,
/// pill or button filled with it becomes a bright block there. Fills that have
/// to stay dark use `strong`, `solid` or `photoChip`. These tests hold the
/// palette to that promise and stop the old habit from coming back.
void main() {
  double contrast(Color a, Color b) {
    final la = a.computeLuminance(), lb = b.computeLuminance();
    final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
    return (hi + 0.05) / (lo + 0.05);
  }

  const themes = {
    'Daylight': FlettraColors.light,
    'Nightshift': FlettraColors.dark,
  };

  for (final MapEntry(key: name, value: c) in themes.entries) {
    test('$name: a strong card is dark and its text can be read', () {
      expect(c.strong.computeLuminance(), lessThan(0.05));
      expect(contrast(c.strong, c.onStrong), greaterThan(7));
      // The lime is used for a word or a bar on a strong card.
      expect(contrast(c.strong, c.highlight), greaterThan(7));
      // Muted lines on the card are the on-colour at 72%.
      final muted = Color.alphaBlend(c.onStrong.withValues(alpha: 0.72), c.strong);
      expect(contrast(c.strong, muted), greaterThan(4.5));
    });

    test('$name: a solid control and a photo chip carry readable text', () {
      expect(contrast(c.solid, c.onSolid), greaterThan(7));
      final chip = Color.alphaBlend(c.photoChip, const Color(0xFF808080));
      expect(contrast(chip, c.onPhotoChip), greaterThan(7));
      expect(contrast(chip, c.highlight), greaterThan(7));
    });

    test('$name: a strong card stands off the page it sits on', () {
      expect(c.strong, isNot(c.surface));
      expect(c.strong, isNot(c.surfaceSunken));
    });

    test('$name: the accented word in a headline can be read on the page', () {
      expect(contrast(c.surface, c.accentText), greaterThan(7));
      expect(contrast(c.surfaceSunken, c.accentText), greaterThan(7));
    });
  }

  for (final MapEntry(key: name, value: c) in themes.entries) {
    test('$name: every slice of the spend chart has a colour of its own', () {
      final colours = [for (final k in ExpenseCategory.values) k.color(c)];
      expect(colours.toSet().length, ExpenseCategory.values.length);
    });
  }

  test('a photo chip is the same in both themes: the photo does not change', () {
    expect(FlettraColors.dark.photoChip, FlettraColors.light.photoChip);
    expect(FlettraColors.dark.onPhotoChip, FlettraColors.light.onPhotoChip);
  });

  test('no card, pill or bar is filled with the text colour', () {
    // The few that are left are small badges that read well as a pale dot in
    // Nightshift: a count, a camera badge, a map pin's stem.
    const allowed = {
      'lib/src/screens/ride_list_screen.dart': 1,
      'lib/src/screens/profile_screen.dart': 1,
      'lib/src/screens/subscriptions_screen.dart': 1,
      'lib/src/widgets/passport/stamp_badge.dart': 1,
      'lib/src/widgets/live/hazard_pins.dart': 1,
    };
    final fill = RegExp(
        r'(BoxDecoration|ColoredBox|Container)\(\s*(shape: BoxShape\.circle,\s*)?color:\s*(context\.)?c\.ink\b(?![.\w])');
    final found = <String, int>{};
    for (final file in Directory('lib/src')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart') && !f.path.contains('/admin/'))) {
      final n = fill.allMatches(file.readAsStringSync()).length;
      if (n > 0) found[file.path] = n;
    }
    final surprises = {
      for (final e in found.entries)
        if (e.value > (allowed[e.key] ?? 0)) e.key: e.value,
    };
    expect(surprises, isEmpty,
        reason: 'Use c.strong, c.solid or c.photoChip for a dark fill: '
            'c.ink is a text colour and turns cream in Nightshift.');
  });
}
