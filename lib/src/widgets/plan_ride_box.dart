import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/ride_plan.dart';
import 'motion.dart';

/// Whether the planner is on, and how many plans the rider has left today.
class PlannerStatus {
  const PlannerStatus({required this.available, required this.remaining});

  final bool available;
  final int remaining;

  static PlannerStatus from(dynamic raw) {
    final data = raw is Map && raw['data'] is Map ? raw['data'] : raw;
    if (data is! Map) return const PlannerStatus(available: false, remaining: 0);
    final remaining = data['remaining'];
    return PlannerStatus(
      available: data['available'] == true,
      remaining: remaining is num ? remaining.round() : 0,
    );
  }
}

/// The answer to one planning request.
class PlannerAnswer {
  const PlannerAnswer({required this.plan, required this.remaining});

  final RidePlan plan;
  final int remaining;
}

/// Talks to the server's planner. Tests pass their own in place of this.
class PlannerApi {
  const PlannerApi();

  Future<PlannerStatus> status() async {
    final res = await ApiService().client.get('/planner/status');
    return PlannerStatus.from(res.data);
  }

  /// Throws a [PlannerFailure] with words for the rider when no plan came back.
  Future<PlannerAnswer> plan(String prompt) async {
    try {
      final res = await ApiService().client.post(
        '/planner/ride',
        data: {'prompt': prompt},
        // A plan can take half a minute to write.
        options: Options(receiveTimeout: const Duration(seconds: 60)),
      );
      final body = res.data;
      final data = body is Map && body['data'] is Map ? body['data'] : body;
      final plan = RidePlan.from(data is Map ? data['plan'] : null);
      if (plan == null) {
        throw const PlannerFailure(
          "Couldn't make a plan just now. Try again in a moment.",
        );
      }
      final remaining = data is Map ? data['remaining'] : null;
      return PlannerAnswer(
        plan: plan,
        remaining: remaining is num ? remaining.round() : 0,
      );
    } on DioException catch (e) {
      throw PlannerFailure(
        plannerErrorMessage(e.response?.statusCode, e.response?.data),
      );
    }
  }
}

class PlannerFailure implements Exception {
  const PlannerFailure(this.message);
  final String message;
}

/// "Plan it for me" at the top of a new ride: one line that opens a sheet,
/// where a sentence goes in and a day-by-day plan comes out.
///
/// Draws nothing until the server says planning is on, so a server with no
/// key shows the plain form exactly as before.
class PlanRidePill extends StatefulWidget {
  const PlanRidePill({
    super.key,
    required this.onPlan,
    this.api = const PlannerApi(),
  });

  /// Called with each plan the rider asks for; the screen decides what to do
  /// with it.
  final ValueChanged<RidePlan> onPlan;
  final PlannerApi api;

  @override
  State<PlanRidePill> createState() => _PlanRidePillState();
}

class _PlanRidePillState extends State<PlanRidePill> {
  PlannerStatus? _status;

  @override
  void initState() {
    super.initState();
    _loadStatus();
  }

  Future<void> _loadStatus() async {
    try {
      final status = await widget.api.status();
      if (!mounted) return;
      setState(() => _status = status);
    } catch (_) {
      // No answer means no pill; the form below works on its own.
    }
  }

  Future<void> _open() async {
    final status = _status;
    if (status == null) return;
    final answer = await showPlanRideSheet(
      context,
      api: widget.api,
      status: status,
    );
    if (!mounted) return;
    if (answer == null) {
      // A plan that failed may still have moved the count.
      _loadStatus();
      return;
    }
    setState(() => _status =
        PlannerStatus(available: true, remaining: answer.remaining));
    widget.onPlan(answer.plan);
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    if (status == null || !status.available) return const SizedBox.shrink();

    final c = context.c;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm - 2),
      child: Semantics(
        button: true,
        label: 'Plan it for me in one sentence',
        child: Pressable(
          onTap: _open,
          child: Container(
            constraints: const BoxConstraints(minHeight: AppTouch.min),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm,
              vertical: AppSpacing.xs,
            ),
            decoration: BoxDecoration(
              color: c.brandWash,
              borderRadius: AppRadius.cardR,
            ),
            child: ExcludeSemantics(
              child: Row(
                children: [
                  Icon(Icons.auto_awesome_rounded, size: 18, color: c.brand),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      'Plan it for me in one sentence',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.callout.copyWith(
                        color: c.ink,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, size: 20, color: c.brand),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens the sheet where the rider describes the trip. Answers with the plan
/// the server wrote, or null when the rider closed the sheet without one.
Future<PlannerAnswer?> showPlanRideSheet(
  BuildContext context, {
  required PlannerApi api,
  required PlannerStatus status,
}) {
  return showModalBottomSheet<PlannerAnswer>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    // A plan takes up to a minute and counts against the day once written, so
    // the sheet closes only by its own button, never by a stray swipe.
    enableDrag: false,
    isDismissible: false,
    showDragHandle: false,
    builder: (_) => PlanRideSheet(api: api, status: status),
  );
}

/// The planner's sheet: the sentence, the button, what is left today.
class PlanRideSheet extends StatefulWidget {
  const PlanRideSheet({super.key, required this.api, required this.status});

  final PlannerApi api;
  final PlannerStatus status;

  @override
  State<PlanRideSheet> createState() => _PlanRideSheetState();
}

class _PlanRideSheetState extends State<PlanRideSheet> {
  final TextEditingController _prompt = TextEditingController();
  late PlannerStatus _status = widget.status;
  bool _working = false;
  String? _error;

  @override
  void dispose() {
    _prompt.dispose();
    super.dispose();
  }

  Future<void> _reloadStatus() async {
    try {
      final status = await widget.api.status();
      if (!mounted) return;
      setState(() => _status = status);
    } catch (_) {
      // Keep the last count rather than guess.
    }
  }

  Future<void> _makePlan() async {
    final text = _prompt.text.trim();
    if (text.length < 8) {
      setState(() => _error =
          'Say where you are riding from and to, and for how many days.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      final answer = await widget.api.plan(text);
      if (!mounted) return;
      Navigator.of(context).pop(answer);
    } on PlannerFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _working = false;
        _error = failure.message;
      });
      // The count may have moved (the daily limit, say), so ask again.
      _reloadStatus();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _working = false;
        _error = "Couldn't make a plan just now. Try again in a moment.";
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final spent = _status.remaining <= 0;
    final error = _error;

    return PopScope(
      // The system back gesture waits for the plan as well.
      canPop: !_working,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.xs,
              AppSpacing.xs,
              AppSpacing.md,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Icon(Icons.auto_awesome_rounded, size: 18, color: c.brand),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          'Plan it for me',
                          style: AppTypography.title.copyWith(color: c.ink),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed:
                          _working ? null : () => Navigator.of(context).pop(),
                      icon: Icon(
                        Icons.close_rounded,
                        color: _working ? c.ink3 : c.ink2,
                      ),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.xs),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Say where and how long. You get a day-by-day plan you can edit.',
                        style: AppTypography.callout.copyWith(color: c.ink2),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      TextField(
                        controller: _prompt,
                        enabled: !_working && !spent,
                        autofocus: !spent,
                        minLines: 2,
                        maxLines: 4,
                        maxLength: maxPlanPromptLength,
                        textCapitalization: TextCapitalization.sentences,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => _makePlan(),
                        onChanged: (_) {
                          if (_error != null) setState(() => _error = null);
                        },
                        style: AppTypography.body.copyWith(color: c.ink),
                        decoration: InputDecoration(
                          hintText:
                              'Chennai to Munnar on bikes, 3 days, easy pace',
                          hintStyle: AppTypography.body.copyWith(color: c.ink3),
                          counterText: '',
                          filled: true,
                          fillColor: c.surfaceSunken,
                          contentPadding: const EdgeInsets.all(AppSpacing.sm),
                          border: OutlineInputBorder(
                            borderRadius: AppRadius.chipR,
                            borderSide: BorderSide(color: c.rule),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: AppRadius.chipR,
                            borderSide: BorderSide(color: c.rule),
                          ),
                          disabledBorder: OutlineInputBorder(
                            borderRadius: AppRadius.chipR,
                            borderSide: BorderSide(color: c.ruleSoft),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: AppRadius.chipR,
                            borderSide: BorderSide(color: c.brand, width: 1.5),
                          ),
                        ),
                      ),
                      if (error != null) ...[
                        const SizedBox(height: AppSpacing.xs),
                        Semantics(
                          liveRegion: true,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(Icons.error_outline_rounded,
                                  size: 16, color: c.bad),
                              const SizedBox(width: AppSpacing.xxs),
                              Expanded(
                                child: Text(
                                  error,
                                  style: AppTypography.footnote
                                      .copyWith(color: c.bad),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: AppSpacing.sm),
                      FilledButton(
                        onPressed: _working || spent ? null : _makePlan,
                        style: FilledButton.styleFrom(
                          backgroundColor: c.brand,
                          foregroundColor: c.onBrand,
                          minimumSize: const Size.fromHeight(AppTouch.min),
                          shape: const RoundedRectangleBorder(
                            borderRadius: AppRadius.pillR,
                          ),
                        ),
                        child: _working
                            ? Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: c.ink2,
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.xs),
                                  const Flexible(
                                      child: Text('Writing your plan…')),
                                ],
                              )
                            : const Text('Make a plan'),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        _working
                            ? 'This can take up to a minute.'
                            : plansLeftLabel(spent ? 0 : _status.remaining),
                        textAlign: TextAlign.center,
                        style: AppTypography.footnote.copyWith(color: c.ink2),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
