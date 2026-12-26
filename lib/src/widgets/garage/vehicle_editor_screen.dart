import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';
import '../../theme/flettra_colors.dart';
import '../../utils/api_errors.dart';
import '../../utils/snackbar_helper.dart';
import '../../utils/vehicle.dart';
import '../motion.dart';
import '../network_image_widget.dart';
import 'garage_source.dart';
import 'vehicle_card.dart';

/// Adds a vehicle, or edits one when [vehicle] is given. Opened with
/// `slideUpRoute`; pops `true` when something was saved or removed.
class VehicleEditorScreen extends StatefulWidget {
  const VehicleEditorScreen({
    super.key,
    required this.source,
    this.vehicle,
    this.isFirst = false,
  });

  final GarageSource source;
  final Vehicle? vehicle;

  /// The rider has no vehicles yet, so this one will be the main one.
  final bool isFirst;

  @override
  State<VehicleEditorScreen> createState() => _VehicleEditorScreenState();
}

class _VehicleEditorScreenState extends State<VehicleEditorScreen> {
  final _form = GlobalKey<FormState>();
  late VehicleType _type = widget.vehicle?.type ?? VehicleType.bike;
  late final _make = TextEditingController(text: widget.vehicle?.make ?? '');
  late final _model = TextEditingController(text: widget.vehicle?.model ?? '');
  late final _nickname =
      TextEditingController(text: widget.vehicle?.nickname ?? '');
  late final _year =
      TextEditingController(text: widget.vehicle?.year?.toString() ?? '');
  late final _engine =
      TextEditingController(text: widget.vehicle?.engine ?? '');
  late String? _photoUrl = widget.vehicle?.photoUrl;
  late bool _isMain = _mainLocked;
  bool _uploading = false;
  bool _saving = false;
  bool _submitted = false;

  bool get _editing => widget.vehicle != null;

  /// The first vehicle is always the main one, and so is the current main
  /// one until another is chosen: the server keeps exactly one.
  bool get _mainLocked => widget.isFirst || (widget.vehicle?.isMain ?? false);

  @override
  void dispose() {
    for (final c in [_make, _model, _nickname, _year, _engine]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    if (_uploading) return;
    setState(() => _uploading = true);
    try {
      final url = await widget.source.pickPhoto(context);
      if (!mounted) return;
      if (url != null && url.isNotEmpty) setState(() => _photoUrl = url);
    } catch (_) {
      if (mounted) showError(context, "Couldn't upload the photo. Try again.");
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  /// The save went through: "Save vehicle" shows its tick, then the screen
  /// closes.
  bool _saved = false;

  Future<bool> _save() async {
    if (_saving || _uploading) return false;
    setState(() => _submitted = true);
    if (!(_form.currentState?.validate() ?? false)) return false;
    final vehicle = widget.vehicle;
    final body = vehiclePayload(
      type: _type,
      make: _make.text,
      model: _model.text,
      nickname: _nickname.text,
      year: _year.text,
      engine: _engine.text,
      photoUrl: _photoUrl,
      // Only a change to main needs saying; the current main stays main.
      isMain: _isMain && !(vehicle?.isMain ?? false),
      update: vehicle != null,
    );
    setState(() => _saving = true);
    try {
      if (vehicle == null) {
        await widget.source.add!(body);
      } else {
        await widget.source.update!(vehicle.id, body);
      }
      if (mounted) setState(() => _saved = true);
      return true;
    } catch (e) {
      if (!mounted) return false;
      setState(() => _saving = false);
      showError(context,
          serverMessage(e, fallback: "Couldn't save the vehicle. Try again."));
      return false;
    }
  }

  Future<void> _remove() async {
    final vehicle = widget.vehicle;
    if (vehicle == null || _saving) return;
    final sure = await showDialog<bool>(
      context: context,
      builder: (dialog) {
        final c = dialog.c;
        return AlertDialog(
          title: const Text('Remove this vehicle?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: Text('Cancel',
                  style: AppTypography.bodyStrong.copyWith(color: c.ink2)),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text('Remove',
                  style: AppTypography.bodyStrong.copyWith(color: c.bad)),
            ),
          ],
        );
      },
    );
    if (sure != true || !mounted) return;
    setState(() => _saving = true);
    try {
      await widget.source.remove!(vehicle.id);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showError(
          context,
          serverMessage(e,
              fallback: "Couldn't remove the vehicle. Try again."));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Scaffold(
      backgroundColor: c.surface,
      appBar: AppBar(
        backgroundColor: c.surface,
        leading: IconButton(
          tooltip: 'Close',
          icon: Icon(Icons.close_rounded, color: c.ink),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(_editing ? 'Edit vehicle' : 'Add a vehicle',
            style: AppTypography.title.copyWith(color: c.ink)),
      ),
      body: SafeArea(
        top: false,
        child: Form(
          key: _form,
          autovalidateMode: _submitted
              ? AutovalidateMode.onUserInteraction
              : AutovalidateMode.disabled,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.md, AppSpacing.xs, AppSpacing.md, AppSpacing.xl),
            children: [
              _TypeSegments(
                value: _type,
                onChanged: (t) => setState(() => _type = t),
              ),
              const SizedBox(height: AppSpacing.md),
              _PhotoRow(
                url: _photoUrl,
                uploading: _uploading,
                type: _type,
                onPick: _pickPhoto,
                onRemove: () => setState(() => _photoUrl = null),
              ),
              const SizedBox(height: AppSpacing.md),
              _field(_make, 'Make',
                  key: 'vehicle-make',
                  max: VehicleLimits.make,
                  validator: checkVehicleMake,
                  hint: 'e.g. Royal Enfield'),
              const SizedBox(height: AppSpacing.sm),
              _field(_model, 'Model',
                  key: 'vehicle-model',
                  max: VehicleLimits.model,
                  validator: checkVehicleModel,
                  hint: 'e.g. Himalayan 450'),
              const SizedBox(height: AppSpacing.sm),
              _field(_nickname, 'Name you call it (optional)',
                  key: 'vehicle-nickname', max: VehicleLimits.nickname),
              const SizedBox(height: AppSpacing.sm),
              _field(_year, 'Year (optional)',
                  key: 'vehicle-year',
                  max: 4,
                  numeric: true,
                  validator: (v) => checkVehicleYear(v)),
              const SizedBox(height: AppSpacing.sm),
              _field(_engine, 'Engine (optional)',
                  key: 'vehicle-engine',
                  max: VehicleLimits.engine,
                  hint: 'e.g. 452 cc'),
              const SizedBox(height: AppSpacing.sm),
              SwitchListTile(
                key: const Key('vehicle-main'),
                contentPadding: EdgeInsets.zero,
                value: _isMain,
                onChanged:
                    _mainLocked ? null : (v) => setState(() => _isMain = v),
                title: Text('My main ride',
                    style: AppTypography.bodyStrong.copyWith(color: c.ink)),
                subtitle: Text('Shown next to your name on rides',
                    style: AppTypography.footnote.copyWith(color: c.ink2)),
              ),
              const SizedBox(height: AppSpacing.md),
              AnswerButton(
                label: 'Save vehicle',
                doneLabel: 'Saved',
                // Removing runs on _saving too; the save's own run is busy
                // in the button.
                onPressed: (_saving && !_saved) || _uploading ? null : _save,
                onDone: () {
                  if (mounted) Navigator.pop(context, true);
                },
              ),
              if (_editing) ...[
                const SizedBox(height: AppSpacing.xs),
                TextButton(
                  onPressed: _saving ? null : _remove,
                  child: Text('Remove vehicle',
                      style: AppTypography.bodyStrong.copyWith(color: c.bad)),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    required String key,
    required int max,
    String? hint,
    bool numeric = false,
    String? Function(String)? validator,
  }) {
    final c = context.c;
    return TextFormField(
      key: Key(key),
      controller: controller,
      keyboardType: numeric ? TextInputType.number : TextInputType.text,
      textCapitalization:
          numeric ? TextCapitalization.none : TextCapitalization.words,
      textInputAction: TextInputAction.next,
      inputFormatters: [
        if (numeric) FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(max),
      ],
      validator: validator == null ? null : (v) => validator(v ?? ''),
      style: AppTypography.body.copyWith(color: c.ink),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: AppTypography.body.copyWith(color: c.ink3),
        floatingLabelStyle: AppTypography.footnote.copyWith(color: c.ink2),
        hintText: hint,
        hintStyle: AppTypography.body.copyWith(color: c.ink3),
        errorMaxLines: 2,
        filled: true,
        fillColor: c.surfaceSunken,
        border: const OutlineInputBorder(
            borderRadius: AppRadius.cardR, borderSide: BorderSide.none),
        contentPadding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md, vertical: AppSpacing.sm),
      ),
    );
  }
}

/// Bike · Car: a recessed track with the chosen one as an ink pill.
class _TypeSegments extends StatelessWidget {
  const _TypeSegments({required this.value, required this.onChanged});

  final VehicleType value;
  final ValueChanged<VehicleType> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.xxs),
      decoration:
          BoxDecoration(color: c.surfaceSunken, borderRadius: AppRadius.pillR),
      child: Row(
        children: [
          for (final type in VehicleType.values)
            Expanded(
              child: Semantics(
                button: true,
                selected: type == value,
                inMutuallyExclusiveGroup: true,
                label: type.label,
                excludeSemantics: true,
                onTap: () => onChanged(type),
                child: Pressable(
                  onTap: () => onChanged(type),
                  haptic: false,
                  scale: 0.98,
                  child: AnimatedContainer(
                    duration: AppDuration.base,
                    curve: Curves.easeOut,
                    constraints: const BoxConstraints(
                        minHeight: AppTouch.min - AppSpacing.xs),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: type == value ? c.solid : c.surfaceSunken,
                      borderRadius: AppRadius.pillR,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(vehicleIcon(type),
                            size: 18, color: type == value ? c.onSolid : c.ink2),
                        const SizedBox(width: AppSpacing.xs),
                        Flexible(
                          child: Text(type.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.bodyStrong.copyWith(
                                  color: type == value ? c.onSolid : c.ink2)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// "Add a photo" as a dashed tile, or the photo with Change and Remove.
class _PhotoRow extends StatelessWidget {
  const _PhotoRow({
    required this.url,
    required this.uploading,
    required this.type,
    required this.onPick,
    required this.onRemove,
  });

  final String? url;
  final bool uploading;
  final VehicleType type;
  final VoidCallback onPick;
  final VoidCallback onRemove;

  static const double _w = 72;
  static const double _h = 56;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final photo = url;

    if (uploading) {
      return Row(
        children: [
          Container(
            width: _w,
            height: _h,
            decoration: BoxDecoration(
                color: c.surfaceSunken, borderRadius: AppRadius.chipR),
            alignment: Alignment.center,
            child: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2, color: c.brand),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Text('Uploading…',
              style: AppTypography.callout.copyWith(color: c.ink2)),
        ],
      );
    }

    if (photo == null) {
      return Semantics(
        button: true,
        label: 'Add a photo, optional',
        excludeSemantics: true,
        onTap: onPick,
        child: Pressable(
          onTap: onPick,
          child: Row(
            children: [
              CustomPaint(
                painter: _DashedBorder(color: c.ink3),
                child: SizedBox(
                  width: _w,
                  height: _h,
                  child: Icon(Icons.photo_camera_outlined,
                      size: 22, color: c.ink2),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Add a photo',
                        style: AppTypography.bodyStrong.copyWith(color: c.ink)),
                    Text('Optional',
                        style: AppTypography.footnote.copyWith(color: c.ink3)),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Row(
      children: [
        ClipRRect(
          borderRadius: AppRadius.chipR,
          child: SafeNetworkImage(
            url: photo,
            width: _w,
            height: _h,
            errorWidget: Container(
              width: _w,
              height: _h,
              color: c.brandWash,
              alignment: Alignment.center,
              child: Icon(vehicleIcon(type), color: c.brand),
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.xs),
        TextButton(onPressed: onPick, child: const Text('Change')),
        TextButton(
          onPressed: onRemove,
          child: Text('Remove',
              style: AppTypography.bodyStrong.copyWith(color: c.ink2)),
        ),
      ],
    );
  }
}

class _DashedBorder extends CustomPainter {
  _DashedBorder({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius((Offset.zero & size).deflate(0.6),
          const Radius.circular(AppRadius.chip)));
    const dash = 5.0;
    const gap = 4.0;
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        canvas.drawPath(metric.extractPath(d, d + dash), paint);
        d += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) => old.color != color;
}
