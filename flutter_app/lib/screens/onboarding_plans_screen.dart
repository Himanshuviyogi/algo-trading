import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:shimmer/shimmer.dart';
import '../blocs/auth_bloc.dart';
import '../cubits/cubits.dart';
import '../models/models.dart';
import '../repositories/user_repository.dart';
import '../services/local_storage_service.dart';

const _teal = Color(0xFF087F83);
const _ink = Color(0xFF14253C);
const _muted = Color(0xFF52647B);
const _border = Color(0xFFD5E0ED);
const _loss = Color(0xFFC43853);
String _money(num n) => '₹${NumberFormat('#,##,##0', 'en_IN').format(n)}';

class OnboardingPlansScreen extends StatefulWidget {
  const OnboardingPlansScreen({super.key, this.onSubscribed});
  final VoidCallback? onSubscribed;
  @override
  State<OnboardingPlansScreen> createState() => _OnboardingPlansScreenState();
}

class _OnboardingPlansScreenState extends State<OnboardingPlansScreen> {
  String? _selectedId;
  int _months = 1;
  bool _busy = false;
  bool _expanded = false;

  int _price(SubscriptionPlan p) => switch (_months) {
    3 => p.pricing.threeMonth,
    6 => p.pricing.sixMonth,
    12 => p.pricing.oneYear,
    _ => p.pricing.oneMonth,
  };
  String get _term => _months == 12 ? '1 year' : _months == 1 ? '1 month' : '$_months months';

  void _finish() {
    if (!mounted) return;
    widget.onSubscribed?.call();
    // Go to broker onboarding next — router will redirect to dashboard if already done
    if (mounted) context.go('/broker-onboarding');
  }

  Future<void> _skip() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final auth = context.read<AuthBloc>().state;
      final local = context.read<LocalStorageService>();
      final repository = context.read<UserRepository>();
      if (auth is AuthAuthenticated) {
        await local.setOnboardingSkipped(auth.uid);
        try { await repository.markOnboardingSkipped(auth.uid); } catch (_) {}
      }
      _finish();
    } catch (e) { _error(e); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  void _error(Object e) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString()), backgroundColor: _loss));
  }

  Future<void> _subscribe(SubscriptionPlan plan) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      // Existing temporary direct activation. Production must verify payment server-side.
      await context.read<SubscriptionCubit>().subscribe(plan.id, durationMonths: _months);
      _finish();
    } catch (e) { _error(e); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _cancel(SubscriptionPlan plan) async {
    if (_busy) return;
    final cubit = context.read<SubscriptionCubit>();
    setState(() => _busy = true);
    try {
      final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFFF8FBFC),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        icon: const Icon(Icons.warning_amber_rounded, color: _loss, size: 32),
        title: const Text('Cancel subscription?'),
        content: Text('Cancel ${plan.name}? This may affect strategy access and automated trading. Review your open positions before cancelling.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep plan')),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: _loss), onPressed: () => Navigator.pop(ctx, true), child: const Text('Confirm cancel')),
        ],
      ));
      if (confirmed != true || !mounted) return;
      await cubit.cancel(plan.id);
    } catch (e) { _error(e); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFFF4F7FC),
    body: DecoratedBox(
      decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFF4F7FC), Color(0xFFE0F3F1), Color(0xFFDCE8FC)])),
      child: SafeArea(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(padding: const EdgeInsets.fromLTRB(20, 10, 20, 12), child: Row(children: [
          Container(width: 40, height: 40, decoration: BoxDecoration(color: Colors.white70, borderRadius: BorderRadius.circular(12)), child: const Icon(Icons.auto_awesome_rounded, color: _teal)),
          const SizedBox(width: 10),
          const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('AlgoEdge', style: TextStyle(color: _ink, fontWeight: FontWeight.w800, fontSize: 17)), Text('Membership', style: TextStyle(color: _muted, fontSize: 12))])),
          TextButton(onPressed: _busy ? null : _skip, child: const Text('Skip for now', style: TextStyle(color: _teal, fontWeight: FontWeight.w600))),
        ])),
        const Padding(padding: EdgeInsets.fromLTRB(20, 0, 20, 12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Unlock your potential.', style: TextStyle(fontSize: 25, fontWeight: FontWeight.w800, color: _ink, letterSpacing: -.8)),
          SizedBox(height: 4), Text('Choose the right plan for your trading workflow.', style: TextStyle(fontSize: 12, color: _muted)),
        ])),
        Expanded(child: BlocBuilder<PlansCubit, PlansState>(builder: (context, state) {
          if (state is PlansError) return Center(child: Padding(padding: const EdgeInsets.all(20), child: Column(mainAxisSize: MainAxisSize.min, children: [Text(state.message, textAlign: TextAlign.center), const SizedBox(height: 12), OutlinedButton(onPressed: () => context.read<PlansCubit>().loadPlans(), child: const Text('Retry'))])));
          if (state is! PlansLoaded) return const _OnboardingSkeleton();
          final plans = state.plans;
          if (plans.isEmpty) return const Center(child: Text('No plans available right now.'));
          final plan = plans.firstWhere((p) => p.id == _selectedId, orElse: () => plans.first);
          return BlocBuilder<SubscriptionCubit, SubscriptionState>(builder: (context, subState) {
            final active = subState is SubscriptionLoaded ? subState.subscriptions.where((s) => s.planId == plan.id && s.isEffectivelyActive).firstOrNull : null;
            final pending = subState is SubscriptionLoaded ? subState.pendingRequests.where((r) => r.planId == plan.id).firstOrNull : null;
            final ready = subState is SubscriptionLoaded;
            final price = _price(plan);
            return Column(children: [
              Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: Row(children: [
                for (int i = 0; i < plans.length; i++) ...[
                  if (i > 0) const SizedBox(width: 6),
                  Expanded(child: _Choice(label: plans[i].name, icon: i == 0 ? Icons.bolt_rounded : i == 1 ? Icons.diamond_outlined : Icons.workspace_premium_rounded, selected: plan.id == plans[i].id, onTap: _busy ? null : () => setState(() { _selectedId = plans[i].id; _expanded = false; }))),
                ]
              ])),
              const SizedBox(height: 10),
              Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: _Glass(padding: const EdgeInsets.all(4), radius: 12, child: Row(children: [
                for (final d in const [(1,'1M'),(3,'3M'),(6,'6M'),(12,'1Y')]) Expanded(child: _Choice(label: d.$2, selected: _months == d.$1, onTap: _busy ? null : () => setState(() => _months = d.$1))),
              ]))),
              const SizedBox(height: 10),
              Expanded(child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(20, 2, 20, 12), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (active != null) ...[
                  _Membership(name: plan.name, expiry: active.expiryDate),
                  TextButton.icon(onPressed: _busy ? null : () => _cancel(plan), icon: const Icon(Icons.cancel_outlined, size: 16, color: _loss), label: const Text('Cancel Subscription', style: TextStyle(color: _loss))),
                ],
                _OnboardingPlanCard(plan: plan, price: price, months: _months, term: _term, expanded: _expanded, onExpand: () => setState(() => _expanded = !_expanded)),
              ]))),
              Padding(padding: const EdgeInsets.fromLTRB(20, 4, 20, 8), child: _Glass(radius: 20, elevated: true, padding: const EdgeInsets.all(12), child: Column(children: [
                Row(children: [const Icon(Icons.shield_outlined, color: _teal, size: 16), const SizedBox(width: 6), Expanded(child: Text(active != null ? 'Your membership is active' : pending != null ? 'Request submitted' : 'Selected subscription', style: const TextStyle(color: _muted, fontSize: 11))), Text(_term, style: const TextStyle(color: _teal, fontWeight: FontWeight.w700, fontSize: 11))]),
                const Divider(color: _border, height: 18),
                Row(children: [Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(active != null ? 'Membership' : 'Total amount', style: const TextStyle(color: _muted, fontSize: 11)), FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(active != null ? 'Active' : _money(price), style: const TextStyle(color: _ink, fontSize: 23, fontWeight: FontWeight.w800)))])), const SizedBox(width: 10), Expanded(flex: 2, child: _GradientButton(label: _busy ? 'Please wait…' : !ready ? 'Checking status…' : active != null ? 'Continue to app' : pending != null ? 'Awaiting approval' : 'Activate plan', loading: _busy, onTap: _busy || !ready || (active == null && (pending != null || price <= 0)) ? null : active != null ? _finish : () => _subscribe(plan))) ]),
              ]))),
              const Padding(padding: EdgeInsets.only(bottom: 6), child: Text('Trading involves risk.', style: TextStyle(fontSize: 10, color: _muted))),
            ]);
          });
        })),
      ])),
    ),
  );
}

class _OnboardingPlanCard extends StatelessWidget {
  const _OnboardingPlanCard({required this.plan, required this.price, required this.months, required this.term, required this.expanded, required this.onExpand});
  final SubscriptionPlan plan;
  final int price, months;
  final String term;
  final bool expanded;
  final VoidCallback onExpand;
  @override
  Widget build(BuildContext context) {
    final original = plan.pricing.oneMonth * months;
    final saving = original - price;
    final features = plan.features;
    final shown = expanded ? features : features.take(4).toList();
    return _Glass(radius: 20, padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(plan.name, style: const TextStyle(color: _teal, fontSize: 12, fontWeight: FontWeight.w800)),
      const SizedBox(height: 8),
      Row(children: [Expanded(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(_money(price), style: const TextStyle(color: _ink, fontSize: 32, fontWeight: FontWeight.w800, letterSpacing: -1)))), Text('/ $term', style: const TextStyle(color: _muted, fontSize: 11)), if (saving > 0 && original > 0) ...[const SizedBox(width: 8), Container(padding: const EdgeInsets.all(7), decoration: BoxDecoration(color: const Color(0xFFE0F3EB), borderRadius: BorderRadius.circular(8)), child: Text('Save ${(saving / original * 100).round()}%', style: const TextStyle(color: Color(0xFF087F59), fontWeight: FontWeight.w700, fontSize: 11)))]]),
      const SizedBox(height: 5),
      Wrap(spacing: 8, runSpacing: 4, children: [Text('${_money(price / months)}/month equivalent', style: const TextStyle(color: _muted, fontSize: 11)), if (saving > 0) Text(_money(original), style: const TextStyle(color: _muted, fontSize: 11, decoration: TextDecoration.lineThrough))]),
      const Divider(color: _border, height: 26),
      const Text('PLAN BENEFITS', style: TextStyle(color: _muted, fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 1)),
      const SizedBox(height: 10),
      LayoutBuilder(builder: (context, c) { final width = c.maxWidth < 240 ? c.maxWidth : (c.maxWidth - 8) / 2; return Wrap(spacing: 8, runSpacing: 8, children: [for (final f in shown) SizedBox(width: width, child: Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: Colors.white70, border: Border.all(color: _border), borderRadius: BorderRadius.circular(10)), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [const Icon(Icons.check_circle_outline, color: _teal, size: 16), const SizedBox(width: 6), Expanded(child: Text(f, style: const TextStyle(color: _ink, fontSize: 12, height: 1.35)))])))]); }),
      if (features.length > 4) TextButton(onPressed: onExpand, child: Row(children: [Expanded(child: Text(expanded ? 'Hide additional benefits' : 'Explore all benefits', style: const TextStyle(color: _teal))), Icon(expanded ? Icons.expand_less : Icons.expand_more, color: _teal)])),
    ]));
  }
}

class _Choice extends StatelessWidget {
  const _Choice({required this.label, required this.selected, required this.onTap, this.icon});
  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? icon;
  @override
  Widget build(BuildContext context) => Semantics(selected: selected, button: true, child: Material(color: selected ? _teal : Colors.white54, borderRadius: BorderRadius.circular(10), child: InkWell(onTap: onTap, borderRadius: BorderRadius.circular(10), child: SizedBox(height: icon == null ? 36 : 56, child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [if (icon != null) ...[Icon(icon, color: selected ? Colors.white : _teal, size: 18), const SizedBox(height: 4)], Padding(padding: const EdgeInsets.symmetric(horizontal: 3), child: FittedBox(fit: BoxFit.scaleDown, child: Text(label, style: TextStyle(color: selected ? Colors.white : _muted, fontSize: 12, fontWeight: FontWeight.w700))))])))));
}

class _Glass extends StatelessWidget {
  const _Glass({required this.child, required this.padding, this.radius = 18, this.elevated = false});
  final Widget child;
  final EdgeInsets padding;
  final double radius;
  final bool elevated;
  @override
  Widget build(BuildContext context) => DecoratedBox(decoration: BoxDecoration(borderRadius: BorderRadius.circular(radius), boxShadow: [BoxShadow(color: _ink.withOpacity(elevated ? .13 : .04), blurRadius: elevated ? 22 : 12, offset: const Offset(0, 7))]), child: ClipRRect(borderRadius: BorderRadius.circular(radius), child: BackdropFilter(filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14), child: Container(padding: padding, decoration: BoxDecoration(borderRadius: BorderRadius.circular(radius), border: Border.all(color: Colors.white), gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xF5FFFFFF), Color(0xCFEAF6F4)])), child: child))));
}

class _Membership extends StatelessWidget {
  const _Membership({required this.name, required this.expiry});
  final String name;
  final DateTime expiry;
  @override
  Widget build(BuildContext context) => Container(padding: const EdgeInsets.all(16), decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), gradient: const LinearGradient(colors: [Color(0xFF064C58), _teal, Color(0xFF24958A)]), boxShadow: [BoxShadow(color: _teal.withOpacity(.2), blurRadius: 18, offset: const Offset(0, 6))]), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Row(children: [const Icon(Icons.verified_rounded, color: Colors.white), const SizedBox(width: 8), Expanded(child: Text(name, style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800))), const Text('ACTIVE', style: TextStyle(color: Color(0xFFCEF5E7), fontWeight: FontWeight.w800, fontSize: 11))]), const SizedBox(height: 12), Text('Valid until ${DateFormat('dd MMM yyyy').format(expiry)}', style: const TextStyle(color: Colors.white, fontSize: 13))]));
}

class _GradientButton extends StatelessWidget {
  const _GradientButton({required this.label, required this.onTap, required this.loading});
  final String label;
  final VoidCallback? onTap;
  final bool loading;
  @override
  Widget build(BuildContext context) => Container(decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), gradient: LinearGradient(colors: onTap == null ? const [Color(0xFF64748B), Color(0xFF64748B)] : const [_teal, Color(0xFF245F9D)]), boxShadow: [if (onTap != null) BoxShadow(color: _teal.withOpacity(.22), blurRadius: 10, offset: const Offset(0, 4))]), child: Material(color: Colors.transparent, child: InkWell(borderRadius: BorderRadius.circular(12), onTap: onTap, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14), child: loading ? Shimmer.fromColors(baseColor: Colors.white54, highlightColor: Colors.white, child: Text(label, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700))) : Row(mainAxisAlignment: MainAxisAlignment.center, children: [Flexible(child: Text(label, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13))), if (onTap != null) ...[const SizedBox(width: 5), const Icon(Icons.arrow_forward_rounded, color: Colors.white, size: 15)]])))));
}

class _OnboardingSkeleton extends StatelessWidget {
  const _OnboardingSkeleton();
  Widget _bar(double h) => Container(height: h, decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)));
  @override
  Widget build(BuildContext context) => Semantics(label: 'Loading plans', child: Shimmer.fromColors(baseColor: _border, highlightColor: const Color(0xFFF8FAFC), child: Padding(padding: const EdgeInsets.all(20), child: Column(children: [Row(children: List.generate(3, (_) => Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 3), child: _bar(56))))), const SizedBox(height: 10), _bar(44), const SizedBox(height: 12), Expanded(child: _bar(200)), const SizedBox(height: 12), _bar(82)]))));
}
