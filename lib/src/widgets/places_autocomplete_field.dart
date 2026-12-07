import 'dart:async';
import '../theme/flettra_colors.dart';
import '../theme/app_typography.dart';
import '../theme/app_spacing.dart';
import 'package:flutter/material.dart';
import '../services/places_service.dart';

/// A text field with a dropdown of Indian cities and ride destinations.
///
/// Picking a row writes the city's name into the field. The rider can also
/// keep what they typed: a place the list does not know is still accepted.
///
/// Usage:
///   PlacesAutocompleteField(
///     controller: _locationController,
///     hint: 'Mumbai, India',
///     icon: Icons.location_on_outlined,
///     decoration: yourInputDecoration,  // pass the screen's existing decoration
///   )
class PlacesAutocompleteField extends StatefulWidget {
  final TextEditingController controller;
  final String hint;
  final IconData icon;
  final InputDecoration Function(String hint, IconData icon) decorationBuilder;
  final String? Function(String?)? validator;
  final TextStyle? textStyle;
  final double dropdownMaxWidth; // constrain dropdown to half-width for side-by-side fields

  /// How tall the dropdown may grow. Lower it where little room is left under
  /// the field, such as in a sheet above the keyboard.
  final double dropdownMaxHeight;

  /// Whether the keyboard offers "next" or "done".
  final TextInputAction textInputAction;

  const PlacesAutocompleteField({
    super.key,
    required this.controller,
    required this.hint,
    required this.icon,
    required this.decorationBuilder,
    this.validator,
    this.textStyle,
    this.dropdownMaxWidth = double.infinity,
    this.dropdownMaxHeight = 240,
    this.textInputAction = TextInputAction.next,
  });

  @override
  State<PlacesAutocompleteField> createState() => _PlacesAutocompleteFieldState();
}

class _PlacesAutocompleteFieldState extends State<PlacesAutocompleteField> {
  final _focusNode = FocusNode();
  final _layerLink = LayerLink();
  OverlayEntry? _overlay;

  List<PlacePrediction> _predictions = [];
  bool _loading = false;
  String _lastQuery = '';
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onTextChanged);
    _focusNode.addListener(_onFocusChanged);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _removeOverlay();
    widget.controller.removeListener(_onTextChanged);
    _focusNode.removeListener(_onFocusChanged);
    _focusNode.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    if (!_focusNode.hasFocus) {
      Future.delayed(const Duration(milliseconds: 150), _removeOverlay);
    }
  }

  void _onTextChanged() {
    final query = widget.controller.text;
    if (query == _lastQuery) return;
    _lastQuery = query;

    if (query.trim().length < 2) {
      _debounce?.cancel();
      _removeOverlay();
      setState(() { _predictions = []; _loading = false; });
      return;
    }

    // Debounce: wait 400ms after user stops typing before firing API call
    _debounce?.cancel();
    setState(() => _loading = true);
    _debounce = Timer(const Duration(milliseconds: 400), () async {
      final results = await PlacesService.autocomplete(query);
      if (!mounted || widget.controller.text != query) return;
      setState(() {
        _predictions = results;
        _loading = false;
      });
      if (results.isNotEmpty && _focusNode.hasFocus) {
        _showOverlay();
      } else {
        _removeOverlay();
      }
    });
  }

  void _showOverlay() {
    _removeOverlay();
    final overlay = Overlay.of(context);
    _overlay = OverlayEntry(builder: (ctx) => _buildDropdown());
    overlay.insert(_overlay!);
  }

  void _removeOverlay() {
    _overlay?.remove();
    _overlay = null;
  }

  void _select(PlacePrediction p) {
    _lastQuery = p.mainText;
    widget.controller.text = p.mainText;
    widget.controller.selection = TextSelection.fromPosition(
      TextPosition(offset: p.mainText.length),
    );
    _removeOverlay();
    setState(() => _predictions = []);
    _focusNode.unfocus();
  }

  Widget _buildDropdown() {
    // The dropdown is as wide as the field and sits just under it. An overlay
    // entry with no width fills the whole screen, which is what a full-width
    // field used to get.
    final box = context.findRenderObject();
    final field = box is RenderBox && box.hasSize ? box.size : const Size(280, 52);
    final width = field.width < widget.dropdownMaxWidth
        ? field.width
        : widget.dropdownMaxWidth;
    return Positioned(
      width: width,
      child: CompositedTransformFollower(
        link: _layerLink,
        showWhenUnlinked: false,
        offset: Offset(0, field.height + AppSpacing.xxs),
        child: Material(
          elevation: 8,
          borderRadius: AppRadius.cardR,
          color: context.c.surfaceRaised,
          shadowColor: context.c.ink.withValues(alpha: 0.12),
          child: ClipRRect(
            borderRadius: AppRadius.cardR,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: widget.dropdownMaxWidth,
                maxHeight: widget.dropdownMaxHeight,
              ),
              child: _loading
                  ? Padding(
                      padding: EdgeInsets.all(16),
                      child: Center(
                        child: SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: context.c.brand,
                          ),
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      shrinkWrap: true,
                      itemCount: _predictions.length,
                      separatorBuilder: (_, __) =>
                          const Divider(height: 1, indent: 48, endIndent: 12),
                      itemBuilder: (_, i) {
                        final p = _predictions[i];
                        return InkWell(
                          onTap: () => _select(p),
                          child: Container(
                            constraints: const BoxConstraints(
                                minHeight: AppTouch.min),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 8),
                            child: Row(
                              children: [
                                Container(
                                  width: 28,
                                  height: 28,
                                  decoration: BoxDecoration(
                                    color: context.c.brandWash,
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    Icons.location_on_rounded,
                                    size: 14,
                                    color: context.c.brand,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        p.mainText,
                                        style: AppTypography.dmSans(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                          color: context.c.ink,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      if (p.secondary.isNotEmpty)
                                        Text(
                                        p.secondary,
                                        style: AppTypography.dmSans(
                                          fontSize: 11,
                                          color: context.c.ink2,
                                          fontWeight: FontWeight.w400,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return CompositedTransformTarget(
      link: _layerLink,
      child: TextFormField(
        controller: widget.controller,
        focusNode: _focusNode,
        style: widget.textStyle,
        decoration: widget.decorationBuilder(widget.hint, widget.icon),
        validator: widget.validator,
        textInputAction: widget.textInputAction,
        textCapitalization: TextCapitalization.words,
        autocorrect: false,
      ),
    );
  }
}
