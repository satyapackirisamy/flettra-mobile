import '../utils/ride_days.dart';
import '../utils/ride_price.dart';
import '../utils/ride_visibility.dart';
import '../widgets/price_type_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/flettra_colors.dart';
import '../theme/app_typography.dart';
import 'package:dio/dio.dart';
import 'package:intl/intl.dart';
import '../widgets/places_autocomplete_field.dart';
import '../services/api_service.dart';
import '../services/cloudinary_service.dart';
import '../services/rides_changed.dart';
import '../utils/rider_gender.dart';
import '../utils/snackbar_helper.dart';
import '../widgets/gender_question_sheet.dart';
import '../widgets/network_image_widget.dart';
import '../widgets/ride_cover.dart';
import '../widgets/ride_form_parts.dart';
import '../widgets/meeting_point_field.dart';
import '../widgets/motion.dart';
import '../widgets/route_picker.dart';
import '../utils/route_options.dart';
import 'create_ride_screen.dart' show TransportMode, GenderPreference;
import '../utils/car_ride.dart';
import '../widgets/car_party_card.dart';
import '../services/usage_data.dart';

class EditRideScreen extends StatefulWidget {
  final Map<String, dynamic> ride;

  /// Where "Which way are you going?" asks for routes. Tests pass their own.
  final RouteFetcher routeFetcher;

  const EditRideScreen({
    super.key,
    required this.ride,
    this.routeFetcher = const RouteFetcher(),
  });

  @override
  State<EditRideScreen> createState() => _EditRideScreenState();
}

class _EditRideScreenState extends State<EditRideScreen> {
  // ─── Brand colours (matches create_ride_screen) ───────────────────────────

  final _formKey   = GlobalKey<FormState>();
  final _apiService = ApiService();

  late TextEditingController _originController;
  late TextEditingController _destinationController;
  late TextEditingController _nameController;
  late TextEditingController _seatsController;
  late TextEditingController _priceController;
  late TextEditingController _descriptionController;
  late TextEditingController _rulesController;
  late TextEditingController _coverImageController;
  late TextEditingController _meetingPointController;

  /// The route the ride was saved with, shown as chosen until the towns,
  /// the stops or the mode change.
  late final RouteOption? _savedRoute = RouteOption.fromRide(widget.ride);

  /// The way chosen now, or null when the route section is hidden. Stored
  /// without a rebuild: it is only read when the ride is saved.
  late RouteChoice? _routeChoice =
      _savedRoute == null ? null : RouteChoice(_savedRoute!, _savedRoute!.via);

  /// The host changed something about the route since the screen opened, so
  /// it is sent (or cleared) on save.
  bool _routeChanged = false;

  late DateTime _selectedDate;
  late DateTime _arrivalDate;
  late TransportMode _transportMode;

  /// A car trip's own counts. They are the trip's totals, joiners included.
  late int _cars;
  late int _people;
  late int _openSeats;
  late CarJoinMode _joinMode;

  bool get _byCar => _transportMode == TransportMode.car;
  late GenderPreference _genderPreference;
  late RidePriceType _priceType;
  /// Who can see the ride, as stored. Null for a value this app does not
  /// know (a newer server's): then none is shown as chosen and none is sent.
  late final RideVisibility? _savedVisibility;
  late RideVisibility? _visibility;
  bool _isLoading   = false;
  bool _isUploading = false;

  // ─── Init ─────────────────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    UsageData.instance.screen(UsageScreen.editRide);
    final r = widget.ride;

    _originController      = TextEditingController(text: r['origin']      as String? ?? '');
    _destinationController = TextEditingController(text: r['destination'] as String? ?? '');
    _nameController        = TextEditingController(text: r['name']        as String? ?? '');
    _seatsController       = TextEditingController(text: (r['seatsAvailable'] ?? 1).toString());
    _priceController       = TextEditingController(text: (r['pricePerSeat']    ?? 0).toString());
    _descriptionController = TextEditingController(text: r['description'] as String? ?? '');
    _rulesController       = TextEditingController(text: r['rules']       as String? ?? '');
    // The stock photo old rides were saved with counts as no photo here too.
    final cover = r['coverImage'] as String? ?? '';
    _coverImageController  = TextEditingController(text: cover == oldDefaultRideCover ? '' : cover);
    _priceType             = ridePriceType(r);
    _meetingPointController = TextEditingController(text: _savedMeetingPoint);

    _selectedDate = _parseDateTime(r['departureDate'], r['departureTime']);
    _arrivalDate  = _parseDateTime(r['arrivalDate'],   r['arrivalTime'],
        fallback: _selectedDate.add(const Duration(days: 1)));

    final modeStr = r['transportMode'] as String? ?? 'car';
    _transportMode = TransportMode.values.firstWhere(
      (m) => m.value == modeStr, orElse: () => TransportMode.car);
    _cars = (carCountOf(r) ?? 1).clamp(1, carCountMax);
    // A car ride made before the app asked: the host and everyone on it.
    final onIt = 1 + ((r['passengers'] as List?)?.length ?? 0);
    _people = (peopleCountOf(r) ?? onIt).clamp(1, peopleCountMax);
    _openSeats = openSeatsOf(r).clamp(0, carSeatsMax);
    _joinMode = joinModeOf(r);

    final prefStr = r['genderPreference'] as String? ?? 'any';
    _genderPreference = GenderPreference.values.firstWhere(
      (p) => p.value == prefStr, orElse: () => GenderPreference.any);

    _savedVisibility = r['visibility'] == null
        ? RideVisibility.anyone
        : RideVisibility.tryParse(r['visibility']);
    _visibility = _savedVisibility;
  }

  DateTime _parseDateTime(dynamic dateStr, dynamic timeStr, {DateTime? fallback}) {
    final d = dateStr as String? ?? '';
    final t = timeStr as String? ?? '00:00';
    if (d.isNotEmpty) {
      try {
        final date  = DateTime.parse(d);
        final parts = t.split(':');
        final h = parts.isNotEmpty ? int.tryParse(parts[0]) ?? 0 : 0;
        final m = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
        return DateTime(date.year, date.month, date.day, h, m);
      } catch (_) {}
    }
    return fallback ?? DateTime.now().add(const Duration(hours: 1));
  }

  @override
  void dispose() {
    _originController.dispose();
    _destinationController.dispose();
    _nameController.dispose();
    _seatsController.dispose();
    _priceController.dispose();
    _descriptionController.dispose();
    _rulesController.dispose();
    _coverImageController.dispose();
    _meetingPointController.dispose();
    super.dispose();
  }

  // ─── Actions ──────────────────────────────────────────────────────────────

  Future<void> _pickAndUploadImage() async {
    setState(() => _isUploading = true);
    try {
      final url = await CloudinaryService.pickAndUpload(context);
      if (url != null && mounted) {
        setState(() => _coverImageController.text = url);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Upload failed: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  Future<void> _selectDateTime(bool isArrival) async {
    final initial = isArrival ? _arrivalDate : _selectedDate;
    // A same-day trip is back on the day it leaves, so only the time is asked.
    final date    = isArrival && _sameDay ? _selectedDate : await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (date != null && mounted) {
      final time = await showTimePicker(
        context: context,
        initialTime: TimeOfDay.fromDateTime(initial),
      );
      if (time != null && mounted) {
        setState(() {
          final dt = DateTime(date.year, date.month, date.day, time.hour, time.minute);
          if (isArrival) {
            _arrivalDate = dt;
          } else {
            _selectedDate = dt;
            if (_arrivalDate.isBefore(_selectedDate)) {
              _arrivalDate = _selectedDate.add(const Duration(hours: 4));
            }
          }
          if (_sameDay) _arrivalDate = sameDayReturn(_selectedDate, _arrivalDate);
        });
      }
    }
  }

  int get _calculatedDuration => rideDays(_selectedDate, _arrivalDate);

  /// "Same day trip?" is ticked: the ride comes back on the day it leaves.
  /// It opens ticked for a ride that already does.
  late bool _sameDay = rideDays(_selectedDate, _arrivalDate) == 1;

  void _setSameDay(bool on) {
    setState(() {
      _sameDay = on;
      if (on) {
        _arrivalDate = sameDayReturn(_selectedDate, _arrivalDate);
      } else if (rideDays(_selectedDate, _arrivalDate) == 1) {
        _arrivalDate = _arrivalDate.add(const Duration(days: 1));
      }
    });
  }

  /// Bumped to put the gender dropdown back on the choice it had.
  int _genderResets = 0;
  bool _checkingGender = false;

  /// Women only and Men only are only for a host they fit: a host who was
  /// never asked is asked first, and a pick that does not fit leaves the
  /// choice as it was and says why. The server still has the last word when
  /// the ride is saved (it also refuses once riders or requests exist).
  Future<void> _pickGender(GenderPreference pref) async {
    if (pref == _genderPreference) return;
    final only = rideOnlyFor(pref.value);
    if (only != null) {
      if (_checkingGender) {
        setState(() => _genderResets++);
        return;
      }
      _checkingGender = true;
      final ({bool allowed, String? message}) answer;
      try {
        answer = await askHostMayPick(context, only);
      } finally {
        _checkingGender = false;
      }
      if (!mounted) return;
      if (!answer.allowed) {
        // The dropdown already shows the pick: put it back.
        setState(() => _genderResets++);
        final message = answer.message;
        if (message != null) showError(context, message);
        return;
      }
    }
    setState(() => _genderPreference = pref);
  }

  /// The bar's Save: saves, then closes at once.
  Future<void> _updateRide() async {
    if (await _saveRide() && mounted) Navigator.pop(context, true);
  }

  /// The save went through; "Apply Changes" is showing its tick before the
  /// screen closes.
  bool _saved = false;

  /// Saves the ride. True when it went through; the caller closes the screen.
  Future<bool> _saveRide() async {
    if (!_formKey.currentState!.validate()) return false;
    final seats = _byCar
        ? (_joinMode.takesSeats ? _openSeats : 0)
        : int.tryParse(_seatsController.text.trim());
    final price = double.tryParse(_priceController.text.trim());
    if (seats == null || price == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter valid numbers for seats and price')));
      return false;
    }
    setState(() => _isLoading = true);
    try {
      await _apiService.client.patch('/rides/${widget.ride['id']}', data: {
        if (_nameController.text.trim().isNotEmpty) 'name': _nameController.text.trim(),
        'origin':          _originController.text.trim(),
        'destination':     _destinationController.text.trim(),
        'departureDate':   DateFormat('yyyy-MM-dd').format(_selectedDate),
        'departureTime':   DateFormat('HH:mm').format(_selectedDate),
        'arrivalDate':     DateFormat('yyyy-MM-dd').format(_arrivalDate),
        'arrivalTime':     DateFormat('HH:mm').format(_arrivalDate),
        'seatsAvailable':  seats,
        'pricePerSeat':    price,
        'priceType':       _priceType.apiValue,
        if (_descriptionController.text.trim().isNotEmpty) 'description': _descriptionController.text.trim(),
        if (_rulesController.text.trim().isNotEmpty)       'rules':       _rulesController.text.trim(),
        'transportMode':   _transportMode.value,
        if (_byCar) ...{
          'carCount':    _cars,
          'peopleCount': _people,
          'joinMode':    _joinMode.apiValue,
        },
        'genderPreference': _genderPreference.value,
        // Sent only when the host changed it, so a save never moves a ride
        // to another audience by accident.
        if (_visibility != null && _visibility != _savedVisibility)
          'visibility':    _visibility!.apiValue,
        'duration':        _calculatedDuration,
        if (_coverImageController.text.trim().isNotEmpty) 'coverImage': _coverImageController.text.trim(),
        ..._meetingPointFields,
        ..._routeFields,
      });
      notifyRidesChanged();
      if (mounted) setState(() => _saved = true);
      return true;
    } on DioException catch (e) {
      if (mounted) {
        final data = e.response?.data;
        String msg;
        if (data is Map) {
          final m = data['message'];
          msg = m is List ? m.join(', ') : m?.toString() ?? e.message ?? 'Unknown error';
        } else {
          msg = e.message ?? 'Unknown error';
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error ${e.response?.statusCode ?? ''}: $msg')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Unexpected error: $e')));
      }
    }
    if (mounted) setState(() => _isLoading = false);
    return false;
  }

  /// The meeting point as typed; null clears one the ride had.
  /// The meeting point the ride was saved with; anything not text is none.
  String get _savedMeetingPoint {
    final saved = widget.ride['meetingPoint'];
    return saved is String ? saved.trim() : '';
  }

  /// Nothing when it was left as it was; otherwise the new text, or null
  /// when an existing one was cleared.
  Map<String, dynamic> get _meetingPointFields {
    final text = _meetingPointController.text.trim();
    if (text == _savedMeetingPoint) return const {};
    return {'meetingPoint': text.isEmpty ? null : text};
  }

  /// Nothing unless the route was touched. Then the new choice, or
  /// `routeVia: null` so a route for the old towns is not left behind.
  Map<String, dynamic> get _routeFields {
    // Only what the host did counts: a fetch or a default never does.
    if (!_routeChanged) return const {};
    final choice = _routeChoice;
    if (choice != null) return choice.toRideFields();
    // Clear a saved route the new towns no longer fit. A ride that had none
    // sends nothing, so an older server never sees the field.
    return _savedRoute != null ? {'routeVia': null} : const {};
  }

  Future<void> _deleteRide() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('Delete Ride?', style: AppTypography.dmSans(fontWeight: FontWeight.w700, color: context.c.ink)),
        content: Text('This is permanent and cannot be undone. All passenger bookings will be cancelled.',
            style: AppTypography.dmSans(fontSize: 13, color: context.c.ink2)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('Cancel', style: AppTypography.dmSans(fontWeight: FontWeight.w700, color: context.c.ink3)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: Text('Delete', style: AppTypography.dmSans(fontWeight: FontWeight.w800, color: Colors.red)),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      setState(() => _isLoading = true);
      try {
        await _apiService.deleteRide(widget.ride['id'] as String);
        notifyRideGone(widget.ride['id'] as String);
        if (mounted) {
          Navigator.of(context).popUntil((r) => r.isFirst);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Ride deleted')));
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Failed: $e')));
        }
      } finally {
        if (mounted) setState(() => _isLoading = false);
      }
    }
  }

  // ─── Build ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.c.surfaceSunken,
      appBar: AppBar(
        backgroundColor: context.c.surface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        leading: Pressable(
          onTap: () => Navigator.pop(context),
          child: Container(
            margin: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: context.c.surfaceSunken, borderRadius: BorderRadius.circular(10)),
            child: Icon(Icons.arrow_back_ios_new_rounded, size: 16, color: context.c.ink),
          ),
        ),
        title: Text('Edit Ride',
            style: AppTypography.dmSans(fontWeight: FontWeight.w700, fontSize: 18, color: context.c.ink, letterSpacing: -0.5)),
        actions: [
          // Delete button
          Pressable(
            onTap: _deleteRide,
            child: Container(
              margin: const EdgeInsets.only(right: 8, top: 10, bottom: 10),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: Colors.red.withOpacity(0.08),
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Center(child: Icon(Icons.delete_outline_rounded, color: Colors.redAccent, size: 20)),
            ),
          ),
          // Save button
          Pressable(
            onTap: _isLoading ? null : _updateRide,
            child: Container(
              margin: const EdgeInsets.only(right: 16, top: 10, bottom: 10),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                color: context.c.brand,
                borderRadius: const BorderRadius.all(Radius.circular(20)),
              ),
              child: Center(
                child: _isLoading
                    ? SizedBox(width: 16, height: 16,
                        child: CircularProgressIndicator(color: context.c.surfaceRaised, strokeWidth: 2))
                    : Text('Save',
                        style: AppTypography.dmSans(fontSize: 13, fontWeight: FontWeight.w800, color: context.c.onBrand)),
              ),
            ),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [

              // ── Cover Photo ──────────────────────────────────────────────
              _sectionTitle('Cover Photo', Icons.photo_camera_rounded),
              const SizedBox(height: 12),
              _buildImageUploader(),
              const SizedBox(height: 24),

              // ── Route ────────────────────────────────────────────────────
              _sectionTitle('Route', Icons.route_rounded),
              const SizedBox(height: 12),
              _buildField(
                controller: _nameController,
                label: 'Ride Name (optional)',
                hint: 'e.g. Spiti Winter Ride',
                icon: Icons.drive_file_rename_outline_rounded,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: _buildLocationAutocomplete(label: 'From', icon: Icons.my_location, controller: _originController)),
                  const SizedBox(width: 12),
                  Expanded(child: _buildLocationAutocomplete(label: 'To', icon: Icons.location_on, controller: _destinationController)),
                ],
              ),
              // Takes no room unless the ride has a route or the server has
              // routes for the towns.
              RoutePicker(
                originController: _originController,
                destinationController: _destinationController,
                transportMode: _transportMode.value,
                fetcher: widget.routeFetcher,
                initialRoute: _savedRoute,
                // A ride with no route opens with none chosen: the host
                // opts in by picking one.
                selectFirstByDefault: _savedRoute != null,
                onChanged: (choice) => _routeChoice = choice,
                onHostChange: () => _routeChanged = true,
              ),
              const SizedBox(height: 24),

              // ── Timeline ─────────────────────────────────────────────────
              _sectionTitle('Timeline', Icons.schedule_rounded),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: _buildDateCard('DEPARTURE', _selectedDate, context.c.brand, false)),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Column(children: [
                      Container(width: 1, height: 16, color: context.c.ink3),
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(color: context.c.brand.withOpacity(0.1), shape: BoxShape.circle),
                        child: Icon(Icons.arrow_forward_rounded, size: 12, color: context.c.brand),
                      ),
                      Container(width: 1, height: 16, color: context.c.ink3),
                    ]),
                  ),
                  Expanded(child: _buildDateCard('ARRIVAL', _arrivalDate, context.c.brand, true)),
                ],
              ),
              SameDayCheck(value: _sameDay, onChanged: _setSameDay),
              const SizedBox(height: 4),
              _buildField(
                controller: _meetingPointController,
                label: 'Meeting point',
                hint: 'Maduravoyal toll plaza',
                icon: Icons.place_outlined,
                inputFormatters: [
                  LengthLimitingTextInputFormatter(MeetingPointField.maxLength),
                ],
              ),
              const SizedBox(height: 12),
              Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  decoration: BoxDecoration(color: context.c.brand.withOpacity(0.08), borderRadius: BorderRadius.circular(20)),
                  child: Text('$_calculatedDuration day${_calculatedDuration != 1 ? 's' : ''} total',
                      style: AppTypography.dmSans(fontSize: 11, fontWeight: FontWeight.w700, color: context.c.brand)),
                ),
              ),
              const SizedBox(height: 24),

              // ── Logistics ─────────────────────────────────────────────────
              _sectionTitle('Logistics', Icons.tune_rounded),
              const SizedBox(height: 12),
              if (_byCar) ...[
                CarPartyCard(
                  totals: true,
                  cars: _cars,
                  people: _people,
                  seats: _openSeats,
                  joinMode: _joinMode,
                  onCars: (v) => setState(() => _cars = v),
                  onPeople: (v) => setState(() => _people = v),
                  onSeats: (v) => setState(() => _openSeats = v),
                  onJoinMode: (v) => setState(() => _joinMode = v),
                ),
                const SizedBox(height: 12),
              ],
              Row(
                children: [
                  if (!_byCar) ...[
                    Expanded(flex: 2, child: _buildField(controller: _seatsController, label: 'Seats', icon: Icons.event_seat, keyboard: TextInputType.number, validator: null)),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    flex: 3,
                    child: _buildField(
                      controller: _priceController,
                      label: 'Per person',
                      icon: Icons.currency_rupee,
                      keyboard: TextInputType.number,
                      validator: null,
                      suffix: PriceTypeMenu(
                        value: _priceType,
                        onChanged: (type) => setState(() => _priceType = type),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '${_priceType.label} per person. ${_priceType.organiserHint}',
                style: AppTypography.footnote.copyWith(color: context.c.ink3),
              ),
              const SizedBox(height: 12),

              // Who can see the ride: Anyone, My circle or Just me.
              Text('Visible to', style: AppTypography.dmSans(fontSize: 10, color: context.c.ink3, fontWeight: FontWeight.w700, letterSpacing: 0.5)),
              const SizedBox(height: 6),
              SegmentedChoice<RideVisibility?>(
                key: const ValueKey('edit-visibility'),
                value: _visibility,
                onChanged: (v) => setState(() => _visibility = v),
                options: [
                  for (final v in RideVisibility.values)
                    SegmentOption(value: v, label: v.label),
                ],
              ),
              if (_visibility != null) ...[
                const SizedBox(height: 6),
                Text(
                  _visibility!.explanation,
                  style: AppTypography.footnote.copyWith(color: context.c.ink3),
                ),
              ],
              const SizedBox(height: 12),

              // Transport mode
              _buildDropdown<TransportMode>(
                value: _transportMode,
                label: 'Transport Mode',
                icon: Icons.directions_car_rounded,
                items: TransportMode.values.map((m) =>
                  DropdownMenuItem(value: m, child: Text('${m.emoji} ${m.label}'))).toList(),
                onChanged: (v) => setState(() => _transportMode = v!),
              ),
              const SizedBox(height: 12),

              // Gender preference
              _buildDropdown<GenderPreference>(
                // Rebuilt from the saved choice when a pick is not taken.
                key: ValueKey('gender-preference-$_genderResets'),
                value: _genderPreference,
                label: 'Gender Preference',
                icon: Icons.people_alt_rounded,
                items: GenderPreference.values.map((p) =>
                  DropdownMenuItem(value: p, child: Text(p.label))).toList(),
                onChanged: (v) => _pickGender(v!),
              ),
              if (rideOnlyFor(_genderPreference.value) case final only?) ...[
                const SizedBox(height: 8),
                FormNote(
                  key: const ValueKey('restricted-ride-note'),
                  text: restrictedRideNote(only),
                ),
              ],
              const SizedBox(height: 24),

              // ── Details ──────────────────────────────────────────────────
              _sectionTitle('Details', Icons.notes_rounded),
              const SizedBox(height: 12),
              _buildField(
                controller: _descriptionController,
                label: 'Journey Description',
                maxLines: 4,
                validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
              ),
              const SizedBox(height: 12),
              _buildField(
                controller: _rulesController,
                label: 'Rules & Guidelines (optional)',
                maxLines: 2,
              ),
              const SizedBox(height: 32),

              // ── Submit ───────────────────────────────────────────────────
              AnswerButton(
                label: 'Apply Changes',
                doneLabel: 'Saved',
                icon: Icons.check_circle_rounded,
                iconSize: 18,
                height: 58,
                borderRadius: BorderRadius.circular(20),
                textStyle: AppTypography.dmSans(fontSize: 16, fontWeight: FontWeight.w700),
                // Off while the bar's Save or Delete runs.
                onPressed: _isLoading && !_saved ? null : _saveRide,
                onDone: () {
                  if (mounted) Navigator.pop(context, true);
                },
              ),
              const SizedBox(height: 40),
            ],
          ),
        ),
      ),
    );
  }

  // ─── Image uploader ───────────────────────────────────────────────────────

  Widget _buildImageUploader() {
    final hasImage = _coverImageController.text.trim().isNotEmpty;
    return Pressable(
      scale: 0.985,
      onTap: _isUploading ? null : _pickAndUploadImage,
      child: Container(
        height: 200,
        decoration: BoxDecoration(
          color: context.c.surfaceSunken,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: hasImage ? Colors.transparent : context.c.rule),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Background: image or placeholder
              if (hasImage)
                SafeNetworkImage(url: _coverImageController.text, fit: BoxFit.cover)
              else
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: context.c.brand.withOpacity(0.08),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(Icons.add_photo_alternate_rounded, size: 36, color: context.c.brand),
                    ),
                    const SizedBox(height: 12),
                    Text('Tap to upload cover photo',
                        style: AppTypography.dmSans(fontWeight: FontWeight.w700, color: context.c.ink2, fontSize: 14)),
                    const SizedBox(height: 4),
                    Text('Gallery or camera',
                        style: AppTypography.dmSans(fontSize: 12, color: context.c.ink3)),
                  ],
                ),

              // Upload progress overlay
              if (_isUploading)
                Container(
                  color: Colors.black45,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      CircularProgressIndicator(color: context.c.surfaceRaised, strokeWidth: 2.5),
                      const SizedBox(height: 12),
                      Text('Uploading…', style: AppTypography.dmSans(color: Colors.white, fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),

              // "Change photo" pill — shown when an image is already set
              if (hasImage && !_isUploading)
                Positioned(
                  bottom: 12, right: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.photo_camera_rounded, color: Colors.white, size: 14),
                      const SizedBox(width: 5),
                      Text('Change Photo', style: AppTypography.dmSans(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white)),
                    ]),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  // ─── Timeline date card ───────────────────────────────────────────────────

  Widget _buildDateCard(String label, DateTime dt, Color color, bool isArrival) {
    return Pressable(
      onTap: () => _selectDateTime(isArrival),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: color.withOpacity(0.06),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: color.withOpacity(0.2)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(isArrival ? Icons.flight_land_rounded : Icons.flight_takeoff_rounded, size: 13, color: color),
              const SizedBox(width: 5),
              Text(label, style: AppTypography.dmSans(fontSize: 9, color: color, fontWeight: FontWeight.w800, letterSpacing: 0.5)),
            ]),
            const SizedBox(height: 6),
            Text(DateFormat('MMM dd').format(dt), style: AppTypography.dmSans(fontSize: 15, fontWeight: FontWeight.w700, color: context.c.ink)),
            Text(DateFormat('HH:mm').format(dt), style: AppTypography.dmSans(fontSize: 12, color: context.c.ink2, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }

  // ─── Helpers ──────────────────────────────────────────────────────────────

  Widget _sectionTitle(String title, IconData icon) {
    return Row(children: [
      Container(
        padding: const EdgeInsets.all(7),
        decoration: BoxDecoration(color: context.c.brand.withOpacity(0.1), borderRadius: BorderRadius.circular(10)),
        child: Icon(icon, size: 15, color: context.c.brand),
      ),
      const SizedBox(width: 10),
      Text(title, style: AppTypography.dmSans(fontSize: 16, fontWeight: FontWeight.w700, color: context.c.ink, letterSpacing: -0.3)),
    ]);
  }

  Widget _buildField({
    required TextEditingController controller,
    required String label,
    String? hint,
    IconData? icon,
    int maxLines = 1,
    TextInputType? keyboard,
    String? Function(String?)? validator,
    Widget? suffix,
    List<TextInputFormatter>? inputFormatters,
  }) {
    return TextFormField(
      controller: controller,
      inputFormatters: inputFormatters,
      maxLines: maxLines,
      keyboardType: keyboard,
      validator: validator,
      style: AppTypography.dmSans(fontWeight: FontWeight.w500, fontSize: 14, color: context.c.ink),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: icon != null ? Icon(icon) : null,
        suffixIcon: suffix == null
            ? null
            : Padding(padding: const EdgeInsets.only(right: 8), child: suffix),
        suffixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
        alignLabelWithHint: maxLines > 1,
        fillColor: context.c.surfaceSunken,
        filled: true,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
      ),
    );
  }

  Widget _buildDropdown<T>({
    Key? key,
    required T value,
    required String label,
    required IconData icon,
    required List<DropdownMenuItem<T>> items,
    required void Function(T?) onChanged,
  }) {
    return DropdownButtonFormField<T>(
      key: key,
      value: value,
      // The open list needs to stand off the page; in Nightshift the page
      // and the raised surface are the same colour.
      dropdownColor: Theme.of(context).brightness == Brightness.dark ? context.c.strong : context.c.surfaceRaised,
      style: AppTypography.dmSans(fontWeight: FontWeight.w500, fontSize: 14, color: context.c.ink),
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon),
        fillColor: context.c.surfaceSunken,
        filled: true,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
      ),
      items: items,
      onChanged: onChanged,
    );
  }

  Widget _buildLocationAutocomplete({
    required String label,
    required IconData icon,
    required TextEditingController controller,
  }) {
    return PlacesAutocompleteField(
      controller: controller,
      hint: label,
      icon: icon,
      textStyle: AppTypography.dmSans(fontWeight: FontWeight.w500, fontSize: 14, color: context.c.ink),
      decorationBuilder: (hint, ico) => InputDecoration(
        labelText: hint,
        prefixIcon: Icon(ico),
        fillColor: context.c.surfaceSunken,
        filled: true,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
      ),
      validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
      dropdownMaxWidth: (MediaQuery.of(context).size.width - 64) / 2,
    );
  }
}
