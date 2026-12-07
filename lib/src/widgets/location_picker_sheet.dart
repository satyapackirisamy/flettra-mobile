import 'dart:async';

import 'package:flutter/material.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';

import '../services/places_service.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/place_label.dart';

/// Asks where a post is from.
///
/// Returns the place as a short label, an empty string when the author chose
/// to remove the place, or null when the sheet was dismissed without a choice.
///
/// Three ways in: the town the phone is in right now, a search of Indian towns
/// and cities, or the words as typed (for a pass, a waterfall, a dhaba: places
/// the town search does not know).
Future<String?> showLocationPicker(BuildContext context, {String? current}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.c.surfaceRaised,
    shape: const RoundedRectangleBorder(borderRadius: AppRadius.sheetR),
    showDragHandle: true,
    builder: (_) => _LocationPickerSheet(current: current),
  );
}

class _LocationPickerSheet extends StatefulWidget {
  const _LocationPickerSheet({this.current});

  final String? current;

  @override
  State<_LocationPickerSheet> createState() => _LocationPickerSheetState();
}

class _LocationPickerSheetState extends State<_LocationPickerSheet> {
  final TextEditingController _query = TextEditingController();
  Timer? _debounce;
  List<PlacePrediction> _results = const [];
  bool _searching = false;
  bool _locating = false;
  String? _locateError;

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    final query = value.trim();
    if (query.length < 2) {
      setState(() {
        _results = const [];
        _searching = false;
      });
      return;
    }
    setState(() => _searching = true);
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      final found = await PlacesService.autocomplete(query);
      // An answer for text that has since been edited would replace the
      // results for what is in the field now.
      if (!mounted || _query.text.trim() != query) return;
      setState(() {
        _results = found;
        _searching = false;
      });
    });
  }

  /// The town the phone is in. The position is asked for at low accuracy and
  /// is reduced to "town, state" on the device; coordinates are not kept or
  /// sent with the post.
  Future<void> _useCurrentLocation() async {
    if (_locating) return;
    setState(() {
      _locating = true;
      _locateError = null;
    });
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw const _LocateFailure('Location is turned off on this phone.');
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw const _LocateFailure(
            'Flettra needs location access for this. Search for the place instead.');
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.low,
          timeLimit: Duration(seconds: 12),
        ),
      );
      final marks = await placemarkFromCoordinates(
          position.latitude, position.longitude);
      final mark = marks.isEmpty ? null : marks.first;
      final label = placeLabel(
        town: mark?.locality,
        district: mark?.subAdministrativeArea,
        state: mark?.administrativeArea,
        countryCode: mark?.isoCountryCode,
      );
      if (label == null) {
        throw const _LocateFailure(
            "Couldn't name this place. Search for it instead.");
      }
      if (mounted) Navigator.pop(context, label);
    } on _LocateFailure catch (e) {
      if (mounted) setState(() => _locateError = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _locateError =
            "Couldn't find where you are. Search for the place instead.");
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final typed = typedPlace(_query.text);
    final typedIsAResult = typed != null &&
        _results.any((p) =>
            shortPlaceDescription(p.description).toLowerCase() ==
            typed.toLowerCase());

    return Padding(
      // Lifts the sheet above the keyboard.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.6,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md, 0, AppSpacing.md, AppSpacing.sm),
              child: Text('Add a location',
                  style: AppTypography.title.copyWith(color: c.ink)),
            ),
            Padding(
              padding: AppSpacing.screenH,
              child: TextField(
                controller: _query,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.search,
                maxLength: maxPlaceLength,
                onChanged: _onQueryChanged,
                style: AppTypography.body.copyWith(color: c.ink),
                decoration: InputDecoration(
                  hintText: 'Valparai, Tamil Nadu',
                  hintStyle: AppTypography.body.copyWith(color: c.ink3),
                  counterText: '',
                  prefixIcon: Icon(Icons.search_rounded, color: c.ink3),
                  filled: true,
                  fillColor: c.surfaceSunken,
                  contentPadding:
                      const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                  border: const OutlineInputBorder(
                      borderRadius: AppRadius.cardR,
                      borderSide: BorderSide.none),
                  enabledBorder: const OutlineInputBorder(
                      borderRadius: AppRadius.cardR,
                      borderSide: BorderSide.none),
                  focusedBorder: const OutlineInputBorder(
                      borderRadius: AppRadius.cardR,
                      borderSide: BorderSide.none),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Expanded(
              child: ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.only(bottom: AppSpacing.md),
                children: [
                  _row(
                    c,
                    icon: Icons.my_location_rounded,
                    iconColor: c.route,
                    title: 'Use my current location',
                    subtitle: _locateError ?? 'Only the town is added to your post',
                    subtitleColor: _locateError == null ? c.ink2 : c.bad,
                    trailing: _locating
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: c.route),
                          )
                        : null,
                    onTap: _useCurrentLocation,
                  ),
                  if (widget.current != null)
                    _row(
                      c,
                      icon: Icons.location_off_outlined,
                      iconColor: c.bad,
                      title: 'Remove location',
                      subtitle: widget.current!,
                      onTap: () => Navigator.pop(context, ''),
                    ),
                  if (typed != null && !typedIsAResult)
                    _row(
                      c,
                      icon: Icons.edit_location_alt_outlined,
                      iconColor: c.brand,
                      title: 'Use "$typed"',
                      subtitle: 'As you typed it',
                      onTap: () => Navigator.pop(context, typed),
                    ),
                  if (_searching)
                    Padding(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      child: Text('Searching…',
                          style: AppTypography.callout.copyWith(color: c.ink3)),
                    ),
                  for (final place in _results)
                    _row(
                      c,
                      icon: Icons.location_on_outlined,
                      iconColor: c.ink2,
                      title: place.mainText,
                      subtitle: shortPlaceDescription(place.description),
                      onTap: () => Navigator.pop(
                          context, shortPlaceDescription(place.description)),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(
    FlettraColors c, {
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    Color? subtitleColor,
    Widget? trailing,
    required VoidCallback onTap,
  }) {
    return ListTile(
      onTap: onTap,
      leading: Icon(icon, color: iconColor),
      title: Text(title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.bodyStrong.copyWith(color: c.ink)),
      subtitle: Text(subtitle,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.callout.copyWith(color: subtitleColor ?? c.ink2)),
      trailing: trailing,
    );
  }
}

class _LocateFailure implements Exception {
  const _LocateFailure(this.message);
  final String message;
}
