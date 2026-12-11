import 'package:dio/dio.dart' show DioException;
import 'package:flutter/material.dart';
import '../theme/flettra_colors.dart';
import '../theme/app_typography.dart';
import '../services/api_service.dart';
import '../utils/api_errors.dart';
import '../utils/snackbar_helper.dart';

/// Whether the server turned a rating down because this person already rated
/// this rider for this ride. It answers 400 or 409 with a message saying so.
bool isAlreadyRatedError(Object error) {
  if (error is! DioException) return false;
  final status = error.response?.statusCode;
  if (status != 400 && status != 409) return false;
  return serverMessage(error, fallback: '').toLowerCase().contains('already rated');
}

class RatingDialog extends StatefulWidget {
  final String rideId;
  final String rateeId;
  final String rateeName;
  final String rateeRole;
  final VoidCallback onSubmitted;

  /// Called with the stars given, once the server has taken the rating.
  final ValueChanged<int>? onRated;

  /// Called when the server says this rider was rated already. The dialog
  /// tells the person so and closes.
  final VoidCallback? onAlreadyRated;

  const RatingDialog({
    super.key,
    required this.rideId,
    required this.rateeId,
    required this.rateeName,
    required this.rateeRole,
    required this.onSubmitted,
    this.onRated,
    this.onAlreadyRated,
  });

  @override
  State<RatingDialog> createState() => _RatingDialogState();
}

class _RatingDialogState extends State<RatingDialog> {
  int _rating = 0;
  final _reviewController = TextEditingController();
  bool _submitting = false;

  @override
  void dispose() {
    _reviewController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_rating == 0) return;
    setState(() => _submitting = true);
    try {
      await ApiService().createRating({
        'rideId': widget.rideId,
        'rateeId': widget.rateeId,
        'rateeRole': widget.rateeRole,
        'rating': _rating,
        if (_reviewController.text.trim().isNotEmpty) 'review': _reviewController.text.trim(),
      });
      widget.onRated?.call(_rating);
      widget.onSubmitted();
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      if (isAlreadyRatedError(e)) {
        widget.onAlreadyRated?.call();
        showSuccess(context, "You've already rated ${widget.rateeName}");
        Navigator.of(context).pop();
        return;
      }
      showError(context,
          serverMessage(e, fallback: "Couldn't send your rating. Please try again."));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Rate ${widget.rateeName}', style: AppTypography.dmSans(fontWeight: FontWeight.w800, fontSize: 18)),
            const SizedBox(height: 4),
            Text(
              widget.rateeRole == 'driver' ? 'How was your driver?' : 'How was this passenger?',
              style: AppTypography.dmSans(color: context.c.ink3, fontSize: 13),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(5, (i) {
                final star = i + 1;
                return GestureDetector(
                  onTap: () => setState(() => _rating = star),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Icon(
                      star <= _rating ? Icons.star_rounded : Icons.star_border_rounded,
                      size: 40,
                      color: star <= _rating ? const Color(0xFFFBBF24) : context.c.rule,
                    ),
                  ),
                );
              }),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _reviewController,
              maxLines: 3,
              decoration: InputDecoration(
                hintText: 'Write a review (optional)',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: Text('Skip', style: AppTypography.dmSans(fontWeight: FontWeight.w700)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: _rating == 0 || _submitting ? null : _submit,
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    child: Text(_submitting ? 'Sending...' : 'Submit', style: AppTypography.dmSans(fontWeight: FontWeight.w700)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
