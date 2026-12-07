import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/theme/app_typography.dart';
import 'package:flettra_mobile/src/theme/flettra_colors.dart';
import 'package:flettra_mobile/src/theme/theme_controller.dart';

void main() {
  test('both themes build and carry the colour tokens', () {
    for (final theme in [AppTheme.light, AppTheme.dark]) {
      final colors = theme.extension<FlettraColors>();
      expect(colors, isNotNull,
          reason: 'FlettraColors must be registered as a ThemeExtension, or '
              'context.c silently falls back to the light palette.');
      expect(theme.colorScheme.primary, colors!.brand);

      // The canvas is the recessed tone and raised content sits on it. If these
      // ever collapse to the same value the app goes flat again — which is what
      // made it read as a web page rather than an app.
      expect(theme.scaffoldBackgroundColor, colors.surfaceSunken);
      expect(colors.surfaceSunken, isNot(colors.surfaceRaised),
          reason: 'Canvas and raised surfaces must be distinguishable.');
    }
  });

  test('Flettra opens in Daylight by default', () {
    // Changed from dark in December 2026 with the Home redesign. Defaulting to
    // system would mean the look depends on the phone rather than on a choice.
    expect(ThemeController.defaultMode, ThemeMode.light);
  });

  test('the lime highlight is a fill in both themes, never the text brand', () {
    for (final c in [FlettraColors.light, FlettraColors.dark]) {
      expect(c.highlight.computeLuminance(), greaterThan(0.6),
          reason: 'highlight must stay the bright lime');
      expect(c.onHighlight.computeLuminance(), lessThan(0.05),
          reason: 'only near-black is legible on the lime');
      expect((c.onInk.computeLuminance() - c.ink.computeLuminance()).abs(),
          greaterThan(0.6),
          reason: 'onInk must contrast with an ink fill');
    }
  });

  test('light and dark are actually different', () {
    final light = AppTheme.light.extension<FlettraColors>()!;
    final dark = AppTheme.dark.extension<FlettraColors>()!;
    expect(light.surface, isNot(dark.surface));
    expect(light.ink, isNot(dark.ink));
    expect(light.brand, isNot(dark.brand));
  });

  test('nothing in the type scale ships below 11pt', () {
    const scale = <String, TextStyle>{
      'display': AppTypography.display,
      'title': AppTypography.title,
      'heading': AppTypography.heading,
      'body': AppTypography.body,
      'bodyStrong': AppTypography.bodyStrong,
      'callout': AppTypography.callout,
      'footnote': AppTypography.footnote,
      'caption': AppTypography.caption,
    };
    scale.forEach((name, style) {
      expect(style.fontSize, greaterThanOrEqualTo(AppTypography.minSize),
          reason: '$name is below the ${AppTypography.minSize}pt floor');
      expect(style.fontFamily, AppTypography.fontFamily,
          reason: '$name must use the bundled family, not a runtime-fetched one');
    });
  });

  testWidgets('context.c resolves tokens from the active theme', (tester) async {
    late FlettraColors seen;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.dark,
      home: Builder(builder: (context) {
        seen = context.c;
        return const SizedBox();
      }),
    ));
    expect(seen.surface, FlettraColors.dark.surface);
  });
}
