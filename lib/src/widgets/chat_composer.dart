import 'dart:math' as math;

import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:flutter/material.dart';

import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/mentions.dart';
import 'mention_text.dart';

/// The text of a message box, plus who was picked from the "@" list.
///
/// A mention only counts while its "@Name" is still in the text, so deleting
/// the name drops it; [mentions] gives what is left at send time.
class MentionTextController extends TextEditingController {
  MentionTextController({super.text});

  final List<Mention> _picked = [];

  /// The picked mentions whose name is still in the text.
  List<Mention> get mentions => mentionsInText(text, _picked);

  /// Records a pick. Picks whose name has since left the text are dropped
  /// first, so two people with one name still line up with their "@Name"s
  /// in the order they were picked.
  void addPicked(Mention mention) {
    final present = mentionsInText(text, _picked);
    _picked
      ..clear()
      ..addAll(present);
    if (!_picked.contains(mention)) _picked.add(mention);
  }

  /// Empties the box and forgets the picks, after a send.
  void reset() {
    _picked.clear();
    clear();
  }
}

/// Watches a message box for an "@name" being typed and says who to suggest.
///
/// The people come from [load], asked once, the first time an "@" is typed,
/// so a chat nobody mentions in costs no request. A failed load is asked
/// again only at a new "@", so a phone with no connection does not ask over
/// and over while the rider types.
class MentionTypeahead extends ChangeNotifier {
  MentionTypeahead({required this.controller, required this.load, this.maxLength}) {
    controller.addListener(_update);
  }

  final MentionTextController controller;
  final Future<List<MentionCandidate>> Function() load;

  /// The limit of the field; a pick that would pass it is not inserted.
  final int? maxLength;

  /// The most rows the list shows.
  static const int maxRows = 5;

  Future<List<MentionCandidate>>? _loading;
  List<MentionCandidate> _people = const [];
  MentionQuery? _query;
  List<MentionCandidate> _shown = const [];
  bool _disposed = false;

  /// Where the "@" was when the people could not be loaded.
  int? _failedAt;

  /// Where the "@" of the last pick is. That mention is done, so the list
  /// stays shut for it ("@Priya " would otherwise still match "Priya Shah").
  int? _pickedAt;

  /// Who to suggest right now; empty when the list should be hidden.
  List<MentionCandidate> get suggestions => _shown;

  void _update() {
    final sel = controller.selection;
    final query = sel.isValid && sel.isCollapsed
        ? activeMentionQuery(controller.text, sel.baseOffset)
        : null;
    _query = query;
    if (query == null || query.start != _pickedAt) _pickedAt = null;
    if (query != null && _loading == null && query.start != _failedAt) {
      final at = query.start;
      _loading = load().then((people) {
        _people = people;
        _failedAt = null;
        return people;
      }).catchError((Object _) {
        _loading = null;
        _failedAt = at;
        return const <MentionCandidate>[];
      });
      _loading!.then((_) {
        if (!_disposed) _update();
      });
    }
    final next = query == null || _pickedAt != null
        ? const <MentionCandidate>[]
        : _people
            .where((p) => mentionNameMatches(p.name, query.query))
            .take(maxRows)
            .toList();
    if (_sameIds(next, _shown)) return;
    _shown = next;
    notifyListeners();
  }

  static bool _sameIds(List<MentionCandidate> a, List<MentionCandidate> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id) return false;
    }
    return true;
  }

  /// Puts "@Name " in place of what was typed and records the mention.
  void pick(MentionCandidate person) {
    final query = _query;
    if (query == null) return;
    final next = insertMention(controller.text, query, person.name,
        maxLength: maxLength);
    if (next == null) return;
    controller.addPicked(person.mention);
    _pickedAt = query.start;
    controller.value = TextEditingValue(
      text: next.text,
      selection: TextSelection.collapsed(offset: next.cursor),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    controller.removeListener(_update);
    super.dispose();
  }
}

/// The message box of a chat: a round "+" for photos, the text in a pill with
/// the emoji button at its end, and the round send button.
///
/// The emoji button swaps the keyboard for an emoji panel; tapping the text
/// brings the keyboard back, and Back closes the panel before the screen.
/// With [loadMentionCandidates], typing "@" opens a list of people just above
/// the box.
class ChatComposer extends StatefulWidget {
  const ChatComposer({
    super.key,
    required this.controller,
    required this.onSend,
    this.onAddPhoto,
    this.addTooltip = 'Add a photo',
    this.loadMentionCandidates,
    this.focusNode,
    this.hintText = 'Message',
  });

  final MentionTextController controller;
  final VoidCallback onSend;

  /// Opens the photo choices. Null hides the "+" button.
  final VoidCallback? onAddPhoto;

  /// What the "+" button is called: a ride's or a circle's chat also offers a poll.
  final String addTooltip;

  /// Null turns mentions off, as in a chat between two riders.
  final Future<List<MentionCandidate>> Function()? loadMentionCandidates;

  final FocusNode? focusNode;
  final String hintText;

  /// How tall the emoji panel is at most, about a keyboard's height.
  static const double emojiPanelHeight = 280;

  /// The longest message the server takes.
  static const int maxLength = 2000;

  /// The emoji panel's height on a screen [screenHeight] tall: a keyboard's
  /// height, but never more than 40% of the screen, so it fits on its side.
  static double emojiPanelHeightFor(double screenHeight) =>
      math.min(emojiPanelHeight, screenHeight * 0.4);

  @override
  State<ChatComposer> createState() => ChatComposerState();
}

class ChatComposerState extends State<ChatComposer> {
  late final FocusNode _focus = widget.focusNode ?? FocusNode();
  MentionTypeahead? _typeahead;
  bool _emojiOpen = false;

  /// Whether the emoji panel is showing.
  bool get emojiOpen => _emojiOpen;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
    final load = widget.loadMentionCandidates;
    if (load != null) {
      _typeahead = MentionTypeahead(
          controller: widget.controller, load: load, maxLength: ChatComposer.maxLength)
        ..addListener(_onSuggestions);
    }
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocus);
    if (widget.focusNode == null) _focus.dispose();
    _typeahead?.dispose();
    super.dispose();
  }

  void _onSuggestions() {
    if (mounted) setState(() {});
  }

  void _onFocus() {
    // The keyboard is coming up, so the panel makes way for it.
    if (_focus.hasFocus && _emojiOpen) setState(() => _emojiOpen = false);
  }

  void toggleEmoji() {
    if (_emojiOpen) {
      setState(() => _emojiOpen = false);
      _focus.requestFocus();
    } else {
      // The cursor stays where it was in the controller, so emoji land there.
      _focus.unfocus();
      setState(() => _emojiOpen = true);
    }
  }

  void _closeEmoji() {
    if (_emojiOpen) setState(() => _emojiOpen = false);
  }

  /// Puts [emoji] at the cursor, over any selection.
  void _insertEmoji(String emoji) {
    final value = widget.controller.value;
    final text = value.text;
    final sel = value.selection;
    final start = sel.isValid ? sel.start : text.length;
    final end = sel.isValid ? sel.end : text.length;
    final next = text.replaceRange(start, end, emoji);
    widget.controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: start + emoji.length),
    );
  }

  /// Removes the selection, or the one character before the cursor.
  void _backspace() {
    final value = widget.controller.value;
    final text = value.text;
    final sel = value.selection;
    final start = sel.isValid ? sel.start : text.length;
    final end = sel.isValid ? sel.end : text.length;
    if (start != end) {
      widget.controller.value = TextEditingValue(
        text: text.replaceRange(start, end, ''),
        selection: TextSelection.collapsed(offset: start),
      );
      return;
    }
    if (start == 0) return;
    // One whole character, so an emoji made of several code units goes at once.
    final before = text.substring(0, start).characters.skipLast(1).toString();
    widget.controller.value = TextEditingValue(
      text: before + text.substring(start),
      selection: TextSelection.collapsed(offset: before.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final suggestions = _typeahead?.suggestions ?? const <MentionCandidate>[];
    final media = MediaQuery.of(context);
    final panelHeight = ChatComposer.emojiPanelHeightFor(media.size.height);

    return PopScope(
      canPop: !_emojiOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _closeEmoji();
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (suggestions.isNotEmpty)
            MentionSuggestions(
              candidates: suggestions,
              onPick: (person) => _typeahead?.pick(person),
              maxHeight: MentionSuggestions.maxHeightFor(media),
            ),
          Container(
            decoration: BoxDecoration(
              color: c.surfaceRaised,
              border: Border(top: BorderSide(color: c.rule)),
            ),
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.xxs, AppSpacing.xxs, AppSpacing.xxs, AppSpacing.xxs),
            child: SafeArea(
              top: false,
              bottom: !_emojiOpen,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (widget.onAddPhoto != null)
                    _RoundButton(
                      tooltip: widget.addTooltip,
                      icon: Icons.add_rounded,
                      fill: c.surfaceSunken,
                      ink: c.ink,
                      onTap: widget.onAddPhoto!,
                    )
                  else
                    const SizedBox(width: AppSpacing.xs),
                  Expanded(child: _field(c)),
                  _RoundButton(
                    tooltip: 'Send',
                    icon: Icons.send_rounded,
                    fill: c.brand,
                    ink: c.onBrand,
                    onTap: widget.onSend,
                  ),
                ],
              ),
            ),
          ),
          if (_emojiOpen)
            Container(
              key: const ValueKey('emoji-panel'),
              color: c.surface,
              child: SafeArea(
                top: false,
                child: SizedBox(
                  height: panelHeight,
                  child: EmojiPicker(
                    onEmojiSelected: (_, emoji) => _insertEmoji(emoji.emoji),
                    onBackspacePressed: _backspace,
                    config: _emojiConfig(c, panelHeight),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _field(FlettraColors c) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
      decoration: BoxDecoration(
        color: c.surfaceSunken,
        borderRadius: AppRadius.panelR,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: TextField(
              controller: widget.controller,
              focusNode: _focus,
              minLines: 1,
              maxLines: 5,
              // A longer message would be cut by the server, and its copy
              // would then never match the bubble shown while it sent.
              maxLength: ChatComposer.maxLength,
              // Return sends; the text still wraps onto more lines.
              keyboardType: TextInputType.text,
              textInputAction: TextInputAction.send,
              textCapitalization: TextCapitalization.sentences,
              onTap: _closeEmoji,
              onSubmitted: (_) => widget.onSend(),
              // Keep the keyboard up for the next message.
              onEditingComplete: () {},
              style: AppTypography.body.copyWith(color: c.ink),
              decoration: InputDecoration(
                hintText: widget.hintText,
                hintStyle: AppTypography.body.copyWith(color: c.ink3),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                isDense: true,
                counterText: '',
                contentPadding: const EdgeInsets.fromLTRB(AppSpacing.md,
                    AppSpacing.sm, AppSpacing.xxs, AppSpacing.sm),
              ),
            ),
          ),
          IconButton(
            onPressed: toggleEmoji,
            tooltip: _emojiOpen ? 'Show keyboard' : 'Emoji',
            color: c.ink2,
            iconSize: 22,
            constraints: const BoxConstraints(
                minWidth: AppTouch.min, minHeight: AppTouch.min),
            icon: Icon(_emojiOpen
                ? Icons.keyboard_alt_outlined
                : Icons.sentiment_satisfied_alt_outlined),
          ),
        ],
      ),
    );
  }

  Config _emojiConfig(FlettraColors c, double height) {
    return Config(
      height: height,
      emojiViewConfig: EmojiViewConfig(
        columns: 8,
        emojiSizeMax: 28,
        backgroundColor: c.surface,
        noRecents: Text(
          'Emoji you use show up here',
          style: AppTypography.footnote.copyWith(color: c.ink3),
        ),
      ),
      categoryViewConfig: CategoryViewConfig(
        backgroundColor: c.surface,
        indicatorColor: c.brand,
        iconColor: c.ink3,
        iconColorSelected: c.ink,
        backspaceColor: c.ink2,
        dividerColor: c.rule,
        extraTab: CategoryExtraTab.BACKSPACE,
      ),
      skinToneConfig: SkinToneConfig(
        dialogBackgroundColor: c.surfaceRaised,
        indicatorColor: c.ink3,
      ),
      // Search and its bar take room the panel does not have.
      bottomActionBarConfig: const BottomActionBarConfig(enabled: false),
      searchViewConfig: SearchViewConfig(
        backgroundColor: c.surface,
        buttonIconColor: c.ink2,
      ),
    );
  }
}

/// A round 40 pt button inside a 48 pt target.
class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.tooltip,
    required this.icon,
    required this.fill,
    required this.ink,
    required this.onTap,
  });

  final String tooltip;
  final IconData icon;
  final Color fill;
  final Color ink;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        excludeSemantics: true,
        child: InkResponse(
          onTap: onTap,
          radius: AppTouch.min / 2,
          child: SizedBox(
            width: AppTouch.min,
            height: AppTouch.min + AppSpacing.xs,
            child: Center(
              child: Container(
                width: AppSpacing.xxxl,
                height: AppSpacing.xxxl,
                decoration: BoxDecoration(color: fill, shape: BoxShape.circle),
                child: Icon(icon, color: ink, size: 20),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
