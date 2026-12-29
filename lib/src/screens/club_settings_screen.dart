import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../services/api_clubs.dart';
import '../services/api_service.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/api_errors.dart';
import '../utils/club.dart';
import '../utils/snackbar_helper.dart';
import '../widgets/avatar.dart';
import '../widgets/confirm_action_sheet.dart';
import '../widgets/motion.dart';
import '../widgets/post_card.dart' show RoleBadge;

/// How the settings page was left, for the club's page underneath.
enum ClubSettingsResult {
  /// Something may have changed: read the club again.
  changed,

  /// The club is gone: leave its page too.
  deleted,
}

/// A club's settings, for its owner and admins.
///
/// Every change is saved as it is made. Admins change the club's details
/// and who can post; adding and removing admins, handing the club over and
/// deleting it are the owner's alone, and are only shown to the owner.
class ClubSettingsScreen extends StatefulWidget {
  const ClubSettingsScreen({super.key, required this.club, required this.myId});

  final Club club;
  final String? myId;

  static const Key privateKey = ValueKey('club-private');
  static const Key approveKey = ValueKey('club-approve');
  static const Key whoCanPostKey = ValueKey('club-who-can-post');
  static const Key adminsKey = ValueKey('club-admins');
  static const Key handOverKey = ValueKey('club-hand-over');
  static const Key deleteKey = ValueKey('club-delete');
  static const Key nameKey = ValueKey('club-name');
  static const Key descriptionKey = ValueKey('club-description');

  @override
  State<ClubSettingsScreen> createState() => _ClubSettingsScreenState();
}

class _ClubSettingsScreenState extends State<ClubSettingsScreen> {
  final ApiService _api = ApiService();
  late Club _club = widget.club;
  bool _changed = false;
  bool _photoBusy = false;

  void _leave([ClubSettingsResult? result]) {
    Navigator.pop(context, result ?? (_changed ? ClubSettingsResult.changed : null));
  }

  /// Saves [changes] and shows the club as the server now has it. The page
  /// shows [optimistic] meanwhile, and goes back to what it had if the save
  /// fails.
  Future<bool> _save(Map<String, dynamic> changes, {Club? optimistic}) async {
    final before = _club;
    if (optimistic != null) setState(() => _club = optimistic);
    try {
      final res = await _api.updateClub(_club.id, changes);
      if (!mounted) return true;
      setState(() {
        _changed = true;
        if (res.data is Map) _club = Club.fromMap(res.data as Map, myId: widget.myId);
      });
      return true;
    } catch (e) {
      if (!mounted) return false;
      setState(() => _club = before);
      showError(context, serverMessage(e, fallback: "Couldn't save that. Try again."));
      return false;
    }
  }

  Club _with({bool? isPrivate, bool? approveRequests, ClubPosting? posting}) => Club(
        id: _club.id,
        name: _club.name,
        description: _club.description,
        photoUrl: _club.photoUrl,
        isPrivate: isPrivate ?? _club.isPrivate,
        approveRequests: approveRequests ?? _club.approveRequests,
        posting: posting ?? _club.posting,
        ownerId: _club.ownerId,
        members: _club.members,
        pending: _club.pending,
        memberCount: _club.memberCount,
        myRole: _club.myRole,
        canPost: _club.canPost,
      );

  // ─── Photo, name, description ──────────────────────────────────────────────

  Future<void> _changePhoto() async {
    if (_photoBusy) return;
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1200);
    if (picked == null || !mounted) return;
    setState(() => _photoBusy = true);
    try {
      final url = await _api.uploadImage(picked);
      await _save({'photoUrl': url});
    } catch (_) {
      if (mounted) showError(context, "Couldn't upload the photo. Try again.");
    } finally {
      if (mounted) setState(() => _photoBusy = false);
    }
  }

  Future<void> _editText({
    required String title,
    required String initial,
    required int maxLength,
    required int lines,
    required bool allowEmpty,
    required String field,
  }) async {
    final text = await showDialog<String>(
      context: context,
      builder: (_) => _TextDialog(
        title: title,
        initial: initial,
        maxLength: maxLength,
        lines: lines,
        allowEmpty: allowEmpty,
      ),
    );
    if (text == null || text == initial || !mounted) return;
    await _save({field: text});
  }

  // ─── Who can post ─────────────────────────────────────────────────────────

  Future<void> _pickPosting() async {
    final picked = await showModalBottomSheet<ClubPosting>(
      context: context,
      backgroundColor: context.c.surfaceRaised,
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.sheetR),
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md, 0, AppSpacing.md, AppSpacing.xs),
              child: Text('Who can post',
                  style: AppTypography.heading.copyWith(color: sheet.c.ink)),
            ),
            for (final choice in ClubPosting.values)
              ListTile(
                title: Text(choice.label,
                    style: AppTypography.body.copyWith(color: sheet.c.ink)),
                subtitle: Text(
                  choice == ClubPosting.members
                      ? 'Everyone in the club can write a post.'
                      : 'Only the owner and admins write posts. Members still comment.',
                  style: AppTypography.footnote.copyWith(color: sheet.c.ink2),
                ),
                trailing: choice == _club.posting
                    ? Icon(Icons.check_rounded, color: sheet.c.ink)
                    : null,
                onTap: () => Navigator.pop(sheet, choice),
              ),
            const SizedBox(height: AppSpacing.xs),
          ],
        ),
      ),
    );
    if (picked == null || picked == _club.posting || !mounted) return;
    await _save({'whoCanPost': picked.wire}, optimistic: _with(posting: picked));
  }

  // ─── Admins ───────────────────────────────────────────────────────────────

  Future<void> _setAdmin(ClubMember member, bool admin) async {
    try {
      final res = admin
          ? await _api.makeClubAdmin(_club.id, member.id)
          : await _api.removeClubAdmin(_club.id, member.id);
      if (!mounted) return;
      Haptic.success();
      setState(() {
        _changed = true;
        if (res.data is Map) _club = Club.fromMap(res.data as Map, myId: widget.myId);
      });
    } catch (e) {
      if (mounted) {
        showError(context, serverMessage(e, fallback: "Couldn't change that. Try again."));
      }
    }
  }

  Future<void> _openAdmins() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.c.surfaceRaised,
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.sheetR),
      showDragHandle: true,
      builder: (_) => StatefulBuilder(
        builder: (sheet, setSheet) {
          final c = sheet.c;
          final owner = _club.memberById(_club.ownerId);
          final admins = _club.admins;
          final others =
              _club.members.where((m) => m.role == ClubRole.member).toList();

          Future<void> change(ClubMember member, bool admin) async {
            await _setAdmin(member, admin);
            if (sheet.mounted) setSheet(() {});
          }

          Widget row(ClubMember m, {Widget? trailing}) => Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
                child: Row(
                  children: [
                    Avatar(imageUrl: m.picture, name: m.name, size: 36),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(m.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.body.copyWith(color: c.ink)),
                    ),
                    if (trailing != null) trailing,
                  ],
                ),
              );

          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(sheet).height * 0.75),
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md, 0, AppSpacing.md, AppSpacing.md),
                children: [
                  Text('Admins', style: AppTypography.heading.copyWith(color: c.ink)),
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    'Admins approve riders who ask to join, add and remove members, '
                    'change these settings, and pin and remove posts.',
                    style: AppTypography.footnote.copyWith(color: c.ink2),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  if (owner != null) row(owner, trailing: const RoleBadge(label: 'Owner')),
                  for (final m in admins)
                    row(
                      m,
                      trailing: _club.isOwner
                          ? TextButton(
                              onPressed: () => change(m, false),
                              style: TextButton.styleFrom(foregroundColor: c.bad),
                              child: const Text('Remove'),
                            )
                          : const RoleBadge(label: 'Admin'),
                    ),
                  if (admins.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                      child: Text('No other admins yet.',
                          style: AppTypography.callout.copyWith(color: c.ink2)),
                    ),
                  if (_club.isOwner && others.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.md),
                    Text('Make a member an admin',
                        style: AppTypography.footnote.copyWith(color: c.ink2)),
                    for (final m in others)
                      row(
                        m,
                        trailing: TextButton(
                          onPressed: () => change(m, true),
                          style: TextButton.styleFrom(foregroundColor: c.ink),
                          child: const Text('Make admin'),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  // ─── Owner only ───────────────────────────────────────────────────────────

  Future<void> _handOver() async {
    final others = _club.members.where((m) => m.id != _club.ownerId).toList();
    if (others.isEmpty) {
      showError(context, 'Add a member first. A club is handed over to someone in it.');
      return;
    }
    final picked = await showModalBottomSheet<ClubMember>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.c.surfaceRaised,
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.sheetR),
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: ConstrainedBox(
          constraints:
              BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * 0.7),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.only(bottom: AppSpacing.md),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md, 0, AppSpacing.md, AppSpacing.xs),
                child: Text('Hand over to',
                    style: AppTypography.heading.copyWith(color: sheet.c.ink)),
              ),
              for (final m in others)
                ListTile(
                  leading: Avatar(imageUrl: m.picture, name: m.name, size: 36),
                  title: Text(m.name,
                      style: AppTypography.body.copyWith(color: sheet.c.ink)),
                  trailing: m.role.badge == null ? null : RoleBadge(label: m.role.badge!),
                  onTap: () => Navigator.pop(sheet, m),
                ),
            ],
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;

    final done = await showConfirmActionSheet(
      context,
      title: 'Hand ${_club.name} over to ${picked.name}?',
      lines: [
        '${picked.name} becomes the owner and can add admins, hand the club on or delete it.',
        'You stay in the club as an admin.',
      ],
      confirmLabel: 'Hand over',
      cancelLabel: 'Keep the club',
      failure: "Couldn't hand the club over. Try again.",
      onConfirm: () => _api.handOverClub(_club.id, picked.id),
    );
    if (!done || !mounted) return;
    showSuccess(context, '${picked.name} now owns ${_club.name}');
    // No longer the owner: the page underneath reads the club again.
    _leave(ClubSettingsResult.changed);
  }

  Future<void> _delete() async {
    final n = _club.memberCount;
    final done = await showConfirmActionSheet(
      context,
      title: 'Delete ${_club.name}?',
      lines: [
        'The club is deleted for ${n == 1 ? 'you' : 'all $n members'}: its posts, comments and chat go with it.',
        'Rides planned for the club stay, as rides of their own.',
        "This can't be undone.",
      ],
      confirmLabel: 'Delete club',
      cancelLabel: 'Keep the club',
      failure: "Couldn't delete the club. Try again.",
      onConfirm: () => _api.deleteClub(_club.id),
    );
    if (!done || !mounted) return;
    _leave(ClubSettingsResult.deleted);
  }

  // ─── Build ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final club = _club;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        backgroundColor: c.surface,
        appBar: AppBar(
          backgroundColor: c.surface,
          elevation: 0,
          scrolledUnderElevation: 0,
          leading: IconButton(
            tooltip: 'Back',
            onPressed: _leave,
            icon: Icon(Icons.arrow_back_ios_new_rounded, size: 20, color: c.ink),
          ),
          title: Text('Club settings',
              style: AppTypography.title.copyWith(color: c.ink)),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.md, AppSpacing.xs, AppSpacing.md, AppSpacing.xxl),
          children: [
            Row(
              children: [
                Semantics(
                  button: true,
                  label: 'Change photo',
                  excludeSemantics: true,
                  child: Pressable(
                    onTap: _changePhoto,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Avatar(imageUrl: club.photoUrl, name: club.name, size: 56),
                        if (_photoBusy)
                          const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        button: true,
                        label: '${club.name}. Change the name',
                        excludeSemantics: true,
                        child: InkWell(
                          key: ClubSettingsScreen.nameKey,
                          onTap: () => _editText(
                            title: 'Club name',
                            initial: club.name,
                            maxLength: 80,
                            lines: 1,
                            allowEmpty: false,
                            field: 'name',
                          ),
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(club.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTypography.bodyStrong.copyWith(color: c.ink)),
                              ),
                              const SizedBox(width: AppSpacing.xxs),
                              Icon(Icons.edit_outlined, size: 16, color: c.ink3),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      GestureDetector(
                        onTap: _changePhoto,
                        child: Text('Change photo',
                            style: AppTypography.footnote.copyWith(color: c.ink2)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Text('Description', style: AppTypography.footnote.copyWith(color: c.ink2)),
            const SizedBox(height: AppSpacing.xxs),
            Semantics(
              button: true,
              label: 'Description. ${club.description.isEmpty ? 'None yet' : club.description}',
              excludeSemantics: true,
              child: Pressable(
                key: ClubSettingsScreen.descriptionKey,
                scale: 0.99,
                onTap: () => _editText(
                  title: 'Description',
                  initial: club.description,
                  maxLength: 500,
                  lines: 4,
                  allowEmpty: true,
                  field: 'description',
                ),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  decoration: BoxDecoration(
                    color: c.surfaceRaised,
                    borderRadius: AppRadius.cardR,
                    border: Border.all(color: c.rule),
                  ),
                  child: Text(
                    club.description.isEmpty
                        ? 'Say what the club is about.'
                        : club.description,
                    style: AppTypography.body.copyWith(
                        color: club.description.isEmpty ? c.ink3 : c.ink),
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            _SwitchRow(
              switchKey: ClubSettingsScreen.privateKey,
              title: 'Private club',
              subtitle: 'Only members see posts and rides',
              value: club.isPrivate,
              onChanged: (v) =>
                  _save({'isPrivate': v}, optimistic: _with(isPrivate: v)),
            ),
            _SwitchRow(
              switchKey: ClubSettingsScreen.approveKey,
              title: 'Approve riders who ask to join',
              // A private club always asks, whatever the switch was left at.
              subtitle: club.isPrivate ? 'A private club always asks' : null,
              value: club.isPrivate || club.approveRequests,
              onChanged: club.isPrivate
                  ? null
                  : (v) => _save({'approveRequests': v},
                      optimistic: _with(approveRequests: v)),
            ),
            _LinkRow(
              rowKey: ClubSettingsScreen.whoCanPostKey,
              title: 'Who can post',
              subtitle: club.posting.label,
              onTap: _pickPosting,
            ),
            _LinkRow(
              rowKey: ClubSettingsScreen.adminsKey,
              title: 'Admins',
              subtitle: clubAdminNames(club),
              onTap: _openAdmins,
            ),
            if (club.isOwner) ...[
              const SizedBox(height: AppSpacing.md),
              Text('Owner only', style: AppTypography.footnote.copyWith(color: c.ink2)),
              _LinkRow(
                rowKey: ClubSettingsScreen.handOverKey,
                title: 'Hand over the club',
                onTap: _handOver,
              ),
              Semantics(
                button: true,
                child: InkWell(
                  key: ClubSettingsScreen.deleteKey,
                  onTap: _delete,
                  child: Container(
                    constraints: const BoxConstraints(minHeight: AppTouch.min),
                    alignment: Alignment.centerLeft,
                    child: Text('Delete club',
                        style: AppTypography.body.copyWith(color: c.bad)),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.switchKey,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
  });

  final Key switchKey;
  final String title;
  final String? subtitle;
  final bool value;

  /// Null draws the switch locked where it is.
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return MergeSemantics(
      child: Container(
        constraints: const BoxConstraints(minHeight: AppTouch.min + 8),
        decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: c.ruleSoft))),
        child: Row(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: AppTypography.body.copyWith(color: c.ink)),
                    if (subtitle != null)
                      Text(subtitle!,
                          style: AppTypography.footnote.copyWith(color: c.ink2)),
                  ],
                ),
              ),
            ),
            Switch(
              key: switchKey,
              value: value,
              onChanged: onChanged,
              activeColor: c.onBrand,
              activeTrackColor: c.brand,
            ),
          ],
        ),
      ),
    );
  }
}

class _LinkRow extends StatelessWidget {
  const _LinkRow({
    required this.rowKey,
    required this.title,
    required this.onTap,
    this.subtitle,
  });

  final Key rowKey;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      child: InkWell(
        key: rowKey,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: AppTouch.min + 8),
          decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: c.ruleSoft))),
          child: Row(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: AppTypography.body.copyWith(color: c.ink)),
                      if (subtitle != null)
                        Text(subtitle!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.footnote.copyWith(color: c.ink2)),
                    ],
                  ),
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: c.ink3),
            ],
          ),
        ),
      ),
    );
  }
}

/// One text box in a dialog, for the club's name and its description.
class _TextDialog extends StatefulWidget {
  const _TextDialog({
    required this.title,
    required this.initial,
    required this.maxLength,
    required this.lines,
    required this.allowEmpty,
  });

  final String title;
  final String initial;
  final int maxLength;
  final int lines;
  final bool allowEmpty;

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late final TextEditingController _text = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final value = _text.text.trim();
    final ok = widget.allowEmpty || value.isNotEmpty;
    return AlertDialog(
      backgroundColor: c.surfaceRaised,
      title: Text(widget.title, style: AppTypography.heading.copyWith(color: c.ink)),
      content: TextField(
        controller: _text,
        autofocus: true,
        maxLength: widget.maxLength,
        minLines: widget.lines,
        maxLines: widget.lines == 1 ? 1 : 8,
        textCapitalization: TextCapitalization.sentences,
        onChanged: (_) => setState(() {}),
        style: AppTypography.body.copyWith(color: c.ink),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          style: TextButton.styleFrom(foregroundColor: c.ink2),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: ok ? () => Navigator.pop(context, value) : null,
          style: TextButton.styleFrom(foregroundColor: c.ink),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
