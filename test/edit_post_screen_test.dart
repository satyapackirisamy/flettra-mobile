import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flettra_mobile/src/screens/edit_post_screen.dart';
import 'package:flettra_mobile/src/theme/app_theme.dart';
import 'package:flettra_mobile/src/widgets/post_card.dart';

/// Edit Post once opened with no title and no Save button.
///
/// The app theme makes filled buttons full width. Placed in a top bar, which
/// has no fixed width to hand out, that broke the bar's layout: the screen
/// looked finished, but an edit could not be saved.
void main() {
  Future<void> open(WidgetTester tester, ThemeData theme,
      {String? place}) async {
    await tester.pumpWidget(MaterialApp(
      theme: theme,
      home: EditPostScreen(post: {
        'id': 'p1',
        'content': 'Tea country this weekend.',
        'imageUrls': <String>[],
        'locationName': place,
      }),
    ));
    await tester.pump();
  }

  for (final entry in {'light': AppTheme.light, 'dark': AppTheme.dark}.entries) {
    testWidgets('the title and Save are on screen (${entry.key})',
        (tester) async {
      await open(tester, entry.value);

      expect(tester.takeException(), isNull);
      expect(find.text('Edit Post'), findsOneWidget);

      final save = find.widgetWithText(FilledButton, 'Save');
      expect(save, findsOneWidget);
      final size = tester.getSize(save);
      expect(size.width, greaterThan(0));
      expect(size.width, lessThan(160),
          reason: 'a top-bar button, not a full-width one');
    });
  }

  testWidgets('the place a post already has can be seen and removed',
      (tester) async {
    await open(tester, AppTheme.light, place: 'Munnar');
    expect(find.byType(LocationPill), findsOneWidget);
    expect(find.text('Change location'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Remove location'));
    await tester.pump();
    expect(find.byType(LocationPill), findsNothing);
    expect(find.text('Location'), findsOneWidget);
  });
}
