import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../widgets/network_image_widget.dart';

/// A post's photos, full screen: swipe between them, pinch to zoom.
///
/// Always on black, in both themes. A photo is judged against black, and the
/// app's light page colour around it would wash it out.
class PhotoViewerScreen extends StatefulWidget {
  const PhotoViewerScreen(
      {super.key, required this.urls, this.initialIndex = 0, this.heroTags});

  final List<String> urls;
  final int initialIndex;

  /// One `Hero` tag per photo, matching the thumbnail it was opened from, so
  /// the photo grows out of its thumbnail and shrinks back into it. Null when
  /// the opener has no thumbnail to travel from.
  final List<Object>? heroTags;

  @override
  State<PhotoViewerScreen> createState() => _PhotoViewerScreenState();
}

class _PhotoViewerScreenState extends State<PhotoViewerScreen> {
  late final PageController _pages =
      PageController(initialPage: widget.initialIndex);
  late int _index = widget.initialIndex;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Widget _photo(int i) {
    final image = SafeNetworkImage(url: widget.urls[i], fit: BoxFit.contain);
    final tags = widget.heroTags;
    if (tags == null || i >= tags.length) return image;
    return Hero(tag: tags[i], child: image);
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.urls.length;
    // The clock and battery sit on black here, so they turn white.
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            PageView.builder(
              controller: _pages,
              itemCount: count,
              onPageChanged: (i) => setState(() => _index = i),
              itemBuilder: (context, i) => Semantics(
                image: true,
                label: 'Photo ${i + 1} of $count',
                child: InteractiveViewer(
                  maxScale: 4,
                  child: Center(child: _photo(i)),
                ),
              ),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      tooltip: 'Close',
                      icon:
                          const Icon(Icons.close_rounded, color: Colors.white),
                    ),
                    const Spacer(),
                    if (count > 1)
                      Padding(
                        padding: const EdgeInsets.only(right: AppSpacing.sm),
                        child: Text(
                          '${_index + 1}/$count',
                          style: AppTypography.bodyStrong
                              .copyWith(color: Colors.white),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
