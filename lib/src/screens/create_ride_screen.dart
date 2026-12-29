import 'dart:async';

import '../utils/car_ride.dart';
import '../utils/ride_days.dart';
import '../utils/ride_price.dart';
import '../utils/ride_visibility.dart';
import '../widgets/price_type_menu.dart';
import 'package:dio/dio.dart';
import '../theme/flettra_colors.dart';
import '../theme/app_typography.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../services/api_service.dart';
import '../services/cloudinary_service.dart';
import '../utils/snackbar_helper.dart';
import '../widgets/network_image_widget.dart';
import '../widgets/places_autocomplete_field.dart';
import '../widgets/motion.dart';
import '../theme/app_spacing.dart';
import '../utils/ride_plan.dart';
import '../utils/rider_gender.dart';
import '../widgets/gender_question_sheet.dart';
import '../widgets/car_party_card.dart';
import '../widgets/plan_ride_box.dart';
import '../widgets/ride_cover.dart';
import '../widgets/ride_form_parts.dart';
import '../widgets/meeting_point_field.dart';
import '../widgets/route_picker.dart';
import '../services/usage_data.dart';

// Values mirror backend ride.enums.ts
enum TransportMode {
  car('car', '🚗', 'Car'),
  bike('bike', '🏍️', 'Bike');

  final String value;
  final String emoji;
  final String label;
  const TransportMode(this.value, this.emoji, this.label);
}

enum GenderPreference {
  any('any', 'Any'),
  maleOnly('male_only', 'Men only'),
  femaleOnly('female_only', 'Women only');

  final String value;
  final String label;
  const GenderPreference(this.value, this.label);
}

class CreateRideScreen extends StatefulWidget {
  final List<dynamic>? selectedMembers;
  final String? initialDestination;
  final String? initialImage;

  /// Set when the ride is planned from a club's page: it is saved against
  /// the club and listed on its Rides tab. Only the club's members may.
  final String? clubId;

  /// The club's name, for the line that says the ride is for the club.
  final String? clubName;

  /// Where "Plan it for me" asks for plans. Tests pass their own.
  final PlannerApi plannerApi;

  /// Where "Which way are you going?" asks for routes. Tests pass their own.
  final RouteFetcher routeFetcher;

  const CreateRideScreen({
    super.key,
    this.selectedMembers,
    this.initialDestination,
    this.initialImage,
    this.clubId,
    this.clubName,
    this.plannerApi = const PlannerApi(),
    this.routeFetcher = const RouteFetcher(),
  });

  @override
  State<CreateRideScreen> createState() => _CreateRideScreenState();
}

class _CreateRideScreenState extends State<CreateRideScreen> {
  final _formKey = GlobalKey<FormState>();
  final _apiService = ApiService();

  final _originController = TextEditingController();
  final _destinationController = TextEditingController();
  final _nameController = TextEditingController();
  final _priceController = TextEditingController(text: '0');
  final _descriptionController = TextEditingController();
  final _rulesController = TextEditingController();
  final _coverImageController = TextEditingController();
  final _meetingPointController = TextEditingController();

  /// The way the host picked, or null when the route section is hidden.
  /// Stored without a rebuild: it is only read when the ride is published.
  RouteChoice? _routeChoice;

  DateTime _selectedDate = DateTime.now().add(const Duration(hours: 1));
  DateTime _arrivalDate = DateTime.now().add(const Duration(days: 1, hours: 1));
  TransportMode _transportMode = TransportMode.bike;
  RidePriceType _priceType = RidePriceType.budget;
  GenderPreference _genderPreference = GenderPreference.any;
  RideVisibility _visibility = RideVisibility.anyone;

  /// Seats on offer. The stepper keeps it between these two.
  static const int _minSeats = 1;
  static const int _maxSeats = 20;
  int _seats = 3;

  /// A car trip counts cars and people as well as open seats.
  int _cars = 1;
  int _people = 1;
  CarJoinMode _joinMode = CarJoinMode.seat;

  bool get _byCar => _transportMode == TransportMode.car;

  /// The host and the riders picked up front: there are at least this many.
  int get _minPeople =>
      (1 + (_onlyFor == null ? _currentSelectedMembers.length : 0))
          .clamp(1, peopleCountMax);

  int get _peopleComing => _people < _minPeople ? _minPeople : _people;

  bool _isUploading = false;
  late List<dynamic> _currentSelectedMembers;

  /// Who the ride is only for, when the host picked Women only or Men only.
  RiderGender? get _onlyFor => rideOnlyFor(_genderPreference.value);

  /// The riders the form was opened with, set aside while the ride is
  /// women-only or men-only: the server refuses riders added up front to
  /// such a ride, so they ask to join themselves. They come back if the host
  /// goes back to "Any".
  List<dynamic> _membersSetAside = [];

  /// Why the last pick of Women only or Men only was not taken, shown under
  /// the control until the next pick.
  String? _genderRefusal;

  /// A pick is being checked: one at a time.
  bool _checkingGender = false;

  /// The plan the rider chose with "Use this plan", kept so it can be saved
  /// as the ride's itinerary once the ride exists.
  RidePlan? _plan;

  final Map<String, String> _themes = {
    'Mountain': 'https://images.unsplash.com/photo-1464822759023-fed622ff2c3b?q=80&w=800&auto=format&fit=crop',
    'Beach': 'https://images.unsplash.com/photo-1507525428034-b723cf961d3e?q=80&w=800&auto=format&fit=crop',
    'City': 'https://images.unsplash.com/photo-1449824913935-59a10b8d2000?q=80&w=800&auto=format&fit=crop',
    // The same photograph the form used to save for every ride nobody chose
    // a cover for. The marker on the end tells a ride that picked it on
    // purpose from those, which now show the placeholder.
    'Road Trip': 'https://images.unsplash.com/photo-1469854523086-cc02fe5d8800?q=80&w=800&auto=format&fit=crop&chosen=1',
    'Countryside': 'https://images.unsplash.com/photo-1544735716-392fe2489ffa?q=80&w=800&auto=format&fit=crop',
  };

  @override
  void initState() {
    super.initState();
    UsageData.instance.screen(UsageScreen.createRide);
    // No cover until the rider picks one. A ride without one is drawn with
    // the placeholder, never with a stock photograph of somewhere else.
    _coverImageController.text = widget.initialImage ?? '';
    _destinationController.text = widget.initialDestination ?? '';
    _currentSelectedMembers = widget.selectedMembers != null ? List.from(widget.selectedMembers!) : [];
    if (_currentSelectedMembers.isNotEmpty) {
      _seats = (4 - _currentSelectedMembers.length).clamp(1, 4);
      _descriptionController.text = _groupRideLine(_currentSelectedMembers);
    }
  }

  @override
  void dispose() {
    _originController.dispose();
    _destinationController.dispose();
    _nameController.dispose();
    _priceController.dispose();
    _descriptionController.dispose();
    _rulesController.dispose();
    _coverImageController.dispose();
    _meetingPointController.dispose();
    super.dispose();
  }

  Future<void> _selectDateTime(BuildContext context, bool isArrival) async {
    final initial = isArrival ? _arrivalDate : _selectedDate;
    final first = isArrival ? _selectedDate : DateTime.now();

    // A same-day trip is back on the day it leaves, so only the time is asked.
    final date = isArrival && _sameDay
        ? _selectedDate
        : await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: DateTime.now().add(const Duration(days: 365)),
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(colorScheme: _pickerColorScheme(context)),
        child: child!,
      ),
    );
    if (date != null && mounted) {
      final time = await showTimePicker(
        context: context,
        initialTime: TimeOfDay.fromDateTime(initial),
        builder: (context, child) => Theme(
          data: Theme.of(context).copyWith(colorScheme: _pickerColorScheme(context)),
          child: child!,
        ),
      );
      if (time != null) {
        setState(() {
          if (isArrival) {
            _arrivalDate = DateTime(date.year, date.month, date.day, time.hour, time.minute);
          } else {
            _selectedDate = DateTime(date.year, date.month, date.day, time.hour, time.minute);
            if (_arrivalDate.isBefore(_selectedDate)) {
               _arrivalDate = _selectedDate.add(const Duration(hours: 4));
            }
          }
          // A same-day trip comes back on the day it leaves, whichever of
          // the two was just changed.
          if (_sameDay) _arrivalDate = sameDayReturn(_selectedDate, _arrivalDate);
        });
      }
    }
  }

  /// Colour scheme for the date/time picker dialogs.
  ///
  /// This used to hard-code a light [ColorScheme] with `onSurface:
  /// context.c.ink` — fine in light mode, but in the app's dark theme
  /// `ink` is near-white, so it rendered near-white text on the
  /// hard-coded white surface. Build the scheme from the app's own
  /// tokens for whichever brightness is active so text always contrasts
  /// with its surface.
  ColorScheme _pickerColorScheme(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final base = isDark ? ColorScheme.dark() : ColorScheme.light();
    return base.copyWith(
      primary: context.c.brand,
      onPrimary: context.c.onBrand,
      surface: context.c.surfaceRaised,
      onSurface: context.c.ink,
    );
  }

  int get _calculatedDuration => rideDays(_selectedDate, _arrivalDate);

  /// "Same-day trip" is ticked: the ride comes back on the day it leaves.
  bool _sameDay = false;

  void _setSameDay(bool on) {
    setState(() {
      _sameDay = on;
      if (on) {
        _arrivalDate = sameDayReturn(_selectedDate, _arrivalDate);
      } else if (rideDays(_selectedDate, _arrivalDate) == 1) {
        // Unticking means it is not a day trip after all: back the next day.
        _arrivalDate = _arrivalDate.add(const Duration(days: 1));
      }
    });
  }

  /// The days the ride is published with: the plan's own count while the plan
  /// still describes this ride, otherwise what the two dates work out to.
  int get _days => _planStillFits ? _plan!.days : _calculatedDuration;

  /// Fills the form from the plan the rider took with "Use this plan": the
  /// plan as it was on "Your plan" at that moment, their own edits and any
  /// rewrites included. Everything it fills stays editable.
  void _usePlan(RidePlan plan) {
    final now = DateTime.now();
    final day = plan.startDate;
    // Rides leave early: 6 am on the day named, or tomorrow when none was.
    var start = day != null
        ? DateTime(day.year, day.month, day.day, 6)
        : DateTime(now.year, now.month, now.day + 1, 6);
    if (!start.isAfter(now)) start = now.add(const Duration(hours: 1));
    final lastDay = start.add(Duration(days: plan.days - 1));

    setState(() {
      _plan = plan;
      _nameController.text = plan.title;
      _originController.text = plan.origin;
      _destinationController.text = plan.destination;
      _transportMode = plan.bike ? TransportMode.bike : TransportMode.car;
      if (_currentSelectedMembers.isEmpty) {
        _seats = plan.seatsToOffer.clamp(_minSeats, _maxSeats);
      }
      if (plan.perHeadInr > 0) {
        _priceController.text = '${plan.perHeadInr}';
        _priceType = RidePriceType.budget;
      }
      // A short description only. The days go to the ride's itinerary when
      // it is published, and the packing and safety notes to its rules.
      _descriptionController.text = plan.about;
      if (plan.tips.isNotEmpty) _rulesController.text = plan.asRules;
      _selectedDate = start;
      _sameDay = plan.days == 1;
      _arrivalDate = DateTime(lastDay.year, lastDay.month, lastDay.day, 20);
    });
    showSuccess(context, 'Plan added. Check the dates, then publish.');
  }

  /// The plan still describes this ride if the rider kept its two towns.
  bool get _planStillFits {
    final plan = _plan;
    return plan != null &&
        _originController.text.trim() == plan.origin &&
        _destinationController.text.trim() == plan.destination;
  }

  Future<void> _pickAndUploadImage() async {
    setState(() => _isUploading = true);
    try {
      final url = await CloudinaryService.pickAndUpload(context);
      if (url != null && mounted) {
        setState(() => _coverImageController.text = url);
      }
    } catch (e) {
      if (mounted) showError(context, 'Upload failed: $e');
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  /// True once the ride is created: the publish button then shows its tick
  /// and closes the form (its onDone).
  Future<bool> _submitRide() async {
    if (!_formKey.currentState!.validate()) return false;

    // The description lives in a sheet now, so a missing one cannot be marked
    // on the form. The sheet opens with the message instead.
    if (_descriptionController.text.trim().isEmpty) {
      unawaited(_openNotesSheet(askForDescription: true));
      return false;
    }

    // The server refuses other riders on a ride just for you; say so here.
    if (_visibility == RideVisibility.solo &&
        _currentSelectedMembers.isNotEmpty) {
      showError(context,
          'A ride just for you cannot have other riders. Remove them or pick Buddies and clubs.');
      return false;
    }

    // A car trip may open no seats at all; a bike ride offers at least one.
    final seats = _byCar
        ? (_joinMode.takesSeats ? _seats : 0)
        : (_seats < _minSeats ? _minSeats : _seats);
    final price = double.tryParse(_priceController.text.trim()) ?? 0.0;

    try {
      // Send separated departureDate (YYYY-MM-DD) and departureTime (HH:mm)
      final created = await _apiService.client.post('/rides', data: {
        if (_nameController.text.trim().isNotEmpty) 'name': _nameController.text.trim(),
        'origin': _originController.text.trim(),
        'destination': _destinationController.text.trim(),
        'departureDate': DateFormat('yyyy-MM-dd').format(_selectedDate),
        'departureTime': DateFormat('HH:mm').format(_selectedDate),
        'arrivalDate': DateFormat('yyyy-MM-dd').format(_arrivalDate),
        'arrivalTime': DateFormat('HH:mm').format(_arrivalDate),
        'seatsAvailable': seats,
        'pricePerSeat': price,
        'priceType': _priceType.apiValue,
        if (_descriptionController.text.trim().isNotEmpty) 'description': _descriptionController.text.trim(),
        if (_rulesController.text.trim().isNotEmpty) 'rules': _rulesController.text.trim(),
        'transportMode': _transportMode.value,
        if (_byCar) ...{
          'carCount': _cars,
          'peopleCount': _peopleComing,
          'joinMode': _joinMode.apiValue,
        },
        'genderPreference': _genderPreference.value,
        'visibility': _visibility.apiValue,
        if (widget.clubId != null) 'groupId': widget.clubId,
        'duration': _days,
        // "Plan it for me" writes the itinerary; the server is not asked for
        // a second one.
        'generateItinerary': false,
        if (_coverImageController.text.trim().isNotEmpty) 'coverImage': _coverImageController.text.trim(),
        // Never on a women-only or men-only ride: the server refuses it.
        if (_currentSelectedMembers.isNotEmpty && _onlyFor == null)
          'passengerIds': _currentSelectedMembers.map((m) => m['id']).toList(),
        if (_meetingPointController.text.trim().isNotEmpty)
          'meetingPoint': _meetingPointController.text.trim(),
        // Only when the route section was shown and a route chosen.
        ...?_routeChoice?.toRideFields(),
      });

      // Saved as the ride's itinerary so joiners see the same day-by-day
      // plan. The ride is already created, so a failure here does not undo
      // it: the host is told, and can still write the days on the ride page.
      var planSaved = true;
      if (_planStillFits) {
        final body = created.data;
        final ride = body is Map && body['data'] is Map ? body['data'] : body;
        final rideId = ride is Map ? ride['id'] : null;
        if (rideId == null) {
          planSaved = false;
        } else {
          try {
            await _apiService.client
                .patch('/itinerary/ride/$rideId', data: _plan!.asItinerary);
          } catch (_) {
            planSaved = false;
          }
        }
      }

      if (!mounted) return false;
      if (planSaved) {
        showSuccess(context, 'Ride created successfully!');
      } else {
        showError(context,
            'Ride published, but the plan could not be saved. Add it from the ride page.');
      }
      return true;
    } on DioException catch (e) {
      if (mounted) {
        // Extract the real error message returned by the backend
        final responseData = e.response?.data;
        String message;
        if (responseData is Map) {
          final msg = responseData['message'];
          message = msg is List ? msg.join(', ') : msg?.toString() ?? e.message ?? 'Unknown error';
        } else {
          message = e.message ?? 'Unknown error';
        }
        showError(context, 'Error ${e.response?.statusCode ?? ''}: $message');
      }
    } catch (e) {
      if (mounted) {
        showError(context, 'Unexpected error: $e');
      }
    }
    return false;
  }

  // ─── What the option rows say ─────────────────────────────────────────────

  String get _coverSummary {
    final url = _coverImageController.text;
    if (url.isEmpty) return 'Add';
    for (final entry in _themes.entries) {
      if (entry.value == url) return entry.key;
    }
    return 'Your photo';
  }

  static const Map<GenderPreference, String> _genderLabels = {
    GenderPreference.any: 'Any',
    GenderPreference.maleOnly: 'Men only',
    GenderPreference.femaleOnly: 'Women only',
  };

  String get _whoSummary {
    final who = _visibility.label;
    if (_genderPreference == GenderPreference.any ||
        _visibility == RideVisibility.solo) {
      return who;
    }
    return '$who · ${_genderLabels[_genderPreference]}';
  }

  String get _notesSummary {
    final name = _nameController.text.trim();
    if (name.isNotEmpty) return name;
    final about = _descriptionController.text.trim();
    if (about.isNotEmpty) return about.split('\n').first;
    return 'Add';
  }

  void _swapTowns() {
    final from = _originController.text;
    setState(() {
      _originController.text = _destinationController.text;
      _destinationController.text = from;
    });
  }

  // ─── Build ────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Scaffold(
      backgroundColor: c.surface,
      appBar: AppBar(
        backgroundColor: c.surface,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        toolbarHeight: 52,
        centerTitle: true,
        leading: IconButton(
          tooltip: 'Back',
          onPressed: () => Navigator.pop(context),
          icon: Icon(Icons.arrow_back_ios_new_rounded, size: 20, color: c.ink),
        ),
        title: (widget.clubName ?? '').trim().isEmpty
            ? Text(
                'New ride',
                style: AppTypography.title.copyWith(color: c.ink),
              )
            // Planned from a club's page: say which club it is for.
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('New ride',
                      style: AppTypography.title.copyWith(color: c.ink)),
                  Text(
                    'For ${widget.clubName!.trim()}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.footnote.copyWith(color: c.ink2),
                  ),
                ],
              ),
      ),
      // Pinned, and under the keyboard while one is open: the form keeps the
      // room and the button is back as soon as the keyboard goes.
      bottomNavigationBar: _publishBar(),
      // Scrolls only when it has to: a short phone, a large text size, or an
      // open keyboard. On an ordinary phone the whole form is on screen.
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.xxs,
          AppSpacing.md,
          AppSpacing.sm,
        ),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Shown only when the server has planning on.
              PlanRidePill(onPlan: _usePlan, api: widget.plannerApi),
              _routeCard(),
              // Takes no room unless the server has routes for these towns.
              RoutePicker(
                originController: _originController,
                destinationController: _destinationController,
                transportMode: _transportMode.value,
                fetcher: widget.routeFetcher,
                onChanged: (choice) => _routeChoice = choice,
              ),
              const SizedBox(height: AppSpacing.sm - 2),
              _datesCard(),
              const SizedBox(height: AppSpacing.sm - 2),
              // Bike or Car first: a car trip asks about cars and people
              // where a bike ride asks only for seats.
              SegmentedChoice<TransportMode>(
                key: const ValueKey('transport-mode'),
                value: _transportMode,
                onChanged: (mode) => setState(() => _transportMode = mode),
                options: const [
                  SegmentOption(
                    value: TransportMode.bike,
                    label: 'Bike',
                    icon: Icons.two_wheeler_rounded,
                  ),
                  SegmentOption(
                    value: TransportMode.car,
                    label: 'Car',
                    icon: Icons.directions_car_rounded,
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm - 2),
              if (_byCar) ...[
                CarPartyCard(
                  cars: _cars,
                  people: _peopleComing,
                  seats: _seats.clamp(0, carSeatsMax),
                  joinMode: _joinMode,
                  minPeople: _minPeople,
                  onCars: (v) => setState(() => _cars = v),
                  onPeople: (v) => setState(() => _people = v),
                  onSeats: (v) => setState(() => _seats = v),
                  onJoinMode: (v) => setState(() => _joinMode = v),
                ),
                const SizedBox(height: AppSpacing.sm - 2),
                _budgetTile(),
              ] else
                _seatsAndBudget(),
              const SizedBox(height: AppSpacing.sm - 2),
              FormCard(
                child: Column(
                  children: [
                    if (_currentSelectedMembers.isNotEmpty)
                      OptionRow(
                        icon: Icons.group_rounded,
                        title: 'Riding with',
                        value: _currentSelectedMembers.length == 1
                            ? '${_currentSelectedMembers.first['name']}'
                            : '${_currentSelectedMembers.length} riders',
                        onTap: _openMembersSheet,
                      )
                    else if (_onlyFor != null && _membersSetAside.isNotEmpty)
                      _ridersOffRow(_onlyFor!),
                    OptionRow(
                      icon: Icons.image_outlined,
                      title: 'Cover photo',
                      value: _coverSummary,
                      onTap: _openCoverSheet,
                    ),
                    OptionRow(
                      icon: Icons.groups_2_outlined,
                      title: 'Who can join',
                      value: _whoSummary,
                      onTap: _openWhoSheet,
                    ),
                    OptionRow(
                      icon: Icons.notes_rounded,
                      title: 'Name, notes and rules',
                      value: _notesSummary,
                      onTap: _openNotesSheet,
                      divider: false,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ─── Blocks of the form ───────────────────────────────────────────────────

  Widget _publishBar() {
    final c = context.c;
    return Container(
      decoration: BoxDecoration(color: c.surface),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.xs,
          AppSpacing.md,
          AppSpacing.sm,
        ),
        // A bottom bar is offered the whole height: hold it to the button's.
        child: SizedBox(
          height: 52,
          child: AnswerButton(
            label: 'Publish ride',
            doneLabel: 'Published',
            onPressed: _submitRide,
            background: c.brand,
            foreground: c.onBrand,
            disabledBackground: c.surfaceSunken,
            disabledForeground: c.ink3,
            height: 52,
            borderRadius: AppRadius.pillR,
            textStyle: AppTypography.bodyStrong,
            onDone: () {
              if (mounted) Navigator.of(context).pop(true);
            },
          ),
        ),
      ),
    );
  }

  Widget _routeCard() {
    final c = context.c;
    return FormCard(
      child: Stack(
        children: [
          Column(
            children: [
              _placeField(
                label: 'From',
                icon: Icons.my_location_rounded,
                controller: _originController,
                action: TextInputAction.next,
              ),
              Divider(height: 1, thickness: 1, indent: 44, color: c.ruleSoft),
              _placeField(
                label: 'To',
                icon: Icons.location_on_rounded,
                controller: _destinationController,
                action: TextInputAction.done,
              ),
            ],
          ),
          Positioned(
            right: AppSpacing.xxs,
            top: 0,
            bottom: 0,
            child: Center(
              child: Semantics(
                button: true,
                label: 'Swap from and to',
                child: Pressable(
                  onTap: _swapTowns,
                  child: SizedBox(
                    width: AppTouch.min,
                    height: AppTouch.min,
                    child: Center(
                      child: Container(
                        key: const ValueKey('swap-towns'),
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: c.surfaceRaised,
                          shape: BoxShape.circle,
                          border: Border.all(color: c.rule),
                        ),
                        child: Icon(Icons.swap_vert_rounded,
                            size: 18, color: c.ink2),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _placeField({
    required String label,
    required IconData icon,
    required TextEditingController controller,
    required TextInputAction action,
  }) {
    final c = context.c;
    return PlacesAutocompleteField(
      controller: controller,
      hint: label,
      icon: icon,
      textInputAction: action,
      // Room for five towns between the field and an open keyboard.
      dropdownMaxHeight: 200,
      textStyle: AppTypography.bodyStrong.copyWith(color: c.ink),
      validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
      decorationBuilder: (hint, ico) => InputDecoration(
        labelText: hint,
        labelStyle: AppTypography.body.copyWith(color: c.ink3),
        // Drawn at three quarters of its size once it floats: 12 pt.
        floatingLabelStyle: AppTypography.heading
            .copyWith(color: c.ink3, fontWeight: FontWeight.w500),
        prefixIcon: Icon(ico, size: 20, color: c.brand),
        prefixIconConstraints:
            const BoxConstraints(minWidth: 44, minHeight: AppTouch.min),
        filled: false,
        isDense: true,
        // The swap button sits over the right end of both fields.
        contentPadding: const EdgeInsets.fromLTRB(
            0, AppSpacing.xs, AppTouch.min + AppSpacing.xs, AppSpacing.xs),
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        errorBorder: InputBorder.none,
        focusedErrorBorder: InputBorder.none,
        errorStyle: AppTypography.footnote.copyWith(color: c.bad),
      ),
    );
  }

  Widget _datesCard() {
    final c = context.c;
    final days = _days;
    return FormCard(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: _dateSide(
                  label: 'Leave',
                  date: _selectedDate,
                  onTap: () => _selectDateTime(context, false),
                  end: false,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.xs + 2,
                  vertical: AppSpacing.xxs,
                ),
                decoration: BoxDecoration(
                  color: c.brandWash,
                  borderRadius: AppRadius.pillR,
                ),
                child: Text(
                  '$days ${days == 1 ? 'day' : 'days'}',
                  style: AppTypography.footnote
                      .copyWith(color: c.brand, fontWeight: FontWeight.w600),
                ),
              ),
              Expanded(
                child: _dateSide(
                  label: 'Back',
                  date: _arrivalDate,
                  onTap: () => _selectDateTime(context, true),
                  end: true,
                ),
              ),
            ],
          ),
          Divider(height: 1, thickness: 1, color: c.ruleSoft),
          MeetingPointField(controller: _meetingPointController),
          Divider(height: 1, thickness: 1, color: c.ruleSoft),
          SameDayCheck(value: _sameDay, onChanged: _setSameDay),
        ],
      ),
    );
  }

  Widget _dateSide({
    required String label,
    required DateTime date,
    required VoidCallback onTap,
    required bool end,
  }) {
    final c = context.c;
    final day = DateFormat('EEE d MMM').format(date);
    final time = DateFormat('h:mm a').format(date).toLowerCase();
    return Semantics(
      button: true,
      label: '$label, $day, $time',
      hint: 'Change the date and time',
      child: Pressable(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 64),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.xs,
          ),
          decoration: BoxDecoration(color: c.surfaceRaised),
          child: ExcludeSemantics(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment:
                  end ? CrossAxisAlignment.end : CrossAxisAlignment.start,
              children: [
                FormLabel(label),
                Text(
                  day,
                  textAlign: end ? TextAlign.end : TextAlign.start,
                  style: AppTypography.bodyStrong.copyWith(color: c.ink),
                ),
                Text(
                  time,
                  style: AppTypography.footnote.copyWith(color: c.ink3),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _seatsAndBudget() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final seats = SeatStepper(
          // A car trip can leave it at none; a bike ride offers one or more.
          value: _seats < _minSeats ? _minSeats : _seats,
          min: _minSeats,
          max: _maxSeats,
          onChanged: (value) => setState(() => _seats = value),
        );
        final budget = _budgetTile();
        // Side by side wherever both fit; one over the other on a very narrow
        // phone or at a large text size, where each needs the full width.
        final scale = MediaQuery.textScalerOf(context).scale(1);
        if (constraints.maxWidth / scale < 310) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              seats,
              const SizedBox(height: AppSpacing.sm - 2),
              budget,
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: seats),
            const SizedBox(width: AppSpacing.sm - 2),
            Expanded(child: budget),
          ],
        );
      },
    );
  }

  Widget _budgetTile() {
    final c = context.c;
    return FormCard(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.sm, AppSpacing.xs - 2, AppSpacing.xs, AppSpacing.xs - 2),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            const FormLabel('Per head'),
            Row(
              children: [
                ExcludeSemantics(
                  child: Text('₹',
                      style: AppTypography.heading.copyWith(color: c.ink2)),
                ),
                const SizedBox(width: 2),
                Expanded(
                  child: Semantics(
                    label: '${_priceType.label} per head, in rupees',
                    child: TextFormField(
                      controller: _priceController,
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.done,
                      style: AppTypography.heading.copyWith(color: c.ink),
                      // "0" is a placeholder for "not decided": typing over
                      // it should replace it, not follow it.
                      onTap: () {
                        if (_priceController.text == '0') {
                          _priceController.selection = const TextSelection(
                              baseOffset: 0, extentOffset: 1);
                        }
                      },
                      decoration: InputDecoration(
                        hintText: '0',
                        hintStyle:
                            AppTypography.heading.copyWith(color: c.ink3),
                        filled: false,
                        isDense: true,
                        contentPadding:
                            const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        errorBorder: InputBorder.none,
                        focusedErrorBorder: InputBorder.none,
                        errorStyle:
                            AppTypography.footnote.copyWith(color: c.bad),
                        errorMaxLines: 2,
                      ),
                      validator: (v) {
                        if (v == null || v.trim().isEmpty) return null;
                        final n = double.tryParse(v.trim());
                        if (n == null || n < 0) return 'Enter a valid price';
                        return null;
                      },
                    ),
                  ),
                ),
                // The amount and what it means are one answer, so the
                // Budget / Cost choice sits beside it.
                PriceTypeMenu(
                  value: _priceType,
                  onChanged: (type) => setState(() => _priceType = type),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ─── Sheets ───────────────────────────────────────────────────────────────

  InputDecoration _sheetField(String hint, {String? error}) {
    final c = context.c;
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: AppRadius.chipR,
          borderSide: BorderSide(color: color, width: width),
        );
    return InputDecoration(
      hintText: hint,
      hintStyle: AppTypography.body.copyWith(color: c.ink3),
      errorText: error,
      errorStyle: AppTypography.footnote.copyWith(color: c.bad),
      filled: true,
      fillColor: c.surfaceSunken,
      contentPadding: const EdgeInsets.all(AppSpacing.sm),
      border: border(c.rule),
      enabledBorder: border(c.rule),
      focusedBorder: border(c.brand, 1.5),
      errorBorder: border(c.bad),
      focusedErrorBorder: border(c.bad, 1.5),
    );
  }

  Widget _sheetLabel(String text) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.xxs + 2),
        child: Text(
          text,
          style: AppTypography.footnote.copyWith(color: context.c.ink2),
        ),
      );

  Future<void> _openCoverSheet() async {
    await showFormSheet(
      context,
      title: 'Cover photo',
      builder: (_) => StatefulBuilder(
        builder: (sheetContext, setSheet) {
          final c = sheetContext.c;
          final current = _coverImageController.text;
          final ownPhoto =
              current.isNotEmpty && !_themes.values.contains(current);

          Future<void> upload() async {
            final done = _pickAndUploadImage();
            setSheet(() {});
            await done;
            if (sheetContext.mounted) setSheet(() {});
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 96,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    Semantics(
                      button: true,
                      label: 'Upload your own photo',
                      child: Pressable(
                        onTap: _isUploading ? null : upload,
                        child: Container(
                          width: 104,
                          margin: const EdgeInsets.only(right: AppSpacing.xs),
                          decoration: BoxDecoration(
                            color: c.brandWash,
                            borderRadius: AppRadius.cardR,
                            border: Border.all(color: c.brand),
                          ),
                          child: ExcludeSemantics(
                            child: _isUploading
                                ? Center(
                                    child: SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2, color: c.brand),
                                    ),
                                  )
                                : Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(Icons.add_photo_alternate_rounded,
                                          color: c.brand, size: 24),
                                      const SizedBox(height: AppSpacing.xxs),
                                      Text(
                                        'Upload',
                                        style: AppTypography.footnote.copyWith(
                                          color: c.brand,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                          ),
                        ),
                      ),
                    ),
                    for (final entry in _themes.entries)
                      Semantics(
                        button: true,
                        selected: current == entry.value,
                        label: entry.key,
                        child: Pressable(
                          onTap: () {
                            setState(
                                () => _coverImageController.text = entry.value);
                            setSheet(() {});
                          },
                          child: Container(
                            width: 136,
                            margin:
                                const EdgeInsets.only(right: AppSpacing.xs),
                            clipBehavior: Clip.antiAlias,
                            decoration: BoxDecoration(
                              color: c.surfaceSunken,
                              borderRadius: AppRadius.cardR,
                              border: Border.all(
                                color: current == entry.value
                                    ? c.brand
                                    : c.rule,
                                width: current == entry.value ? 2.5 : 1,
                              ),
                            ),
                            child: ExcludeSemantics(
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  SafeNetworkImage(
                                      url: entry.value, fit: BoxFit.cover),
                                  // Darkened so the name reads over any photo.
                                  ColoredBox(
                                    color: c.scrim,
                                    child: Center(
                                      child: Text(
                                        entry.key,
                                        style: AppTypography.footnote.copyWith(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (current == entry.value)
                                    Positioned(
                                      top: 6,
                                      right: 6,
                                      child: Container(
                                        width: 20,
                                        height: 20,
                                        decoration: BoxDecoration(
                                          color: c.brand,
                                          shape: BoxShape.circle,
                                        ),
                                        child: Icon(Icons.check_rounded,
                                            color: c.onBrand, size: 14),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (ownPhoto) ...[
                const SizedBox(height: AppSpacing.sm),
                ClipRRect(
                  borderRadius: AppRadius.cardR,
                  child: SafeNetworkImage(
                    url: current,
                    height: 140,
                    width: double.infinity,
                    fit: BoxFit.cover,
                  ),
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  'Your photo is the cover. Upload again to change it.',
                  style: AppTypography.footnote.copyWith(color: c.ink2),
                ),
              ],
              if (current.isEmpty) ...[
                const SizedBox(height: AppSpacing.sm),
                Row(
                  children: [
                    ClipRRect(
                      borderRadius: AppRadius.cardR,
                      child: const SizedBox(
                        width: 96,
                        height: 64,
                        child: RideCoverPlaceholder(),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        'No photo yet. Riders see this drawing until you add one.',
                        style: AppTypography.footnote.copyWith(color: c.ink2),
                      ),
                    ),
                  ],
                ),
              ] else
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () {
                      setState(() => _coverImageController.text = '');
                      setSheet(() {});
                    },
                    child: const Text('Remove photo'),
                  ),
                ),
            ],
          );
        },
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _openWhoSheet() async {
    await showFormSheet(
      context,
      title: 'Who can join',
      builder: (_) => StatefulBuilder(
        builder: (sheetContext, setSheet) {
          void set(VoidCallback change) {
            if (!mounted) return;
            setState(change);
            // A pick is checked first, and the sheet may be gone by then.
            if (sheetContext.mounted) setSheet(() {});
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              _sheetLabel('Visible to'),
              // Three across would squeeze each line to a word or two, so
              // the cards stack, one line of explanation each.
              for (final v in RideVisibility.values) ...[
                if (v != RideVisibility.values.first)
                  const SizedBox(height: AppSpacing.xs),
                ChoiceCard(
                  key: ValueKey('visibility-${v.apiValue}'),
                  icon: v.icon,
                  title: v.label,
                  subtitle: v.explanation,
                  selected: _visibility == v,
                  onTap: () => set(() => _visibility = v),
                ),
              ],
              // Nobody else can join a ride just for you, so who may join
              // has nothing to choose from.
              if (_visibility != RideVisibility.solo) ...[
                const SizedBox(height: AppSpacing.md),
                _sheetLabel('Riders'),
                SegmentedChoice<GenderPreference>(
                  value: _genderPreference,
                  onChanged: (pref) => _pickGender(pref, sheetContext, set),
                  options: [
                    for (final pref in GenderPreference.values)
                      SegmentOption(value: pref, label: _genderLabels[pref]!),
                  ],
                ),
                if (_genderRefusal != null) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _genderRefusal!,
                      key: const ValueKey('gender-refusal'),
                      style: AppTypography.callout
                          .copyWith(color: sheetContext.c.bad),
                    ),
                  ),
                ],
                if (_onlyFor != null) ...[
                  const SizedBox(height: AppSpacing.xs),
                  FormNote(
                    key: const ValueKey('restricted-ride-note'),
                    text: restrictedRideNote(_onlyFor!),
                  ),
                ],
              ],
            ],
          );
        },
      ),
    );
  }

  /// The description the form writes for a ride opened with riders chosen.
  static String _groupRideLine(List<dynamic> members) =>
      "Group ride for: ${members.map((m) => m['name']).join(', ')}";

  /// The host picked who may ride. Women only and Men only are only for a
  /// host they fit: a host who was never asked is asked first, and a pick
  /// that does not fit leaves the choice as it was and says why. While the
  /// ride is restricted nobody can be added up front.
  Future<void> _pickGender(
    GenderPreference pref,
    BuildContext sheetContext,
    void Function(VoidCallback change) set,
  ) async {
    if (_checkingGender) return;
    if (pref == _genderPreference) {
      if (_genderRefusal != null) set(() => _genderRefusal = null);
      return;
    }
    final only = rideOnlyFor(pref.value);
    if (only != null) {
      _checkingGender = true;
      final ({bool allowed, String? message}) answer;
      try {
        answer = await askHostMayPick(sheetContext, only);
      } finally {
        _checkingGender = false;
      }
      if (!answer.allowed) {
        set(() => _genderRefusal = answer.message);
        return;
      }
    }
    set(() {
      _genderRefusal = null;
      _genderPreference = pref;
      if (only != null) {
        if (_currentSelectedMembers.isNotEmpty) {
          // The description the form wrote names them: it goes with them,
          // unless the host has since made it their own.
          final written = _groupRideLine(_currentSelectedMembers);
          if (_descriptionController.text == written) {
            _descriptionController.clear();
          }
          _membersSetAside = _currentSelectedMembers;
          _currentSelectedMembers = [];
        }
      } else if (_membersSetAside.isNotEmpty) {
        _currentSelectedMembers = _membersSetAside;
        _membersSetAside = [];
        if (_descriptionController.text.trim().isEmpty) {
          _descriptionController.text = _groupRideLine(_currentSelectedMembers);
        }
      }
    });
  }

  /// Where "Riding with" was, while the ride is women-only or men-only: the
  /// riders the form came with are set aside and the row takes no tap.
  Widget _ridersOffRow(RiderGender only) {
    final c = context.c;
    final hint = ridersAskThemselvesHint(only);
    return Semantics(
      label: 'Riding with',
      value: hint,
      enabled: false,
      child: Container(
        key: const ValueKey('riders-off-row'),
        constraints: const BoxConstraints(minHeight: AppTouch.min),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
        decoration: BoxDecoration(
          color: c.surfaceRaised,
          border: Border(bottom: BorderSide(color: c.ruleSoft)),
        ),
        child: ExcludeSemantics(
          child: Row(
            children: [
              Icon(Icons.group_off_rounded, size: 20, color: c.ink3),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Riding with',
                      style: AppTypography.callout.copyWith(
                        color: c.ink3,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    Text(
                      hint,
                      style: AppTypography.footnote.copyWith(color: c.ink3),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Ride name, description and rules. With [askForDescription] the sheet
  /// opens saying the description is missing, which is how Publish reports it.
  Future<void> _openNotesSheet({bool askForDescription = false}) async {
    var missing = askForDescription;
    await showFormSheet(
      context,
      title: 'Name, notes and rules',
      builder: (_) => StatefulBuilder(
        builder: (sheetContext, setSheet) {
          final c = sheetContext.c;
          final style = AppTypography.body.copyWith(color: c.ink);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              _sheetLabel('Ride name (optional)'),
              TextField(
                controller: _nameController,
                style: style,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                decoration: _sheetField('Winter Spiti ride'),
              ),
              const SizedBox(height: AppSpacing.sm),
              _sheetLabel('About the trip'),
              TextField(
                controller: _descriptionController,
                style: style,
                autofocus: askForDescription,
                minLines: 3,
                maxLines: 5,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (_) {
                  if (missing) setSheet(() => missing = false);
                },
                decoration: _sheetField(
                  "What's this trip about? Who should join?",
                  error: missing ? 'Please describe the trip' : null,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              _sheetLabel('Rules (optional)'),
              TextField(
                controller: _rulesController,
                style: style,
                minLines: 2,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                decoration: _sheetField('Safety rules, packing list'),
              ),
            ],
          );
        },
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _openMembersSheet() async {
    await showFormSheet(
      context,
      title: 'Riding with',
      builder: (_) => StatefulBuilder(
        builder: (sheetContext, setSheet) {
          final c = sheetContext.c;
          if (_currentSelectedMembers.isEmpty) {
            return Text(
              'No one is added to this ride yet.',
              style: AppTypography.callout.copyWith(color: c.ink2),
            );
          }
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final member in List<dynamic>.of(_currentSelectedMembers))
                Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: c.brandWash,
                        shape: BoxShape.circle,
                      ),
                      child: Text(
                        '${member['name'] ?? ''}'.isNotEmpty
                            ? '${member['name']}'[0].toUpperCase()
                            : '?',
                        style:
                            AppTypography.bodyStrong.copyWith(color: c.brand),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        '${member['name'] ?? ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.bodyStrong.copyWith(color: c.ink),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Remove ${member['name'] ?? 'rider'}',
                      onPressed: () {
                        setState(() => _currentSelectedMembers.remove(member));
                        setSheet(() {});
                      },
                      icon: Icon(Icons.remove_circle_outline_rounded,
                          color: c.bad),
                    ),
                  ],
                ),
            ],
          );
        },
      ),
    );
  }
}
