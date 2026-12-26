import 'package:dio/dio.dart' show DioException;
import 'package:flutter/material.dart';

import '../../screens/packing_list_screen.dart';
import '../../services/api_packing.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../motion.dart';

/// The ride page's way into the packing list, for the riders on the ride.
///
/// Takes no room until the list has answered, and asks after the page's
/// first frame so it never holds the page up. With the list it is a row
/// reading "3 of 5 taken · You: 2 of 4". When the server cannot be reached
/// the row still shows, with a plain line, so the list can be opened once
/// the connection is back; when the server says the list is not this
/// rider's to see, it stays hidden.
///
/// Carries its own space above, so a hidden entry leaves no gap.
class PackingEntry extends StatefulWidget {
  const PackingEntry({
    super.key,
    required this.rideId,
    this.rideName,
    this.source,
  });

  final String rideId;
  final String? rideName;

  /// Null uses the server; a test passes its own.
  final PackingSource? source;

  static const String title = 'Packing list';
  static const String plainLine = 'What to bring, and who brings what';

  @override
  State<PackingEntry> createState() => _PackingEntryState();
}

class _PackingEntryState extends State<PackingEntry> {
  late PackingSource _source = widget.source ?? PackingSource.api(widget.rideId);

  PackingList? _list;

  /// The list could not be read, but may be on a second try.
  bool _unreached = false;

  /// Counts requests, so a slow old answer never replaces a newer one.
  int _asked = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didUpdateWidget(PackingEntry old) {
    super.didUpdateWidget(old);
    if (old.rideId != widget.rideId || old.source != widget.source) {
      _source = widget.source ?? PackingSource.api(widget.rideId);
      _list = null;
      _unreached = false;
      _load();
    }
  }

  Future<void> _load() async {
    if (!mounted) return;
    final asked = ++_asked;
    try {
      final list = await _source.load();
      if (!mounted || asked != _asked) return;
      setState(() {
        _list = list;
        _unreached = false;
      });
    } catch (e) {
      if (!mounted || asked != _asked) return;
      // A refusal (not on the ride, ride gone) hides the row; anything else
      // keeps what was there, or shows the plain row.
      final status = e is DioException ? e.response?.statusCode : null;
      final refused = status != null && status >= 400 && status < 500;
      setState(() {
        if (refused) _list = null;
        _unreached = !refused;
      });
    }
  }

  Future<void> _open() async {
    await Navigator.push(
      context,
      fadeThroughRoute(PackingListScreen(
        rideId: widget.rideId,
        rideName: widget.rideName,
        initial: _list,
        source: _source,
      )),
    );
    // Whatever was claimed or ticked in there shows in the line here.
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    final Widget child;
    if (list == null && !_unreached) {
      child = const SizedBox(width: double.infinity);
    } else {
      child = _EntryRow(
        key: const ValueKey('packing-entry'),
        line: list?.summary ?? PackingEntry.plainLine,
        onTap: _open,
      );
    }
    if (prefersReducedMotion(context)) return child;
    // Grows into place instead of shoving the page down in one frame.
    return AnimatedSize(
      duration: AppDuration.base,
      curve: Curves.easeOut,
      alignment: Alignment.topCenter,
      child: child,
    );
  }
}

class _EntryRow extends StatelessWidget {
  const _EntryRow({super.key, required this.line, required this.onTap});

  final String line;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xs),
      child: Semantics(
        button: true,
        label: '${PackingEntry.title}. $line',
        excludeSemantics: true,
        child: Pressable(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: AppTouch.min),
            padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md, vertical: AppSpacing.sm),
            decoration: BoxDecoration(
              color: c.surfaceSunken,
              borderRadius: AppRadius.cardR,
            ),
            child: Row(
              children: [
                Icon(Icons.backpack_outlined, color: c.ink, size: 22),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(PackingEntry.title,
                          style:
                              AppTypography.bodyStrong.copyWith(color: c.ink)),
                      Text(line,
                          style:
                              AppTypography.footnote.copyWith(color: c.ink2)),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: c.ink3),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
