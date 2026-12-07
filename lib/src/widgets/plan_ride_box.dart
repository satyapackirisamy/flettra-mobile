import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/flettra_colors.dart';
import '../utils/ride_plan.dart';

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

/// "Plan it for me" at the top of a new ride: one sentence in, a day-by-day
/// plan out.
///
/// Draws nothing until the server says planning is on, so a server with no
/// key shows the plain form exactly as before.
class PlanRideBox extends StatefulWidget {
  const PlanRideBox({
    super.key,
    required this.onPlan,
    this.api = const PlannerApi(),
  });

  /// Called with each plan the rider asks for; the screen decides what to do
  /// with it.
  final ValueChanged<RidePlan> onPlan;
  final PlannerApi api;

  @override
  State<PlanRideBox> createState() => _PlanRideBoxState();
}

class _PlanRideBoxState extends State<PlanRideBox> {
  final TextEditingController _prompt = TextEditingController();
  PlannerStatus? _status;
  bool _working = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadStatus();
  }

  @override
  void dispose() {
    _prompt.dispose();
    super.dispose();
  }

  Future<void> _loadStatus() async {
    try {
      final status = await widget.api.status();
      if (!mounted) return;
      setState(() => _status = status);
    } catch (_) {
      // No answer means no box; the form below works on its own.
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
      setState(() {
        _working = false;
        _status = PlannerStatus(available: true, remaining: answer.remaining);
      });
      widget.onPlan(answer.plan);
    } on PlannerFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _working = false;
        _error = failure.message;
      });
      // The count may have moved (the daily limit, say), so ask again.
      _loadStatus();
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
    final status = _status;
    if (status == null || !status.available) return const SizedBox.shrink();

    final c = context.c;
    final spent = status.remaining <= 0;
    final error = _error;

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: c.brandWash,
          borderRadius: AppRadius.cardR,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.auto_awesome_rounded, size: 18, color: c.brand),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    'Plan it for me',
                    style: AppTypography.heading.copyWith(color: c.ink),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xxs),
            Text(
              'Say where and how long. You get a day-by-day plan you can edit.',
              style: AppTypography.callout.copyWith(color: c.ink2),
            ),
            const SizedBox(height: AppSpacing.sm),
            TextField(
              controller: _prompt,
              enabled: !_working && !spent,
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
                hintText: 'Chennai to Munnar on bikes, 3 days, easy pace',
                hintStyle: AppTypography.body.copyWith(color: c.ink3),
                counterText: '',
                filled: true,
                fillColor: c.surfaceRaised,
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
                    Icon(Icons.error_outline_rounded, size: 16, color: c.bad),
                    const SizedBox(width: AppSpacing.xxs),
                    Expanded(
                      child: Text(
                        error,
                        style: AppTypography.footnote.copyWith(color: c.bad),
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
                        const Flexible(child: Text('Writing your plan…')),
                      ],
                    )
                  : const Text('Make a plan'),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              spent
                  ? plansLeftLabel(0)
                  : '${plansLeftLabel(status.remaining)} · or fill it in yourself below',
              textAlign: TextAlign.center,
              style: AppTypography.footnote.copyWith(color: c.ink2),
            ),
          ],
        ),
      ),
    );
  }
}
