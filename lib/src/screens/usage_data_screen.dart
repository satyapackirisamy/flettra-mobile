import 'package:flutter/material.dart';

import '../services/usage_data.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/legal_links.dart';

/// Settings > Usage data: the switch, and in plain words what is counted and
/// what is never sent. The lists here are promises the code in
/// `services/usage_data.dart` keeps; change them together.
class UsageDataScreen extends StatefulWidget {
  const UsageDataScreen({super.key});

  static const String title = 'Usage data';
  static const String switchTitle = 'Share usage data';
  static const String onNote =
      'On. Thank you, this helps us fix what is confusing.';
  static const String offNote =
      'Off. Nothing about how you use Flettra is sent.';

  /// What the Settings row says under its title.
  static String rowNote(bool on) =>
      on ? 'On · helps us improve Flettra' : 'Off';

  static const List<String> counted = [
    'Which screens are opened',
    'Actions, such as creating or joining a ride',
    'Your phone model and app version',
    'Your city, worked out from your internet connection',
  ];

  static const List<String> neverSent = [
    'Your name, email or phone number',
    'Your live location or routes',
    'Messages, photos or your medical card',
    'Recordings of your screen',
  ];

  @override
  State<UsageDataScreen> createState() => _UsageDataScreenState();
}

class _UsageDataScreenState extends State<UsageDataScreen> {
  @override
  void initState() {
    super.initState();
    UsageData.instance.screen(UsageScreen.usageData);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Scaffold(
      backgroundColor: c.surfaceSunken,
      appBar: AppBar(
        backgroundColor: c.surfaceSunken,
        title: Text(UsageDataScreen.title,
            style: AppTypography.title.copyWith(color: c.ink)),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.md, AppSpacing.xs, AppSpacing.md, AppSpacing.xl),
          children: [
            ValueListenableBuilder<bool>(
              valueListenable: UsageData.instance.enabled,
              builder: (context, on, _) => Container(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md, AppSpacing.sm, AppSpacing.xs, AppSpacing.sm),
                decoration: BoxDecoration(
                  color: c.surface,
                  borderRadius: AppRadius.cardR,
                  border: Border.all(color: c.rule),
                ),
                child: MergeSemantics(
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(UsageDataScreen.switchTitle,
                                style: AppTypography.bodyStrong
                                    .copyWith(color: c.ink)),
                            const SizedBox(height: 2),
                            Text(
                                on
                                    ? UsageDataScreen.onNote
                                    : UsageDataScreen.offNote,
                                style: AppTypography.footnote
                                    .copyWith(color: c.ink2)),
                          ],
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Switch(
                        key: const Key('usage-data-switch'),
                        value: on,
                        onChanged: UsageData.instance.setEnabled,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            _List(
              heading: 'What we count',
              lines: UsageDataScreen.counted,
              icon: Icons.check_rounded,
              iconColor: c.ok,
            ),
            const SizedBox(height: AppSpacing.lg),
            _List(
              heading: 'What we never send',
              lines: UsageDataScreen.neverSent,
              icon: Icons.close_rounded,
              iconColor: c.bad,
            ),
            const SizedBox(height: AppSpacing.md),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => openLegalPage(privacyUrl),
                style: TextButton.styleFrom(
                  foregroundColor: c.brand,
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(AppTouch.min, AppTouch.min),
                ),
                child: const Text('Read the privacy policy'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _List extends StatelessWidget {
  const _List({
    required this.heading,
    required this.lines,
    required this.icon,
    required this.iconColor,
  });

  final String heading;
  final List<String> lines;
  final IconData icon;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          container: true,
          header: true,
          child: Text(heading,
              style: AppTypography.bodyStrong.copyWith(color: c.ink)),
        ),
        const SizedBox(height: AppSpacing.xs),
        for (final line in lines)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.xs),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExcludeSemantics(child: Icon(icon, size: 20, color: iconColor)),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(line,
                      style: AppTypography.callout.copyWith(color: c.ink2)),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
