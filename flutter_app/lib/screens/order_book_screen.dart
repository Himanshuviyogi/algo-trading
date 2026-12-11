import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shimmer/shimmer.dart';

import '../blocs/auth_bloc.dart';
import '../cubits/order_cubit.dart';
import '../models/order.dart';
import '../repositories/order_repository.dart';
import '../services/order_service.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Design tokens — light frosted glass palette
// ─────────────────────────────────────────────────────────────────────────────

abstract final class _T {
  static const bg       = Color(0xFFF4F7FC);
  static const surface  = Color(0xEFFFFFFF);
  static const surface2 = Color(0xFFEAF2F8);
  static const ink      = Color(0xFF14253C);
  static const divider  = Color(0xFFD5E0ED);
  static const primary  = Color(0xFF087F83);

  static const profit  = Color(0xFF087F59);
  static const profitBg = Color(0xFFE0F3EB);
  static const loss    = Color(0xFFC43853);
  static const lossBg  = Color(0xFFFBE6EB);
  static const warning = Color(0xFFA36308);
  static const warningBg = Color(0xFFFFF1D9);
  static const neutral = Color(0xFF64748B);
  static const neutralBg = Color(0xFFE8EEF7);

  static const t1 = Color(0xFF14253C);
  static const t2 = Color(0xFF52647B);
  static const t3 = Color(0xFF64748B);
  static const onInk1 = Color(0xFF14253C);
  static const onInk2 = Color(0xFF52647B);

  static const r12 = 12.0;
  static const r20 = 20.0;

  static TextStyle mono({
    required double size,
    required FontWeight weight,
    required Color color,
  }) =>
      TextStyle(
        fontSize: size,
        fontWeight: weight,
        color: color,
        letterSpacing: -0.3,
        fontFeatures: const [FontFeature.tabularFigures()],
        height: 1.0,
      );

  static BoxDecoration card({Color? border}) => BoxDecoration(
    gradient: const LinearGradient(colors: [Color(0xF5FFFFFF), Color(0xCDEAF4FA)], begin: Alignment.topLeft, end: Alignment.bottomRight),
    boxShadow: const [BoxShadow(color: Color(0x09274A70), blurRadius: 14, offset: Offset(0, 4))],
    borderRadius: BorderRadius.circular(r20),
    border: Border.all(color: border ?? divider, width: 1),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// OrderBookScreen
// ─────────────────────────────────────────────────────────────────────────────

class OrderBookScreen extends StatefulWidget {
  const OrderBookScreen({super.key});

  @override
  State<OrderBookScreen> createState() => _OrderBookScreenState();
}

class _OrderBookScreenState extends State<OrderBookScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tab;
  StreamSubscription<List<AlgoOrder>>? _sub;
  List<AlgoOrder> _orders = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _tab = TabController(length: 3, vsync: this);
    _subscribe();
  }

  void _subscribe() {
    final authState = context.read<AuthBloc>().state;
    if (authState is! AuthAuthenticated) return;
    setState(() { _loading = true; _error = null; });
    _sub?.cancel();
    _sub = context.read<OrderRepository>().getUserOrders(authState.uid).listen(
          (orders) { if (mounted) setState(() { _orders = orders; _loading = false; }); },
      onError: (e) { if (mounted) setState(() { _error = e.toString(); _loading = false; }); },
    );
  }

  @override
  void dispose() {
    _tab.dispose();
    _sub?.cancel();
    super.dispose();
  }

  void _showOrderDetail(AlgoOrder order) {
    final authState = context.read<AuthBloc>().state;
    if (authState is! AuthAuthenticated) return;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => BlocProvider(
        create: (_) => OrderCubit(
          orderRepository: context.read<OrderRepository>(),
          orderService:    OrderService.instance,
          userId:          authState.uid,
        ),
        child: _OrderDetailSheet(order: order),
      ),
    );
  }

  List<AlgoOrder> get _active    => _orders.where((o) => o.status.isActive).toList();
  List<AlgoOrder> get _completed => _orders.where((o) => o.status == OrderStatus.complete).toList();
  List<AlgoOrder> get _closed    => _orders.where((o) =>
  o.status == OrderStatus.rejected || o.status == OrderStatus.cancelled).toList();

  // ── Stats for the summary header ──────────────────────────────────────────
  double get _totalValue => _completed.fold(0.0, (s, o) => s + o.price * o.quantity);
  int    get _fillRate   => _orders.isEmpty ? 0
      : ((_completed.length / _orders.length) * 100).round();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _T.bg,
      appBar: AppBar(
        backgroundColor: _T.bg,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 16,
        title: Row(children: [
          Container(
            height: 36, width: 36,
            decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(11), color: const Color(0xFFE0F3F1)),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(11),
              child: Image.asset('assets/images/small_logo.png'),
            ),
          ),
          const SizedBox(width: 10),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Order Book',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 20,
                    color: _T.t1, letterSpacing: -0.3)),
            const Text('Trade history & active orders',
                style: TextStyle(fontSize: 12, color: _T.t2)),
          ]),
        ]),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: _T.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: _T.divider),
              ),
              child: const Icon(Icons.refresh_rounded, color: _T.primary, size: 18),
            ),
            onPressed: _subscribe,
          ),
          const SizedBox(width: 8),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(44),
          child: TabBar(
            controller: _tab,
            labelColor: _T.primary,
            unselectedLabelColor: _T.t3,
            indicatorColor: _T.primary,
            dividerColor: _T.divider,
            indicatorWeight: 2.5,
            labelStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
            unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w500, fontSize: 13),
            tabs: [
              _TabLabel(label: 'Active',    count: _active.length,    color: _T.warning),
              _TabLabel(label: 'Filled',    count: _completed.length, color: _T.profit),
              _TabLabel(label: 'Closed',  count: _closed.length,    color: _T.loss),
            ],
          ),
        ),
      ),
      body: DecoratedBox(
        decoration: const BoxDecoration(gradient: LinearGradient(
          begin: Alignment.topLeft, end: Alignment.bottomRight,
          colors: [Color(0xFFF4F7FC), Color(0xFFE0F3F1), Color(0xFFDCE8FC)],
        )),
        child: SizedBox.expand(child: _buildBody()),
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) return _buildShimmer();

    if (_error != null) {
      return Center(child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.cloud_off_rounded, size: 48, color: _T.t3),
          const SizedBox(height: 16),
          const Text('Failed to load orders',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: _T.t1)),
          const SizedBox(height: 8),
          Text(_error!, textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: _T.t2, height: 1.5)),
          const SizedBox(height: 24),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: _T.primary,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 12),
            ),
            onPressed: _subscribe,
            icon: const Icon(Icons.refresh_rounded, size: 16),
            label: const Text('Retry', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ]),
      ));
    }

    return RefreshIndicator(
      color: _T.primary,
      backgroundColor: _T.surface,
      onRefresh: () async => _subscribe(),
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          // ── Summary header ───────────────────────────────────────────
          if (_orders.isNotEmpty)
            SliverToBoxAdapter(
              child: _SummaryHeader(
                total:     _orders.length,
                active:    _active.length,
                filled:    _completed.length,
                rejected:  _closed.length,
                totalValue: _totalValue,
                fillRate:  _fillRate,
              ),
            ),

          // ── Tab content ──────────────────────────────────────────────
          SliverFillRemaining(
            hasScrollBody: true,
            child: TabBarView(
              controller: _tab,
              children: [
                _OrderList(
                  orders: _active,
                  emptyIcon: Icons.pending_actions_rounded,
                  emptyTitle: 'No active orders',
                  emptySubtitle: 'Pending and open orders will appear here.',
                  onTap: _showOrderDetail,
                ),
                _OrderList(
                  orders: _completed,
                  emptyIcon: Icons.check_circle_outline_rounded,
                  emptyTitle: 'No filled orders yet',
                  emptySubtitle: 'Completed orders will show here.',
                ),
                _OrderList(
                  orders: _closed,
                  emptyIcon: Icons.cancel_outlined,
                  emptyTitle: 'No rejected orders',
                  emptySubtitle: 'Rejected or cancelled orders will appear here.',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildShimmer() {
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      itemCount: 5,
      itemBuilder: (_, __) => const _ShimmerCard(),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Tab label with count badge
// ─────────────────────────────────────────────────────────────────────────────

class _TabLabel extends StatelessWidget {
  const _TabLabel({required this.label, required this.count, required this.color});
  final String label;
  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Tab(
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Text(label),
        if (count > 0) ...[
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text('$count',
                style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: color)),
          ),
        ],
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Summary header — light mint glass with key metrics
// ─────────────────────────────────────────────────────────────────────────────

class _SummaryHeader extends StatelessWidget {
  const _SummaryHeader({
    required this.total,
    required this.active,
    required this.filled,
    required this.rejected,
    required this.totalValue,
    required this.fillRate,
  });
  final int total, active, filled, rejected, fillRate;
  final double totalValue;

  String _fmtValue(double v) {
    if (v >= 1e7) return '₹${(v / 1e7).toStringAsFixed(2)}Cr';
    if (v >= 1e5) return '₹${(v / 1e5).toStringAsFixed(2)}L';
    if (v >= 1e3) return '₹${(v / 1e3).toStringAsFixed(1)}K';
    return '₹${v.toStringAsFixed(0)}';
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [Color(0xF5FFFFFF), Color(0xDDE0F3F1)], begin: Alignment.topLeft, end: Alignment.bottomRight),
        border: Border.all(color: const Color(0xFFBBDCD8)),
        borderRadius: BorderRadius.circular(_T.r20),
        boxShadow: const [BoxShadow(color: Color(0x10274A70), blurRadius: 18, offset: Offset(0, 5))],
      ),
      child: Column(children: [
        // Top row: total + fill rate
        Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('$total Orders Total',
                style: const TextStyle(fontSize: 11, color: _T.onInk2,
                    fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text(_fmtValue(totalValue),
                style: _T.mono(size: 24, weight: FontWeight.w800, color: _T.onInk1)),
            const SizedBox(height: 2),
            const Text('Filled order value', style: TextStyle(fontSize: 11, color: _T.onInk2)),
          ])),
          // Fill rate ring
          _FillRateRing(rate: fillRate),
        ]),
        const SizedBox(height: 14),
        Container(height: 1, color: _T.divider),
        const SizedBox(height: 12),
        // Bottom row: active / filled / rejected chips
        Row(children: [
          _HeaderPill(label: 'Active', value: active, color: _T.warning),
          const SizedBox(width: 8),
          _HeaderPill(label: 'Filled', value: filled, color: _T.profit),
          const SizedBox(width: 8),
          _HeaderPill(label: 'Closed', value: rejected, color: _T.loss),
        ]),
      ]),
    );
  }
}

class _FillRateRing extends StatelessWidget {
  const _FillRateRing({required this.rate});
  final int rate;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 72, height: 72,
      child: Stack(alignment: Alignment.center, children: [
        CircularProgressIndicator(
          value: rate / 100,
          strokeWidth: 5,
          backgroundColor: _T.divider,
          valueColor: const AlwaysStoppedAnimation(_T.profit),
          strokeCap: StrokeCap.round,
        ),
        Column(mainAxisSize: MainAxisSize.min, children: [
          Text('$rate%',
              style: _T.mono(size: 16, weight: FontWeight.w800, color: _T.onInk1)),
          const Text('fill', style: TextStyle(fontSize: 9, color: _T.onInk2,
              fontWeight: FontWeight.w600)),
        ]),
      ]),
    );
  }
}

class _HeaderPill extends StatelessWidget {
  const _HeaderPill({required this.label, required this.value, required this.color});
  final String label;
  final int value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(_T.r12),
        ),
        child: Column(children: [
          Text('$value',
              style: _T.mono(size: 17, weight: FontWeight.w800, color: color)),
          const SizedBox(height: 2),
          Text(label,
              style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600,
                  color: color.withValues(alpha: 0.75))),
        ]),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Order list (used inside each tab)
// ─────────────────────────────────────────────────────────────────────────────

class _OrderList extends StatelessWidget {
  const _OrderList({
    required this.orders,
    required this.emptyIcon,
    required this.emptyTitle,
    required this.emptySubtitle,
    this.onTap,
  });
  final List<AlgoOrder> orders;
  final IconData emptyIcon;
  final String emptyTitle, emptySubtitle;
  final void Function(AlgoOrder)? onTap;

  @override
  Widget build(BuildContext context) {
    if (orders.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 40),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 64, height: 64,
              decoration: BoxDecoration(
                color: _T.surface2,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: _T.divider),
              ),
              child: Icon(emptyIcon, size: 28, color: _T.t3),
            ),
            const SizedBox(height: 16),
            Text(emptyTitle,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700,
                    color: _T.t1)),
            const SizedBox(height: 6),
            Text(emptySubtitle,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13, color: _T.t2, height: 1.5)),
          ]),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
      itemCount: orders.length,
      itemBuilder: (ctx, i) {
        final order = orders[i];
        return TweenAnimationBuilder<double>(
          key: ValueKey(order.id),
          duration: Duration(milliseconds: 200 + i * 35),
          tween: Tween(begin: 0.0, end: 1.0),
          builder: (_, v, child) => Opacity(
            opacity: v.clamp(0.0, 1.0),
            child: Transform.translate(
              offset: Offset(0, 12 * (1 - v)),
              child: child,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _OrderCard(
              order: order,
              onTap: onTap != null ? () => onTap!(order) : null,
            ),
          ),
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Order card
// ─────────────────────────────────────────────────────────────────────────────

class _OrderCard extends StatefulWidget {
  const _OrderCard({required this.order, this.onTap});
  final AlgoOrder order;
  final VoidCallback? onTap;

  @override
  State<_OrderCard> createState() => _OrderCardState();
}

class _OrderCardState extends State<_OrderCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _press;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _press = AnimationController(vsync: this,
        duration: const Duration(milliseconds: 110));
    _scale = Tween(begin: 1.0, end: 0.975).animate(
        CurvedAnimation(parent: _press, curve: Curves.easeOut));
  }

  @override
  void dispose() { _press.dispose(); super.dispose(); }

  // ── Status config ──────────────────────────────────────────────────────────
  ({Color accent, Color bg, Color text, String label, IconData icon}) get _sc {
    return switch (widget.order.status) {
      OrderStatus.complete  => (
      accent: _T.profit, bg: _T.profitBg, text: _T.profit,
      label: 'FILLED', icon: Icons.check_circle_rounded),
      OrderStatus.open      => (
      accent: _T.warning, bg: _T.warningBg, text: _T.warning,
      label: 'OPEN', icon: Icons.radio_button_checked_rounded),
      OrderStatus.pending   => (
      accent: _T.warning, bg: _T.warningBg, text: _T.warning,
      label: 'PENDING', icon: Icons.hourglass_top_rounded),
      OrderStatus.rejected  => (
      accent: _T.loss, bg: _T.lossBg, text: _T.loss,
      label: 'REJECTED', icon: Icons.cancel_rounded),
      OrderStatus.cancelled => (
      accent: _T.neutral, bg: _T.neutralBg, text: _T.neutral,
      label: 'CANCELLED', icon: Icons.do_not_disturb_on_rounded),
      OrderStatus.unknown   => (
      accent: _T.neutral, bg: _T.neutralBg, text: _T.neutral,
      label: 'UNKNOWN', icon: Icons.help_outline_rounded),
    };
  }

  String _timeAgo(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inSeconds < 60) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24)   return '${diff.inHours}h ago';
    if (diff.inDays < 7)     return '${diff.inDays}d ago';
    const m = ['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
    return '${dt.day} ${m[dt.month - 1]}';
  }

  @override
  Widget build(BuildContext context) {
    final o   = widget.order;
    final sc  = _sc;
    final buy = o.isBuy;
    final orderValue = o.price * o.quantity;

    return GestureDetector(
      onTapDown:    (_) => _press.forward(),
      onTapUp:      (_) => _press.reverse(),
      onTapCancel:  ()  => _press.reverse(),
      onTap:        widget.onTap,
      child: ScaleTransition(
        scale: _scale,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(_T.r20),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
            child: Container(
              decoration: _T.card(
                border: o.status.isActive ? sc.accent.withValues(alpha: 0.35) : null,
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [

                // ── Accent bar (active orders only) ──────────────────────
                if (o.status.isActive)
                  Container(
                    height: 3,
                    decoration: BoxDecoration(
                      color: sc.accent,
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(_T.r20)),
                    ),
                  ),

                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [

                    // ── Row 1: avatar + symbol + status chip ──────────────
                    Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                      // Symbol avatar
                      Container(
                        width: 44, height: 44,
                        decoration: BoxDecoration(
                          color: sc.accent.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: sc.accent.withValues(alpha: 0.18)),
                        ),
                        child: Center(
                          child: Text(
                            o.symbol.length >= 2 ? o.symbol.substring(0, 2) : o.symbol,
                            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13,
                                color: sc.accent, letterSpacing: 0.5),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),

                      // Symbol + exchange
                      Expanded(child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Text(o.symbol,
                              style: const TextStyle(fontSize: 15,
                                  fontWeight: FontWeight.w800, color: _T.t1)),
                          const SizedBox(width: 7),
                          // BUY / SELL badge
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: buy
                                  ? _T.profitBg
                                  : _T.lossBg,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(o.action.toUpperCase(),
                                style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900,
                                    color: buy ? _T.profit : _T.loss, letterSpacing: 0.5)),
                          ),
                          if (o.paperTrade) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: _T.warningBg,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                    color: _T.warning.withValues(alpha: 0.3)),
                              ),
                              child: const Text('PAPER',
                                  style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800,
                                      color: _T.warning, letterSpacing: 0.5)),
                            ),
                          ],
                        ]),
                        const SizedBox(height: 2),
                        Text('${o.exchange} · ${o.orderType}',
                            style: const TextStyle(fontSize: 11, color: _T.t3)),
                      ])),

                      // Status chip
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: sc.bg,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(sc.icon, size: 10, color: sc.text),
                          const SizedBox(width: 4),
                          Text(sc.label,
                              style: TextStyle(fontSize: 10,
                                  fontWeight: FontWeight.w800, color: sc.text,
                                  letterSpacing: 0.3)),
                        ]),
                      ),
                    ]),

                    const SizedBox(height: 14),
                    Divider(height: 1, color: _T.divider),
                    const SizedBox(height: 12),

                    // ── Row 2: metrics ────────────────────────────────────
                    Row(children: [
                      _Metric(label: 'QTY', value: '${o.quantity}'),
                      _vSep(),
                      _Metric(
                        label: 'PRICE',
                        value: '₹${o.price.toStringAsFixed(2)}',
                        valueColor: _T.primary,
                      ),
                      _vSep(),
                      _Metric(
                        label: 'VALUE',
                        value: _fmtValue(orderValue),
                        valueColor: _T.t1,
                      ),
                      const Spacer(),
                      // Timestamp
                      Row(children: [
                        const Icon(Icons.access_time_rounded, size: 11, color: _T.t3),
                        const SizedBox(width: 4),
                        Text(_timeAgo(o.placedAt),
                            style: const TextStyle(fontSize: 11, color: _T.t3)),
                      ]),
                    ]),

                    // ── Rejection reason ──────────────────────────────────
                    if (o.rejectionReason != null && o.rejectionReason!.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                        decoration: BoxDecoration(
                          color: _T.lossBg,
                          borderRadius: BorderRadius.circular(_T.r12),
                          border: Border.all(color: _T.loss.withValues(alpha: 0.2)),
                        ),
                        child: Row(children: [
                          const Icon(Icons.error_outline_rounded, size: 13, color: _T.loss),
                          const SizedBox(width: 8),
                          Expanded(child: Text(o.rejectionReason!,
                              style: const TextStyle(fontSize: 12, color: _T.loss,
                                  fontWeight: FontWeight.w500, height: 1.4))),
                        ]),
                      ),
                    ],

                    // ── "Tap to manage" hint ──────────────────────────────
                    if (o.status.isActive && widget.onTap != null) ...[
                      const SizedBox(height: 10),
                      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: _T.primary.withValues(alpha: 0.07),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            const Icon(Icons.touch_app_rounded, size: 12, color: _T.primary),
                            const SizedBox(width: 5),
                            const Text('Tap to cancel',
                                style: TextStyle(fontSize: 11,
                                    fontWeight: FontWeight.w700, color: _T.primary)),
                          ]),
                        ),
                      ]),
                    ],
                  ]),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  static String _fmtValue(double v) {
    if (v >= 1e7) return '₹${(v / 1e7).toStringAsFixed(1)}Cr';
    if (v >= 1e5) return '₹${(v / 1e5).toStringAsFixed(1)}L';
    if (v >= 1e3) return '₹${(v / 1e3).toStringAsFixed(0)}K';
    return '₹${v.toStringAsFixed(0)}';
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value, this.valueColor});
  final String label, value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w700,
          color: _T.t3, letterSpacing: 0.5)),
      const SizedBox(height: 2),
      Text(value, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800,
          color: valueColor ?? _T.t2,
          fontFeatures: const [FontFeature.tabularFigures()])),
    ]);
  }
}

Widget _vSep() => Container(
    width: 1, height: 28,
    margin: const EdgeInsets.symmetric(horizontal: 12),
    color: _T.divider);

// ─────────────────────────────────────────────────────────────────────────────
// Order detail / cancel bottom sheet
// ─────────────────────────────────────────────────────────────────────────────

class _OrderDetailSheet extends StatelessWidget {
  const _OrderDetailSheet({required this.order});
  final AlgoOrder order;

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<OrderCubit, OrderState>(
      listener: (ctx, state) {
        if (state is OrderInitial) {
          Navigator.of(ctx).pop();
          ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(
            content: const Row(children: [
              Icon(Icons.check_circle_outline_rounded, color: Colors.white, size: 18),
              SizedBox(width: 10),
              Text('Cancel request sent to broker'),
            ]),
            backgroundColor: _T.profit,
            behavior: SnackBarBehavior.floating,
            margin: const EdgeInsets.all(16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ));
        } else if (state is OrderFailed) {
          ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(
            content: Row(children: [
              const Icon(Icons.error_outline_rounded, color: Colors.white, size: 18),
              const SizedBox(width: 10),
              Expanded(child: Text(state.message)),
            ]),
            backgroundColor: _T.loss,
            behavior: SnackBarBehavior.floating,
            margin: const EdgeInsets.all(16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ));
        }
      },
      builder: (ctx, state) {
        final cancelling = state is OrderPlacing;
        final o = order;

        return Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(colors: [Color(0xFFF4F7FC), Color(0xFFE0F3F1)], begin: Alignment.topLeft, end: Alignment.bottomRight),
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          padding: EdgeInsets.fromLTRB(
              20, 0, 20, MediaQuery.of(ctx).padding.bottom + 24),
          child: Column(mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start, children: [

                // Handle
                Center(child: Container(
                  margin: const EdgeInsets.only(top: 12, bottom: 20),
                  width: 36, height: 4,
                  decoration: BoxDecoration(
                      color: _T.divider, borderRadius: BorderRadius.circular(2)),
                )),

                // ── Header ──────────────────────────────────────────────
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: _T.surface,
                    borderRadius: BorderRadius.circular(_T.r20),
                    border: Border.all(color: _T.divider),
                  ),
                  child: Row(children: [
                    Container(
                      width: 48, height: 48,
                      decoration: BoxDecoration(
                        color: (o.isBuy ? _T.profitBg : _T.lossBg),
                        borderRadius: BorderRadius.circular(15),
                      ),
                      child: Center(
                        child: Text(
                          o.symbol.length >= 2 ? o.symbol.substring(0, 2) : o.symbol,
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900,
                              color: o.isBuy ? _T.profit : _T.loss),
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(o.symbol,
                          style: const TextStyle(fontSize: 18,
                              fontWeight: FontWeight.w800, color: _T.t1)),
                      const SizedBox(height: 2),
                      Text('${o.exchange} · ${o.orderType}',
                          style: const TextStyle(fontSize: 12, color: _T.t2)),
                    ])),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: o.isBuy ? _T.profitBg : _T.lossBg,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(o.action.toUpperCase(),
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900,
                              color: o.isBuy ? _T.profit : _T.loss)),
                    ),
                  ]),
                ),

                const SizedBox(height: 14),

                // ── Detail grid ──────────────────────────────────────────
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: _T.surface,
                    borderRadius: BorderRadius.circular(_T.r20),
                    border: Border.all(color: _T.divider),
                  ),
                  child: Column(children: [
                    _SheetRow(label: 'Status',
                        value: o.status.value.toUpperCase(),
                        valueColor: _statusColor(o.status)),
                    _divider(),
                    _SheetRow(label: 'Quantity', value: '${o.quantity}'),
                    _divider(),
                    _SheetRow(label: 'Price',
                        value: '₹${o.price.toStringAsFixed(2)}',
                        valueColor: _T.primary),
                    _divider(),
                    _SheetRow(label: 'Order value',
                        value: _fmtVal(o.price * o.quantity)),
                    if (o.angelOrderId != null && o.angelOrderId!.isNotEmpty) ...[
                      _divider(),
                      _SheetRow(label: 'Broker Order ID', value: o.angelOrderId!,
                          mono: true),
                    ],
                    _divider(),
                    _SheetRow(label: 'Placed at', value: _fmtDt(o.placedAt)),
                  ]),
                ),

                // ── No broker ID warning ──────────────────────────────────
                if (o.angelOrderId == null || o.angelOrderId!.isEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: _T.warningBg,
                      borderRadius: BorderRadius.circular(_T.r12),
                      border: Border.all(color: _T.warning.withValues(alpha: 0.3)),
                    ),
                    child: const Row(children: [
                      Icon(Icons.info_outline_rounded, size: 14, color: _T.warning),
                      SizedBox(width: 10),
                      Expanded(child: Text(
                        'No broker order ID yet — order may still be pending confirmation.',
                        style: TextStyle(fontSize: 12, color: _T.warning,
                            fontWeight: FontWeight.w500, height: 1.4),
                      )),
                    ]),
                  ),
                ],

                const SizedBox(height: 20),

                // ── Cancel button ─────────────────────────────────────────
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: cancelling
                          ? _T.loss.withValues(alpha: 0.5)
                          : _T.loss,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16)),
                      padding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                    onPressed: cancelling ? null : () {
                      if (o.angelOrderId == null || o.angelOrderId!.isEmpty) {
                        ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(
                          content: Text(
                              'Cannot cancel — no broker order ID yet. Try again shortly.'),
                          behavior: SnackBarBehavior.floating,
                        ));
                        return;
                      }
                      ctx.read<OrderCubit>().cancelOrder(o.angelOrderId!);
                    },
                    icon: cancelling
                        ? const SizedBox(width: 16, height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2,
                            color: Colors.white))
                        : const Icon(Icons.cancel_outlined, size: 18),
                    label: Text(cancelling ? 'Cancelling…' : 'Cancel Order',
                        style: const TextStyle(fontSize: 15,
                            fontWeight: FontWeight.w800)),
                  ),
                ),
              ]),
        );
      },
    );
  }

  Color _statusColor(OrderStatus s) => switch (s) {
    OrderStatus.complete  => _T.profit,
    OrderStatus.open      => _T.warning,
    OrderStatus.pending   => _T.warning,
    OrderStatus.rejected  => _T.loss,
    OrderStatus.cancelled => _T.neutral,
    OrderStatus.unknown   => _T.neutral,
  };

  static Widget _divider() =>
      Divider(height: 1, indent: 0, endIndent: 0,
          color: _T.divider);

  static String _fmtVal(double v) {
    if (v >= 1e7) return '₹${(v / 1e7).toStringAsFixed(2)}Cr';
    if (v >= 1e5) return '₹${(v / 1e5).toStringAsFixed(2)}L';
    if (v >= 1e3) return '₹${(v / 1e3).toStringAsFixed(1)}K';
    return '₹${v.toStringAsFixed(2)}';
  }

  static String _fmtDt(DateTime dt) {
    const m = ['Jan','Feb','Mar','Apr','May','Jun',
      'Jul','Aug','Sep','Oct','Nov','Dec'];
    return '${dt.day} ${m[dt.month - 1]} ${dt.year}  '
        '${dt.hour.toString().padLeft(2, '0')}:'
        '${dt.minute.toString().padLeft(2, '0')}';
  }
}

class _SheetRow extends StatelessWidget {
  const _SheetRow({
    required this.label,
    required this.value,
    this.valueColor,
    this.mono = false,
  });
  final String label, value;
  final Color? valueColor;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(children: [
        Text(label,
            style: const TextStyle(fontSize: 13, color: _T.t2,
                fontWeight: FontWeight.w500)),
        const Spacer(),
        Text(value,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: valueColor ?? _T.t1,
              fontFamily: mono ? 'monospace' : null,
              letterSpacing: mono ? -0.3 : null,
            )),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Shimmer placeholder
// ─────────────────────────────────────────────────────────────────────────────

class _ShimmerCard extends StatelessWidget {
  const _ShimmerCard();

  @override
  Widget build(BuildContext context) {
    return Shimmer.fromColors(
      baseColor: const Color(0xFFDFE8F1),
      highlightColor: const Color(0xFFF4F7FC),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: _T.surface,
          borderRadius: BorderRadius.circular(_T.r20),
          border: Border.all(color: _T.divider),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            _shimmerBox(44, 44, radius: 14),
            const SizedBox(width: 12),
            Expanded(child: Column(
                crossAxisAlignment: CrossAxisAlignment.start, children: [
              _shimmerBox(13, 130),
              const SizedBox(height: 8),
              _shimmerBox(10, 90),
            ])),
            _shimmerBox(26, 80, radius: 20),
          ]),
          const SizedBox(height: 14),
          _shimmerBox(1, double.infinity),
          const SizedBox(height: 12),
          Row(children: [
            _shimmerBox(32, 56),
            const SizedBox(width: 24),
            _shimmerBox(32, 72),
            const Spacer(),
            _shimmerBox(12, 60),
          ]),
        ]),
      ),
    );
  }

  static Widget _shimmerBox(double h, double w,
      {double radius = 6}) {
    return Container(
      height: h,
      width: w == double.infinity ? null : w,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}
