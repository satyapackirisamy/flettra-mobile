import 'package:dio/dio.dart';

import '../utils/ride_plan.dart';
import 'api_service.dart';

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
  const PlannerAnswer({
    required this.plan,
    required this.remaining,
    this.prompt = '',
  });

  final RidePlan plan;
  final int remaining;

  /// The rider's sentence the plan was written from, as the planner's sheet
  /// sent it. Empty when the answer did not come through the sheet.
  final String prompt;
}

/// Talks to the server's planner. Tests pass their own in place of this.
class PlannerApi {
  const PlannerApi();

  /// A plan can take half a minute to write, and a change as long.
  static const Duration _allowance = Duration(seconds: 60);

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
        options: Options(receiveTimeout: _allowance),
      );
      return _answer(
        res.data,
        "Couldn't make a plan just now. Try again in a moment.",
      );
    } on DioException catch (e) {
      throw PlannerFailure(
        plannerErrorMessage(e.response?.statusCode, e.response?.data),
      );
    }
  }

  /// Asks for [plan], as the rider has it now with their own edits, rewritten
  /// the way [change] says. A change counts as one of the day's plans.
  ///
  /// Throws a [PlannerFailure] with words for the rider when no plan came
  /// back; the plan they had is still theirs.
  Future<PlannerAnswer> revise(RidePlan plan, String change) async {
    try {
      final res = await ApiService().client.post(
        '/planner/ride/revise',
        data: {'plan': plan.toJson(), 'change': change},
        options: Options(receiveTimeout: _allowance),
      );
      return _answer(
        res.data,
        "Couldn't change the plan just now. Try again in a moment.",
      );
    } on DioException catch (e) {
      throw PlannerFailure(
        plannerErrorMessage(
          e.response?.statusCode,
          e.response?.data,
          change: true,
        ),
      );
    }
  }

  /// Reads `{plan, remaining}` out of the server's answer, with or without
  /// the API's `{success, data}` wrapper. Throws [unusable] when there is no
  /// plan in it.
  static PlannerAnswer _answer(dynamic body, String unusable) {
    final data = body is Map && body['data'] is Map ? body['data'] : body;
    final plan = RidePlan.from(data is Map ? data['plan'] : null);
    if (plan == null) throw PlannerFailure(unusable);
    final remaining = data is Map ? data['remaining'] : null;
    return PlannerAnswer(
      plan: plan,
      remaining: remaining is num ? remaining.round() : 0,
    );
  }
}

class PlannerFailure implements Exception {
  const PlannerFailure(this.message);
  final String message;
}
