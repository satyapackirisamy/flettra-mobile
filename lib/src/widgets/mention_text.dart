import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/mentions.dart';
import 'avatar.dart';

/// Message or comment text with its mentions drawn as small chips.
///
/// Only names in [mentions] become chips; an "@" typed by hand stays plain.
/// [onBrand] is set for text on a brand-coloured bubble (your own messages),
/// where the chip turns to the bubble's on-colour so it still stands out. A
/// mention of the signed-in rider ([myId]) is drawn a step stronger, so
/// "they mean me" is easy to spot in a busy chat.
class MentionText extends StatelessWidget {
  const MentionText({
    super.key,
    required this.text,
    required this.mentions,
    required this.style,
    this.myId,
    this.onBrand = false,
  });

  final String text;
  final List<Mention> mentions;
  final TextStyle style;
  final String? myId;
  final bool onBrand;

  @override
  Widget build(BuildContext context) {
    final spans = splitMentions(text, mentions);
    if (spans.every((s) => s.mention == null)) return Text(text, style: style);

    final c = context.c;
    return Text.rich(
      TextSpan(
        style: style,
        children: [
          for (final span in spans)
            if (span.mention == null)
              TextSpan(text: span.text)
            else
              WidgetSpan(
                alignment: PlaceholderAlignment.baseline,
                baseline: TextBaseline.alphabetic,
                child: _chip(c, span),
              ),
        ],
      ),
    );
  }

  Widget _chip(FlettraColors c, MentionSpan span) {
    final isMe = myId != null && span.mention!.id == myId;
    // Yours: the chip takes the bubble's on-colour with brand text, as in the
    // design. Theirs: a brand wash, or for a mention of you, a brand fill.
    final Color fill;
    final Color ink;
    if (onBrand) {
      fill = c.onBrand;
      ink = c.brand;
    } else if (isMe) {
      fill = c.brand;
      ink = c.onBrand;
    } else {
      fill = c.brandWash;
      ink = c.brand;
    }
    return Semantics(
      label: isMe ? 'Mention of you, ${span.mention!.name}' : null,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
        decoration: BoxDecoration(color: fill, borderRadius: AppRadius.chipR),
        child: Text(
          span.text,
          style: style.copyWith(
            color: ink,
            fontWeight: isMe ? FontWeight.w800 : FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

/// Someone who can be mentioned, as the suggestion list shows them.
class MentionCandidate {
  const MentionCandidate({
    required this.id,
    required this.name,
    this.picture,
    this.tag,
  });

  final String id;
  final String name;
  final String? picture;

  /// A short role beside the name, such as "Host".
  final String? tag;

  Mention get mention => Mention(id: id, name: name);
}

/// The list of people that opens above the message box while an "@name" is
/// being typed.
class MentionSuggestions extends StatelessWidget {
  const MentionSuggestions({
    super.key,
    required this.candidates,
    required this.onPick,
    this.maxHeight,
  });

  final List<MentionCandidate> candidates;
  final ValueChanged<MentionCandidate> onPick;

  /// The most it may take up; past that it scrolls.
  final double? maxHeight;

  /// About how tall a message box and a screen's header are together, kept
  /// clear when the list is sized.
  static const double _reserved = 120;

  /// Half of what is left above the keyboard once the header and the message
  /// box are counted, and never less than one row. On a small phone with the
  /// keyboard up, or with large text, that is two rows or so and the rest
  /// scroll, instead of the list pushing past the top of the screen.
  static double maxHeightFor(MediaQueryData media) {
    final free = media.size.height -
        media.viewInsets.bottom -
        media.padding.top -
        media.padding.bottom -
        _reserved * media.textScaler.scale(1);
    return math.max(AppTouch.min, free * 0.5);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        border: Border(top: BorderSide(color: c.rule)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
      constraints: BoxConstraints(maxHeight: maxHeight ?? double.infinity),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < candidates.length; i++)
              _row(c, candidates[i], first: i == 0),
          ],
        ),
      ),
    );
  }

  Widget _row(FlettraColors c, MentionCandidate person, {required bool first}) {
    return Semantics(
      button: true,
      label: person.tag == null
          ? 'Mention ${person.name}'
          : 'Mention ${person.name}, ${person.tag}',
      excludeSemantics: true,
      child: InkWell(
        onTap: () => onPick(person),
        child: Container(
          constraints: const BoxConstraints(minHeight: AppTouch.min),
          decoration: BoxDecoration(
            border: first ? null : Border(top: BorderSide(color: c.ruleSoft)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
          child: Row(
            children: [
              Avatar(imageUrl: person.picture, name: person.name, size: 30),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  person.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.bodyStrong.copyWith(color: c.ink),
                ),
              ),
              if (person.tag != null)
                Text(person.tag!,
                    style: AppTypography.footnote.copyWith(color: c.ink2)),
            ],
          ),
        ),
      ),
    );
  }
}
