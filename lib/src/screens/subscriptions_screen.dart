import 'package:flutter/material.dart';
import '../theme/flettra_colors.dart';
import '../theme/app_spacing.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../widgets/motion.dart';

class SubscriptionsScreen extends StatefulWidget {
  const SubscriptionsScreen({super.key});

  @override
  State<SubscriptionsScreen> createState() => _SubscriptionsScreenState();
}

class _SubscriptionsScreenState extends State<SubscriptionsScreen> {
  final ApiService _apiService = ApiService();
  final AuthService _authService = AuthService();
  
  List<dynamic> _plans = [];
  bool _isLoading = true;
  Map<String, dynamic>? _user;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    try {
      _user = await _authService.getUser();
    } catch (_) {}
    await _fetchPlans();
  }

  Future<void> _fetchPlans() async {
    setState(() => _isLoading = true);
    try {
      final res = await _apiService.getSubscriptionPlans();
      setState(() => _plans = res.data.where((p) => p['isActive'] == true).toList());
    } catch (e) {
      debugPrint('Error: $e');
    } finally {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _subscribe(Map<String, dynamic> plan) async {
    try {
      final expiry = DateTime.now().add(Duration(days: plan['durationDays']));
      await _apiService.subscribeToPlan(_user!['id'], plan['name'], expiry);
      if (mounted) {
        showDialog(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Success! 🎉'),
            content: Text('You are now subscribed to ${plan['name']}'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Great!')),
            ],
          ),
        );
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Subscription failed')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.c.surface,
      appBar: AppBar(
        title: const Text('Society Access', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 24, letterSpacing: -1.0)),
      ),
      body: StateSwitcher(
        child: _isLoading
            ? const Center(key: ValueKey('loading'), child: CircularProgressIndicator())
            : Padding(
                key: const ValueKey('plans'),
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                child: ListView.builder(
                  itemCount: _plans.length,
                  itemBuilder: (context, index) => FadeSlideIn(
                    index: index.clamp(0, 8),
                    child: _buildPlanCard(_plans[index]),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _buildPlanCard(Map<String, dynamic> plan) {
    final bool isPremium = plan['name'].toString().toLowerCase().contains('premium');

    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.xxl),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            padding: const EdgeInsets.all(AppSpacing.xxxl),
            decoration: BoxDecoration(
              color: context.c.surfaceRaised,
              // No AppRadius step covers a hero card this large (chip 8 / card 12 /
              // sheet 20 all read too tight here) — a genuine gap in the scale
              // rather than something to force into the wrong role.
              borderRadius: BorderRadius.circular(32),
              border: Border.all(color: isPremium ? context.c.brand.withOpacity(0.3) : context.c.surfaceSunken, width: isPremium ? 2 : 1),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(plan['name'].toString().toUpperCase(), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: isPremium ? context.c.brand : context.c.ink3, letterSpacing: 2.0)),
                const SizedBox(height: AppSpacing.sm),
                Text(plan['description'], style: TextStyle(color: context.c.ink2, height: 1.5, fontSize: 13, fontWeight: FontWeight.w500)),
                const SizedBox(height: AppSpacing.xxl),
                RichText(
                  text: TextSpan(
                    children: [
                      TextSpan(text: "₹${plan['price']}", style: TextStyle(fontSize: 48, fontWeight: FontWeight.w700, color: context.c.ink, letterSpacing: -1.0)),
                      TextSpan(text: " / ${plan['durationDays']}d", style: TextStyle(color: context.c.ink3, fontWeight: FontWeight.w700, fontSize: 14)),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.xxl),
                Text('BENEFITS', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: context.c.ink3, letterSpacing: 2.0)),
                const SizedBox(height: AppSpacing.md),
                ... (plan['features'] as List).map((f) => Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: Row(
                    children: [
                      Icon(Icons.check_circle_rounded, color: context.c.ok, size: 18),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(child: Text(f, style: TextStyle(fontWeight: FontWeight.w700, color: context.c.ink2, fontSize: 13))),
                    ],
                  ),
                )).toList(),
                const SizedBox(height: AppSpacing.xxxl),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () => _subscribe(plan),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: isPremium ? context.c.brand : context.c.ink,
                      foregroundColor: context.c.onBrand,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                    ),
                    child: Text('ACTIVATE PLAN', style: const TextStyle(fontWeight: FontWeight.w700, letterSpacing: 1.5, fontSize: 13)),
                  ),
                ),
              ],
            ),
          ),
          if (isPremium)
            Positioned(
              top: -12,
              right: AppSpacing.xxl,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.xs),
                decoration: BoxDecoration(
                  color: context.c.ink,
                  borderRadius: AppRadius.cardR,
                  boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.1), blurRadius: 10)],
                ),
                // Ink is near-black in light mode, near-white in dark mode — onInk
                // is the token that is always its readable opposite.
                child: Text('RECOMMENDED', style: TextStyle(color: context.c.onInk, fontSize: 9, fontWeight: FontWeight.w700, letterSpacing: 1.5)),
              ),
            ),
        ],
      ),
    );
  }
}
