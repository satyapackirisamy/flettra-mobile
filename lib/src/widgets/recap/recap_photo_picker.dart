import 'package:flutter/material.dart';

import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../motion.dart';
import '../network_image_widget.dart';

/// What the rider chose for the shared picture.
typedef RecapPhotoChoice = ({String? url});

/// Asks which chat photo, if any, goes on the shared picture.
///
/// "No photo" is chosen until the rider taps one: nothing from the chat leaves
/// the phone unless they picked it. Null when the sheet is dismissed.
Future<RecapPhotoChoice?> pickRecapPhoto(
    BuildContext context, List<String> urls) {
  return showModalBottomSheet<RecapPhotoChoice>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => RecapPhotoPicker(urls: urls),
  );
}

class RecapPhotoPicker extends StatefulWidget {
  const RecapPhotoPicker({super.key, required this.urls});

  final List<String> urls;

  @override
  State<RecapPhotoPicker> createState() => _RecapPhotoPickerState();
}

class _RecapPhotoPickerState extends State<RecapPhotoPicker> {
  String? _picked;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final tiles = <Widget>[
      _Tile(
        selected: _picked == null,
        label: 'No photo',
        onTap: () => setState(() => _picked = null),
        child: ColoredBox(
          color: c.surfaceSunken,
          child: Center(
            child: Text('No photo',
                textAlign: TextAlign.center,
                style: AppTypography.footnote.copyWith(color: c.ink2)),
          ),
        ),
      ),
      for (var i = 0; i < widget.urls.length; i++)
        _Tile(
          selected: _picked == widget.urls[i],
          label: 'Photo ${i + 1}',
          onTap: () => setState(() => _picked = widget.urls[i]),
          child: SafeNetworkImage(url: widget.urls[i], width: 96, height: 96),
        ),
    ];

    return SafeArea(
      child: ConstrainedBox(
        constraints:
            BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.md, 0, AppSpacing.md, AppSpacing.md),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Pick a photo for the card',
                  style: AppTypography.title.copyWith(color: c.ink)),
              const SizedBox(height: AppSpacing.xxs),
              Text(
                'Only the photo you pick is shared. The card never shows '
                'names or money.',
                style: AppTypography.callout.copyWith(color: c.ink2),
              ),
              const SizedBox(height: AppSpacing.md),
              Flexible(
                child: GridView.count(
                  shrinkWrap: true,
                  crossAxisCount: 4,
                  mainAxisSpacing: AppSpacing.xs,
                  crossAxisSpacing: AppSpacing.xs,
                  children: tiles,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              FilledButton(
                onPressed: () =>
                    Navigator.pop<RecapPhotoChoice>(context, (url: _picked)),
                child: const Text('Share'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.selected,
    required this.label,
    required this.onTap,
    required this.child,
  });

  final bool selected;
  final String label;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        borderRadius: AppRadius.chipR,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ClipRRect(borderRadius: AppRadius.chipR, child: child),
            if (selected)
              DecoratedBox(
                decoration: BoxDecoration(
                  color: c.brand.withValues(alpha: 0.12),
                  borderRadius: AppRadius.chipR,
                  border: Border.all(color: c.brand, width: 3),
                ),
              ),
            if (selected)
              Positioned(
                right: AppSpacing.xxs,
                top: AppSpacing.xxs,
                child: Container(
                  decoration:
                      BoxDecoration(color: c.brand, shape: BoxShape.circle),
                  padding: const EdgeInsets.all(2),
                  child: Icon(Icons.check_rounded, size: 14, color: c.onBrand),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
