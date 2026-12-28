import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/api_medical_card.dart';
import '../../services/api_service.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../avatar.dart';
import '../settle/pill_button.dart';
import '../skeleton.dart';

/// What the sheet says when a card cannot be read, whatever the reason: not
/// shared any more, outside the ride's days, or no answer.
const String medicalCardUnavailable = "This card isn't available right now.";

Future<bool> _openLink(Uri uri) async {
  // Never canLaunchUrl: that needs query entries in the platform manifests.
  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}

/// Opens a ride mate's medical card over the ride's page.
///
/// [load] and [launch] default to the server and the phone; a test passes
/// its own.
Future<void> showRiderMedicalCard(
  BuildContext context, {
  required String rideId,
  required String userId,
  required String name,
  String? profilePicture,
  Future<RiderMedicalCard> Function()? load,
  Future<bool> Function(Uri uri)? launch,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: context.c.surfaceRaised,
    builder: (_) => RiderMedicalCardSheet(
      name: name,
      profilePicture: profilePicture,
      load: load ?? () => ApiService().riderMedicalCard(rideId, userId),
      launch: launch ?? _openLink,
    ),
  );
}

class RiderMedicalCardSheet extends StatefulWidget {
  const RiderMedicalCardSheet({
    super.key,
    required this.name,
    required this.load,
    required this.launch,
    this.profilePicture,
  });

  /// The rider's name as the ride page shows it, until the card answers.
  final String name;
  final String? profilePicture;
  final Future<RiderMedicalCard> Function() load;

  /// Opens a `tel:` link; false when nothing could.
  final Future<bool> Function(Uri uri) launch;

  @override
  State<RiderMedicalCardSheet> createState() => _RiderMedicalCardSheetState();
}

class _RiderMedicalCardSheetState extends State<RiderMedicalCardSheet> {
  RiderMedicalCard? _card;
  bool _loading = true;

  /// The call could not be started: the number is shown to dial by hand.
  bool _showNumber = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final card = await widget.load();
      if (!mounted) return;
      setState(() {
        _card = card;
        _loading = false;
      });
    } catch (_) {
      // The server gives one quiet answer for every reason; so does this.
      if (!mounted) return;
      setState(() {
        _card = null;
        _loading = false;
      });
    }
  }

  Future<void> _call(String phone) async {
    final opened = await widget.launch(Uri(scheme: 'tel', path: phone));
    if (!opened && mounted) setState(() => _showNumber = true);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final card = _card;
    final name = (card != null && card.name.isNotEmpty) ? card.name : widget.name;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.md, 0, AppSpacing.md, AppSpacing.md),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Avatar(
                      size: 44, imageUrl: widget.profilePicture, name: name),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style:
                                AppTypography.title.copyWith(color: c.ink)),
                        Text('Medical card',
                            style: AppTypography.footnote
                                .copyWith(color: c.ink2)),
                      ],
                    ),
                  ),
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                        color: c.badWash, shape: BoxShape.circle),
                    child: Icon(Icons.medical_services_outlined,
                        size: 20, color: c.bad),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              if (_loading)
                const _SheetLoading()
              else if (card == null)
                Padding(
                  padding:
                      const EdgeInsets.symmetric(vertical: AppSpacing.lg),
                  child: Text(medicalCardUnavailable,
                      textAlign: TextAlign.center,
                      style: AppTypography.body.copyWith(color: c.ink2)),
                )
              else
                ..._details(c, card),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _details(FlettraColors c, RiderMedicalCard card) {
    final group = card.bloodGroup;
    final contact = card.emergencyContact;
    return [
      if (group != null)
        Semantics(
          label: 'Blood group ${bloodGroupSpoken(group)}',
          excludeSemantics: true,
          child: Container(
            padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md, vertical: AppSpacing.sm),
            decoration: BoxDecoration(
                color: c.surfaceSunken, borderRadius: AppRadius.cardR),
            child: Row(
              children: [
                Expanded(
                  child: Text('Blood group',
                      style: AppTypography.callout.copyWith(color: c.ink2)),
                ),
                Text(bloodGroupLabel(group),
                    style: AppTypography.hero.copyWith(color: c.ink)),
              ],
            ),
          ),
        ),
      for (final (label, text) in [
        ('Allergies', card.allergies),
        ('Health conditions', card.conditions),
        ('Medicines they carry', card.medicines),
      ])
        if (text != null) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(label, style: AppTypography.footnote.copyWith(color: c.ink2)),
          const SizedBox(height: 2),
          Text(text, style: AppTypography.body.copyWith(color: c.ink)),
        ],
      if (contact != null) ...[
        const SizedBox(height: AppSpacing.md),
        Text('In an emergency',
            style: AppTypography.footnote.copyWith(color: c.ink2)),
        const SizedBox(height: AppSpacing.xxs),
        PillButton(
          key: const Key('medical-call'),
          label: 'Call ${contact.name}',
          onTap: () => _call(contact.phone),
        ),
        if (_showNumber) ...[
          const SizedBox(height: AppSpacing.xxs),
          SelectableText(
            "Couldn't start the call. The number is ${contact.phone}",
            textAlign: TextAlign.center,
            style: AppTypography.callout.copyWith(color: c.ink),
          ),
        ],
      ],
    ];
  }
}

class _SheetLoading extends StatelessWidget {
  const _SheetLoading();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Loading the medical card',
      child: const SkeletonGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SkeletonBox(height: 64, radius: AppRadius.card),
            SizedBox(height: AppSpacing.sm),
            SkeletonLine(widthFactor: 0.4),
            SizedBox(height: AppSpacing.xs),
            SkeletonLine(widthFactor: 0.8),
            SizedBox(height: AppSpacing.md),
            SkeletonBox(height: AppTouch.min, radius: AppRadius.pill),
          ],
        ),
      ),
    );
  }
}
