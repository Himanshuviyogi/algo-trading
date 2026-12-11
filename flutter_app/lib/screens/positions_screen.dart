import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:http/http.dart' as http;
import 'package:shimmer/shimmer.dart';

import '../blocs/auth_bloc.dart';
import '../cubits/live_price_cubit.dart';
import '../cubits/order_cubit.dart';
import '../cubits/position_cubit.dart';
import '../models/order.dart';
import '../models/position.dart';
import '../repositories/order_repository.dart';
import '../repositories/position_repository.dart';
import '../services/order_service.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Design tokens — light glass palette (matches orders & strategies)
// ─────────────────────────────────────────────────────────────────────────────

abstract final class _T {
  static const bg       = Color(0xFFF4F7FC);
  static const surface  = Color(0xFFFFFFFF);
  static const surface2 = Color(0xFFE8EEF7);
  static const ink      = Color(0xFF14253C);
  static const divider  = Color(0xFFD5E0ED);
  static const primary  = Color(0xFF087F83);

  static const profit   = Color(0xFF087F59);
  static const profitBg = Color(0xFFE0F3EB);
  static const loss     = Color(0xFFC43853);
  static const lossBg   = Color(0xFFFBE6EB);

  static const t1 = Color(0xFF14253C);
  static const t2 = Color(0xFF52647B);
  static const t3 = Color(0xFF64748B);
  static const onInk1 = Color(0xFF14253C);
  static const onInk2 = Color(0xFF52647B);

  static const r16 = 16.0;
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

  static BoxDecoration card({Color? borderColor}) => BoxDecoration(
    gradient: const LinearGradient(colors: [Color(0xF5FFFFFF), Color(0xDDEAF4FA)], begin: Alignment.topLeft, end: Alignment.bottomRight),
    borderRadius: BorderRadius.circular(r20),
    border: Border.all(color: borderColor ?? divider, width: 1),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// PositionsScreen
// ─────────────────────────────────────────────────────────────────────────────

class PositionsScreen extends StatelessWidget {
  const PositionsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final authState = context.read<AuthBloc>().state;
    if (authState is! AuthAuthenticated) {
      return const Scaffold(body: Center(child: Text('Not authenticated')));
    }
    return BlocProvider<PositionCubit>(
      create: (ctx) => PositionCubit(
        positionRepository: ctx.read<PositionRepository>(),
        livePriceCubit:     ctx.read<LivePriceCubit>(),
        userId:             authState.uid,
      )..loadPositions(),
      child: const _PositionsView(),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// _PositionsView
// ─────────────────────────────────────────────────────────────────────────────

class _PositionsView extends StatefulWidget {
  const _PositionsView();

  @override
  State<_PositionsView> createState() => _PositionsViewState();
}

class _PositionsViewState extends State<_PositionsView> {
  bool _syncing = false;

  Future<void> _syncPositions() async {
    if (_syncing) return;
    setState(() => _syncing = true);
    try {
      final authState = context.read<AuthBloc>().state;
      if (authState is! AuthAuthenticated) return;
      const serverUrl = String.fromEnvironment(
          'PRICE_SERVER_URL', defaultValue: 'http://31.172.87.141:3002');
      final user  = FirebaseAuth.instance.currentUser;
      final token = user != null ? await user.getIdToken(true) : null;
      await http.post(
        Uri.parse('$serverUrl/sync-positions/${authState.uid}'),
        headers: {
          'Content-Type': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
      ).timeout(const Duration(seconds: 15));
    } catch (_) {
      // Silent — Firestore stream will surface real errors.
    } finally {
      if (mounted) {
        context.read<PositionCubit>().loadPositions();
        setState(() => _syncing = false);
      }
    }
  }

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
                borderRadius: BorderRadius.circular(11), color: _T.ink),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(11),
              child: Image.asset('assets/images/small_logo.png'),
            ),
          ),
          const SizedBox(width: 10),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Positions',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 20,
                    color: _T.t1, letterSpacing: -0.3)),
            const Text('Live unrealised P&L',
                style: TextStyle(fontSize: 12, color: _T.t2)),
          ]),
        ]),
        actions: [
          IconButton(
            tooltip: 'Sync from broker',
            icon: Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: _T.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: _T.divider),
              ),
              child: _syncing
                  ? const SizedBox(
                  width: 16, height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2,
                      color: _T.primary))
                  : const Icon(Icons.sync_rounded, color: _T.primary, size: 18),
            ),
            onPressed: _syncing ? null : _syncPositions,
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: DecoratedBox(
        decoration: const BoxDecoration(gradient: LinearGradient(
          begin: Alignment.topLeft, end: Alignment.bottomRight,
          colors: [Color(0xFFF4F7FC), Color(0xFFE0F3F1), Color(0xFFDCE8FC)],
        )),
        child: BlocBuilder<PositionCubit, PositionState>(
          builder: (ctx, state) {
            if (state is PositionLoading) return _buildShimmer();
            if (state is PositionError)   return _buildError(ctx, state.message);
            if (state is PositionLoaded)  return _buildLoaded(ctx, state);
            return const SizedBox.shrink();
          },
        ),
      ),
    );
  }

  // ── Loaded ───────────────────────────────────────────────────────────────

  Widget _buildLoaded(BuildContext context, PositionLoaded state) {
    return RefreshIndicator(
      color: _T.primary,
      backgroundColor: _T.surface,
      onRefresh: _syncPositions,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [

          // ── Summary header ─────────────────────────────────────────────
          SliverToBoxAdapter(
            child: _PnlHeader(
              totalPnl:        state.totalPnl,
              totalPnlPercent: state.totalPnlPercent,
              positionCount:   state.positions.length,
            ),
          ),

          if (state.isEmpty)
            SliverFillRemaining(
                hasScrollBody: false, child: _buildEmpty())
          else ...[

            // Section label
            const SliverPadding(
              padding: EdgeInsets.fromLTRB(20, 16, 20, 8),
              sliver: SliverToBoxAdapter(
                child: Text('OPEN POSITIONS',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700,
                        color: _T.t3, letterSpacing: 0.8)),
              ),
            ),

            // Position cards
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                      (ctx, i) {
                    final pos = state.positions[i];
                    final auth = context.read<AuthBloc>().state as AuthAuthenticated;
                    return TweenAnimationBuilder<double>(
                      key:      ValueKey(pos.id),
                      duration: Duration(milliseconds: 200 + i * 45),
                      tween:    Tween(begin: 0.0, end: 1.0),
                      builder:  (_, v, child) => Opacity(
                        opacity: v.clamp(0.0, 1.0),
                        child:   Transform.translate(
                            offset: Offset(0, 14 * (1 - v)), child: child),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: BlocProvider<OrderCubit>(
                          key:    ValueKey('cubit_${pos.id}'),
                          create: (ctx) => OrderCubit(
                            orderRepository: ctx.read<OrderRepository>(),
                            orderService:    OrderService.instance,
                            userId:          auth.uid,
                          ),
                          child: _PositionCard(position: pos),
                        ),
                      ),
                    );
                  },
                  childCount: state.positions.length,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ── Empty ────────────────────────────────────────────────────────────────

  Widget _buildEmpty() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 40),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Container(
          width: 72, height: 72,
          decoration: BoxDecoration(
            color: _T.surface2,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: _T.divider),
          ),
          child: const Icon(Icons.candlestick_chart_rounded,
              size: 32, color: _T.t3),
        ),
        const SizedBox(height: 20),
        const Text('No open positions',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800,
                color: _T.t1)),
        const SizedBox(height: 8),
        const Text(
          'Positions will appear here once\norders are filled by the broker.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: _T.t2, height: 1.55),
        ),
        const SizedBox(height: 24),
        OutlinedButton.icon(
          onPressed: _syncPositions,
          icon: const Icon(Icons.sync_rounded, size: 16),
          label: const Text('Sync from broker'),
          style: OutlinedButton.styleFrom(
            foregroundColor: _T.primary,
            side: const BorderSide(color: _T.primary),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
          ),
        ),
      ]),
    );
  }

  // ── Error ────────────────────────────────────────────────────────────────

  Widget _buildError(BuildContext context, String message) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.cloud_off_rounded, size: 48, color: _T.t3),
          const SizedBox(height: 16),
          const Text('Failed to load positions',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700,
                  color: _T.t1)),
          const SizedBox(height: 8),
          Text(message,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: _T.t2, height: 1.5)),
          const SizedBox(height: 24),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: _T.primary,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 12),
            ),
            onPressed: () => context.read<PositionCubit>().loadPositions(),
            icon: const Icon(Icons.refresh_rounded, size: 16),
            label: const Text('Retry',
                style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ]),
      ),
    );
  }

  // ── Shimmer ──────────────────────────────────────────────────────────────

  Widget _buildShimmer() {
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      itemCount: 4,
      itemBuilder: (_, __) => const _ShimmerCard(),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// P&L summary header — light glass surface
// ─────────────────────────────────────────────────────────────────────────────

class _PnlHeader extends StatelessWidget {
  const _PnlHeader({
    required this.totalPnl,
    required this.totalPnlPercent,
    required this.positionCount,
  });
  final double totalPnl, totalPnlPercent;
  final int positionCount;

  @override
  Widget build(BuildContext context) {
    final profit = totalPnl >= 0;
    final sign   = profit ? '+' : '';
    final pnlCol = profit ? _T.profit : _T.loss;

    return Container(
      margin:  const EdgeInsets.fromLTRB(16, 12, 16, 4),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [const Color(0xF5FFFFFF), profit ? const Color(0xDDE0F3EB) : const Color(0xDDFBE6EB)], begin: Alignment.topLeft, end: Alignment.bottomRight),
        border: Border.all(color: pnlCol.withValues(alpha: 0.2)),
        borderRadius: BorderRadius.circular(_T.r20),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [

        // Left: big P&L number
        Expanded(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Unrealised P&L',
              style: TextStyle(fontSize: 11, color: _T.onInk2,
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          TweenAnimationBuilder<double>(
            duration: const Duration(milliseconds: 700),
            curve:    Curves.easeOutCubic,
            tween:    Tween(begin: 0, end: totalPnl),
            builder:  (_, v, __) => Text(
              '${v < 0 ? '-' : '+'}₹${v.abs().toStringAsFixed(2)}',
              style: _T.mono(size: 28, weight: FontWeight.w900,
                  color: pnlCol),
            ),
          ),
          const SizedBox(height: 8),
          Row(children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: pnlCol.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(
                  profit
                      ? Icons.arrow_upward_rounded
                      : Icons.arrow_downward_rounded,
                  size: 10, color: pnlCol,
                ),
                const SizedBox(width: 3),
                Text('$sign${totalPnlPercent.toStringAsFixed(2)}%',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800,
                        color: pnlCol)),
              ]),
            ),
            const SizedBox(width: 10),
            Text(
              '$positionCount position${positionCount == 1 ? '' : 's'} open',
              style: const TextStyle(fontSize: 11, color: _T.onInk2),
            ),
          ]),
        ])),

        // Right: trend icon
        Container(
          width: 52, height: 52,
          decoration: BoxDecoration(
            color: pnlCol.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Icon(
            profit
                ? Icons.trending_up_rounded
                : Icons.trending_down_rounded,
            color: pnlCol, size: 26,
          ),
        ),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Position card
// ─────────────────────────────────────────────────────────────────────────────

class _PositionCard extends StatefulWidget {
  const _PositionCard({required this.position});
  final AlgoPosition position;

  @override
  State<_PositionCard> createState() => _PositionCardState();
}

class _PositionCardState extends State<_PositionCard>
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

  Future<void> _confirmClose(BuildContext context, double livePrice) async {
    final pos         = widget.position;
    final closePrice  = livePrice;

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => _CloseSheet(position: pos, closePrice: closePrice),
    );
    if (confirmed != true || !context.mounted) return;

    final closeAction = pos.action.toUpperCase() == 'BUY' ? 'SELL' : 'BUY';
    final authState = context.read<AuthBloc>().state as AuthAuthenticated;

    try {
      final result = await OrderService.instance.placeOrder(
        userId:    authState.uid,
        signalId:  pos.signalId,
        symbol:    pos.symbol,
        exchange:  pos.exchange,
        action:    closeAction,
        orderType: 'MARKET',
        quantity:  pos.quantity,
        price:     closePrice,
      );
      final now = DateTime.now();
      await context.read<OrderRepository>().createOrder(
        AlgoOrder(
          id:           result.firestoreOrderId,
          signalId:     pos.signalId,
          userId:       authState.uid,
          symbol:       pos.symbol,
          exchange:     pos.exchange,
          action:       closeAction,
          orderType:    'MARKET',
          quantity:     pos.quantity,
          price:        closePrice,
          angelOrderId: result.angelOrderId,
          status:       OrderStatus.pending,
          placedAt:     now,
          updatedAt:    now,
        ),
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Close order placed for ${pos.symbol}'),
          backgroundColor: _T.profit,
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.all(16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ));
      }
    } on OrderBlockedException catch (e) {
      _snack(context, e.reason, error: true);
    } on OrderServerException catch (e) {
      _snack(context, e.message, error: true);
    } catch (e) {
      _snack(context, e.toString(), error: true);
    }
  }

  void _snack(BuildContext ctx, String msg, {bool error = false}) {
    if (!ctx.mounted) return;
    ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: error ? _T.loss : _T.profit,
      behavior: SnackBarBehavior.floating,
      margin: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<LivePriceCubit, LivePriceState>(
      buildWhen: (prev, curr) =>
      prev.prices[widget.position.symbol]?.ltp !=
          curr.prices[widget.position.symbol]?.ltp,
      builder: (ctx, priceState) {
        final pos    = widget.position;
        final ltp    = priceState.ltp(pos.symbol) ?? pos.currentPrice;
        final isBuy  = pos.action.toUpperCase() == 'BUY';

        // Live P&L
        final livePnl    = isBuy
            ? (ltp - pos.avgPrice) * pos.quantity
            : (pos.avgPrice - ltp) * pos.quantity;
        final costBasis  = pos.avgPrice * pos.quantity;
        final livePnlPct = costBasis > 0 ? (livePnl / costBasis) * 100 : 0.0;
        final isProfit   = livePnl >= 0;
        final pnlColor   = isProfit ? _T.profit : _T.loss;
        final pnlBg      = isProfit ? _T.profitBg : _T.lossBg;
        final sign       = isProfit ? '+' : '';

        // Progress bar: where is ltp between SL and target?
        // Not available on AlgoPosition model — shown on strategy card instead.

        return GestureDetector(
          onTapDown:   (_) => _press.forward(),
          onTapUp:     (_) => _press.reverse(),
          onTapCancel: ()  => _press.reverse(),
          child: ScaleTransition(
            scale: _scale,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(_T.r20),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                child: Container(
                  decoration: _T.card(
                    borderColor: isProfit
                        ? _T.profit.withValues(alpha: 0.25)
                        : _T.loss.withValues(alpha: 0.25),
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start,
                      children: [

                        // ── Colour accent bar on top ──────────────────────────
                        Container(
                          height: 3,
                          decoration: BoxDecoration(
                            color: pnlColor,
                            borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(_T.r20)),
                          ),
                        ),

                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start, children: [

                            // ── Row 1: avatar + symbol + P&L chip ──────────────
                            Row(children: [
                              // Symbol avatar
                              Container(
                                width: 44, height: 44,
                                decoration: BoxDecoration(
                                  color: pnlColor.withValues(alpha: 0.08),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                      color: pnlColor.withValues(alpha: 0.2)),
                                ),
                                child: Center(child: Text(
                                  pos.symbol.length >= 2
                                      ? pos.symbol.substring(0, 2)
                                      : pos.symbol,
                                  style: TextStyle(fontWeight: FontWeight.w900,
                                      fontSize: 13, color: pnlColor,
                                      letterSpacing: 0.5),
                                )),
                              ),
                              const SizedBox(width: 12),

                              // Symbol + exchange
                              Expanded(child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Row(children: [
                                  Text(pos.symbol,
                                      style: const TextStyle(fontSize: 15,
                                          fontWeight: FontWeight.w800, color: _T.t1)),
                                  const SizedBox(width: 7),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 7, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: isBuy ? _T.profitBg : _T.lossBg,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(pos.action.toUpperCase(),
                                        style: TextStyle(fontSize: 10,
                                            fontWeight: FontWeight.w900,
                                            color: isBuy ? _T.profit : _T.loss,
                                            letterSpacing: 0.5)),
                                  ),
                                ]),
                                const SizedBox(height: 2),
                                Text('${pos.exchange} · ${pos.quantity} qty',
                                    style: const TextStyle(
                                        fontSize: 11, color: _T.t3)),
                              ])),

                              // P&L % chip
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 6),
                                decoration: BoxDecoration(
                                  color: pnlBg,
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text('$sign${livePnlPct.toStringAsFixed(2)}%',
                                    style: _T.mono(
                                        size: 12, weight: FontWeight.w800,
                                        color: pnlColor)),
                              ),
                            ]),

                            const SizedBox(height: 14),
                            Divider(height: 1, color: _T.divider),
                            const SizedBox(height: 12),

                            // ── Row 2: avg price / live price / P&L ₹ ──────────
                            Row(children: [
                              _Stat(label: 'AVG',
                                  value: '₹${pos.avgPrice.toStringAsFixed(2)}'),
                              _vSep(),
                              _LivePriceWidget(
                                  symbol: pos.symbol, fallback: pos.currentPrice,
                                  avgPrice: pos.avgPrice),
                              const Spacer(),
                              Column(crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    const Text('P&L',
                                        style: TextStyle(fontSize: 9,
                                            fontWeight: FontWeight.w700, color: _T.t3,
                                            letterSpacing: 0.5)),
                                    const SizedBox(height: 2),
                                    Text('${isProfit ? '+' : '-'}₹${livePnl.abs().toStringAsFixed(2)}',
                                        style: _T.mono(size: 15, weight: FontWeight.w800,
                                            color: pnlColor)),
                                  ]),
                            ]),

                            // ── Progress bar: not available on position model ──

                            const SizedBox(height: 14),

                            // ── Action row: close button ───────────────────────
                            BlocBuilder<OrderCubit, OrderState>(
                              builder: (ctx, orderState) {
                                final placing = orderState is OrderPlacing;
                                final placed  = orderState is OrderPlaced;
                                return SizedBox(
                                  width: double.infinity,
                                  child: FilledButton.icon(
                                    style: FilledButton.styleFrom(
                                      backgroundColor: placed
                                          ? _T.profit
                                          : _T.loss.withValues(alpha: placing ? 0.5 : 1.0),
                                      shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(14)),
                                      padding: const EdgeInsets.symmetric(vertical: 13),
                                    ),
                                    onPressed: (placing || placed) ? null
                                        : () => _confirmClose(ctx, ltp),
                                    icon: placing
                                        ? const SizedBox(width: 15, height: 15,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2, color: Colors.white))
                                        : Icon(
                                        placed
                                            ? Icons.check_rounded
                                            : Icons.close_rounded,
                                        size: 16),
                                    label: Text(
                                      placing ? 'Placing order…'
                                          : placed ? 'Order placed'
                                          : 'Close Position',
                                      style: const TextStyle(
                                          fontSize: 13, fontWeight: FontWeight.w800),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ]),
                        ),
                      ]),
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
// Stat label + value column
// ─────────────────────────────────────────────────────────────────────────────

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});
  final String label, value;

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w700,
          color: _T.t3, letterSpacing: 0.5)),
      const SizedBox(height: 2),
      Text(value, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700,
          color: _T.t2,
          fontFeatures: const [FontFeature.tabularFigures()])),
    ]);
  }
}

Widget _vSep() => Container(
    width: 1, height: 32,
    margin: const EdgeInsets.symmetric(horizontal: 8),
    color: _T.divider);

// ─────────────────────────────────────────────────────────────────────────────
// Live price widget with flash animation
// ─────────────────────────────────────────────────────────────────────────────

class _LivePriceWidget extends StatefulWidget {
  const _LivePriceWidget({
    required this.symbol,
    required this.fallback,
    required this.avgPrice,
  });
  final String symbol;
  final double fallback, avgPrice;

  @override
  State<_LivePriceWidget> createState() => _LivePriceWidgetState();
}

class _LivePriceWidgetState extends State<_LivePriceWidget>
    with SingleTickerProviderStateMixin {
  late AnimationController _flash;
  late Animation<Color?> _flashColor;
  double? _prev;

  @override
  void initState() {
    super.initState();
    _flash = AnimationController(vsync: this,
        duration: const Duration(milliseconds: 400));
    _flashColor = ColorTween(
        begin: Colors.transparent, end: Colors.transparent).animate(_flash);
  }

  @override
  void dispose() { _flash.dispose(); super.dispose(); }

  void _tick(double ltp) {
    if (_prev == null) { _prev = ltp; return; }
    if (ltp == _prev) return;
    final up = ltp > _prev!;
    _prev = ltp;
    _flashColor = ColorTween(
      begin: up
          ? _T.profit.withValues(alpha: 0.2)
          : _T.loss.withValues(alpha: 0.2),
      end: Colors.transparent,
    ).animate(CurvedAnimation(parent: _flash, curve: Curves.easeOut));
    _flash.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<LivePriceCubit, LivePriceState>(
      buildWhen: (prev, curr) =>
      prev.prices[widget.symbol]?.ltp != curr.prices[widget.symbol]?.ltp,
      builder: (_, state) {
        final tick = state.prices[widget.symbol];
        final ltp  = tick?.ltp ?? widget.fallback;
        if (tick != null) _tick(ltp);

        final isUp    = ltp >= widget.avgPrice;
        final col     = isUp ? _T.profit : _T.loss;

        return AnimatedBuilder(
          animation: _flash,
          builder: (_, child) => Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            decoration: BoxDecoration(
              color: _flashColor.value,
              borderRadius: BorderRadius.circular(6),
            ),
            child: child,
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('LIVE',
                style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700,
                    color: _T.t3, letterSpacing: 0.5)),
            const SizedBox(height: 2),
            Row(mainAxisSize: MainAxisSize.min, children: [
              Text('₹${ltp.toStringAsFixed(2)}',
                  style: _T.mono(size: 14, weight: FontWeight.w700, color: col)),
              const SizedBox(width: 2),
              Icon(
                isUp
                    ? Icons.arrow_drop_up_rounded
                    : Icons.arrow_drop_down_rounded,
                size: 18, color: col,
              ),
            ]),
          ]),
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Close confirmation bottom sheet
// ─────────────────────────────────────────────────────────────────────────────

class _CloseSheet extends StatelessWidget {
  const _CloseSheet({required this.position, required this.closePrice});
  final AlgoPosition position;
  final double closePrice;

  @override
  Widget build(BuildContext context) {
    final pos         = position;
    final isBuy       = pos.action.toUpperCase() == 'BUY';
    final closeAction = isBuy ? 'SELL' : 'BUY';
    final estPnl      = isBuy
        ? (closePrice - pos.avgPrice) * pos.quantity
        : (pos.avgPrice - closePrice) * pos.quantity;
    final isProfit = estPnl >= 0;
    final pnlColor = isProfit ? _T.profit : _T.loss;

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(colors: [Color(0xFFF4F7FC), Color(0xFFE0F3F1)], begin: Alignment.topLeft, end: Alignment.bottomRight),
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.fromLTRB(
          20, 0, 20, MediaQuery.of(context).padding.bottom + 24),
      child: Column(mainAxisSize: MainAxisSize.min, children: [

        // Handle
        Center(child: Container(
          margin: const EdgeInsets.only(top: 12, bottom: 20),
          width: 36, height: 4,
          decoration: BoxDecoration(
              color: _T.divider, borderRadius: BorderRadius.circular(2)),
        )),

        // Icon
        Container(
          width: 56, height: 56,
          decoration: BoxDecoration(
              color: _T.lossBg, borderRadius: BorderRadius.circular(18)),
          child: const Icon(Icons.close_rounded, color: _T.loss, size: 28),
        ),
        const SizedBox(height: 14),

        Text('Close ${pos.symbol}?',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800,
                color: _T.t1)),
        const SizedBox(height: 6),
        Text(
          'Places a $closeAction MARKET order for ${pos.quantity} ${pos.quantity == 1 ? "share" : "shares"}.',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 13, color: _T.t2),
        ),
        const SizedBox(height: 20),

        // Summary card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: _T.surface,
            borderRadius: BorderRadius.circular(_T.r16),
            border: Border.all(color: _T.divider),
          ),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
            _SheetStat(label: 'Avg entry',   value: '₹${pos.avgPrice.toStringAsFixed(2)}'),
            _sheetDiv(),
            _SheetStat(label: 'Close est.', value: '₹${closePrice.toStringAsFixed(2)}'),
            _sheetDiv(),
            _SheetStat(
              label: 'Est. P&L',
              value: '${isProfit ? '+' : '-'}₹${estPnl.abs().toStringAsFixed(2)}',
              valueColor: pnlColor,
            ),
          ]),
        ),

        const SizedBox(height: 20),

        Row(children: [
          Expanded(
            child: OutlinedButton(
              onPressed: () => Navigator.pop(context, false),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
                side: const BorderSide(color: _T.divider),
                foregroundColor: _T.t2,
              ),
              child: const Text('Cancel',
                  style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: FilledButton(
              onPressed: () => Navigator.pop(context, true),
              style: FilledButton.styleFrom(
                backgroundColor: _T.loss,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              child: const Text('Confirm Close',
                  style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ),
        ]),
      ]),
    );
  }

  static Widget _sheetDiv() => Container(
      width: 1, height: 36, color: _T.divider);
}

class _SheetStat extends StatelessWidget {
  const _SheetStat(
      {required this.label, required this.value, this.valueColor});
  final String label, value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Text(label,
          style: const TextStyle(fontSize: 10, color: _T.t3,
              fontWeight: FontWeight.w600)),
      const SizedBox(height: 4),
      Text(value,
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800,
              color: valueColor ?? _T.t1)),
    ]);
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
      baseColor:     const Color(0xFFD5E0ED),
      highlightColor: const Color(0xFFF4F7FC),
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: _T.surface,
          borderRadius: BorderRadius.circular(_T.r20),
          border: Border.all(color: _T.divider),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            _box(44, 44, r: 14),
            const SizedBox(width: 12),
            Expanded(child: Column(
                crossAxisAlignment: CrossAxisAlignment.start, children: [
              _box(13, 110),
              const SizedBox(height: 8),
              _box(10, 80),
            ])),
            _box(28, 70, r: 20),
          ]),
          const SizedBox(height: 14),
          _box(1, double.infinity),
          const SizedBox(height: 14),
          Row(children: [
            _box(32, 70),
            const SizedBox(width: 28),
            _box(32, 80),
            const Spacer(),
            _box(32, 60),
          ]),
          const SizedBox(height: 14),
          _box(6, double.infinity, r: 3),
          const SizedBox(height: 14),
          _box(44, double.infinity, r: 14),
        ]),
      ),
    );
  }

  static Widget _box(double h, double w, {double r = 6}) => Container(
      height: h,
      width:  w == double.infinity ? null : w,
      decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(r)));
}
