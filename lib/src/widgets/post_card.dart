import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/post_format.dart';
import '../utils/share_sheet.dart';
import '../utils/user_display.dart';
import 'avatar.dart';
import 'motion.dart';
import 'network_image_widget.dart';

/// One post, the same wherever it appears: the feed, the opened post and the
/// You page.
///
/// The feed used to pick between four card styles by position and length, and
/// dress them with labels nobody had chosen ("Featured journey", "Thought
/// leader", a category guessed from words in the text). A post now reads as
/// what its author wrote: who, when, where, the words, the photos.
///
/// Rows sit flush on the page with a hairline between them; there is no card
/// box, so photos get the full width of the column.
/// The `Hero` tag of a post's photo, shared by its tile on the post and the
/// full-screen viewer it opens.
String postPhotoHeroTag(Object? postId, int index) =>
    'post-photo:$postId:$index';

class PostCard extends StatefulWidget {
  const PostCard({
    super.key,
    required this.post,
    this.myId,
    this.expanded = false,
    this.onOpen,
    this.onLike,
    this.onComment,
    this.onShare,
    this.onMore,
    this.onAuthorTap,
    this.onPhotoTap,
    this.banner,
    this.authorBadge,
    this.timeBelowName = false,
    this.showShare = true,
  });

  final Map<String, dynamic> post;

  /// Puts the time on a line of its own under the name, as a club's page
  /// draws it, leaving the first line to the name and its badge.
  final bool timeBelowName;

  /// A quiet line above the author with a pin beside it, as in "Pinned by an
  /// admin" on a club's page. Null for none.
  final String? banner;

  /// A small pill after the author's name, as in "Admin" on a club's page.
  final String? authorBadge;

  /// False on a club's page: a club's posts are not shared outside it.
  final bool showShare;

  /// Who is signed in, so the heart can show whether *you* liked the post.
  final String? myId;

  /// The opened post: all of the text, and photos you can swipe through.
  final bool expanded;

  final VoidCallback? onOpen;
  final VoidCallback? onLike;
  final VoidCallback? onComment;

  /// Called with where the share button sits, which the iOS share sheet is
  /// anchored to.
  final ValueChanged<Rect?>? onShare;
  final VoidCallback? onMore;
  final VoidCallback? onAuthorTap;

  /// Tapped photo, by position. Falls back to [onOpen] when not given.
  final ValueChanged<int>? onPhotoTap;

  /// Lines of text shown in the feed before "Show more".
  static const int collapsedLines = 5;

  @override
  State<PostCard> createState() => _PostCardState();
}

class _PostCardState extends State<PostCard> {
  bool _showAll = false;

  @override
  Widget build(BuildContext context) {
    final post = widget.post;
    final author = post['author'];
    final name = userName(author);
    final text = (post['content'] ?? '').toString().trim();
    final photos = postImagePaths(post)
        .map(ApiService.getFullImageUrl)
        .where((url) => url.isNotEmpty)
        .toList();
    final place = postLocation(post);
    // Photos only travel to the viewer when tapping one opens it.
    String? Function(int) heroTag = (_) => null;
    if (widget.onPhotoTap != null && post['id'] != null) {
      heroTag = (i) => postPhotoHeroTag(post['id'], i);
    }
    final when = postTimeAgo(post['createdAt']);

    final body = Padding(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.md, AppSpacing.sm, AppSpacing.md, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.banner != null) _Banner(text: widget.banner!),
          _Header(
            name: name,
            picture: userPicture(author),
            when: when,
            place: place,
            badge: widget.authorBadge,
            timeBelow: widget.timeBelowName,
            onAuthorTap: widget.onAuthorTap,
            onMore: widget.onMore,
          ),
          if (text.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            _PostText(
              text: text,
              showAll: widget.expanded || _showAll,
              onShowMore: () => setState(() => _showAll = true),
            ),
          ],
          if (photos.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            widget.expanded
                ? _PhotoPager(
                    urls: photos, onTap: _photoTapped, heroTag: heroTag)
                : _PhotoGrid(
                    urls: photos, onTap: _photoTapped, heroTag: heroTag),
          ],
          _Actions(
            liked: postLikedBy(post, widget.myId),
            likes: postLikeCount(post),
            comments: postCommentCount(post),
            onLike: widget.onLike,
            onComment: widget.onComment,
            onShare: widget.onShare,
            showShare: widget.showShare,
          ),
        ],
      ),
    );

    if (widget.onOpen == null) return body;
    // A flat row on the page, so the plain ripple reads; Pressable's scale is
    // for cards that carry their own background.
    return InkWell(onTap: widget.onOpen, child: body);
  }

  void _photoTapped(int index) {
    if (widget.onPhotoTap != null) {
      widget.onPhotoTap!(index);
    } else {
      widget.onOpen?.call();
    }
  }
}

// ─── Header ──────────────────────────────────────────────────────────────────

/// "Pinned by an admin", above a post's author.
class _Banner extends StatelessWidget {
  const _Banner({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Row(
        children: [
          Icon(Icons.push_pin_outlined, size: 14, color: c.ink3),
          const SizedBox(width: AppSpacing.xxs),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.footnote.copyWith(color: c.ink3),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Owner" or "Admin" beside a name: the brand fill with its own ink on it.
class RoleBadge extends StatelessWidget {
  const RoleBadge({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs, vertical: 2),
      decoration: BoxDecoration(color: c.brand, borderRadius: AppRadius.pillR),
      child: Text(
        label,
        style: AppTypography.caption
            .copyWith(color: c.onBrand, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.name,
    required this.picture,
    required this.when,
    required this.place,
    this.badge,
    this.timeBelow = false,
    this.onAuthorTap,
    this.onMore,
  });

  final String name;
  final String? picture;
  final String when;
  final String? place;
  final String? badge;
  final bool timeBelow;
  final VoidCallback? onAuthorTap;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Avatar(imageUrl: picture, name: name, size: 40, onTap: onAuthorTap),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Pushes the name to the avatar's centre line when there is no
              // place under it, and leaves room for the pill when there is.
              SizedBox(
                  height: place == null && !(timeBelow && when.isNotEmpty) ? 10 : 0),
              Row(
                children: [
                  Flexible(
                    child: GestureDetector(
                      onTap: onAuthorTap,
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.bodyStrong.copyWith(color: c.ink),
                      ),
                    ),
                  ),
                  if (badge != null) ...[
                    const SizedBox(width: AppSpacing.xs),
                    RoleBadge(label: badge!),
                  ],
                  if (when.isNotEmpty && !timeBelow)
                    Text(
                      ' · $when',
                      style: AppTypography.footnote.copyWith(color: c.ink3),
                    ),
                ],
              ),
              if (when.isNotEmpty && timeBelow)
                Text(
                  when,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.footnote.copyWith(color: c.ink3),
                ),
              if (place != null) ...[
                const SizedBox(height: AppSpacing.xxs),
                LocationPill(place: place!),
              ],
            ],
          ),
        ),
        if (onMore != null)
          // Sits in the corner without pushing the name down: the 48pt target
          // is kept, its top-right padding is given back to the row.
          Transform.translate(
            offset: const Offset(AppSpacing.sm, -AppSpacing.xxs),
            child: IconButton(
              onPressed: onMore,
              tooltip: 'More',
              icon: Icon(Icons.more_horiz_rounded, color: c.ink3, size: 20),
              constraints: const BoxConstraints(
                  minWidth: AppTouch.min, minHeight: AppTouch.min),
            ),
          ),
      ],
    );
  }
}

/// Where a post is from, as a highlighted pill under the author's name.
///
/// Only ever shows a place the author chose. The You page used to print
/// "Somewhere beautiful" on every post that had none.
class LocationPill extends StatelessWidget {
  const LocationPill({super.key, required this.place, this.onRemove});

  final String place;

  /// When set, the pill carries a small ✕: used while writing a post.
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      container: true,
      label: 'Posted from $place',
      excludeSemantics: onRemove == null,
      child: Container(
        padding: EdgeInsets.fromLTRB(
            AppSpacing.xs - 2, 3, onRemove == null ? AppSpacing.xs + 2 : 4, 3),
        decoration:
            BoxDecoration(color: c.brandWash, borderRadius: AppRadius.pillR),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.location_on_rounded, size: 14, color: c.brand),
            const SizedBox(width: 3),
            Flexible(
              child: Text(
                place,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.footnote
                    .copyWith(color: c.brand, fontWeight: FontWeight.w600),
              ),
            ),
            if (onRemove != null)
              // The visible ✕ is small; the tap area around it is not.
              // Its own node, so a screen reader offers "Remove location" as a
              // button instead of folding it into the place name.
              Semantics(
                container: true,
                button: true,
                label: 'Remove location',
                onTap: onRemove,
                excludeSemantics: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onRemove,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.xs, vertical: 6),
                    child: Icon(Icons.close_rounded, size: 14, color: c.brand),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ─── Text ────────────────────────────────────────────────────────────────────

class _PostText extends StatelessWidget {
  const _PostText({
    required this.text,
    required this.showAll,
    required this.onShowMore,
  });

  final String text;
  final bool showAll;
  final VoidCallback onShowMore;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final style = AppTypography.body.copyWith(color: c.ink, height: 1.45);
    if (showAll) return Text(text, style: style);

    return LayoutBuilder(
      builder: (context, constraints) {
        // Measure rather than count characters: whether five lines is enough
        // depends on the width of the phone and the reader's text size.
        final painter = TextPainter(
          text: TextSpan(text: text, style: style),
          maxLines: PostCard.collapsedLines,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: constraints.maxWidth);
        final cut = painter.didExceedMaxLines;
        painter.dispose();

        if (!cut) return Text(text, style: style);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              text,
              style: style,
              maxLines: PostCard.collapsedLines,
              overflow: TextOverflow.ellipsis,
            ),
            // Opens the rest of the text where it sits. This replaces the old
            // "Read full story" link, which liked the post instead.
            InkWell(
              onTap: onShowMore,
              borderRadius: AppRadius.chipR,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 40, minWidth: 88),
                child: Align(
                  alignment: Alignment.centerLeft,
                  widthFactor: 1,
                  child: Text(
                    'Show more',
                    style: AppTypography.bodyStrong.copyWith(color: c.brand),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

// ─── Photos ──────────────────────────────────────────────────────────────────

/// Feed layout: one photo large, two side by side, three or more as one large
/// with two stacked beside it and a count of the rest.
class _PhotoGrid extends StatelessWidget {
  const _PhotoGrid(
      {required this.urls, required this.onTap, required this.heroTag});

  final List<String> urls;
  final ValueChanged<int> onTap;
  final String? Function(int index) heroTag;

  static const double _gap = 4;

  @override
  Widget build(BuildContext context) {
    Widget tile(int i) => _PhotoTile(
          url: urls[i],
          label: 'Photo ${i + 1} of ${urls.length}',
          heroTag: heroTag(i),
          onTap: () => onTap(i),
        );

    final Widget grid;
    if (urls.length == 1) {
      grid = AspectRatio(aspectRatio: 4 / 3, child: tile(0));
    } else if (urls.length == 2) {
      grid = AspectRatio(
        aspectRatio: 16 / 9,
        child: Row(
          children: [
            Expanded(child: tile(0)),
            const SizedBox(width: _gap),
            Expanded(child: tile(1)),
          ],
        ),
      );
    } else {
      final more = urls.length - 3;
      grid = AspectRatio(
        aspectRatio: 3 / 2,
        child: Row(
          children: [
            Expanded(flex: 2, child: tile(0)),
            const SizedBox(width: _gap),
            Expanded(
              child: Column(
                children: [
                  Expanded(child: tile(1)),
                  const SizedBox(height: _gap),
                  Expanded(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        tile(2),
                        if (more > 0)
                          IgnorePointer(
                            child: ColoredBox(
                              color: context.c.scrim,
                              child: Center(
                                child: Text(
                                  '+$more',
                                  style: AppTypography.title
                                      .copyWith(color: Colors.white),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }
    return ClipRRect(borderRadius: AppRadius.cardR, child: grid);
  }
}

class _PhotoTile extends StatelessWidget {
  const _PhotoTile(
      {required this.url, required this.label, this.heroTag, this.onTap});

  final String url;
  final String label;
  final String? heroTag;
  final VoidCallback? onTap;

  Widget _hero(Widget image) {
    final tag = heroTag;
    return tag == null ? image : Hero(tag: tag, child: image);
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      image: true,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        child: LayoutBuilder(
          builder: (context, constraints) => ColoredBox(
            // Holds the photo's space in the page colour while it loads.
            color: context.c.surfaceSunken,
            child: _hero(SafeNetworkImage(
              url: url,
              width: constraints.maxWidth,
              height: constraints.maxHeight,
              fit: BoxFit.cover,
            )),
          ),
        ),
      ),
    );
  }
}

/// Opened-post layout: one photo at a time, swiped, with "2/3" in the corner.
class _PhotoPager extends StatefulWidget {
  const _PhotoPager(
      {required this.urls, required this.onTap, required this.heroTag});

  final List<String> urls;
  final ValueChanged<int> onTap;
  final String? Function(int index) heroTag;

  @override
  State<_PhotoPager> createState() => _PhotoPagerState();
}

class _PhotoPagerState extends State<_PhotoPager> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final urls = widget.urls;
    return ClipRRect(
      borderRadius: AppRadius.cardR,
      child: AspectRatio(
        aspectRatio: 4 / 3,
        child: Stack(
          fit: StackFit.expand,
          children: [
            PageView.builder(
              itemCount: urls.length,
              onPageChanged: (i) => setState(() => _index = i),
              itemBuilder: (context, i) => _PhotoTile(
                url: urls[i],
                label: 'Photo ${i + 1} of ${urls.length}',
                heroTag: widget.heroTag(i),
                onTap: () => widget.onTap(i),
              ),
            ),
            if (urls.length > 1)
              Positioned(
                top: AppSpacing.xs,
                right: AppSpacing.xs,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.xs, vertical: 3),
                  decoration: BoxDecoration(
                      color: context.c.scrim, borderRadius: AppRadius.pillR),
                  child: Text(
                    '${_index + 1}/${urls.length}',
                    style: AppTypography.footnote.copyWith(color: Colors.white),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ─── Actions ─────────────────────────────────────────────────────────────────

class _Actions extends StatelessWidget {
  const _Actions({
    required this.liked,
    required this.likes,
    required this.comments,
    this.onLike,
    this.onComment,
    this.onShare,
    this.showShare = true,
  });

  final bool liked;
  final int likes;
  final int comments;
  final VoidCallback? onLike;
  final VoidCallback? onComment;
  final ValueChanged<Rect?>? onShare;
  final bool showShare;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Row(
      children: [
        _Action(
          // The heart swaps with a small pop so a tap visibly lands.
          icon: _LikePop(
            liked: liked,
            child: Icon(
              liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
              size: 20,
              color: liked ? c.bad : c.ink2,
            ),
          ),
          count: likes,
          countColor: liked ? c.bad : c.ink2,
          label: liked
              ? 'Unlike. $likes ${likes == 1 ? 'like' : 'likes'}'
              : 'Like. $likes ${likes == 1 ? 'like' : 'likes'}',
          onTap: onLike == null
              ? null
              : () {
                  Haptic.light();
                  onLike!();
                },
        ),
        const SizedBox(width: AppSpacing.xs),
        _Action(
          icon: Icon(Icons.mode_comment_outlined, size: 19, color: c.ink2),
          count: comments,
          countColor: c.ink2,
          label: '$comments ${comments == 1 ? 'comment' : 'comments'}',
          onTap: onComment,
        ),
        const Spacer(),
        if (showShare)
        Builder(
          // Its own context, so the share sheet can be anchored to this button.
          builder: (button) => _Action(
            icon: Icon(Icons.ios_share_rounded, size: 19, color: c.ink2),
            label: 'Share',
            alignEnd: true,
            onTap:
                onShare == null ? null : () => onShare!(shareOriginOf(button)),
          ),
        ),
      ],
    );
  }
}

/// The heart's pop: up to 1.2 and back in 200 ms whenever [liked] flips, so
/// the tap visibly lands. Still under reduced motion.
class _LikePop extends StatefulWidget {
  const _LikePop({required this.liked, required this.child});

  final bool liked;
  final Widget child;

  @override
  State<_LikePop> createState() => _LikePopState();
}

class _LikePopState extends State<_LikePop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 200));
  late final Animation<double> _scale = TweenSequence<double>([
    TweenSequenceItem(
        tween: Tween(begin: 1.0, end: 1.2)
            .chain(CurveTween(curve: Curves.easeOut)),
        weight: 45),
    TweenSequenceItem(
        tween: Tween(begin: 1.2, end: 1.0)
            .chain(CurveTween(curve: Curves.easeIn)),
        weight: 55),
  ]).animate(_ctrl);

  @override
  void didUpdateWidget(covariant _LikePop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.liked != widget.liked && !prefersReducedMotion(context)) {
      _ctrl.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      ScaleTransition(scale: _scale, child: widget.child);
}

class _Action extends StatelessWidget {
  const _Action({
    required this.icon,
    required this.label,
    this.count,
    this.countColor,
    this.alignEnd = false,
    this.onTap,
  });

  final Widget icon;
  final String label;
  final int? count;
  final Color? countColor;

  /// Puts the icon at the right edge of its tap area, so the last action lines
  /// up with the edge of the photo above it.
  final bool alignEnd;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final shown = (count ?? 0) > 0;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadius.pillR,
        child: ConstrainedBox(
          // The icon is 20pt; the area that takes the tap is 48.
          constraints: const BoxConstraints(
              minWidth: AppTouch.min, minHeight: AppTouch.min),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment:
                alignEnd ? MainAxisAlignment.end : MainAxisAlignment.start,
            children: [
              icon,
              if (shown) ...[
                const SizedBox(width: 6),
                Text(
                  compactCount(count!),
                  style: AppTypography.footnote
                      .copyWith(color: countColor, fontWeight: FontWeight.w600),
                ),
                const SizedBox(width: AppSpacing.xs),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
