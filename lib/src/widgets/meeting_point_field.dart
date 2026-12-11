import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';

/// Where riders meet before they leave: one optional line, up to 120
/// characters. The ride page shows it as "Meet at … 5:00 AM".
class MeetingPointField extends StatelessWidget {
  const MeetingPointField({super.key, required this.controller});

  static const int maxLength = 120;

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AppTouch.min),
      child: TextFormField(
        controller: controller,
        maxLines: 1,
        textInputAction: TextInputAction.done,
        textCapitalization: TextCapitalization.words,
        inputFormatters: [LengthLimitingTextInputFormatter(maxLength)],
        style: AppTypography.body.copyWith(color: c.ink),
        decoration: InputDecoration(
          labelText: 'Meeting point',
          labelStyle: AppTypography.body.copyWith(color: c.ink3),
          floatingLabelStyle: AppTypography.heading
              .copyWith(color: c.ink3, fontWeight: FontWeight.w500),
          hintText: 'Maduravoyal toll plaza',
          hintStyle: AppTypography.body.copyWith(color: c.ink3),
          prefixIcon: Icon(Icons.place_outlined, size: 20, color: c.brand),
          prefixIconConstraints:
              const BoxConstraints(minWidth: 44, minHeight: AppTouch.min),
          filled: false,
          isDense: true,
          contentPadding: const EdgeInsets.fromLTRB(
              0, AppSpacing.xs, AppSpacing.sm, AppSpacing.xs),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
        ),
      ),
    );
  }
}
