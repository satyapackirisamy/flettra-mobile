import 'package:flutter/material.dart';

import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../../utils/social_handles.dart';
import 'profile_links.dart';

/// The "Links" section of Edit profile: Instagram and YouTube handles.
///
/// A full link or a leading "@" is reduced to the handle as it is pasted, so
/// what the rider sees is what will be saved.
class ProfileLinkFields extends StatelessWidget {
  const ProfileLinkFields({
    super.key,
    required this.instagram,
    required this.youtube,
    this.instagramError,
    this.youtubeError,
  });

  final TextEditingController instagram;
  final TextEditingController youtube;
  final String? instagramError;
  final String? youtubeError;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text('Links',
              style: AppTypography.heading.copyWith(color: c.ink)),
        ),
        const SizedBox(height: 2),
        Text('Shown on your profile. Leave empty to hide.',
            style: AppTypography.footnote.copyWith(color: c.ink3)),
        const SizedBox(height: AppSpacing.xs),
        _HandleField(
          key: const Key('instagram-field'),
          controller: instagram,
          site: SocialSite.instagram,
          prefix: 'instagram.com/',
          label: 'Instagram username',
          error: instagramError,
          clean: cleanInstagram,
          valid: isInstagramHandle,
        ),
        const SizedBox(height: AppSpacing.sm),
        _HandleField(
          key: const Key('youtube-field'),
          controller: youtube,
          site: SocialSite.youtube,
          prefix: 'youtube.com/@',
          label: 'YouTube handle',
          error: youtubeError,
          clean: cleanYoutube,
          valid: isYoutubeHandle,
        ),
      ],
    );
  }
}

class _HandleField extends StatelessWidget {
  const _HandleField({
    super.key,
    required this.controller,
    required this.site,
    required this.prefix,
    required this.label,
    required this.error,
    required this.clean,
    required this.valid,
  });

  final TextEditingController controller;
  final SocialSite site;
  final String prefix;
  final String label;
  final String? error;
  final String Function(String) clean;
  final bool Function(String) valid;

  void _tidy(String value) {
    final handle = clean(value);
    if (handle == value || handle.isEmpty || !valid(handle)) return;
    controller.value = TextEditingValue(
      text: handle,
      selection: TextSelection.collapsed(offset: handle.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      label: label,
      textField: true,
      child: TextField(
        controller: controller,
        onChanged: _tidy,
        autocorrect: false,
        enableSuggestions: false,
        keyboardType: TextInputType.url,
        textInputAction: TextInputAction.next,
        style: AppTypography.body.copyWith(color: c.ink),
        decoration: InputDecoration(
          hintText: site == SocialSite.instagram ? 'username' : 'handle',
          hintStyle: AppTypography.body.copyWith(color: c.ink3),
          errorText: error,
          errorMaxLines: 2,
          prefixIcon: Padding(
            padding: const EdgeInsets.only(
                left: AppSpacing.sm, right: AppSpacing.xxs),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SocialGlyph(site: site, size: 18, color: c.ink2),
                const SizedBox(width: AppSpacing.xs),
                Text(prefix, style: AppTypography.body.copyWith(color: c.ink3)),
              ],
            ),
          ),
          prefixIconConstraints: const BoxConstraints(minHeight: AppTouch.min),
          filled: true,
          fillColor: c.surfaceSunken,
          border: const OutlineInputBorder(
              borderRadius: AppRadius.cardR, borderSide: BorderSide.none),
          contentPadding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md, vertical: AppSpacing.sm + 2),
        ),
      ),
    );
  }
}
