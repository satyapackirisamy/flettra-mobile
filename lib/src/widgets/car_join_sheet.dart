import 'package:flutter/material.dart';

import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/api_errors.dart';
import '../utils/car_ride.dart';
import 'motion.dart';
import 'ride_form_parts.dart';
import 'settle/pill_button.dart';

/// What a person asking to join a car trip tells the host.
class CarJoinRequest {
  const CarJoinRequest({
    required this.partySize,
    required this.bringsCar,
    this.carSeats = 0,
    this.pickupPlace,
  });

  /// Everyone coming with them, themselves included.
  final int partySize;

  /// They come in their own car; otherwise they need seats.
  final bool bringsCar;

  /// Free seats in their car for others on the trip.
  final int carSeats;

  /// Where they would like to be picked up, when they need seats.
  final String? pickupPlace;

  Map<String, dynamic> toJson() => {
        'partySize': partySize,
        'bringsCar': bringsCar,
        if (bringsCar) 'carSeats': carSeats,
        if (!bringsCar && pickupPlace != null) 'pickupPlace': pickupPlace,
      };
}

/// Asks who is coming and how, and sends the request with [onSend].
///
/// The filled button runs [onSend] itself and the sheet closes only once the
/// request went through; a refusal stays on the sheet in the server's words.
/// True when the request was sent.
Future<bool> showCarJoinSheet(
  BuildContext context, {
  required Map ride,
  required Future<void> Function(CarJoinRequest request) onSend,
}) async {
  final sent = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => CarJoinSheet(ride: ride, onSend: onSend),
  );
  return sent == true;
}

class CarJoinSheet extends StatefulWidget {
  const CarJoinSheet({super.key, required this.ride, required this.onSend});

  final Map ride;
  final Future<void> Function(CarJoinRequest request) onSend;

  @override
  State<CarJoinSheet> createState() => _CarJoinSheetState();
}

class _CarJoinSheetState extends State<CarJoinSheet> {
  final _pickup = TextEditingController();
  late final CarJoinMode _mode = joinModeOf(widget.ride);
  late final int _open = openSeatsOf(widget.ride);

  int _party = 1;
  int _carSeats = 0;
  late bool _bringsCar = _mustBringCar;
  bool _busy = false;
  String? _failed;

  /// No seat to take: the trip wants cars only, or its seats are gone.
  bool get _mustBringCar => !_mode.takesSeats || (_open <= 0 && _mode.takesCars);

  /// Both ways are open, so the joiner chooses.
  bool get _canChoose => _mode == CarJoinMode.either && _open > 0;

  bool get _tooMany => !_bringsCar && _party > _open;

  @override
  void dispose() {
    _pickup.dispose();
    super.dispose();
  }

  String get _seatsLine {
    if (_bringsCar) {
      return 'Your request goes to the host. You drive your own car.';
    }
    final open = _open == 1 ? '1 seat is open' : '$_open seats are open';
    if (_tooMany) {
      return '$open. Ask for fewer people${_mode.takesCars ? ', or bring your car' : ''}.';
    }
    return '$open. Your request goes to the host.';
  }

  Future<void> _send() async {
    if (_busy || _tooMany) return;
    setState(() {
      _busy = true;
      _failed = null;
    });
    final place = _pickup.text.trim();
    try {
      await widget.onSend(CarJoinRequest(
        partySize: _party,
        bringsCar: _bringsCar,
        carSeats: _bringsCar && _mode == CarJoinMode.either ? _carSeats : 0,
        pickupPlace: place.isEmpty ? null : place,
      ));
      Haptic.success();
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      Haptic.warning();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _failed =
            serverMessage(e, fallback: "Couldn't send the request. Try again.");
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final failed = _failed;
    return Padding(
      padding:
          EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.xl, 0, AppSpacing.xl, AppSpacing.md),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text('Ask to join',
                    style: AppTypography.title.copyWith(color: c.ink)),
              ),
              const SizedBox(height: AppSpacing.xs),
              CountStepperRow(
                key: const ValueKey('join-party'),
                label: 'How many of you?',
                hint: 'Count everyone, children too',
                value: _party,
                max: partySizeMax,
                onChanged: (v) => setState(() => _party = v),
                fewerLabel: 'One person fewer',
                moreLabel: 'One more person',
              ),
              const FormRule(),
              const SizedBox(height: AppSpacing.sm),
              Text('How are you coming?',
                  style: AppTypography.callout
                      .copyWith(color: c.ink, fontWeight: FontWeight.w600)),
              const SizedBox(height: AppSpacing.xs),
              if (_canChoose)
                SegmentedChoice<bool>(
                  key: const ValueKey('join-how'),
                  value: _bringsCar,
                  onChanged: (v) => setState(() => _bringsCar = v),
                  options: const [
                    SegmentOption(
                      value: false,
                      label: 'We need seats',
                      icon: Icons.event_seat_rounded,
                    ),
                    SegmentOption(
                      value: true,
                      label: 'Bringing our car',
                      icon: Icons.directions_car_rounded,
                    ),
                  ],
                )
              else
                Text(
                  _bringsCar
                      ? (_mode.takesSeats
                          ? 'In your own car. The seats on this trip are taken.'
                          : 'In your own car. This trip is for people bringing one.')
                      : 'In a seat on this trip.',
                  key: const ValueKey('join-how-fixed'),
                  style: AppTypography.body.copyWith(color: c.ink2),
                ),
              const SizedBox(height: AppSpacing.sm),
              const FormRule(),
              if (_bringsCar && _mode == CarJoinMode.either)
                CountStepperRow(
                  key: const ValueKey('join-car-seats'),
                  label: 'Free seats in your car',
                  hint: 'For others on this trip',
                  value: _carSeats,
                  min: 0,
                  max: joinerCarSeatsMax,
                  onChanged: (v) => setState(() => _carSeats = v),
                  fewerLabel: 'One seat fewer',
                  moreLabel: 'One more seat',
                )
              else if (!_bringsCar) ...[
                const SizedBox(height: AppSpacing.sm),
                Text('Pick us up at',
                    style: AppTypography.callout
                        .copyWith(color: c.ink, fontWeight: FontWeight.w600)),
                const SizedBox(height: AppSpacing.xs),
                TextField(
                  key: const ValueKey('join-pickup'),
                  controller: _pickup,
                  maxLength: 120,
                  // A place name: the keyboard must not "correct" it.
                  autocorrect: false,
                  enableSuggestions: false,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.done,
                  style: AppTypography.body.copyWith(color: c.ink),
                  decoration: InputDecoration(
                    counterText: '',
                    isDense: true,
                    hintText: 'A place on the way. You can leave this empty.',
                    hintStyle: AppTypography.body.copyWith(color: c.ink3),
                    prefixIcon:
                        Icon(Icons.place_outlined, size: 20, color: c.ink2),
                    filled: true,
                    fillColor: c.surfaceSunken,
                    border: const OutlineInputBorder(
                      borderRadius: AppRadius.cardR,
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.sm),
              Semantics(
                liveRegion: true,
                child: Text(
                  failed ?? _seatsLine,
                  key: const ValueKey('join-line'),
                  style: AppTypography.callout
                      .copyWith(color: failed != null || _tooMany ? c.bad : c.ink2),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              _SendButton(
                busy: _busy,
                onTap: _tooMany ? null : _send,
              ),
              const SizedBox(height: AppSpacing.xs),
              PillButton(
                label: 'Not now',
                style: PillStyle.outline,
                onTap: _busy ? null : () => Navigator.of(context).pop(false),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The lime "Send request".
class _SendButton extends StatelessWidget {
  const _SendButton({required this.busy, required this.onTap});

  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final enabled = onTap != null && !busy;
    return Semantics(
      button: true,
      enabled: enabled,
      label: 'Send request',
      excludeSemantics: true,
      onTap: enabled ? onTap : null,
      child: Pressable(
        onTap: enabled ? onTap : null,
        scale: 0.98,
        borderRadius: AppRadius.pillR,
        child: Container(
          key: const ValueKey('join-send'),
          constraints: const BoxConstraints(minHeight: AppTouch.min),
          padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg, vertical: AppSpacing.xs),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: onTap == null ? c.surfaceSunken : c.highlight,
            borderRadius: AppRadius.pillR,
          ),
          child: busy
              ? SizedBox.square(
                  dimension: AppSpacing.md,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: c.onHighlight),
                )
              : Text('Send request',
                  textAlign: TextAlign.center,
                  style: AppTypography.bodyStrong.copyWith(
                    color: onTap == null ? c.ink3 : c.onHighlight,
                    fontWeight: FontWeight.w700,
                  )),
        ),
      ),
    );
  }
}
