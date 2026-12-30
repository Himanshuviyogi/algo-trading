import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'strategy_detail_screen.dart';

/// One candidate Firestore read while resolving a deep-linked strategy id.
class _DocCandidate {
  const _DocCandidate({required this.label, required this.read});

  final String label;
  final Future<DocumentSnapshot> Function() read;
}

/// Loader screen for deep links into a strategy detail.
///
/// Route: `/strategy-detail-link?id=<docId>&uid=<userUid>&source=own|admin`
///
/// `source=own`   → loads `users/{uid}/strategies/{id}`
/// `source=admin` → loads `admin_strategies/{id}`
///
/// [StrategyDetailScreen] does not read the raw Firestore doc — it reads a
/// flattened payload built by the strategies list screen (label from
/// stock.name, entry from trade.entry_price, target/SL from analysis, …).
/// This loader performs that same flattening so a deep-linked detail page
/// shows real data instead of blank fields.
class StrategyDeepLinkScreen extends StatefulWidget {
  const StrategyDeepLinkScreen(
      {super.key, required this.docId, this.uid, this.source = 'own'});

  final String docId;
  final String? uid;
  final String source;

  @override
  State<StrategyDeepLinkScreen> createState() => _StrategyDeepLinkScreenState();
}

class _StrategyDeepLinkScreenState extends State<StrategyDeepLinkScreen> {
  Map<String, dynamic>? _data;
  String? _error;
  bool _loading = true;
  bool _signalFallbackDone = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final fs = FirebaseFirestore.instance;
      final isAdminSource = widget.source == 'admin';

      // Candidate collections for this doc id, in priority order. Order docs
      // created from admin signals persist strategy_id = the algo-signal doc
      // id, and admin-strategy broadcasts carry admin_strategies ids, so the
      // id alone does not identify the collection — try each in turn.
      final candidates = <_DocCandidate>[
        if (!isAdminSource && (widget.uid ?? '').isNotEmpty)
          _DocCandidate(
            label: 'own strategy',
            read: () => fs
                .collection('users')
                .doc(widget.uid)
                .collection('strategies')
                .doc(widget.docId)
                .get(),
          ),
        _DocCandidate(
          label: 'admin strategy',
          read: () =>
              fs.collection('admin_strategies').doc(widget.docId).get(),
        ),
      ];

      Map<String, dynamic>? raw;
      for (final c in candidates) {
        debugPrint('[StrategyDeepLink] trying ${c.label} ${widget.docId}');
        final snap = await c.read();
        final data = snap.data();
        if (snap.exists && data != null) {
          raw = Map<String, dynamic>.from(data as Map);
          debugPrint(
              '[StrategyDeepLink] hit ${c.label} ${widget.docId}');
          break;
        }
      }

      // Last resort: the id may belong to an algo signal (auto-executed
      // entries). Open the signal detail instead of showing "not found".
      if (raw == null) {
        debugPrint(
            '[StrategyDeepLink] no strategy doc — trying algo_signals/${widget.docId}');
        final signalSnap =
            await fs.collection('algo_signals').doc(widget.docId).get();
        if (signalSnap.exists) {
          if (!mounted || _signalFallbackDone) return;
          _signalFallbackDone = true;
          debugPrint('[StrategyDeepLink] id is an algo signal — '
              'opening /recommendation/${widget.docId}');
          // Never navigate from inside the build frame — a cache-synchronous
          // Firestore read can resolve during route build, and replacing the
          // route mid-build makes the router's keyed Navigator subtree mount
          // twice ("GlobalKey used multiple times"). Defer past this frame.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            // Nonce keeps this page key distinct from any stack entry for the
            // same recommendation, avoiding duplicate-page-key assertions.
            context.pushReplacement(
                '/recommendation/${widget.docId}?_nk=${DateTime.now().microsecondsSinceEpoch}');
          });
          return;
        }
      }

      if (!mounted) return;
      if (raw == null) {
        setState(() {
          _loading = false;
          _error = 'Strategy not found. It may have been deleted.';
        });
        return;
      }
      final doc = Map<String, dynamic>.from(raw);
      setState(() {
        _data = _flattenStrategyDoc(doc);
        _loading = false;
      });
    } catch (e) {
      debugPrint('[StrategyDeepLink] load error: $e');
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e.toString();
        });
      }
    }
  }

  /// Mirrors the detail payload built by `_StrategyCard._detailPayload()` in
  /// user_strategies_screen.dart, so both entry points render identically.
  static Map<String, dynamic> _flattenStrategyDoc(Map<String, dynamic> d) {
    final stock = (d['stock'] as Map?)?.cast<String, dynamic>() ?? {};
    final trade = (d['trade'] as Map?)?.cast<String, dynamic>() ?? {};
    final analysis = (d['analysis'] as Map?)?.cast<String, dynamic>() ?? {};
    final meta = (d['meta'] as Map?)?.cast<String, dynamic>() ?? {};

    final label = (stock['name'] as String?) ??
        (d['title'] as String?) ??
        (d['name'] as String?) ??
        '—';
    final symbol = stock['symbol'] as String? ?? '';
    final action = trade['action'] as String? ?? 'BUY';
    final entry = (trade['entry_price'] as num?)?.toDouble() ?? 0;
    final target = (analysis['target'] as num?)?.toDouble() ?? 0;
    final target2 = (analysis['target2'] as num?)?.toDouble() ?? 0;
    final sl = (analysis['stoploss'] as num?)?.toDouble() ?? 0;
    final orderType =
        (trade['order_type'] as String? ?? 'LIMIT').toUpperCase();
    final productType =
        (d['product_type'] as String? ?? 'CNC').toUpperCase();
    final validity = (d['validity'] as String? ?? 'DAY').toUpperCase();
    final trailingSL = d['trailing_sl_enabled'] as bool? ?? false;
    final trailingSLMode = d['trailing_sl_mode'] as String? ?? 'points';
    final trailingSLValue =
        (d['trailing_sl_value'] as num?)?.toDouble() ?? 0;
    final autoExecute = d['auto_execute'] as bool? ?? false;
    final execMode = d['execution_mode'] as String? ?? 'immediate';
    final sizeMode = d['position_size_mode'] as String? ?? 'qty';
    final bracketOrder = d['bracket_order'] as bool? ?? false;
    final paperTrade = d['paper_trade'] as bool? ?? false;

    DateTime? parseDate(Object? v) {
      if (v is Timestamp) return v.toDate();
      if (v is String) return DateTime.tryParse(v);
      return null;
    }

    return {
      'label': label,
      'symbol': symbol,
      'category': d['category'] as String? ?? 'stocks',
      'type': d['type'] as String? ?? d['strategy_type'] as String? ?? '',
      'action': action,
      'entry': entry,
      'target': target,
      'target2': target2,
      'sl': sl,
      'duration': analysis['duration'] as String? ?? '',
      'badge': meta['badge'] as String? ?? d['badge'] as String? ?? '',
      'status': d['status'] as String? ?? 'live',
      'dropEnabled': d['drop_enabled'] as bool? ?? false,
      'isPublished': d['is_published'] as bool? ?? true,
      'confidence': d['confidence'] as String? ?? '',
      'tags': List<String>.from(d['tags'] as List? ?? []),
      'quantity': (d['quantity'] as num?)?.toInt() ??
          (d['shares'] as num?)?.toInt() ??
          (d['lots'] as num?)?.toInt() ??
          1,
      'description': d['body'] as String? ?? d['notes'] as String? ?? '',
      'orderType': orderType,
      'execMode': execMode,
      'trailingSL': trailingSL,
      'trailingSLMode': trailingSLMode,
      'trailingSLValue': trailingSLValue,
      'autoExecute': autoExecute,
      'sizeMode': sizeMode,
      'bracketOrder': bracketOrder,
      'paper_trade': paperTrade,
      'stock': d['stock'],
      'trade': d['trade'],
      'analysis': d['analysis'],
      'notes': d['notes'],
      'body': d['body'],
      'entry_condition_type': d['entry_condition_type'],
      'entry_condition_price': d['entry_condition_price'],
      'drop_trigger_type': d['drop_trigger_type'],
      'drop_trigger_price': d['drop_trigger_price'],
      'drop_trigger_min': d['drop_trigger_min'],
      'drop_trigger_max': d['drop_trigger_max'],
      'trailing_sl_enabled': trailingSL,
      'trailing_sl_mode': trailingSLMode,
      'trailing_sl_value': trailingSLValue,
      'auto_execute': autoExecute,
      'execution_mode': execMode,
      'position_size_mode': sizeMode,
      'lot_size': d['lot_size'],
      'capital_pct': d['capital_pct'],
      'fixed_rs': d['fixed_rs'],
      'bracket_order': bracketOrder,
      'productType': productType,
      'validity': validity,
      'validTill': parseDate(d['valid_till']),
      'product_type': productType,
      'entry_ltp': d['entry_ltp'],
      'exit_ltp': d['exit_ltp'],
      'realised_pnl_rs': d['realised_pnl_rs'],
      'realised_pnl_pct': d['realised_pnl_pct'],
    };
  }

  PreferredSizeWidget get _appBar => AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
          onPressed: () => context.pop(),
        ),
        title: const Text(
          'Strategy',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 18,
            color: Color(0xFF111827),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        appBar: _appBar,
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null || _data == null) {
      return Scaffold(
        appBar: _appBar,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Text(
                  _error ?? 'Strategy not found.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Color(0xFF6B7280)),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(onPressed: _load, child: const Text('Retry')),
            ],
          ),
        ),
      );
    }
    return StrategyDetailScreen(
      docId: widget.docId,
      uid: widget.uid ?? '',
      isOwn: widget.source == 'own',
      data: _data!,
    );
  }
}
