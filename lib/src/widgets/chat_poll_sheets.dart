import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/api_errors.dart';
import '../utils/chat_poll.dart';
import 'avatar.dart';
import 'confirm_action_sheet.dart';
import 'settle/pill_button.dart';

/// What the "Ask a poll" sheet sends.
class PollDraft {
  const PollDraft({required this.question, required this.answers, required this.multiple});

  final String question;
  final List<String> answers;
  final bool multiple;
}

/// Opens the "Ask a poll" sheet. [send] asks the poll and answers with its
/// chat message, which is what this returns; null when the rider backed out.
Future<Map<String, dynamic>?> showAskPollSheet(
  BuildContext context, {
  required Future<Map<String, dynamic>> Function(PollDraft draft) send,
}) {
  return showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => AskPollSheet(send: send),
  );
}

/// A question, two to six answers, and whether more than one may be picked.
class AskPollSheet extends StatefulWidget {
  const AskPollSheet({super.key, required this.send});

  final Future<Map<String, dynamic>> Function(PollDraft draft) send;

  static const String title = 'Ask a poll';
  static const String sendLabel = 'Send poll';
  static const String addAnswer = 'Add an answer';
  static const String multipleLabel = 'Let people pick more than one';
  static const String failed = 'Could not send the poll. Please try again.';

  @override
  State<AskPollSheet> createState() => _AskPollSheetState();
}

class _AskPollSheetState extends State<AskPollSheet> {
  final _question = TextEditingController();
  final List<TextEditingController> _answers = [TextEditingController(), TextEditingController()];
  final List<FocusNode> _answerFocus = [FocusNode(), FocusNode()];
  bool _multiple = false;
  bool _sending = false;
  String? _questionError;
  String? _answersError;
  String? _failed;

  @override
  void dispose() {
    _question.dispose();
    for (final a in _answers) {
      a.dispose();
    }
    for (final f in _answerFocus) {
      f.dispose();
    }
    super.dispose();
  }

  void _addAnswer() {
    if (_answers.length >= PollRules.answersMax) return;
    setState(() {
      _answers.add(TextEditingController());
      _answerFocus.add(FocusNode());
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _answerFocus.last.requestFocus();
    });
  }

  void _removeAnswer(int i) {
    if (_answers.length <= PollRules.answersMin) return;
    final gone = _answers.removeAt(i);
    final focus = _answerFocus.removeAt(i);
    setState(() => _answersError = null);
    // After this frame: the field that used them is still on screen until then.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      gone.dispose();
      focus.dispose();
    });
  }

  Future<void> _send() async {
    if (_sending) return;
    final answers = [for (final a in _answers) a.text];
    final questionError = PollRules.questionError(_question.text);
    final answersError = PollRules.answersError(answers);
    setState(() {
      _questionError = questionError;
      _answersError = answersError;
      _failed = null;
    });
    if (questionError != null || answersError != null) return;

    setState(() => _sending = true);
    try {
      final message = await widget.send(PollDraft(
        question: _question.text.replaceAll(RegExp(r'\s+'), ' ').trim(),
        answers: PollRules.answersOf(answers),
        multiple: _multiple,
      ));
      if (mounted) Navigator.pop(context, message);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _failed = isTooManyTries(e)
            ? serverMessage(e, fallback: tooManyTriesMessage)
            : serverMessage(e, fallback: AskPollSheet.failed);
      });
    }
  }

  Widget _label(String text) => ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.xxs + 2),
          child: Text(text,
              style: AppTypography.callout
                  .copyWith(color: context.c.ink2, fontWeight: FontWeight.w700)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final failed = _failed;
    final answersError = _answersError;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, AppSpacing.md),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(AskPollSheet.title,
                    style: AppTypography.title.copyWith(color: c.ink)),
              ),
              const SizedBox(height: AppSpacing.md),
              _label('Question'),
              Semantics(
                label: 'Question',
                child: TextField(
                  key: const Key('poll-question'),
                  controller: _question,
                  enabled: !_sending,
                  autofocus: true,
                  minLines: 1,
                  maxLines: 3,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.next,
                  inputFormatters: [LengthLimitingTextInputFormatter(PollRules.questionMax)],
                  style: AppTypography.body.copyWith(color: c.ink),
                  onChanged: (_) {
                    if (_questionError != null) setState(() => _questionError = null);
                  },
                  decoration: InputDecoration(
                    hintText: 'Anybody up for a ride this weekend?',
                    hintStyle: AppTypography.body.copyWith(color: c.ink3),
                    errorText: _questionError,
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              _label('Answers'),
              for (var i = 0; i < _answers.length; i++)
                Padding(
                  // Keyed by its controller, so removing one keeps the others' words.
                  key: ObjectKey(_answers[i]),
                  padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                  child: Row(
                    children: [
                      Expanded(
                        child: Semantics(
                          label: 'Answer ${i + 1}',
                          child: TextField(
                            key: Key('poll-answer-field-$i'),
                            controller: _answers[i],
                            focusNode: _answerFocus[i],
                            enabled: !_sending,
                            textCapitalization: TextCapitalization.sentences,
                            textInputAction: i == _answers.length - 1
                                ? TextInputAction.done
                                : TextInputAction.next,
                            inputFormatters: [
                              LengthLimitingTextInputFormatter(PollRules.answerMax),
                            ],
                            style: AppTypography.body.copyWith(color: c.ink),
                            onChanged: (_) {
                              if (_answersError != null) setState(() => _answersError = null);
                            },
                            decoration: InputDecoration(
                              hintText: switch (i) {
                                0 => "I'm in",
                                1 => 'I have other plans',
                                _ => 'Answer ${i + 1}',
                              },
                              hintStyle: AppTypography.body.copyWith(color: c.ink3),
                            ),
                          ),
                        ),
                      ),
                      if (_answers.length > PollRules.answersMin)
                        IconButton(
                          key: Key('poll-remove-answer-$i'),
                          tooltip: 'Remove answer ${i + 1}',
                          onPressed: _sending ? null : () => _removeAnswer(i),
                          icon: Icon(Icons.close_rounded, color: c.ink3),
                        ),
                    ],
                  ),
                ),
              if (answersError != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(answersError,
                        key: const Key('poll-answers-error'),
                        style: AppTypography.footnote.copyWith(color: c.bad)),
                  ),
                ),
              if (_answers.length < PollRules.answersMax)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: const Key('poll-add-answer'),
                    onPressed: _sending ? null : _addAnswer,
                    style: TextButton.styleFrom(
                      foregroundColor: c.ink2,
                      minimumSize: const Size(AppTouch.iosMin, AppTouch.iosMin),
                      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: Text(AskPollSheet.addAnswer,
                        style: AppTypography.callout
                            .copyWith(color: c.ink2, fontWeight: FontWeight.w700)),
                  ),
                ),
              MergeSemantics(
                child: Row(
                  children: [
                    Expanded(
                      child: Text(AskPollSheet.multipleLabel,
                          style: AppTypography.body.copyWith(color: c.ink)),
                    ),
                    Switch.adaptive(
                      key: const Key('poll-multiple'),
                      value: _multiple,
                      onChanged: _sending ? null : (v) => setState(() => _multiple = v),
                    ),
                  ],
                ),
              ),
              if (failed != null) ...[
                const SizedBox(height: AppSpacing.xs),
                Semantics(
                  liveRegion: true,
                  child: Text(failed,
                      key: const Key('poll-failed'),
                      style: AppTypography.footnote.copyWith(color: c.bad)),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              PillButton(
                key: const Key('poll-send'),
                label: AskPollSheet.sendLabel,
                busy: _sending,
                onTap: _send,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens the list of who picked what. [load] fetches every voter; [close]
/// closes the poll and is only offered to a rider who may ([ChatPoll.canClose]).
Future<void> showPollVotersSheet(
  BuildContext context, {
  required ChatPoll poll,
  required Future<ChatPoll> Function() load,
  required Future<void> Function() close,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => PollVotersSheet(poll: poll, load: load, close: close),
  );
}

/// Every answer of a poll with everyone who picked it, and "Close poll" for
/// the rider who asked, the ride's host or the circle's admin.
class PollVotersSheet extends StatefulWidget {
  const PollVotersSheet({super.key, required this.poll, required this.load, required this.close});

  /// The poll as the chat has it: shown at once, with only its first faces.
  final ChatPoll poll;
  final Future<ChatPoll> Function() load;
  final Future<void> Function() close;

  static const String closeLabel = 'Close poll';
  static const String nobody = 'Nobody yet';
  static const String loadFailed = 'Could not load everyone who voted.';

  @override
  State<PollVotersSheet> createState() => _PollVotersSheetState();
}

class _PollVotersSheetState extends State<PollVotersSheet> {
  late ChatPoll _poll = widget.poll;
  bool _loading = true;
  bool _loadFailed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final poll = await widget.load();
      if (mounted) setState(() => _poll = poll);
    } catch (_) {
      if (mounted) setState(() => _loadFailed = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _close() async {
    final closed = await showConfirmActionSheet(
      context,
      title: 'Close this poll?',
      lines: const [
        'Nobody can vote or change their answer after this.',
        'The result stays in the chat.',
      ],
      confirmLabel: PollVotersSheet.closeLabel,
      cancelLabel: 'Keep it open',
      onConfirm: widget.close,
      failure: 'Could not close the poll. Please try again.',
    );
    if (closed && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final poll = _poll;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, AppSpacing.md),
          children: [
            Semantics(
              header: true,
              child: Text(poll.question, style: AppTypography.title.copyWith(color: c.ink)),
            ),
            const SizedBox(height: AppSpacing.xxs),
            Text(poll.tally, style: AppTypography.callout.copyWith(color: c.ink2)),
            if (_loadFailed) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(PollVotersSheet.loadFailed,
                  style: AppTypography.footnote.copyWith(color: c.bad)),
            ],
            for (final option in poll.options) ...[
              const SizedBox(height: AppSpacing.md),
              Semantics(
                header: true,
                label: '${option.text}, ${option.count == 1 ? '1 vote' : '${option.count} votes'}'
                    '${poll.myOptionIds.contains(option.id) ? ', your answer' : ''}',
                child: ExcludeSemantics(
                  child: Row(
                    children: [
                      if (poll.myOptionIds.contains(option.id)) ...[
                        Icon(Icons.check_rounded, size: 16, color: c.ink),
                        const SizedBox(width: AppSpacing.xxs),
                      ],
                      Expanded(
                        child: Text(option.text,
                            style: AppTypography.bodyStrong.copyWith(color: c.ink)),
                      ),
                      Text('${option.count}',
                          style: AppTypography.bodyStrong.copyWith(color: c.ink2)),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.xxs),
              if (option.count == 0)
                Text(PollVotersSheet.nobody,
                    style: AppTypography.callout.copyWith(color: c.ink3))
              else ...[
                for (final voter in option.voters)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs + 1),
                    child: Row(
                      children: [
                        ExcludeSemantics(
                          child: Avatar(imageUrl: voter.picture, name: voter.name, size: 32),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Text(voter.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.body.copyWith(color: c.ink)),
                        ),
                      ],
                    ),
                  ),
                // The chat's copy holds only the first faces until the rest arrive.
                if (_loading && option.count > option.voters.length)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
                    child: Text('Loading the rest…',
                        style: AppTypography.footnote.copyWith(color: c.ink3)),
                  ),
              ],
            ],
            if (poll.canClose) ...[
              const SizedBox(height: AppSpacing.lg),
              PillButton(
                key: const Key('poll-close'),
                label: PollVotersSheet.closeLabel,
                style: PillStyle.outline,
                onTap: _close,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
