import 'dart:async';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/api_service.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/polyline.dart';
import '../utils/route_options.dart';
import 'motion.dart';
import 'places_autocomplete_field.dart';
import 'skeleton.dart';

/// What the server said about the ways between two towns.
class RoutesAnswer {
  const RoutesAnswer(this.routes, {this.switchedOff = false});

  final List<RouteOption> routes;

  /// The server has route choice turned off (or is too old to have it), so
  /// the picker stays hidden for as long as the form is open.
  final bool switchedOff;
}

/// Where the picker asks for routes. Tests pass their own.
class RouteFetcher {
  const RouteFetcher();

  /// Never throws: any failure is an answer with no routes.
  Future<RoutesAnswer> fetch({
    required String origin,
    required String destination,
    List<String> stops = const [],
    String? transportMode,
  }) async {
    try {
      final res = await ApiService().getRouteOptions(
        origin: origin,
        destination: destination,
        stops: stops,
        transportMode: transportMode,
      );
      return RoutesAnswer(
        parseRoutes(res.data),
        switchedOff: routesSwitchedOff(res.data),
      );
    } on DioException catch (e) {
      // A server from before route choice answers 404.
      return RoutesAnswer(const [], switchedOff: e.response?.statusCode == 404);
    } catch (_) {
      return const RoutesAnswer([]);
    }
  }
}

/// The route the host picked and the name riders see for it.
class RouteChoice {
  const RouteChoice(this.route, this.label);

  final RouteOption route;

  /// "Bengaluru and Mysore", or the host's own name for it.
  final String label;

  Map<String, dynamic> toRideFields() => route.toRideFields(label);
}

enum _Phase { hidden, loading, ready, noRoute }

/// "Which way are you going?": the routes between From and To, drawn in a
/// small preview, one radio row each, plus up to three stops on the way.
///
/// It watches the two town fields itself and asks again a moment after the
/// last change. When the feature is off, the call fails, or no route comes
/// back, it takes up no room at all and the ride is saved without a route.
///
/// [onChanged] may be called while the parent is building (when
/// [transportMode] changes), so the parent should only store the value, not
/// call `setState` with it. It reads the value when the ride is saved.
///
/// [onHostChange] is called only for something the host did: picking or
/// renaming a route, adding or removing a stop, editing a town, switching
/// Bike/Car. A fetch result or a default selection never calls it.
class RoutePicker extends StatefulWidget {
  const RoutePicker({
    super.key,
    required this.originController,
    required this.destinationController,
    required this.transportMode,
    required this.onChanged,
    this.onHostChange,
    this.fetcher = const RouteFetcher(),
    this.initialRoute,
    this.selectFirstByDefault = true,
    this.debounce = const Duration(milliseconds: 600),
  });

  final TextEditingController originController;
  final TextEditingController destinationController;

  /// "bike" or "car".
  final String transportMode;
  final ValueChanged<RouteChoice?> onChanged;
  final VoidCallback? onHostChange;
  final RouteFetcher fetcher;

  /// Whether fresh results arrive with the first (fastest) route chosen.
  /// Off when editing a ride that had no route: the host opts in by picking.
  final bool selectFirstByDefault;

  /// The route a ride was saved with. Shown as chosen, without asking the
  /// server, until the towns, the stops or the mode change.
  final RouteOption? initialRoute;
  final Duration debounce;

  @override
  State<RoutePicker> createState() => _RoutePickerState();
}

class _RoutePickerState extends State<RoutePicker> {
  static const int _maxStops = 3;

  _Phase _phase = _Phase.hidden;
  List<RouteOption> _routes = const [];
  int? _selected;
  String? _customLabel;
  List<String> _stops = [];
  bool _switchedOff = false;
  int _seq = 0;
  Timer? _timer;
  late String _origin;
  late String _destination;

  @override
  void initState() {
    super.initState();
    _origin = widget.originController.text.trim();
    _destination = widget.destinationController.text.trim();
    widget.originController.addListener(_onTownsChanged);
    widget.destinationController.addListener(_onTownsChanged);
    final saved = widget.initialRoute;
    if (saved != null) {
      _routes = [saved];
      _selected = 0;
      _stops = [for (final s in saved.stops) s.name];
      _phase = _Phase.ready;
    } else {
      // Nothing to tell the parent yet: it starts with no route.
      _refetch(rebuild: false, notify: false);
    }
  }

  @override
  void didUpdateWidget(RoutePicker old) {
    super.didUpdateWidget(old);
    if (old.originController != widget.originController) {
      old.originController.removeListener(_onTownsChanged);
      widget.originController.addListener(_onTownsChanged);
    }
    if (old.destinationController != widget.destinationController) {
      old.destinationController.removeListener(_onTownsChanged);
      widget.destinationController.addListener(_onTownsChanged);
    }
    if (old.transportMode != widget.transportMode) {
      _resetChoice();
      _refetch(rebuild: false);
      widget.onHostChange?.call();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    widget.originController.removeListener(_onTownsChanged);
    widget.destinationController.removeListener(_onTownsChanged);
    super.dispose();
  }

  RouteChoice? get _choice {
    final i = _selected;
    if (_phase != _Phase.ready || _routes.isEmpty || i == null) return null;
    final route = _routes[i.clamp(0, _routes.length - 1)];
    return RouteChoice(route, _customLabel ?? route.via);
  }

  void _notify() => widget.onChanged(_choice);

  void _resetChoice() {
    _selected = widget.selectFirstByDefault ? 0 : null;
    _customLabel = null;
  }

  void _onTownsChanged() {
    final origin = widget.originController.text.trim();
    final destination = widget.destinationController.text.trim();
    if (origin == _origin && destination == _destination) return;
    _origin = origin;
    _destination = destination;
    _resetChoice();
    _refetch();
    widget.onHostChange?.call();
  }

  /// Asks again after [RoutePicker.debounce]; an answer to an older question
  /// is dropped when it arrives.
  void _refetch({bool rebuild = true, bool notify = true}) {
    _timer?.cancel();
    final seq = ++_seq;
    final ready = !_switchedOff &&
        _origin.length >= 2 &&
        _destination.length >= 2 &&
        _origin.toLowerCase() != _destination.toLowerCase();
    void apply() {
      _phase = ready ? _Phase.loading : _Phase.hidden;
      _routes = const [];
    }

    if (rebuild && mounted) {
      setState(apply);
    } else {
      apply();
    }
    if (notify) _notify();
    if (!ready) return;
    _timer = Timer(widget.debounce, () => _fetch(seq));
  }

  Future<void> _fetch(int seq) async {
    final answer = await widget.fetcher.fetch(
      origin: _origin,
      destination: _destination,
      stops: List.of(_stops),
      transportMode: widget.transportMode,
    );
    if (!mounted || seq != _seq) return;
    setState(() {
      if (answer.switchedOff) _switchedOff = true;
      _routes = answer.routes;
      _resetChoice();
      if (_routes.isNotEmpty) {
        _phase = _Phase.ready;
      } else if (_stops.isNotEmpty && !_switchedOff) {
        // Keep the stops on screen so the one in the way can be taken off.
        _phase = _Phase.noRoute;
      } else {
        _phase = _Phase.hidden;
      }
    });
    _notify();
  }

  void _select(int i) {
    if (i == _selected) return;
    setState(() {
      _selected = i;
      _customLabel = null;
    });
    _notify();
    widget.onHostChange?.call();
  }

  Future<void> _rename() async {
    final choice = _choice;
    if (choice == null) return;
    // Routes asked for again while the dialog was open make the name stale.
    final seq = _seq;
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _RenameDialog(initial: choice.label),
    );
    if (name == null || !mounted || seq != _seq) return;
    final trimmed = name.trim();
    setState(() {
      _customLabel =
          trimmed.isEmpty || trimmed == choice.route.via ? null : trimmed;
    });
    _notify();
    widget.onHostChange?.call();
  }

  Future<void> _addStop() async {
    final name = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _StopSheet(taken: [_origin, _destination, ..._stops]),
    );
    // Dismissed: nothing is added.
    if (!mounted || name == null || _stops.length >= _maxStops) return;
    final key = normalizeTown(name);
    if (key.isEmpty) return;
    if ([_origin, _destination, ..._stops].any((t) => normalizeTown(t) == key)) {
      return;
    }
    _stops = [..._stops, name.trim().replaceAll(RegExp(r'\s+'), ' ')];
    _resetChoice();
    _refetch();
    widget.onHostChange?.call();
  }

  void _removeStop(int i) {
    _stops = [..._stops]..removeAt(i);
    _resetChoice();
    _refetch();
    widget.onHostChange?.call();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = prefersReducedMotion(context);
    final Widget child = switch (_phase) {
      _Phase.hidden => const SizedBox(width: double.infinity),
      _Phase.loading => _section(_loading()),
      _Phase.ready => _section(_options()),
      _Phase.noRoute => _section(_noRoute()),
    };
    return AnimatedSize(
      duration: reduced ? Duration.zero : AppDuration.base,
      curve: Curves.easeOut,
      alignment: Alignment.topCenter,
      child: child,
    );
  }

  Widget _section(Widget body) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Which way are you going?',
              style: AppTypography.heading.copyWith(color: c.ink),
            ),
          ),
          Text(
            'Riders see this route on the ride page.',
            style: AppTypography.footnote.copyWith(color: c.ink2),
          ),
          const SizedBox(height: AppSpacing.xs),
          body,
        ],
      ),
    );
  }

  Widget _loading() {
    return Semantics(
      label: 'Finding routes',
      child: const ExcludeSemantics(
        child: SkeletonGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SkeletonBox(height: RoutePreview.height, radius: AppRadius.card),
              SizedBox(height: AppSpacing.xs),
              SkeletonBox(height: 56, radius: AppRadius.card),
              SizedBox(height: AppSpacing.xs),
              SkeletonBox(height: 56, radius: AppRadius.card),
            ],
          ),
        ),
      ),
    );
  }

  Widget _options() {
    final choice = _choice;
    final selected = _selected;
    final drawable = _routes.any((r) => r.points.length >= 2);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (drawable)
          RoutePreview(
            routes: _routes,
            selected: selected ?? -1,
            originName: _origin,
            destinationName: _destination,
            label: choice?.label,
          ),
        Semantics(
          container: true,
          explicitChildNodes: true,
          label: 'Route options',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < _routes.length; i++)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xs),
                  child: _RouteRow(
                    key: ValueKey('route-option-$i'),
                    route: _routes[i],
                    label: i == selected ? choice!.label : _routes[i].via,
                    selected: i == selected,
                    onTap: () => _select(i),
                    onRename: i == selected ? _rename : null,
                  ),
                ),
            ],
          ),
        ),
        _stopsBlock(),
      ],
    );
  }

  Widget _noRoute() {
    final c = context.c;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'No route goes through these stops. Remove one to see routes again.',
          style: AppTypography.callout.copyWith(color: c.ink2),
        ),
        _stopsBlock(),
      ],
    );
  }

  Widget _stopsBlock() {
    final c = context.c;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_stops.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xxs),
            child: Wrap(
              spacing: AppSpacing.xs,
              children: [
                for (var i = 0; i < _stops.length; i++)
                  _StopChip(name: _stops[i], onRemove: () => _removeStop(i)),
              ],
            ),
          ),
        if (_stops.length < _maxStops)
          Align(
            alignment: Alignment.centerLeft,
            child: Semantics(
              button: true,
              label: 'Add a stop on the way',
              child: Pressable(
                onTap: _addStop,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: AppTouch.min),
                  child: ExcludeSemantics(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.add_rounded, size: 18, color: c.brand),
                        const SizedBox(width: AppSpacing.xs),
                        Text(
                          'Add a stop on the way',
                          style: AppTypography.callout.copyWith(
                            color: c.brand,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// One way to go: a radio, "Via …", distance and time, and a tag.
class _RouteRow extends StatelessWidget {
  const _RouteRow({
    super.key,
    required this.route,
    required this.label,
    required this.selected,
    required this.onTap,
    this.onRename,
  });

  final RouteOption route;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onRename;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final summary = routeSummary(route);
    final tag = route.tagLabel;
    return Semantics(
      container: true,
      inMutuallyExclusiveGroup: true,
      checked: selected,
      selected: selected,
      label: [
        'Via $label',
        if (summary.isNotEmpty) summary,
        if (tag != null) tag,
      ].join(', '),
      onTap: onTap,
      child: Pressable(
        onTap: onTap,
        haptic: !selected,
        child: AnimatedContainer(
          duration: prefersReducedMotion(context)
              ? Duration.zero
              : AppDuration.fast,
          constraints: const BoxConstraints(minHeight: 56),
          padding: EdgeInsets.fromLTRB(
            AppSpacing.sm,
            AppSpacing.xs,
            onRename == null ? AppSpacing.sm : AppSpacing.xxs,
            AppSpacing.xs,
          ),
          decoration: BoxDecoration(
            color: selected ? c.brandWash : c.surfaceRaised,
            borderRadius: AppRadius.cardR,
            border: Border.all(
              color: selected ? c.brand : c.rule,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              ExcludeSemantics(child: _Radio(selected: selected)),
              const SizedBox(width: AppSpacing.sm - 2),
              Expanded(
                child: ExcludeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Via $label',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.bodyStrong.copyWith(
                          color: c.ink,
                          fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w600,
                        ),
                      ),
                      if (summary.isNotEmpty)
                        Text(
                          summary,
                          style: AppTypography.footnote.copyWith(color: c.ink2),
                        ),
                    ],
                  ),
                ),
              ),
              if (tag != null) ...[
                const SizedBox(width: AppSpacing.xs),
                ExcludeSemantics(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.xs,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: selected ? c.surfaceRaised : c.surfaceSunken,
                      borderRadius: AppRadius.pillR,
                    ),
                    child: Text(
                      tag,
                      style: AppTypography.caption.copyWith(
                        color: selected ? c.brand : c.ink2,
                      ),
                    ),
                  ),
                ),
              ],
              if (onRename != null)
                Semantics(
                  button: true,
                  label: 'Rename route',
                  child: Pressable(
                    onTap: onRename,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minWidth: AppTouch.min,
                        minHeight: AppTouch.min,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.xs),
                        child: Center(
                          widthFactor: 1,
                          child: ExcludeSemantics(
                            child: Text(
                              'Rename',
                              style: AppTypography.footnote.copyWith(
                                color: c.brand,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Radio extends StatelessWidget {
  const _Radio({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      width: 18,
      height: 18,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: selected ? c.brand : c.ink3, width: 2),
      ),
      child: selected
          ? Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: c.brand, shape: BoxShape.circle),
            )
          : null,
    );
  }
}

/// A stop on the way, removed with a tap.
class _StopChip extends StatelessWidget {
  const _StopChip({required this.name, required this.onRemove});

  final String name;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      label: 'Stop: $name. Remove',
      child: Pressable(
        onTap: onRemove,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppTouch.min),
          child: Align(
            widthFactor: 1,
            child: ExcludeSemantics(
              child: Container(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.sm, AppSpacing.xxs + 2, AppSpacing.xs, AppSpacing.xxs + 2),
                decoration: BoxDecoration(
                  color: c.surfaceSunken,
                  borderRadius: AppRadius.pillR,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 180),
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.callout.copyWith(color: c.ink),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xxs),
                    Icon(Icons.close_rounded, size: 16, color: c.ink2),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The "Add a stop" sheet: the town search, a quiet message when the town is
/// already on the route, and Cancel / Add stop. Only "Add stop" returns a
/// town; any other way out (Cancel, a swipe, a tap outside, back) adds none.
class _StopSheet extends StatefulWidget {
  const _StopSheet({required this.taken});

  /// From, To and the stops already added.
  final List<String> taken;

  @override
  State<_StopSheet> createState() => _StopSheetState();
}

class _StopSheetState extends State<_StopSheet> {
  final _controller = TextEditingController();
  bool _duplicate = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() {
      if (_duplicate) setState(() => _duplicate = false);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _add() {
    final key = normalizeTown(_controller.text);
    if (key.isEmpty) return;
    if (widget.taken.any((t) => normalizeTown(t) == key)) {
      setState(() => _duplicate = true);
      return;
    }
    Navigator.of(context).pop(_controller.text);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.md, 0, AppSpacing.md, AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                header: true,
                child: Text(
                  'Add a stop',
                  style: AppTypography.title.copyWith(color: c.ink),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              PlacesAutocompleteField(
                controller: _controller,
                hint: 'Town on the way',
                icon: Icons.add_location_alt_outlined,
                textInputAction: TextInputAction.done,
                dropdownMaxHeight: 200,
                textStyle: AppTypography.body.copyWith(color: c.ink),
                decorationBuilder: (hint, icon) => InputDecoration(
                  hintText: hint,
                  hintStyle: AppTypography.body.copyWith(color: c.ink3),
                  prefixIcon: Icon(icon, size: 20, color: c.brand),
                  filled: true,
                  fillColor: c.surfaceSunken,
                  contentPadding: const EdgeInsets.all(AppSpacing.sm),
                  border: const OutlineInputBorder(
                    borderRadius: AppRadius.chipR,
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              if (_duplicate)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xs),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      "That's already on the route.",
                      style: AppTypography.footnote.copyWith(color: c.ink2),
                    ),
                  ),
                ),
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  Expanded(
                    child: TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      style: TextButton.styleFrom(
                        foregroundColor: c.ink2,
                        minimumSize: const Size.fromHeight(AppTouch.min),
                      ),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: FilledButton(
                      onPressed: _add,
                      style: FilledButton.styleFrom(
                        backgroundColor: c.brand,
                        foregroundColor: c.onBrand,
                        minimumSize: const Size.fromHeight(AppTouch.min),
                        shape: const RoundedRectangleBorder(
                          borderRadius: AppRadius.pillR,
                        ),
                      ),
                      child: const Text('Add stop'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Name this route": one field, up to 60 characters. Empty goes back to the
/// suggested name.
class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.initial});

  final String initial;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return AlertDialog(
      title: Text(
        'Name this route',
        style: AppTypography.title.copyWith(color: c.ink),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Riders see it as "Via …". Leave it empty for the suggested name.',
            style: AppTypography.callout.copyWith(color: c.ink2),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            controller: _controller,
            autofocus: true,
            maxLength: 60,
            maxLengthEnforcement: MaxLengthEnforcement.enforced,
            textCapitalization: TextCapitalization.none,
            textInputAction: TextInputAction.done,
            onSubmitted: (v) => Navigator.of(context).pop(v),
            style: AppTypography.body.copyWith(color: c.ink),
            decoration: InputDecoration(
              prefixText: 'Via ',
              prefixStyle: AppTypography.body.copyWith(color: c.ink2),
              hintText: 'the coast road',
              hintStyle: AppTypography.body.copyWith(color: c.ink3),
              counterStyle: AppTypography.caption.copyWith(color: c.ink3),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

/// A drawing of the routes, not a map: every route fitted to the box, the
/// chosen one solid on top, the rest thin and dashed.
class RoutePreview extends StatelessWidget {
  const RoutePreview({
    super.key,
    required this.routes,
    required this.selected,
    required this.originName,
    required this.destinationName,
    required this.label,
  });

  static const double height = 120;

  final List<RouteOption> routes;
  final int selected;
  final String originName;
  final String destinationName;

  /// The chosen route's name, for screen readers; null when none is chosen.
  final String? label;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final scaler = MediaQuery.textScalerOf(context);
    return Semantics(
      image: true,
      label: label == null ? 'Route preview' : 'Route preview, via $label',
      child: ExcludeSemantics(
        child: Container(
          height: height,
          decoration: BoxDecoration(
            color: c.surfaceSunken,
            borderRadius: AppRadius.cardR,
          ),
          child: CustomPaint(
            painter: RoutePreviewPainter(
              lines: [for (final r in routes) r.points],
              selected: selected,
              stops: selected >= 0 && selected < routes.length
                  ? routes[selected].stops
                  : const [],
              originName: originName,
              destinationName: destinationName,
              routeColor: c.route,
              otherColor: c.ink3,
              startColor: c.brand,
              endColor: c.ink,
              labelColor: c.ink,
              dotFill: c.surfaceRaised,
              textScaler: scaler,
            ),
          ),
        ),
      ),
    );
  }
}

/// Paints [RoutePreview]. All of its inputs are plain values.
class RoutePreviewPainter extends CustomPainter {
  RoutePreviewPainter({
    required this.lines,
    required this.selected,
    required this.stops,
    required this.originName,
    required this.destinationName,
    required this.routeColor,
    required this.otherColor,
    required this.startColor,
    required this.endColor,
    required this.labelColor,
    required this.dotFill,
    this.textScaler = TextScaler.noScaling,
  });

  final List<List<RoutePoint>> lines;
  final int selected;
  final List<RouteStop> stops;
  final String originName;
  final String destinationName;
  final Color routeColor;
  final Color otherColor;
  final Color startColor;
  final Color endColor;
  final Color labelColor;
  final Color dotFill;
  final TextScaler textScaler;

  /// Room left round the routes for the town names.
  static const double padX = 28;
  static const double padY = 24;

  @override
  void paint(Canvas canvas, Size size) {
    final drawn = [for (final l in lines) if (l.length >= 2) l];
    if (drawn.isEmpty) return;
    final projection = RouteProjection.fit(
      [for (final l in drawn) ...l, for (final s in stops) s.point],
      size,
      horizontalPadding: padX,
      verticalPadding: padY,
    );

    Path pathOf(List<RoutePoint> pts) {
      final path = Path();
      final first = projection.project(pts.first);
      path.moveTo(first.dx, first.dy);
      for (final p in pts.skip(1)) {
        final o = projection.project(p);
        path.lineTo(o.dx, o.dy);
      }
      return path;
    }

    final others = Paint()
      ..color = otherColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (var i = 0; i < lines.length; i++) {
      if (i == selected || lines[i].length < 2) continue;
      canvas.drawPath(_dashed(pathOf(lines[i]), 4, 4), others);
    }

    final hasChoice = selected >= 0 &&
        selected < lines.length &&
        lines[selected].length >= 2;
    final chosenLine = hasChoice ? lines[selected] : drawn.first;
    if (hasChoice) {
      canvas.drawPath(
        pathOf(chosenLine),
        Paint()
          ..color = routeColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.5
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }

    for (final s in stops) {
      final o = projection.project(s.point);
      canvas.drawCircle(o, 3.5, Paint()..color = dotFill);
      canvas.drawCircle(
        o,
        3.5,
        Paint()
          ..color = routeColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
      _label(canvas, size, s.name, o, routeColor);
    }

    final start = projection.project(chosenLine.first);
    final end = projection.project(chosenLine.last);
    canvas.drawCircle(start, 5, Paint()..color = startColor);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: end, width: 10, height: 10),
        const Radius.circular(2),
      ),
      Paint()..color = endColor,
    );
    _label(canvas, size, originName, start, labelColor);
    _label(canvas, size, destinationName, end, labelColor);
  }

  /// A name above its point, or below it where there is no room above,
  /// moved sideways so it never runs off the box.
  void _label(Canvas canvas, Size size, String text, Offset at, Color color) {
    if (text.isEmpty) return;
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: AppTypography.caption.copyWith(color: color),
      ),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: math.max(0, size.width * 0.45));
    const gap = 7.0;
    const edge = 4.0;
    var y = at.dy - gap - painter.height;
    if (y < edge) y = at.dy + gap;
    y = y.clamp(edge, math.max(edge, size.height - painter.height - edge));
    var x = at.dx - painter.width / 2;
    x = x.clamp(edge, math.max(edge, size.width - painter.width - edge));
    painter.paint(canvas, Offset(x, y));
    painter.dispose();
  }

  static Path _dashed(Path source, double dash, double gap) {
    final out = Path();
    for (final metric in source.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        out.addPath(metric.extractPath(d, math.min(d + dash, metric.length)),
            Offset.zero);
        d += dash + gap;
      }
    }
    return out;
  }

  @override
  bool shouldRepaint(RoutePreviewPainter old) =>
      old.lines != lines ||
      old.selected != selected ||
      old.stops != stops ||
      old.originName != originName ||
      old.destinationName != destinationName ||
      old.routeColor != routeColor ||
      old.otherColor != otherColor ||
      old.startColor != startColor ||
      old.endColor != endColor ||
      old.labelColor != labelColor ||
      old.dotFill != dotFill ||
      old.textScaler != textScaler;
}
