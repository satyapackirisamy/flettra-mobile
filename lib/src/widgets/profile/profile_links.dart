import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../../utils/social_handles.dart';
import '../motion.dart';

/// Opens a link outside the app. Answers whether it opened.
typedef LinkLauncher = Future<bool> Function(Uri uri);

/// The app's way to open a profile link: in the Instagram or YouTube app when
/// it is installed, else the browser.
Future<bool> openExternalLink(Uri uri) =>
    launchUrl(uri, mode: LaunchMode.externalApplication);

/// The two social sites a profile can link to.
enum SocialSite { instagram, youtube }

/// Instagram and YouTube pills under a rider's bio. Draws nothing when
/// neither link is set.
class ProfileLinkPills extends StatelessWidget {
  const ProfileLinkPills({super.key, required this.links, this.launcher});

  final ProfileLinks links;

  /// Null opens with [openExternalLink]; a test passes its own.
  final LinkLauncher? launcher;

  Future<void> _open(BuildContext context, Uri uri) async {
    var opened = false;
    try {
      opened = await (launcher ?? openExternalLink)(uri);
    } catch (_) {
      opened = false;
    }
    if (!opened && context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text("Couldn't open the link")),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (links.isEmpty) return const SizedBox.shrink();
    final ig = links.instagram;
    final yt = links.youtube;
    return Wrap(
      spacing: AppSpacing.xs,
      children: [
        if (ig != null)
          _LinkPill(
            site: SocialSite.instagram,
            handle: ig,
            onTap: () => _open(context, instagramUri(ig)),
          ),
        if (yt != null)
          _LinkPill(
            site: SocialSite.youtube,
            handle: yt,
            onTap: () => _open(context, youtubeUri(yt)),
          ),
      ],
    );
  }
}

class _LinkPill extends StatelessWidget {
  const _LinkPill(
      {required this.site, required this.handle, required this.onTap});

  final SocialSite site;
  final String handle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final siteName = site == SocialSite.instagram ? 'Instagram' : 'YouTube';
    return Semantics(
      link: true,
      label: '$siteName, @$handle',
      excludeSemantics: true,
      onTap: onTap,
      child: Pressable(
        onTap: onTap,
        child: ConstrainedBox(
          // The pill is small; the tap area around it is not.
          constraints: const BoxConstraints(minHeight: AppTouch.min),
          child: Align(
            widthFactor: 1,
            heightFactor: 1,
            child: Container(
              padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm, vertical: AppSpacing.xs - 2),
              decoration: BoxDecoration(
                color: c.surfaceSunken,
                borderRadius: AppRadius.pillR,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SocialGlyph(site: site, size: 14, color: c.ink),
                  const SizedBox(width: AppSpacing.xxs + 2),
                  Flexible(
                    child: Text(
                      '@$handle',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.callout
                          .copyWith(fontWeight: FontWeight.w500, color: c.ink),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A one-colour Instagram or YouTube mark, drawn rather than bundled: the
/// icon font has neither, and the app ships no brand image assets.
class SocialGlyph extends StatelessWidget {
  const SocialGlyph(
      {super.key, required this.site, required this.color, this.size = 18});

  final SocialSite site;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _GlyphPainter(site, color)),
      ),
    );
  }
}

class _GlyphPainter extends CustomPainter {
  _GlyphPainter(this.site, this.color);

  final SocialSite site;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.1;
    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    switch (site) {
      case SocialSite.instagram:
        final inset = s * 0.08;
        final box = Rect.fromLTWH(inset, inset, s - inset * 2, s - inset * 2);
        canvas.drawRRect(
            RRect.fromRectAndRadius(box, Radius.circular(s * 0.28)), stroke);
        canvas.drawCircle(box.center, s * 0.2, stroke);
        canvas.drawCircle(
            Offset(box.right - s * 0.2, box.top + s * 0.2), s * 0.06, fill);
      case SocialSite.youtube:
        final h = s * 0.72;
        final box = Rect.fromLTWH(s * 0.04, (s - h) / 2, s * 0.92, h);
        canvas.drawRRect(
            RRect.fromRectAndRadius(box, Radius.circular(s * 0.2)), stroke);
        final cx = box.center.dx;
        final cy = box.center.dy;
        final t = s * 0.16;
        canvas.drawPath(
          Path()
            ..moveTo(cx - t * 0.8, cy - t)
            ..lineTo(cx + t * 1.1, cy)
            ..lineTo(cx - t * 0.8, cy + t)
            ..close(),
          fill,
        );
    }
  }

  @override
  bool shouldRepaint(_GlyphPainter old) =>
      old.site != site || old.color != color;
}
