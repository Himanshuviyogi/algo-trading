import 'package:flutter/material.dart';
import 'package:shimmer/shimmer.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../blocs/auth_bloc.dart';
import '../cubits/broker_cubit.dart';
import '../cubits/dashboard_cubit.dart';
import '../cubits/live_price_cubit.dart';
import '../repositories/dashboard_repository.dart';
import '../utils/app_theme.dart';
import '../widgets/animated_market_strip.dart';

// ─────────────────────────────────────────────────────────────────────────────
//  Design tokens — light glass theme
// ─────────────────────────────────────────────────────────────────────────────

// ─────────────────────────────────────────────────────────────────────────────
//  Design tokens — local dashboard palette; shared numeral typography retained.
//  To retheme this dashboard, adjust the colors below.
// ─────────────────────────────────────────────────────────────────────────────

abstract final class _DT {
  // Surfaces
  static const bg       = Color(0xFFF4F7FC);
  static const surface  = Color(0xFFFFFFFF);
  static const surface2 = Color(0xFFE8EEF7);
  static const ink      = Color(0xFF18304D);
  static const divider  = Color(0xFFD5E0ED);

  // Brand
  static const primary  = Color(0xFF087F83);

  // Live signal
  static const signal   = Color(0xFF087F83);

  // Semantic
  static const profit   = Color(0xFF087F59);
  static const loss     = Color(0xFFC43853);
  static const warning  = Color(0xFFA36308);
  static const info     = Color(0xFF3467B5);

  // Text
  static const t1       = Color(0xFF14253C);
  static const t2       = Color(0xFF52647B);
  static const t3       = Color(0xFF64748B);
  static const onInk1   = Color(0xFF14253C);
  static const onInk2   = Color(0xFF52647B);

  // Corner radii
  static const r14 = AppColors.r14;
  static const r24 = AppColors.r24;

  // Tabular-figures numeral style
  static TextStyle numeral({
    required double size,
    required FontWeight weight,
    required Color color,
    double letterSpacing = -0.4,
  }) => AppColors.numeral(
    size: size, weight: weight, color: color, letterSpacing: letterSpacing,
  );
}

// ─────────────────────────────────────────────────────────────────────────────
//  HomeDashboardScreen
// ─────────────────────────────────────────────────────────────────────────────

class HomeDashboardScreen extends StatelessWidget {
  const HomeDashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final authState = context.read<AuthBloc>().state;
    final uid = authState is AuthAuthenticated ? authState.uid : '';
    return BlocProvider<DashboardCubit>(
      create: (ctx) => DashboardCubit(
        repository: ctx.read<DashboardRepository>(),
        userId: uid,
      )..load(),
      child: const _HomeDashboardView(),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  _HomeDashboardView
// ─────────────────────────────────────────────────────────────────────────────

class _HomeDashboardView extends StatefulWidget {
  const _HomeDashboardView();

  @override
  State<_HomeDashboardView> createState() => _HomeDashboardViewState();
}

class _HomeDashboardViewState extends State<_HomeDashboardView>
    with TickerProviderStateMixin {

  // ── UI-only state ──────────────────────────────────────────────────────────
  bool _brokerBannerDismissed = false;
  bool _hidePnl = false;

  // ── Enter animation ────────────────────────────────────────────────────────
  late AnimationController _enterCtrl;
  late Animation<double> _enterAnim;

  @override
  void initState() {
    super.initState();
    _enterCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );
    _enterAnim = CurvedAnimation(parent: _enterCtrl, curve: Curves.easeOutCubic);
    _enterCtrl.forward();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<LivePriceCubit>().subscribe(const [
        'NIFTY', 'BANKNIFTY', 'SENSEX', 'RELIANCE', 'TCS',
        'HDFCBANK', 'INFY', 'SBIN', 'ICICIBANK', 'GOLD',
        'CRUDEOIL', 'USDINR',
      ]);
    });
  }

  @override
  void dispose() {
    _enterCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    context.watch<AuthBloc>().state;
    return BlocBuilder<DashboardCubit, DashboardState>(
      builder: (context, dashboard) {
        final statsReady = dashboard.stats is StatsReady;
        final statsLoading = dashboard.stats is StatsLoading;
        final statsUnavailable = dashboard.stats is StatsUnavailable;
        final stats = statsReady
            ? (dashboard.stats as StatsReady).stats
            : AlgoStats.empty;

        return Scaffold(
          backgroundColor: _DT.bg,
          body: _DashboardBackdrop(
            child: FadeTransition(
              opacity: _enterAnim,
              child: RefreshIndicator(
                color: _DT.primary,
                backgroundColor: _DT.surface,
                onRefresh: () async =>
                    context.read<DashboardCubit>().refresh(),
                child: CustomScrollView(
                  physics: const BouncingScrollPhysics(
                    parent: AlwaysScrollableScrollPhysics(),
                  ),
                  slivers: [
                    // ── App Bar ───────────────────────────────────────────
                    _DashboardAppBar(
                      unreadCount: dashboard.unreadNotifications,
                      onMarketTap:        () => context.push('/market'),
                      onPlansTap:         () => context.push('/plans'),
                      onNotificationsTap: () => context.push('/notifications'),
                    ),

                    // ── Market Ticker Strip ───────────────────────────────
                    SliverToBoxAdapter(
                      child: _TickerWrapper(child: const AnimatedMarketStrip()),
                    ),

                    // ── Body content ──────────────────────────────────────
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            BlocConsumer<BrokerCubit, BrokerState>(
                              listenWhen: (prev, curr) {
                                // Reset dismiss flag when the selected broker
                                // or its connection state changes. Uses
                                // intendedActiveBroker so a selected-but-expired
                                // broker also triggers a banner refresh.
                                if (prev is BrokerLoaded && curr is BrokerLoaded) {
                                  final prevBroker = prev.intendedActiveBroker;
                                  final currBroker = curr.intendedActiveBroker;
                                  if (prevBroker?.brokerId != currBroker?.brokerId ||
                                      prevBroker?.isConnected != currBroker?.isConnected ||
                                      prevBroker?.wasTokenExpired != currBroker?.wasTokenExpired ||
                                      prevBroker?.isTokenExpired != currBroker?.isTokenExpired) {
                                    return true;
                                  }
                                }
                                return false;
                              },
                              listener: (context, state) {
                                // Reset dismiss when broker state changes
                                if (_brokerBannerDismissed) {
                                  setState(() => _brokerBannerDismissed = false);
                                }
                              },
                              builder: (context, state) {
                                final loaded = state is BrokerLoaded;
                                // Use intendedActiveBroker (the broker the user
                                // selected, even if expired) so the warning
                                // branches below are reachable when the
                                // selected broker's session has expired — the
                                // strict activeBroker getter returns null in
                                // that case, which would hide the banner.
                                final activeBroker = loaded
                                    ? (state as BrokerLoaded).intendedActiveBroker
                                    : null;
                                final isConnectedAndValid = activeBroker != null &&
                                    activeBroker.isConnected &&
                                    !activeBroker.isTokenExpired &&
                                    !activeBroker.wasTokenExpired;

                                // Determine whether a warning banner is needed
                                String? bannerMessage;
                                if (!_brokerBannerDismissed && activeBroker != null) {
                                  if (!activeBroker.isConnected && activeBroker.wasTokenExpired) {
                                    bannerMessage =
                                        '${activeBroker.displayName} session expired — tap to reconnect';
                                  } else if (activeBroker.isTokenExpired) {
                                    bannerMessage =
                                        '${activeBroker.displayName} session expires soon — tap to reconnect';
                                  } else if (!activeBroker.isConnected) {
                                    bannerMessage =
                                        '${activeBroker.displayName} is disconnected — tap to reconnect';
                                  }
                                }
                                // Non-null only when a banner is showing — the
                                // banner's Reconnect handler uses this without a
                                // null check.
                                final bannerBroker = bannerMessage != null
                                    ? activeBroker!
                                    : null;

                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(children: [
                                      const Expanded(
                                          child: Text('Trading dashboard',
                                              style: TextStyle(
                                                  fontSize: 16,
                                                  fontWeight: FontWeight.w800,
                                                  color: _DT.t1))),
                                      if (isConnectedAndValid)
                                        TextButton.icon(
                                          onPressed: () =>
                                              context.push('/broker-setup'),
                                          icon: const Icon(
                                              Icons.check_circle_outline,
                                              size: 15,
                                              color: _DT.profit),
                                          label: const Text('Connected',
                                              style: TextStyle(
                                                  fontSize: 11,
                                                  color: _DT.profit)),
                                        ),
                                      if (!loaded)
                                        TextButton.icon(
                                          onPressed: () =>
                                              context.push('/broker-setup'),
                                          icon: const Icon(Icons.link_rounded,
                                              size: 15, color: _DT.t2),
                                          label: const Text('Broker status',
                                              style: TextStyle(
                                                  fontSize: 11,
                                                  color: _DT.t2)),
                                        ),
                                      if (loaded && activeBroker == null)
                                        TextButton.icon(
                                          onPressed: () =>
                                              context.push('/broker-setup'),
                                          icon: const Icon(Icons.link_rounded,
                                              size: 15, color: _DT.t2),
                                          label: const Text('Set up broker',
                                              style: TextStyle(
                                                  fontSize: 11,
                                                  color: _DT.t2)),
                                        ),
                                    ]),
                                    if (bannerMessage != null) ...[
                                      const SizedBox(height: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 12, vertical: 10),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFFFFBEB),
                                          borderRadius: BorderRadius.circular(10),
                                          border: Border.all(
                                              color: const Color(0xFFFBBF24)),
                                        ),
                                        child: Row(children: [
                                          const Icon(Icons.warning_amber_rounded,
                                              size: 18,
                                              color: Color(0xFFD97706)),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              bannerMessage,
                                              style: const TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w600,
                                                  color: Color(0xFF92400E),
                                                  height: 1.3),
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          GestureDetector(
                                            onTap: () => context.push(
                                                '/broker-setup?broker=${bannerBroker!.brokerId}'),
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 10,
                                                      vertical: 5),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFFD97706),
                                                borderRadius:
                                                    BorderRadius.circular(7),
                                              ),
                                              child: const Text('Reconnect',
                                                  style: TextStyle(
                                                      fontSize: 11,
                                                      fontWeight: FontWeight.w700,
                                                      color: Colors.white)),
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          GestureDetector(
                                            onTap: () => setState(
                                                () => _brokerBannerDismissed =
                                                    true),
                                            child: const Padding(
                                              padding: EdgeInsets.all(4),
                                              child: Icon(Icons.close_rounded,
                                                  size: 15,
                                                  color: Color(0xFF92400E)),
                                            ),
                                          ),
                                        ]),
                                      ),
                                    ],
                                  ],
                                );
                              },
                            ),
                            const SizedBox(height: 4),
                            _BentoHero(
                              today: stats.todayPnl,
                              overall: stats.overallPnl,
                              loading: statsLoading,
                              unavailable: statsUnavailable,
                              hidden: _hidePnl,
                              onVisibility: () =>
                                  setState(() => _hidePnl = !_hidePnl),
                              onPositions: () =>
                                  context.go('/home/positions'),
                            ),
                            const SizedBox(height: 8),
                            Row(children: [
                              Expanded(
                                  child: _BentoMetric(
                                      label: 'Strategies',
                                      value: statsLoading || statsUnavailable
                                          ? '—'
                                          : '${stats.deployedStrategies}',
                                      detail: statsLoading
                                          ? 'Loading'
                                          : statsUnavailable
                                              ? 'Unavailable'
                                              : '${stats.activeBots} active bots',
                                      icon: Icons.auto_graph_rounded,
                                      onTap: () =>
                                          context.go('/home/strategies'))),
                              const SizedBox(width: 8),
                              Expanded(
                                  child: _BentoMetric(
                                      label: 'Positions',
                                      value: '${dashboard.openPositions}',
                                      detail: 'Open positions',
                                      icon: Icons
                                          .account_balance_wallet_rounded,
                                      onTap: () =>
                                          context.go('/home/positions'))),
                            ]),
                            const SizedBox(height: 16),
                            const Text('Trading toolkit',
                                style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800,
                                    color: _DT.t1)),
                            const SizedBox(height: 8),
                            LayoutBuilder(builder: (context, c) {
                              final items =
                                  <(String, IconData, VoidCallback)>[
                                ('Orders', Icons.receipt_long_rounded,
                                    () => context.go('/home/orders')),
                                ('Plans', Icons.workspace_premium_rounded,
                                    () => context.push('/plans')),
                              ];
                              final cols = c.maxWidth >= 600
                                  ? 3
                                  : c.maxWidth < 250
                                      ? 1
                                      : 2;
                              return Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    for (final item in items)
                                      SizedBox(
                                          width: (c.maxWidth -
                                                  (cols - 1) * 8) /
                                              cols,
                                          child: _BentoTool(
                                              label: item.$1,
                                              icon: item.$2,
                                              onTap: item.$3)),
                                  ]);
                            }),
                            const SizedBox(height: 16),
                            const SizedBox(height: 16),
                            const Text(
                              'Trading activity',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: _DT.t1,
                                letterSpacing: -0.3,
                              ),
                            ),
                            const SizedBox(height: 14),

                            // ── Strategies ────────────────────────────────
                            _SectionLabel(
                              icon: Icons.auto_graph_rounded,
                              iconColor: _DT.primary,
                              title: 'Strategies',
                              actionLabel: 'View all',
                              onAction: () => context.go('/home/strategies'),
                            ),
                            const SizedBox(height: 8),
                            _StrategyOverviewSection(
                              availability: dashboard.strategies,
                            ),
                            const SizedBox(height: 18),

                            // ── Recent trades ─────────────────────────────
                            _SectionLabel(
                              icon: Icons.receipt_long_rounded,
                              iconColor: _DT.info,
                              title: 'Recent trades',
                              actionLabel: 'View all',
                              onAction: () => context.go('/home/orders'),
                            ),
                            const SizedBox(height: 8),
                            _RecentTradesSection(
                              availability: dashboard.trades,
                            ),
                            const SizedBox(height: 18),

                            // ── Market Snapshot ───────────────────────────
                            _SectionLabel(
                              icon: Icons.candlestick_chart_rounded,
                              iconColor: _DT.info,
                              title: 'Market snapshot',
                              actionLabel: 'All markets',
                              onAction: () => context.push('/market'),
                            ),
                            const SizedBox(height: 10),
                            const _MarketSnapshot(),
                            const SizedBox(height: 26),

                            SizedBox(
                                height:
                                    MediaQuery.of(context).padding.bottom +
                                        96),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  App Bar
// ─────────────────────────────────────────────────────────────────────────────

class _DashboardAppBar extends StatelessWidget {
  const _DashboardAppBar({
    required this.unreadCount,
    required this.onMarketTap,
    required this.onPlansTap,
    required this.onNotificationsTap,
  });
  final int unreadCount;
  final VoidCallback onMarketTap;
  final VoidCallback onPlansTap;
  final VoidCallback onNotificationsTap;

  @override
  Widget build(BuildContext context) {
    return SliverAppBar(
      backgroundColor: _DT.bg.withValues(alpha: 0.88),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      floating: false,
      pinned: true,
      titleSpacing: 16,
      title: Row(
        children: [
          Container(
            height: 38, width: 38,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFFD8EDFA), Color(0xFFDDF5F0)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(11),
              boxShadow: [
                BoxShadow(
                  color: _DT.primary.withValues(alpha: 0.35),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(11),
              child: Image.asset('assets/images/small_logo.png', fit: BoxFit.cover),
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Algo Trader',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: _DT.t1,
                  letterSpacing: -0.4,
                  height: 1.1,
                ),
              ),
              Row(children: [
                _PulseDot(color: _DT.signal),
                const SizedBox(width: 5),
                const Text(
                  'Trading workspace',
                  style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: _DT.t2),
                ),
              ]),
            ],
          ),
        ],
      ),
      actions: [
        _NotificationBell(unreadCount: unreadCount, onTap: onNotificationsTap),
        const SizedBox(width: 8),
        _GlossySubscriptionButton(onTap: onPlansTap),
        const SizedBox(width: 16),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Notification bell — count supplied by DashboardCubit, no Firestore here
// ─────────────────────────────────────────────────────────────────────────────

class _NotificationBell extends StatelessWidget {
  const _NotificationBell({required this.unreadCount, required this.onTap});
  final int unreadCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          _FrostedCard(
            height: 36, width: 36,
            decoration: BoxDecoration(
              color: unreadCount > 0
                  ? const Color(0xFF6366F1).withValues(alpha: 0.08)
                  : _DT.surface.withValues(alpha: 0.62),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: unreadCount > 0
                    ? const Color(0xFF6366F1).withValues(alpha: 0.35)
                    : _DT.divider,
                width: 1,
              ),
            ),
            child: Icon(
              unreadCount > 0
                  ? Icons.notifications_rounded
                  : Icons.notifications_outlined,
              color: unreadCount > 0 ? const Color(0xFF6366F1) : _DT.t1,
              size: 17,
            ),
          ),
          if (unreadCount > 0)
            Positioned(
              top: -4,
              right: -4,
              child: Container(
                constraints:
                    const BoxConstraints(minWidth: 16, minHeight: 16),
                padding: const EdgeInsets.symmetric(horizontal: 4),
                decoration: const BoxDecoration(
                  color: Color(0xFFEF4444),
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: Text(
                    unreadCount > 9 ? '9+' : '$unreadCount',
                    style: const TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                      height: 1.2,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Glossy subscription button
// ─────────────────────────────────────────────────────────────────────────────

class _GlossySubscriptionButton extends StatelessWidget {
  const _GlossySubscriptionButton({required this.onTap});
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap, borderRadius: BorderRadius.circular(9),
    child: Container(height: 40, padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFFFFF9EC), Color(0xFFF1DFB4)]),
            border: Border.all(color: const Color(0xFFE8D4A0)), borderRadius: BorderRadius.circular(9)),
        child: const Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.workspace_premium_rounded, size: 15, color: Color(0xFF896225)),
          SizedBox(width: 4), Text('PRO', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF896225))),
        ])),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
//  Ticker strip wrapper
// ─────────────────────────────────────────────────────────────────────────────

class _TickerWrapper extends StatelessWidget {
  const _TickerWrapper({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        // color: _DT.surface,
        border: Border(
          top: BorderSide(color: _DT.divider, width: 1),
          bottom: BorderSide(color: _DT.divider, width: 1),
        ),
      ),
      child: child,
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Hero P&L Card — the one bold moment: flat ink surface, ledger-style
//  numerals, a slim signal-colored rule instead of a glow/gradient wash.
// ─────────────────────────────────────────────────────────────────────────────

String _bentoMoney(double value) {
  if (!value.isFinite) return '—';
  final parts = value.abs().toStringAsFixed(2).split('.');
  var whole = parts.first;
  final groups = <String>[];
  if (whole.length > 3) {
    groups.insert(0, whole.substring(whole.length - 3));
    whole = whole.substring(0, whole.length - 3);
    while (whole.length > 2) {
      groups.insert(0, whole.substring(whole.length - 2));
      whole = whole.substring(0, whole.length - 2);
    }
  }
  groups.insert(0, whole);
  return '${value < 0 ? '−' : value > 0 ? '+' : ''}₹${groups.join(',')}.${parts.last}';
}

BoxDecoration _bentoSurface() => BoxDecoration(
  gradient: const LinearGradient(colors: [Color(0xFCFFFFFF), Color(0xE9EDF6F8)],
      begin: Alignment.topLeft, end: Alignment.bottomRight),
  border: Border.all(color: const Color(0xFFD5E3E8)), borderRadius: BorderRadius.circular(11),
);

class _BentoHero extends StatelessWidget {
  const _BentoHero({required this.today, required this.overall, required this.loading,
    required this.hidden, required this.unavailable, required this.onVisibility, required this.onPositions});
  final double today, overall;
  final bool loading, hidden, unavailable;
  final VoidCallback onVisibility, onPositions;
  Color _tone(double v) => v < 0 ? const Color(0xFFFFD2D8) : const Color(0xFFB5F5DF);
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
    decoration: BoxDecoration(borderRadius: BorderRadius.circular(13),
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
            colors: [Color(0xFF073F50), Color(0xFF087F83), Color(0xFF32659D)], stops: [0, .55, 1]),
        boxShadow: const [BoxShadow(color: Color(0x20087F83), blurRadius: 12, offset: Offset(0, 4))]),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        const Text("Today's P&L", style: TextStyle(color: Color(0xFFD3EDEB), fontSize: 11)),
        IconButton(tooltip: hidden ? 'Show P&L' : 'Hide P&L', onPressed: onVisibility,
            icon: Icon(hidden ? Icons.visibility_off_outlined : Icons.visibility_outlined, color: Colors.white70, size: 18)),
        const Spacer(),
        Flexible(child: TextButton(onPressed: onPositions, child: const Text('View positions ↗',
            style: TextStyle(color: Colors.white, fontSize: 10)))),
      ]),
      if (loading) const Row(children: [Expanded(child: _ShimmerBox(height: 26, radius: 5, dark: true)),
        SizedBox(width: 12), Expanded(child: _ShimmerBox(height: 26, radius: 5, dark: true))])
      else Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Expanded(flex: 5, child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
            child: Text(unavailable ? '—' : hidden ? '₹ •••••' : _bentoMoney(today),
                style: _DT.numeral(size: 28, weight: FontWeight.w800, color: _tone(today))))),
        Container(width: 1, height: 30, margin: const EdgeInsets.symmetric(horizontal: 10), color: Colors.white24),
        Expanded(flex: 4, child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          const Text('Overall P&L', style: TextStyle(color: Color(0xFFD3EDEB), fontSize: 10)),
          const SizedBox(height: 4),
          FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight,
              child: Text(unavailable ? '—' : hidden ? '₹ •••••' : _bentoMoney(overall),
                  style: _DT.numeral(size: 16, weight: FontWeight.w700, color: _tone(overall)))),
        ])),
      ]),
      const SizedBox(height: 10), const Divider(height: 1, color: Colors.white24), const SizedBox(height: 8),
      const Text('Platform statistics', style: TextStyle(color: Color(0xFFD3EDEB), fontSize: 10)),
    ]),
  );
}

class _BentoMetric extends StatelessWidget {
  const _BentoMetric({required this.label, required this.value, required this.detail, required this.icon, required this.onTap});
  final String label, value, detail;
  final IconData icon;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Material(color: Colors.transparent,
      child: InkWell(onTap: onTap, borderRadius: BorderRadius.circular(11),
          child: Ink(decoration: _bentoSurface(), padding: const EdgeInsets.all(10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [Icon(icon, size: 16, color: _DT.primary), const SizedBox(width: 5),
                  Expanded(child: Text(label, style: const TextStyle(fontSize: 11, color: _DT.t2), maxLines: 1, overflow: TextOverflow.ellipsis)),
                  const Icon(Icons.north_east_rounded, size: 13, color: _DT.primary)]),
                const SizedBox(height: 7), Row(children: [Text(value, style: _DT.numeral(size: 23, weight: FontWeight.w800, color: _DT.t1)),
                  const SizedBox(width: 7), Expanded(child: Text(detail, style: const TextStyle(fontSize: 10, color: _DT.t2)))]),
              ]))));
}

class _BentoTool extends StatelessWidget {
  const _BentoTool({required this.label, required this.icon, required this.onTap});
  final String label; final IconData icon; final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Material(color: Colors.transparent,
      child: InkWell(onTap: onTap, borderRadius: BorderRadius.circular(10),
          child: Ink(decoration: _bentoSurface(), padding: const EdgeInsets.all(9),
              child: Row(children: [Container(width: 30, height: 30, decoration: BoxDecoration(
                  color: const Color(0xFFE1EFF0), borderRadius: BorderRadius.circular(7)),
                  child: Icon(icon, size: 18, color: _DT.primary)), const SizedBox(width: 7),
                Expanded(child: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _DT.t1))),
                const Icon(Icons.chevron_right_rounded, size: 14, color: _DT.t3)]))));
}


// ─────────────────────────────────────────────────────────────────────────────
//  Market Snapshot — horizontal scrolling chip cards
// ─────────────────────────────────────────────────────────────────────────────

const List<(String, String)> _kSnapSymbols = [
  ('NIFTY', 'Nifty 50'),
  ('BANKNIFTY', 'Bank Nifty'),
  ('SENSEX', 'Sensex'),
  ('RELIANCE', 'Reliance'),
  ('TCS', 'TCS'),
  ('HDFCBANK', 'HDFC Bank'),
  ('INFY', 'Infosys'),
  ('SBIN', 'SBI'),
  ('ICICIBANK', 'ICICI Bank'),
  ('GOLD', 'Gold'),
  ('CRUDEOIL', 'Crude Oil'),
  ('USDINR', 'USD/INR'),
];



class _MarketSnapshot extends StatefulWidget {
  const _MarketSnapshot();

  @override
  State<_MarketSnapshot> createState() =>
      _MarketSnapshotState();
}

class _MarketSnapshotState extends State<_MarketSnapshot> {
  bool _expanded = false;

  static const int _initialCount = 10;

  // ─────────────────────────────────────────────
  // Indian currency formatting
  // ─────────────────────────────────────────────

  String _formatPrice(double value) {
    if (!value.isFinite) return '—';

    final parts = value.abs().toStringAsFixed(2).split('.');
    final whole = parts[0];

    if (whole.length <= 3) {
      return '${value < 0 ? '−' : ''}₹$whole.${parts[1]}';
    }

    final lastThree = whole.substring(whole.length - 3);

    String remaining = whole.substring(
      0,
      whole.length - 3,
    );

    final groups = <String>[];

    while (remaining.length > 2) {
      groups.insert(
        0,
        remaining.substring(remaining.length - 2),
      );

      remaining = remaining.substring(
        0,
        remaining.length - 2,
      );
    }

    if (remaining.isNotEmpty) {
      groups.insert(0, remaining);
    }

    return '${value < 0 ? '−' : ''}'
        '₹${groups.join(',')},$lastThree.${parts[1]}';
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<LivePriceCubit, LivePriceState>(
      buildWhen: (previous, current) {
        for (final (sym, _) in _kSnapSymbols) {
          final oldTick = previous.prices[sym];
          final newTick = current.prices[sym];

          if (oldTick?.ltp != newTick?.ltp ||
              oldTick?.changePercent !=
                  newTick?.changePercent) {
            return true;
          }
        }

        return false;
      },

      builder: (context, state) {
        final total = _kSnapSymbols.length;

        final visibleCount = _expanded
            ? total
            : total > _initialCount
            ? _initialCount
            : total;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,

          children: [

            // ── Animated instrument list ──────

            AnimatedSize(
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeInOutCubic,
              alignment: Alignment.topCenter,

              child: Column(
                children: [
                  for (var i = 0; i < visibleCount; i++)
                    Padding(
                      key: ValueKey(_kSnapSymbols[i].$1),

                      padding: EdgeInsets.only(
                        bottom: i == visibleCount - 1 ? 0 : 7,
                      ),

                      child: Builder(
                        builder: (context) {
                          final (sym, label) =
                          _kSnapSymbols[i];

                          final tick = state.prices[sym];

                          return _FrostEliteMarketCard(
                            symbol: sym,
                            label: label,
                            price: tick?.ltp,
                            formattedPrice: tick == null
                                ? '—'
                                : _formatPrice(
                              tick.ltp.toDouble(),
                            ),
                            changePercent:
                            tick?.changePercent,

                            onTap: () =>
                                context.push('/chart/$sym'),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),

            // ── Expand / collapse action ──────

            if (total > _initialCount) ...[
              const SizedBox(height: 9),

              Material(
                color: Colors.transparent,
                borderRadius: BorderRadius.circular(8),

                child: InkWell(
                  borderRadius: BorderRadius.circular(8),

                  onTap: () {
                    setState(() {
                      _expanded = !_expanded;
                    });
                  },

                  child: Ink(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 11,
                    ),

                    decoration: BoxDecoration(
                      color: const Color(0x80FFFFFF),

                      borderRadius:
                      BorderRadius.circular(8),

                      border: Border.all(
                        color: const Color(0xE6FFFFFF),
                      ),
                    ),

                    child: Row(
                      mainAxisAlignment:
                      MainAxisAlignment.center,

                      children: [
                        Text(
                          _expanded
                              ? 'Show less'
                              : 'View all $total instruments',

                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: _DT.primary,
                          ),
                        ),

                        const SizedBox(width: 5),

                        AnimatedRotation(
                          turns: _expanded ? 0.5 : 0,
                          duration: const Duration(
                            milliseconds: 220,
                          ),

                          child: const Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 17,
                            color: _DT.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

// ─────────────────────────────────────────────
// FROST ELITE — Individual market card
// ─────────────────────────────────────────────

class _FrostEliteMarketCard extends StatefulWidget {
  const _FrostEliteMarketCard({
    required this.symbol,
    required this.label,
    required this.price,
    required this.formattedPrice,
    required this.changePercent,
    required this.onTap,
  });

  final String symbol;
  final String label;
  final num? price;
  final String formattedPrice;
  final num? changePercent;
  final VoidCallback onTap;

  @override
  State<_FrostEliteMarketCard> createState() =>
      _FrostEliteMarketCardState();
}

class _FrostEliteMarketCardState
    extends State<_FrostEliteMarketCard>
    with SingleTickerProviderStateMixin {

  late final AnimationController _flashController;

  Color _flashColor = Colors.transparent;

  bool _pressed = false;

  @override
  void initState() {
    super.initState();

    _flashController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 450),
      value: 1,
    );
  }

  @override
  void didUpdateWidget(
      covariant _FrostEliteMarketCard oldWidget,
      ) {
    super.didUpdateWidget(oldWidget);

    final oldPrice = oldWidget.price;
    final newPrice = widget.price;

    if (oldWidget.symbol != widget.symbol) {
      _flashColor = Colors.transparent;
      _flashController.value = 1;
      return;
    }

    if (oldPrice == null ||
        newPrice == null ||
        oldPrice == newPrice) {
      return;
    }

    _flashColor = newPrice > oldPrice
        ? _DT.profit
        : _DT.loss;

    _flashController.forward(from: 0);
  }

  @override
  void dispose() {
    _flashController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pct = widget.changePercent;

    final isPositive = pct != null && pct > 0;
    final isNegative = pct != null && pct < 0;

    final trendColor = isPositive
        ? _DT.profit
        : isNegative
        ? _DT.loss
        : _DT.t3;

    final trendBackground = isPositive
        ? const Color(0xFFE0F3EB)
        : isNegative
        ? const Color(0xFFFBE6EB)
        : const Color(0xFFE8EEF7);

    final trendBorder = isPositive
        ? const Color(0xFFBCE4D4)
        : isNegative
        ? const Color(0xFFEFD0D9)
        : const Color(0xFFD5E0ED);

    final initials = widget.symbol.length >= 2
        ? widget.symbol.substring(0, 2)
        : widget.symbol;

    return AnimatedScale(
      scale: _pressed ? 0.985 : 1.0,
      duration: const Duration(milliseconds: 110),
      curve: Curves.easeOut,

      child: Container(
        decoration: BoxDecoration(

          // ── Premium floating shadow ─────────

          borderRadius: BorderRadius.circular(11),

          boxShadow: const [
            BoxShadow(
              color: Color(0x0B18304D),
              blurRadius: 10,
              offset: Offset(0, 4),
            ),
          ],
        ),

        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(11),
          clipBehavior: Clip.antiAlias,

          child: InkWell(
            borderRadius: BorderRadius.circular(11),
            onTap: widget.onTap,

            onHighlightChanged: (highlighted) {
              if (_pressed != highlighted) {
                setState(() => _pressed = highlighted);
              }
            },

            splashColor:
            _DT.primary.withValues(alpha: 0.07),

            highlightColor:
            _DT.primary.withValues(alpha: 0.03),

            child: Ink(
              decoration: BoxDecoration(

                // ── Frost Elite glass gradient ──

                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,

                  colors: [
                    Color(0xF5FFFFFF),
                    Color(0xDDEAF5F1),
                    Color(0xE5E6EFF9),
                  ],

                  stops: [0.0, 0.45, 1.0],
                ),

                borderRadius: BorderRadius.circular(11),

                border: Border.all(
                  color: const Color(0xF2FFFFFF),
                  width: 1.1,
                ),
              ),

              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: 62,
                ),

                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),

                  child: Row(
                    children: [

                      // ── Glass symbol avatar ─────

                      Container(
                        width: 35,
                        height: 35,

                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,

                            colors: [
                              Color(0xFFFFFFFF),
                              Color(0xFFD8E9ED),
                            ],
                          ),

                          borderRadius:
                          BorderRadius.circular(9),

                          border: Border.all(
                            color: Colors.white,
                          ),

                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x0918304D),
                              blurRadius: 5,
                              offset: Offset(0, 2),
                            ),
                          ],
                        ),

                        alignment: Alignment.center,

                        child: Text(
                          initials,

                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF426575),
                            letterSpacing: 0.3,
                          ),
                        ),
                      ),

                      const SizedBox(width: 9),

                      // ── Symbol and label ────────

                      Expanded(
                        flex: 5,

                        child: Column(
                          crossAxisAlignment:
                          CrossAxisAlignment.start,

                          mainAxisSize: MainAxisSize.min,

                          children: [
                            Text(
                              widget.symbol,
                              maxLines: 1,
                              overflow:
                              TextOverflow.ellipsis,

                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: _DT.t1,
                                letterSpacing: -0.2,
                              ),
                            ),

                            const SizedBox(height: 4),

                            Text(
                              widget.label,
                              maxLines: 1,
                              overflow:
                              TextOverflow.ellipsis,

                              style: const TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w500,
                                color: _DT.t3,
                              ),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(width: 6),

                      // ── Live price with tick flash ──

                      Expanded(
                        flex: 4,

                        child: AnimatedBuilder(
                          animation: _flashController,

                          builder: (context, child) {
                            final opacity =
                                1.0 - _flashController.value;

                            return Container(
                              padding:
                              const EdgeInsets.symmetric(
                                horizontal: 3,
                                vertical: 3,
                              ),

                              decoration: BoxDecoration(
                                color: _flashColor.withValues(
                                  alpha: opacity * 0.13,
                                ),

                                borderRadius:
                                BorderRadius.circular(5),
                              ),

                              child: child,
                            );
                          },

                          child: Column(
                            crossAxisAlignment:
                            CrossAxisAlignment.end,

                            mainAxisSize: MainAxisSize.min,

                            children: [
                              SizedBox(
                                width: double.infinity,

                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment:
                                  Alignment.centerRight,

                                  child: Text(
                                    widget.formattedPrice,

                                    style: _DT.numeral(
                                      size: 15,
                                      weight: FontWeight.w800,
                                      color: _DT.t1,
                                      letterSpacing: -0.45,
                                    ),
                                  ),
                                ),
                              ),

                              const SizedBox(height: 4),

                              const Text(
                                'LTP',

                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w500,
                                  color: _DT.t3,
                                  letterSpacing: 0.25,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                      const SizedBox(width: 9),

                      // ── Premium percentage indicator ──

                      Container(
                        width: 67,
                        height: 28,

                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                        ),

                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,

                            colors: [
                              trendBackground,
                              Color.lerp(
                                trendBackground,
                                Colors.white,
                                0.35,
                              )!,
                            ],
                          ),

                          borderRadius:
                          BorderRadius.circular(6),

                          border: Border.all(
                            color: trendBorder,
                            width: 0.8,
                          ),
                        ),

                        alignment: Alignment.center,

                        child: FittedBox(
                          fit: BoxFit.scaleDown,

                          child: Row(
                            mainAxisSize: MainAxisSize.min,

                            children: [
                              if (pct != null) ...[
                                Icon(
                                  isPositive
                                      ? Icons.north_east_rounded
                                      : isNegative
                                      ? Icons.south_east_rounded
                                      : Icons.remove_rounded,

                                  size: 10,
                                  color: trendColor,
                                ),

                                const SizedBox(width: 3),
                              ],

                              Text(
                                pct == null
                                    ? '—'
                                    : '${isPositive ? '+' : ''}'
                                    '${pct.toStringAsFixed(2)}%',

                                style: _DT.numeral(
                                  size: 10.5,
                                  weight: FontWeight.w800,
                                  color: trendColor,
                                  letterSpacing: -0.2,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}


// ─────────────────────────────────────────────────────────────────────────────
//  Section Label
// ─────────────────────────────────────────────────────────────────────────────

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({
    required this.icon,
    required this.iconColor,
    required this.title,
    this.actionLabel,
    this.onAction,
  });
  final IconData icon;
  final Color iconColor;
  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 15, color: iconColor),
        const SizedBox(width: 7),
        Text(
          title,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w800,
            color: _DT.t1,
            letterSpacing: -0.2,
          ),
        ),
        const Spacer(),
        if (actionLabel != null && onAction != null)
          GestureDetector(
            onTap: onAction,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  actionLabel!,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: _DT.primary,
                  ),
                ),
                const SizedBox(width: 2),
                const Icon(Icons.chevron_right_rounded, size: 14, color: _DT.primary),
              ],
            ),
          ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Strategy Overview Section — pure display, data from DashboardCubit
// ─────────────────────────────────────────────────────────────────────────────

class _StrategyOverviewSection extends StatelessWidget {
  const _StrategyOverviewSection({required this.availability});
  final StrategiesAvailability availability;

  @override
  Widget build(BuildContext context) {
    if (availability is StrategiesLoading) {
      return Column(
        children: List.generate(
          2,
          (index) => Padding(
            padding: EdgeInsets.only(bottom: index == 0 ? 7 : 0),
            child: const _ShimmerBox(height: 66, radius: 11),
          ),
        ),
      );
    }

    final strategies = (availability as StrategiesReady).strategies;

    if (strategies.isEmpty) {
      return Container(
        width: double.infinity,
        constraints: const BoxConstraints(minHeight: 76),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: _strategyFrostSurface(),
        child: Row(
          children: [
            Container(
              width: 42, height: 42,
              decoration: _strategyFrostIcon(),
              alignment: Alignment.center,
              child: const Icon(Icons.auto_graph_rounded, size: 23, color: _DT.primary),
            ),
            const SizedBox(width: 11),
            const Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('No strategies yet',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _DT.t1)),
                  SizedBox(height: 4),
                  Text('Explore your trading strategies',
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w500, color: _DT.t3, height: 1.3)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: () => context.go('/home/strategies'),
              style: TextButton.styleFrom(
                foregroundColor: _DT.primary,
                backgroundColor: const Color(0x14087F83),
                minimumSize: const Size(0, 44),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                side: const BorderSide(color: Color(0xFFBCDAD9), width: 0.8),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
              ),
              child: const Row(mainAxisSize: MainAxisSize.min, children: [
                Text('Explore', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700)),
                SizedBox(width: 4),
                Icon(Icons.north_east_rounded, size: 11),
              ]),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < strategies.length; i++)
          Padding(
            key: ValueKey(strategies[i].id),
            padding: EdgeInsets.only(bottom: i == strategies.length - 1 ? 0 : 7),
            child: _StrategyCard(strategy: strategies[i]),
          ),
      ],
    );
  }
}

BoxDecoration _strategyFrostSurface({
  bool shadow = true,
}) {
  return BoxDecoration(
    gradient: const LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,

      colors: [
        Color(0xF5FFFFFF),
        Color(0xDDEAF5F1),
        Color(0xE5E6EFF9),
      ],

      stops: [0.0, 0.45, 1.0],
    ),

    borderRadius: BorderRadius.circular(11),

    border: Border.all(
      color: const Color(0xF2FFFFFF),
      width: 1.1,
    ),

    boxShadow: shadow
        ? const [
      BoxShadow(
        color: Color(0x0B18304D),
        blurRadius: 10,
        offset: Offset(0, 3),
      ),
    ]
        : null,
  );
}

BoxDecoration _strategyFrostIcon() {
  return BoxDecoration(
    gradient: const LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,

      colors: [
        Color(0xFFFFFFFF),
        Color(0xFFD8E9ED),
      ],
    ),

    borderRadius: BorderRadius.circular(9),

    border: Border.all(
      color: Colors.white,
    ),

    boxShadow: const [
      BoxShadow(
        color: Color(0x0918304D),
        blurRadius: 5,
        offset: Offset(0, 2),
      ),
    ],
  );
}

// ─────────────────────────────────────────────────────────────────────────────
//  Strategy Card
// ─────────────────────────────────────────────────────────────────────────────

class _StrategyCard extends StatefulWidget {
  const _StrategyCard({required this.strategy});
  final DashboardStrategy strategy;

  @override
  State<_StrategyCard> createState() => _StrategyCardState();
}

class _StrategyCardState extends State<_StrategyCard> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final strategy = widget.strategy;
    final name       = strategy.name;
    final instrument = strategy.instrument;
    final active     = strategy.isActive;
    final admin      = strategy.isAdmin;

    final statusColor = active
        ? _DT.profit
        : _DT.t3;

    final statusBackground = active
        ? const Color(0xFFE0F3EB)
        : const Color(0xFFE8EEF7);

    final statusBorder = active
        ? const Color(0xFFBCE4D4)
        : const Color(0xFFD5E0ED);

    return AnimatedScale(
      scale: _pressed ? 0.985 : 1.0,
      duration: const Duration(milliseconds: 110),
      curve: Curves.easeOut,

      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(11),

          boxShadow: const [
            BoxShadow(
              color: Color(0x0B18304D),
              blurRadius: 10,
              offset: Offset(0, 3),
            ),
          ],
        ),

        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(11),
          clipBehavior: Clip.antiAlias,

          child: InkWell(
            borderRadius: BorderRadius.circular(11),

            onTap: () =>
                context.go('/home/strategies'),

            onHighlightChanged: (value) {
              if (_pressed != value) {
                setState(() => _pressed = value);
              }
            },

            splashColor:
            _DT.primary.withValues(alpha: 0.07),

            highlightColor:
            _DT.primary.withValues(alpha: 0.03),

            child: Ink(
              decoration: _strategyFrostSurface(
                shadow: false,
              ),

              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: 66,
                ),

                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 11,
                  ),

                  child: Row(
                    children: [
                      // ── Glass strategy icon ──

                      Container(
                        width: 37,
                        height: 37,

                        decoration: _strategyFrostIcon(),

                        alignment: Alignment.center,

                        child: Icon(
                          admin
                              ? Icons.bolt_rounded
                              : Icons.auto_graph_rounded,

                          size: 20,

                          color: admin
                              ? _DT.primary
                              : _DT.info,
                        ),
                      ),

                      const SizedBox(width: 10),

                      // ── Strategy information ──

                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,

                          crossAxisAlignment:
                          CrossAxisAlignment.start,

                          children: [
                            Text(
                              name,
                              maxLines: 2,

                              overflow:
                              TextOverflow.ellipsis,

                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: _DT.t1,
                                letterSpacing: -0.25,
                                height: 1.2,
                              ),
                            ),

                            const SizedBox(height: 5),

                            Text(
                              '$instrument · '
                                  '${admin ? 'Admin' : 'My strategy'}',

                              maxLines: 1,

                              overflow:
                              TextOverflow.ellipsis,

                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w500,
                                color: _DT.t3,
                              ),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(width: 8),

                      // ── Frosted status indicator ──

                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 7,
                        ),

                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,

                            colors: [
                              statusBackground,
                              Color.lerp(
                                statusBackground,
                                Colors.white,
                                0.35,
                              )!,
                            ],
                          ),

                          borderRadius:
                          BorderRadius.circular(6),

                          border: Border.all(
                            color: statusBorder,
                            width: 0.8,
                          ),
                        ),

                        child: Row(
                          mainAxisSize: MainAxisSize.min,

                          children: [
                            Container(
                              width: 6,
                              height: 6,

                              decoration: BoxDecoration(
                                color: statusColor,
                                shape: BoxShape.circle,
                              ),
                            ),

                            const SizedBox(width: 5),

                            Text(
                              active ? 'Live' : 'Not live',

                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: statusColor,
                              ),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(width: 5),

                      const Icon(
                        Icons.chevron_right_rounded,
                        size: 15,
                        color: Color(0xFF94A3B8),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}


// ─────────────────────────────────────────────────────────────────────────────
//  Recent Trades Section — pure display, data from DashboardCubit
// ─────────────────────────────────────────────────────────────────────────────

class _RecentTradesSection extends StatelessWidget {
  const _RecentTradesSection({required this.availability});
  final TradesAvailability availability;

  @override
  Widget build(BuildContext context) {
    if (availability is TradesLoading) {
      return Column(
        children: List.generate(
          3,
          (i) => Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: _ShimmerBox(height: 58, radius: _DT.r14),
          ),
        ),
      );
    }

    final trades = (availability as TradesReady).trades;

    if (trades.isEmpty) {
      return Container(
        width: double.infinity,
        constraints: const BoxConstraints(minHeight: 76),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xF5FFFFFF), Color(0xDDEAF5F1), Color(0xE5E6EFF9)],
            stops: [0.0, 0.45, 1.0],
          ),
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: const Color(0xF2FFFFFF), width: 1.1),
          boxShadow: const [
            BoxShadow(color: Color(0x0B18304D), blurRadius: 10, offset: Offset(0, 3))
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: 42, height: 42,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFFFFFFFF), Color(0xFFD4E7E9)],
                ),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.white),
              ),
              alignment: Alignment.center,
              child: const Icon(Icons.receipt_long_rounded, size: 22, color: Color(0xFF72929D)),
            ),
            const SizedBox(width: 11),
            const Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('No trades yet',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _DT.t1)),
                  SizedBox(height: 4),
                  Text('Executed trades will appear here',
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w500, color: _DT.t3, height: 1.3)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: () => context.go('/home/orders'),
              style: TextButton.styleFrom(
                foregroundColor: _DT.primary,
                backgroundColor: const Color(0x14087F83),
                minimumSize: const Size(0, 44),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                side: const BorderSide(color: Color(0xFFBCDAD9), width: 0.8),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
              ),
              child: const Row(mainAxisSize: MainAxisSize.min, children: [
                Text('Orders', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700)),
                SizedBox(width: 4),
                Icon(Icons.north_east_rounded, size: 11),
              ]),
            ),
          ],
        ),
      );
    }

    return Container(
      decoration: _bentoSurface(),
      width: double.infinity,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: trades.asMap().entries.map((entry) {
          final isLast = entry.key == trades.length - 1;
          return _TradeRow(trade: entry.value, isLast: isLast);
        }).toList(),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Trade Row
// ─────────────────────────────────────────────────────────────────────────────

class _TradeRow extends StatelessWidget {
  const _TradeRow({required this.trade, this.isLast = false});
  final DashboardTrade trade;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final symbol = trade.symbol;
    final action = trade.action.toUpperCase();
    final qty    = trade.quantity;
    final price  = trade.price;
    final dt     = trade.executedAt;
    final time   = dt == null
        ? ''
        : ' · ${dt.day}/${dt.month} '
          '${dt.hour.toString().padLeft(2, '0')}:'
          '${dt.minute.toString().padLeft(2, '0')}';
    return Column(children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(symbol, maxLines: 2, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _DT.t1)),
            const SizedBox(height: 4),
            Text('$action · Qty $qty$time',
                style: TextStyle(fontSize: 10, color: action == 'BUY' ? _DT.profit : _DT.loss)),
          ])),
          const SizedBox(width: 8),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('₹${price.toStringAsFixed(2)}',
                style: _DT.numeral(size: 13, weight: FontWeight.w700, color: _DT.t1)),
            const SizedBox(height: 4),
            const Text('Filled', style: TextStyle(fontSize: 10, color: _DT.profit)),
          ]),
        ]),
      ),
      if (!isLast) const Divider(height: 1, indent: 12, endIndent: 12, color: _DT.divider),
    ]);
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Empty State
// ─────────────────────────────────────────────────────────────────────────────

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.icon,
    required this.iconColor,
    required this.message,
    required this.subMessage,
    required this.actionLabel,
    required this.onAction,
  });
  final IconData icon;
  final Color iconColor;
  final String message, subMessage, actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return _FrostedCard(
      padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 20),
      decoration: BoxDecoration(
        color: _DT.surface.withValues(alpha: 0.62),
        borderRadius: BorderRadius.circular(_DT.r14),
        border: Border.all(color: _DT.divider, width: 1),
      ),
      child: Column(
        children: [
          Icon(icon, color: iconColor.withValues(alpha: 0.45), size: 26),
          const SizedBox(height: 12),
          Text(
            message,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: _DT.t1,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subMessage,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 11, color: _DT.t3),
          ),
          const SizedBox(height: 16),
          GestureDetector(
            onTap: onAction,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
              decoration: BoxDecoration(
                color: _DT.ink,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                actionLabel,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: _DT.onInk1,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Shared helpers
// ─────────────────────────────────────────────────────────────────────────────

/// Mini coloured chip/badge.
class _MiniChip extends StatelessWidget {
  const _MiniChip({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: color),
      ),
    );
  }
}

/// Pulsing dot indicator.
class _PulseDot extends StatefulWidget {
  const _PulseDot({required this.color});
  final Color color;

  @override
  State<_PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<_PulseDot> with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _anim;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
    _anim = CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut);
  }

  @override
  void dispose() { _ctrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween<double>(begin: 0.4, end: 1.0).animate(_anim),
      child: Container(
        height: 6, width: 6,
        decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle),
      ),
    );
  }
}

/// Generic shimmer placeholder. Set [dark] true when used on the ink hero.
class _ShimmerBox extends StatelessWidget {
  const _ShimmerBox({this.width, required this.height, required this.radius, this.dark = false});
  final double? width;
  final double height;
  final double radius;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    return Shimmer.fromColors(baseColor: const Color(0xFFC9DCE4), highlightColor: const Color(0xFFF4FAFC), child: Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: dark ? _DT.divider.withValues(alpha: 0.65) : _DT.surface2,
        borderRadius: BorderRadius.circular(radius),
      ),
    ));
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Broker Setup Banner
// ─────────────────────────────────────────────────────────────────────────────

/// Shown at the top of the home feed when no broker has been connected.
/// The user can tap "Set up now" to navigate to [BrokerSetupScreen] or
/// dismiss the banner for the current session via the × button.
class _BrokerSetupBanner extends StatelessWidget {
  const _BrokerSetupBanner({
    required this.onSetupTap,
    required this.onDismiss,
  });

  final VoidCallback onSetupTap;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
      child: Material(
        color: Colors.transparent,
        child: Container(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFFE0F4F0), Color(0xFFE4EDFC)],
              begin: Alignment.topLeft, end: Alignment.bottomRight,
            ),
            border: Border.all(color: _DT.primary.withValues(alpha: 0.22)),
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: _DT.primary.withValues(alpha: 0.13),
                blurRadius: 16,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              // ── Icon ──────────────────────────────────────────────────
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: _DT.primary.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.link_rounded,
                  color: _DT.ink,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),

              // ── Text ──────────────────────────────────────────────────
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Connect your broker',
                      style: TextStyle(
                        color: _DT.ink,
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Link Angel One to start live trading.',
                      style: TextStyle(
                        color: _DT.t2,
                        fontSize: 12,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),

              // ── CTA button ────────────────────────────────────────────
              GestureDetector(
                onTap: onSetupTap,
                child: Container(
                  padding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    color: _DT.primary,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Text(
                    'Set up',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),

              // ── Dismiss ───────────────────────────────────────────────
              GestureDetector(
                onTap: onDismiss,
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(
                    Icons.close_rounded,
                    color: _DT.t3,
                    size: 18,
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

// ─────────────────────────────────────────────────────────────────────────────
// Light glass components — no additional packages required.
// ─────────────────────────────────────────────────────────────────────────────
class _DashboardBackdrop extends StatelessWidget {
  const _DashboardBackdrop({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFF4F7FC), Color(0xFFE0F3F1), Color(0xFFF4F7FC)],
            ),
          ),
        ),
        const Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(0.95, -0.8),
                radius: 0.85,
                colors: [Color(0xFFDCE8FC), Color(0x00DCE8FC)],
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

class _FrostedCard extends StatelessWidget {
  const _FrostedCard({
    required this.decoration,
    required this.child,
    this.width,
    this.height,
    this.padding,
    this.margin,
  });

  final BoxDecoration decoration;
  final Widget child;
  final double? width, height;
  final EdgeInsetsGeometry? padding, margin;

  @override
  Widget build(BuildContext context) {

    return Container(
      margin: margin,
      width: width,
      height: height,
      decoration: decoration,
      padding: padding,
      child: child,
    );
  }
}
