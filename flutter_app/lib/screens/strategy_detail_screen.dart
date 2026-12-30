import 'dart:ui';
import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:shimmer/shimmer.dart';

import '../cubits/live_price_cubit.dart';
import '../cubits/entitlement_cubit.dart';
import '../services/live_price_service.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Light frosted glass tokens — matches dashboard and strategies screens.
// Pearl base, mint and ice-blue gradients, readable semantic colors.
// ─────────────────────────────────────────────────────────────────────────────

abstract final class _ST {
  static const bg       = Color(0xFFE9F4F2);
  static const surface  = Color(0xEBFFFFFF);
  static const surface2 = Color(0xFFEAF1F8);
  static const ink      = Color(0xFF14253C);
  static const divider  = Color(0xFFD5E0ED);

  static const primary  = Color(0xFF087F83);
  static const signal   = Color(0xFF087F59);

  static const profit   = Color(0xFF087F59);
  static const loss     = Color(0xFFC43853);
  static const warning  = Color(0xFFA36308);
  static const info     = Color(0xFF3467B5);

  static const t1 = Color(0xFF14253C);
  static const t2 = Color(0xFF52647B);
  static const t3 = Color(0xFF64748B);
  static const onInk1 = Color(0xFF14253C);
  static const onInk2 = Color(0xFF52647B);

  static const r10 = 10.0;
  static const r14 = 14.0;
  static const r18 = 18.0;
  static const r24 = 24.0;

  static TextStyle numeral({
    required double size,
    required FontWeight weight,
    required Color color,
    double letterSpacing = -0.4,
  }) {
    return TextStyle(
      fontSize: size,
      fontWeight: weight,
      color: color,
      letterSpacing: letterSpacing,
      fontFeatures: const [FontFeature.tabularFigures()],
      height: 1.0,
    );
  }

  static BoxDecoration card({Color? borderColor}) => BoxDecoration(
    gradient: const LinearGradient(
      begin: Alignment.topLeft, end: Alignment.bottomRight,
      colors: [Color(0xFCFFFFFF), Color(0xEAF1F8FA)],
    ),
    boxShadow: const [BoxShadow(color: Color(0x09274A70), blurRadius: 16, offset: Offset(0, 5))],
    borderRadius: BorderRadius.circular(r18),
    border: Border.all(color: borderColor ?? divider, width: 1),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// StrategyDetailScreen
//
// Receives route extra:
//   {
//     'docId':     String,
//     'uid':       String,
//     'isOwn':     bool,
//     'data': {
//       'label', 'symbol', 'category', 'type', 'action',
//       'entry', 'target', 'sl', 'duration', 'badge',
//       'status', 'dropEnabled', 'isPublished', 'confidence',
//       'tags', 'quantity', 'description'
//     }
//   }
// ─────────────────────────────────────────────────────────────────────────────

class StrategyDetailScreen extends StatefulWidget {
  final String docId;
  final String uid;
  final bool isOwn;
  final Map<String, dynamic> data;

  const StrategyDetailScreen({
    super.key,
    required this.docId,
    required this.uid,
    required this.isOwn,
    required this.data,
  });

  @override
  State<StrategyDetailScreen> createState() => _StrategyDetailScreenState();
}

class _StrategyDetailScreenState extends State<StrategyDetailScreen> {
  bool _closing   = false;
  bool _deploying = false;

  // Convenience getters
  String get _label       => widget.data['label'] as String? ?? '—';
  String get _symbol      => widget.data['symbol'] as String? ?? '';
  String get _category    => widget.data['category'] as String? ?? 'stocks';
  String get _type        => widget.data['type'] as String? ?? '';
  String get _action      => widget.data['action'] as String? ?? 'BUY';
  double get _entry       => (widget.data['entry']  as num?)?.toDouble()  ?? 0;
  double get _target      => (widget.data['target'] as num?)?.toDouble()  ?? 0;
  double get _target2     => (widget.data['target2'] as num?)?.toDouble() ?? 0;
  double get _sl          => (widget.data['sl']     as num?)?.toDouble()  ?? 0;
  String get _duration    => widget.data['duration']    as String? ?? '';
  String get _status      => widget.data['status']      as String? ?? 'live';
  bool   get _dropEnabled => widget.data['dropEnabled'] as bool?   ?? false;
  bool   get _isPaperTrade => widget.data['paper_trade'] as bool?  ?? false;
  bool   get _isPublished => widget.data['isPublished'] as bool?   ?? true;
  String get _confidence  => widget.data['confidence']  as String? ?? '';
  List<String> get _tags  => List<String>.from(widget.data['tags'] as List? ?? []);
  int    get _quantity    => (widget.data['quantity']   as num?)?.toInt()  ?? 1;
  // Engine-stamped exit P&L (written by onPositionMonitor and by _closeStrategy).
  double? get _realisedPnlRs  => (widget.data['realised_pnl_rs']  as num?)?.toDouble();
  double? get _realisedPnlPct => (widget.data['realised_pnl_pct'] as num?)?.toDouble();
  // Engine-stamped exit price (used as LTP baseline for closed strategies).
  double? get _exitLtp => (widget.data['exit_ltp'] as num?)?.toDouble();
  String get _description => widget.data['description'] as String? ?? '';
  // New fields
  String get _orderType     => widget.data['orderType']     as String? ?? 'LIMIT';
  String get _execMode      => widget.data['execMode']      as String? ?? 'immediate';
  bool   get _trailSL       => widget.data['trailingSL']    as bool?   ?? false;
  String get _trailSLMode   => widget.data['trailingSLMode'] as String? ?? 'points';
  double get _trailSLValue  => (widget.data['trailingSLValue'] as num?)?.toDouble() ?? 0;
  bool   get _autoExecute   => widget.data['autoExecute']   as bool?   ?? false;
  String get _sizeMode      => widget.data['sizeMode']      as String? ?? 'qty';
  bool   get _isBracket     => widget.data['bracketOrder']  as bool?   ?? false;
  // Product type / validity / valid-till
  String get _productType   => widget.data['productType']   as String? ?? 'CNC';
  String get _validity      => widget.data['validity']      as String? ?? 'DAY';
  DateTime? get _validTill  {
    final v = widget.data['validTill'];
    if (v is DateTime) return v;
    if (v is String) return DateTime.tryParse(v);
    return null;
  }

  bool get _isClosed => _status == 'closed' ||
      _status == 'target_hit' ||
      _status == 'sl_hit' ||
      _status == 'hit_target' ||    // legacy
      _status == 'stoploss_hit';    // legacy
  bool get _isWatching       => _status == 'watching';
  bool get _isInPosition     => _status == 'in_position';
  bool get _isDraft          => _status == 'active';
  bool get _isOrderRejected  => _status == 'order_rejected';
  bool get _isBrokerExpiredRejection => widget.data['broker_session_expired'] as bool? ?? false;
  bool get _isDropArmed      => _isWatching || (_dropEnabled && !_isPublished);
  bool get _isBuy            => _action.toUpperCase() == 'BUY';

  @override
  void initState() {
    super.initState();
    if (_symbol.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          context.read<LivePriceCubit>()
            ..connect()
            ..subscribe([_symbol]);
        }
      });
    }
  }

  // ── Close strategy ────────────────────────────────────────────────────────

  Future<void> _closeStrategy(double exitPrice) async {
    if (widget.uid.isEmpty || widget.docId.isEmpty) return;
    setState(() => _closing = true);

    // Compute realised P&L so getDailyLossRs() on the backend counts this close.
    final entryLtp = (widget.data['entry_ltp'] as num?)?.toDouble() ?? _entry;
    final pnlRs = entryLtp > 0
        ? (_isBuy
        ? (exitPrice - entryLtp) * _quantity
        : (entryLtp - exitPrice) * _quantity)
        : 0.0;
    final pnlPct =
    entryLtp > 0 ? (pnlRs / (entryLtp * _quantity)) * 100 : 0.0;

    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(widget.uid)
          .collection('strategies')
          .doc(widget.docId)
          .update({
        'status': 'closed',
        'trade.exit_price': exitPrice,
        'trade.exit_date': FieldValue.serverTimestamp(),
        // exited_at is queried by getDailyLossRs() on the backend.
        // Without this field, manually-closed losses are not counted
        // toward the daily loss limit.
        'exited_at': FieldValue.serverTimestamp(),
        'realised_pnl_rs': pnlRs,
        'realised_pnl_pct': pnlPct,
        'meta.updated_at': FieldValue.serverTimestamp(),
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Strategy closed.'),
            backgroundColor: _ST.profit,
            behavior: SnackBarBehavior.floating,
            margin: const EdgeInsets.all(16),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12)),
          ),
        );
        context.pop();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed: $e'),
            backgroundColor: _ST.loss,
            behavior: SnackBarBehavior.floating,
            margin: const EdgeInsets.all(16),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12)),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _closing = false);
    }
  }

  // ── Deploy strategy (draft → watching) ────────────────────────────────────
  Future<void> _deployStrategy() async {
    if (widget.uid.isEmpty || widget.docId.isEmpty) return;

    final ent = context.read<EntitlementCubit>().state;
    final isPaper = (widget.data['paper_trade'] as bool? ?? false);
    final isAdminSource = (widget.data['source'] as String? ?? 'user') == 'admin';

    // ── Subscription limit gates ─────────────────────────────────────────────
    // Admin strategies count against adminStrategies limit; user strategies
    // against liveDeployments / paperDeployments.
    final String? reason = isAdminSource
        ? ent.adminStrategyLimitReason
        : ent.deployLimitReason(paper: isPaper);

    if (reason != null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(reason),
            backgroundColor: _ST.loss,
            behavior: SnackBarBehavior.floating,
            margin: const EdgeInsets.all(16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        );
      }
      return;
    }

    setState(() => _deploying = true);
    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(widget.uid)
          .collection('strategies')
          .doc(widget.docId)
          .update({
        'status': 'watching',
        'auto_execute': true,
        'meta.updated_at': FieldValue.serverTimestamp(),
        'deployed_at': FieldValue.serverTimestamp(),
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Row(children: [
              Icon(Icons.rocket_launch_rounded, color: Colors.white, size: 18),
              SizedBox(width: 10),
              Text('Strategy deployed! Engine is now watching.'),
            ]),
            backgroundColor: _ST.profit,
            behavior: SnackBarBehavior.floating,
            margin: const EdgeInsets.all(16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        );
        context.pop(); // go back to strategies list to see updated status
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Deploy failed: $e'),
            backgroundColor: _ST.loss,
            behavior: SnackBarBehavior.floating,
            margin: const EdgeInsets.all(16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _deploying = false);
    }
  }

  // ── Cancel watching (watching → draft) ────────────────────────────────────
  Future<void> _cancelWatch() async {
    if (widget.uid.isEmpty || widget.docId.isEmpty) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _ST.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Cancel watching?',
            style: TextStyle(fontWeight: FontWeight.w800, color: _ST.t1)),
        content: const Text(
            'The engine will stop monitoring this strategy. It will return to draft status and can be re-deployed later.',
            style: TextStyle(color: _ST.t2, height: 1.4)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Keep watching', style: TextStyle(color: _ST.t2))),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(
                backgroundColor: _ST.warning,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12))),
            child: const Text('Cancel watch'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    setState(() => _closing = true);
    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(widget.uid)
          .collection('strategies')
          .doc(widget.docId)
          .update({
        'status': 'active',
        'auto_execute': false,
        'meta.updated_at': FieldValue.serverTimestamp(),
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Row(children: [
              Icon(Icons.pause_circle_outline_rounded, color: Colors.white, size: 18),
              SizedBox(width: 10),
              Text('Watch cancelled — strategy back in drafts.'),
            ]),
            backgroundColor: _ST.warning,
            behavior: SnackBarBehavior.floating,
            margin: const EdgeInsets.all(16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        );
        context.pop();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed: $e'),
            backgroundColor: _ST.loss,
            behavior: SnackBarBehavior.floating,
            margin: const EdgeInsets.all(16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _closing = false);
    }
  }

  Future<void> _showCloseDialog(double ltp) async {
    final ctrl = TextEditingController(text: ltp.toStringAsFixed(2));
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: _ST.surface,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20)),
        title: const Text('Close strategy',
            style: TextStyle(fontWeight: FontWeight.w800, color: _ST.t1)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Exit price (pre-filled with current LTP):',
                style: TextStyle(fontSize: 13, color: _ST.t2)),
            const SizedBox(height: 10),
            TextField(
              controller: ctrl,
              keyboardType:
              const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                prefixText: '₹',
                filled: true,
                fillColor: _ST.surface2,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel', style: TextStyle(color: _ST.t2))),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: FilledButton.styleFrom(
                backgroundColor: _ST.loss,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12))),
            child: const Text('Close strategy'),
          ),
        ],
      ),
    );
    if (confirm == true) {
      final exit = double.tryParse(ctrl.text.trim());
      if (exit != null) _closeStrategy(exit);
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<LivePriceCubit, LivePriceState>(
      buildWhen: (prev, curr) =>
      prev.prices[_symbol]?.ltp != curr.prices[_symbol]?.ltp ||
          prev.prices[_symbol]?.changePercent != curr.prices[_symbol]?.changePercent ||
          prev.isMarketClosed != curr.isMarketClosed,
      builder: (context, priceState) {
        final tick = priceState.prices[_symbol] ??
            LivePriceService.instance.getPrice(_symbol);
        final ltp = tick?.ltp ?? _entry;

        // For closed strategies use the engine-stamped realised P&L so the
        // hero shows actual fill-based numbers instead of live-price math.
        final double gainPct;
        final double gainRs;
        if (_isClosed && _realisedPnlRs != null) {
          gainRs  = _realisedPnlRs!;
          gainPct = _realisedPnlPct ?? (_entry > 0 ? (gainRs / (_entry * _quantity)) * 100 : 0.0);
        } else {
          gainPct = _entry > 0
              ? (_isBuy
              ? ((ltp - _entry) / _entry) * 100
              : ((_entry - ltp) / _entry) * 100)
              : 0.0;
          gainRs = _entry > 0 ? (gainPct / 100) * _entry * _quantity : 0.0;
        }
        final isProfit = gainPct >= 0;

        final riskRs = (_entry > 0 && _sl > 0)
            ? ((_entry - _sl).abs() * _quantity)
            : 0.0;
        final quote = tick?.ltp;
        final currentPrice = quote != null && quote.isFinite && quote > 0
            ? quote : null;
        final railValid = _validRiskRail(
          sl: _sl, entry: _entry, target: _target, isBuy: _isBuy,
        );

        return Scaffold(
          backgroundColor: _ST.bg,
          appBar: AppBar(
            backgroundColor: const Color(0xFFE9F4F2),
            elevation: 0,
            scrolledUnderElevation: 0,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back_rounded, color: _ST.t1),
              onPressed: () => context.pop(),
            ),
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_label,
                    maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 17,
                        color: _ST.t1,
                        letterSpacing: -0.3)),
                Text(_symbol,
                    style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: _ST.primary)),
              ],
            ),
            actions: [
              // Edit button (only for own strategies)
              if (widget.isOwn && !_isClosed) ...[
                IconButton(
                  tooltip: 'Edit',
                  icon: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: _ST.surface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: _ST.divider, width: 1),
                    ),
                    child: const Icon(Icons.edit_outlined,
                        size: 18, color: _ST.primary),
                  ),
                  onPressed: () => context.push(
                    '/create-strategy',
                    extra: {
                      'editDocId': widget.docId,
                      'editUid': widget.uid,
                      'prefill': widget.data,
                    },
                  ),
                ),
              ],
              const SizedBox(width: 8),
            ],
          ),
          body: SizedBox.expand(child: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft, end: Alignment.bottomRight,
                colors: [Color(0xFFE9F4F2), Color(0xFFF1F7FC), Color(0xFFDDEDF7)],
              ),
            ),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
              children: [

                // ── Hero: live price + P&L ───────────────────────────────
                _LivePriceHero(
                  symbol: _symbol,
                  ltp: ltp,
                  entry: _entry,
                  gainPct: gainPct,
                  gainRs: gainRs,
                  isProfit: isProfit,
                  isClosed: _isClosed,
                  changePercent: tick?.changePercent ?? 0,
                  isMarketClosed: priceState.isMarketClosed,
                  hasQuote: currentPrice != null,
                  realised: _isClosed && _realisedPnlRs != null,
                  status: _isClosed ? 'Closed' : _isOrderRejected ? 'Rejected'
                      : _isDraft ? 'Draft' : _isWatching ? 'Watching'
                      : _isInPosition ? 'In position' : _status.replaceAll('_', ' '),
                  isInPosition: _isInPosition,
                  isPaperTrade: _isPaperTrade,
                  entryFill: (widget.data['entry_ltp'] as num?)?.toDouble(),
                ),

                const SizedBox(height: 14),

                // ── Paper Trade banner ───────────────────────────────────
                if (_isPaperTrade) ...[
                  Container(
                    margin: const EdgeInsets.only(bottom: 14),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFBEB),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFFFDE68A)),
                    ),
                    child: const Row(children: [
                      Text('🧪', style: TextStyle(fontSize: 18)),
                      SizedBox(width: 10),
                      Expanded(child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Paper Trade',
                              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800,
                                  color: Color(0xFFD97706))),
                          SizedBox(height: 2),
                          Text('No real order is placed. P&L is simulated on live prices.',
                              style: TextStyle(fontSize: 11, color: Color(0xFFD97706), height: 1.4)),
                        ],
                      )),
                    ]),
                  ),
                ],

                // ── Draft banner ─────────────────────────────────────────
                if (_isDraft) ...[
                  _DraftBanner(strategyName: _label),
                  const SizedBox(height: 14),
                ],

                // ── Order Rejected banner ────────────────────────────────
                if (_isOrderRejected) ...[
                  _OrderRejectedBanner(
                    reason: widget.data['last_rejection_reason'] as String? ?? '',
                    isBrokerExpired: _isBrokerExpiredRejection,
                    onRedeploy: () async {
                      setState(() => _deploying = true);
                      try {
                        await FirebaseFirestore.instance
                            .collection('users')
                            .doc(widget.uid)
                            .collection('strategies')
                            .doc(widget.docId)
                            .update({
                          'status': 'watching',
                          'auto_execute': true,
                          'last_rejection_reason': FieldValue.delete(),
                          'last_rejected_order_id': FieldValue.delete(),
                          'last_rejected_at': FieldValue.delete(),
                          'broker_session_expired': FieldValue.delete(),
                          'meta.updated_at': FieldValue.serverTimestamp(),
                          'deployed_at': FieldValue.serverTimestamp(),
                        });
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Row(children: [
                                Icon(Icons.refresh_rounded, color: Colors.white, size: 18),
                                SizedBox(width: 10),
                                Text('Strategy redeployed — engine is watching.'),
                              ]),
                              backgroundColor: Color(0xFF087F59),
                              behavior: SnackBarBehavior.floating,
                              margin: EdgeInsets.all(16),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.all(Radius.circular(12))),
                            ),
                          );
                        }
                      } catch (e) {
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Redeploy failed: $e')),
                          );
                        }
                      } finally {
                        if (mounted) setState(() => _deploying = false);
                      }
                    },
                    onReconnect: () => context.push('/broker-setup'),
                  ),
                  const SizedBox(height: 14),
                ],

                // ── Drop Armed / Watching banner ─────────────────────────
                if (_isDropArmed) ...[
                  _DropArmedBanner(
                    dropEnabled: _dropEnabled,
                    data: widget.data,
                  ),
                  const SizedBox(height: 14),
                ],

                // ── Risk Rail Ultra (all values are display-only) ──────────
                if (_entry > 0 && _target > 0 && _sl > 0) ...[
                  const _SectionHeader('Execution range'),
                  const SizedBox(height: 9),
                  _RiskRailCard(
                    sl: _sl, entry: _entry, current: currentPrice,
                    target: _target, isBuy: _isBuy, quantity: _quantity,
                  ),
                  const SizedBox(height: 16),
                ],

                // ── Stats row ────────────────────────────────────────────
                const _SectionHeader('Trade configuration'),
                const SizedBox(height: 10),
                _StatsGrid(
                  action: _action,
                  category: _category,
                  type: _type,
                  confidence: _confidence,
                  quantity: _quantity,
                  riskRs: riskRs,
                  showRiskSummary: !railValid,
                  entry: _entry,
                  target: _target,
                  target2: _target2,
                  sl: _sl,
                  orderType: _orderType,
                  execMode: _execMode,
                  trailingSL: _trailSL,
                  trailingSLMode: _trailSLMode,
                  trailingSLValue: _trailSLValue,
                  autoExecute: _autoExecute,
                  sizeMode: _sizeMode,
                  isBracket: _isBracket,
                  productType: _productType,
                  validity: _validity,
                  validTill: _validTill,
                ),

                const SizedBox(height: 20),

                // Keep notes available without making the screen longer.
                if (_description.isNotEmpty || _tags.isNotEmpty || _duration.isNotEmpty)
                  _RiskNotes(description: _description, duration: _duration, tags: _tags),
              ],
            ),

          )),

          // ── Bottom action bar ────────────────────────────────────────
          bottomNavigationBar: widget.isOwn && !_isClosed
              ? (_isDraft
              ? _DeployActions(
            deploying: _deploying,
            onDeploy: _deployStrategy,
            onEdit: () => context.push('/create-strategy', extra: {
              'editDocId': widget.docId,
              'editUid': widget.uid,
              'prefill': widget.data,
            }),
          )
              : _isOrderRejected
              ? _RejectedActions(
            deploying: _deploying,
            onRedeploy: () async {
              setState(() => _deploying = true);
              try {
                await FirebaseFirestore.instance
                    .collection('users')
                    .doc(widget.uid)
                    .collection('strategies')
                    .doc(widget.docId)
                    .update({
                  'status': 'watching',
                  'auto_execute': true,
                  'last_rejection_reason': FieldValue.delete(),
                  'last_rejected_order_id': FieldValue.delete(),
                  'last_rejected_at': FieldValue.delete(),
                  'meta.updated_at': FieldValue.serverTimestamp(),
                  'deployed_at': FieldValue.serverTimestamp(),
                });
              } catch (_) {}
              if (mounted) setState(() => _deploying = false);
            },
          )
              : _BottomActions(
            ltp: ltp,
            closing: _closing,
            isWatching: _isWatching,
            onClose: () => _showCloseDialog(ltp),
            onCancelWatch: _cancelWatch,
          ))
              : _isClosed
              ? _ClosedBanner(status: _status)
              : null,
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Live price hero — frosted mint glass, tabular numerals and status pulse.
// ─────────────────────────────────────────────────────────────────────────────

class _LivePriceHero extends StatelessWidget {
  const _LivePriceHero({
    required this.symbol, required this.ltp, required this.entry,
    required this.gainPct, required this.gainRs, required this.isProfit,
    required this.isClosed, required this.changePercent,
    required this.isMarketClosed, required this.hasQuote, required this.realised,
    required this.status, required this.isInPosition, required this.isPaperTrade,
    required this.entryFill,
  });

  final String symbol, status;
  final double ltp, entry, gainPct, gainRs, changePercent;
  final bool isProfit, isClosed, isMarketClosed, hasQuote, realised,
      isInPosition, isPaperTrade;
  final double? entryFill;

  @override
  Widget build(BuildContext context) {
    const muted = Color(0xFFC2DBDE);
    const white = Colors.white;
    final pnlColor = isProfit ? const Color(0xFFB4F5CE) : const Color(0xFFFFBBC4);
    final moveColor = changePercent >= 0 ? const Color(0xFFB4F5CE) : const Color(0xFFFFBBC4);
    final hasPnl = entry > 0 && (hasQuote || realised) && gainRs.isFinite;
    final pnlLabel = realised ? 'Realised P&L' : isPaperTrade ? 'Simulated P&L'
        : isInPosition ? 'Estimated P&L' : 'Indicative P&L';
    final pctText = gainPct.isFinite
        ? '${gainPct >= 0 ? '+' : ''}${gainPct.toStringAsFixed(2)}%' : '—';
    final statusColor = isClosed ? muted
        : status == 'Rejected' ? const Color(0xFFFFBBC4)
        : status == 'Draft' ? const Color(0xFFFFD8A6)
        : const Color(0xFFB4F5CE);
    final fill = entryFill;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(21),
        border: Border.all(color: const Color(0xFF579F9D)),
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
            colors: [Color(0xFF153B50), Color(0xFF0C696D), Color(0xFF178679)]),
        boxShadow: const [BoxShadow(color: Color(0x2E135A62), blurRadius: 22, offset: Offset(0, 7))],
      ),
      child: Stack(children: [
        Positioned(right: -50, top: -95, child: IgnorePointer(child: Container(
          width: 220, height: 220,
          decoration: const BoxDecoration(shape: BoxShape.circle,
              gradient: RadialGradient(colors: [Color(0x465DE8C0), Color(0x005DE8C0)])),
        ))),
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(15, 15, 15, 13),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(symbol.isEmpty ? 'Strategy' : symbol,
                    maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Color(0xFFE4F6F2), fontSize: 12,
                        fontWeight: FontWeight.w800, letterSpacing: .35))),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  decoration: BoxDecoration(color: const Color(0x20FFFFFF),
                      border: Border.all(color: const Color(0x30FFFFFF)),
                      borderRadius: BorderRadius.circular(8)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(isClosed ? Icons.check_circle_outline_rounded : Icons.circle,
                        color: statusColor, size: isClosed ? 13 : 7),
                    const SizedBox(width: 6),
                    Text(status, style: TextStyle(fontSize: 11,
                        fontWeight: FontWeight.w700, color: statusColor)),
                  ]),
                ),
              ]),
              const SizedBox(height: 14),
              Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                Expanded(flex: 6, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Last traded price', style: TextStyle(fontSize: 11, color: muted)),
                  const SizedBox(height: 6),
                  FittedBox(alignment: Alignment.centerLeft, fit: BoxFit.scaleDown,
                      child: Text(hasQuote ? _railMoney(ltp) : '—',
                          style: _ST.numeral(size: 30, weight: FontWeight.w800, color: white, letterSpacing: -1.1))),
                  const SizedBox(height: 5),
                  Text(!hasQuote ? 'Quote unavailable' : isMarketClosed ? 'Market closed'
                      : changePercent.isFinite
                      ? '${changePercent >= 0 ? '+' : ''}${changePercent.toStringAsFixed(2)}% today'
                      : '—',
                      maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: !hasQuote || isMarketClosed ? muted : moveColor,
                          fontWeight: FontWeight.w700)),
                ])),
                const SizedBox(width: 10),
                Container(width: 1, height: 64, color: const Color(0x35FFFFFF)),
                const SizedBox(width: 10),
                Expanded(flex: 5, child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(pnlLabel, textAlign: TextAlign.end, style: const TextStyle(fontSize: 11, color: muted)),
                  const SizedBox(height: 6),
                  FittedBox(alignment: Alignment.centerRight, fit: BoxFit.scaleDown,
                      child: Text(hasPnl ? '${gainRs >= 0 ? '+' : '−'}${_railMoney(gainRs.abs(), decimals: 0)}' : '—',
                          style: _ST.numeral(size: 27, weight: FontWeight.w800, color: pnlColor, letterSpacing: -.8))),
                  const SizedBox(height: 5),
                  Text(hasPnl ? pctText : '—', style: TextStyle(fontSize: 11,
                      fontWeight: FontWeight.w700, color: pnlColor)),
                ])),
              ]),
            ]),
          ),
          // Preserve the entry-fill information that was shown in the old banner.
          if (isInPosition)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              decoration: const BoxDecoration(color: Color(0x24092F3B),
                  border: Border(top: BorderSide(color: Color(0x22FFFFFF)))),
              child: Row(children: [
                const Icon(Icons.monitor_heart_outlined, color: Color(0xFFD4EBE9), size: 16),
                const SizedBox(width: 8),
                Expanded(child: Text(fill != null && fill.isFinite && fill > 0
                    ? 'Entered at ${_railMoney(fill)} · Engine monitoring target & stop loss'
                    : 'Engine monitoring target & stop loss',
                    style: const TextStyle(color: Color(0xFFD4EBE9), fontSize: 11, height: 1.35))),
              ]),
            ),
        ]),
      ]),
    );
  }
}

class _OrderRejectedBanner extends StatelessWidget {
  const _OrderRejectedBanner({
    required this.reason,
    required this.isBrokerExpired,
    required this.onRedeploy,
    required this.onReconnect,
  });
  final String reason;
  final bool isBrokerExpired;
  final VoidCallback onRedeploy;
  final VoidCallback onReconnect;

  @override
  Widget build(BuildContext context) {
    if (isBrokerExpired) {
      // ── Amber variant: broker session expired ──────────────────────────
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFFFFFBEB),
          borderRadius: BorderRadius.circular(_ST.r14),
          border: Border.all(color: const Color(0xFFFBBF24)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              const Icon(Icons.link_off_rounded,
                  color: Color(0xFFD97706), size: 20),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'Broker Session Expired — Strategy Paused',
                  style: TextStyle(
                    fontSize: 14, fontWeight: FontWeight.w700,
                    color: Color(0xFFD97706),
                  ),
                ),
              ),
            ]),
            const SizedBox(height: 8),
            const Text(
              'Your broker session expired while this strategy was watching. '
                  'Reconnect your broker, then redeploy.',
              style: TextStyle(
                  fontSize: 12, color: Color(0xFF92400E), height: 1.4),
            ),
            if (reason.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                reason,
                style: const TextStyle(
                    fontSize: 11, color: Color(0xFFA36308), height: 1.4),
              ),
            ],
            const SizedBox(height: 14),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: onReconnect,
                  icon: const Icon(Icons.link_rounded, size: 16),
                  label: const Text('Reconnect Broker'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFD97706),
                    side: const BorderSide(color: Color(0xFFFBBF24)),
                    minimumSize: const Size.fromHeight(44),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  onPressed: onRedeploy,
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  label: const Text('Fix & Redeploy'),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFD97706),
                    minimumSize: const Size.fromHeight(44),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ),
            ]),
          ],
        ),
      );
    }

    // ── Red variant: generic order rejection ───────────────────────────────
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(_ST.r14),
        border: Border.all(color: const Color(0xFFFCA5A5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(Icons.error_outline_rounded, color: Color(0xFFDC2626), size: 20),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                'Order Rejected — Strategy Paused',
                style: TextStyle(
                  fontSize: 14, fontWeight: FontWeight.w700,
                  color: Color(0xFFDC2626),
                ),
              ),
            ),
          ]),
          if (reason.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              reason,
              style: const TextStyle(fontSize: 12, color: Color(0xFF7F1D1D), height: 1.4),
            ),
          ],
          const SizedBox(height: 12),
          const Text(
            'Fix the issue (e.g. add funds, check broker connection) and redeploy to resume watching.',
            style: TextStyle(fontSize: 12, color: Color(0xFF991B1B), height: 1.4),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: onRedeploy,
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('Fix & Redeploy'),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
                minimumSize: const Size.fromHeight(44),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// Draft banner — shown when strategy has status='active' (saved but not deployed)
// ─────────────────────────────────────────────────────────────────────────────
class _DraftBanner extends StatelessWidget {
  const _DraftBanner({required this.strategyName});
  final String strategyName;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    decoration: BoxDecoration(
      color: const Color(0xFFFFFBEB),
      borderRadius: BorderRadius.circular(_ST.r14),
      border: Border.all(color: const Color(0xFFFDE68A)),
    ),
    child: Row(children: [
      const Text('📋', style: TextStyle(fontSize: 20)),
      const SizedBox(width: 12),
      const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Draft — not deployed', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Color(0xFFD97706))),
        SizedBox(height: 2),
        Text('Tap "Deploy Now" below to activate the engine. It will watch the market and place orders when your trigger price is hit.', style: TextStyle(fontSize: 11, color: Color(0xFF92400E), height: 1.4)),
      ])),
    ]),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Rejected actions bar — shown when strategy has status='order_rejected'
// ─────────────────────────────────────────────────────────────────────────────
class _RejectedActions extends StatelessWidget {
  const _RejectedActions({required this.deploying, required this.onRedeploy});
  final bool deploying;
  final VoidCallback onRedeploy;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(top: BorderSide(color: Color(0xFFFCA5A5), width: 1.5)),
    ),
    child: FilledButton.icon(
      onPressed: deploying ? null : onRedeploy,
      icon: deploying
          ? const _ActionShimmer()
          : const Icon(Icons.refresh_rounded, size: 18),
      label: Text(deploying ? 'Redeploying…' : 'Fix & Redeploy'),
      style: FilledButton.styleFrom(
        backgroundColor: const Color(0xFFDC2626),
        minimumSize: const Size.fromHeight(50),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
  );
}

// Deploy actions bar — replaces Close for draft strategies
// ─────────────────────────────────────────────────────────────────────────────
class _DeployActions extends StatelessWidget {
  const _DeployActions({required this.deploying, required this.onDeploy, required this.onEdit});
  final bool deploying;
  final VoidCallback onDeploy;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.fromLTRB(16, 12, 16, MediaQuery.of(context).padding.bottom + 12),
    decoration: const BoxDecoration(
      gradient: LinearGradient(colors: [Color(0xFFFFFFFF), Color(0xFFF0F7FA)]),
      border: Border(top: BorderSide(color: _ST.divider, width: 1)),
    ),
    child: Row(children: [
      // Edit button
      Expanded(child: OutlinedButton.icon(
        onPressed: onEdit,
        style: OutlinedButton.styleFrom(
          foregroundColor: _ST.primary,
          side: const BorderSide(color: _ST.primary),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          minimumSize: const Size.fromHeight(50),
        ),
        icon: const Icon(Icons.edit_outlined, size: 18),
        label: const Text('Edit', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
      )),
      const SizedBox(width: 12),
      // Deploy button
      Expanded(flex: 2, child: ElevatedButton.icon(
        onPressed: deploying ? null : onDeploy,
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF126C70),
          foregroundColor: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          minimumSize: const Size.fromHeight(50),
        ),
        icon: deploying
            ? const _ActionShimmer()
            : const Icon(Icons.rocket_launch_rounded, size: 20),
        label: Text(
          deploying ? 'Deploying…' : 'Deploy Now',
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
      )),
    ]),
  );
}

class _DropArmedBanner extends StatelessWidget {
  const _DropArmedBanner(
      {required this.dropEnabled, required this.data});

  final bool dropEnabled;
  final Map<String, dynamic> data;

  String _buildConditionText() {
    final triggerType  = data['entry_condition_type'] as String?
        ?? data['drop_trigger_type'] as String?
        ?? 'above';
    final triggerPrice = (data['entry_condition_price'] as num?)?.toDouble()
        ?? (data['drop_trigger_price'] as num?)?.toDouble();
    final triggerMin   = (data['drop_trigger_min'] as num?)?.toDouble();
    final triggerMax   = (data['drop_trigger_max'] as num?)?.toDouble();
    final symbol       = data['symbol'] as String? ?? 'price';

    switch (triggerType) {
      case 'below':
        return 'Engine will place order when $symbol drops below ₹${triggerPrice?.toStringAsFixed(2) ?? '—'}';
      case 'in_range':
        return 'Engine will place order when $symbol enters ₹${triggerMin?.toStringAsFixed(2) ?? '—'} – ₹${triggerMax?.toStringAsFixed(2) ?? '—'}';
      case 'at_market':
        return 'Engine will place order at current market price on next run';
      default:
        return 'Engine will place order when $symbol rises above ₹${triggerPrice?.toStringAsFixed(2) ?? '—'}';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: _ST.warning.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(_ST.r14),
        border: Border.all(color: _ST.warning.withValues(alpha: 0.28)),
      ),
      child: Row(
        children: [
          const Icon(Icons.radar_rounded, size: 20, color: _ST.warning),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Engine watching — waiting for entry',
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: _ST.warning),
                ),
                const SizedBox(height: 2),
                Text(
                  _buildConditionText(),
                  style: TextStyle(
                      fontSize: 11,
                      color: _ST.warning.withValues(alpha: 0.85)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Price ladder visualizer
// ─────────────────────────────────────────────────────────────────────────────

// Currency helper uses a thousands separator without introducing another package.
String _railMoney(double value, {int decimals = 2}) {
  if (!value.isFinite) return '—';
  final parts = value.abs().toStringAsFixed(decimals).split('.');
  final integer = parts.first.replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  final sign = value < 0 ? '−' : '';
  final fraction = parts.length > 1 ? '.' + parts.last : '';
  return '${sign}₹$integer$fraction';
}

bool _validRiskRail({
  required double sl, required double entry, required double target,
  required bool isBuy,
}) => sl.isFinite && entry.isFinite && target.isFinite &&
    sl > 0 && entry > 0 && target > 0 &&
    (isBuy ? sl < entry && entry < target : sl > entry && entry > target);

class _RiskRailCard extends StatelessWidget {
  const _RiskRailCard({required this.sl, required this.entry, required this.current,
    required this.target, required this.isBuy, required this.quantity});
  final double sl, entry, target;
  final double? current;
  final bool isBuy;
  final int quantity;

  @override
  Widget build(BuildContext context) {
    final valid = _validRiskRail(sl: sl, entry: entry, target: target, isBuy: isBuy);
    final quote = current;
    final hasQuote = quote != null && quote.isFinite && quote > 0;
    // Do not draw misleading risk/reward zones for inconsistent price levels.
    if (!valid) {
      return Container(decoration: _ST.card(), padding: const EdgeInsets.all(13),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Price levels are not ordered for this direction',
              style: TextStyle(fontSize: 12, color: _ST.warning, fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          _RailFallbackRow('Stop loss', sl),
          _RailFallbackRow('Entry', entry),
          _RailFallbackRow('Target', target),
          if (hasQuote) _RailFallbackRow('Current price', quote!),
        ]),
      );
    }

    final direction = isBuy ? 1.0 : -1.0;
    final riskPerUnit = (entry - sl).abs();
    final rewardPerUnit = (target - entry).abs();
    final rr = rewardPerUnit / riskPerUnit;
    final stopDistance = hasQuote ? (quote! - sl) * direction : null;
    final targetDistance = hasQuote ? (target - quote!) * direction : null;
    // Left always means the stop side. The axis descends for SELL.
    // Extend the domain to show a quote genuinely outside the configured range.
    final slAxis = sl * direction;
    final entryAxis = entry * direction;
    final targetAxis = target * direction;
    final quoteAxis = hasQuote ? quote! * direction : null;
    final lo = quoteAxis == null ? slAxis : math.min(slAxis, quoteAxis);
    final hi = quoteAxis == null ? targetAxis : math.max(targetAxis, quoteAxis);
    final span = hi - lo;
    double position(double value) => ((value - lo) / span).clamp(0.0, 1.0).toDouble();
    final stopPosition = position(slAxis);
    final entryPosition = position(entryAxis);
    final targetPosition = position(targetAxis);
    final currentPosition = quoteAxis == null ? null : position(quoteAxis);
    final quoteDescription = hasQuote ? 'Current ${_railMoney(quote!)}' : 'Quote unavailable';

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 13, 12, 12),
      decoration: _ST.card(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(child: Text('Position price rail', style: TextStyle(
              fontSize: 12.5, color: _ST.t1, fontWeight: FontWeight.w800))),
          const SizedBox(width: 6),
          Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(color: const Color(0xFFE1F2EF),
                  borderRadius: BorderRadius.circular(8)),
              child: Text('${rr.toStringAsFixed(2)}x R/R', style: const TextStyle(
                  fontSize: 11.5, color: _ST.primary, fontWeight: FontWeight.w800))),
        ]),
        const SizedBox(height: 8),
        // Fixed vertical lanes for labels, with an adaptive legend if marks crowd.
        Semantics(label: 'Price rail. Stop loss ${_railMoney(sl)}, entry ${_railMoney(entry)}, '
            'target ${_railMoney(target)}. $quoteDescription.',
            child: LayoutBuilder(builder: (context, constraints) {
              final width = constraints.maxWidth;
              final trackWidth = math.max(1.0, width - 18);
              double x(double fraction) => 9 + fraction * trackWidth;
              final sx = x(stopPosition);
              final ex = x(entryPosition);
              final tx = x(targetPosition);
              final cx = currentPosition == null ? null : x(currentPosition);
              final labelWidth = math.min(86.0, width / 3);
              final textScale = MediaQuery.textScalerOf(context).scale(12) / 12;
              final labelLane = math.max(0.0, (textScale - 1) * 34);
              double labelLeft(double center) =>
                  (center - labelWidth / 2).clamp(0.0, math.max(0.0, width - labelWidth)).toDouble();
              final sLeft = labelLeft(sx), eLeft = labelLeft(ex), tLeft = labelLeft(tx);
              final canAlign = textScale <= 1.15 && eLeft - sLeft >= labelWidth && tLeft - eLeft >= labelWidth;
              return Column(children: [
                SizedBox(height: (canAlign ? 100.0 : 64.0) + labelLane, child: Stack(
                  clipBehavior: Clip.none, children: [
                  if (cx != null)
                    Positioned(
                      left: (cx - 55).clamp(0.0, math.max(0.0, width - 110)).toDouble(),
                      top: 0, width: math.min(110.0, width),
                      child: Column(children: [
                        const Text('Current price', style: TextStyle(fontSize: 10.5, color: _ST.primary)),
                        FittedBox(fit: BoxFit.scaleDown, child: Text(_railMoney(quote!),
                            style: _ST.numeral(size: 14, weight: FontWeight.w800, color: _ST.primary))),
                      ]),
                    )
                  else const Positioned(left: 0, right: 0, top: 8,
                      child: Text('Quote unavailable', textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 11, color: _ST.t3))),
                  Positioned(left: 9, right: 9, top: 42 + labelLane, height: 10,
                      child: ClipRRect(borderRadius: BorderRadius.circular(9), child: Stack(children: [
                        const Positioned.fill(child: ColoredBox(color: Color(0xFFE2E9EA))),
                        Positioned(left: stopPosition * trackWidth, width: (entryPosition - stopPosition) * trackWidth,
                            top: 0, bottom: 0, child: const ColoredBox(color: Color(0xFFE6B2B8))),
                        Positioned(left: entryPosition * trackWidth, width: (targetPosition - entryPosition) * trackWidth,
                            top: 0, bottom: 0, child: const ColoredBox(color: Color(0xFFBBDED4))),
                        if (currentPosition != null && currentPosition > entryPosition)
                          Positioned(left: entryPosition * trackWidth,
                              width: (math.min(currentPosition, targetPosition) - entryPosition) * trackWidth,
                              top: 0, bottom: 0, child: const ColoredBox(color: Color(0xFF24988A))),
                      ]))),
                  _RailMarker(x: sx, color: _ST.loss, offsetY: labelLane),
                  _RailMarker(x: ex, color: const Color(0xFF6D8192), offsetY: labelLane),
                  _RailMarker(x: tx, color: _ST.profit, offsetY: labelLane),
                  if (cx != null) _RailMarker(x: cx, color: _ST.primary, active: true, offsetY: labelLane),
                  if (canAlign) ...[
                    Positioned(left: sLeft, top: 65 + labelLane, width: labelWidth,
                        child: _RailLevelLabel(label: 'Stop loss', price: sl, color: _ST.loss)),
                    Positioned(left: eLeft, top: 65 + labelLane, width: labelWidth,
                        child: _RailLevelLabel(label: 'Entry', price: entry, color: _ST.t1)),
                    Positioned(left: tLeft, top: 65 + labelLane, width: labelWidth,
                        child: _RailLevelLabel(label: 'Target', price: target, color: _ST.profit)),
                  ],
                ],
                )),
                if (!canAlign) Row(children: [
                  Expanded(child: _RailLevelLabel(label: 'Stop loss', price: sl, color: _ST.loss)),
                  Expanded(child: _RailLevelLabel(label: 'Entry', price: entry, color: _ST.t1)),
                  Expanded(child: _RailLevelLabel(label: 'Target', price: target, color: _ST.profit)),
                ]),
              ]);
            })),
        const SizedBox(height: 12),
        const Divider(height: 1, color: _ST.divider),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: _RailDistanceTile(
              label: stopDistance == null || stopDistance > 0 ? 'To stop loss' : stopDistance == 0 ? 'At stop loss' : 'Beyond stop',
              amount: stopDistance?.abs(), color: _ST.loss,
              icon: isBuy ? Icons.south_east_rounded : Icons.north_east_rounded)),
          const SizedBox(width: 8),
          Expanded(child: _RailDistanceTile(
              label: targetDistance == null || targetDistance > 0 ? 'To target' : targetDistance == 0 ? 'At target' : 'Beyond target',
              amount: targetDistance?.abs(), color: _ST.profit,
              icon: isBuy ? Icons.north_east_rounded : Icons.south_east_rounded)),
        ]),
        const SizedBox(height: 10),
        Container(
          decoration: BoxDecoration(color: const Color(0xFFFDFEFE),
              border: Border.all(color: const Color(0xFFDCE9E9)),
              borderRadius: BorderRadius.circular(11)),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
          child: IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(child: _RailRiskAmount(label: 'Initial risk estimate',
                perUnit: riskPerUnit, quantity: quantity, color: _ST.loss)),
            const VerticalDivider(width: 20, thickness: 1, color: _ST.divider),
            Expanded(child: _RailRiskAmount(label: 'Target reward',
                perUnit: rewardPerUnit, quantity: quantity, color: _ST.profit)),
          ])),
        ),
      ]),
    );
  }
}

class _RailMarker extends StatelessWidget {
  const _RailMarker({required this.x, required this.color, this.active = false, this.offsetY = 0});
  final double x, offsetY;
  final Color color;
  final bool active;
  @override
  Widget build(BuildContext context) {
    final diameter = active ? 21.0 : 17.0;
    return Positioned(
      left: x - diameter / 2, top: 47 + offsetY - diameter / 2,
      child: Container(width: diameter, height: diameter,
          decoration: BoxDecoration(shape: BoxShape.circle, color: color,
              border: Border.all(color: const Color(0xFFF8FCFC), width: 3),
              boxShadow: active ? [BoxShadow(color: color.withValues(alpha: .25),
                  blurRadius: 6, spreadRadius: 2)] : null)),
    );
  }
}

class _RailLevelLabel extends StatelessWidget {
  const _RailLevelLabel({required this.label, required this.price, required this.color});
  final String label;
  final double price;
  final Color color;
  @override
  Widget build(BuildContext context) => Column(children: [
    Text(label, style: const TextStyle(fontSize: 11, color: _ST.t3)),
    const SizedBox(height: 3),
    FittedBox(fit: BoxFit.scaleDown, child: Text(_railMoney(price),
        style: _ST.numeral(size: 12, weight: FontWeight.w800, color: color))),
  ]);
}

class _RailDistanceTile extends StatelessWidget {
  const _RailDistanceTile({required this.label, required this.amount,
    required this.color, required this.icon});
  final String label;
  final double? amount;
  final Color color;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
    decoration: BoxDecoration(color: const Color(0xFFF0F6F6), borderRadius: BorderRadius.circular(9)),
    child: Row(children: [
      Icon(icon, color: color, size: 16),
      const SizedBox(width: 6),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: const TextStyle(fontSize: 10.5, color: _ST.t2)),
        const SizedBox(height: 4),
        FittedBox(alignment: Alignment.centerLeft, fit: BoxFit.scaleDown,
            child: Text(amount == null ? '—' : _railMoney(amount!),
                style: _ST.numeral(size: 15, weight: FontWeight.w800, color: color))),
      ])),
    ]),
  );
}

class _RailRiskAmount extends StatelessWidget {
  const _RailRiskAmount({required this.label, required this.perUnit,
    required this.quantity, required this.color});
  final String label;
  final double perUnit;
  final int quantity;
  final Color color;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Text(label, style: const TextStyle(fontSize: 11, color: _ST.t2)),
    const SizedBox(height: 5),
    FittedBox(alignment: Alignment.centerLeft, fit: BoxFit.scaleDown, child: Text(
        quantity > 0 ? _railMoney(perUnit * quantity) : '—',
        style: _ST.numeral(size: 17, weight: FontWeight.w800, color: color))),
    const SizedBox(height: 4),
    Text(quantity > 0 ? '$quantity × ${_railMoney(perUnit)}' : 'Quantity unavailable',
        style: const TextStyle(fontSize: 10.5, color: _ST.t3)),
  ]);
}

class _RailFallbackRow extends StatelessWidget {
  const _RailFallbackRow(this.label, this.value);
  final String label;
  final double value;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(children: [
      Expanded(child: Text(label, style: const TextStyle(fontSize: 12, color: _ST.t2))),
      Text(_railMoney(value), style: const TextStyle(fontWeight: FontWeight.w700, color: _ST.t1)),
    ]),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Stats grid
// ─────────────────────────────────────────────────────────────────────────────

class _StatsGrid extends StatelessWidget {
  const _StatsGrid({
    required this.action,
    required this.category,
    required this.type,
    required this.confidence,
    required this.quantity,
    required this.riskRs,
    required this.showRiskSummary,
    required this.entry,
    required this.target,
    required this.sl,
    this.target2 = 0,
    this.orderType = 'LIMIT',
    this.execMode = 'immediate',
    this.trailingSL = false,
    this.trailingSLMode = 'points',
    this.trailingSLValue = 0,
    this.autoExecute = false,
    this.sizeMode = 'qty',
    this.isBracket = false,
    this.productType = 'CNC',
    this.validity = 'DAY',
    this.validTill,
  });

  final String action, category, type, confidence;
  final int quantity;
  final double riskRs, entry, target, sl;
  final bool showRiskSummary;
  final double target2;
  final String orderType, execMode, sizeMode;
  final bool trailingSL, autoExecute, isBracket;
  final String trailingSLMode;
  final double trailingSLValue;
  final String productType;
  final String validity;
  final DateTime? validTill;

  double? get _rr {
    if (!_validRiskRail(sl: sl, entry: entry, target: target, isBuy: action.toUpperCase() == 'BUY')) return null;
    final up = (target - entry).abs();
    final dn = (entry - sl).abs();
    return dn > 0 ? up / dn : null;
  }

  String _typeLabel() {
    switch (type) {
      case 'intraday':    return 'Intraday';
      case 'short_term':  return 'Short-term';
      case 'medium_term': return 'Medium-term';
      case 'long_term':   return 'Long-term';
      default:            return type;
    }
  }

  String _execLabel() {
    switch (execMode) {
      case 'conditional': return 'Conditional';
      case 'bracket':     return 'Bracket (OCO)';
      default:            return 'Immediate';
    }
  }

  String _sizeModeLabel() {
    switch (sizeMode) {
      case 'capitalPct': return '% Capital';
      case 'fixedRs':    return 'Fixed ₹';
      default:           return 'Qty';
    }
  }

  @override
  Widget build(BuildContext context) {
    final rr = _rr;
    String titleCase(String v) => v.isEmpty ? '—' : v[0].toUpperCase() + v.substring(1);
    final expired = validTill != null && DateTime.now().isAfter(validTill!);
    final extra = <(String, String)>[
      ('Category', titleCase(category)), ('Timeframe', _typeLabel().isEmpty ? '—' : _typeLabel()),
      if (confidence.isNotEmpty) ('Confidence', titleCase(confidence)),
      ('Sizing', _sizeModeLabel()), ('Execution source', autoExecute ? 'Algo engine' : 'Manual'),
      ('Bracket order', isBracket ? 'Enabled' : 'Disabled'), ('Order validity', validity),
      if (target2 > 0) ('Target 2', '₹${target2.toStringAsFixed(2)}'),
      if (target2 > 0 && entry > 0) ('T2 price change', '${((target2-entry)/entry*100).toStringAsFixed(1)}%'),
      ('Trailing stop', trailingSL ? 'Enabled' : 'Disabled'),
      if (trailingSL) ('Trail value', trailingSLMode == 'pct' ? '${trailingSLValue.toStringAsFixed(1)}%' : '₹${trailingSLValue.toStringAsFixed(2)}'),
      if (trailingSL) ('Trail mode', trailingSLMode == 'pct' ? '% of LTP' : 'Fixed points'),
      if (validTill != null) ('Expires on', '${validTill!.day}/${validTill!.month}/${validTill!.year}'),
      if (validTill != null) ('Days left', expired ? 'Expired' : '${validTill!.difference(DateTime.now()).inDays}d'),
    ];
    return Container(decoration: _ST.card(), clipBehavior: Clip.antiAlias,
      child: Column(children: [
        Padding(padding: const EdgeInsets.all(13),
            child: LayoutBuilder(builder: (context, constraints) {
              final cells = <Widget>[
                _DeckCell('Direction', action, action.toUpperCase() == 'BUY' ? _ST.profit : _ST.loss),
                _DeckCell('Quantity', '$quantity', _ST.t1),
                if (showRiskSummary) _DeckCell('Risk estimate', riskRs > 0 && riskRs.isFinite ? _railMoney(riskRs, decimals: 0) : '—', _ST.loss),
                if (showRiskSummary) _DeckCell('Reward / risk', rr == null ? '—' : '${rr.toStringAsFixed(2)}x', _ST.t1),
                _DeckCell('Order / product', '$orderType · $productType', _ST.t1),
                _DeckCell('Execution', _execLabel(), _ST.primary),
              ];
              final columns = constraints.maxWidth >= 230 ? 2 : 1;
              final width = (constraints.maxWidth - (columns - 1) * 8) / columns;
              return Wrap(spacing: 8, runSpacing: 8, children: [
                for (final cell in cells) SizedBox(width: width, child: cell),
              ]);
            })),
        const Divider(height: 1, indent: 13, endIndent: 13, color: _ST.divider),
        Theme(data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              key: const PageStorageKey('strategy-advanced-settings'),
              maintainState: true,
              tilePadding: const EdgeInsets.symmetric(horizontal: 14),
              childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              iconColor: _ST.primary, collapsedIconColor: _ST.primary,
              title: const Text('Advanced settings', style: TextStyle(fontSize: 13, color: _ST.t1, fontWeight: FontWeight.w700)),
              subtitle: const Text('Validity, sizing and execution rules', style: TextStyle(fontSize: 11, color: _ST.t3)),
              children: [
                for (final row in extra)
                  Padding(padding: const EdgeInsets.symmetric(vertical: 7), child: Row(children: [
                    Expanded(child: Text(row.$1, style: const TextStyle(fontSize: 12, color: _ST.t2))),
                    const SizedBox(width: 10),
                    Expanded(child: Text(row.$2, textAlign: TextAlign.end, style: const TextStyle(fontSize: 12, color: _ST.t1, fontWeight: FontWeight.w700))),
                  ])),
              ],
            )),
      ]),
    );
  }
}

class _DeckCell extends StatelessWidget {
  const _DeckCell(this.label, this.value, this.color);
  final String label, value;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
    decoration: BoxDecoration(color: const Color(0xFFF0F6F7), borderRadius: BorderRadius.circular(10)),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: const TextStyle(fontSize: 11, color: _ST.t2)),
      const SizedBox(height: 5),
      Text(value, maxLines: 2, overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 14, color: color, fontWeight: FontWeight.w800, fontFeatures: const [FontFeature.tabularFigures()])),
    ]),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Thesis card
// ─────────────────────────────────────────────────────────────────────────────

class _TagChip extends StatelessWidget {
  const _TagChip({required this.tag});
  final String tag;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: _ST.primary.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _ST.primary.withValues(alpha: 0.22)),
      ),
      child: Text(
        '#$tag',
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: _ST.primary,
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Bottom action bar
// ─────────────────────────────────────────────────────────────────────────────

class _BottomActions extends StatelessWidget {
  const _BottomActions({
    required this.ltp,
    required this.closing,
    required this.isWatching,
    required this.onClose,
    required this.onCancelWatch,
  });

  final double ltp;
  final bool closing;
  final bool isWatching;
  final VoidCallback onClose;
  final VoidCallback onCancelWatch;

  @override
  Widget build(BuildContext context) {
    if (isWatching) {
      // Not yet in a position — offer Cancel Watch (reverts to draft)
      // alongside a placeholder "Close" that's semantically identical.
      return Container(
        padding: EdgeInsets.fromLTRB(
            16, 12, 16, MediaQuery.of(context).padding.bottom + 12),
        decoration: const BoxDecoration(
          gradient: LinearGradient(colors: [Color(0xFFFFFFFF), Color(0xFFF0F7FA)]),
          border: Border(top: BorderSide(color: _ST.divider, width: 1)),
        ),
        child: Row(children: [
          // Cancel watch — reverts to draft (no exit price needed)
          Expanded(
            flex: 2,
            child: ElevatedButton.icon(
              onPressed: closing ? null : onCancelWatch,
              style: ElevatedButton.styleFrom(
                backgroundColor: _ST.warning,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
                minimumSize: const Size.fromHeight(50),
              ),
              icon: closing
                  ? const _ActionShimmer()
                  : const Icon(Icons.cancel_outlined, size: 20),
              label: Text(
                closing ? 'Cancelling…' : 'Cancel Watch',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
            ),
          ),
          const SizedBox(width: 10),
          // Close — treat as full close (edge case: user set up and immediately wants out)
          Expanded(
            child: OutlinedButton.icon(
              onPressed: closing ? null : onClose,
              style: OutlinedButton.styleFrom(
                foregroundColor: _ST.loss,
                side: const BorderSide(color: _ST.loss),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
                minimumSize: const Size.fromHeight(50),
              ),
              icon: const Icon(Icons.close_rounded, size: 18),
              label: const Text('Close',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            ),
          ),
        ]),
      );
    }

    // In-position — show full-width red Close strategy button
    return Container(
      padding: EdgeInsets.fromLTRB(
          16, 12, 16, MediaQuery.of(context).padding.bottom + 12),
      decoration: const BoxDecoration(
        gradient: LinearGradient(colors: [Color(0xFFFFFFFF), Color(0xFFF0F7FA)]),
        border: Border(top: BorderSide(color: _ST.divider, width: 1)),
      ),
      child: SizedBox(
        width: double.infinity,
        height: 50,
        child: ElevatedButton.icon(
          onPressed: closing ? null : onClose,
          style: ElevatedButton.styleFrom(
            backgroundColor: _ST.loss,
            foregroundColor: Colors.white,
            elevation: 0,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14)),
          ),
          icon: closing
              ? const _ActionShimmer()
              : const Icon(Icons.close_rounded, size: 20),
          label: Text(
            closing ? 'Closing…' : 'Close strategy',
            style: const TextStyle(
                fontSize: 15, fontWeight: FontWeight.w700),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// In-position banner
// ─────────────────────────────────────────────────────────────────────────────

class _ClosedBanner extends StatelessWidget {
  const _ClosedBanner({required this.status});
  final String status;

  @override
  Widget build(BuildContext context) {
    Color color;
    String label;
    IconData icon;
    switch (status) {
      case 'target_hit':
      case 'hit_target':    // legacy
        color = _ST.profit;
        label = 'Target hit — strategy closed';
        icon  = Icons.emoji_events_rounded;
        break;
      case 'sl_hit':
      case 'stoploss_hit':  // legacy
        color = _ST.loss;
        label = 'Stop-loss hit — strategy closed';
        icon  = Icons.shield_outlined;
        break;
      default:
        color = _ST.t2;
        label = 'Strategy closed';
        icon  = Icons.check_circle_outline_rounded;
    }

    return Container(
      padding: EdgeInsets.fromLTRB(
          16, 12, 16, MediaQuery.of(context).padding.bottom + 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.06),
        border: Border(top: BorderSide(color: color.withValues(alpha: 0.2))),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Text(label,
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: color)),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Section header label
// ─────────────────────────────────────────────────────────────────────────────

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w800,
        color: _ST.t1,
        letterSpacing: -0.1,
      ),
    );
  }
}
class _ActionShimmer extends StatelessWidget {
  const _ActionShimmer();
  @override
  Widget build(BuildContext context) => Shimmer.fromColors(
    baseColor: const Color(0x80FFFFFF), highlightColor: Colors.white,
    child: Container(width: 18, height: 18,
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(5))),
  );
}

class _RiskNotes extends StatelessWidget {
  const _RiskNotes({required this.description, required this.duration, required this.tags});
  final String description, duration;
  final List<String> tags;

  @override
  Widget build(BuildContext context) => Container(
    decoration: _ST.card(),
    clipBehavior: Clip.antiAlias,
    child: Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        key: const PageStorageKey('risk-rail-notes'),
        maintainState: true,
        tilePadding: const EdgeInsets.symmetric(horizontal: 14),
        childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
        iconColor: _ST.primary, collapsedIconColor: _ST.primary,
        title: const Text('Strategy notes', style: TextStyle(fontSize: 13,
            fontWeight: FontWeight.w700, color: _ST.t1)),
        subtitle: Text(
            [if (duration.isNotEmpty) duration, ...tags.take(2)].join(' · ').isEmpty
                ? 'Description and strategy details'
                : [if (duration.isNotEmpty) duration, ...tags.take(2)].join(' · '),
            maxLines: 1, overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11, color: _ST.t3)),
        children: [
          if (duration.isNotEmpty) Align(alignment: Alignment.centerLeft,
              child: Text('Expected: $duration', style: const TextStyle(fontSize: 12, color: _ST.t2))),
          if (description.isNotEmpty) ...[
            const SizedBox(height: 9),
            Align(alignment: Alignment.centerLeft, child: Text(description,
                style: const TextStyle(fontSize: 13, height: 1.5, color: _ST.t1))),
          ],
          if (tags.isNotEmpty) ...[
            const SizedBox(height: 10),
            Align(alignment: Alignment.centerLeft, child: Wrap(spacing: 6, runSpacing: 6,
                children: tags.map((tag) => _TagChip(tag: tag)).toList())),
          ],
        ],
      ),
    ),
  );
}
