import 'package:flutter/material.dart';

import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../../utils/map_view_pref.dart';

/// What the layers button says each look is.
String mapLookName(MapLook look) => switch (look) {
      MapLook.dark => 'Dark map',
      MapLook.light => 'Light map',
      MapLook.satellite => 'Satellite',
    };

String _hint(MapLook look) => switch (look) {
      MapLook.dark => 'The route stands out in lime',
      MapLook.light => 'Easier to read in bright sun',
      MapLook.satellite => 'The land as it looks, with road names',
    };

IconData _icon(MapLook look) => switch (look) {
      MapLook.dark => Icons.dark_mode_outlined,
      MapLook.light => Icons.light_mode_outlined,
      MapLook.satellite => Icons.satellite_alt_outlined,
    };

/// Asks which map to draw, from the live map's layers button. Null when the
/// sheet is closed without a choice.
Future<MapLook?> pickMapLook(BuildContext context, MapLook current) {
  return showModalBottomSheet<MapLook>(
    context: context,
    builder: (sheet) {
      final c = sheet.c;
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md, AppSpacing.md, AppSpacing.md, AppSpacing.xs),
              child: Text('Map view',
                  style: AppTypography.title.copyWith(color: c.ink)),
            ),
            for (final look in MapLook.values)
              Semantics(
                selected: look == current,
                child: ListTile(
                  key: Key('map-look-${look.name}'),
                  leading: Icon(_icon(look), color: c.ink2),
                  title: Text(mapLookName(look),
                      style: AppTypography.body.copyWith(color: c.ink)),
                  subtitle: Text(_hint(look),
                      style: AppTypography.footnote.copyWith(color: c.ink2)),
                  trailing: look == current
                      ? Icon(Icons.check_rounded, color: c.ink)
                      : null,
                  onTap: () => Navigator.pop(sheet, look),
                ),
              ),
            const SizedBox(height: AppSpacing.xs),
          ],
        ),
      );
    },
  );
}
