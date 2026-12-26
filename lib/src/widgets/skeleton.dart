import 'package:flutter/material.dart';
import 'package:shimmer/shimmer.dart';

import '../theme/app_spacing.dart';
import '../theme/flettra_colors.dart';

/// Skeleton placeholders.
///
/// `shimmer` has been in pubspec since the first release and was never used:
/// every loading state in the app was a centred spinner, which replaces the
/// whole screen and gives no hint of what is arriving. A skeleton in the shape
/// of the content makes the same wait read as fast, because the layout is
/// already there when the data lands.

/// Wraps skeleton shapes in the shimmer sweep. One [Shimmer] around a whole
/// group is much cheaper than one per box.
class SkeletonGroup extends StatelessWidget {
  const SkeletonGroup({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    // Respect the reduced-motion setting: static blocks, no sweep.
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return child;
    return Shimmer.fromColors(
      baseColor: c.surfaceSunken,
      highlightColor:
          Color.alphaBlend(c.ink3.withValues(alpha: 0.14), c.surfaceSunken),
      period: const Duration(milliseconds: 1400),
      child: child,
    );
  }
}

/// A single rounded block. Colour is opaque so the shimmer gradient shows.
class SkeletonBox extends StatelessWidget {
  const SkeletonBox({
    super.key,
    this.width,
    this.height = 14,
    this.radius = AppRadius.chip,
  });

  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: context.c.surfaceSunken,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

/// One line of text that has not arrived: a [SkeletonBox] at a text line's
/// height. [widthFactor] is a share of the width it is given, so a paragraph
/// of lines can end ragged the way real text does.
class SkeletonLine extends StatelessWidget {
  const SkeletonLine({super.key, this.widthFactor = 1, this.height = 12});

  final double widthFactor;
  final double height;

  @override
  Widget build(BuildContext context) {
    return FractionallySizedBox(
      alignment: AlignmentDirectional.centerStart,
      widthFactor: widthFactor,
      child: SkeletonBox(height: height),
    );
  }
}

/// Circular block, for avatar placeholders.
class SkeletonCircle extends StatelessWidget {
  const SkeletonCircle({super.key, this.size = 40});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: context.c.surfaceSunken,
        shape: BoxShape.circle,
      ),
    );
  }
}

/// The shape of a ride card in the home list: cover image, title, two meta
/// lines, a price pill.
class RideCardSkeleton extends StatelessWidget {
  const RideCardSkeleton({super.key, this.width = 280});

  final double width;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      margin: const EdgeInsets.only(right: AppSpacing.sm),
      decoration: BoxDecoration(
        color: context.c.surfaceRaised,
        borderRadius: AppRadius.cardR,
        border: Border.all(color: context.c.rule),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SkeletonBox(height: 120, radius: AppRadius.card),
          Padding(
            padding: const EdgeInsets.all(AppSpacing.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SkeletonBox(width: width * 0.6, height: 15),
                const SizedBox(height: AppSpacing.xs),
                SkeletonBox(width: width * 0.45, height: 11),
                const SizedBox(height: AppSpacing.xs),
                Row(
                  children: [
                    const SkeletonCircle(size: 24),
                    const SizedBox(width: AppSpacing.xs),
                    SkeletonBox(width: width * 0.3, height: 11),
                    const Spacer(),
                    const SkeletonBox(
                        width: 48, height: 18, radius: AppRadius.pill),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A horizontal strip of ride-card skeletons, for the home carousels.
class RideCarouselSkeleton extends StatelessWidget {
  const RideCarouselSkeleton({super.key, this.count = 3});

  final int count;

  @override
  Widget build(BuildContext context) {
    return SkeletonGroup(
      child: SizedBox(
        height: 232,
        child: ListView.builder(
          scrollDirection: Axis.horizontal,
          physics: const NeverScrollableScrollPhysics(),
          padding: AppSpacing.screenH,
          itemCount: count,
          itemBuilder: (_, __) => const RideCardSkeleton(),
        ),
      ),
    );
  }
}

/// Avatar + two text lines. Covers buddy lists, member lists, request lists.
class ListRowSkeleton extends StatelessWidget {
  const ListRowSkeleton({super.key, this.avatarSize = 44});

  final double avatarSize;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md, vertical: AppSpacing.sm),
      child: Row(
        children: [
          SkeletonCircle(size: avatarSize),
          const SizedBox(width: AppSpacing.sm),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SkeletonBox(width: 140, height: 14),
                SizedBox(height: AppSpacing.xs),
                SkeletonBox(width: 90, height: 11),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// `count` list rows under one shimmer.
class ListSkeleton extends StatelessWidget {
  const ListSkeleton({super.key, this.count = 6, this.avatarSize = 44});

  final int count;
  final double avatarSize;

  @override
  Widget build(BuildContext context) {
    return SkeletonGroup(
      child: Column(
        children: List<Widget>.generate(
          count,
          (_) => ListRowSkeleton(avatarSize: avatarSize),
        ),
      ),
    );
  }
}

/// A feed post: author row, two text lines, a wide image block.
class PostSkeleton extends StatelessWidget {
  const PostSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(
          AppSpacing.md, 0, AppSpacing.md, AppSpacing.sm),
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: context.c.surfaceRaised,
        borderRadius: AppRadius.cardR,
        border: Border.all(color: context.c.rule),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SkeletonCircle(size: 36),
              SizedBox(width: AppSpacing.xs),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SkeletonBox(width: 110, height: 12),
                  SizedBox(height: 6),
                  SkeletonBox(width: 70, height: 10),
                ],
              ),
            ],
          ),
          SizedBox(height: AppSpacing.sm),
          SkeletonBox(width: double.infinity, height: 12),
          SizedBox(height: 6),
          SkeletonBox(width: 220, height: 12),
          SizedBox(height: AppSpacing.sm),
          SkeletonBox(
              width: double.infinity, height: 150, radius: AppRadius.card),
        ],
      ),
    );
  }
}

/// `count` feed posts under one shimmer.
class FeedSkeleton extends StatelessWidget {
  const FeedSkeleton({super.key, this.count = 3});

  final int count;

  @override
  Widget build(BuildContext context) {
    return SkeletonGroup(
      child: Column(
        children: List<Widget>.generate(count, (_) => const PostSkeleton()),
      ),
    );
  }
}

/// The shape of a [RideRow]: square cover, two text lines, a price on the
/// right, on the row's raised panel.
class RideRowSkeleton extends StatelessWidget {
  const RideRowSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(AppSpacing.xs + 1, AppSpacing.xs + 1,
          AppSpacing.md - 2, AppSpacing.xs + 1),
      decoration: BoxDecoration(
        color: context.c.surfaceRaised,
        borderRadius: AppRadius.panelR,
      ),
      child: const Row(
        children: [
          SkeletonBox(width: 58, height: 58, radius: AppRadius.card),
          SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SkeletonLine(widthFactor: 0.75, height: 14),
                SizedBox(height: AppSpacing.xs),
                SkeletonLine(widthFactor: 0.5, height: 11),
              ],
            ),
          ),
          SizedBox(width: AppSpacing.xs),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              SkeletonBox(width: 52, height: 14),
              SizedBox(height: AppSpacing.xxs + 2),
              SkeletonBox(width: 36, height: 10),
            ],
          ),
        ],
      ),
    );
  }
}

/// [count] ride rows under one shimmer, spaced as the ride lists space them.
class RideRowListSkeleton extends StatelessWidget {
  const RideRowListSkeleton({super.key, this.count = 4, this.padding});

  final int count;

  /// Defaults to the screen's side margins.
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return SkeletonGroup(
      child: Padding(
        padding: padding ?? AppSpacing.screenH,
        child: Column(
          children: [
            for (var i = 0; i < count; i++) ...[
              if (i > 0) const SizedBox(height: AppSpacing.xs),
              const RideRowSkeleton(),
            ],
          ],
        ),
      ),
    );
  }
}

/// The ride page before it has loaded: the cover (the real one when the card
/// that opened the page passed its ride along, so the picture is already in
/// place), then the title, the facts and two paragraphs.
class RidePageSkeleton extends StatelessWidget {
  const RidePageSkeleton({
    super.key,
    required this.coverHeight,
    this.cover,
    this.overlap = 24,
  });

  final double coverHeight;

  /// The real cover, when known. Otherwise a block in its place.
  final Widget? cover;

  /// How far the white card rides up over the cover, as on the loaded page.
  final double overlap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: coverHeight,
            child: cover ??
                SkeletonGroup(child: ColoredBox(color: c.surfaceSunken)),
          ),
          Transform.translate(
            offset: Offset(0, -overlap),
            child: Container(
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius: AppRadius.sheetR,
              ),
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md, AppSpacing.lg, AppSpacing.md, AppSpacing.md),
              child: const SkeletonGroup(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SkeletonLine(widthFactor: 0.7, height: 22),
                    SizedBox(height: AppSpacing.xs),
                    SkeletonLine(widthFactor: 0.45, height: 14),
                    SizedBox(height: AppSpacing.lg),
                    Row(
                      children: [
                        Expanded(child: SkeletonBox(height: 56, radius: AppRadius.card)),
                        SizedBox(width: AppSpacing.xs),
                        Expanded(child: SkeletonBox(height: 56, radius: AppRadius.card)),
                        SizedBox(width: AppSpacing.xs),
                        Expanded(child: SkeletonBox(height: 56, radius: AppRadius.card)),
                      ],
                    ),
                    SizedBox(height: AppSpacing.xl),
                    SkeletonLine(widthFactor: 0.35, height: 16),
                    SizedBox(height: AppSpacing.sm),
                    SkeletonLine(),
                    SizedBox(height: AppSpacing.xs),
                    SkeletonLine(),
                    SizedBox(height: AppSpacing.xs),
                    SkeletonLine(widthFactor: 0.6),
                    SizedBox(height: AppSpacing.xl),
                    ListRowSkeleton(),
                    ListRowSkeleton(),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The You page (or a rider's profile) before it has loaded: avatar and name,
/// the stats strip, the segment control and a few rows.
class ProfileSkeleton extends StatelessWidget {
  const ProfileSkeleton({super.key, this.rows = 4});

  final int rows;

  @override
  Widget build(BuildContext context) {
    return SkeletonGroup(
      child: SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.md, AppSpacing.xl, AppSpacing.md, AppSpacing.md),
        child: Column(
          children: [
            const SkeletonCircle(size: 88),
            const SizedBox(height: AppSpacing.sm),
            const SkeletonBox(width: 160, height: 20),
            const SizedBox(height: AppSpacing.xs),
            const SkeletonBox(width: 110, height: 12),
            const SizedBox(height: AppSpacing.xl),
            const Row(
              children: [
                Expanded(child: SkeletonBox(height: 56, radius: AppRadius.card)),
                SizedBox(width: AppSpacing.xs),
                Expanded(child: SkeletonBox(height: 56, radius: AppRadius.card)),
                SizedBox(width: AppSpacing.xs),
                Expanded(child: SkeletonBox(height: 56, radius: AppRadius.card)),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            const SkeletonBox(height: 36, radius: AppRadius.pill),
            const SizedBox(height: AppSpacing.sm),
            for (var i = 0; i < rows; i++)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: AppSpacing.sm),
                child: Row(
                  children: [
                    SkeletonBox(width: 52, height: 52, radius: AppRadius.card),
                    SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SkeletonLine(widthFactor: 0.6, height: 14),
                          SizedBox(height: AppSpacing.xs),
                          SkeletonLine(widthFactor: 0.4, height: 11),
                        ],
                      ),
                    ),
                    SizedBox(width: AppSpacing.xs),
                    SkeletonBox(width: 64, height: 22, radius: AppRadius.pill),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A chat before its history has loaded: bubbles of a few widths, theirs on
/// the left and yours on the right, as a conversation reads.
class ChatSkeleton extends StatelessWidget {
  const ChatSkeleton({super.key});

  // (yours, width) for each bubble, top to bottom.
  static const List<(bool, double)> _bubbles = [
    (false, 180),
    (false, 120),
    (true, 200),
    (false, 150),
    (true, 110),
    (true, 170),
    (false, 190),
  ];

  @override
  Widget build(BuildContext context) {
    return SkeletonGroup(
      child: SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          children: [
            for (final (mine, width) in _bubbles)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: Align(
                  alignment:
                      mine ? Alignment.centerRight : Alignment.centerLeft,
                  child: SkeletonBox(width: width, height: 40, radius: 16),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
