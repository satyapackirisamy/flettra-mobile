import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/api_hazards.dart';
import '../../services/live_ride_session.dart' show LivePoint;
import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../../utils/api_errors.dart';
import '../../utils/road_hazard.dart';
import '../motion.dart';
import 'hazard_pins.dart';

/// What the rider has filled in so far, kept while they go to the map to
/// place the pin and come back.
class HazardDraft {
  const HazardDraft({this.kind, this.note = '', this.spot});

  final HazardKind? kind;
  final String note;

  /// The spot picked on the map by hand, or null to report from my position.
  final LivePoint? spot;

  HazardDraft withSpot(LivePoint? spot) =>
      HazardDraft(kind: kind, note: note, spot: spot);
}

/// How the sheet closed: with a report made, or to place the pin on the map.
class HazardSheetResult {
  const HazardSheetResult.reported(HazardReported this.reported) : placePin = null;
  const HazardSheetResult.placePin(HazardDraft this.placePin) : reported = null;

  final HazardReported? reported;

  /// The rider asked to place the pin: what they had filled in, to come
  /// back to.
  final HazardDraft? placePin;
}

/// Sends a report; throws what the server refused with.
typedef HazardSender = Future<HazardReported> Function({
  required HazardKind kind,
  required double lat,
  required double lng,
  String? note,
});

/// Keeps a note to [hazardNoteMax], counted as the server counts it, and
/// never cuts a character in half: not an emoji, and not a letter from its
/// vowel sign.
class HazardNoteLimit extends TextInputFormatter {
  const HazardNoteLimit();

  /// [text] cut to whole characters that fit.
  static String clip(String text) {
    if (text.length <= hazardNoteMax) return text;
    final out = StringBuffer();
    var n = 0;
    for (final ch in text.characters) {
      if (n + ch.length > hazardNoteMax) break;
      out.write(ch);
      n += ch.length;
    }
    return out.toString();
  }

  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    if (newValue.text.length <= hazardNoteMax) return newValue;
    final text = clip(newValue.text);
    final end = newValue.selection.end;
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(
          offset: end < 0 || end > text.length ? text.length : end),
    );
  }
}

/// Opens the report sheet.
///
/// [position] is my own shared position when it is fresh, read at the moment
/// of sending; null means the pin must be placed by hand. Nothing here asks
/// for location, ever.
Future<HazardSheetResult?> showHazardReportSheet(
  BuildContext context, {
  required LivePoint? Function() position,
  required HazardSender onReport,
  HazardDraft draft = const HazardDraft(),
}) {
  final c = context.c;
  return showModalBottomSheet<HazardSheetResult>(
    context: context,
    isScrollControlled: true,
    backgroundColor: c.surfaceRaised,
    shape: const RoundedRectangleBorder(borderRadius: AppRadius.sheetR),
    builder: (_) =>
        HazardReportSheet(position: position, onReport: onReport, draft: draft),
  );
}

class HazardReportSheet extends StatefulWidget {
  const HazardReportSheet({
    super.key,
    required this.position,
    required this.onReport,
    this.draft = const HazardDraft(),
  });

  final LivePoint? Function() position;
  final HazardSender onReport;
  final HazardDraft draft;

  @override
  State<HazardReportSheet> createState() => _HazardReportSheetState();
}

class _HazardReportSheetState extends State<HazardReportSheet> {
  late HazardKind? _kind = widget.draft.kind;
  late final TextEditingController _note =
      TextEditingController(text: widget.draft.note);
  bool _sending = false;
  String? _error;

  LivePoint? get _spot => widget.draft.spot;

  /// Where the report goes: the picked spot, else where I am.
  LivePoint? get _place => _spot ?? widget.position();

  HazardDraft get _draft => HazardDraft(kind: _kind, note: _note.text, spot: _spot);

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _placePin() {
    if (_sending) return;
    Navigator.pop(context, HazardSheetResult.placePin(_draft));
  }

  Future<void> _send() async {
    final kind = _kind;
    if (_sending || kind == null) return;
    final at = _place;
    if (at == null) {
      // My position went stale while the sheet was open.
      setState(() => _error = 'Your position is too old to report from. '
          'Place the pin on the map.');
      return;
    }
    if (!hazardInIndia(at.lat, at.lng)) {
      setState(() => _error = 'Hazard reports are for roads in India.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final out = await widget.onReport(
          kind: kind, lat: at.lat, lng: at.lng, note: _note.text.trim());
      if (!mounted) return;
      Haptic.success();
      Navigator.pop(context, HazardSheetResult.reported(out));
    } catch (e) {
      if (!mounted) return;
      Haptic.warning();
      setState(() {
        _sending = false;
        _error = serverMessage(e,
            fallback: "Couldn't send the report. Check your connection and try again.");
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final picked = _spot != null;
    final here = picked ? null : widget.position();
    final hasPlace = picked || here != null;
    final count = _note.text.length;

    final head = Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(color: c.warnWash, shape: BoxShape.circle),
          child: Icon(Icons.warning_amber_rounded, size: 22, color: c.warn),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Report a hazard',
                  style: AppTypography.heading.copyWith(color: c.ink)),
              Text('Riders on this road see it right away.',
                  style: AppTypography.footnote.copyWith(color: c.ink2)),
            ],
          ),
        ),
      ],
    );

    const kinds = HazardKind.values;
    final grid = Column(
      children: [
        for (var i = 0; i < kinds.length; i += 2)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : AppSpacing.xs),
            child: Row(
              children: [
                Expanded(child: _kindChoice(kinds[i])),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: i + 1 < kinds.length
                      ? _kindChoice(kinds[i + 1])
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
      ],
    );

    final note = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('hazard-note'),
          controller: _note,
          enabled: !_sending,
          minLines: 1,
          maxLines: 3,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.done,
          inputFormatters: const [HazardNoteLimit()],
          onChanged: (_) => setState(() {}),
          style: AppTypography.body.copyWith(color: c.ink),
          decoration: InputDecoration(
            hintText: 'Add a note, like "one lane open"',
            hintStyle: AppTypography.body.copyWith(color: c.ink3),
            filled: true,
            fillColor: c.surfaceSunken,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm, vertical: AppSpacing.sm),
            border: const OutlineInputBorder(
                borderRadius: AppRadius.cardR, borderSide: BorderSide.none),
            enabledBorder: const OutlineInputBorder(
                borderRadius: AppRadius.cardR, borderSide: BorderSide.none),
            disabledBorder: const OutlineInputBorder(
                borderRadius: AppRadius.cardR, borderSide: BorderSide.none),
            focusedBorder: OutlineInputBorder(
                borderRadius: AppRadius.cardR,
                borderSide: BorderSide(color: c.ink, width: 1.5)),
            counterText: '',
          ),
        ),
        const SizedBox(height: AppSpacing.xxs),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Text('$count/$hazardNoteMax',
              key: const Key('hazard-note-count'),
              semanticsLabel: '$count of $hazardNoteMax characters',
              style: AppTypography.caption.copyWith(
                  color: count >= hazardNoteMax ? c.warn : c.ink3)),
        ),
      ],
    );

    final where = Container(
      constraints: const BoxConstraints(minHeight: AppTouch.min),
      padding: const EdgeInsetsDirectional.only(start: AppSpacing.sm),
      decoration: BoxDecoration(
        borderRadius: AppRadius.cardR,
        border: Border.all(color: c.rule),
      ),
      child: Row(
        children: [
          Icon(
              picked
                  ? Icons.place_rounded
                  : here != null
                      ? Icons.my_location_rounded
                      : Icons.location_searching_rounded,
              size: 18,
              color: hasPlace ? c.route : c.ink2),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
              child: Text(
                picked
                    ? 'Reporting at the spot you picked'
                    : here != null
                        ? 'Reporting at your position'
                        : "Your position isn't known. Place the pin on the map.",
                key: const Key('hazard-where'),
                style: AppTypography.callout.copyWith(color: c.ink),
              ),
            ),
          ),
          if (hasPlace)
            Semantics(
              button: true,
              label: picked ? 'Change the spot' : 'Pick the spot on the map',
              excludeSemantics: true,
              child: Pressable(
                key: const Key('hazard-pick-on-map'),
                onTap: _sending ? null : _placePin,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                      minHeight: AppTouch.min, minWidth: AppTouch.min),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                    child: Center(
                      widthFactor: 1,
                      child: Text(picked ? 'Change' : 'Pick on map',
                          style: AppTypography.footnote.copyWith(
                              color: c.route, fontWeight: FontWeight.w700)),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    // With nowhere to report from, the one thing to do is place the pin.
    final String action;
    final VoidCallback? onAction;
    if (!hasPlace) {
      action = 'Place pin on the map';
      onAction = _placePin;
    } else {
      action = 'Report hazard';
      onAction = _kind == null ? null : _send;
    }

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.md, AppSpacing.lg, AppSpacing.md, AppSpacing.md),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              head,
              const SizedBox(height: AppSpacing.md),
              _label(c, 'What is it?'),
              const SizedBox(height: AppSpacing.xs),
              grid,
              const SizedBox(height: AppSpacing.md),
              _label(c, 'Note (optional)'),
              const SizedBox(height: AppSpacing.xs),
              note,
              const SizedBox(height: AppSpacing.xs),
              _label(c, 'Where'),
              const SizedBox(height: AppSpacing.xs),
              where,
              if (_error != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Semantics(
                  liveRegion: true,
                  child: Text(_error!,
                      key: const Key('hazard-error'),
                      style: AppTypography.callout.copyWith(color: c.bad)),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              _PrimaryButton(
                key: const Key('hazard-submit'),
                label: action,
                sending: _sending,
                onTap: _sending ? null : onAction,
              ),
              if (hasPlace && _kind == null) ...[
                const SizedBox(height: AppSpacing.xs),
                Text('Choose what it is to report it',
                    textAlign: TextAlign.center,
                    style: AppTypography.footnote.copyWith(color: c.ink3)),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _label(FlettraColors c, String text) => Text(text,
      style: AppTypography.footnote
          .copyWith(color: c.ink2, fontWeight: FontWeight.w600));

  Widget _kindChoice(HazardKind kind) {
    final c = context.c;
    final selected = _kind == kind;
    final fg = selected ? c.onHighlight : c.ink;
    return Semantics(
      button: true,
      selected: selected,
      label: kind.choice,
      excludeSemantics: true,
      child: Pressable(
        key: Key('hazard-kind-${kind.wire}'),
        haptic: false,
        onTap: _sending
            ? null
            : () {
                Haptic.selection();
                setState(() {
                  _kind = kind;
                  _error = null;
                });
              },
        child: AnimatedContainer(
          duration: prefersReducedMotion(context) ? Duration.zero : AppDuration.fast,
          constraints: const BoxConstraints(minHeight: AppTouch.min),
          padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
          decoration: BoxDecoration(
            // Always painted: the sheet's own surface when not chosen.
            color: selected ? c.highlight : c.surfaceRaised,
            borderRadius: AppRadius.cardR,
            border: Border.all(color: selected ? c.highlight : c.rule),
          ),
          child: Row(
            children: [
              Icon(hazardIcon(kind), size: 20, color: fg),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(kind.choice,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.callout.copyWith(
                        color: fg,
                        fontWeight: selected ? FontWeight.w700 : FontWeight.w600)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The sheet's one filled button: lime, dark words. Dimmed while it cannot
/// be used; a spinner while sending.
class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton(
      {super.key, required this.label, required this.onTap, this.sending = false});

  final String label;
  final VoidCallback? onTap;
  final bool sending;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final enabled = onTap != null || sending;
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: sending ? 'Sending' : label,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        borderRadius: AppRadius.pillR,
        child: Opacity(
          opacity: enabled ? 1 : 0.45,
          child: Container(
            height: AppTouch.min + AppSpacing.xxs,
            alignment: Alignment.center,
            decoration:
                BoxDecoration(color: c.highlight, borderRadius: AppRadius.pillR),
            child: sending
                ? SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: c.onHighlight))
                : Text(label,
                    style: AppTypography.bodyStrong.copyWith(color: c.onHighlight)),
          ),
        ),
      ),
    );
  }
}
