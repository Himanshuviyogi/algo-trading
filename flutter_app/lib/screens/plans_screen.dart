import 'dart:ui' show ImageFilter;
import 'package:shimmer/shimmer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../cubits/cubits.dart';
import '../models/models.dart';
import 'package:intl/intl.dart';

enum PlansDesign { stripe, aurora, editorial, bento }

// Change this value to preview another design without changing business logic.
const plansDesign = PlansDesign.aurora;

bool get _aurora => plansDesign == PlansDesign.aurora;
bool get _editorial => plansDesign == PlansDesign.editorial;
bool get _bento => plansDesign == PlansDesign.bento;
Color get _accent => _editorial ? const Color(0xFF285F51) : _bento ? const Color(0xFF3467B5) : const Color(0xFF087F83);
double get _radius => _aurora ? 22 : _editorial ? 2 : 10;

class PlansScreen extends StatefulWidget {
  const PlansScreen({super.key});

  @override
  State<PlansScreen> createState() => _PlansScreenState();
}

class _PlansScreenState extends State<PlansScreen> {
  int _currentIndex = 0;
  int _billingMonths = 1;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F7FC),
      appBar: _buildAppBar(),

      body: Stack(
          children:[
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: _aurora ? const [Color(0xFFF4F7FC), Color(0xFFE0F3F1), Color(0xFFDCE8FC)] : _editorial ? const [Color(0xFFFBFCF7), Color(0xFFF0F4ED)] : _bento ? const [Color(0xFFF2F6FC), Color(0xFFE5EDF9)] : const [Color(0xFFFAFCFD), Color(0xFFF1F5F8)],
                  ),
                ),
              ),
            ),
            BlocBuilder<PlansCubit, PlansState>(
              builder: (context, plansState) {
                if (plansState is PlansLoading) {
                  return const _PlansSkeleton();
                }

                if (plansState is PlansError) {
                  return Center(child: Text(plansState.message));
                }

                /// ✅ ONLY ONE PlansLoaded BLOCK
                if (plansState is PlansLoaded) {
                  return BlocBuilder<SubscriptionCubit, SubscriptionState>(
                    builder: (context, subState) {
                      final activeSubs = subState is SubscriptionLoaded
                          ? subState.subscriptions
                          .where((s) => s.isEffectivelyActive)
                          .toList()
                          : <Subscription>[];

                      final pendingRequests = subState is SubscriptionLoaded
                          ? subState.pendingRequests
                          : <ActivationRequest>[];

                      // return SafeArea(
                      //   child: Column(
                      //     children: [
                      //       /// 🔥 YOUR ORIGINAL HEADER (UNCHANGED)
                      //       Padding(
                      //         padding:
                      //         const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      //         child: _buildHeader(),
                      //       ),
                      //
                      //       const SizedBox(height: 16),
                      //
                      //       /// 🔥 HORIZONTAL SWIPE
                      //       Container(
                      //         color:const Color(0xFF087F83).withOpacity(0.02),
                      //         child: SizedBox(
                      //           height: 420,
                      //           child: PageView.builder(
                      //
                      //             controller: _pageController,
                      //             itemCount: plansState.plans.length,
                      //             onPageChanged: (index) {
                      //               setState(() => _currentIndex = index);
                      //             },
                      //             itemBuilder: (context, index) {
                      //               final plan = plansState.plans[index];
                      //
                      //               final isSubscribed = activeSubs.any(
                      //                       (s) => s.planId == plan.id);
                      //               final activeSub = activeSubs.where(
                      //                       (s) => s.planId == plan.id)
                      //                   .firstOrNull;
                      //
                      //               return AnimatedBuilder(
                      //                 animation: _pageController,
                      //                 builder: (context, child) {
                      //                   double value = 1;
                      //
                      //                   if (_pageController.hasClients &&
                      //                       _pageController.position
                      //                           .haveDimensions) {
                      //                     value =
                      //                     (_pageController.page! - index);
                      //                     value = (1 - (value.abs() * 0.2))
                      //                         .clamp(0.85, 1.0).toDouble();
                      //                   }
                      //
                      //                   return Transform.scale(
                      //                     scale: value,
                      //                     child: child,
                      //                   );
                      //                 },
                      //                 child: Padding(
                      //                   padding:
                      //                   const EdgeInsets.symmetric(
                      //                       horizontal: 8),
                      //                   child: _ModernPlanCard(
                      //                     plan: plan,
                      //                     isSubscribed: isSubscribed,
                      //                     subscription: activeSub,
                      //                   ),
                      //                 ),
                      //               );
                      //             },
                      //           ),
                      //         ),
                      //       ),
                      //
                      //       const SizedBox(height: 16),
                      //
                      //       /// 🔥 INDICATOR
                      //       Row(
                      //         mainAxisAlignment:
                      //         MainAxisAlignment.center,
                      //         children: List.generate(
                      //           plansState.plans.length,
                      //               (index) {
                      //             final isActive =
                      //                 _currentIndex == index;
                      //
                      //             return AnimatedContainer(
                      //               duration:
                      //               const Duration(milliseconds: 300),
                      //               margin:
                      //               const EdgeInsets.symmetric(
                      //                   horizontal: 4),
                      //               height: 8,
                      //               width: isActive ? 24 : 8,
                      //               decoration: BoxDecoration(
                      //                 color: isActive
                      //                     ? const Color(0xFF087F83)
                      //                     : Colors.grey.shade300,
                      //                 borderRadius:
                      //                 BorderRadius.circular(20),
                      //               ),
                      //             );
                      //           },
                      //         ),
                      //       ),
                      //     ],
                      //   ),
                      // );



                      if (plansState.plans.isEmpty) {
                        return const Center(child: Text('No plans available'));
                      }
                      final index = _currentIndex.clamp(0, plansState.plans.length - 1).toInt();
                      final plan = plansState.plans[index];
                      final activeSub = activeSubs.where((s) => s.planId == plan.id).firstOrNull;
                      final pending = pendingRequests.where((r) => r.planId == plan.id).firstOrNull;
                      return SafeArea(
                        child: Column(
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
                              child: _buildHeader(),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 18),
                              child: LayoutBuilder(builder: (context, constraints) {
                                final count = plansState.plans.length;
                                final width = ((constraints.maxWidth - (count - 1) * 6) / count).clamp(90.0, 220.0).toDouble();
                                return SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: Row(children: List.generate(count, (i) {
                                    final selected = index == i;
                                    final name = plansState.plans[i].name;
                                    // This plan option is the user's current active plan.
                                    final activated = activeSubs.any(
                                        (s) => s.planId == plansState.plans[i].id);
                                    return Padding(
                                      padding: EdgeInsets.only(right: i == count - 1 ? 0 : 6),
                                      child: SizedBox(width: width, height: _aurora ? 56 : 44,
                                        child: Semantics(selected: selected, button: true,
                                          child: Stack(clipBehavior: Clip.none, children: [
                                            Material(color: Colors.transparent,
                                              child: InkWell(borderRadius: BorderRadius.circular(12), onTap: () => setState(() => _currentIndex = i),
                                                child: AnimatedContainer(duration: const Duration(milliseconds: 180),
                                                  alignment: Alignment.center,
                                                  padding: const EdgeInsets.symmetric(horizontal: 4),
                                                  decoration: BoxDecoration(
                                                    gradient: _aurora && selected ? const LinearGradient(colors: [Color(0xFF087F83), Color(0xFF126C80)]) : null,
                                                    color: _aurora && selected ? null : selected ? _accent : Colors.white.withOpacity(.7),
                                                    borderRadius: BorderRadius.circular(12),
                                                    border: Border.all(color: selected ? _accent : Colors.white),
                                                  ),
                                                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                                                    if (_aurora) ...[Icon(i == 0 ? Icons.bolt_rounded : i == 1 ? Icons.diamond_outlined : Icons.workspace_premium_outlined, size: 18, color: selected ? Colors.white : _accent), const SizedBox(height: 4)],
                                                    Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: selected ? Colors.white : const Color(0xFF52647B))),
                                                  ]),
                                                ),
                                              ),
                                            ),
                                            // ✓ badge — pinned top-right when this plan is active.
                                            if (activated)
                                              Positioned(top: -6, right: -2,
                                                child: Container(
                                                  padding: const EdgeInsets.all(3),
                                                  decoration: const BoxDecoration(
                                                    gradient: LinearGradient(colors: [Color(0xFF087F59), Color(0xFF10B981)]),
                                                    shape: BoxShape.circle,
                                                    boxShadow: [BoxShadow(color: Color(0x40087F59), blurRadius: 5, offset: Offset(0, 2))],
                                                  ),
                                                  child: const Icon(Icons.verified_rounded, size: 11, color: Colors.white),
                                                ),
                                              ),
                                          ],
                                        ),   // Stack
                                      ),     // Semantics
                                    ),       // SizedBox
                                  );         // Padding → return statement
                              })),           // closes (i){}, List.generate, Row
                                );             // closes SingleChildScrollView → return
                              }),              // closes LayoutBuilder builder fn
                            ),                // closes LayoutBuilder + Padding
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                              child: _BillingSelector(months: _billingMonths,
                                  onChanged: (m) => setState(() => _billingMonths = m)),
                            ),
                            Expanded(child: _ModernPlanCard(
                              key: ValueKey(plan.id), plan: plan,
                              billingMonths: _billingMonths,
                              isSubscribed: activeSub != null,
                              subscription: activeSub, pendingRequest: pending,
                            )),
                          ],
                        ),
                      );
                    },
                  );
                }

                return const SizedBox.shrink();
              },
            ),
          ]
      ),
    );
  }



  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      backgroundColor: const Color(0xFFF4F7FC),
      elevation: 0,
      scrolledUnderElevation: 0,
      titleSpacing: 16,

      title: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            /// 🔥 LOGO BOX
            Container(
              height: 38,
              width: 38,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                color: const Color(0xFFF1F3F7),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.asset(
                  'assets/images/small_logo.png',
                  fit: BoxFit.cover,
                ),
              ),
            ),

            const SizedBox(width: 12),

            /// 🔥 TITLE BLOCK
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Plans',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 18,
                    color: Color(0xFF14253C),
                  ),
                ),
                Text(
                  'Choose your subscription',
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.grey.shade500,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),

      /// 🔥 OPTIONAL ACTION (premium feel)
      // actions: [
      //   Padding(
      //     padding: const EdgeInsets.only(right: 12),
      //     child: IconButton(
      //       onPressed: () {},
      //       icon: const Icon(
      //         Icons.help_outline_rounded,
      //         color: Colors.black54,
      //       ),
      //     ),
      //   ),
      // ],
    );
  }



  Widget _buildHeader() => Align(
    alignment: Alignment.centerLeft,
    child: Text(switch (plansDesign) {
      PlansDesign.stripe => 'Upgrade your edge.',
      PlansDesign.aurora => 'Unlock your potential.',
      PlansDesign.editorial => 'Invest in your workflow.',
      PlansDesign.bento => 'Build. Test. Automate.',
    }, style: TextStyle(fontSize: _editorial ? 29 : 25,
        fontFamily: _editorial ? 'serif' : null,
        fontWeight: _editorial ? FontWeight.w400 : FontWeight.w800,
        color: const Color(0xFF14253C), letterSpacing: -.8)),
  );

  Widget _miniStat(String title, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        /// 🔥 VALUE
        Text(
          value,
          style: const TextStyle(
            color: Color(0xFF14253C),
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),

        const SizedBox(height: 2),

        /// 🔥 LABEL
        Text(
          title,
          style: TextStyle(
            color: const Color(0xFF52647B),
            fontSize: 11,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

// class _ModernPlanCard extends StatelessWidget {
//   const _ModernPlanCard({
//     required this.plan,
//     required this.isSubscribed,
//   });
//
//   final SubscriptionPlan plan;
//   final bool isSubscribed;
//
//   String _formatPrice(int paise) {
//     // final rupees = paise / 100;
//     // return '₹${rupees.toStringAsFixed(rupees.truncateToDouble() == rupees ? 0 : 2)}';
//     return '₹${paise}';
//   }
//
//   @override
//   Widget build(BuildContext context) {
//     final price = plan.pricing.oneMonth;
//
//     const primary = Color(0xFF059669); // 🔥 Emerald
//     const accent = Color(0xFF10B981);
//
//     return AnimatedContainer(
//       duration: const Duration(milliseconds: 300),
//       padding: const EdgeInsets.all(20),
//       decoration: BoxDecoration(
//         borderRadius: BorderRadius.circular(26),
//
//         /// 🔥 Glass + Gradient feel
//         gradient: LinearGradient(
//           colors: isSubscribed
//               ? [
//             const Color(0xFF087F83),
//             const Color(0xFF3467B5),
//           ]
//               : [
//             Colors.white,
//             const Color(0xFFF6F7FF),
//           ],
//           begin: Alignment.topLeft,
//           end: Alignment.bottomRight,
//         ),
//
//         boxShadow: [
//           BoxShadow(
//             color: isSubscribed
//                 ? const Color(0xFF087F83).withOpacity(0.35)
//                 : Colors.black.withOpacity(0.08),
//             blurRadius: 25,
//             offset: const Offset(0, 12),
//           ),
//         ],
//       ),
//
//       child: Column(
//         crossAxisAlignment: CrossAxisAlignment.start,
//         children: [
//           /// 🔥 HEADER
//           Row(
//             children: [
//               Expanded(
//                 child: Text(
//                   plan.name,
//                   style: const TextStyle(
//                     fontSize: 18,
//                     fontWeight: FontWeight.w700,
//                   ),
//                 ),
//               ),
//               if (isSubscribed)
//                 Container(
//                   padding:
//                   const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
//                   decoration: BoxDecoration(
//                     gradient: const LinearGradient(
//                       colors: [primary, accent],
//                     ),
//                     borderRadius: BorderRadius.circular(20),
//                   ),
//                   child: Row(
//                     mainAxisSize: MainAxisSize.min,
//                     children: const [
//                       Icon(
//                         Icons.verified_rounded,
//                         size: 14,
//                         color: Colors.white,
//                       ),
//                       SizedBox(width: 4),
//                       Text(
//                         "ACTIVE",
//                         style: TextStyle(
//                           fontSize: 11,
//                           fontWeight: FontWeight.w700,
//                           letterSpacing: 0.6,
//                           color: Colors.white,
//                         ),
//                       ),
//                     ],
//                   ),
//                 ),
//             ],
//           ),
//
//           const SizedBox(height: 14),
//
//           /// 🔥 PRICE
//           Row(
//             crossAxisAlignment: CrossAxisAlignment.end,
//             children: [
//               Text(
//                 _formatPrice(price),
//                 style: const TextStyle(
//                   fontSize: 26,
//                   fontWeight: FontWeight.bold,
//                   color: primary,
//                 ),
//               ),
//               const SizedBox(width: 6),
//               const Text(
//                 "/month",
//                 style: TextStyle(
//                   fontSize: 13,
//                   color: Colors.black45,
//                 ),
//               ),
//             ],
//           ),
//
//           const SizedBox(height: 16),
//
//           /// 🔥 FEATURES
//           ...plan.features.map(
//                 (f) => Padding(
//               padding: const EdgeInsets.only(bottom: 10),
//               child: Row(
//                 children: [
//                   const Icon(
//                     Icons.check_circle,
//                     size: 18,
//                     color: primary,
//                   ),
//                   const SizedBox(width: 8),
//                   Expanded(
//                     child: Text(
//                       f,
//                       style: const TextStyle(fontSize: 14),
//                     ),
//                   ),
//                 ],
//               ),
//             ),
//           ),
//
//           const SizedBox(height: 18),
//
//           /// 🔥 BUTTON
//           SizedBox(
//             width: double.infinity,
//             height: 48,
//             child: isSubscribed
//                 ? OutlinedButton(
//               style: OutlinedButton.styleFrom(
//                 side: const BorderSide(color: primary),
//                 shape: RoundedRectangleBorder(
//                   borderRadius: BorderRadius.circular(14),
//                 ),
//               ),
//               onPressed: () => context
//                   .read<SubscriptionCubit>()
//                   .cancel(plan.id),
//               child: const Text(
//                 "Cancel Subscription",
//                 style: TextStyle(
//                   color: primary,
//                   fontWeight: FontWeight.w600,
//                 ),
//               ),
//             )
//                 : ElevatedButton(
//               style: ElevatedButton.styleFrom(
//                 backgroundColor: primary,
//                 shape: RoundedRectangleBorder(
//                   borderRadius: BorderRadius.circular(14),
//                 ),
//               ),
//               onPressed: () => context
//                   .read<SubscriptionCubit>()
//                   .subscribe(
//                 plan.id,
//                 DateTime.now()
//                     .add(const Duration(days: 30)),
//               ),
//               child: const Text(
//                 "Subscribe",
//                 style: TextStyle(
//                   fontWeight: FontWeight.w600,
//                   color: Colors.white,
//                 ),
//               ),
//             ),
//           ),
//         ],
//       ),
//     );
//   }
// }

class _ModernPlanCard extends StatefulWidget {
  const _ModernPlanCard({
    super.key,
    required this.billingMonths,
    required this.plan,
    required this.isSubscribed,
    this.subscription,
    this.pendingRequest,
  });

  final int billingMonths;
  final SubscriptionPlan plan;
  final bool isSubscribed;
  final Subscription? subscription;
  final ActivationRequest? pendingRequest;

  @override
  State<_ModernPlanCard> createState() => _ModernPlanCardState();
}

class _ModernPlanCardState extends State<_ModernPlanCard> {
  bool _loading = false;
  int get _selectedDuration => widget.billingMonths;

  String _formatPrice(int p) => '₹${NumberFormat.decimalPattern('en_IN').format(p)}';

  int get _selectedPrice {
    switch (_selectedDuration) {
      case 3:  return widget.plan.pricing.threeMonth;
      case 6:  return widget.plan.pricing.sixMonth;
      case 12: return widget.plan.pricing.oneYear;
      default: return widget.plan.pricing.oneMonth;
    }
  }

  String get _durationLabel {
    switch (_selectedDuration) {
      case 3:  return '3 months';
      case 6:  return '6 months';
      case 12: return '1 year';
      default: return '1 month';
    }
  }

  Future<void> _handleAction() async {
    if (_loading || widget.pendingRequest != null) return;
    final duration = _selectedDuration;
    final durationLabel = _durationLabel;

    // Direct activation — no payment, no admin approval (temporary).
    // Later this will open the activation-request sheet for admin approval.
    setState(() => _loading = true);
    try {
      await context
          .read<SubscriptionCubit>()
          .subscribe(widget.plan.id, durationMonths: duration);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
                '${widget.plan.name} activated for $durationLabel 🎉'),
            backgroundColor: const Color(0xFF087F83),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString()), backgroundColor: Colors.red),
        );
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  /// Cancel the active subscription for this plan (direct, temporary model).
  Future<void> _cancel() async {
    if (_loading) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Cancel plan?',
            style: TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF14253C))),
        content: Text(
          'Your ${widget.plan.name} subscription will be cancelled immediately. '
          'Deployed strategies and plan limits will stop working.',
          style: const TextStyle(color: Color(0xFF52647B), height: 1.4),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Keep plan', style: TextStyle(color: Color(0xFF52647B)))),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Cancel plan',
                style: TextStyle(color: Color(0xFFDC2626), fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _loading = true);
    try {
      await context.read<SubscriptionCubit>().cancel(widget.plan.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${widget.plan.name} cancelled'),
            backgroundColor: const Color(0xFF52647B),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString()), backgroundColor: Colors.red),
        );
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  /// Direct renewal (temporary — no admin approval): extends the current
  /// subscription by the selected duration from the existing expiry date
  /// (or from now when already expired).
  Future<void> _renew() async {
    if (_loading || widget.pendingRequest != null) return;
    final duration = _selectedDuration;
    setState(() => _loading = true);
    try {
      final current = widget.subscription?.expiryDate ?? DateTime.now();
      final base = current.isAfter(DateTime.now()) ? current : DateTime.now();
      final lastDay = DateTime(base.year, base.month + duration + 1, 0).day;
      final expiry =
      DateTime(base.year, base.month + duration, base.day.clamp(1, lastDay).toInt(), base.hour, base.minute, base.second, base.millisecond, base.microsecond);
      await context
          .read<SubscriptionCubit>()
          .subscribeUntil(widget.plan.id, expiry);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content:
            Text('${widget.plan.name} renewed until ${expiry.day}/${expiry.month} 🎉'),
            backgroundColor: const Color(0xFF087F83),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString()), backgroundColor: Colors.red),
        );
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final primary = _accent;

    final isActive = widget.isSubscribed;

    final features = widget.plan.features.toList();
    final pending = widget.pendingRequest;
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(_aurora ? 20 : 16, 2, _aurora ? 20 : 16, 12),
            child: Column(children: [
              if (_aurora && isActive) ...[
                _AuroraMembership(name: widget.plan.name, expiry: widget.subscription?.expiryDate),
                const SizedBox(height: 14),
              ],
              ClipRRect(
                borderRadius: BorderRadius.circular(_radius),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: _aurora ? 14 : 3, sigmaY: _aurora ? 14 : 3),
                  child: Container(
                    width: double.infinity,
                    padding: EdgeInsets.all(_aurora ? 14 : 0),
                    decoration: BoxDecoration(
                      color: _aurora ? Colors.white.withOpacity(.65) : Colors.transparent,
                      borderRadius: BorderRadius.circular(_radius),
                      border: Border.all(
                        // Active plan gets a green highlight ring.
                        color: isActive
                            ? const Color(0xFF087F59).withOpacity(_aurora ? .55 : .35)
                            : (_aurora ? Colors.white : Colors.transparent),
                        width: isActive ? 1.6 : 1,
                      ),
                    ),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Icon(Icons.layers_rounded, color: primary, size: 23),
                        const SizedBox(width: 8),
                        Expanded(child: Text(widget.plan.name, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800, color: const Color(0xFF14253C)))),
                        if (isActive) const _ActiveBadge(),
                      ]),
                      const SizedBox(height: 10),
                      _PlanPricePanel(amount: _selectedPrice, monthly: widget.plan.pricing.oneMonth,
                          months: _selectedDuration, durationLabel: _durationLabel, accent: primary),
                      const SizedBox(height: 14),
                      const Text('PLAN BENEFITS', style: TextStyle(fontSize: 10, letterSpacing: .8, fontWeight: FontWeight.w800, color: Color(0xFF52647B))),
                      const SizedBox(height: 8),
                      LayoutBuilder(builder: (context, constraints) {
                        final width = constraints.maxWidth;
                        final columns = width >= 250 && MediaQuery.textScalerOf(context).scale(14) <= 18 ? 2 : 1;
                        final tileWidth = (width - (columns - 1) * 8) / columns;
                        return Wrap(spacing: 8, runSpacing: 8, children: [
                          for (final f in features.take(4)) SizedBox(width: tileWidth,
                              child: _benefit(f, primary)),
                        ]);
                      }),
                      if (features.length > 4) ...[
                        const SizedBox(height: 6),
                        Theme(data: theme.copyWith(dividerColor: Colors.transparent),
                            child: ExpansionTile(
                              tilePadding: EdgeInsets.zero,
                              childrenPadding: const EdgeInsets.only(bottom: 4),
                              title: Text('View all ${features.length} benefits', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: primary)),
                              children: [for (final f in features.skip(4)) Padding(padding: const EdgeInsets.only(bottom: 6), child: _benefit(f, primary))],
                            )),
                      ],
                    ]),
                  ),
                ),
              ),
            ]),
          ),
        ),
        Container(
          width: double.infinity,
          margin: _aurora ? const EdgeInsets.fromLTRB(20, 4, 20, 10) : EdgeInsets.zero,
          padding: const EdgeInsets.fromLTRB(14, 11, 14, 12),
          decoration: _aurora ? BoxDecoration(
            gradient: const LinearGradient(colors: [Color(0xFAFFFFFF), Color(0xE6EAF8F5)]),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white, width: 1.5),
            boxShadow: const [BoxShadow(color: Color(0x26173A4C), blurRadius: 20, offset: Offset(0, 7))],
          ) : const BoxDecoration(color: Color(0xFFF9FCFF),
              border: Border(top: BorderSide(color: Color(0xFFD5E0ED))),
              boxShadow: [BoxShadow(color: Color(0x0D14253C), blurRadius: 12, offset: Offset(0, -3))]),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (_aurora) ...[
              Row(children: [Icon(Icons.shield_outlined, size: 17, color: primary), const SizedBox(width: 6),
                Expanded(child: Text(isActive ? 'Extend your membership' : 'Selected subscription', style: const TextStyle(fontSize: 11, color: Color(0xFF52647B), fontWeight: FontWeight.w600))),
                Text(_durationLabel, style: TextStyle(fontSize: 11, color: primary, fontWeight: FontWeight.w700)),
              ]),
              const Divider(height: 16, color: Color(0xFFD5E0ED)),
            ],
            if (isActive && !_aurora) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(
                'Active until ${widget.subscription == null ? '—' : DateFormat('dd MMM yyyy').format(widget.subscription!.expiryDate)}',
                style: const TextStyle(fontSize: 12, color: Color(0xFF087F59), fontWeight: FontWeight.w600))),
            if (pending != null)
              Container(width: double.infinity, padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: const Color(0xFFFFFBEB), borderRadius: BorderRadius.circular(12)),
                  child: Text('${isActive ? 'Renewal Pending Approval' : 'Awaiting Admin Approval'} · ${DateFormat('dd MMM').format(pending.createdAt)}',
                      textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFB45309), fontWeight: FontWeight.w600, fontSize: 12)))
            else Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                if (_aurora) const Text('Total amount', style: TextStyle(fontSize: 10, color: Color(0xFF52647B))),
                FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(_formatPrice(_selectedPrice), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Color(0xFF14253C)))),
                Text(_durationLabel, style: const TextStyle(fontSize: 11, color: Color(0xFF52647B))),
              ])),
              const SizedBox(width: 10),
              Expanded(flex: 2, child: Container(
                  decoration: _aurora ? BoxDecoration(
                    gradient: const LinearGradient(colors: [Color(0xFF087F83), Color(0xFF245F9D)]),
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: const [BoxShadow(color: Color(0x33087F83), blurRadius: 10, offset: Offset(0, 4))],
                  ) : null,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(backgroundColor: _aurora ? Colors.transparent : primary, foregroundColor: Colors.white, disabledBackgroundColor: const Color(0xFF64748B),
                        elevation: 0, minimumSize: const Size(0, 48), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(_aurora ? 12 : _radius))),
                    onPressed: _loading ? null : (isActive ? _renew : _handleAction),
                    child: _loading ? const _PlanButtonShimmer(width: 80) : Row(mainAxisAlignment: MainAxisAlignment.center, children: [Flexible(child: Text(isActive ? 'Renew Plan' : 'Activate Plan', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700))), if (_aurora) ...[const SizedBox(width: 6), const Icon(Icons.arrow_forward_rounded, size: 16)]]),
                  ))),
            ]),

            // ── Cancel button — only shown when this plan is already active ──
            if (isActive) ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFDC2626),
                    side: const BorderSide(color: Color(0xFFFECACA)),
                    minimumSize: const Size(0, 44),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(_aurora ? 12 : _radius)),
                  ),
                  onPressed: _loading ? null : _cancel,
                  icon: const Icon(Icons.cancel_outlined, size: 17),
                  label: const Text('Cancel Plan',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                ),
              ),
            ],
          ]),
        ),
      ],
    );
  }

  Widget _benefit(String text, Color accent) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
    decoration: _bento || _aurora
        ? BoxDecoration(color: Colors.white.withOpacity(.75), borderRadius: BorderRadius.circular(_radius), border: Border.all(color: accent.withOpacity(.10)))
        : const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFD5E0ED)))),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(Icons.check_rounded, size: 15, color: accent),
      const SizedBox(width: 6),
      Expanded(child: Text(text, style: const TextStyle(fontSize: 12, height: 1.35, color: Color(0xFF14253C)))),
    ]),
  );
}

// Shimmer placeholders mirror the header and the subscription card.
class _PlansSkeleton extends StatelessWidget {
  const _PlansSkeleton();
  Widget _bar(double width, double height) => Container(
    width: width, height: height,
    decoration: BoxDecoration(color: Colors.white,
        borderRadius: BorderRadius.circular(10)),
  );
  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading subscription plans',
    child: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Shimmer.fromColors(
          baseColor: const Color(0xFFD5E0ED),
          highlightColor: const Color(0xFFF8FAFC),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _bar(118, 18), const SizedBox(height: 12),
            _bar(220, 27), const SizedBox(height: 10),
            _bar(double.infinity, 14), const SizedBox(height: 35),
            _bar(180, 26), const SizedBox(height: 18),
            Row(children: List.generate(4, (_) => Expanded(child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: _bar(double.infinity, 34),
            )))),
            const SizedBox(height: 20), _bar(145, 35),
            const SizedBox(height: 22),
            ...List.generate(5, (_) => Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Row(children: [_bar(22,22), const SizedBox(width: 12),
                Expanded(child: _bar(double.infinity, 14))]),
            )),
            _bar(double.infinity, 48),
          ]),
        ),
      ),
    ),
  );
}

class _PlanButtonShimmer extends StatelessWidget {
  const _PlanButtonShimmer({required this.width});
  final double width;
  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Processing request',
    child: Shimmer.fromColors(
      baseColor: const Color(0xFF9ACCCA),
      highlightColor: Colors.white,
      child: Container(width: width, height: 14,
          decoration: BoxDecoration(color: Colors.white,
              borderRadius: BorderRadius.circular(6))),
    ),
  );
}

// Shared billing selection — applies equally to all plan cards.
class _BillingSelector extends StatelessWidget {
  const _BillingSelector({required this.months, required this.onChanged});
  final int months;
  final ValueChanged<int> onChanged;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: Colors.white.withOpacity(.65),
      border: Border.all(color: const Color(0xFFD5E0ED)),
      borderRadius: BorderRadius.circular(_radius),
    ),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        for (final d in const [(1, '1M'), (3, '3M'), (6, '6M'), (12, '1Y')])
          Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 3),
            child: Semantics(selected: months == d.$1, button: true, child: Material(
              color: months == d.$1 ? (_editorial || _aurora ? _accent : Colors.white) : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
              child: InkWell(borderRadius: BorderRadius.circular(10), onTap: () => onChanged(d.$1),
                child: Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Center(child: Text(d.$2,
                    style: TextStyle(fontWeight: FontWeight.w700, color: months == d.$1 ? (_editorial || _aurora ? Colors.white : _accent) : const Color(0xFF52647B))))),
              ),
            )),
          )),
      ]),
    ]),
  );
}

class _PlanPricePanel extends StatelessWidget {
  const _PlanPricePanel({required this.amount, required this.monthly, required this.months, required this.durationLabel, required this.accent});
  final int amount, monthly, months;
  final String durationLabel;
  final Color accent;
  String money(num value) => '₹${NumberFormat.decimalPattern('en_IN').format(value)}';
  @override
  Widget build(BuildContext context) {
    final standard = monthly * months;
    final savings = standard - amount;
    final discount = standard > 0 ? savings / standard * 100 : 0.0;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: _editorial ? null : LinearGradient(colors: [Colors.white.withOpacity(.85), accent.withOpacity(.10)], begin: Alignment.topLeft, end: Alignment.bottomRight),
        borderRadius: BorderRadius.circular(_radius),
        border: Border.all(color: accent.withOpacity(.17)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('SUBSCRIPTION PRICE', style: TextStyle(fontSize: 10, letterSpacing: .8, fontWeight: FontWeight.w700, color: Color(0xFF52647B))),
        const SizedBox(height: 8),
        if (savings > 0) Text(money(standard), style: const TextStyle(decoration: TextDecoration.lineThrough, color: Color(0xFF52647B), fontSize: 13)),
        FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
          Text(money(amount), style: TextStyle(fontSize: _editorial ? 39 : 34, fontFamily: _editorial ? 'serif' : null, fontWeight: _editorial ? FontWeight.w400 : FontWeight.w800, color: accent, letterSpacing: -1)),
          const SizedBox(width: 6),
          Text('/ $durationLabel', style: const TextStyle(fontSize: 13, color: Color(0xFF52647B))),
        ])),
        const SizedBox(height: 6),
        Text('${money((amount / months).round())}/month equivalent', style: const TextStyle(fontSize: 12, color: Color(0xFF52647B))),
        if (savings > 0) ...[
          const SizedBox(height: 10),
          Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6), decoration: BoxDecoration(color: const Color(0xFFE0F3EB), borderRadius: BorderRadius.circular(8)),
              child: Text('Save ${money(savings)} · ${discount.toStringAsFixed(1)}%', style: const TextStyle(fontSize: 12, color: Color(0xFF087F59), fontWeight: FontWeight.w700))),
        ],
      ]),
    );
  }
}


// ─────────────────────────────────────────────────────────────────────────────
// Active-plan badge — verified-check pill shown on the card header when this
// plan is the user's current, effectively active subscription.
// ─────────────────────────────────────────────────────────────────────────────
class _ActiveBadge extends StatelessWidget {
  const _ActiveBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF087F59), Color(0xFF10B981)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [
          BoxShadow(color: Color(0x26087F59), blurRadius: 8, offset: Offset(0, 3)),
        ],
      ),
      child: const Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.verified_rounded, size: 13, color: Colors.white),
        SizedBox(width: 4),
        Text('ACTIVE PLAN', style: TextStyle(fontSize: 9.5, letterSpacing: .5, color: Colors.white, fontWeight: FontWeight.w800)),
      ]),
    );
  }
}

// Premium membership banner — shown only for an effectively active plan.
class _AuroraMembership extends StatelessWidget {
  const _AuroraMembership({required this.name, required this.expiry});
  final String name;
  final DateTime? expiry;
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      gradient: const LinearGradient(colors: [Color(0xFF064C58), Color(0xFF087F83), Color(0xFF24958A)]),
      borderRadius: BorderRadius.circular(18),
      boxShadow: const [BoxShadow(color: Color(0x30086E6D), blurRadius: 16, offset: Offset(0, 6))],
    ),
    child: ClipRRect(borderRadius: BorderRadius.circular(18), child: Stack(children: [
      Positioned(right: -48, top: -53, child: IgnorePointer(child: Container(width: 175, height: 175, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white24), boxShadow: const [BoxShadow(color: Color(0x12FFFFFF), spreadRadius: 18), BoxShadow(color: Color(0x0AFFFFFF), spreadRadius: 36)])))),
      Padding(padding: const EdgeInsets.all(15), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(width: 32, height: 32, decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(10)), child: const Icon(Icons.verified_rounded, color: Colors.white, size: 20)),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('YOUR MEMBERSHIP', style: TextStyle(fontSize: 9, letterSpacing: 1, color: Color(0xFFD3F3EB))),
            Text(name, style: const TextStyle(fontSize: 18, color: Colors.white, fontWeight: FontWeight.w800)),
          ])),
          Container(padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5), decoration: BoxDecoration(color: const Color(0xFFD3F3EB), borderRadius: BorderRadius.circular(6)), child: const Text('ACTIVE', style: TextStyle(fontSize: 10, color: Color(0xFF075D52), fontWeight: FontWeight.w800))),
        ]),
        const SizedBox(height: 12),
        Row(children: [Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('VALID UNTIL', style: TextStyle(fontSize: 9, color: Color(0xFFD3F3EB), letterSpacing: 1)),
          const SizedBox(height: 3),
          Text(expiry == null ? '—' : DateFormat('dd MMM yyyy').format(expiry!), style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700)),
        ])), const Icon(Icons.workspace_premium_outlined, color: Color(0xFFC6F4E8), size: 30)]),
      ])),
    ])),
  );
}
