import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../../utils/vehicle.dart';
import '../../utils/vehicle_papers.dart';
import '../motion.dart';
import '../skeleton.dart';
import 'paper_editor_sheet.dart';
import 'papers_source.dart';
import 'vehicle_card.dart';

/// The papers under the rider's own Garage: for each vehicle its odometer,
/// insurance, pollution certificate and next service; then the rider's own
/// driving licence, once, under "Your papers" (a licence belongs to the
/// rider, not to any one bike).
///
/// Only ever built for the signed-in rider's own garage. Against a server
/// from before this feature it draws nothing at all.
class PapersSection extends StatefulWidget {
  const PapersSection({super.key, required this.source, required this.vehicles});

  final PapersSource source;

  /// The vehicles on screen, in the garage's order.
  final List<Vehicle> vehicles;

  @override
  State<PapersSection> createState() => PapersSectionState();
}

enum _Load { loading, ready, failed, unavailable }

class PapersSectionState extends State<PapersSection> {
  GaragePapers? _papers;
  _Load _load = _Load.loading;

  @override
  void initState() {
    super.initState();
    reload();
  }

  @override
  void didUpdateWidget(PapersSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A vehicle was added or removed: read again, quietly.
    final before = oldWidget.vehicles.map((v) => v.id).join(',');
    final now = widget.vehicles.map((v) => v.id).join(',');
    if (before != now) reload();
  }

  /// Reads the papers again. What is on screen stays until the answer comes.
  Future<void> reload() async {
    if (_load == _Load.failed) setState(() => _load = _Load.loading);
    try {
      final papers = await widget.source.load();
      if (!mounted) return;
      setState(() {
        _papers = papers;
        _load = _Load.ready;
      });
    } on DioException catch (e) {
      if (!mounted) return;
      // A server that predates paper reminders has no such route: no
      // section, rather than an error about something the rider never saw.
      final gone = e.response?.statusCode == 404;
      setState(() => _load = gone
          ? _Load.unavailable
          : (_papers == null ? _Load.failed : _Load.ready));
    } catch (_) {
      if (!mounted) return;
      setState(() => _load = _papers == null ? _Load.failed : _Load.ready);
    }
  }

  void _apply(GaragePapers Function(GaragePapers) change) {
    final papers = _papers;
    if (papers == null || !mounted) return;
    setState(() => _papers = change(papers));
  }

  /// Add or edit one of a vehicle's papers. With no [kind] it is "Add a
  /// document": the picker, starting on the first paper not yet added.
  Future<void> _editVehiclePaper(Vehicle v, [PaperKind? kind]) async {
    final papers = _papers;
    if (papers == null) return;
    final mine = papers.of(v.id);
    final change = await showPaperEditor(
      context,
      source: widget.source,
      subject: vehicleTitle(v),
      vehicleId: v.id,
      kinds: kind == null ? PaperKind.vehicleKinds : [kind],
      initialKind:
          kind ?? (mine.missing.isEmpty ? null : mine.missing.first),
      current: mine.of,
      odometerKm: mine.odometerKm,
    );
    if (change == null) return;
    _apply((p) {
      final now = p.of(v.id);
      final paper = change.paper;
      return p.withVehicle(
          v.id, paper == null ? now.without(change.kind) : now.withPaper(paper));
    });
  }

  Future<void> _editLicence() async {
    final papers = _papers;
    if (papers == null) return;
    final change = await showPaperEditor(
      context,
      source: widget.source,
      subject: "Yours, whichever vehicle you're on",
      kinds: const [PaperKind.licence],
      current: (_) => papers.licence,
    );
    if (change == null) return;
    _apply((p) => p.withLicence(change.paper));
  }

  Future<void> _editOdometer(Vehicle v) async {
    final papers = _papers;
    if (papers == null) return;
    final change = await showOdometerEditor(
      context,
      source: widget.source,
      vehicleId: v.id,
      subject: vehicleTitle(v),
      current: papers.of(v.id).odometerKm,
    );
    if (change == null) return;
    _apply((p) => p.withVehicle(v.id, p.of(v.id).withOdometer(change.km)));
  }

  @override
  Widget build(BuildContext context) {
    if (_load == _Load.unavailable) return const SizedBox.shrink();
    final papers = _papers;
    final today = widget.source.today;

    final Widget body;
    if (papers == null && _load == _Load.failed) {
      body = _FailedCard(key: const ValueKey('papers-failed'), onRetry: reload);
    } else if (papers == null) {
      body = const _PapersSkeleton(key: ValueKey('papers-loading'));
    } else {
      body = Column(
        key: const ValueKey('papers-ready'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final v in widget.vehicles)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.lg),
              child: VehiclePapersCard(
                key: ValueKey('papers-${v.id}'),
                vehicle: v,
                papers: papers.of(v.id),
                today: today,
                onPaper: (kind) => _editVehiclePaper(v, kind),
                onAdd: () => _editVehiclePaper(v),
                onOdometer: () => _editOdometer(v),
              ),
            ),
          LicenceCard(
              licence: papers.licence, today: today, onTap: _editLicence),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionHeader(
          summary: papers == null
              ? null
              : papersSummary(papers,
                  vehicleIds: widget.vehicles.map((v) => v.id), today: today),
        ),
        const SizedBox(height: AppSpacing.sm),
        AnimatedSwitcher(
          duration: prefersReducedMotion(context)
              ? Duration.zero
              : AppDuration.base,
          switchInCurve: Curves.easeOut,
          layoutBuilder: (current, previous) => Stack(
            alignment: Alignment.topCenter,
            children: [...previous, if (current != null) current],
          ),
          child: body,
        ),
      ],
    );
  }
}

/// "Papers", who can see them, and how many need a look.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.summary});

  final PapersSummary? summary;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final s = summary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Semantics(
              header: true,
              child: Text('Papers',
                  maxLines: 1,
                  style: AppTypography.heading.copyWith(color: c.ink)),
            ),
            const SizedBox(width: AppSpacing.sm),
            // The summary takes all the room the title leaves, so it is
            // whole on a narrow phone too.
            if (s != null)
              Expanded(
                child: Row(
                  key: const Key('papers-summary'),
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Container(
                      width: AppSpacing.xs,
                      height: AppSpacing.xs,
                      decoration: BoxDecoration(
                          color: _toneInk(c, s.tone), shape: BoxShape.circle),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Flexible(
                      child: Text(s.text,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.footnote.copyWith(color: c.ink2)),
                    ),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 2),
        Text('Only you can see these.',
            style: AppTypography.footnote.copyWith(color: c.ink3)),
      ],
    );
  }
}

Color _toneInk(FlettraColors c, PaperTone tone) => switch (tone) {
      PaperTone.ok => c.ok,
      PaperTone.warn => c.warn,
      PaperTone.bad => c.bad,
      PaperTone.neutral => c.ink2,
    };

Color _toneWash(FlettraColors c, PaperTone tone) => switch (tone) {
      PaperTone.ok => c.okWash,
      PaperTone.warn => c.warnWash,
      PaperTone.bad => c.badWash,
      PaperTone.neutral => c.surfaceSunken,
    };

/// The status chip on the right of a paper's row: the app's ok, warn and bad
/// washes with their own text colours, or a plain one.
class PaperChip extends StatelessWidget {
  const PaperChip({super.key, required this.tone, required this.label});

  final PaperTone tone;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return AnimatedContainer(
      duration: AppDuration.base,
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xs, vertical: AppSpacing.xxs),
      decoration: BoxDecoration(
          color: _toneWash(c, tone), borderRadius: AppRadius.pillR),
      child: Text(label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.caption.copyWith(color: _toneInk(c, tone))),
    );
  }
}

/// One paper: its icon, its name, the line under it, and its chip.
class PaperRow extends StatelessWidget {
  const PaperRow({
    super.key,
    required this.kind,
    required this.status,
    this.onTap,
  });

  final PaperKind kind;
  final PaperStatus status;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AppTouch.min + AppSpacing.xs),
      child: Padding(
        padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                  color: c.surfaceSunken, borderRadius: AppRadius.chipR),
              child: Icon(paperIcon(kind), size: 20, color: c.ink2),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(kind.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodyStrong.copyWith(color: c.ink)),
                  Text(status.line,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.footnote.copyWith(color: c.ink2)),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 132),
              child: PaperChip(tone: status.tone, label: status.chip),
            ),
          ],
        ),
      ),
    );
    return Semantics(
      button: onTap != null,
      label: '${kind.label}, ${status.line}, ${status.chip}',
      hint: onTap == null ? null : 'Opens to change or remove',
      excludeSemantics: true,
      onTap: onTap,
      child:
          onTap == null ? row : Pressable(onTap: onTap, scale: 0.99, child: row),
    );
  }
}

/// A card's outline: the raised surface the Garage's vehicle cards use.
class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        borderRadius: AppRadius.cardR,
        border: Border.all(color: c.rule, width: AppElevation.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

class _RowRule extends StatelessWidget {
  const _RowRule();

  @override
  Widget build(BuildContext context) => Padding(
        // Starts under the text, past the icon well.
        padding: const EdgeInsets.only(left: AppSpacing.sm + 36 + AppSpacing.sm),
        child: Container(height: AppElevation.hairline, color: context.c.ruleSoft),
      );
}

/// One vehicle's papers: its name and odometer, a card with a row per paper
/// (or an invitation to add the first), and "Add a document" while any of
/// the three is still missing.
class VehiclePapersCard extends StatelessWidget {
  const VehiclePapersCard({
    super.key,
    required this.vehicle,
    required this.papers,
    required this.today,
    required this.onPaper,
    required this.onAdd,
    required this.onOdometer,
  });

  final Vehicle vehicle;
  final VehiclePapers papers;
  final DateTime today;
  final ValueChanged<PaperKind> onPaper;
  final VoidCallback onAdd;
  final VoidCallback onOdometer;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final odometer = odometerLine(papers.odometerKm);
    final rows = papers.papers;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Icon(vehicleIcon(vehicle.type), size: 20, color: c.ink2),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(vehicleTitle(vehicle),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodyStrong.copyWith(color: c.ink)),
                  Text(odometer ?? 'Odometer not added yet',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.footnote
                          .copyWith(color: odometer == null ? c.ink3 : c.ink2)),
                ],
              ),
            ),
            Semantics(
              label: odometer == null
                  ? 'Add the odometer reading for ${vehicleTitle(vehicle)}'
                  : 'Update the odometer reading for ${vehicleTitle(vehicle)}',
              button: true,
              excludeSemantics: true,
              onTap: onOdometer,
              child: TextButton(
                key: Key('odometer-${vehicle.id}'),
                onPressed: onOdometer,
                child: Text(odometer == null ? 'Add' : 'Update'),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xxs),
        _Card(
          child: rows.isEmpty
              ? const _FirstPaperInvite()
              : Column(
                  children: [
                    for (var i = 0; i < rows.length; i++) ...[
                      if (i > 0) const _RowRule(),
                      PaperRow(
                        key: Key('paper-${vehicle.id}-${rows[i].kind.wire}'),
                        kind: rows[i].kind,
                        status: paperStatus(rows[i],
                            today: today, odometerKm: papers.odometerKm),
                        onTap: () => onPaper(rows[i].kind),
                      ),
                    ],
                  ],
                ),
        ),
        if (papers.missing.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xs),
          OutlinedButton.icon(
            key: Key('paper-add-${vehicle.id}'),
            onPressed: onAdd,
            icon: Icon(Icons.add_rounded, size: 18, color: c.ink),
            label: const Text('Add a document'),
          ),
        ],
      ],
    );
  }
}

/// A vehicle with no papers yet.
class _FirstPaperInvite extends StatelessWidget {
  const _FirstPaperInvite();

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
                color: c.surfaceSunken, borderRadius: AppRadius.chipR),
            child: Icon(Icons.notifications_active_outlined,
                size: 20, color: c.ink2),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              "Add your insurance date and we'll remind you before it runs out.",
              style: AppTypography.callout.copyWith(color: c.ink2),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Your papers": the rider's driving licence, set or waiting to be added.
class LicenceCard extends StatelessWidget {
  const LicenceCard({
    super.key,
    required this.licence,
    required this.today,
    required this.onTap,
  });

  final VehiclePaper? licence;
  final DateTime today;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final paper = licence;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(Icons.person_outline_rounded, size: 20, color: c.ink2),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Text('Your papers',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.bodyStrong.copyWith(color: c.ink)),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        _Card(
          child: PaperRow(
            key: const Key('paper-licence'),
            kind: PaperKind.licence,
            status: paper == null
                ? const PaperStatus(PaperTone.neutral, 'Not set',
                    "Add its expiry date and we'll remind you")
                : paperStatus(paper, today: today),
            onTap: onTap,
          ),
        ),
      ],
    );
  }
}

/// Could not load: says so, quietly, with a way to try again.
class _FailedCard extends StatelessWidget {
  const _FailedCard({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return _Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.md, AppSpacing.xxs, AppSpacing.xxs, AppSpacing.xxs),
        child: Row(
          children: [
            Icon(Icons.cloud_off_rounded, size: 20, color: c.ink3),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text("Couldn't load your papers",
                  style: AppTypography.callout.copyWith(color: c.ink2)),
            ),
            TextButton(onPressed: onRetry, child: const Text('Try again')),
          ],
        ),
      ),
    );
  }
}

/// A card of three rows that have not arrived.
class _PapersSkeleton extends StatelessWidget {
  const _PapersSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    Widget row() => const Padding(
          padding: EdgeInsets.symmetric(
              horizontal: AppSpacing.sm, vertical: AppSpacing.sm),
          child: Row(
            children: [
              SkeletonBox(width: 36, height: 36, radius: AppRadius.chip),
              SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SkeletonLine(widthFactor: 0.5),
                    SizedBox(height: AppSpacing.xs),
                    SkeletonLine(widthFactor: 0.7, height: 10),
                  ],
                ),
              ),
              SizedBox(width: AppSpacing.sm),
              SkeletonBox(width: 64, height: 22, radius: AppRadius.pill),
            ],
          ),
        );
    return Semantics(
      label: 'Loading your papers',
      child: _Card(
        child: SkeletonGroup(child: Column(children: [row(), row(), row()])),
      ),
    );
  }
}
