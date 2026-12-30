import 'dart:async';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shimmer/shimmer.dart';

import '../blocs/auth_bloc.dart';
import '../cubits/order_cubit.dart';
import '../models/order.dart';
import '../repositories/order_repository.dart';
import '../services/order_service.dart';
import '../services/notification_router.dart';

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
    color: const Color(0xF2F9FCFC),
    boxShadow: const [BoxShadow(color: Color(0x09274A70), blurRadius: 14, offset: Offset(0, 4))],
    borderRadius: BorderRadius.circular(13),
    border: Border.all(color: border ?? Colors.white, width: 1),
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
    if (authState is! AuthAuthenticated) {
      setState(() { _loading = false; _error = 'Please sign in to view your orders.'; });
      return;
    }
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
        backgroundColor: const Color(0xFFE0F3F1),
        surfaceTintColor: Colors.transparent,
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

    return Column(children: [
      _SummaryHeader(total: _orders.length, active: _active.length,
          filled: _completed.length, rejected: _closed.length,
          totalValue: _totalValue, fillRate: _fillRate),
      Container(
        margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: const Color(0xEFFFFFFF),
            borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.white),
            boxShadow: const [BoxShadow(color: Color(0x0C14253C), blurRadius: 8, offset: Offset(0, 2))]),
        child: TabBar(controller: _tab, indicatorSize: TabBarIndicatorSize.tab,
            indicator: BoxDecoration(color: _T.primary, borderRadius: BorderRadius.circular(8)),
            dividerColor: Colors.transparent, labelColor: Colors.white, unselectedLabelColor: _T.t2,
            labelPadding: EdgeInsets.zero, labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            tabs: [
              _TabLabel(label: 'Active', count: _active.length),
              _TabLabel(label: 'Filled', count: _completed.length),
              _TabLabel(label: 'Closed', count: _closed.length),
            ]),
      ),
      Expanded(child: RefreshIndicator(color: _T.primary, backgroundColor: _T.surface,
          notificationPredicate: (notification) => notification.metrics.axis == Axis.vertical,
          onRefresh: () async => _subscribe(),
          child: TabBarView(controller: _tab, children: [
            _OrderList(orders: _active, emptyIcon: Icons.pending_actions_rounded,
                emptyTitle: 'No active orders', emptySubtitle: 'Pending and open orders will appear here.', onTap: _showOrderDetail),
            _OrderList(orders: _completed, emptyIcon: Icons.check_circle_outline_rounded,
                emptyTitle: 'No filled orders yet', emptySubtitle: 'Completed orders will show here.'),
            _OrderList(orders: _closed, emptyIcon: Icons.cancel_outlined,
                emptyTitle: 'No closed orders', emptySubtitle: 'Rejected or cancelled orders will appear here.'),
          ]))),
    ]);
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
  const _TabLabel({required this.label, required this.count});
  final String label;
  final int count;
  @override
  Widget build(BuildContext context) => Tab(height: 37,
      child: FittedBox(fit: BoxFit.scaleDown, child: Row(mainAxisSize: MainAxisSize.min, children: [
        Text(label), const SizedBox(width: 5),
        Container(padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
            decoration: BoxDecoration(color: const Color(0x1964788B), borderRadius: BorderRadius.circular(5)),
            child: Text('$count', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800))),
      ])));
}

class _SummaryHeader extends StatelessWidget {
  const _SummaryHeader({required this.total, required this.active, required this.filled,
    required this.rejected, required this.totalValue, required this.fillRate});
  final int total, active, filled, rejected, fillRate;
  final double totalValue;
  static const _muted = Color(0xFFD3EDEB);
  static const _colors = [Color(0xFFF2C57C), Color(0xFF8BE8CD), Color(0xFFAAC5EA), Color(0xFFCBD5E1)];

  String _formatValue(double value) {
    if (!value.isFinite) return '—';
    final digits = value.abs().toStringAsFixed(0);
    final groups = <String>[];
    var end = digits.length;
    var size = 3;
    while (end > 0) {
      final start = (end - size).clamp(0, end).toInt();
      groups.insert(0, digits.substring(start, end));
      end = start;
      size = 2;
    }
    return '${value < 0 ? '−' : ''}₹${groups.join(',')}';
  }

  @override
  Widget build(BuildContext context) {
    final other = (total - active - filled - rejected).clamp(0, total).toInt();
    final counts = [active, filled, rejected, if (other > 0) other];
    final names = ['Active', 'Filled', 'Closed', if (other > 0) 'Other'];
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      decoration: BoxDecoration(
          gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
              colors: [Color(0xFF073F50), Color(0xFF087F83), Color(0xFF32659D)]),
          borderRadius: BorderRadius.circular(14),
          boxShadow: const [BoxShadow(color: Color(0x26087F83), blurRadius: 14, offset: Offset(0, 5))]),
      child: ClipRRect(borderRadius: BorderRadius.circular(14), child: Stack(children: [
        Positioned(right: -50, top: -73, child: IgnorePointer(child: Container(width: 160, height: 160,
            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white12),
                boxShadow: const [BoxShadow(color: Color(0x0AFFFFFF), spreadRadius: 20), BoxShadow(color: Color(0x08FFFFFF), spreadRadius: 40)])))),
        Padding(padding: const EdgeInsets.fromLTRB(13, 11, 13, 11), child: Column(children: [
          Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Filled order value', style: TextStyle(color: _muted, fontSize: 10)),
              const SizedBox(height: 4),
              FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
                  child: Text(_formatValue(totalValue), style: _T.mono(size: 26, weight: FontWeight.w800, color: Colors.white))),
            ])),
            const SizedBox(width: 10),
            Container(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: .10),
                    border: Border.all(color: Colors.white24), borderRadius: BorderRadius.circular(8)),
                child: Column(children: [
                  const Text('FILL RATE', style: TextStyle(color: _muted, fontSize: 8, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 3),
                  Text('$fillRate%', style: _T.mono(size: 19, weight: FontWeight.w800, color: const Color(0xFFB5F5DF))),
                ])),
          ]),
          const SizedBox(height: 9),
          Row(children: [const Text('Order distribution', style: TextStyle(color: _muted, fontSize: 10)),
            const Spacer(), Text('$total orders', style: const TextStyle(color: _muted, fontSize: 10))]),
          const SizedBox(height: 6),
          LayoutBuilder(builder: (context, constraints) {
            final visible = [for (var i = 0; i < counts.length; i++) if (counts[i] > 0) i];
            final gapCount = (visible.length - 1).clamp(0, 3).toInt();
            final available = (constraints.maxWidth - 2.0 * gapCount).clamp(0.0, constraints.maxWidth).toDouble();
            final sum = counts.fold<int>(0, (a, b) => a + b);
            return ClipRRect(borderRadius: BorderRadius.circular(3), child: SizedBox(
              height: 5, width: constraints.maxWidth,
              child: Stack(children: [
                const Positioned.fill(child: ColoredBox(color: Colors.white12)),
                for (var j = 0; j < visible.length; j++)
                  AnimatedPositioned(key: ValueKey(visible[j]), duration: const Duration(milliseconds: 300),
                      curve: Curves.easeOut,
                      left: available * visible.take(j).fold<int>(0, (a, i) => a + counts[i]) / sum + j * 2.0,
                      width: available * counts[visible[j]] / sum, top: 0, bottom: 0,
                      child: DecoratedBox(decoration: BoxDecoration(color: _colors[visible[j]], borderRadius: BorderRadius.circular(2.5)))),
              ]),
            ));
          }),
          const SizedBox(height: 9),
          Row(children: [for (var i = 0; i < counts.length; i++) Expanded(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [Container(width: 6, height: 6, decoration: BoxDecoration(color: _colors[i], shape: BoxShape.circle)),
              const SizedBox(width: 5), Flexible(child: Text(names[i], style: const TextStyle(color: _muted, fontSize: 10)))]),
            const SizedBox(height: 4),
            Text(counts[i].toString().padLeft(2, '0'), style: _T.mono(size: 16, weight: FontWeight.w800, color: Colors.white)),
          ]))]),
        ])),
      ])),
    );
  }
}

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
      return LayoutBuilder(builder: (context, constraints) => ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [ConstrainedBox(constraints: BoxConstraints(minHeight: constraints.maxHeight), child: Center(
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
          ))]));
    }

    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
      itemCount: orders.length,
      itemBuilder: (ctx, i) {
        final order = orders[i];
        return TweenAnimationBuilder<double>(
          key: ValueKey(order.id),
          duration: Duration(milliseconds: 200 + i.clamp(0, 6).toInt() * 35),
          tween: Tween(begin: 0.0, end: 1.0),
          builder: (_, v, child) => Opacity(
            opacity: v.clamp(0.0, 1.0).toDouble(),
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
  const _OrderCard({
    required this.order,
    this.onTap,
  });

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

    _press = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 110),
    );

    _scale = Tween<double>(
      begin: 1.0,
      end: 0.985,
    ).animate(
      CurvedAnimation(
        parent: _press,
        curve: Curves.easeOut,
      ),
    );
  }

  @override
  void dispose() {
    _press.dispose();
    super.dispose();
  }

  // ─────────────────────────────────────────────
  // Status configuration
  // ─────────────────────────────────────────────

  ({Color color, String label}) get _status {

    return switch (widget.order.status) {
      OrderStatus.complete => (
      color: const Color(0xFF087F59),
      label: 'FILLED',
      ),

      OrderStatus.open => (
      color: const Color(0xFFA36308),
      label: 'OPEN',
      ),

      OrderStatus.pending => (
      color: const Color(0xFFA36308),
      label: 'PENDING',
      ),

      OrderStatus.rejected => (
      color: const Color(0xFFC43853),
      label: 'REJECTED',
      ),

      OrderStatus.cancelled => (
      color: const Color(0xFF64748B),
      label: 'CANCELLED',
      ),

      OrderStatus.unknown => (
      color: const Color(0xFF64748B),
      label: 'UNKNOWN',
      ),
    };
  }

  // ─────────────────────────────────────────────
  // Indian currency formatting
  // No additional package required
  // ─────────────────────────────────────────────

  String _formatCurrency(double amount) {
    if (!amount.isFinite) return '—';

    final parts = amount.abs().toStringAsFixed(2).split('.');
    final whole = parts[0];

    String formatted;

    if (whole.length <= 3) {
      formatted = whole;
    } else {
      final lastThree = whole.substring(whole.length - 3);
      String remaining = whole.substring(0, whole.length - 3);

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

      formatted = '${groups.join(',')},$lastThree';
    }

    return '${amount < 0 ? '−' : ''}₹$formatted.${parts[1]}';
  }

  // ─────────────────────────────────────────────
  // Relative timestamp
  // ─────────────────────────────────────────────

  String _timeAgo(DateTime date) {
    final diff = DateTime.now().difference(date);

    if (diff.inSeconds < 60) {
      return 'Just now';
    }

    if (diff.inMinutes < 60) {
      return '${diff.inMinutes} min ago';
    }

    if (diff.inHours < 24) {
      return '${diff.inHours}h ago';
    }

    if (diff.inDays < 7) {
      return '${diff.inDays}d ago';
    }

    const months = [
      'Jan', 'Feb', 'Mar', 'Apr',
      'May', 'Jun', 'Jul', 'Aug',
      'Sep', 'Oct', 'Nov', 'Dec',
    ];

    return '${date.day} ${months[date.month - 1]}';
  }

  // ─────────────────────────────────────────────
  // LEDGER PRO CARD
  // ─────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final o = widget.order;
    final status = _status;

    final sideColor = o.isBuy
        ? const Color(0xFF087F59)
        : const Color(0xFFC43853);

    final orderValue = o.price * o.quantity;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,

      onTapDown: widget.onTap == null
          ? null
          : (_) => _press.forward(),

      onTapUp: widget.onTap == null
          ? null
          : (_) => _press.reverse(),

      onTapCancel: () => _press.reverse(),

      onTap: widget.onTap,

      child: ScaleTransition(
        scale: _scale,

        child: Container(
          padding: const EdgeInsets.fromLTRB(
            13, 12, 13, 10,
          ),

          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color(0xFCFFFFFF),
                Color(0xF2F5FAFB),
                Color(0xE8E8F3F4),
              ],
            ),

            borderRadius: BorderRadius.circular(12),

            border: Border.all(
              color: const Color(0xFFD5E3E8),
              width: 1,
            ),

            boxShadow: const [
              BoxShadow(
                color: Color(0x0814253C),
                blurRadius: 10,
                offset: Offset(0, 3),
              ),
            ],
          ),

          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [

              // ── Symbol and order value ──────

              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [

                  Expanded(
                    flex: 5,
                    child: Column(
                      crossAxisAlignment:
                      CrossAxisAlignment.start,

                      children: [
                        Text(
                          o.symbol,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,

                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF14253C),
                            letterSpacing: -0.3,
                          ),
                        ),

                        const SizedBox(height: 5),

                        Wrap(
                          spacing: 5,
                          runSpacing: 4,
                          crossAxisAlignment:
                          WrapCrossAlignment.center,

                          children: [
                            Text(
                              o.action.toUpperCase(),

                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                color: sideColor,
                                letterSpacing: 0.3,
                              ),
                            ),

                            Text(
                              '· ${o.exchange} · ${o.orderType}',

                              style: const TextStyle(
                                fontSize: 10.5,
                                color: Color(0xFF64748B),
                                fontWeight: FontWeight.w500,
                              ),
                            ),

                            if (o.paperTrade)
                              Container(
                                padding:
                                const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 2,
                                ),

                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFF1D9),
                                  borderRadius:
                                  BorderRadius.circular(4),
                                ),

                                child: const Text(
                                  'PAPER',
                                  style: TextStyle(
                                    fontSize: 8,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFFA36308),
                                    letterSpacing: 0.3,
                                  ),
                                ),
                              ),

                            // Executing broker attribution.
                            if ((o.broker ?? '').isNotEmpty)
                              Container(
                                padding:
                                const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFE8EEF7),
                                  borderRadius:
                                  BorderRadius.circular(4),
                                ),
                                child: Text(
                                  NotificationRoutes.brokerLabel(
                                          o.broker)
                                      .toUpperCase(),
                                  style: const TextStyle(
                                    fontSize: 8,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF087F83),
                                    letterSpacing: 0.3,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(width: 10),

                  Expanded(
                    flex: 4,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [

                        const Text(
                          'Order value',

                          style: TextStyle(
                            fontSize: 10,
                            color: Color(0xFF64748B),
                            fontWeight: FontWeight.w500,
                          ),
                        ),

                        const SizedBox(height: 4),

                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,

                          child: Text(
                            _formatCurrency(orderValue),

                            style: const TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF14253C),
                              letterSpacing: -0.7,
                              fontFeatures: [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 11),

              Container(
                height: 1,
                color: const Color(0xFFD5E0ED),
              ),

              const SizedBox(height: 10),

              // ── Compact financial metrics ──

              Row(
                children: [

                  Expanded(
                    flex: 2,
                    child: _inlineMetric(
                      label: 'Qty',
                      value: '${o.quantity}',
                    ),
                  ),

                  const SizedBox(width: 6),

                  Expanded(
                    flex: 4,
                    child: _inlineMetric(
                      label: 'Price',
                      value: _formatCurrency(o.price),
                    ),
                  ),

                  const SizedBox(width: 8),

                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [

                      Container(
                        width: 6,
                        height: 6,

                        decoration: BoxDecoration(
                          color: status.color,
                          shape: BoxShape.circle,
                        ),
                      ),

                      const SizedBox(width: 5),

                      Text(
                        status.label,

                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          color: status.color,
                          letterSpacing: 0.25,
                        ),
                      ),
                    ],
                  ),
                ],
              ),

              // ── Rejection information ───────

              if (o.rejectionReason != null &&
                  o.rejectionReason!.trim().isNotEmpty) ...[

                const SizedBox(height: 10),

                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 8,
                  ),

                  decoration: BoxDecoration(
                    color: const Color(0x08C43853),

                    borderRadius: BorderRadius.circular(6),

                    border: Border.all(
                      color: const Color(0x18C43853),
                    ),
                  ),

                  child: Row(
                    crossAxisAlignment:
                    CrossAxisAlignment.start,

                    children: [

                      const Icon(
                        Icons.info_outline_rounded,
                        size: 14,
                        color: Color(0xFFC43853),
                      ),

                      const SizedBox(width: 7),

                      Expanded(
                        child: Text(
                          o.rejectionReason!,

                          style: const TextStyle(
                            fontSize: 11,
                            height: 1.35,
                            fontWeight: FontWeight.w500,
                            color: Color(0xFFC43853),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 9),

              // ── Minimal action footer ───────

              Row(
                children: [

                  const Icon(
                    Icons.access_time_rounded,
                    size: 12,
                    color: Color(0xFF64748B),
                  ),

                  const SizedBox(width: 5),

                  Text(
                    _timeAgo(o.placedAt),

                    style: const TextStyle(
                      fontSize: 10,
                      color: Color(0xFF64748B),
                      fontWeight: FontWeight.w500,
                    ),
                  ),

                  const Spacer(),

                  if (widget.onTap != null)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [

                        Text(
                          o.status.isActive
                              ? 'Manage order'
                              : 'View details',

                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFF087F83),
                            fontWeight: FontWeight.w700,
                          ),
                        ),

                        const SizedBox(width: 3),

                        const Icon(
                          Icons.chevron_right_rounded,
                          size: 15,
                          color: Color(0xFF087F83),
                        ),
                      ],
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────
  // Inline quantity / price helper
  // ─────────────────────────────────────────────

  Widget _inlineMetric({
    required String label,
    required String value,
  }) {
    return Row(
      children: [

        Text(
          label,

          style: const TextStyle(
            fontSize: 10.5,
            color: Color(0xFF64748B),
            fontWeight: FontWeight.w500,
          ),
        ),

        const SizedBox(width: 5),

        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,

            child: Text(
              value,

              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: Color(0xFF14253C),
                fontFeatures: [
                  FontFeature.tabularFigures(),
                ],
              ),
            ),
          ),
        ),
      ],
    );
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
      FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
          child: Text(value, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800,
              color: valueColor ?? _T.t1, fontFeatures: const [FontFeature.tabularFigures()]))),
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
          child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min,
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
                    _SheetRow(
                        label: 'Broker',
                        value: (o.broker ?? '').isEmpty
                            ? '—'
                            : NotificationRoutes.brokerLabel(o.broker)),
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
                          borderRadius: BorderRadius.circular(9)),
                      padding: const EdgeInsets.symmetric(vertical: 13),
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
                        ? Shimmer.fromColors(baseColor: Colors.white54, highlightColor: Colors.white,
                        child: const Icon(Icons.hourglass_top_rounded, size: 18))
                        : const Icon(Icons.cancel_outlined, size: 18),
                    label: Text(cancelling ? 'Cancelling…' : 'Cancel Order',
                        style: const TextStyle(fontSize: 15,
                            fontWeight: FontWeight.w800)),
                  ),
                ),
              ])),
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
        const SizedBox(width: 12),
        Expanded(child: Text(value, textAlign: TextAlign.end,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: valueColor ?? _T.t1,
              fontFamily: mono ? 'monospace' : null,
              letterSpacing: mono ? -0.3 : null,
            ))),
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
