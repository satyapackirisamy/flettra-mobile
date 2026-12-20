import 'package:flutter/material.dart';

import '../../screens/passport_screen.dart';
import '../../services/api_passport.dart';
import '../../services/api_service.dart';
import '../../services/rides_changed.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../motion.dart';
import 'stamp_badge.dart';

export '../../utils/passport_share.dart' show passportFirstName;

/// How many stamps the entry points preview.
const int passportPreviewCount = 4;

/// The way into the ride passport from the rider's own page: the newest few
/// stamps and how many there are.
///
/// It loads its own numbers, so the page it sits on needs nothing but this
/// widget. When they cannot be had it is still a way in: the card stays, and
/// says less.
class PassportCard extends StatefulWidget {
  const PassportCard({super.key, this.firstName});

  /// Passed on to the passport page for the picture it shares.
  final String? firstName;

  @override
  State<PassportCard> createState() => _PassportCardState();
}

class _PassportCardState extends State<PassportCard> {
  final ApiService _api = ApiService();
  Passport? _passport;
  bool _loading = true;
  int _newCount = 0;

  @override
  void initState() {
    super.initState();
    ridesChanged.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    ridesChanged.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final passport = await _api.getMyPassport();
      final fresh = newStampKeys(
          [for (final stamp in passport.earned) stamp.key],
          await PassportCache.seen());
      if (!mounted) return;
      setState(() {
        _passport = passport;
        _newCount = fresh.length;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _open() async {
    await Navigator.push(
        context, fadeThroughRoute(PassportScreen(firstName: widget.firstName)));
    // The page has shown the new stamps, and may have found more.
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final passport = _passport;
    final stamps = passport == null
        ? const <StampView>[]
        : earnedStamps(passport).take(passportPreviewCount).toList();
    final count = passport?.totals.stamps ?? 0;

    final String trailing;
    if (passport == null) {
      trailing = '';
    } else if (count == 0) {
      trailing = 'No stamps yet';
    } else {
      trailing = stampCountLabel(count);
    }

    return Semantics(
      container: true,
      button: true,
      label: [
        'Ride passport',
        if (trailing.isNotEmpty) trailing,
        if (_newCount > 0) '$_newCount new',
      ].join(', '),
      hint: 'Opens your passport',
      excludeSemantics: true,
      onTap: _open,
      child: Pressable(
        onTap: _open,
        scale: 0.985,
        child: Container(
          padding: AppSpacing.card,
          decoration: BoxDecoration(
            color: c.surfaceSunken,
            borderRadius: AppRadius.cardR,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // A Wrap, so at large text sizes the count drops under the
              // title instead of running off the card.
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xxs,
                children: [
                  Text(
                    'Ride passport',
                    style: AppTypography.callout
                        .copyWith(color: c.ink, fontWeight: FontWeight.w600),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_newCount > 0) ...[
                        const StampNewMark(),
                        const SizedBox(width: AppSpacing.xs),
                      ],
                      if (trailing.isNotEmpty)
                        Flexible(
                          child: Text(
                            trailing,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.footnote
                                .copyWith(color: c.ink2),
                          ),
                        ),
                      Icon(Icons.chevron_right_rounded,
                          size: 20, color: c.ink3),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              if (passport == null && _loading)
                const _PreviewSkeleton()
              else if (stamps.isEmpty)
                Text(
                  passport == null
                      ? 'See your stamps and the places still to ride'
                      : 'Complete your first ride to start your passport',
                  style: AppTypography.footnote.copyWith(color: c.ink2),
                )
              else
                StampPreviewRow(stamps: stamps),
            ],
          ),
        ),
      ),
    );
  }
}

/// The stamps another rider holds, on their profile: a heading with the
/// count, and the newest few. Read-only, and it shows only what has been
/// earned, never what has not.
///
/// It takes up no room while it loads, when it fails, when the rider has no
/// stamps, or when the two riders cannot see each other.
class RiderPassportRow extends StatefulWidget {
  const RiderPassportRow({super.key, required this.userId});

  final String userId;

  @override
  State<RiderPassportRow> createState() => _RiderPassportRowState();
}

class _RiderPassportRowState extends State<RiderPassportRow> {
  RiderPassport? _passport;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final passport = await ApiService().getRiderPassport(widget.userId);
      if (mounted) setState(() => _passport = passport);
    } catch (_) {
      // Nothing to show is the right answer to every failure here.
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final passport = _passport;
    if (passport == null || passport.earned.isEmpty) {
      return const SizedBox.shrink();
    }
    final stamps = [
      for (final stamp in passport.earned.take(passportPreviewCount)) stamp.view,
    ];
    final more = passport.stamps - stamps.length;

    return FadeSlideIn(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(
                top: AppSpacing.lg, bottom: AppSpacing.xs),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      'Ride passport',
                      style: AppTypography.heading.copyWith(color: c.ink),
                    ),
                  ),
                ),
                Text(
                  stampCountLabel(passport.stamps),
                  style: AppTypography.footnote.copyWith(color: c.ink2),
                ),
              ],
            ),
          ),
          StampPreviewRow(stamps: stamps),
          if (more > 0)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xxs),
              child: Text(
                'and $more more',
                style: AppTypography.footnote.copyWith(color: c.ink2),
              ),
            ),
        ],
      ),
    );
  }
}

/// Up to four earned stamps side by side, each with its name.
class StampPreviewRow extends StatelessWidget {
  const StampPreviewRow({super.key, required this.stamps});

  final List<StampView> stamps;

  static const double badgeSize = 40;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < passportPreviewCount; i++)
          Expanded(
            child: i >= stamps.length
                ? const SizedBox.shrink()
                : Semantics(
                    container: true,
                    label: stampSemantics(stamps[i]),
                    excludeSemantics: true,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          StampBadge(
                            kind: stamps[i].kind,
                            stampKey: stamps[i].key,
                            earned: true,
                            size: badgeSize,
                          ),
                          const SizedBox(height: AppSpacing.xxs),
                          Text(
                            stamps[i].name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: AppTypography.caption.copyWith(
                                color: c.ink, fontWeight: FontWeight.w500),
                          ),
                        ],
                      ),
                    ),
                  ),
          ),
      ],
    );
  }
}

/// The row's shape while it loads. Plain blocks in the rule colour: the
/// card is already the sunken surface, where the usual skeleton would not
/// show.
class _PreviewSkeleton extends StatelessWidget {
  const _PreviewSkeleton();

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final stamp = Expanded(
      child: Column(
        children: [
          Container(
            width: StampPreviewRow.badgeSize,
            height: StampPreviewRow.badgeSize,
            decoration: BoxDecoration(color: c.rule, shape: BoxShape.circle),
          ),
          const SizedBox(height: AppSpacing.xxs + 2),
          Container(
            width: 44,
            height: 10,
            decoration:
                BoxDecoration(color: c.rule, borderRadius: AppRadius.chipR),
          ),
        ],
      ),
    );
    return ExcludeSemantics(
      child: Row(children: [stamp, stamp, stamp, stamp]),
    );
  }
}
