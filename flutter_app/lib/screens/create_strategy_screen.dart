import 'dart:async';
import 'dart:ui' show ImageFilter;
import 'dart:convert';
import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import '../blocs/auth_bloc.dart';
import '../cubits/entitlement_cubit.dart';
import '../services/live_price_service.dart';
import '../widgets/backtest_sheet.dart';
import '../widgets/payoff_thumbnail.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Design tokens
// ─────────────────────────────────────────────────────────────────────────────
abstract final class _K {
  static const bg         = Color(0xFFF4F7FC);
  static const surface    = Color(0xFFFFFFFF);
  static const surfaceAlt = Color(0xFFF0F6FA);
  static const divider    = Color(0xFFD5E0ED);
  static const primary    = Color(0xFF087F83);
  static const primaryBg  = Color(0xFFE0F3F1);
  static const profit     = Color(0xFF087F59);
  static const profitBg   = Color(0xFFE0F3EB);
  static const loss       = Color(0xFFC43853);
  static const lossBg     = Color(0xFFFBE6EB);
  static const warning    = Color(0xFFA36308);
  static const t1         = Color(0xFF14253C);
  static const t2         = Color(0xFF52647B);
  static const t3         = Color(0xFF64748B);
  static const t4         = Color(0xFF9BAEC3);

  static const glass = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xEFFFFFFF), Color(0xCFEAF4FA)],
  );

  static List<BoxShadow> get shadow => [
    BoxShadow(color: const Color(0xFF1E3A8A).withValues(alpha: 0.06), blurRadius: 12, offset: const Offset(0, 3)),
  ];

  static BoxDecoration card({Color? border}) => BoxDecoration(
    gradient: glass, borderRadius: BorderRadius.circular(10),
    border: Border.all(color: border ?? divider), boxShadow: shadow,
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Strategy type enum — drives which flow/steps are shown
// ─────────────────────────────────────────────────────────────────────────────
enum _StratType { options, stocks }

// (Step labels removed — single-scroll layout, no step wizard)

// ─────────────────────────────────────────────────────────────────────────────
// Stock instrument model — returned by /search-instruments or Firestore
// ─────────────────────────────────────────────────────────────────────────────
class _StockInstrument {
  final String symbol;
  final String name;
  final String exchange;

  const _StockInstrument({
    required this.symbol,
    required this.name,
    required this.exchange,
  });

  /// From price-server /search-instruments response item
  factory _StockInstrument.fromServerJson(Map<String, dynamic> j) =>
      _StockInstrument(
        // Strip -EQ suffix for display (e.g. "RELIANCE-EQ" → "RELIANCE")
        symbol:   (j['symbol']   as String? ?? '').toUpperCase().replaceAll('-EQ', ''),
        name:     j['name']     as String? ?? '',
        exchange: j['exchange'] as String? ?? 'NSE',
      );

  /// From Firestore instrument_tokens/{symbol} document
  factory _StockInstrument.fromFirestore(Map<String, dynamic> d) =>
      _StockInstrument(
        symbol:   (d['symbol']   as String? ?? '').toUpperCase(),
        name:     d['name']     as String? ?? d['symbol'] as String? ?? '',
        exchange: d['exchange'] as String? ?? 'NSE',
      );
}

// ─────────────────────────────────────────────────────────────────────────────
// Price server URL (used for instrument search; backtest URL lives in backtest_sheet.dart)
// ─────────────────────────────────────────────────────────────────────────────
const String _kServerUrl = String.fromEnvironment(
  'PRICE_SERVER_URL', defaultValue: 'http://31.172.87.141:3002',
);

// ─────────────────────────────────────────────────────────────────────────────
// Async instrument search — price server primary, Firestore fallback
// ─────────────────────────────────────────────────────────────────────────────

/// Calls GET /search-instruments?q=<query>&exchange=NSE
/// Falls back to Firestore instrument_tokens on any error.
Future<List<_StockInstrument>> _searchStockInstruments(String query) async {
  if (query.trim().length < 1) return _fetchFirestoreInstruments(query);

  try {
    final uri = Uri.parse('$_kServerUrl/search-instruments').replace(
      queryParameters: {
        'q':        query.trim(),
        'exchange': 'NSE',
        // Note: NSE cash equities have empty instrumentType in Angel One ScripMaster
        // so we do NOT pass type=EQ — we filter client-side instead
        'limit':    '30',
      },
    );
    final res = await http.get(uri).timeout(const Duration(seconds: 8));
    if (res.statusCode == 200) {
      final body    = jsonDecode(res.body) as Map<String, dynamic>;
      final results = (body['results'] as List<dynamic>? ?? [])
          .cast<Map<String, dynamic>>()
          .map(_StockInstrument.fromServerJson)
          .where((i) =>
      i.symbol.isNotEmpty &&
          // Keep only NSE cash equities: empty or 'EQ' instrumentType
          // Filter out futures (FUTSTK) and options (OPTSTK)
          !i.symbol.contains('FUT') &&
          !i.symbol.contains('CE') &&
          !i.symbol.contains('PE'))
          .toList();
      if (results.isNotEmpty) return results;
    }
  } catch (_) {
    // fall through to Firestore
  }
  return _fetchFirestoreInstruments(query);
}

/// Reads Firestore instrument_tokens collection, filters by query.
/// Used as the fallback when the price server is unreachable.
Future<List<_StockInstrument>> _fetchFirestoreInstruments(String query) async {
  try {
    final snap = await FirebaseFirestore.instance
        .collection('instrument_tokens')
        .where('enabled', isEqualTo: true)
        .limit(300)
        .get();
    final q = query.trim().toUpperCase();
    return snap.docs
        .map((d) => _StockInstrument.fromFirestore(d.data()))
        .where((i) =>
    i.exchange == 'NSE' &&
        (q.isEmpty || i.symbol.contains(q) || i.name.toUpperCase().contains(q)))
        .toList()
      ..sort((a, b) => a.symbol.compareTo(b.symbol));
  } catch (_) {
    return [];
  }
}

const _kIndexes = ['NIFTY', 'BANKNIFTY', 'FINNIFTY', 'MIDCPNIFTY', 'SENSEX'];

// ─────────────────────────────────────────────────────────────────────────────
// Lot sizes per index underlying — effective October 28, 2025 (NSE revised)
// Source: https://www.5paisa.com/news/nse-reduces-fo-lot-sizes-for-nifty-50-and-key-indices-from-october-28
// ─────────────────────────────────────────────────────────────────────────────
const _kLotSizes = {
  'NIFTY':       65.0,
  'BANKNIFTY':   30.0,
  'FINNIFTY':    60.0,
  'MIDCPNIFTY':  120.0,
  'SENSEX':      20.0,
};

// ─────────────────────────────────────────────────────────────────────────────
// Models
// ─────────────────────────────────────────────────────────────────────────────

class _Condition {
  // ── LHS ──────────────────────────────────────────────────────────────────
  String lhsType;     // 'Indicator' | 'Price'
  String indicator;   // indicator name when lhsType == 'Indicator'
  String lhsPrice;    // 'Close' | 'Open' | 'High' | 'Low' | 'LTP' | 'Volume'  when lhsType == 'Price'
  String paramA;      // 1st indicator param (period)
  String paramB;      // 2nd indicator param (e.g. Bollinger Std Dev / EMA slow period)
  String paramC;      // 3rd indicator param (MACD signal line)
  String candleSrc;   // 'Current Candle' | 'Previous Candle' | '2 Candles Ago'
  String timeframe;   // '' = same as strategy | '1min' | '3min' | '5min' | '15min' | '1hr' | '1D'
  // ── Operator ─────────────────────────────────────────────────────────────
  String op;
  // ── RHS ──────────────────────────────────────────────────────────────────
  bool   rhsNone;     // true = no RHS comparison (signal-based: Supertrend, MACD signal etc.)
  bool   rhsIsInd;    // true = compare against another indicator
  String valueA;      // numeric constant when rhsIsInd == false && rhsNone == false
  String valueB;      // RHS indicator name when rhsIsInd == true
  String paramC2;     // RHS indicator period when rhsIsInd == true
  // ── Logic gate to next row ────────────────────────────────────────────────
  String logic;       // 'AND' | 'OR'

  _Condition({
    this.lhsType   = 'Indicator',
    this.indicator = 'EMA',
    this.lhsPrice  = 'Close',
    this.paramA    = '20',
    this.paramB    = '',
    this.paramC    = '',
    this.candleSrc = 'Current Candle',
    this.timeframe = '',
    this.op        = '>',
    this.rhsNone   = false,
    this.rhsIsInd  = false,
    this.valueA    = '',
    this.valueB    = '',
    this.paramC2   = '',
    this.logic     = 'AND',
  });

  Map<String, dynamic> toMap() => {
    'lhs_type':          lhsType,
    'indicator':         indicator,
    'lhs_price':         lhsPrice,
    'param_a':           paramA,
    'param_b':           paramB,
    'param_c':           paramC,
    'candle_src':        candleSrc,
    'timeframe':         timeframe,
    'operator':          op,
    'rhs_none':          rhsNone,
    'rhs_is_indicator':  rhsIsInd,
    'value_a':           valueA,
    'value_b':           valueB,
    'rhs_period':        paramC2,
    'logic':             logic,
  };
}

class _Leg {
  String side;
  String optType;
  int    qty;
  String strikeMode;
  int    strikeN;
  double delta;
  bool   useSetupExpiry;
  String expiry;

  _Leg({
    this.side           = 'Buy',
    this.optType        = 'Call',
    this.qty            = 1,
    this.strikeMode     = 'ATM+N',
    this.strikeN        = 0,
    this.delta          = 0.30,
    this.useSetupExpiry = true,
    this.expiry         = 'Current Week',
  });

  String get strikeLabel {
    if (strikeMode == 'Delta') return 'Δ${delta.toStringAsFixed(2)}';
    if (strikeN == 0)          return 'ATM';
    return strikeN > 0 ? 'ATM+$strikeN' : 'ATM$strikeN';
  }

  Map<String, dynamic> toMap() => {
    'side': side, 'option_type': optType, 'quantity': qty,
    'strike_mode': strikeMode, 'strike_n': strikeN, 'delta': delta,
    'use_setup_expiry': useSetupExpiry, 'expiry': expiry,
  };
}

// ─────────────────────────────────────────────────────────────────────────────
// Strategy presets (Options only)
// ─────────────────────────────────────────────────────────────────────────────
class _Preset {
  final String name, description, icon, style;
  final List<_Leg> legs;
  final List<_Condition> entryConds;
  const _Preset({required this.name, required this.description, required this.icon, required this.style, required this.legs, required this.entryConds});
}

List<_Preset> _buildPresets() => [
  _Preset(
    name: 'Bull Call Spread', icon: '📈', style: 'Spread',
    description: 'Buy lower-strike call, sell higher-strike call. Capped profit & risk.',
    legs: [_Leg(side: 'Buy', optType: 'Call', strikeN: 0), _Leg(side: 'Sell', optType: 'Call', strikeN: 2)],
    entryConds: [_Condition(indicator: 'RSI', op: '>', valueA: '50', paramA: '14')],
  ),
  _Preset(
    name: 'Bear Put Spread', icon: '📉', style: 'Spread',
    description: 'Buy higher-strike put, sell lower-strike put. Bearish with capped risk.',
    legs: [_Leg(side: 'Buy', optType: 'Put', strikeN: 0), _Leg(side: 'Sell', optType: 'Put', strikeN: -2)],
    entryConds: [_Condition(indicator: 'RSI', op: '<', valueA: '45', paramA: '14')],
  ),
  _Preset(
    name: 'Straddle', icon: '⚖️', style: 'Buying',
    description: 'Buy ATM call + ATM put. Profits from large moves in either direction.',
    legs: [_Leg(side: 'Buy', optType: 'Call', strikeN: 0), _Leg(side: 'Buy', optType: 'Put', strikeN: 0)],
    // Enter when IV is elevated (>40) — buying a straddle works best when
    // a large directional move is expected (event/breakout). Avoid paying up
    // for vol that has already expanded (IV > 70 is usually too expensive).
    entryConds: [
      _Condition(indicator: 'IV / IV Rank', op: '>', valueA: '40', paramA: ''),
      _Condition(indicator: 'IV / IV Rank', op: '<', valueA: '70', paramA: '', logic: 'AND'),
    ],
  ),
  _Preset(
    name: 'Strangle', icon: '🔀', style: 'Buying',
    description: 'Buy OTM call + OTM put. Cheaper than straddle, needs bigger move.',
    legs: [_Leg(side: 'Buy', optType: 'Call', strikeN: 2), _Leg(side: 'Buy', optType: 'Put', strikeN: -2)],
    // Same rationale as straddle but slightly looser IV band because OTM
    // premiums are cheaper and can still be profitable with moderate vol expansion.
    entryConds: [
      _Condition(indicator: 'IV / IV Rank', op: '>', valueA: '35', paramA: ''),
      _Condition(indicator: 'IV / IV Rank', op: '<', valueA: '65', paramA: '', logic: 'AND'),
    ],
  ),
  _Preset(
    name: 'Iron Condor', icon: '🦅', style: 'Selling',
    description: 'Sell OTM strangle, buy further OTM wings. Profits in sideways market.',
    legs: [
      _Leg(side: 'Buy',  optType: 'Put',  strikeN: -4),
      _Leg(side: 'Sell', optType: 'Put',  strikeN: -2),
      _Leg(side: 'Sell', optType: 'Call', strikeN:  2),
      _Leg(side: 'Buy',  optType: 'Call', strikeN:  4),
    ],
    entryConds: [_Condition(indicator: 'IV / IV Rank', op: '>', valueA: '50', paramA: '')],
  ),
  _Preset(
    name: 'Covered Call', icon: '🛡️', style: 'Hedged',
    description: 'Long underlying futures + short OTM call. Income generation on a bullish view.',
    legs: [
      // Leg 1: long the underlying (represented as a deep ITM call proxy)
      _Leg(side: 'Buy',  optType: 'Call', strikeN: -6),   // deep ITM call ≈ long futures
      // Leg 2: short OTM call to collect premium
      _Leg(side: 'Sell', optType: 'Call', strikeN:  2),
    ],
    // Enter only in a confirmed uptrend: price above both 20 & 50 EMAs
    entryConds: [
      _Condition(indicator: 'EMA', op: '>', valueA: '', paramA: '20', paramB: '50'),
      _Condition(indicator: 'RSI', op: '<', valueA: '65', paramA: '14', logic: 'AND'),
    ],
  ),
];

// ─────────────────────────────────────────────────────────────────────────────
// Payoff diagram helpers
// ─────────────────────────────────────────────────────────────────────────────
class _PayoffPoint { final double spot, pnl; const _PayoffPoint({required this.spot, required this.pnl}); }

List<_PayoffPoint> _computePayoff({required List<_Leg> legs, required double spotPrice, required double lotSize}) {
  const steps = 40;
  final low  = spotPrice * 0.90;
  final high = spotPrice * 1.10;
  final inc  = (high - low) / steps;
  final pts  = <_PayoffPoint>[];
  for (int i = 0; i <= steps; i++) {
    final s = low + i * inc;
    double pnl = 0;
    for (final leg in legs) {
      final strikeOffset = leg.strikeMode == 'Delta'
          ? (leg.delta * 200).roundToDouble()
          : leg.strikeN * 50.0;
      final strike    = spotPrice + strikeOffset;
      double intrinsic = leg.optType == 'Call' ? math.max(0, s - strike) : math.max(0, strike - s);
      final premium   = spotPrice * 0.02;
      final legPnl    = leg.side == 'Buy'
          ? (intrinsic - premium) * leg.qty * lotSize
          : (premium - intrinsic) * leg.qty * lotSize;
      pnl += legPnl;
    }
    pts.add(_PayoffPoint(spot: s, pnl: pnl));
  }
  return pts;
}

// ─────────────────────────────────────────────────────────────────────────────
// Greeks estimation
// ─────────────────────────────────────────────────────────────────────────────
class _Greeks {
  final double delta, theta, iv;
  const _Greeks({required this.delta, required this.theta, required this.iv});

  static _Greeks estimate(_Leg leg, String underlying) {
    double baseDelta = leg.strikeMode == 'Delta' ? leg.delta : _deltaFromN(leg.strikeN, leg.optType);
    if (leg.optType == 'Put') baseDelta = -baseDelta;
    final baseIv    = underlying == 'BANKNIFTY' ? 14.5 : 12.0;
    final baseTheta = -(baseDelta.abs() * 2.0 + 0.5);
    return _Greeks(delta: baseDelta, theta: baseTheta, iv: baseIv);
  }

  static double _deltaFromN(int n, String type) => (0.50 - n.abs() * 0.05).clamp(0.05, 0.50);
}

// ─────────────────────────────────────────────────────────────────────────────
// CreateStrategyScreen
// ─────────────────────────────────────────────────────────────────────────────
class CreateStrategyScreen extends StatefulWidget {
  const CreateStrategyScreen({
    super.key,
    this.prefillSymbol, this.prefillName, this.prefillPrice,
    this.editDocId, this.editUid, this.prefillData,
    this.scrollToBacktest = false,
  });
  final String? prefillSymbol, prefillName;
  final double? prefillPrice;
  final String? editDocId, editUid;
  final Map<String, dynamic>? prefillData;
  final bool scrollToBacktest; // open & scroll to Backtest section on launch

  @override
  State<CreateStrategyScreen> createState() => _CSS();
}

class _CSS extends State<CreateStrategyScreen> {
  // Single-scroll — no PageController / step index needed
  final _scrollCtrl = ScrollController();
  bool _saving = false;
  bool get _editing => widget.editDocId != null;

  // Section expand/collapse state
  bool _secSetup      = true;
  bool _secConditions = true;
  bool _secLegs       = true;
  bool _secRisk       = true;
  bool _secBacktest   = false;

  // ── Strategy type (Options vs Stocks) ──────────────────────────────────────
  _StratType _stratType = _StratType.options;

  // ── Step 1 — Setup ─────────────────────────────────────────────────────────
  final _nameCtrl = TextEditingController(text: 'My Options Strategy');

  // Options-specific
  String _market      = 'NSE F&O';  // no Forex
  String _underlying  = 'NIFTY';    // index for options
  String _expiry      = 'Current Week';
  String _style       = 'Buying';
  String _tf          = '3m';

  // Stocks-specific
  String _stockMarket   = 'NSE Equity';
  String _stockSymbol   = '';       // set when user picks from live search
  String _stockName     = '';       // full company name from instrument data
  String _stockProduct  = 'Intraday';  // Intraday | Delivery
  String _stockTf       = '5m';
  String _stockStyle    = 'Long';

  // ── Step 2 — Conditions ────────────────────────────────────────────────────
  String _condTab = 'Entry';
  final List<_Condition> _entryConds = [
    _Condition(indicator: 'EMA',            op: '>',  valueA: '',   paramA: '20', paramB: '50'),
    _Condition(indicator: 'RSI',            op: '>',  valueA: '60', paramA: '14'),
    _Condition(indicator: 'Option Premium', op: '>',  valueA: '100'),
  ];
  final List<_Condition> _exitConds   = [];
  final List<_Condition> _filterConds = [];
  bool _advExp = true;
  final Set<String> _advSel = {
    'Open Interest (OI)', 'Put Call Ratio (PCR)', 'IV / IV Rank', 'Option Chain Data Filter',
  };
  List<_Condition> get _conds {
    if (_condTab == 'Exit')    return _exitConds;
    if (_condTab == 'Filters') return _filterConds;
    return _entryConds;
  }

  // ── Step 3 — Options Legs / Stock Position ─────────────────────────────────
  String _legsTab   = 'Strategy Legs';
  final List<_Leg> _legs = [
    _Leg(side: 'Buy',  optType: 'Call', strikeN: 0),
    _Leg(side: 'Sell', optType: 'Call', strikeN: 2),
  ];
  String _orderType   = 'Market Order';
  String _posSizing   = 'Fixed Lots';   // options: Fixed Lots | % of Capital
  String _stockSizing = 'Fixed Shares'; // stocks:  Fixed Shares | % of Capital
  final _capitalCtrl  = TextEditingController();
  final _lotsCtrl     = TextEditingController(text: '1');
  final _sharesCtrl   = TextEditingController(text: '10');
  final _pctCapCtrl   = TextEditingController(text: '5');

  // ── Step 1 Options extra ───────────────────────────────────────────────────
  String _optUnderlying = 'Cash';  // Cash | Futures

  // ── Entry Trigger — what the engine actually evaluates every minute ─────────
  // 'above'     → place order when LTP >= _entryTriggerPrice
  // 'below'     → place order when LTP <= _entryTriggerPrice
  // 'at_market' → place order immediately at market price
  String _entryTriggerType  = 'above';
  final _entryTriggerPriceCtrl = TextEditingController();

  // ── Step 4 — Risk & Exit ───────────────────────────────────────────────────
  final _slCtrl           = TextEditingController();
  final _tgtCtrl          = TextEditingController();
  final _maxLossCtrl      = TextEditingController();
  final _lockedProfitCtrl = TextEditingController(); // locked profit ₹ threshold
  final _lockAtCtrl       = TextEditingController(); // lock-at ₹ level
  String _timeExit        = 'Square off at 3:15 PM';
  bool   _trailSl         = false;
  final _trailSlPctCtrl   = TextEditingController(text: '1');  // default 1 % trail
  bool   _paperTrade      = false;

  // ── Deploy duration — how long the strategy stays in "watching" ────────────
  // 'today'    → valid_till = today 11:59 PM IST
  // '1w'       → valid_till = 7 days from now
  // '30d'      → valid_till = 30 days from now
  // 'custom'   → user picks a date via date picker
  // 'forever'  → valid_till is NOT written (engine watches indefinitely)
  String    _deployDuration     = 'forever';
  DateTime? _deployCustomDate;   // used only when _deployDuration == 'custom'

  // ── SL / Target mode: '% of entry' or '₹ amount' ─────────────────────────
  String _slMode  = '%';   // '%' | '₹'
  String _tgtMode = '%';   // '%' | '₹'

  // ── Square-off behaviour (uTrade: Partial vs Complete) ────────────────────
  // 'complete' → any leg hitting SL/Target closes ALL legs
  // 'partial'  → only the triggered leg closes; others keep running
  String _sqOffBehaviour = 'complete';

  // ── Move SL to Cost (breakeven stop) ─────────────────────────────────────
  bool   _moveSLtoCost   = false;

  // ── Trading schedule (uTrade: start time / end time / trading days) ────────
  String _startTime   = '09:20 AM';
  String _endTime     = '03:00 PM';
  final Set<String> _tradingDays = {'Mon', 'Tue', 'Wed', 'Thu', 'Fri'};

  // ── Re-entry / Re-order ────────────────────────────────────────────────────
  bool   _reEntry          = false;
  String _reEntryMode      = 'Time-based';   // Time-based | Signal-based
  String _reEntryWait      = '30';            // minutes to wait before re-entry

  // ── Backtest ───────────────────────────────────────────────────────────────
  BtResult? _btResult;
  String    _btRange = '3 Months'; // backtest date range

  // (single-scroll — no step list needed)

  @override
  void initState() {
    super.initState();

    // ── Live progress bar — rebuild whenever score-affecting fields change ──
    // _completionScore reads _nameCtrl, _slCtrl, _tgtCtrl directly.
    // Without listeners the score getter fires but the widget never rebuilds.
    void rebuildScore() { if (mounted) setState(() {}); }
    _nameCtrl.addListener(rebuildScore);
    _slCtrl.addListener(rebuildScore);
    _tgtCtrl.addListener(rebuildScore);
    _sharesCtrl.addListener(rebuildScore);
    _lotsCtrl.addListener(rebuildScore);
    _pctCapCtrl.addListener(rebuildScore);
    final sym = widget.prefillSymbol;
    if (sym != null) {
      if (_kIndexes.contains(sym.toUpperCase())) {
        // Came from an index context — stays Options
        _underlying = sym.toUpperCase();
      } else {
        // Came from a stock screener row — switch to Stocks flow
        _stratType   = _StratType.stocks;
        _stockSymbol = sym.toUpperCase();
        _stockName   = widget.prefillName ?? '';
        _nameCtrl.text = _stockName.isNotEmpty
            ? '$_stockName Strategy'
            : '$_stockSymbol Strategy';
        // Reset conditions to stock-safe defaults
        _entryConds
          ..clear()
          ..addAll([
            _Condition(indicator: 'EMA', op: '>', valueA: '', paramA: '20', paramB: '50'),
            _Condition(indicator: 'RSI', op: '>', valueA: '50', paramA: '14'),
          ]);
      }
    }

    if (widget.prefillName != null && sym != null && _kIndexes.contains(sym.toUpperCase())) {
      _nameCtrl.text = widget.prefillName!;
    }

    final pd = widget.prefillData;
    if (pd != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) _applyPrefill(pd); });
    }

    // When launched from "Backtest" button: expand & scroll to Backtest section
    if (widget.scrollToBacktest) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() => _secBacktest = true);
        // Give the list a frame to lay out before scrolling to the end
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _scrollCtrl.hasClients) {
            _scrollCtrl.animateTo(
              _scrollCtrl.position.maxScrollExtent,
              duration: const Duration(milliseconds: 500),
              curve: Curves.easeInOut,
            );
          }
        });
      });
    }
  }

  // ── Denormalize order type from Firestore token → display label ──────────
  // _buildDoc serializes 'MARKET', 'LIMIT', 'SL', 'SL_M'.
  // The dropdown items are 'Market Order', 'Limit Order', 'SL Order', 'SL-M Order'.
  static String _denormOrderType(String raw) {
    switch (raw.toUpperCase().replaceAll(' ', '_').replaceAll('-', '_')) {
      case 'MARKET':       return 'Market Order';
      case 'LIMIT':        return 'Limit Order';
      case 'SL':           return 'SL Order';
      case 'SL_M':         return 'SL-M Order';
      case 'MARKET_ORDER': return 'Market Order';
      case 'LIMIT_ORDER':  return 'Limit Order';
      case 'SL_ORDER':     return 'SL Order';
      case 'SL_M_ORDER':   return 'SL-M Order';
      default:             return 'Market Order';
    }
  }

  // ── Fix 2: full state restore from Firestore doc when editing ─────────────
  void _applyPrefill(Map<String, dynamic> d) {
    setState(() {
      // Strategy type
      final typeStr = d['strategy_type'] as String? ?? 'options';
      _stratType = typeStr == 'stocks' ? _StratType.stocks : _StratType.options;
      final isOpt = _stratType == _StratType.options;

      // Step 1 — Setup
      _nameCtrl.text = d['name'] as String? ?? _nameCtrl.text;
      if (isOpt) {
        _market     = d['market']         as String? ?? _market;
        _underlying = d['underlying']     as String? ?? _underlying;
        _expiry     = d['expiry']         as String? ?? _expiry;
        _style      = d['strategy_style'] as String? ?? _style;
        _tf         = d['timeframe']      as String? ?? _tf;
        _optUnderlying = d['opt_underlying_type'] as String? ?? _optUnderlying;
      } else {
        _stockMarket   = d['market']         as String? ?? _stockMarket;
        _stockSymbol   = d['underlying']     as String? ?? _stockSymbol;
        _stockName     = d['stock_name']     as String? ?? _stockName;
        _stockProduct  = d['product_type']   as String? ?? _stockProduct;
        _stockStyle    = d['strategy_style'] as String? ?? _stockStyle;
        _stockTf       = d['timeframe']      as String? ?? _stockTf;
      }

      // Step 2 — Conditions
      void loadConds(String key, List<_Condition> target) {
        final raw = d[key] as List<dynamic>?;
        if (raw == null || raw.isEmpty) return;
        target
          ..clear()
          ..addAll(raw.cast<Map<String, dynamic>>().map((m) => _Condition(
            lhsType:   m['lhs_type']         as String? ?? 'Indicator',
            indicator: m['indicator']        as String? ?? 'EMA',
            lhsPrice:  m['lhs_price']        as String? ?? 'Close',
            paramA:    m['param_a']          as String? ?? '',
            paramB:    m['param_b']          as String? ?? '',
            paramC:    m['param_c']          as String? ?? '',
            candleSrc: m['candle_src']       as String? ?? 'Current Candle',
            timeframe: m['timeframe']        as String? ?? '',
            op:        m['operator']         as String? ?? '>',
            rhsNone:   m['rhs_none']         as bool?   ?? false,
            rhsIsInd:  m['rhs_is_indicator'] as bool?   ?? false,
            valueA:    m['value_a']          as String? ?? '',
            valueB:    m['value_b']          as String? ?? '',
            paramC2:   m['rhs_period']       as String? ?? '',
            logic:     m['logic']            as String? ?? 'AND',          )));
      }
      loadConds('entry_conditions',  _entryConds);
      loadConds('exit_conditions',   _exitConds);
      loadConds('filter_conditions', _filterConds);

      // Step 3 — Legs (options only)
      if (isOpt) {
        final rawLegs = d['legs'] as List<dynamic>?;
        if (rawLegs != null && rawLegs.isNotEmpty) {
          _legs
            ..clear()
            ..addAll(rawLegs.cast<Map<String, dynamic>>().map((m) => _Leg(
              side:           m['side']           as String? ?? 'Buy',
              optType:        m['option_type']    as String? ?? 'Call',
              qty:            (m['quantity']      as num?)?.toInt()    ?? 1,
              strikeMode:     m['strike_mode']    as String? ?? 'ATM+N',
              strikeN:        (m['strike_n']      as num?)?.toInt()    ?? 0,
              delta:          (m['delta']         as num?)?.toDouble() ?? 0.30,
              useSetupExpiry: m['use_setup_expiry'] as bool? ?? true,
              expiry:         m['expiry']         as String? ?? 'Current Week',
            )));
        }
      }

      // Step 3 — Position sizing
      _orderType  = _denormOrderType(d['order_type'] as String? ?? _orderType);
      _posSizing  = d['position_sizing'] as String? ?? _posSizing;
      _stockSizing = _posSizing;
      final lots    = d['lots']           as int?;
      final shares  = d['shares']        as int?;
      final capital = d['capital_amount'] as double?;
      final capPct  = d['capital_pct']   as double?;
      if (lots    != null) _lotsCtrl.text    = '$lots';
      if (shares  != null) _sharesCtrl.text  = '$shares';
      if (capital != null) _capitalCtrl.text = '$capital';
      if (capPct  != null) _pctCapCtrl.text  = '$capPct';

      // Step 4 — Risk & Exit
      // Primary: read back the % fields that were saved by the wizard
      // Fallback: back-calculate % from absolute ₹ values + entry price
      //   (handles strategies saved before sl_pct/target_pct were written)
      double? sl  = _toDouble(d['sl_pct'])     ?? _toDouble(d['stoploss_pct']);
      double? tgt = _toDouble(d['target_pct']) ?? _toDouble(d['tgt_pct']);

      if ((sl == null || tgt == null)) {
        final entryPrice = _toDouble(d['entry_condition_price'])
            ?? _toDouble((d['trade'] as Map?)?['entry_price'])
            ?? 0.0;
        final analysis   = d['analysis'] as Map<String, dynamic>?;
        if (analysis != null && entryPrice > 0) {
          final slAbs  = _toDouble(analysis['stoploss']);
          final tgtAbs = _toDouble(analysis['target']);
          if (sl  == null && slAbs  != null) sl  = ((entryPrice - slAbs)  / entryPrice * 100).abs();
          if (tgt == null && tgtAbs != null) tgt = ((tgtAbs - entryPrice) / entryPrice * 100).abs();
        }
      }

      final maxLoss = _toDouble(d['max_loss']);
      final lockAt  = _toDouble(d['locked_profit_at']);
      final lockMin = _toDouble(d['locked_profit_min']);
      if (sl      != null) _slCtrl.text           = sl.toStringAsFixed(sl  % 1 == 0 ? 0 : 2);
      if (tgt     != null) _tgtCtrl.text          = tgt.toStringAsFixed(tgt % 1 == 0 ? 0 : 2);
      if (maxLoss != null) _maxLossCtrl.text       = '$maxLoss';
      if (lockAt  != null) _lockAtCtrl.text        = '$lockAt';
      if (lockMin != null) _lockedProfitCtrl.text  = '$lockMin';
      _trailSl    = d['trailing_sl']   as bool?   ?? _trailSl;
      final trailPct = d['trailing_sl_value'] as num?;
      if (trailPct != null && trailPct > 0) _trailSlPctCtrl.text = '$trailPct';
      _paperTrade = d['paper_trade']   as bool?   ?? _paperTrade;
      _timeExit   = d['time_exit']     as String? ?? _timeExit;
      _deployDuration = d['deploy_duration'] as String? ?? _deployDuration;
      final vt = d['valid_till'];
      if (vt is Timestamp) _deployCustomDate = vt.toDate();
      _slMode         = d['sl_mode']          as String? ?? _slMode;
      _tgtMode        = d['tgt_mode']         as String? ?? _tgtMode;
      _sqOffBehaviour = d['sqoff_behaviour']  as String? ?? _sqOffBehaviour;
      _moveSLtoCost   = d['move_sl_to_cost']  as bool?   ?? _moveSLtoCost;

      // Trading schedule
      _startTime = d['start_time'] as String? ?? _startTime;
      _endTime   = d['end_time']   as String? ?? _endTime;
      final days = d['trading_days'] as List<dynamic>?;
      if (days != null && days.isNotEmpty) {
        _tradingDays
          ..clear()
          ..addAll(days.cast<String>());
      }

      // Re-entry
      _reEntry     = d['re_entry']       as bool?   ?? _reEntry;
      _reEntryMode = d['re_entry_mode']  as String? ?? _reEntryMode;
      final reWait = d['re_entry_wait_min'] as int?;
      if (reWait != null) _reEntryWait = '$reWait';

      // Backtest range
      _btRange = d['backtest_range'] as String? ?? _btRange;

      // Entry trigger (engine fields)
      _entryTriggerType = d['entry_condition_type'] as String? ?? _entryTriggerType;
      final trigPrice   = d['entry_condition_price'] as num?;
      if (trigPrice != null) _entryTriggerPriceCtrl.text = '$trigPrice';
    });
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    _nameCtrl.dispose();
    _slCtrl.dispose(); _tgtCtrl.dispose(); _maxLossCtrl.dispose();
    _capitalCtrl.dispose(); _lotsCtrl.dispose(); _pctCapCtrl.dispose();
    _sharesCtrl.dispose(); _lockedProfitCtrl.dispose(); _lockAtCtrl.dispose();
    _entryTriggerPriceCtrl.dispose(); _trailSlPctCtrl.dispose();
    super.dispose();
  }

  void _back() async {
    // If there's meaningful content, ask before discarding
    final name = _nameCtrl.text.trim();
    final hasContent = name.isNotEmpty &&
        name != 'My Options Strategy' && name != 'My Stock Strategy';
    if (!hasContent) { context.pop(); return; }
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _K.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        title: const Text('Save before leaving?',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _K.t1)),
        content: const Text('Your strategy has unsaved changes.',
            style: TextStyle(fontSize: 13, color: _K.t2)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, 'discard'),
              child: const Text('Discard', style: TextStyle(color: _K.loss, fontWeight: FontWeight.w700))),
          TextButton(onPressed: () => Navigator.pop(ctx, 'draft'),
              child: const Text('Save Draft', style: TextStyle(color: _K.t2, fontWeight: FontWeight.w700))),
          TextButton(onPressed: () => Navigator.pop(ctx, 'stay'),
              child: const Text('Keep Editing', style: TextStyle(color: _K.primary, fontWeight: FontWeight.w700))),
        ],
      ),
    );
    if (!mounted) return;
    if (choice == 'discard') context.pop();
    else if (choice == 'draft') await _saveDraft();
    // 'stay' or null → do nothing
  }

  // ── Apply preset ───────────────────────────────────────────────────────────
  void _applyPreset(_Preset p) {
    // Close the sheet first, then apply state on the next frame so the
    // parent widget is fully back in the tree before we mutate it.
    Navigator.of(context).pop();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        _nameCtrl.text = p.name;
        _style         = p.style;

        // Rebuild legs from preset, preserving the current expiry setting
        _legs
          ..clear()
          ..addAll(p.legs.map((l) => _Leg(
            side:           l.side,
            optType:        l.optType,
            qty:            l.qty,
            strikeMode:     l.strikeMode,
            strikeN:        l.strikeN,
            delta:          l.delta,
            useSetupExpiry: true,
            expiry:         _expiry,
          )));

        // Rebuild entry conditions, preserving all fields including logic gate
        _entryConds
          ..clear()
          ..addAll(p.entryConds.map((c) => _Condition(
            lhsType:   c.lhsType,
            indicator: c.indicator,
            lhsPrice:  c.lhsPrice,
            paramA:    c.paramA,
            paramB:    c.paramB,
            paramC:    c.paramC,
            candleSrc: c.candleSrc,
            timeframe: c.timeframe,
            op:        c.op,
            rhsNone:   c.rhsNone,
            rhsIsInd:  c.rhsIsInd,
            valueA:    c.valueA,
            valueB:    c.valueB,
            paramC2:   c.paramC2,
            logic:     c.logic,
          )));

        // Also clear exit/filter conditions so stale data from a previous
        // preset doesn't bleed through
        _exitConds.clear();
        _filterConds.clear();
      });

      // Navigate to top so the user sees the populated fields.
      _scrollCtrl.animateTo(0, duration: const Duration(milliseconds: 300), curve: Curves.easeInOut);

      _snack('✅ "${p.name}" template applied');
    });
  }

  // ── Clone ──────────────────────────────────────────────────────────────────
  Future<void> _cloneStrategy() async {
    final auth = context.read<AuthBloc>().state;
    if (auth is! AuthAuthenticated) return;
    setState(() => _saving = true);
    try {
      final doc = _buildDoc(auth.uid, status: 'active');
      doc['name'] = '${_nameCtrl.text.trim()} (Copy)';
      doc['created_at'] = FieldValue.serverTimestamp();
      await FirebaseFirestore.instance.collection('users').doc(auth.uid).collection('strategies').add(doc);
      _snack('Strategy cloned!');
    } catch (e) {
      _snack('Clone failed: $e', err: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // ── Save / Deploy ──────────────────────────────────────────────────────────
  /// Save as draft — engine ignores it until explicitly deployed.
  Future<void> _saveDraft() async => _saveWithStatus('active');

  /// Deploy immediately — sets status='watching' so the engine picks it up.
  Future<void> _deployNow() async => _saveWithStatus('watching');

  Future<void> _saveWithStatus(String status) async {
    final auth = context.read<AuthBloc>().state;
    if (auth is! AuthAuthenticated) return;

    // ── Subscription limits gate ────────────────────────────────────────────
    final ent = context.read<EntitlementCubit>().state;
    if (!_editing) {
      final reason = ent.strategyLimitReason;
      if (reason != null) {
        _snack(reason, err: true);
        return;
      }
    }
    if (status == 'watching') {
      final reason = ent.deployLimitReason(paper: _paperTrade);
      if (reason != null) {
        _snack(reason, err: true);
        return;
      }
    }

    setState(() => _saving = true);
    try {
      final doc  = _buildDoc(auth.uid, status: status);
      final coll = FirebaseFirestore.instance.collection('users').doc(auth.uid).collection('strategies');
      if (_editing && widget.editDocId != null) {
        doc.remove('created_at');
        await coll.doc(widget.editDocId).update(doc);
        _snack(status == 'watching' ? '🚀 Strategy deployed!' : 'Strategy updated.');
      } else {
        await coll.add(doc);
        _snack(status == 'watching' ? '🚀 Strategy deployed and watching!' : 'Strategy saved as draft.');
      }
      if (mounted) context.pop();
    } catch (e) {
      _snack('Failed: $e', err: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Map<String, dynamic> _buildDoc(String uid, {String status = 'active'}) {
    final isOpt  = _stratType == _StratType.options;
    final sym    = isOpt ? _underlying : _stockSymbol;
    final action = isOpt
        ? (_style == 'Selling' ? 'SELL' : 'BUY')
        : (_stockStyle == 'Long' ? 'BUY' : 'SELL');

    // Compute flat ₹ entry/target/SL from prefillPrice or live price
    final liveSpotValue = _liveSpot(sym);
    final entryPrice = widget.prefillPrice ?? liveSpotValue;

    // Parse the raw user input (could be % or ₹ depending on _slMode/_tgtMode)
    final slInput  = double.tryParse(_slCtrl.text.trim());
    final tgtInput = double.tryParse(_tgtCtrl.text.trim());

    // Normalise to percentage values for sl_pct / target_pct (always stored as %).
    // When the user typed a raw ₹ amount, back-calculate the % from entryPrice.
    final double? slPct = _slMode == '₹'
        ? (slInput  != null && entryPrice > 0 ? (slInput  / entryPrice * 100) : null)
        : slInput;
    final double? tgtPct = _tgtMode == '₹'
        ? (tgtInput != null && entryPrice > 0 ? (tgtInput / entryPrice * 100) : null)
        : tgtInput;

    // Pre-compute absolute ₹ values for analysis.stoploss / analysis.target.
    // These are what the engine reads directly; sl_pct/target_pct are the fallback.
    final double? slAbs = _slMode == '₹'
        ? slInput
        : (slPct  != null && entryPrice > 0 ? entryPrice * (1 - slPct  / 100) : null);
    final double? tgtAbs = _tgtMode == '₹'
        ? tgtInput
        : (tgtPct != null && entryPrice > 0 ? entryPrice * (1 + tgtPct / 100) : null);

    // Entry trigger fields — what the engine evaluates every minute
    final triggerPrice = double.tryParse(_entryTriggerPriceCtrl.text.trim());
    final orderTypeNorm = _orderType.toUpperCase().replaceAll(' ORDER', '').replaceAll(' ', '_');

    return {
      'name':             _nameCtrl.text.trim(),
      'strategy_type':    isOpt ? 'options' : 'stocks',
      'market':           isOpt ? _market : _stockMarket,
      'instrument_type':  isOpt ? 'Index Options' : 'Stocks',
      'underlying':       sym,
      'stock_name':       isOpt ? '' : _stockName,

      // ── nested stock map — read by engine + StrategyCard ─────────────────
      'stock': {
        'symbol':   sym,
        'name':     isOpt ? sym : (_stockName.isNotEmpty ? _stockName : sym),
        'exchange': isOpt ? 'NSE' : (_stockMarket.contains('BSE') ? 'BSE' : 'NSE'),
      },

      // ── nested trade map — read by engine + StrategyCard ─────────────────
      'trade': {
        'action':       action,
        'entry_price':  widget.prefillPrice ?? liveSpotValue,
        'order_type':   orderTypeNorm,
        if (isOpt) 'expiry': _expiry,
        if (!isOpt) 'product_type': _stockProduct,
      },

      // ── nested analysis map — read by position monitor ────────────────────
      'analysis': {
        if (tgtAbs != null) 'target':   tgtAbs,
        if (slAbs  != null) 'stoploss': slAbs,
        'duration': _tf,
      },

      // ── engine entry condition fields ─────────────────────────────────────
      'entry_condition_type':  _entryTriggerType,
      if (triggerPrice != null) 'entry_condition_price': triggerPrice,
      'auto_execute': true,

      // ── position sizing ───────────────────────────────────────────────────
      'position_sizing':   isOpt ? _posSizing : _stockSizing,
      if (isOpt)  'lots':  int.tryParse(_lotsCtrl.text.trim()),
      if (!isOpt) 'shares': int.tryParse(_sharesCtrl.text.trim()),
      if (isOpt) 'lot_size': (_kLotSizes[_underlying] ?? 65).toInt(),
      'capital_amount':    double.tryParse(_capitalCtrl.text.trim()),
      'capital_pct':       double.tryParse(_pctCapCtrl.text.trim()),

      // ── order config ──────────────────────────────────────────────────────
      'order_type':        orderTypeNorm,
      'product_type':      isOpt ? 'NRML' : (_stockProduct == 'Intraday' ? 'MIS' : 'CNC'),
      'validity':          'DAY',

      // ── trailing SL ───────────────────────────────────────────────────────
      'trailing_sl_enabled': _trailSl,
      'trailing_sl_mode':    'pct',
      'trailing_sl_value':   _trailSl ? (double.tryParse(_trailSlPctCtrl.text.trim()) ?? 1.0) : 0.0,

      // ── risk / exit fields (both flat % and computed ₹) ──────────────────
      if (isOpt)  'expiry':     _expiry,
      'strategy_style':   isOpt ? _style : _stockStyle,
      'timeframe':        isOpt ? _tf : _stockTf,
      'sl_pct':           slPct,
      'target_pct':       tgtPct,
      'max_loss':         double.tryParse(_maxLossCtrl.text.trim()),
      'locked_profit_at': double.tryParse(_lockAtCtrl.text.trim()),
      'locked_profit_min': double.tryParse(_lockedProfitCtrl.text.trim()),
      'paper_trade':      _paperTrade,
      'time_exit':        _timeExit,
      'sl_mode':          _slMode,
      'tgt_mode':         _tgtMode,
      'sqoff_behaviour':  _sqOffBehaviour,
      'move_sl_to_cost':  _moveSLtoCost,
      'start_time':       _startTime,
      'end_time':         _endTime,
      'trading_days':     _tradingDays.toList(),
      're_entry':         _reEntry,
      're_entry_mode':    _reEntryMode,
      're_entry_wait_min': int.tryParse(_reEntryWait),
      'backtest_range':   _btRange,
      if (isOpt) 'opt_underlying_type': _optUnderlying,

      // ── conditions (for future advanced engine evaluation) ────────────────
      'entry_conditions':  _entryConds.map((c) => c.toMap()).toList(),
      'exit_conditions':   _exitConds.map((c) => c.toMap()).toList(),
      'filter_conditions': _filterConds.map((c) => c.toMap()).toList(),
      'advanced_options':  _advSel.toList(),
      if (isOpt)  'legs':  _legs.map((l) => l.toMap()).toList(),
      if (!isOpt) 'stock_side': _stockStyle == 'Long' ? 'Buy' : 'Sell',

      // ── deployment duration → valid_till ─────────────────────────────────
      // Only written when deploying (status == 'watching') and duration is set.
      // Engine reads valid_till to auto-expire the strategy if the entry
      // condition was never met before this timestamp.
      if (status == 'watching' && _deployDuration != 'forever') ...{
        'valid_till': Timestamp.fromDate(_resolveValidTill()),
        'deployed_at': FieldValue.serverTimestamp(),
        'deploy_duration': _deployDuration,
      },
      if (status == 'watching' && _deployDuration == 'forever') ...{
        'deployed_at': FieldValue.serverTimestamp(),
        'deploy_duration': 'forever',
      },

      // ── metadata ──────────────────────────────────────────────────────────
      'created_at': FieldValue.serverTimestamp(),
      'user_id':    uid,
      'source':     'user',
      'status':     status,   // 'active' (draft) or 'watching' (deployed)
      'category':   isOpt ? 'options' : 'stocks',
      'type':       isOpt ? 'options_strategy' : 'stocks_strategy',
    };
  }

  /// Computes the valid_till DateTime from the selected deploy duration.
  DateTime _resolveValidTill() {
    final nowIst = DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30));
    switch (_deployDuration) {
      case 'today':
        // End of today IST (11:59 PM)
        final eod = DateTime(nowIst.year, nowIst.month, nowIst.day, 23, 59, 0);
        return eod.subtract(const Duration(hours: 5, minutes: 30)); // back to UTC
      case '1w':
        return DateTime.now().toUtc().add(const Duration(days: 7));
      case '30d':
        return DateTime.now().toUtc().add(const Duration(days: 30));
      case 'custom':
        // Falls back to 7 days if user somehow skipped the date picker
        return (_deployCustomDate ?? DateTime.now().add(const Duration(days: 7))).toUtc();
      default:
        return DateTime.now().toUtc().add(const Duration(days: 365));
    }
  }

  void _snack(String msg, {bool err = false}) {    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Row(children: [
        Icon(err ? Icons.error_outline_rounded : Icons.check_circle_outline_rounded, color: Colors.white, size: 18),
        const SizedBox(width: 10),
        Expanded(child: Text(msg)),
      ]),
      backgroundColor: err ? _K.loss : _K.t1,
      behavior: SnackBarBehavior.floating,
      margin: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ));
  }

  // ── Completion score — drives section status badges & button state ──────────
  // Returns 0–100. We check: name, instrument, conditions, legs/position,
  // risk fields. Each bucket worth ~20 points.
  //
  // Buckets:
  //   1. Name        — non-default strategy name
  //   2. Instrument  — underlying/symbol selected
  //   3. Conditions  — at least 1 entry condition with a value filled in
  //   4. Position    — options: legs added; stocks: shares/lots/sizing configured
  //   5. Risk        — at least one of SL % or Target % is set
  int get _completionScore {
    int score = 0;
    // 1. Name not default
    final name = _nameCtrl.text.trim();
    if (name.isNotEmpty && name != 'My Options Strategy' && name != 'My Stock Strategy') score += 20;
    // 2. Instrument set
    if (_stratType == _StratType.options && _underlying.isNotEmpty) score += 20;
    if (_stratType == _StratType.stocks  && _stockSymbol.isNotEmpty) score += 20;
    // 3. At least 1 entry condition with a value
    if (_entryConds.isNotEmpty && _entryConds.any((c) => c.valueA.isNotEmpty || c.rhsIsInd || c.rhsNone)) score += 20;
    // 4. Position sizing configured (NOT a duplicate of bucket 2 for stocks)
    if (_stratType == _StratType.options) {
      // Options: needs at least 1 leg
      if (_legs.isNotEmpty) score += 20;
    } else {
      // Stocks: needs shares/lots filled in OR a sizing mode other than Fixed Shares with a value
      final sizingOk = _sharesCtrl.text.trim().isNotEmpty
          || _lotsCtrl.text.trim().isNotEmpty
          || _pctCapCtrl.text.trim().isNotEmpty;
      if (sizingOk) score += 20;
    }
    // 5. Risk: at least SL or target set
    if (_slCtrl.text.trim().isNotEmpty || _tgtCtrl.text.trim().isNotEmpty) score += 20;
    return score.clamp(0, 100);
  }

  /// Returns a list of human-readable strings describing what is still missing.
  /// Empty list means the strategy is 100% complete.
  List<String> get _pendingItems {
    final items = <String>[];
    final name = _nameCtrl.text.trim();
    if (name.isEmpty || name == 'My Options Strategy' || name == 'My Stock Strategy') {
      items.add('Give your strategy a unique name');
    }
    final hasInstrument = _stratType == _StratType.options
        ? _underlying.isNotEmpty
        : _stockSymbol.isNotEmpty;
    if (!hasInstrument) {
      items.add(_stratType == _StratType.options
          ? 'Select an underlying index (e.g. NIFTY)'
          : 'Search and pick a stock');
    }
    final hasCondition = _entryConds.isNotEmpty &&
        _entryConds.any((c) => c.valueA.isNotEmpty || c.rhsIsInd || c.rhsNone);
    if (!hasCondition) {
      items.add('Set at least one entry condition value');
    }
    if (_stratType == _StratType.options) {
      if (_legs.isEmpty) items.add('Add at least one option leg');
    } else {
      final sizingOk = _sharesCtrl.text.trim().isNotEmpty
          || _lotsCtrl.text.trim().isNotEmpty
          || _pctCapCtrl.text.trim().isNotEmpty;
      if (!sizingOk) items.add('Set quantity (shares, lots, or % of capital)');
    }
    final hasRisk = _slCtrl.text.trim().isNotEmpty || _tgtCtrl.text.trim().isNotEmpty;
    if (!hasRisk) items.add('Add a Stop Loss % or Target % in Risk section');
    return items;
  }

  // Returns a status label for each section based on its own completeness.
  String _sectionStatus(String section) {
    switch (section) {
      case 'setup':
        final name = _nameCtrl.text.trim();
        final hasName = name.isNotEmpty && name != 'My Options Strategy' && name != 'My Stock Strategy';
        final hasInstrument = _stratType == _StratType.options ? _underlying.isNotEmpty : _stockSymbol.isNotEmpty;
        if (hasName && hasInstrument) return 'done';
        if (hasInstrument) return 'partial';
        return 'empty';
      case 'conditions':
        if (_entryConds.any((c) => c.valueA.isNotEmpty || c.rhsIsInd || c.rhsNone)) return 'done';
        if (_entryConds.isNotEmpty) return 'partial';
        return 'empty';
      case 'legs':
        if (_stratType == _StratType.options) return _legs.isNotEmpty ? 'done' : 'empty';
        return _stockSymbol.isNotEmpty ? 'done' : 'empty';
      case 'risk':
        if (_slCtrl.text.trim().isNotEmpty && _tgtCtrl.text.trim().isNotEmpty) return 'done';
        if (_slCtrl.text.trim().isNotEmpty || _tgtCtrl.text.trim().isNotEmpty) return 'partial';
        return 'empty';
      default: return 'empty';
    }
  }

  bool get _readyToDeploy => _completionScore >= 80;

  @override
  Widget build(BuildContext context) {
    // Resolve limit reason once so we can pass it down to the ActionCard and
    // the top banner without calling context.read<> multiple times.
    final ent = context.watch<EntitlementCubit>().state;
    final _strategyBlockReason = _editing ? null : ent.strategyLimitReason;
    return _buildScaffold(context, strategyBlockReason: _strategyBlockReason);
  }

  Widget _buildScaffold(BuildContext context, {required String? strategyBlockReason}) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) { if (!didPop) _back(); },
    child: Scaffold(
      backgroundColor: _K.bg,
      appBar: _appBar(),
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFF4F7FC), Color(0xFFE0F3F1), Color(0xFFDCE8FC)],
          ),
        ),
        child: CustomScrollView(
          controller: _scrollCtrl,
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 32),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  // ── Subscription limit banner (create mode only) ───────────────
                  if (strategyBlockReason != null) ...[
                    _SubscriptionLimitBanner(reason: strategyBlockReason),
                    const SizedBox(height: 16),
                  ],

                  // ── Strategy type ──────────────────────────────────────────────
                  _TypeSelector(
                    selected: _stratType,
                    onChanged: (t) => setState(() {
                      _stratType = t;
                      _nameCtrl.text = t == _StratType.options ? 'My Options Strategy' : 'My Stock Strategy';
                      _entryConds
                        ..clear()
                        ..addAll(t == _StratType.options
                            ? [
                          _Condition(indicator: 'EMA',          op: '>', valueA: '',   paramA: '20', paramB: '50'),
                          _Condition(indicator: 'RSI',          op: '>', valueA: '60', paramA: '14'),
                          _Condition(indicator: 'IV / IV Rank', op: '<', valueA: '30'),
                        ]
                            : [
                          _Condition(indicator: 'EMA', op: '>', valueA: '',   paramA: '20', paramB: '50'),
                          _Condition(indicator: 'RSI', op: '>', valueA: '50', paramA: '14'),
                        ]);
                      _exitConds.clear();
                      _filterConds.clear();
                    }),
                  ),
                  const SizedBox(height: 20),

                  // ── SECTION 1: Setup ───────────────────────────────────────────
                  _SectionCard(
                    title: '1  Setup',
                    icon: Icons.tune_rounded,
                    status: _sectionStatus('setup'),
                    expanded: _secSetup,
                    onToggle: () => setState(() => _secSetup = !_secSetup),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      _Label('Strategy Name'),
                      _TxtInput(ctrl: _nameCtrl, hint: _stratType == _StratType.options ? 'My Options Strategy' : 'My Stock Strategy'),
                      const SizedBox(height: 16),
                      if (_stratType == _StratType.options) ..._optionsSetupFields(),
                      if (_stratType == _StratType.stocks)  ..._stocksSetupFields(),
                    ]),
                  ),
                  const SizedBox(height: 12),

                  // ── SECTION 2: Conditions ──────────────────────────────────────
                  _SectionCard(
                    title: '2  Conditions',
                    icon: Icons.account_tree_rounded,
                    status: _sectionStatus('conditions'),
                    expanded: _secConditions,
                    onToggle: () => setState(() => _secConditions = !_secConditions),
                    child: _conditionsContent(),
                  ),
                  const SizedBox(height: 12),

                  // ── SECTION 3: Legs / Position ─────────────────────────────────
                  _SectionCard(
                    title: _stratType == _StratType.options ? '3  Option Legs' : '3  Position',
                    icon: _stratType == _StratType.options ? Icons.layers_rounded : Icons.bar_chart_rounded,
                    status: _sectionStatus('legs'),
                    expanded: _secLegs,
                    onToggle: () => setState(() => _secLegs = !_secLegs),
                    child: _stratType == _StratType.options ? _legsContent2() : _stockPositionContent(),
                  ),
                  const SizedBox(height: 12),

                  // ── SECTION 4: Risk & Exit ─────────────────────────────────────
                  _SectionCard(
                    title: '4  Risk & Exit',
                    icon: Icons.shield_outlined,
                    status: _sectionStatus('risk'),
                    expanded: _secRisk,
                    onToggle: () => setState(() => _secRisk = !_secRisk),
                    child: _riskContent(),
                  ),
                  const SizedBox(height: 12),

                  // ── SECTION 5: Backtest ────────────────────────────────────────
                  _SectionCard(
                    title: '5  Backtest',
                    icon: Icons.analytics_rounded,
                    expanded: _secBacktest,
                    onToggle: () => setState(() => _secBacktest = !_secBacktest),
                    child: _backtestContent(),
                  ),
                  const SizedBox(height: 20),

                  // ── Inline action card — embedded in scroll ────────────────────
                  _ActionCard(
                    score: _completionScore,
                    pendingItems: _pendingItems,
                    readyToDeploy: _readyToDeploy,
                    saving: _saving,
                    isEditing: _editing,
                    subscriptionBlockReason: strategyBlockReason,
                    onSaveDraft: (_saving || strategyBlockReason != null) ? null : _saveDraft,
                    onDeploy: (_saving || strategyBlockReason != null) ? null : _deployNow,
                  ),
                ]),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  AppBar _appBar() => AppBar(
    backgroundColor: _K.surface, elevation: 0,
    scrolledUnderElevation: 0, surfaceTintColor: Colors.transparent,
    leading: IconButton(
      icon: const Icon(Icons.arrow_back_rounded, color: _K.t1, size: 22),
      onPressed: _back,
    ),
    title: Text(
      _editing ? 'Edit Strategy' : 'Create Strategy',
      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _K.t1, letterSpacing: -0.3),
    ),
    actions: [
      if (_stratType == _StratType.options)
        IconButton(
          icon: const Icon(Icons.auto_awesome_rounded, color: _K.primary, size: 20),
          tooltip: 'Templates',
          onPressed: _showTemplatesSheet,
        ),
      if (_editing)
        IconButton(
          icon: const Icon(Icons.copy_rounded, color: _K.t2, size: 18),
          tooltip: 'Clone Strategy',
          onPressed: _saving ? null : _cloneStrategy,
        ),
      Padding(
        padding: const EdgeInsets.only(right: 8),
        child: Container(
          width: 32, height: 32,
          decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: _K.divider), color: _K.surface),
          child: const Icon(Icons.help_outline_rounded, size: 15, color: _K.t2),
        ),
      ),
    ],
  );

  // ── Templates sheet ─────────────────────────────────────────────────────────
  void _showTemplatesSheet() {
    final presets = _buildPresets();
    showModalBottomSheet<void>(
      context: context, isScrollControlled: true, backgroundColor: Colors.transparent,
      builder: (_) => _TemplatesSheet(presets: presets, onApply: _applyPreset),
    );
  }

  // ════════════════════════════════════════════════════════════════════════════
  // SECTION 1 — SETUP fields
  // ════════════════════════════════════════════════════════════════════════════
  List<Widget> _optionsSetupFields() => [
    _Label('Market'),
    _Chips(options: const ['NSE F&O', 'BSE F&O', 'MCX'], sel: _market, onTap: (v) => setState(() => _market = v)),
    const SizedBox(height: 16),
    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _Label('Underlying'),
        _Drop(value: _underlying, items: _kIndexes, onChanged: (v) => setState(() => _underlying = v!)),
      ])),
      const SizedBox(width: 12),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _Label('Expiry'),
        _Drop(
          value: _expiry,
          items: const ['Current Week', 'Next Week', 'Monthly', 'Far Month'],
          onChanged: (v) => setState(() {
            _expiry = v!;
            for (final l in _legs) { if (l.useSetupExpiry) l.expiry = _expiry; }
          }),
        ),
      ])),
    ]),
    const SizedBox(height: 16),
    _Label('Underlying Type'),
    _Chips(options: const ['Cash', 'Futures'], sel: _optUnderlying, onTap: (v) => setState(() => _optUnderlying = v)),
    const SizedBox(height: 16),
    _Label('Strategy Style'),
    _Chips(options: const ['Buying', 'Selling', 'Spread', 'Hedged'], sel: _style, onTap: (v) => setState(() => _style = v)),
    const SizedBox(height: 16),
    _Label('Time Frame'),
    _Chips(options: const ['1m', '3m', '5m', '15m', '1H', '1D'], sel: _tf, onTap: (v) => setState(() => _tf = v)),
    const SizedBox(height: 16),
    _buildEntryTriggerCard(),
  ];

  List<Widget> _stocksSetupFields() => [
    _Label('Market'),
    _Chips(options: const ['NSE Equity', 'BSE Equity'], sel: _stockMarket, onTap: (v) => setState(() => _stockMarket = v)),
    const SizedBox(height: 16),
    _Label('Stock Symbol'),
    _StockSearchField(
      value: _stockSymbol, displayName: _stockName,
      onSelected: (inst) => setState(() { _stockSymbol = inst.symbol; _stockName = inst.name; }),
    ),
    const SizedBox(height: 16),
    _Label('Product Type'),
    _Chips(options: const ['Intraday', 'Delivery'], sel: _stockProduct, onTap: (v) => setState(() => _stockProduct = v)),
    const SizedBox(height: 16),
    _Label('Direction'),
    _Chips(options: const ['Long', 'Short'], sel: _stockStyle, onTap: (v) => setState(() => _stockStyle = v)),
    const SizedBox(height: 16),
    _Label('Time Frame'),
    _Chips(options: const ['1m', '3m', '5m', '15m', '1H', '1D', '1W'], sel: _stockTf, onTap: (v) => setState(() => _stockTf = v)),
    const SizedBox(height: 16),
    _buildEntryTriggerCard(),
  ];

  Widget _buildEntryTriggerCard() {
    final sym       = _stratType == _StratType.options ? _underlying : _stockSymbol;
    final livePrice = _liveSpot(sym);
    final hint      = livePrice > 0 ? livePrice.toStringAsFixed(0) : 'e.g. 24500';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _K.surface, borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _K.primary.withValues(alpha: 0.35), width: 1.5),
        boxShadow: _K.shadow,
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(width: 32, height: 32, decoration: BoxDecoration(color: _K.primaryBg, borderRadius: BorderRadius.circular(8)),
              child: const Icon(Icons.bolt_rounded, color: _K.primary, size: 17)),
          const SizedBox(width: 10),
          const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Entry Trigger', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _K.t1)),
            Text('Engine checks this every minute', style: TextStyle(fontSize: 10, color: _K.t3)),
          ])),
          Container(padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(color: _K.profit.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(6)),
              child: const Text('REQUIRED', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: _K.profit, letterSpacing: 0.5))),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: _TriggerTypeBtn(label: '↑ Above', sel: _entryTriggerType == 'above', onTap: () => setState(() => _entryTriggerType = 'above'))),
          const SizedBox(width: 8),
          Expanded(child: _TriggerTypeBtn(label: '↓ Below', sel: _entryTriggerType == 'below', onTap: () => setState(() => _entryTriggerType = 'below'))),
          const SizedBox(width: 8),
          Expanded(child: _TriggerTypeBtn(label: '⚡ Market', sel: _entryTriggerType == 'at_market', onTap: () => setState(() => _entryTriggerType = 'at_market'))),
        ]),
        if (_entryTriggerType != 'at_market') ...[
          const SizedBox(height: 12),
          _NumField(ctrl: _entryTriggerPriceCtrl, label: 'Trigger Price', hint: hint, prefix: '₹'),
        ] else ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: _K.surfaceAlt, borderRadius: BorderRadius.circular(8), border: Border.all(color: _K.divider)),
            child: const Row(children: [
              Icon(Icons.flash_on_rounded, size: 13, color: _K.warning), SizedBox(width: 6),
              Expanded(child: Text('Market order placed immediately when deployed.', style: TextStyle(fontSize: 11, color: _K.t2, height: 1.4))),
            ]),
          ),
        ],
      ]),
    );
  }

  // ════════════════════════════════════════════════════════════════════════════
  // SECTION 2 — CONDITIONS
  // ════════════════════════════════════════════════════════════════════════════
  Widget _conditionsContent() {
    final conds = _conds;
    final isOpt = _stratType == _StratType.options;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _SegBar(options: const ['Entry', 'Exit', 'Filters'], sel: _condTab, onChanged: (v) => setState(() => _condTab = v)),
      const SizedBox(height: 14),
      if (conds.isEmpty)
        _CondEmptyState(condTab: _condTab, onAdd: () => setState(() => conds.add(_Condition())))
      else ...[
        ...List.generate(conds.length, (i) {
          final isLast = i == conds.length - 1;
          return Column(children: [
            _CondRow(
              index: i, cond: conds[i],
              isOptions: _stratType == _StratType.options,
              strategyTf: _stratType == _StratType.options ? _tf : _stockTf,
              onDelete: conds.length > 1 ? () => setState(() => conds.removeAt(i)) : null,
              onChanged: (_) => setState(() {}),
            ),
            if (!isLast)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Center(
                  child: GestureDetector(
                    onTap: () => setState(() { conds[i].logic = conds[i].logic == 'AND' ? 'OR' : 'AND'; }),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                      decoration: BoxDecoration(color: conds[i].logic == 'AND' ? _K.primary : _K.warning, borderRadius: BorderRadius.circular(10)),
                      child: Text(conds[i].logic, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white, letterSpacing: 0.5)),
                    ),
                  ),
                ),
              ),
          ]);
        }),
        const SizedBox(height: 10),
        GestureDetector(
          onTap: () => setState(() => conds.add(_Condition())),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(color: _K.primaryBg, borderRadius: BorderRadius.circular(8), border: Border.all(color: _K.primary.withValues(alpha: 0.3))),
            child: const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(Icons.add_circle_rounded, color: _K.primary, size: 18), SizedBox(width: 6),
              Text('Add Condition', style: TextStyle(color: _K.primary, fontWeight: FontWeight.w700, fontSize: 13)),
            ]),
          ),
        ),
      ],
      if (isOpt) ...[
        const SizedBox(height: 16),
        _AdvPanel(
          selected: _advSel, expanded: _advExp,
          onToggleExpand: () => setState(() => _advExp = !_advExp),
          onToggleOpt: (o) => setState(() { if (_advSel.contains(o)) _advSel.remove(o); else _advSel.add(o); }),
        ),
      ],
    ]);
  }

  // ════════════════════════════════════════════════════════════════════════════
  // SECTION 3 — LEGS (Options)
  // ════════════════════════════════════════════════════════════════════════════
  Widget _legsContent2() {
    final spot    = _liveSpot(_underlying);
    final lotSize = _kLotSizes[_underlying] ?? 65.0;

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      // Legs tab bar: Legs | Full Payoff
      _SegBar(options: const ['Strategy Legs', 'Full Payoff'], sel: _legsTab, onChanged: (v) => setState(() => _legsTab = v)),
      const SizedBox(height: 14),
      if (_legsTab == 'Strategy Legs') ...[
        ...List.generate(_legs.length, (i) => _LegCard(
          index: i, leg: _legs[i], underlying: _underlying, setupExpiry: _expiry,
          onDelete: _legs.length > 1 ? () => setState(() => _legs.removeAt(i)) : null,
          onChanged: (_) => setState(() {}),
        )),
        const SizedBox(height: 8),
        GestureDetector(
          onTap: () => setState(() => _legs.add(_Leg(useSetupExpiry: true, expiry: _expiry))),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: _K.card(),
            child: const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(Icons.add_circle_outline_rounded, color: _K.primary, size: 18), SizedBox(width: 8),
              Text('Add Leg', style: TextStyle(color: _K.primary, fontWeight: FontWeight.w700, fontSize: 13)),
            ]),
          ),
        ),
        // V1 engine limitation notice for multi-leg strategies
        if (_legs.length > 1) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: _K.warning.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: _K.warning.withValues(alpha: 0.25)),
            ),
            child: const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.info_outline_rounded, size: 14, color: _K.warning),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Multi-leg execution is not yet supported by the live engine (V1). '
                      'Only the primary leg will be executed automatically. '
                      'You can still save and use this strategy for backtesting and manual tracking.',
                  style: TextStyle(fontSize: 11, color: _K.warning, height: 1.5),
                ),
              ),
            ]),
          ),
        ],
        const SizedBox(height: 16),
        _Label('Order Type'),
        _Drop(value: _orderType, items: const ['Market Order', 'Limit Order', 'SL Order', 'SL-M Order'], onChanged: (v) => setState(() => _orderType = v!)),
        const SizedBox(height: 16),
        _Label('Position Sizing'),
        _Chips(options: const ['Fixed Lots', '% of Capital'], sel: _posSizing, onTap: (v) => setState(() => _posSizing = v)),
        const SizedBox(height: 12),
        _PositionSizingInputs(mode: _posSizing, lotsCtrl: _lotsCtrl, capitalCtrl: _capitalCtrl, pctCapCtrl: _pctCapCtrl, lotSize: _kLotSizes[_underlying] ?? 65, underlying: _underlying),
        const SizedBox(height: 14),
        _MarginEstimate(legs: _legs, underlying: _underlying, lots: int.tryParse(_lotsCtrl.text) ?? 1, lotSize: lotSize, spotPrice: spot),

        // ── Always-visible live payoff mini chart ───────────────────────────
        const SizedBox(height: 16),
        _InlinePayoff(legs: _legs, spotPrice: spot, lotSize: lotSize, onExpand: () => setState(() => _legsTab = 'Full Payoff')),
      ],
      if (_legsTab == 'Full Payoff') _payoffContent(),
    ]);
  }

  Widget _payoffContent() {
    final spot    = _liveSpot(_underlying);
    final lotSize = _kLotSizes[_underlying] ?? 65.0;
    final pts     = _computePayoff(legs: _legs, spotPrice: spot, lotSize: lotSize);
    final maxPnl  = pts.map((p) => p.pnl).reduce(math.max);
    final minPnl  = pts.map((p) => p.pnl).reduce(math.min);
    final range   = (maxPnl - minPnl).abs().clamp(1.0, double.infinity);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        _PayoffMetric(label: 'Max Profit', value: maxPnl >= 1e9 ? 'Unlimited' : '₹${_fmt(maxPnl)}', color: maxPnl >= 0 ? _K.profit : _K.loss),
        const SizedBox(width: 12),
        _PayoffMetric(label: 'Max Loss', value: minPnl <= -1e9 ? 'Unlimited' : '₹${_fmt(minPnl)}', color: minPnl < 0 ? _K.loss : _K.profit),
      ]),
      const SizedBox(height: 16),
      Container(height: 200, padding: const EdgeInsets.all(16), decoration: _K.card(),
          child: CustomPaint(painter: _PayoffPainter(points: pts, minPnl: minPnl, range: range), child: const SizedBox.expand())),
      const SizedBox(height: 8),
      Center(child: Text('Spot range: ₹${_fmt(pts.first.spot)} – ₹${_fmt(pts.last.spot)}', style: const TextStyle(fontSize: 11, color: _K.t3))),
      const SizedBox(height: 16),
      ...List.generate(_legs.length, (i) {
        final l = _legs[i]; final g = _Greeks.estimate(l, _underlying);
        return Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10), decoration: _K.card(),
          child: Row(children: [
            Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: l.side == 'Buy' ? _K.profitBg : _K.lossBg, borderRadius: BorderRadius.circular(6)),
                child: Text(l.side, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: l.side == 'Buy' ? _K.profit : _K.loss))),
            const SizedBox(width: 8),
            Expanded(child: Text('Leg ${i+1}: ${l.optType} ${l.strikeLabel}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _K.t1))),
            _GreekChip(label: 'Δ', value: g.delta.toStringAsFixed(2)), const SizedBox(width: 4),
            _GreekChip(label: 'θ', value: g.theta.toStringAsFixed(1)), const SizedBox(width: 4),
            _GreekChip(label: 'IV', value: '${g.iv.toStringAsFixed(1)}%'),
          ]),
        );
      }),
    ]);
  }

  // ════════════════════════════════════════════════════════════════════════════
  // SECTION 3 — POSITION (Stocks)
  // ════════════════════════════════════════════════════════════════════════════
  Widget _stockPositionContent() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Container(
      padding: const EdgeInsets.all(14), decoration: _K.card(border: _K.primary.withValues(alpha: 0.2)),
      child: Row(children: [
        Container(width: 40, height: 40, decoration: BoxDecoration(color: _K.primaryBg, borderRadius: BorderRadius.circular(8)),
            child: const Center(child: Icon(Icons.bar_chart_rounded, color: _K.primary, size: 20))),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_stockSymbol.isEmpty ? 'No symbol selected' : _stockSymbol, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _K.t1)),
          Text(_stockName.isNotEmpty ? _stockName : '$_stockMarket · $_stockProduct', style: const TextStyle(fontSize: 11, color: _K.t3)),
        ])),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(color: _stockStyle == 'Long' ? _K.profitBg : _K.lossBg, borderRadius: BorderRadius.circular(8)),
          child: Text(_stockStyle == 'Long' ? '↑ Long' : '↓ Short', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _stockStyle == 'Long' ? _K.profit : _K.loss)),
        ),
      ]),
    ),
    const SizedBox(height: 16),
    _Label('Order Type'),
    _Drop(value: _orderType, items: const ['Market Order', 'Limit Order', 'SL Order', 'SL-M Order'], onChanged: (v) => setState(() => _orderType = v!)),
    const SizedBox(height: 16),
    _Label('Position Sizing'),
    _Chips(options: const ['Fixed Shares', '% of Capital'], sel: _stockSizing, onTap: (v) => setState(() => _stockSizing = v)),
    const SizedBox(height: 12),
    _StockPositionSizingInputs(mode: _stockSizing, sharesCtrl: _sharesCtrl, capitalCtrl: _capitalCtrl, pctCapCtrl: _pctCapCtrl, symbol: _stockSymbol),
  ]);

  // ════════════════════════════════════════════════════════════════════════════
  // SECTION 4 — RISK & EXIT
  // ════════════════════════════════════════════════════════════════════════════
  Widget _riskContent() {
    // Live ₹ equivalents — computed from entry price × pct
    final sym        = _stratType == _StratType.options ? _underlying : _stockSymbol;
    final entryPrice = widget.prefillPrice ?? _liveSpot(sym);

    double? _slEquiv() {
      final v = double.tryParse(_slCtrl.text.trim());
      if (v == null || v <= 0) return null;
      if (_slMode == '%' && entryPrice > 0) return entryPrice * v / 100;
      return null; // already ₹
    }
    double? _tgtEquiv() {
      final v = double.tryParse(_tgtCtrl.text.trim());
      if (v == null || v <= 0) return null;
      if (_tgtMode == '%' && entryPrice > 0) return entryPrice * v / 100;
      return null;
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [

      // ── SL ────────────────────────────────────────────────────────────────
      _RiskModeField(
        label:     'Stop Loss',
        ctrl:      _slCtrl,
        mode:      _slMode,
        onMode:    (m) => setState(() { _slMode = m; _slCtrl.clear(); }),
        presetsPct: const ['25', '50', '75', '100'],
        presetsRs:  const ['500', '1000', '2000', '5000'],
        equiv:     _slMode == '%' ? _slEquiv() : null,
        equivLabel: _slMode == '%' ? '≈ ₹ loss at current price' : null,
        isLoss:    true,
      ),

      const SizedBox(height: 14),

      // ── Target ────────────────────────────────────────────────────────────
      _RiskModeField(
        label:     'Target Profit',
        ctrl:      _tgtCtrl,
        mode:      _tgtMode,
        onMode:    (m) => setState(() { _tgtMode = m; _tgtCtrl.clear(); }),
        presetsPct: const ['50', '100', '150', '200'],
        presetsRs:  const ['1000', '2000', '5000', '10000'],
        equiv:     _tgtMode == '%' ? _tgtEquiv() : null,
        equivLabel: _tgtMode == '%' ? '≈ ₹ gain at current price' : null,
        isLoss:    false,
      ),

      const SizedBox(height: 14),

      // ── Max Loss + Trailing SL ────────────────────────────────────────────
      Row(children: [
        Expanded(child: _NumField(ctrl: _maxLossCtrl, label: 'Max Loss ₹', hint: 'e.g. 5000', prefix: '₹')),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Trailing SL', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: _K.t3)),
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(color: _K.surfaceAlt, borderRadius: BorderRadius.circular(8), border: Border.all(color: _K.divider)),
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              const Text('Enabled', style: TextStyle(fontSize: 12, color: _K.t2)),
              SizedBox(height: 20, child: Switch.adaptive(value: _trailSl, onChanged: (v) => setState(() => _trailSl = v), activeColor: _K.primary)),
            ]),
          ),
          if (_trailSl) ...[
            const SizedBox(height: 8),
            _NumField(
              ctrl:   _trailSlPctCtrl,
              label:  'Trail distance',
              hint:   '1.0',
              suffix: '% of price',
            ),
          ],
        ])),
      ]),

      const SizedBox(height: 16),
      Divider(color: _K.divider),
      const SizedBox(height: 14),

      // ── Square-off Behaviour (uTrade feature) ─────────────────────────────
      const Text('Square-off Behaviour', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _K.t1)),
      const SizedBox(height: 4),
      const Text('What happens when one leg hits its SL or Target', style: TextStyle(fontSize: 11, color: _K.t3)),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(child: _SqOffCard(
          title:    'Complete',
          subtitle: 'All legs close when any one is triggered',
          icon:     Icons.close_fullscreen_rounded,
          selected: _sqOffBehaviour == 'complete',
          onTap:    () => setState(() => _sqOffBehaviour = 'complete'),
        )),
        const SizedBox(width: 10),
        Expanded(child: _SqOffCard(
          title:    'Partial',
          subtitle: 'Only the triggered leg closes; others run',
          icon:     Icons.cut_rounded,
          selected: _sqOffBehaviour == 'partial',
          onTap:    () => setState(() => _sqOffBehaviour = 'partial'),
        )),
      ]),
      const SizedBox(height: 6),
      const Text(
        '⚠ Partial exit is saved but not yet enforced by the live engine — both modes currently close all legs together.',
        style: TextStyle(fontSize: 10, color: _K.warning, height: 1.4),
      ),

      const SizedBox(height: 14),

      // ── Move SL to Cost (uTrade feature) ──────────────────────────────────
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: _moveSLtoCost ? _K.profit.withValues(alpha: 0.05) : _K.surfaceAlt,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: _moveSLtoCost ? _K.profit.withValues(alpha: 0.3) : _K.divider),
        ),
        child: Row(children: [
          Container(
            width: 36, height: 36,
            decoration: BoxDecoration(
              color: _moveSLtoCost ? _K.profit.withValues(alpha: 0.12) : _K.surface,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: _moveSLtoCost ? _K.profit.withValues(alpha: 0.3) : _K.divider),
            ),
            child: Icon(Icons.shield_rounded, size: 18, color: _moveSLtoCost ? _K.profit : _K.t3),
          ),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Move SL to Cost', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _K.t1)),
            const SizedBox(height: 2),
            const Text('Once profit is locked, move stop-loss to entry price (breakeven)', style: TextStyle(fontSize: 11, color: _K.t3, height: 1.4)),
          ])),
          const SizedBox(width: 10),
          Switch.adaptive(value: _moveSLtoCost, onChanged: (v) => setState(() => _moveSLtoCost = v), activeColor: _K.profit),
        ]),
      ),

      const SizedBox(height: 16),
      Divider(color: _K.divider),
      const SizedBox(height: 12),

      // ── Locked profit ─────────────────────────────────────────────────────
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Locked Profit', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _K.t1)),
          SizedBox(height: 2),
          Text('Lock a floor once a profit threshold is hit', style: TextStyle(fontSize: 11, color: _K.t3)),
        ]),
        Switch(
          value: _lockedProfitCtrl.text.isNotEmpty || _lockAtCtrl.text.isNotEmpty,
          onChanged: (v) => setState(() { if (!v) { _lockedProfitCtrl.clear(); _lockAtCtrl.clear(); } }),
          activeColor: _K.profit,
        ),
      ]),
      if (_lockedProfitCtrl.text.isNotEmpty || _lockAtCtrl.text.isNotEmpty) ...[
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: _NumField(ctrl: _lockAtCtrl,       label: 'Profit hits ₹',  hint: 'e.g. 6000', prefix: '₹')),
          const SizedBox(width: 12),
          Expanded(child: _NumField(ctrl: _lockedProfitCtrl, label: 'Lock minimum ₹', hint: 'e.g. 3000', prefix: '₹')),
        ]),
      ],

      const SizedBox(height: 16),
      Divider(color: _K.divider),
      const SizedBox(height: 12),

      // ── Time exit ─────────────────────────────────────────────────────────
      _Label('Square-off Time'),
      _Drop(
        value: _timeExit,
        items: const ['Square off at 3:15 PM', 'Square off at 3:00 PM', 'Square off at 2:30 PM', 'No time-based exit'],
        onChanged: (v) => setState(() => _timeExit = v!),
      ),
      const SizedBox(height: 16),

      // ── Trading schedule ──────────────────────────────────────────────────
      Row(children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Start Time', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: _K.t3)),
          const SizedBox(height: 4),
          _MiniDrop(value: _startTime, items: const ['09:15 AM', '09:20 AM', '09:30 AM', '10:00 AM', '10:30 AM', '11:00 AM'], onChanged: (v) => setState(() => _startTime = v!)),
        ])),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('End Time', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: _K.t3)),
          const SizedBox(height: 4),
          _MiniDrop(value: _endTime, items: const ['01:00 PM', '02:00 PM', '02:30 PM', '03:00 PM', '03:15 PM'], onChanged: (v) => setState(() => _endTime = v!)),
        ])),
      ]),
      const SizedBox(height: 12),
      const Text('Trading Days', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: _K.t3)),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: ['Mon', 'Tue', 'Wed', 'Thu', 'Fri'].map((day) {
        final sel = _tradingDays.contains(day);
        return GestureDetector(
          onTap: () => setState(() { if (sel) { if (_tradingDays.length > 1) _tradingDays.remove(day); } else _tradingDays.add(day); }),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: 48, height: 36,
            decoration: BoxDecoration(color: sel ? _K.primary : _K.surfaceAlt, borderRadius: BorderRadius.circular(8), border: Border.all(color: sel ? _K.primary : _K.divider)),
            child: Center(child: Text(day, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: sel ? Colors.white : _K.t2))),
          ),
        );
      }).toList()),

      const SizedBox(height: 16),
      Divider(color: _K.divider),
      const SizedBox(height: 12),

      // ── Paper trade ───────────────────────────────────────────────────────
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Text('🧪 ', style: TextStyle(fontSize: 15)), Text('Paper Trade', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _K.t1))]),
          SizedBox(height: 2),
          Text('Simulate without real orders', style: TextStyle(fontSize: 11, color: _K.t3)),
        ]),
        Switch(value: _paperTrade, onChanged: (v) => setState(() => _paperTrade = v), activeColor: const Color(0xFFD97706)),
      ]),

      const SizedBox(height: 16),
      Divider(color: _K.divider),
      const SizedBox(height: 12),

      // ── Deploy duration ───────────────────────────────────────────────────
      // How long this strategy stays in "watching" before the engine auto-cancels
      // it if the entry condition was never met. Writes valid_till on deploy.
      Row(children: [
        const Icon(Icons.timer_outlined, size: 15, color: _K.primary),
        const SizedBox(width: 6),
        const Text('Strategy Valid For', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _K.t1)),
        const Spacer(),
        if (_deployDuration == 'custom' && _deployCustomDate != null)
          Text(
            '${_deployCustomDate!.day}/${_deployCustomDate!.month}/${_deployCustomDate!.year}',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: _K.primary),
          ),
      ]),
      const SizedBox(height: 4),
      const Text('Engine auto-cancels watching if entry not triggered by this time', style: TextStyle(fontSize: 11, color: _K.t3)),
      const SizedBox(height: 10),
      Wrap(
        spacing: 8, runSpacing: 8,
        children: [
          ...['today', '1w', '30d', 'forever'].map((opt) {
            final labels = {'today': 'Today', '1w': '1 Week', '30d': '30 Days', 'forever': 'No Expiry'};
            final sel = _deployDuration == opt;
            return GestureDetector(
              onTap: () => setState(() => _deployDuration = opt),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: sel ? _K.primary : _K.surfaceAlt,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: sel ? _K.primary : _K.divider),
                ),
                child: Text(labels[opt]!, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: sel ? Colors.white : _K.t2)),
              ),
            );
          }),
          // Custom date picker
          GestureDetector(
            onTap: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: _deployCustomDate ?? DateTime.now().add(const Duration(days: 7)),
                firstDate: DateTime.now().add(const Duration(days: 1)),
                lastDate: DateTime.now().add(const Duration(days: 365)),
                builder: (ctx, child) => Theme(
                  data: Theme.of(ctx).copyWith(
                    colorScheme: const ColorScheme.light(primary: _K.primary),
                  ),
                  child: child!,
                ),
              );
              if (picked != null) setState(() { _deployDuration = 'custom'; _deployCustomDate = picked; });
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: _deployDuration == 'custom' ? _K.primary : _K.surfaceAlt,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: _deployDuration == 'custom' ? _K.primary : _K.divider),
              ),
              child: Text('Custom Date', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _deployDuration == 'custom' ? Colors.white : _K.t2)),
            ),
          ),
        ],
      ),

      const SizedBox(height: 16),
      Divider(color: _K.divider),
      const SizedBox(height: 12),

      // ── Re-entry ──────────────────────────────────────────────────────────
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Icon(Icons.replay_rounded, color: _K.primary, size: 15), SizedBox(width: 6), Text('Re-entry After Exit', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _K.t1))]),
          SizedBox(height: 2),
          Text('Re-enter after SL or target hit', style: TextStyle(fontSize: 11, color: _K.t3)),
        ]),
        Switch(value: _reEntry, onChanged: (v) => setState(() => _reEntry = v), activeColor: _K.primary),
      ]),
      if (_reEntry) ...[
        const SizedBox(height: 12),
        _Chips(options: const ['Time-based', 'Signal-based'], sel: _reEntryMode, onTap: (v) => setState(() => _reEntryMode = v)),
        if (_reEntryMode == 'Time-based') ...[
          const SizedBox(height: 10),
          const Text('Wait before re-entering', style: TextStyle(fontSize: 11, color: _K.t3)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: ['15', '30', '45', '60', '90'].map((m) {
            final sel = _reEntryWait == m;
            return GestureDetector(
              onTap: () => setState(() => _reEntryWait = m),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                decoration: BoxDecoration(
                  color: sel ? _K.primary : _K.surfaceAlt,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: sel ? _K.primary : _K.divider),
                ),
                child: Text('${m}m', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: sel ? Colors.white : _K.t2)),
              ),
            );
          }).toList()),
        ],
      ],
    ]);
  }

  // ════════════════════════════════════════════════════════════════════════════
  // SECTION 5 — BACKTEST
  // ════════════════════════════════════════════════════════════════════════════
  // SECTION 5 — BACKTEST
  // ════════════════════════════════════════════════════════════════════════════
  Widget _backtestContent() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      // Period selector — kept here so saving still captures _btRange
      const Text('Period', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: _K.t3)),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: ['1 Month', '3 Months', '6 Months', '1 Year', '2 Years'].map((r) {
        final sel = _btRange == r;
        return GestureDetector(
          onTap: () => setState(() { _btRange = r; _btResult = null; }),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
            decoration: BoxDecoration(
              color: sel ? _K.primary : _K.surfaceAlt,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: sel ? _K.primary : _K.divider),
            ),
            child: Text(r, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: sel ? Colors.white : _K.t2)),
          ),
        );
      }).toList()),

      const SizedBox(height: 16),

      // ── Result summary card (shown after a run) ──────────────────────────
      if (_btResult != null) ...[
        _BtInlineResult(result: _btResult!),
        const SizedBox(height: 12),
      ],

      // ── Action button ────────────────────────────────────────────────────
      GestureDetector(
        onTap: _openBacktestSheet,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            color: _btResult != null ? _K.surfaceAlt : _K.primary,
            borderRadius: BorderRadius.circular(10),
            border: _btResult != null ? Border.all(color: _K.divider) : null,
            boxShadow: _btResult == null ? [
              BoxShadow(
                color: _K.primary.withValues(alpha: 0.28),
                blurRadius: 14,
                offset: const Offset(0, 5),
              ),
            ] : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                _btResult != null ? Icons.refresh_rounded : Icons.bolt_rounded,
                color: _btResult != null ? _K.t2 : Colors.white,
                size: 18,
              ),
              const SizedBox(width: 8),
              Text(
                _btResult != null ? 'Re-run Backtest' : 'Run Backtest',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: _btResult != null ? _K.t2 : Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    ]);
  }

  /// Build payload and open the shared BacktestSheet.
  /// When the user closes it the returned BtResult is saved back to state.
  Future<void> _openBacktestSheet() async {
    final payload = <String, dynamic>{
      'underlying': _stratType == _StratType.options ? _underlying : _stockSymbol,
      'timeframe':  _stratType == _StratType.options ? _tf : _stockTf,
      'slPct':      _slCtrl.text.trim().isEmpty  ? '50'  : _slCtrl.text.trim(),
      'tgtPct':     _tgtCtrl.text.trim().isEmpty ? '100' : _tgtCtrl.text.trim(),
      'action':     _stratType == _StratType.options
          ? (_style == 'Selling' ? 'SELL' : 'BUY')
          : (_stockStyle == 'Long' ? 'BUY' : 'SELL'),
      'shares':     int.tryParse(_sharesCtrl.text.trim()) ?? 10,
      'entryConds': _entryConds.map((c) => c.toMap()).toList(),
      'exitConds':  _exitConds.map((c) => c.toMap()).toList(),
      if (_stratType == _StratType.options)
        'legs': _legs.map((l) => l.toMap()).toList(),
    };

    if (!mounted) return;
    final result = await showBacktestSheet(
      context,
      strategyName:   _nameCtrl.text.trim().isNotEmpty ? _nameCtrl.text.trim() : 'Strategy',
      payload:        payload,
      initialRange:   _btRange,
      existingResult: _btResult,
    );

    // Persist result (and the range used) back to screen state so the
    // inline summary card stays visible after the sheet is dismissed.
    if (result != null && mounted) {
      setState(() {
        _btResult = result;
        _btRange  = result.range;
      });
    }
  }

  // ── Helpers ────────────────────────────────────────────────────────────────
  String _fmt(double v) {
    final a = v.abs();
    if (a >= 100000) return '${(v / 100000).toStringAsFixed(1)}L';
    if (a >= 1000)   return '${(v / 1000).toStringAsFixed(1)}K';
    return v.toStringAsFixed(0);
  }

  // ── Fix 3: live spot price helper ─────────────────────────────────────────
  static const _kStaticSpot = {
    'NIFTY': 24500.0, 'BANKNIFTY': 52000.0, 'FINNIFTY': 23000.0,
    'MIDCPNIFTY': 12000.0, 'SENSEX': 80000.0,
  };
  double _liveSpot(String symbol) =>
      LivePriceService.instance.getPrice(symbol)?.ltp ??
          _kStaticSpot[symbol] ??
          24500.0;

  /// Safe numeric coercion — handles int, double, String, and null from Firestore.
  double? _toDouble(dynamic v) {
    if (v == null) return null;
    if (v is double) return v;
    if (v is int)    return v.toDouble();
    if (v is String) return double.tryParse(v);
    return null;
  }

} // end _CSS
// ─────────────────────────────────────────────────────────────────────────────
// Section card — collapsible section wrapper for the single-scroll layout
// ─────────────────────────────────────────────────────────────────────────────
class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.title,
    required this.icon,
    required this.expanded,
    required this.onToggle,
    required this.child,
    this.status, // 'done' | 'partial' | 'empty' | null
  });
  final String title;
  final IconData icon;
  final bool expanded;
  final VoidCallback onToggle;
  final Widget child;
  final String? status;

  @override
  Widget build(BuildContext context) {
    final badgeColor = status == 'done'    ? _K.profit
        : status == 'partial' ? _K.warning
        : _K.t4;
    final badgeIcon  = status == 'done'    ? Icons.check_rounded
        : status == 'partial' ? Icons.edit_rounded
        : Icons.radio_button_unchecked_rounded;

    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          decoration: BoxDecoration(
            gradient: _K.glass,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: status == 'done' ? _K.profit.withValues(alpha: 0.25) : _K.divider),
            boxShadow: _K.shadow,
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            InkWell(
              onTap: onToggle,
              borderRadius: expanded
                  ? const BorderRadius.vertical(top: Radius.circular(10))
                  : BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                child: Row(children: [
                  Container(
                    width: 32, height: 32,
                    decoration: BoxDecoration(
                      color: status == 'done' ? _K.profit.withValues(alpha: 0.1) : _K.primaryBg,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(icon, color: status == 'done' ? _K.profit : _K.primary, size: 17),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _K.t1))),
                  // Status badge
                  if (status != null) ...[
                    Container(
                      width: 22, height: 22,
                      decoration: BoxDecoration(
                        color: badgeColor.withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                        border: Border.all(color: badgeColor.withValues(alpha: 0.4)),
                      ),
                      child: Icon(badgeIcon, size: 12, color: badgeColor),
                    ),
                    const SizedBox(width: 8),
                  ],
                  AnimatedRotation(
                    turns: expanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: const Icon(Icons.keyboard_arrow_down_rounded, color: _K.t3, size: 22),
                  ),
                ]),
              ),
            ),
            AnimatedCrossFade(
              firstChild: const SizedBox.shrink(),
              secondChild: Column(children: [
                Divider(height: 1, color: _K.divider),
                Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 16), child: child),
              ]),
              crossFadeState: expanded ? CrossFadeState.showSecond : CrossFadeState.showFirst,
              duration: const Duration(milliseconds: 220),
              sizeCurve: Curves.easeInOut,
            ),
          ]),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Action card — embedded in scroll, replaces floating bottom bar
// ─────────────────────────────────────────────────────────────────────────────
class _ActionCard extends StatelessWidget {
  const _ActionCard({
    required this.score,
    required this.pendingItems,
    required this.readyToDeploy,
    required this.saving,
    required this.isEditing,
    required this.onSaveDraft,
    required this.onDeploy,
    this.subscriptionBlockReason,
  });
  final int score;
  final List<String> pendingItems;
  final bool readyToDeploy, saving, isEditing;
  final VoidCallback? onSaveDraft, onDeploy;
  final String? subscriptionBlockReason;

  @override
  Widget build(BuildContext context) {
    final blocked = subscriptionBlockReason != null;
    final pct = score / 100.0;
    final statusLabel = blocked
        ? 'Plan limit reached'
        : score >= 80 ? 'Ready to deploy'
        : score >= 40 ? 'In progress'
        : 'Just started';
    final statusColor = blocked
        ? _K.warning
        : score >= 80 ? _K.profit
        : score >= 40 ? _K.warning
        : _K.t3;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: _K.glass,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: blocked
              ? _K.warning.withValues(alpha: 0.5)
              : readyToDeploy ? _K.profit.withValues(alpha: 0.35) : _K.divider,
          width: (blocked || readyToDeploy) ? 1.5 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: blocked
                ? _K.warning.withValues(alpha: 0.08)
                : readyToDeploy
                    ? _K.profit.withValues(alpha: 0.10)
                    : const Color(0xFF1E3A8A).withValues(alpha: 0.06),
            blurRadius: 16, offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // ── Completion header ─────────────────────────────────────────────────
        Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              isEditing ? 'Update Strategy' : 'Strategy Completion',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _K.t1),
            ),
            const SizedBox(height: 2),
            Text(statusLabel, style: TextStyle(fontSize: 11, color: statusColor, fontWeight: FontWeight.w600)),
          ])),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: statusColor.withValues(alpha: 0.3)),
            ),
            child: Text('$score%', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: statusColor)),
          ),
        ]),
        const SizedBox(height: 12),

        // ── Progress bar ──────────────────────────────────────────────────────
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: pct,
            minHeight: 6,
            backgroundColor: _K.surfaceAlt,
            valueColor: AlwaysStoppedAnimation<Color>(
              score >= 80 ? _K.profit : score >= 40 ? _K.warning : _K.primary,
            ),
          ),
        ),

        // ── Pending checklist ─────────────────────────────────────────────────
        if (pendingItems.isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(
              color: _K.surfaceAlt,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: _K.divider),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  const Icon(Icons.checklist_rounded, size: 13, color: _K.t3),
                  const SizedBox(width: 6),
                  Text(
                    '${pendingItems.length} step${pendingItems.length == 1 ? '' : 's'} remaining',
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: _K.t2),
                  ),
                ]),
                const SizedBox(height: 8),
                ...pendingItems.map((item) => Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Container(
                      margin: const EdgeInsets.only(top: 4),
                      width: 6, height: 6,
                      decoration: BoxDecoration(
                        color: score >= 60 ? _K.warning : _K.primary,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(child: Text(
                      item,
                      style: const TextStyle(fontSize: 12, color: _K.t2, height: 1.4),
                    )),
                  ]),
                )),
              ],
            ),
          ),
        ],

        if (readyToDeploy && !blocked) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: _K.profit.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: _K.profit.withValues(alpha: 0.25)),
            ),
            child: Row(children: [
              const Icon(Icons.check_circle_outline_rounded, size: 14, color: _K.profit),
              const SizedBox(width: 8),
              const Expanded(child: Text(
                'All required fields are filled. You can deploy or save as draft.',
                style: TextStyle(fontSize: 11, color: _K.profit, height: 1.4),
              )),
            ]),
          ),
        ],

        const SizedBox(height: 16),

        // ── Buttons ───────────────────────────────────────────────────────────
        // Save Draft — disabled when plan limit is hit
        GestureDetector(
          onTap: blocked ? null : onSaveDraft,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 14),
            decoration: BoxDecoration(
              color: (saving || blocked) ? _K.surfaceAlt : _K.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: blocked ? _K.warning.withValues(alpha: 0.4) : _K.divider, width: 1.5),
            ),
            child: Center(child: saving
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: _K.t3))
                : Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(blocked ? Icons.lock_outline_rounded : Icons.save_outlined, size: 16, color: blocked ? _K.warning : _K.t2),
              const SizedBox(width: 8),
              Text(isEditing ? 'Update Draft' : 'Save as Draft',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: blocked ? _K.warning : _K.t2)),
            ]),
            ),
          ),
        ),
        const SizedBox(height: 10),

        // Deploy Now — primary, glows green when ready; locked when plan limit hit
        GestureDetector(
          onTap: (readyToDeploy && !blocked) ? onDeploy : null,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 14),
            decoration: BoxDecoration(
              gradient: (readyToDeploy && !blocked)
                  ? const LinearGradient(
                colors: [Color(0xFF16A34A), Color(0xFF15803D)],
                begin: Alignment.topLeft, end: Alignment.bottomRight,
              )
                  : LinearGradient(colors: [_K.t4, _K.t4]),
              borderRadius: BorderRadius.circular(10),
              boxShadow: (readyToDeploy && !blocked) ? [
                BoxShadow(color: _K.profit.withValues(alpha: 0.35), blurRadius: 16, offset: const Offset(0, 6)),
              ] : [],
            ),
            child: Center(child: saving
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : Row(mainAxisSize: MainAxisSize.min, children: [
              Text(blocked ? '🔒' : readyToDeploy ? '🚀' : '🔒', style: const TextStyle(fontSize: 16)),
              const SizedBox(width: 8),
              Text(
                blocked
                    ? 'Plan limit reached — upgrade to deploy'
                    : readyToDeploy ? 'Deploy Live' : 'Complete strategy to deploy',
                style: TextStyle(
                  fontSize: 14, fontWeight: FontWeight.w800,
                  color: (readyToDeploy && !blocked) ? Colors.white : _K.t3,
                ),
              ),
            ]),
            ),
          ),
        ),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Subscription limit banner — shown at the top of the create screen when the
// user has hit their strategy creation quota.
// ─────────────────────────────────────────────────────────────────────────────
class _SubscriptionLimitBanner extends StatelessWidget {
  const _SubscriptionLimitBanner({required this.reason});
  final String reason;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF7ED),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFBBF24).withValues(alpha: 0.6), width: 1.5),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Icon(Icons.lock_outline_rounded, size: 20, color: Color(0xFFA36308)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text(
              'Strategy limit reached',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Color(0xFFA36308)),
            ),
            const SizedBox(height: 3),
            Text(
              reason,
              style: const TextStyle(fontSize: 12, color: Color(0xFF92400E), height: 1.4),
            ),
          ]),
        ),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Strategy Type Selector widget (Options / Stocks cards)
// ─────────────────────────────────────────────────────────────────────────────
class _TypeSelector extends StatelessWidget {
  const _TypeSelector({required this.selected, required this.onChanged});
  final _StratType selected;
  final ValueChanged<_StratType> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Strategy Type', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _K.t1)),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(child: _TypeCard(
          type: _StratType.options,
          icon: '📊',
          title: 'Options',
          subtitle: 'F&O · Index · Multi-leg',
          selected: selected == _StratType.options,
          onTap: () => onChanged(_StratType.options),
        )),
        const SizedBox(width: 12),
        Expanded(child: _TypeCard(
          type: _StratType.stocks,
          icon: '🏢',
          title: 'Stocks',
          subtitle: 'Equity · Intraday · Delivery',
          selected: selected == _StratType.stocks,
          onTap: () => onChanged(_StratType.stocks),
        )),
      ]),
    ]);
  }
}

class _TypeCard extends StatelessWidget {
  const _TypeCard({required this.type, required this.icon, required this.title, required this.subtitle, required this.selected, required this.onTap});
  final _StratType type; final String icon, title, subtitle; final bool selected; final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: selected ? _K.primaryBg : _K.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: selected ? _K.primary : _K.divider, width: selected ? 2 : 1),
        boxShadow: selected ? null : _K.shadow,
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text(icon, style: const TextStyle(fontSize: 22)),
          const Spacer(),
          if (selected)
            Container(
              width: 18, height: 18,
              decoration: const BoxDecoration(shape: BoxShape.circle, color: _K.primary),
              child: const Icon(Icons.check_rounded, size: 12, color: Colors.white),
            ),
        ]),
        const SizedBox(height: 8),
        Text(title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: selected ? _K.primary : _K.t1)),
        const SizedBox(height: 3),
        Text(subtitle, style: const TextStyle(fontSize: 10, color: _K.t3)),
      ]),
    ),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Async stock search field — queries price server /search-instruments,
// falls back to Firestore instrument_tokens
// ─────────────────────────────────────────────────────────────────────────────
class _StockSearchField extends StatefulWidget {
  const _StockSearchField({
    required this.value,
    required this.displayName,
    required this.onSelected,
  });
  final String value;          // currently selected symbol (shown in field)
  final String displayName;    // currently selected company name
  final ValueChanged<_StockInstrument> onSelected;

  @override
  State<_StockSearchField> createState() => _StockSearchFieldState();
}

class _StockSearchFieldState extends State<_StockSearchField> {
  late TextEditingController _ctrl;
  bool   _open    = false;
  bool   _loading = false;
  List<_StockInstrument> _results = [];
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    // Show selected symbol in the field; empty means "type to search"
    _ctrl = TextEditingController(
      text: widget.value.isNotEmpty ? widget.value : '',
    );
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  void _onTextChanged(String q) {
    _debounce?.cancel();
    if (q.trim().isEmpty) {
      setState(() { _open = false; _results = []; _loading = false; });
      return;
    }
    setState(() { _loading = true; _open = true; _results = []; });
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      final res = await _searchStockInstruments(q);
      if (mounted) setState(() { _results = res; _loading = false; });
    });
  }

  void _select(_StockInstrument inst) {
    _ctrl.text = inst.symbol;
    widget.onSelected(inst);
    setState(() { _open = false; _results = []; });
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      // Input field
      Container(
        decoration: BoxDecoration(
          color: _K.surfaceAlt,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: _open ? _K.primary : _K.divider),
        ),
        child: Row(children: [
          Expanded(child: TextField(
            controller: _ctrl,
            onChanged: _onTextChanged,
            onTap: () {
              if (_ctrl.text.isNotEmpty) _onTextChanged(_ctrl.text);
            },
            textCapitalization: TextCapitalization.characters,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _K.t1),
            decoration: InputDecoration(
              hintText: widget.value.isEmpty
                  ? 'Search symbol or company name…'
                  : widget.value,
              hintStyle: const TextStyle(fontSize: 13, color: _K.t3),
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              border: InputBorder.none,
              enabledBorder: InputBorder.none, focusedBorder: InputBorder.none,
              disabledBorder: InputBorder.none, errorBorder: InputBorder.none,
              focusedErrorBorder: InputBorder.none, filled: false, isCollapsed: false,
            ),
          )),
          // Trailing: spinner or search icon
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: _loading
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: _K.primary))
                : const Icon(Icons.search_rounded, color: _K.t3, size: 18),
          ),
        ]),
      ),
      // Selected instrument chip (shown when a selection has been made)
      if (widget.value.isNotEmpty && !_open) ...[
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: _K.primaryBg,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: _K.primary.withValues(alpha: 0.25)),
          ),
          child: Row(children: [
            const Icon(Icons.check_circle_rounded, size: 14, color: _K.profit),
            const SizedBox(width: 8),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(widget.value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _K.t1)),
              if (widget.displayName.isNotEmpty)
                Text(widget.displayName, style: const TextStyle(fontSize: 11, color: _K.t3)),
            ])),
            GestureDetector(
              onTap: () {
                _ctrl.clear();
                widget.onSelected(const _StockInstrument(symbol: '', name: '', exchange: 'NSE'));
              },
              child: const Icon(Icons.close_rounded, size: 16, color: _K.t3),
            ),
          ]),
        ),
      ],
      // Results dropdown
      if (_open) ...[
        const SizedBox(height: 4),
        Container(
          constraints: const BoxConstraints(maxHeight: 240),
          decoration: BoxDecoration(
            color: _K.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: _K.divider),
            boxShadow: _K.shadow,
          ),
          child: _loading && _results.isEmpty
              ? const Padding(
            padding: EdgeInsets.all(16),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: _K.primary)),
              SizedBox(width: 10),
              Text('Searching…', style: TextStyle(fontSize: 12, color: _K.t3)),
            ]),
          )
              : _results.isEmpty
              ? const Padding(
            padding: EdgeInsets.all(16),
            child: Text('No instruments found', style: TextStyle(fontSize: 12, color: _K.t3)),
          )
              : ListView.separated(
            padding: const EdgeInsets.symmetric(vertical: 4),
            shrinkWrap: true,
            itemCount: _results.length,
            separatorBuilder: (_, __) => Divider(height: 1, color: _K.divider),
            itemBuilder: (_, i) {
              final inst = _results[i];
              return InkWell(
                onTap: () => _select(inst),
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  child: Row(children: [
                    Container(
                      width: 36, height: 36,
                      decoration: BoxDecoration(color: _K.primaryBg, borderRadius: BorderRadius.circular(8)),
                      child: Center(child: Text(
                        inst.symbol.length > 3 ? inst.symbol.substring(0, 3) : inst.symbol,
                        style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: _K.primary),
                      )),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(inst.symbol, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _K.t1)),
                      if (inst.name.isNotEmpty && inst.name != inst.symbol)
                        Text(inst.name, style: const TextStyle(fontSize: 11, color: _K.t3), maxLines: 1, overflow: TextOverflow.ellipsis),
                    ])),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(color: _K.surfaceAlt, borderRadius: BorderRadius.circular(6), border: Border.all(color: _K.divider)),
                      child: Text(inst.exchange, style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: _K.t2, letterSpacing: 0.3)),
                    ),
                  ]),
                ),
              );
            },
          ),
        ),
      ],
    ],
  );
}


// ─────────────────────────────────────────────────────────────────────────────
// Stock position sizing inputs
// ─────────────────────────────────────────────────────────────────────────────
class _StockPositionSizingInputs extends StatelessWidget {
  const _StockPositionSizingInputs({required this.mode, required this.sharesCtrl, required this.capitalCtrl, required this.pctCapCtrl, required this.symbol});
  final String mode, symbol;
  final TextEditingController sharesCtrl, capitalCtrl, pctCapCtrl;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14), decoration: _K.card(),
    child: mode == 'Fixed Shares'
        ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _StepperField(
        ctrl: sharesCtrl,
        label: 'Number of Shares',
        min: 1,
        max: 10000,
        presets: const [5, 10, 25, 50, 100],
        suffix: '',
      ),
      const SizedBox(height: 10),
      Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: _K.primaryBg, borderRadius: BorderRadius.circular(8)),
        child: Row(children: [
          const Icon(Icons.info_outline_rounded, size: 13, color: _K.primary),
          const SizedBox(width: 6),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: sharesCtrl,
            builder: (_, v, __) {
              final qty = int.tryParse(v.text) ?? 0;
              return Text('$qty shares of $symbol per trade', style: const TextStyle(fontSize: 11, color: _K.primary, fontWeight: FontWeight.w600));
            },
          ),
        ]),
      ),
    ])
        : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(flex: 2, child: _NumField(ctrl: pctCapCtrl, label: '% of Capital', hint: '5', suffix: '%')),
        const SizedBox(width: 12),
        Expanded(flex: 3, child: _NumField(ctrl: capitalCtrl, label: 'Total Capital', hint: '1,00,000', prefix: '₹')),
      ]),
      const SizedBox(height: 10),
      Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: _K.primaryBg, borderRadius: BorderRadius.circular(8)),
        child: Row(children: [
          const Icon(Icons.info_outline_rounded, size: 13, color: _K.primary),
          const SizedBox(width: 6),
          Expanded(child: Builder(builder: (_) {
            final pct = double.tryParse(pctCapCtrl.text) ?? 5.0;
            final cap = double.tryParse(capitalCtrl.text.replaceAll(',', '')) ?? 100000.0;
            return Text('Approx ₹${(cap * pct / 100).toStringAsFixed(0)} per trade', style: const TextStyle(fontSize: 11, color: _K.primary, fontWeight: FontWeight.w600));
          })),
        ]),
      ),
    ]),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Options position sizing inputs
// ─────────────────────────────────────────────────────────────────────────────
class _PositionSizingInputs extends StatelessWidget {
  const _PositionSizingInputs({required this.mode, required this.lotsCtrl, required this.capitalCtrl, required this.pctCapCtrl, required this.lotSize, required this.underlying});
  final String mode, underlying;
  final TextEditingController lotsCtrl, capitalCtrl, pctCapCtrl;
  final double lotSize;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14), decoration: _K.card(),
    child: mode == 'Fixed Lots'
        ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(flex: 3, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _StepperField(
            ctrl: lotsCtrl,
            label: 'Number of Lots',
            min: 1,
            max: 50,
            presets: const [1, 2, 5, 10],
            suffix: '',
          ),
        ])),
        const SizedBox(width: 12),
        Expanded(flex: 2, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Lot size', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: _K.t3)),
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
            decoration: BoxDecoration(color: _K.surfaceAlt, borderRadius: BorderRadius.circular(8), border: Border.all(color: _K.divider)),
            child: Text('${lotSize.toInt()} ($underlying)', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _K.t2)),
          ),
        ])),
      ]),
      const SizedBox(height: 10),
      Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: _K.primaryBg, borderRadius: BorderRadius.circular(8)),
        child: Row(children: [
          const Icon(Icons.info_outline_rounded, size: 13, color: _K.primary),
          const SizedBox(width: 6),
          Expanded(child: ValueListenableBuilder<TextEditingValue>(
            valueListenable: lotsCtrl,
            builder: (_, v, __) {
              final lots = int.tryParse(v.text) ?? 1;
              return Text('Total qty: ${lots * lotSize.toInt()} units of $underlying', style: const TextStyle(fontSize: 11, color: _K.primary, fontWeight: FontWeight.w600));
            },
          )),
        ]),
      ),
    ])
        : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(flex: 2, child: _NumField(ctrl: pctCapCtrl, label: '% of Capital', hint: '5', suffix: '%')),
        const SizedBox(width: 12),
        Expanded(flex: 3, child: _NumField(ctrl: capitalCtrl, label: 'Total Capital', hint: '1,00,000', prefix: '₹')),
      ]),
      const SizedBox(height: 10),
      Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: _K.primaryBg, borderRadius: BorderRadius.circular(8)),
        child: Row(children: [
          const Icon(Icons.info_outline_rounded, size: 13, color: _K.primary),
          const SizedBox(width: 6),
          Expanded(child: Builder(builder: (_) {
            final pct = double.tryParse(pctCapCtrl.text) ?? 5.0;
            final cap = double.tryParse(capitalCtrl.text.replaceAll(',', '')) ?? 100000.0;
            return Text('Approx allocated: ₹${(cap * pct / 100).toStringAsFixed(0)} per trade', style: const TextStyle(fontSize: 11, color: _K.primary, fontWeight: FontWeight.w600));
          })),
        ]),
      ),
    ]),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Payoff diagram painter
// ─────────────────────────────────────────────────────────────────────────────
class _PayoffPainter extends CustomPainter {
  const _PayoffPainter({required this.points, required this.minPnl, required this.range});
  final List<_PayoffPoint> points; final double minPnl, range;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;
    final path = Path(); final fPath = Path();
    final pts = points.asMap().entries.map((e) {
      final x = e.key / (points.length - 1) * size.width;
      final y = size.height - ((e.value.pnl - minPnl) / range * size.height);
      return Offset(x, y);
    }).toList();
    path.moveTo(pts.first.dx, pts.first.dy);
    fPath.moveTo(0, size.height); fPath.lineTo(pts.first.dx, pts.first.dy);
    for (int i = 1; i < pts.length; i++) {
      final prev = pts[i - 1]; final curr = pts[i];
      final cp1 = Offset((prev.dx + curr.dx) / 2, prev.dy); final cp2 = Offset((prev.dx + curr.dx) / 2, curr.dy);
      path.cubicTo(cp1.dx, cp1.dy, cp2.dx, cp2.dy, curr.dx, curr.dy);
      fPath.cubicTo(cp1.dx, cp1.dy, cp2.dx, cp2.dy, curr.dx, curr.dy);
    }
    fPath.lineTo(size.width, size.height); fPath.close();
    canvas.drawPath(fPath, Paint()..shader = const LinearGradient(colors: [Color(0x1A2563EB), Color(0x002563EB)], begin: Alignment.topCenter, end: Alignment.bottomCenter).createShader(Offset.zero & size));
    canvas.drawPath(path, Paint()..color = _K.primary..strokeWidth = 2.5..style = PaintingStyle.stroke..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round);
    final zeroY = size.height - ((0 - minPnl) / range * size.height);
    canvas.drawLine(Offset(0, zeroY), Offset(size.width, zeroY), Paint()..color = _K.t4..strokeWidth = 1..style = PaintingStyle.stroke);
    final tpProfit = TextPainter(text: const TextSpan(text: 'Profit', style: TextStyle(fontSize: 9, color: _K.profit, fontWeight: FontWeight.w700)), textDirection: TextDirection.ltr)..layout();
    tpProfit.paint(canvas, Offset(4, zeroY - 14));
    final tpLoss = TextPainter(text: const TextSpan(text: 'Loss', style: TextStyle(fontSize: 9, color: _K.loss, fontWeight: FontWeight.w700)), textDirection: TextDirection.ltr)..layout();
    tpLoss.paint(canvas, Offset(4, zeroY + 4));
  }

  @override bool shouldRepaint(covariant CustomPainter old) => true;
}

// ─────────────────────────────────────────────────────────────────────────────
// Payoff metric tile
// ─────────────────────────────────────────────────────────────────────────────
class _PayoffMetric extends StatelessWidget {
  const _PayoffMetric({required this.label, required this.value, required this.color});
  final String label, value; final Color color;
  @override
  Widget build(BuildContext context) => Expanded(
    child: Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(8), border: Border.all(color: color.withValues(alpha: 0.15))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: const TextStyle(fontSize: 10, color: _K.t3, fontWeight: FontWeight.w500)),
        const SizedBox(height: 4),
        Text(value, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: color)),
      ]),
    ),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Greek chip
// ─────────────────────────────────────────────────────────────────────────────
class _GreekChip extends StatelessWidget {
  const _GreekChip({required this.label, required this.value});
  final String label, value;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
    decoration: BoxDecoration(color: _K.surfaceAlt, borderRadius: BorderRadius.circular(6), border: Border.all(color: _K.divider)),
    child: RichText(text: TextSpan(children: [
      TextSpan(text: '$label ', style: const TextStyle(fontSize: 9, color: _K.t3, fontWeight: FontWeight.w500)),
      TextSpan(text: value,    style: const TextStyle(fontSize: 10, color: _K.t1, fontWeight: FontWeight.w700)),
    ])),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Margin Estimate widget (uTrade feature)
// Heuristic approx margin — real SPAN margin requires broker API.
// Buy legs consume premium; sell legs require margin (NRML/MIS).
// ─────────────────────────────────────────────────────────────────────────────
class _MarginEstimate extends StatelessWidget {
  const _MarginEstimate({
    required this.legs,
    required this.underlying,
    required this.lots,
    required this.lotSize,
    required this.spotPrice,
  });
  final List<_Leg> legs;
  final String underlying;
  final int lots;
  final double lotSize;
  final double spotPrice; // live price, falls back to static in caller

  @override
  Widget build(BuildContext context) {
    if (legs.isEmpty) return const SizedBox.shrink();

    final spot     = spotPrice;
    final premium  = spot * 0.02;                      // ATM premium estimate
    final sellLegs = legs.where((l) => l.side == 'Sell').toList();
    final buyLegs  = legs.where((l) => l.side == 'Buy').toList();

    // Sell legs need margin: ~12–15% of notional for intraday (MIS)
    // Buy legs need only premium outflow
    double sellMargin = 0;
    for (final l in sellLegs) {
      sellMargin += spot * lotSize * l.qty * lots * 0.12; // ~12% SPAN approx
    }
    double premiumPaid = 0;
    for (final l in buyLegs) {
      premiumPaid += premium * lotSize * l.qty * lots;
    }
    // Hedged strategies get ~40% margin discount on sell legs
    final isHedged = buyLegs.isNotEmpty && sellLegs.isNotEmpty;
    if (isHedged) sellMargin *= 0.60;

    final totalMargin = sellMargin + premiumPaid;
    final misMargin   = totalMargin * 0.40; // MIS intraday ~40% of NRML

    String _fmt(double v) {
      if (v >= 100000) return '₹${(v / 100000).toStringAsFixed(1)}L';
      if (v >= 1000)   return '₹${(v / 1000).toStringAsFixed(1)}K';
      return '₹${v.toStringAsFixed(0)}';
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [const Color(0xFF1E3A8A).withValues(alpha: 0.06), const Color(0xFF4F46E5).withValues(alpha: 0.04)],
          begin: Alignment.topLeft, end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _K.primary.withValues(alpha: 0.18)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 32, height: 32,
            decoration: BoxDecoration(color: _K.primaryBg, borderRadius: BorderRadius.circular(8)),
            child: const Icon(Icons.account_balance_wallet_rounded, color: _K.primary, size: 16),
          ),
          const SizedBox(width: 10),
          const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Approx Margin Required', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _K.t1)),
            Text('Heuristic estimate · confirm with broker', style: TextStyle(fontSize: 10, color: _K.t3)),
          ])),
          if (isHedged)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(color: _K.profitBg, borderRadius: BorderRadius.circular(6)),
              child: const Text('HEDGED\n−40%', textAlign: TextAlign.center, style: TextStyle(fontSize: 8, fontWeight: FontWeight.w800, color: _K.profit, height: 1.3)),
            ),
        ]),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: _MarginTile(label: 'NRML', sublabel: 'Overnight', value: _fmt(totalMargin), color: _K.primary)),
          const SizedBox(width: 10),
          Expanded(child: _MarginTile(label: 'MIS',  sublabel: 'Intraday',  value: _fmt(misMargin),   color: _K.warning)),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          const Icon(Icons.info_outline_rounded, size: 12, color: _K.t3),
          const SizedBox(width: 6),
          Expanded(child: Text(
            'Based on ${legs.length} leg${legs.length > 1 ? "s" : ""} · $lots lot${lots > 1 ? "s" : ""} · ${lotSize.toInt()} qty/lot. Actual SPAN margin may differ.',
            style: const TextStyle(fontSize: 10, color: _K.t3),
          )),
        ]),
      ]),
    );
  }
}

class _MarginTile extends StatelessWidget {
  const _MarginTile({required this.label, required this.sublabel, required this.value, required this.color});
  final String label, sublabel, value; final Color color;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: BoxDecoration(color: color.withValues(alpha: 0.07), borderRadius: BorderRadius.circular(8), border: Border.all(color: color.withValues(alpha: 0.2))),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Text(label, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: color, letterSpacing: 0.4)),
        const SizedBox(width: 4),
        Text(sublabel, style: const TextStyle(fontSize: 9, color: _K.t3)),
      ]),
      const SizedBox(height: 4),
      Text(value, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: color)),
    ]),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Condition empty-state widget
// ─────────────────────────────────────────────────────────────────────────────
class _CondEmptyState extends StatelessWidget {
  const _CondEmptyState({required this.condTab, required this.onAdd});
  final String condTab;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final isExit    = condTab == 'Exit';
    final isFilter  = condTab == 'Filters';
    final icon      = isExit ? Icons.logout_rounded : isFilter ? Icons.filter_list_rounded : Icons.add_chart_rounded;
    final title     = isExit
        ? 'No exit conditions set'
        : isFilter
        ? 'No filter conditions set'
        : 'No entry conditions set';
    final body = isExit
        ? 'The strategy will exit based on Stop-Loss / Target in Step 4.\nAdd a condition here for indicator-based exits (e.g. RSI > 70).'
        : isFilter
        ? 'Filters run before entry — useful for market regime checks (e.g. VIX < 20).'
        : 'Add at least one condition to define when the strategy should enter.';

    return Column(children: [
      Container(
        padding: const EdgeInsets.all(20),
        decoration: _K.card(),
        child: Column(children: [
          Container(
            width: 48, height: 48,
            decoration: BoxDecoration(color: _K.primaryBg, borderRadius: BorderRadius.circular(10)),
            child: Icon(icon, color: _K.primary, size: 22),
          ),
          const SizedBox(height: 12),
          Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _K.t1)),
          const SizedBox(height: 6),
          Text(body, style: const TextStyle(fontSize: 12, color: _K.t3, height: 1.5), textAlign: TextAlign.center),
          const SizedBox(height: 16),
          GestureDetector(
            onTap: onAdd,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              decoration: BoxDecoration(color: _K.primary, borderRadius: BorderRadius.circular(10)),
              child: const Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.add_circle_rounded, color: Colors.white, size: 16),
                SizedBox(width: 6),
                Text('Add Condition', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13)),
              ]),
            ),
          ),
        ]),
      ),
    ]);
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Condition row
// ─────────────────────────────────────────────────────────────────────────────

/// Returns the parameter labels for a given indicator.
List<String> _indParams(String ind) {
  switch (ind) {
    case 'EMA':
    case 'SMA':              return ['Period'];
    case 'RSI':              return ['Period'];
    case 'MACD':             return ['Fast', 'Slow', 'Signal'];
    case 'Bollinger Bands':  return ['Period', 'Std Dev'];
    case 'Stochastic':       return ['%K Period', '%D Period'];
    case 'ADX':              return ['Period'];
    case 'ATR':              return ['Period'];
    case 'CCI':              return ['Period'];
    case 'Supertrend':       return ['Period', 'Multiplier'];
    case 'VWAP':             return [];          // no configurable params
    case 'Volume':           return [];
    case 'IV / IV Rank':
    case 'OI':
    case 'PCR':
    case 'Option Premium':   return [];
    default:                 return ['Period'];
  }
}

class _CondRow extends StatefulWidget {
  const _CondRow({
    required this.index,
    required this.cond,
    required this.isOptions,
    required this.strategyTf,
    this.onDelete,
    this.onChanged,
  });
  final int index;
  final _Condition cond;
  final bool isOptions;
  final String strategyTf;
  final VoidCallback? onDelete;
  final ValueChanged<_Condition>? onChanged;

  @override
  State<_CondRow> createState() => _CondRowState();
}

class _CondRowState extends State<_CondRow> {
  bool _advExpanded = false; // candle/timeframe advanced section

  static const _indsOptions = [
    'EMA', 'SMA', 'RSI', 'MACD', 'Bollinger Bands', 'Stochastic',
    'ADX', 'ATR', 'Volume', 'VWAP', 'Option Premium', 'OI', 'PCR', 'IV / IV Rank',
  ];
  static const _indsStocks = [
    'EMA', 'SMA', 'RSI', 'MACD', 'Bollinger Bands', 'Stochastic',
    'ADX', 'ATR', 'Volume', 'VWAP', 'CCI', 'Supertrend',
  ];
  static const _priceFields  = ['Close', 'Open', 'High', 'Low', 'LTP', 'Volume'];
  static const _ops          = ['>', '<', '>=', '<=', '==', 'Crosses Above', 'Crosses Below'];
  static const _candleOptions = ['Current Candle', 'Previous Candle', '2 Candles Ago'];
  static const _tfOptions    = [
    'Same as strategy', '1min', '3min', '5min', '15min', '30min', '1hr', '1D',
  ];

  // ── RHS options depend on what the LHS indicator is ────────────────────────
  // Returns the list of INDICATOR options for the "vs Indicator" mode.
  // Empty list = numeric-only (no indicator comparison available).
  // 'Value' is gone — the numeric input is now the default, not a dropdown item.
  static List<String> _rhsOptionsFor(String lhsType, String indicator, String lhsPrice) {
    if (lhsType == 'Price') {
      // Price vs trend indicator or another price level
      return ['EMA', 'SMA', 'VWAP', 'WMA', 'Bollinger Bands'];
    }
    switch (indicator) {
    // Oscillators — numeric only, no indicator comparison makes sense
      case 'RSI':
      case 'Stochastic':
      case 'ADX':
      case 'CCI':
      case 'OI':
      case 'PCR':
      case 'IV / IV Rank':
      case 'Option Premium':
        return [];

    // MACD — compare to 0 (zero line) or signal line (handled via paramC)
      case 'MACD':
        return [];

    // Trend / MA indicators — can cross/compare against other MAs
      case 'EMA':
      case 'SMA':
      case 'WMA':
        return ['EMA', 'SMA', 'WMA', 'VWAP'];

      case 'VWAP':
        return ['EMA', 'SMA', 'VWAP'];

      case 'Volume':
        return ['EMA', 'Volume'];   // EMA of volume is a common filter

      case 'Bollinger Bands':
        return ['EMA', 'SMA'];      // compare band to an MA

      case 'ATR':
        return ['EMA', 'SMA'];      // smoothed ATR comparison

    // Signal-based — these have their own direction signal built-in
    // (rhsNone mode is more appropriate for these)
      case 'Supertrend':
        return [];

      default:
        return ['EMA', 'SMA', 'VWAP'];
    }
  }

  // ── Whether "signal only" (no RHS) makes sense for this indicator ──────────
  // When true, the UI shows a "Signal only" button option letting the user
  // opt out of any numeric/indicator comparison.
  static bool _supportsRhsNone(String lhsType, String indicator) {
    if (lhsType == 'Price') return false;
    switch (indicator) {
      case 'Supertrend':  // bullish/bearish signal direction
      case 'MACD':        // MACD > 0 (above zero) vs MACD < 0
      case 'ADX':         // strong trend present (ADX > threshold implied)
      case 'Volume':      // high volume bar (above average)
        return true;
      default:
        return false;
    }
  }

  // ── Context-aware value hint for the numeric RHS field ─────────────────────
  static String _valueHint(String lhsType, String indicator, String lhsPrice) {
    if (lhsType == 'Price') {
      return lhsPrice == 'Volume' ? 'e.g. 5000000' : 'e.g. 24500';
    }
    switch (indicator) {
      case 'RSI':              return '0 – 100 (e.g. 60)';
      case 'ADX':              return '0 – 100 (e.g. 25)';
      case 'CCI':              return 'e.g. 100 or -100';
      case 'Stochastic':       return '0 – 100 (e.g. 80)';
      case 'MACD':             return 'e.g. 0 (zero line)';
      case 'Bollinger Bands':  return 'e.g. 24500';
      case 'ATR':              return 'e.g. 100';
      case 'Volume':           return 'e.g. 5000000';
      case 'Option Premium':   return 'e.g. 100 (₹)';
      case 'OI':               return 'e.g. 1000000';
      case 'PCR':              return '0 – 2 (e.g. 1.2)';
      case 'IV / IV Rank':     return '0 – 100 (e.g. 50)';
      case 'Supertrend':       return 'e.g. 24500';
      case 'VWAP':             return 'e.g. 24500';
      default:                 return 'e.g. 50'; // EMA / SMA period value
    }
  }

  // ── Default period strings ──────────────────────────────────────────────────
  static String _defaultParam(String ind, int idx) {
    // Industry-standard defaults matching QuantMan / Streak / Sensibull
    // Index 0 = first param, 1 = second, 2 = third
    const defaults = <String, List<String>>{
      'EMA':             ['20', '50', ''],    // single period; '50' used when comparing EMA vs EMA
      'SMA':             ['20', '50', ''],
      'WMA':             ['20', '50', ''],
      'RSI':             ['14', '', ''],
      'MACD':            ['12', '26', '9'],   // Fast=12, Slow=26, Signal=9
      'Bollinger Bands': ['20', '2', ''],     // Period=20, Std Dev=2
      'Stochastic':      ['14', '3', ''],     // %K=14, %D=3
      'ADX':             ['14', '', ''],
      'ATR':             ['14', '', ''],
      'CCI':             ['20', '', ''],
      'Supertrend':      ['7',  '3', ''],     // Period=7, Multiplier=3
      'VWAP':            ['', '', ''],
      'Volume':          ['', '', ''],
      'OI':              ['', '', ''],
      'PCR':             ['', '', ''],
      'IV / IV Rank':    ['', '', ''],
      'Option Premium':  ['', '', ''],
    };
    final list = defaults[ind] ?? ['', '', ''];
    return idx < list.length ? list[idx] : '';
  }

  @override
  Widget build(BuildContext context) {
    final cond       = widget.cond;
    final index      = widget.index;
    final isOptions  = widget.isOptions;
    final strategyTf = widget.strategyTf;
    final onDelete   = widget.onDelete;
    final onChanged  = widget.onChanged;

    final inds = isOptions ? _indsOptions : _indsStocks;

    // Guard: if current LHS indicator is invalid for strategy type, reset it
    if (cond.lhsType == 'Indicator' && !inds.contains(cond.indicator)) {
      cond.indicator = inds.first; cond.paramA = ''; cond.paramB = ''; cond.paramC = '';
    }
    final safeInd = inds.contains(cond.indicator) ? cond.indicator : inds.first;
    final params  = cond.lhsType == 'Indicator' ? _indParams(safeInd) : <String>[];

    // Compute valid RHS indicator options for this LHS (empty = numeric only)
    final rhsOptions    = _rhsOptionsFor(cond.lhsType, safeInd, cond.lhsPrice);
    final canSignalOnly = _supportsRhsNone(cond.lhsType, safeInd);

    // If the stored RHS indicator is no longer valid, fall back to numeric mode
    if (cond.rhsIsInd && (rhsOptions.isEmpty || !rhsOptions.contains(cond.valueB))) {
      cond.rhsIsInd = false;
      cond.valueB   = '';
      cond.paramC2  = '';
    }
    // If rhsNone was stored but this indicator doesn't support it, clear it
    if (cond.rhsNone && !canSignalOnly) {
      cond.rhsNone = false;
    }

    final isCross     = cond.op == 'Crosses Above' || cond.op == 'Crosses Below';
    final valueHint   = _valueHint(cond.lhsType, safeInd, cond.lhsPrice);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: _K.card(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [

        // ── Header: badge + LHS type toggle + delete ─────────────────────────
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            Container(
              width: 24, height: 24,
              decoration: BoxDecoration(color: _K.primaryBg, borderRadius: BorderRadius.circular(6)),
              child: Center(child: Text('${index + 1}', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: _K.primary))),
            ),
            const SizedBox(width: 8),
            _LhsTypeToggle(
              value: cond.lhsType,
              onChanged: (v) { cond.lhsType = v; onChanged?.call(cond); },
            ),
            const Spacer(),
            GestureDetector(
              onTap: onDelete,
              child: Icon(Icons.delete_outline_rounded, size: 18, color: onDelete != null ? _K.t3 : _K.t4),
            ),
          ]),
        ),

        Divider(height: 1, color: _K.divider),

        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [

            // ── LHS ──────────────────────────────────────────────────────────
            if (cond.lhsType == 'Indicator') ...[
              _SectionLabel('Indicator'),
              const SizedBox(height: 4),
              _MiniDrop(value: safeInd, items: inds, onChanged: (v) {
                cond.indicator = v!;
                cond.paramA = _defaultParam(v, 0);
                cond.paramB = _defaultParam(v, 1);
                cond.paramC = _defaultParam(v, 2);
                // Reset RHS if it's no longer valid for the new indicator
                final newRhs = _rhsOptionsFor('Indicator', v, '');
                if (cond.rhsIsInd && !newRhs.contains(cond.valueB)) {
                  cond.rhsIsInd = false; cond.valueB = ''; cond.paramC2 = '';
                }
                // Reset rhsNone if new indicator doesn't support it
                if (cond.rhsNone && !_supportsRhsNone('Indicator', v)) {
                  cond.rhsNone = false;
                }
                onChanged?.call(cond);
              }),
              if (params.isNotEmpty) ...[
                const SizedBox(height: 8),
                // Unified single-boundary group: all params (e.g. Fast 20 | Slow 50)
                // live inside ONE bordered container instead of separate boxes.
                _ParamGroup(
                  labels: params,
                  hints: [for (var i = 0; i < params.length; i++) _defaultParam(safeInd, i)],
                  values: [
                    cond.paramA,
                    if (params.length >= 2) cond.paramB,
                    if (params.length >= 3) cond.paramC,
                  ],
                  onChanged: (i, v) {
                    if (i == 0) cond.paramA = v;
                    if (i == 1) cond.paramB = v;
                    if (i == 2) cond.paramC = v;
                    onChanged?.call(cond);
                  },
                ),
                const SizedBox(height: 6),
                // Quick-pick chips, aligned with the param cells above
                Row(children: [
                  for (var i = 0; i < params.length; i++) ...[
                    if (i > 0) const SizedBox(width: 12),
                    Expanded(child: _PeriodChips(
                      indicator: safeInd, paramIndex: i,
                      current: i == 0 ? cond.paramA : (i == 1 ? cond.paramB : cond.paramC),
                      onTap: (v) {
                        if (i == 0) cond.paramA = v;
                        if (i == 1) cond.paramB = v;
                        if (i == 2) cond.paramC = v;
                        onChanged?.call(cond);
                      },
                    )),
                  ],
                ]),
              ],
            ] else ...[
              _SectionLabel('Price Field'),
              const SizedBox(height: 4),
              _MiniDrop(
                value: _priceFields.contains(cond.lhsPrice) ? cond.lhsPrice : 'Close',
                items: _priceFields,
                onChanged: (v) { cond.lhsPrice = v!; onChanged?.call(cond); },
              ),
            ],

            const SizedBox(height: 10),

            // ── Advanced: Candle + Timeframe (collapsed by default) ───────────
            GestureDetector(
              onTap: () => setState(() => _advExpanded = !_advExpanded),
              child: Row(children: [
                const Icon(Icons.tune_rounded, size: 12, color: _K.t3),
                const SizedBox(width: 4),
                Text(
                  _advExpanded ? 'Hide Advanced' : 'Advanced (Candle & Timeframe)',
                  style: const TextStyle(fontSize: 11, color: _K.t3, fontWeight: FontWeight.w600),
                ),
                const SizedBox(width: 4),
                AnimatedRotation(
                  turns: _advExpanded ? 0.5 : 0,
                  duration: const Duration(milliseconds: 180),
                  child: const Icon(Icons.keyboard_arrow_down_rounded, size: 14, color: _K.t3),
                ),
                if (cond.timeframe.isNotEmpty || cond.candleSrc != 'Current Candle') ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(color: _K.warning.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(6)),
                    child: const Text('custom', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: _K.warning)),
                  ),
                ],
              ]),
            ),
            if (_advExpanded) ...[
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  _SectionLabel('Candle'),
                  const SizedBox(height: 4),
                  _MiniDrop(
                    value: _candleOptions.contains(cond.candleSrc) ? cond.candleSrc : 'Current Candle',
                    items: _candleOptions,
                    onChanged: (v) { cond.candleSrc = v!; onChanged?.call(cond); },
                  ),
                ])),
                const SizedBox(width: 8),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  _SectionLabel('Timeframe'),
                  const SizedBox(height: 4),
                  _MiniDrop(
                    value: cond.timeframe.isEmpty ? 'Same as strategy' : cond.timeframe,
                    items: _tfOptions,
                    onChanged: (v) {
                      cond.timeframe = (v == 'Same as strategy') ? '' : v!;
                      onChanged?.call(cond);
                    },
                  ),
                ])),
              ]),
              if (cond.timeframe.isNotEmpty) ...[
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(color: _K.primaryBg, borderRadius: BorderRadius.circular(8)),
                  child: Row(children: [
                    const Icon(Icons.schedule_rounded, size: 12, color: _K.primary),
                    const SizedBox(width: 6),
                    Expanded(child: Text(
                      'Timeframe saved as ${cond.timeframe}. '
                          'Note: the live engine currently evaluates all conditions on 1-min price updates. '
                          'Multi-timeframe OHLCV evaluation is coming in a future release.',
                      style: const TextStyle(fontSize: 10, color: _K.primary, height: 1.4),
                    )),
                  ]),
                ),
              ],
            ],

            const SizedBox(height: 10),

            // ── Operator ─────────────────────────────────────────────────────
            _SectionLabel('Condition'),
            const SizedBox(height: 4),
            _MiniDrop(value: cond.op, items: _ops, onChanged: (v) { cond.op = v!; onChanged?.call(cond); }),

            if (isCross) ...[
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: _K.warning.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: _K.warning.withValues(alpha: 0.3)),
                ),
                child: Row(children: [
                  Icon(Icons.info_outline_rounded, size: 12, color: _K.warning),
                  const SizedBox(width: 6),
                  const Expanded(child: Text(
                    'Crossover checks current vs previous candle. Supported in backtest & advanced live mode.',
                    style: TextStyle(fontSize: 10, color: _K.warning, height: 1.4),
                  )),
                ]),
              ),
            ],

            const SizedBox(height: 10),

            // ── RHS: Compare to ───────────────────────────────────────────────
            // Three modes:
            //   • Value    — numeric constant input (default)
            //   • Indicator — compare against another indicator
            //   • None     — signal-only (Supertrend bullish, MACD above zero, etc.)
            _SectionLabel('Compare to'),
            const SizedBox(height: 6),
            // Mode selector row — three compact pills
            Row(children: [
              _RhsModePill(
                label: '123 Value',
                active: !cond.rhsNone && !cond.rhsIsInd,
                onTap: () {
                  cond.rhsNone  = false;
                  cond.rhsIsInd = false;
                  cond.valueB   = '';
                  cond.paramC2  = '';
                  onChanged?.call(cond);
                },
              ),
              const SizedBox(width: 6),
              if (rhsOptions.isNotEmpty) ...[
                _RhsModePill(
                  label: '⇄ Indicator',
                  active: !cond.rhsNone && cond.rhsIsInd,
                  onTap: () {
                    cond.rhsNone  = false;
                    cond.rhsIsInd = true;
                    cond.valueB   = cond.valueB.isNotEmpty && rhsOptions.contains(cond.valueB)
                        ? cond.valueB : rhsOptions.first;
                    cond.paramC2  = _defaultParam(cond.valueB, 0);
                    onChanged?.call(cond);
                  },
                ),
                const SizedBox(width: 6),
              ],
              if (canSignalOnly)
                _RhsModePill(
                  label: '⚡ Signal',
                  active: cond.rhsNone,
                  onTap: () {
                    cond.rhsNone  = true;
                    cond.rhsIsInd = false;
                    cond.valueA   = '';
                    cond.valueB   = '';
                    cond.paramC2  = '';
                    onChanged?.call(cond);
                  },
                ),
            ]),
            const SizedBox(height: 8),

            // ── Mode content ──────────────────────────────────────────────────
            if (cond.rhsNone) ...[
              // Signal-only: show info about what the signal means
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: _K.primaryBg,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(children: [
                  const Icon(Icons.electric_bolt_rounded, size: 13, color: _K.primary),
                  const SizedBox(width: 6),
                  Expanded(child: Text(
                    _signalDescription(safeInd),
                    style: const TextStyle(fontSize: 11, color: _K.primary, height: 1.4),
                  )),
                ]),
              ),
            ] else if (!cond.rhsIsInd) ...[
              // Numeric value input — with quick-pick chips for known oscillators
              Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                SizedBox(width: 88, child: _MiniField(
                  label: 'Value', hint: valueHint, initial: cond.valueA,
                  onChanged: (v) { cond.valueA = v; onChanged?.call(cond); },
                )),
                const SizedBox(width: 8),
                Expanded(child: _ValueQuickPicks(indicator: safeInd, current: cond.valueA,
                    onTap: (v) { cond.valueA = v; onChanged?.call(cond); })),
              ]),
            ] else ...[
              // Indicator-vs-indicator: dropdown + period inside one unified group
              Container(
                decoration: BoxDecoration(
                  color: _K.surfaceAlt,
                  borderRadius: BorderRadius.circular(8),
                  // no border — the condition card already provides the outer boundary
                ),
                child: Row(children: [
                  Expanded(child: _MiniDrop(
                    bare: true,
                    value: rhsOptions.contains(cond.valueB) ? cond.valueB : rhsOptions.first,
                    items: rhsOptions,
                    onChanged: (v) {
                      cond.valueB  = v!;
                      cond.paramC2 = _defaultParam(v, 0);
                      onChanged?.call(cond);
                    },
                  )),
                  Container(width: 1, margin: const EdgeInsets.symmetric(vertical: 8), color: _K.divider),
                  Expanded(child: _ParamCell(
                    label: 'Period',
                    hint: _defaultParam(cond.valueB.isEmpty ? (rhsOptions.isNotEmpty ? rhsOptions.first : '') : cond.valueB, 0).isEmpty ? '20'
                        : _defaultParam(cond.valueB.isEmpty ? rhsOptions.first : cond.valueB, 0),
                    initial: cond.paramC2,
                    onChanged: (v) { cond.paramC2 = v; onChanged?.call(cond); },
                  )),
                ]),
              ),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(color: _K.primaryBg, borderRadius: BorderRadius.circular(8)),
                child: Row(children: [
                  const Icon(Icons.info_outline_rounded, size: 12, color: _K.primary),
                  const SizedBox(width: 6),
                  Expanded(child: Text(
                    'Comparing ${cond.lhsType == 'Price' ? cond.lhsPrice : cond.indicator} against '
                        '${cond.valueB}(${cond.paramC2.isEmpty ? _defaultParam(cond.valueB, 0) : cond.paramC2})',
                    style: const TextStyle(fontSize: 10, color: _K.primary, height: 1.4),
                  )),
                ]),
              ),
            ],
          ]),
        ),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// RHS mode pill — Value / Indicator / Signal selector
// ─────────────────────────────────────────────────────────────────────────────
class _RhsModePill extends StatelessWidget {
  const _RhsModePill({required this.label, required this.active, required this.onTap});
  final String label; final bool active; final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 130),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: active ? _K.primary : _K.surfaceAlt,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: active ? _K.primary : _K.divider),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: active ? Colors.white : _K.t2,
        ),
      ),
    ),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Signal description for rhsNone mode
// ─────────────────────────────────────────────────────────────────────────────
String _signalDescription(String indicator) {
  switch (indicator) {
    case 'Supertrend': return 'Condition fires when Supertrend is bullish (price above Supertrend line). No numeric threshold needed.';
    case 'MACD':       return 'Condition fires when MACD line is above zero (bullish momentum). Use > with Value 0 for the same effect.';
    case 'ADX':        return 'Condition fires when a strong trend is detected (ADX > 25 implied). No threshold needed.';
    case 'Volume':     return 'Condition fires when volume is above average. No specific threshold needed.';
    default:           return 'Signal fires based on the indicator\'s direction — no numeric comparison required.';
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Small helper: section label inside a condition card
// ─────────────────────────────────────────────────────────────────────────────
class _SectionLabel extends StatelessWidget {  const _SectionLabel(this.text);
final String text;
@override
Widget build(BuildContext context) =>
    Text(text, style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: _K.t3, letterSpacing: 0.4));
}

// ─────────────────────────────────────────────────────────────────────────────
// LHS type toggle: Indicator vs Price
// ─────────────────────────────────────────────────────────────────────────────
class _LhsTypeToggle extends StatelessWidget {
  const _LhsTypeToggle({required this.value, required this.onChanged});
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 26,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: _K.surfaceAlt,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: _K.divider),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        _ToggleSegment(label: '📈 Indicator', sel: value == 'Indicator', onTap: () => onChanged('Indicator')),
        const SizedBox(width: 2),
        _ToggleSegment(label: '💲 Price', sel: value == 'Price', onTap: () => onChanged('Price')),
      ]),
    );
  }
}

class _ToggleSegment extends StatelessWidget {
  const _ToggleSegment({required this.label, required this.sel, required this.onTap});
  final String label; final bool sel; final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: sel ? _K.primary : Colors.transparent,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(label, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: sel ? Colors.white : _K.t2)),
    ),
  );
}

// Unified param group: all indicator params (e.g. EMA Fast 20 | Slow 50)
// share ONE outer boundary with a thin vertical divider between cells.
class _ParamGroup extends StatelessWidget {
  const _ParamGroup({required this.labels, required this.hints, required this.values, required this.onChanged});
  final List<String> labels, hints, values;
  final void Function(int paramIndex, String value) onChanged;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: _K.surfaceAlt,
      borderRadius: BorderRadius.circular(8),
      // no border — the condition card already provides the outer boundary
    ),
    child: Row(children: [
      for (var i = 0; i < labels.length; i++) ...[
        if (i > 0) Container(width: 1, margin: const EdgeInsets.symmetric(vertical: 8), color: _K.divider),
        Expanded(child: _ParamCell(
          label: labels[i], hint: hints[i], initial: values[i],
          onChanged: (v) => onChanged(i, v),
        )),
      ],
    ]),
  );
}

class _ParamCell extends StatefulWidget {
  const _ParamCell({required this.label, required this.hint, required this.initial, required this.onChanged});
  final String label, hint, initial; final ValueChanged<String> onChanged;
  @override
  State<_ParamCell> createState() => _ParamCellState();
}

class _ParamCellState extends State<_ParamCell> {
  final TextEditingController _ctrl = TextEditingController(text: '');

  @override
  void initState() { super.initState(); _ctrl.text = widget.initial; }

  @override
  void didUpdateWidget(covariant _ParamCell old) {
    super.didUpdateWidget(old);
    // Sync external updates (period chips) into the visible text
    if (widget.initial != old.initial && _ctrl.text != widget.initial) {
      _ctrl.text = widget.initial;
    }
  }

  @override
  void dispose() { _ctrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text(widget.label, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: _K.t3)),
      const SizedBox(height: 2),
      TextField(
        controller: _ctrl, onChanged: widget.onChanged,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.]'))],
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _K.t1),
        decoration: InputDecoration(
          hintText: widget.hint, hintStyle: const TextStyle(fontSize: 12, color: _K.t4),
          isDense: true, contentPadding: EdgeInsets.zero, border: InputBorder.none,
          enabledBorder: InputBorder.none, focusedBorder: InputBorder.none,
          disabledBorder: InputBorder.none, errorBorder: InputBorder.none,
          focusedErrorBorder: InputBorder.none, filled: false, isCollapsed: false,
        ),
      ),
    ]),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Advanced options panel
// ─────────────────────────────────────────────────────────────────────────────
class _AdvPanel extends StatelessWidget {
  const _AdvPanel({required this.selected, required this.expanded, required this.onToggleExpand, required this.onToggleOpt});
  final Set<String> selected; final bool expanded;
  final VoidCallback onToggleExpand; final ValueChanged<String> onToggleOpt;

  static const _opts = [
    'Candle Pattern', 'Open Interest (OI)', 'Put Call Ratio (PCR)',
    'Greeks (Delta / Gamma / Theta)', 'IV / IV Rank', 'Option Chain Data Filter',
  ];

  @override
  Widget build(BuildContext context) => Container(
    decoration: _K.card(),
    child: Column(children: [
      InkWell(
        onTap: onToggleExpand, borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            const Icon(Icons.settings_suggest_rounded, color: _K.primary, size: 18),
            const SizedBox(width: 10),
            const Expanded(child: Text('Advanced Options (Optional)', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _K.t1))),
            Icon(expanded ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded, color: _K.t3),
          ]),
        ),
      ),
      if (expanded) ...[
        Divider(height: 1, color: _K.divider),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
          child: Column(children: _opts.map((o) {
            final sel = selected.contains(o);
            return InkWell(
              onTap: () => onToggleOpt(o),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(children: [
                  Container(
                    width: 20, height: 20,
                    decoration: BoxDecoration(color: sel ? _K.primary : Colors.transparent, borderRadius: BorderRadius.circular(5), border: Border.all(color: sel ? _K.primary : _K.t4, width: 1.5)),
                    child: sel ? const Icon(Icons.check_rounded, size: 13, color: Colors.white) : null,
                  ),
                  const SizedBox(width: 12),
                  Text(o, style: TextStyle(fontSize: 13, color: sel ? _K.t1 : _K.t2, fontWeight: sel ? FontWeight.w600 : FontWeight.w400)),
                ]),
              ),
            );
          }).toList()),
        ),
      ],
    ]),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Leg card
// ─────────────────────────────────────────────────────────────────────────────
class _LegCard extends StatelessWidget {
  const _LegCard({required this.index, required this.leg, required this.underlying, required this.setupExpiry, this.onDelete, this.onChanged});
  final int index; final _Leg leg; final String underlying, setupExpiry;
  final VoidCallback? onDelete; final ValueChanged<_Leg>? onChanged;
  static const _expiries = ['Current Week', 'Next Week', 'Monthly', 'Far Month'];

  @override
  Widget build(BuildContext context) {
    final isBuy   = leg.side == 'Buy';
    final greeks  = _Greeks.estimate(leg, underlying);
    const maxN    = 8;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14), decoration: _K.card(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text('Leg ${index+1}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _K.t1)),
          const SizedBox(width: 10),
          GestureDetector(
            onTap: () { leg.side = isBuy ? 'Sell' : 'Buy'; onChanged?.call(leg); },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: isBuy ? _K.profitBg : _K.lossBg, borderRadius: BorderRadius.circular(6)),
              child: Text(leg.side, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: isBuy ? _K.profit : _K.loss)),
            ),
          ),
          const Spacer(),
          _GreekChip(label: 'Δ', value: greeks.delta.toStringAsFixed(2)),
          const SizedBox(width: 4),
          _GreekChip(label: 'θ', value: greeks.theta.toStringAsFixed(1)),
          const SizedBox(width: 8),
          GestureDetector(onTap: onDelete, child: Icon(Icons.delete_outline_rounded, size: 18, color: onDelete != null ? _K.t3 : _K.t4)),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Option Type', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: _K.t3)),
            const SizedBox(height: 4),
            _MiniDrop(value: leg.optType, items: const ['Call', 'Put'], onChanged: (v) { leg.optType = v!; onChanged?.call(leg); }),
          ])),
          const SizedBox(width: 10),
          SizedBox(width: 110, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Quantity (lots)', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: _K.t3)),
            const SizedBox(height: 4),
            _QtyCtr(
              value: leg.qty,
              onDec: leg.qty > 1 ? () { leg.qty--; onChanged?.call(leg); } : null,
              onInc: () { leg.qty++; onChanged?.call(leg); },
            ),
          ])),
        ]),
        const SizedBox(height: 12),
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Text('Strike', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: _K.t3)),
            const Spacer(),
            _PillBtn(label: 'ATM+N', sel: leg.strikeMode == 'ATM+N', onTap: () { leg.strikeMode = 'ATM+N'; onChanged?.call(leg); }),
            const SizedBox(width: 6),
            _PillBtn(label: 'Delta', sel: leg.strikeMode == 'Delta',  onTap: () { leg.strikeMode = 'Delta'; onChanged?.call(leg); }),
          ]),
          const SizedBox(height: 8),
          if (leg.strikeMode == 'ATM+N') ...[
            Center(child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(color: _K.primaryBg, borderRadius: BorderRadius.circular(10)),
              child: Text(leg.strikeLabel, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _K.primary)),
            )),
            const SizedBox(height: 8),
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                activeTrackColor: _K.primary, thumbColor: _K.primary,
                inactiveTrackColor: _K.divider, overlayColor: _K.primary.withValues(alpha: 0.1),
                trackHeight: 3, thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
              ),
              child: Slider(
                value: leg.strikeN.toDouble(), min: -maxN.toDouble(), max: maxN.toDouble(), divisions: maxN * 2,
                onChanged: (v) { leg.strikeN = v.round(); onChanged?.call(leg); },
              ),
            ),
            const Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text('ITM', style: TextStyle(fontSize: 9, color: _K.t3)),
              Text('ATM', style: TextStyle(fontSize: 9, color: _K.primary, fontWeight: FontWeight.w700)),
              Text('OTM', style: TextStyle(fontSize: 9, color: _K.t3)),
            ]),
          ] else ...[
            Row(children: [
              const Text('Target Delta (0.05 – 0.50)', style: TextStyle(fontSize: 11, color: _K.t3)),
              const Spacer(),
              SizedBox(width: 80, child: _MiniField(
                hint: '0.30', initial: leg.delta.toStringAsFixed(2),
                onChanged: (v) { leg.delta = (double.tryParse(v) ?? 0.30).clamp(0.05, 0.50); onChanged?.call(leg); },
              )),
            ]),
            const SizedBox(height: 6),
            Text('Approx strike: ATM ${leg.delta >= 0.50 ? "" : "+ ~${(0.50 - leg.delta).toStringAsFixed(2)} delta away"}', style: const TextStyle(fontSize: 10, color: _K.t3)),
          ],
        ]),
        const SizedBox(height: 12),
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Text('Expiry', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: _K.t3)),
            const Spacer(),
            Row(children: [
              const Text('Follow setup', style: TextStyle(fontSize: 10, color: _K.t2)), const SizedBox(width: 6),
              GestureDetector(
                onTap: () { leg.useSetupExpiry = !leg.useSetupExpiry; if (leg.useSetupExpiry) leg.expiry = setupExpiry; onChanged?.call(leg); },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  width: 36, height: 20,
                  decoration: BoxDecoration(color: leg.useSetupExpiry ? _K.primary : _K.divider, borderRadius: BorderRadius.circular(8)),
                  child: Align(
                    alignment: leg.useSetupExpiry ? Alignment.centerRight : Alignment.centerLeft,
                    child: Container(width: 16, height: 16, margin: const EdgeInsets.symmetric(horizontal: 2), decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.white)),
                  ),
                ),
              ),
            ]),
          ]),
          const SizedBox(height: 6),
          if (leg.useSetupExpiry)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(color: _K.primaryBg, borderRadius: BorderRadius.circular(8)),
              child: Row(children: [
                const Icon(Icons.link_rounded, size: 14, color: _K.primary), const SizedBox(width: 6),
                Text(setupExpiry, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _K.primary)),
                const SizedBox(width: 4),
                const Text('(from setup)', style: TextStyle(fontSize: 10, color: _K.t3)),
              ]),
            )
          else
            _MiniDrop(value: leg.expiry, items: _expiries, onChanged: (v) { leg.expiry = v!; onChanged?.call(leg); }),
        ]),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Trigger type button — used in the entry trigger card
// ─────────────────────────────────────────────────────────────────────────────
class _TriggerTypeBtn extends StatelessWidget {
  const _TriggerTypeBtn({required this.label, required this.sel, required this.onTap});
  final String label; final bool sel; final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 130),
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        color: sel ? _K.primary : _K.surfaceAlt,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: sel ? _K.primary : _K.divider),
      ),
      child: Center(child: Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: sel ? Colors.white : _K.t2))),
    ),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Primitive widgets
// ─────────────────────────────────────────────────────────────────────────────

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(text, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _K.t1)),
  );
}

class _TxtInput extends StatelessWidget {
  const _TxtInput({required this.ctrl, required this.hint});
  final TextEditingController ctrl; final String hint;
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(color: _K.surfaceAlt, borderRadius: BorderRadius.circular(8), border: Border.all(color: _K.divider)),
    child: TextField(
      controller: ctrl,
      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _K.t1),
      decoration: InputDecoration(
        hintText: hint, hintStyle: const TextStyle(fontSize: 13, color: _K.t3),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        border: InputBorder.none,
        enabledBorder: InputBorder.none, focusedBorder: InputBorder.none,
        disabledBorder: InputBorder.none, errorBorder: InputBorder.none,
        focusedErrorBorder: InputBorder.none, filled: false, isCollapsed: false,
      ),
    ),
  );
}

class _Chips extends StatelessWidget {
  const _Chips({required this.options, required this.sel, required this.onTap});
  final List<String> options; final String sel; final ValueChanged<String> onTap;
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8, runSpacing: 8,
    children: options.map((o) {
      final s = o == sel;
      return GestureDetector(
        onTap: () => onTap(o),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 130),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
          decoration: BoxDecoration(
            color: s ? _K.primary : _K.surface, borderRadius: BorderRadius.circular(6),
            border: Border.all(color: s ? _K.primary : _K.divider, width: 1),

          ),
          child: Text(o, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: s ? Colors.white : _K.t2)),
        ),
      );
    }).toList(),
  );
}

class _Drop extends StatelessWidget {
  const _Drop({required this.value, required this.items, required this.onChanged});
  final String value; final List<String> items; final ValueChanged<String?> onChanged;
  @override
  Widget build(BuildContext context) {
    // Guard: if value isn't in items (e.g. Firestore stored a normalized token),
    // fall back to first item to avoid the DropdownButton assertion crash.
    final safe = items.contains(value) ? value : items.first;
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(color: _K.surfaceAlt, borderRadius: BorderRadius.circular(8), border: Border.all(color: _K.divider)),
      child: DropdownButtonHideUnderline(child: DropdownButton<String>(
        value: safe, isExpanded: true, isDense: true,
        icon: const Icon(Icons.keyboard_arrow_down_rounded, color: _K.t3, size: 18),
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _K.t1),
        onChanged: onChanged,
        items: items.map((e) => DropdownMenuItem(value: e, child: Text(e, maxLines: 1, overflow: TextOverflow.ellipsis))).toList(),
      )),
    );
  }
}

class _MiniDrop extends StatelessWidget {
  const _MiniDrop({required this.value, required this.items, required this.onChanged, this.bare = false});
  final String value; final List<String> items; final ValueChanged<String?> onChanged;
  final bool bare; // when true: borderless, for use inside a unified group
  @override
  Widget build(BuildContext context) {
    final safe = items.contains(value) ? value : items.first;
    return Container(
      height: 44,
      padding: EdgeInsets.symmetric(horizontal: bare ? 12 : 10),
      decoration: BoxDecoration(
        color: bare ? Colors.transparent : _K.surfaceAlt,
        borderRadius: bare ? BorderRadius.zero : BorderRadius.circular(8),
        border: bare ? null : Border.all(color: _K.divider),
      ),
      child: DropdownButtonHideUnderline(child: DropdownButton<String>(
        value: safe, isExpanded: true, isDense: true,
        icon: const Icon(Icons.keyboard_arrow_down_rounded, color: _K.t3, size: 15),
        style: TextStyle(fontSize: bare ? 13 : 12, fontWeight: FontWeight.w600, color: _K.t1),
        onChanged: onChanged,
        items: items.map((e) => DropdownMenuItem(value: e, child: Text(e, maxLines: 1, overflow: TextOverflow.ellipsis))).toList(),
      )),
    );
  }
}

class _MiniField extends StatefulWidget {
  const _MiniField({required this.hint, this.initial = '', required this.onChanged, this.label});
  final String hint, initial; final String? label; final ValueChanged<String> onChanged;
  @override
  State<_MiniField> createState() => _MiniFieldState();
}

class _MiniFieldState extends State<_MiniField> {
  final TextEditingController _ctrl = TextEditingController(text: '');
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _ctrl.text = widget.initial;
    _focus.addListener(() { if (mounted) setState(() {}); });
  }

  @override
  void didUpdateWidget(covariant _MiniField old) {
    super.didUpdateWidget(old);
    // Sync external updates (quick-pick chips) into the visible text
    if (widget.initial != old.initial && _ctrl.text != widget.initial) {
      _ctrl.text = widget.initial;
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final focused = _focus.hasFocus;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      if (widget.label != null) ...[
        Text(widget.label!, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: _K.t3)),
        const SizedBox(height: 4),
      ],
      AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        decoration: BoxDecoration(
          color: focused ? _K.primaryBg : _K.surfaceAlt,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: focused ? _K.primary : _K.divider),
        ),
        child: TextFormField(
          controller: _ctrl,
          focusNode: _focus,
          onChanged: widget.onChanged,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.]'))],
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _K.t1),
          decoration: InputDecoration(
            hintText: widget.hint, hintStyle: const TextStyle(fontSize: 12, color: _K.t4),
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            border: InputBorder.none,
            enabledBorder: InputBorder.none, focusedBorder: InputBorder.none,
            disabledBorder: InputBorder.none, errorBorder: InputBorder.none,
            focusedErrorBorder: InputBorder.none, filled: false, isCollapsed: false,
          ),
        ),
      ),
    ]);
  }
}

class _NumField extends StatelessWidget {
  const _NumField({required this.ctrl, required this.label, required this.hint, this.prefix, this.suffix});
  final TextEditingController ctrl; final String label, hint; final String? prefix, suffix;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: _K.t3)),
    const SizedBox(height: 4),
    Container(
      decoration: BoxDecoration(color: _K.surfaceAlt, borderRadius: BorderRadius.circular(8), border: Border.all(color: _K.divider)),
      child: TextField(
        controller: ctrl,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.]'))],
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _K.t1),
        decoration: InputDecoration(
          hintText: hint, hintStyle: const TextStyle(fontSize: 12, color: _K.t3),
          prefixText: prefix, suffixText: suffix,
          prefixStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _K.t3),
          suffixStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _K.t3),
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          border: InputBorder.none,
          enabledBorder: InputBorder.none, focusedBorder: InputBorder.none,
          disabledBorder: InputBorder.none, errorBorder: InputBorder.none,
          focusedErrorBorder: InputBorder.none, filled: false, isCollapsed: false,
        ),
      ),
    ),
  ]);
}

class _SegBar extends StatelessWidget {
  const _SegBar({required this.options, required this.sel, required this.onChanged});
  final List<String> options; final String sel; final ValueChanged<String> onChanged;
  @override
  Widget build(BuildContext context) => Container(
    height: 42, padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(color: _K.surfaceAlt, borderRadius: BorderRadius.circular(8), border: Border.all(color: _K.divider)),
    child: Row(children: options.map((o) {
      final s = o == sel;
      return Expanded(child: GestureDetector(
        onTap: () => onChanged(o),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 130),
          decoration: BoxDecoration(color: s ? _K.primary : Colors.transparent, borderRadius: BorderRadius.circular(8)),
          child: Center(child: Text(o, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: s ? Colors.white : _K.t2))),
        ),
      ));
    }).toList()),
  );
}

class _PillBtn extends StatelessWidget {
  const _PillBtn({required this.label, required this.sel, required this.onTap});
  final String label; final bool sel; final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(color: sel ? _K.primary : _K.surfaceAlt, borderRadius: BorderRadius.circular(10), border: Border.all(color: sel ? _K.primary : _K.divider)),
      child: Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: sel ? Colors.white : _K.t2)),
    ),
  );
}

class _QtyCtr extends StatelessWidget {
  const _QtyCtr({required this.value, this.onDec, required this.onInc});
  final int value; final VoidCallback? onDec, onInc;
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(color: _K.surfaceAlt, borderRadius: BorderRadius.circular(8), border: Border.all(color: _K.divider)),
    child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
      GestureDetector(onTap: onDec, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8), child: Icon(Icons.remove_rounded, size: 14, color: onDec != null ? _K.t1 : _K.t4))),
      Text('$value', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _K.t1)),
      GestureDetector(onTap: onInc, child: const Padding(padding: EdgeInsets.symmetric(horizontal: 8, vertical: 8), child: Icon(Icons.add_rounded, size: 14, color: _K.t1))),
    ]),
  );
}
class _RChip extends StatelessWidget {
  const _RChip({required this.label, required this.color});
  final String label; final Color color;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(color: color.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(10), border: Border.all(color: color.withValues(alpha: 0.2))),
    child: Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color)),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// _RiskModeField
// Dual-mode SL/Target field: % of entry  OR  flat ₹ amount.
// Two selector cards at the top, then the chip+custom input below.
// When in % mode, shows a live ₹ equivalent beneath the field.
// ─────────────────────────────────────────────────────────────────────────────
class _RiskModeField extends StatefulWidget {
  const _RiskModeField({
    required this.label,
    required this.ctrl,
    required this.mode,
    required this.onMode,
    required this.presetsPct,
    required this.presetsRs,
    this.equiv,
    this.equivLabel,
    this.isLoss = true,
  });
  final String label;
  final TextEditingController ctrl;
  final String mode;                   // '%' | '₹'
  final ValueChanged<String> onMode;
  final List<String> presetsPct;
  final List<String> presetsRs;
  final double? equiv;                 // live ₹ equivalent when mode == '%'
  final String? equivLabel;
  final bool isLoss;

  @override
  State<_RiskModeField> createState() => _RiskModeFieldState();
}

class _RiskModeFieldState extends State<_RiskModeField> {
  bool _showCustom = false;

  @override
  void initState() {
    super.initState();
    widget.ctrl.addListener(_rebuild);
    _showCustom = widget.ctrl.text.trim().isNotEmpty &&
        !_currentPresets().contains(widget.ctrl.text.trim());
  }

  @override
  void dispose() {
    widget.ctrl.removeListener(_rebuild);
    super.dispose();
  }

  void _rebuild() { if (mounted) setState(() {}); }

  List<String> _currentPresets() =>
      widget.mode == '%' ? widget.presetsPct : widget.presetsRs;

  String _activeSuffix() => widget.mode == '%' ? '%' : '₹';

  @override
  Widget build(BuildContext context) {
    final presets    = _currentPresets();
    final currentVal = widget.ctrl.text.trim();
    final isPreset   = presets.contains(currentVal);
    final color      = widget.isLoss ? _K.loss : _K.profit;

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      // Label and mode selectors remain grouped.
      Text(widget.label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _K.t1)),
      const SizedBox(height: 6),
      Row(children: [
        Expanded(child: _ModeCard(
          label:    '% of Entry',
          sublabel: 'e.g. SL at 50%',
          selected: widget.mode == '%',
          color:    color,
          onTap:    () { widget.onMode('%'); setState(() { _showCustom = false; }); },
        )),
        const SizedBox(width: 10),
        Expanded(child: _ModeCard(
          label:    '₹ Amount',
          sublabel: 'e.g. SL at ₹2,000',
          selected: widget.mode == '₹',
          color:    color,
          onTap:    () { widget.onMode('₹'); setState(() { _showCustom = false; }); },
        )),
      ]),
      const SizedBox(height: 10),

      // ── Preset chips ──────────────────────────────────────────────────────
      LayoutBuilder(builder: (context, constraints) {
        final picks = Wrap(spacing: 6, runSpacing: 6, children: [
          ...presets.map((p) {
            final sel = isPreset && currentVal == p && !_showCustom;
            return GestureDetector(
              onTap: () => setState(() { widget.ctrl.text = p; _showCustom = false; }),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                decoration: BoxDecoration(
                  color: sel ? color : _K.surfaceAlt,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: sel ? color : _K.divider),
                ),
                child: Text(
                  '${widget.mode == '₹' ? '₹' : ''}$p${widget.mode == '%' ? '%' : ''}',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: sel ? Colors.white : _K.t2),
                ),
              ),
            );
          }),
          // Custom chip
          GestureDetector(
            onTap: () => setState(() {
              _showCustom = true;
              if (isPreset) widget.ctrl.clear();
            }),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
              decoration: BoxDecoration(
                color: _showCustom ? color.withValues(alpha: 0.08) : _K.surfaceAlt,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: _showCustom ? color.withValues(alpha: 0.5) : _K.divider),
              ),
              child: Text('✏️ Custom', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _showCustom ? color : _K.t2)),
            ),
          ),
        ]);
        if (!_showCustom) return picks;
        final field = Container(
          decoration: BoxDecoration(color: _K.surfaceAlt, borderRadius: BorderRadius.circular(8), border: Border.all(color: _K.divider)),
          child: TextField(
            controller: widget.ctrl,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.]'))],
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _K.t1),
            decoration: InputDecoration(
              hintText: widget.mode == '%' ? 'e.g. 75' : 'e.g. 3500',
              hintStyle: const TextStyle(fontSize: 12, color: _K.t3),
              suffixText: _activeSuffix(),
              suffixStyle: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: color),
              contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              border: InputBorder.none,
              enabledBorder: InputBorder.none, focusedBorder: InputBorder.none,
              disabledBorder: InputBorder.none, errorBorder: InputBorder.none,
              focusedErrorBorder: InputBorder.none, filled: false, isCollapsed: false,
            ),
          ),
        );
        if (constraints.maxWidth >= 240) {
          return Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            SizedBox(width: 98, child: field), const SizedBox(width: 8),
            Expanded(child: picks),
          ]);
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          picks, const SizedBox(height: 6), field,
        ]);
      }),

      // ── Live ₹ equivalent ─────────────────────────────────────────────────
      if (widget.equiv != null && widget.equiv! > 0) ...[
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: color.withValues(alpha: 0.2)),
          ),
          child: Row(children: [
            Icon(Icons.info_outline_rounded, size: 12, color: color),
            const SizedBox(width: 6),
            Text(
              '${widget.equivLabel ?? ''}: ₹${widget.equiv!.toStringAsFixed(0)}',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color),
            ),
          ]),
        ),
      ],
    ]);
  }
}

class _ModeCard extends StatelessWidget {
  const _ModeCard({required this.label, required this.sublabel, required this.selected, required this.color, required this.onTap});
  final String label, sublabel; final bool selected; final Color color; final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: selected ? color.withValues(alpha: 0.08) : _K.surfaceAlt,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: selected ? color : _K.divider, width: selected ? 1.5 : 1),
      ),
      child: Row(children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          width: 16, height: 16,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: selected ? color : Colors.transparent,
            border: Border.all(color: selected ? color : _K.t4, width: 1.5),
          ),
          child: selected ? const Icon(Icons.check_rounded, size: 10, color: Colors.white) : null,
        ),
        const SizedBox(width: 8),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: selected ? color : _K.t1)),
          Text(sublabel, style: const TextStyle(fontSize: 10, color: _K.t3)),
        ])),
      ]),
    ),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// _SqOffCard — Square-off behaviour selector card (Partial / Complete)
// ─────────────────────────────────────────────────────────────────────────────
class _SqOffCard extends StatelessWidget {
  const _SqOffCard({required this.title, required this.subtitle, required this.icon, required this.selected, required this.onTap});
  final String title, subtitle; final IconData icon; final bool selected; final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: selected ? _K.primaryBg : _K.surfaceAlt,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: selected ? _K.primary : _K.divider, width: selected ? 1.5 : 1),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 30, height: 30,
            decoration: BoxDecoration(
              color: selected ? _K.primary : _K.surface,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: selected ? _K.primary : _K.divider),
            ),
            child: Icon(icon, size: 15, color: selected ? Colors.white : _K.t3),
          ),
          const Spacer(),
          AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            width: 16, height: 16,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: selected ? _K.primary : Colors.transparent,
              border: Border.all(color: selected ? _K.primary : _K.t4, width: 1.5),
            ),
            child: selected ? const Icon(Icons.check_rounded, size: 10, color: Colors.white) : null,
          ),
        ]),
        const SizedBox(height: 8),
        Text(title, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: selected ? _K.primary : _K.t1)),
        const SizedBox(height: 3),
        Text(subtitle, style: const TextStyle(fontSize: 10, color: _K.t3, height: 1.4)),
      ]),
    ),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// _InlinePayoff
// Always-visible mini payoff chart shown below legs on the Strategy Legs tab.
// Redraws automatically as legs change. Tapping "Full View" switches the tab.
// ─────────────────────────────────────────────────────────────────────────────
class _InlinePayoff extends StatelessWidget {
  const _InlinePayoff({
    required this.legs,
    required this.spotPrice,
    required this.lotSize,
    required this.onExpand,
  });
  final List<_Leg> legs;
  final double spotPrice, lotSize;
  final VoidCallback onExpand;

  @override
  Widget build(BuildContext context) {
    if (legs.isEmpty) return const SizedBox.shrink();

    final pts    = _computePayoff(legs: legs, spotPrice: spotPrice, lotSize: lotSize);
    final maxPnl = pts.map((p) => p.pnl).reduce(math.max);
    final minPnl = pts.map((p) => p.pnl).reduce(math.min);
    final range  = (maxPnl - minPnl).abs().clamp(1.0, double.infinity);

    final isProfit  = maxPnl.abs() >= minPnl.abs();
    final _ = isProfit; // used for future coloring

    return Container(
      decoration: BoxDecoration(
        color: _K.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _K.divider),
        boxShadow: _K.shadow,
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // Header row
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
          child: Row(children: [
            Container(
              width: 28, height: 28,
              decoration: BoxDecoration(color: _K.primaryBg, borderRadius: BorderRadius.circular(8)),
              child: const Icon(Icons.show_chart_rounded, size: 15, color: _K.primary),
            ),
            const SizedBox(width: 10),
            const Expanded(child: Text('Payoff at Expiry', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _K.t1))),
            GestureDetector(
              onTap: onExpand,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: _K.primaryBg, borderRadius: BorderRadius.circular(10)),
                child: const Row(mainAxisSize: MainAxisSize.min, children: [
                  Text('Full View', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: _K.primary)),
                  SizedBox(width: 3),
                  Icon(Icons.open_in_full_rounded, size: 10, color: _K.primary),
                ]),
              ),
            ),
          ]),
        ),

        // Max Profit / Max Loss chips
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
          child: Row(children: [
            _InlineMetChip(
              label: 'Max Profit',
              value: maxPnl >= 1e9 ? 'Unlimited' : '₹${_fmtPnl(maxPnl)}',
              color: _K.profit,
            ),
            const SizedBox(width: 8),
            _InlineMetChip(
              label: 'Max Loss',
              value: minPnl <= -1e9 ? 'Unlimited' : '₹${_fmtPnl(minPnl)}',
              color: _K.loss,
            ),
          ]),
        ),

        // Chart
        Padding(
          padding: const EdgeInsets.fromLTRB(0, 8, 0, 0),
          child: SizedBox(
            height: 110,
            child: CustomPaint(
              painter: _PayoffPainter(points: pts, minPnl: minPnl, range: range),
              child: const SizedBox.expand(),
            ),
          ),
        ),

        // Spot range label
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text('₹${_fmtPnl(pts.first.spot)}', style: const TextStyle(fontSize: 9, color: _K.t3)),
            Text('← Spot price range →', style: const TextStyle(fontSize: 9, color: _K.t3)),
            Text('₹${_fmtPnl(pts.last.spot)}', style: const TextStyle(fontSize: 9, color: _K.t3)),
          ]),
        ),
      ]),
    );
  }

  static String _fmtPnl(double v) {
    final a = v.abs();
    if (a >= 100000) return '${(v / 100000).toStringAsFixed(1)}L';
    if (a >= 1000)   return '${(v / 1000).toStringAsFixed(1)}K';
    return v.toStringAsFixed(0);
  }
}

class _InlineMetChip extends StatelessWidget {
  const _InlineMetChip({required this.label, required this.value, required this.color});
  final String label, value; final Color color;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: color.withValues(alpha: 0.2)),
    ),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      Text('$label: ', style: TextStyle(fontSize: 10, color: color.withValues(alpha: 0.7), fontWeight: FontWeight.w500)),
      Text(value, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: color)),
    ]),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// QuickChips + Custom field — preset values shown as chips; tapping "Custom"
// reveals the original TextEditingController-backed NumField so nothing is lost.
// ─────────────────────────────────────────────────────────────────────────────
class _QuickChipField extends StatefulWidget {
  const _QuickChipField({
    required this.ctrl,
    required this.label,
    required this.hint,
    required this.presets,
    this.prefix,
    this.suffix,
  });
  final TextEditingController ctrl;
  final String label, hint;
  final List<String> presets;
  final String? prefix, suffix;

  @override
  State<_QuickChipField> createState() => _QuickChipFieldState();
}

class _QuickChipFieldState extends State<_QuickChipField> {
  bool _showCustom = false;

  bool _isPreset(String v) => widget.presets.contains(v.trim());

  @override
  void initState() {
    super.initState();
    // If the stored value is not a preset, show the custom field immediately.
    widget.ctrl.addListener(_onCtrlChange);
    _showCustom = widget.ctrl.text.trim().isNotEmpty && !_isPreset(widget.ctrl.text);
  }

  void _onCtrlChange() {
    // If user cleared the custom field, allow chips to re-select
    if (mounted && widget.ctrl.text.trim().isEmpty && _showCustom) {
      setState(() => _showCustom = false);
    }
  }

  @override
  void dispose() {
    widget.ctrl.removeListener(_onCtrlChange);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final currentVal = widget.ctrl.text.trim();
    final activePreset = _isPreset(currentVal) ? currentVal : null;

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(widget.label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: _K.t3)),
      const SizedBox(height: 6),
      // Chip row
      LayoutBuilder(builder: (context, constraints) {
        final picks = Wrap(spacing: 6, runSpacing: 6, children: [
          ...widget.presets.map((p) {
            final sel = activePreset == p && !_showCustom;
            return GestureDetector(
              onTap: () {
                setState(() {
                  widget.ctrl.text = p;
                  _showCustom = false;
                });
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                decoration: BoxDecoration(
                  color: sel ? _K.primary : _K.surfaceAlt,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: sel ? _K.primary : _K.divider),
                ),
                child: Text(
                  '${widget.prefix ?? ''}$p${widget.suffix ?? ''}',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: sel ? Colors.white : _K.t2),
                ),
              ),
            );
          }),
          // Custom chip
          GestureDetector(
            onTap: () => setState(() {
              _showCustom = true;
              if (_isPreset(widget.ctrl.text)) widget.ctrl.clear();
            }),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
              decoration: BoxDecoration(
                color: _showCustom ? _K.primaryBg : _K.surfaceAlt,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: _showCustom ? _K.primary : _K.divider),
              ),
              child: Text(
                '✏️ Custom',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _showCustom ? _K.primary : _K.t2),
              ),
            ),
          ),
        ]);
        if (!_showCustom) return picks;
        final field = Container(
          decoration: BoxDecoration(color: _K.surfaceAlt, borderRadius: BorderRadius.circular(8), border: Border.all(color: _K.divider)),
          child: TextField(
            controller: widget.ctrl,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.]'))],
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _K.t1),
            decoration: InputDecoration(
              hintText: widget.hint,
              hintStyle: const TextStyle(fontSize: 12, color: _K.t3),
              prefixText: widget.prefix,
              suffixText: widget.suffix,
              prefixStyle: const TextStyle(fontSize: 13, color: _K.t3),
              suffixStyle: const TextStyle(fontSize: 13, color: _K.t3),
              contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              border: InputBorder.none,
              enabledBorder: InputBorder.none, focusedBorder: InputBorder.none,
              disabledBorder: InputBorder.none, errorBorder: InputBorder.none,
              focusedErrorBorder: InputBorder.none, filled: false, isCollapsed: false,
            ),
          ),
        );
        if (constraints.maxWidth >= 240) {
          return Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            SizedBox(width: 98, child: field), const SizedBox(width: 8),
            Expanded(child: picks),
          ]);
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          picks, const SizedBox(height: 6), field,
        ]);
      }),
    ]);
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Stepper widget — +/- counter with optional preset chips.
// Used for lots, shares quantity. Falls back to manual text if needed.
// ─────────────────────────────────────────────────────────────────────────────
class _StepperField extends StatefulWidget {
  const _StepperField({
    required this.ctrl,
    required this.label,
    required this.min,
    required this.max,
    this.presets = const [],
    this.suffix = '',
  });
  final TextEditingController ctrl;
  final String label, suffix;
  final int min, max;
  final List<int> presets;

  @override
  State<_StepperField> createState() => _StepperFieldState();
}

class _StepperFieldState extends State<_StepperField> {
  int get _val => int.tryParse(widget.ctrl.text) ?? widget.min;

  @override
  void initState() {
    super.initState();
    widget.ctrl.addListener(_rebuild);
  }

  @override
  void dispose() {
    widget.ctrl.removeListener(_rebuild);
    super.dispose();
  }

  void _rebuild() { if (mounted) setState(() {}); }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(widget.label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: _K.t3)),
      const SizedBox(height: 6),
      LayoutBuilder(builder: (context, constraints) {
        final picks = Wrap(spacing: 6, runSpacing: 6, children: widget.presets.map((p) {
          final sel = _val == p;
          return GestureDetector(
            onTap: () { widget.ctrl.text = '$p'; },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: sel ? _K.primary : _K.surfaceAlt,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: sel ? _K.primary : _K.divider),
              ),
              child: Text('$p${widget.suffix}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: sel ? Colors.white : _K.t2)),
            ),
          );
        }).toList());
        final counter = Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(color: _K.surfaceAlt, borderRadius: BorderRadius.circular(8), border: Border.all(color: _K.divider)),
          child: Row(children: [
            // Minus button
            _StepBtn(icon: Icons.remove_rounded, enabled: _val > widget.min, onTap: () {
              final v = (_val - 1).clamp(widget.min, widget.max);
              widget.ctrl.text = '$v';
            }),
            // Current value (editable inline)
            Expanded(child: TextField(
              controller: widget.ctrl,
              textAlign: TextAlign.center,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _K.t1),
              decoration: InputDecoration(
                isDense: true, contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                border: InputBorder.none,
                enabledBorder: InputBorder.none, focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none, errorBorder: InputBorder.none,
                focusedErrorBorder: InputBorder.none, filled: false, isCollapsed: false,
                hintText: '${widget.min}', hintStyle: const TextStyle(fontSize: 14, color: _K.t3),
              ),
            )),
            // Plus button
            _StepBtn(icon: Icons.add_rounded, enabled: _val < widget.max, onTap: () {
              final v = (_val + 1).clamp(widget.min, widget.max);
              widget.ctrl.text = '$v';
            }),
          ]),
        );
        if (widget.presets.isEmpty) return counter;
        if (constraints.maxWidth >= 260) {
          return Row(children: [SizedBox(width: 124, child: counter),
            const SizedBox(width: 8), Expanded(child: picks)]);
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          picks, const SizedBox(height: 6), counter,
        ]);
      }),
    ]);
  }
}

class _StepBtn extends StatelessWidget {
  const _StepBtn({required this.icon, required this.enabled, required this.onTap});
  final IconData icon; final bool enabled; final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: enabled ? onTap : null,
    child: Container(
      width: 36, height: 36,
      decoration: BoxDecoration(
        color: enabled ? _K.surface : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        border: enabled ? Border.all(color: _K.divider) : null,
      ),
      child: Icon(icon, size: 16, color: enabled ? _K.t1 : _K.t4),
    ),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Indicator-aware quick picks for the numeric RHS "Compare to" value field.
// Shows common threshold values for oscillators; empty for price/MA indicators.
// ─────────────────────────────────────────────────────────────────────────────
class _ValueQuickPicks extends StatelessWidget {
  const _ValueQuickPicks({
    required this.indicator,
    required this.current,
    required this.onTap,
  });
  final String indicator, current;
  final ValueChanged<String> onTap;

  static const _picks = <String, List<String>>{
    'RSI':           ['30', '40', '50', '60', '70'],
    'Stochastic':    ['20', '50', '80'],
    'ADX':           ['20', '25', '30'],
    'CCI':           ['-100', '0', '100'],
    'MACD':          ['-1', '0', '1'],
    'PCR':           ['0.7', '1.0', '1.2'],
    'IV / IV Rank':  ['20', '30', '50', '70'],
    'OI':            [],
    'Option Premium':['50', '100', '200'],
    'ATR':           [],
  };

  @override
  Widget build(BuildContext context) {
    final opts = _picks[indicator];
    if (opts == null || opts.isEmpty) return const SizedBox.shrink();
    return Wrap(spacing: 5, runSpacing: 5, children: opts.map((v) {
      final sel = current == v;
      return GestureDetector(
        onTap: () => onTap(v),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            color: sel ? _K.primary : _K.surfaceAlt,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: sel ? _K.primary : _K.divider),
          ),
          child: Text(v, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: sel ? Colors.white : _K.t2)),
        ),
      );
    }).toList());
  }
}
class _PeriodChips extends StatelessWidget {
  const _PeriodChips({
    required this.indicator,
    required this.paramIndex,
    required this.current,
    required this.onTap,
  });
  final String indicator;
  final int paramIndex;       // 0 = paramA, 1 = paramB, 2 = paramC
  final String current;
  final ValueChanged<String> onTap;

  static const _periods = <String, List<List<String>>>{
    'EMA':             [['9','20','50','200'], ['9','20','50','200'], []],
    'SMA':             [['9','20','50','200'], ['9','20','50','200'], []],
    'RSI':             [['7','14','21'],       [],                   []],
    'MACD':            [['9','12'],            ['21','26'],          ['9']],
    'Bollinger Bands': [['10','20','50'],      ['1.5','2','2.5'],    []],
    'Stochastic':      [['5','9','14'],        ['3','5'],            []],
    'ADX':             [['10','14','20'],      [],                   []],
    'ATR':             [['7','14','20'],       [],                   []],
    'CCI':             [['14','20','50'],      [],                   []],
    'Supertrend':      [['7','10','14'],       ['2','3','4'],        []],
  };

  @override
  Widget build(BuildContext context) {
    final indPeriods = _periods[indicator];
    if (indPeriods == null || paramIndex >= indPeriods.length) return const SizedBox.shrink();
    final opts = indPeriods[paramIndex];
    if (opts.isEmpty) return const SizedBox.shrink();

    return Wrap(spacing: 5, runSpacing: 5, children: opts.map((p) {
      final sel = current == p;
      return GestureDetector(
        onTap: () => onTap(p),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            color: sel ? _K.primary : _K.surfaceAlt,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: sel ? _K.primary : _K.divider),
          ),
          child: Text(p, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: sel ? Colors.white : _K.t2)),
        ),
      );
    }).toList());
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Inline backtest result summary — shown in Section 5 after the sheet closes.
// Uses the shared BtResult from backtest_sheet.dart.
// ─────────────────────────────────────────────────────────────────────────────
class _BtInlineResult extends StatelessWidget {
  const _BtInlineResult({required this.result});
  final BtResult result;

  @override
  Widget build(BuildContext context) {
    final r = result;
    final isProfit  = r.totalPnl >= 0;
    final pnlColor  = isProfit ? _K.profit : _K.loss;
    final winColor  = r.winRate >= 50 ? _K.profit : _K.warning;

    return Container(
      decoration: BoxDecoration(
        color: _K.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: pnlColor.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Hero P&L strip
          Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            decoration: BoxDecoration(
              color: pnlColor.withValues(alpha: 0.06),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(10)),
            ),
            child: Row(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${isProfit ? '+' : ''}₹${BtResult.fmt(r.totalPnl)}',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        color: pnlColor,
                        letterSpacing: -0.4,
                      ),
                    ),
                    Text(
                      'Net P&L  ·  ${r.range}',
                      style: const TextStyle(fontSize: 11, color: _K.t3),
                    ),
                  ],
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: pnlColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    isProfit ? '✓ Profitable' : '✗ Loss',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: pnlColor),
                  ),
                ),
              ],
            ),
          ),

          // Mini equity curve
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: SizedBox(
              height: 60,
              child: CustomPaint(
                painter: BtEquityCurvePainter(curve: r.equityCurve),
                child: const SizedBox.expand(),
              ),
            ),
          ),

          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Divider(height: 20, color: _K.divider),
          ),

          // 4 inline metrics
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            child: Row(
              children: [
                _InlineMet(label: 'Win Rate', value: '${r.winRate.toStringAsFixed(1)}%', color: winColor),
                _vDiv(),
                _InlineMet(label: 'Trades',   value: '${r.totalTrades}', color: _K.t2),
                _vDiv(),
                _InlineMet(label: 'Wins',     value: '${r.winTrades}',  color: _K.profit),
                _vDiv(),
                _InlineMet(label: 'Max DD',   value: '₹${BtResult.fmt(r.maxDrawdown)}', color: _K.loss),
              ],
            ),
          ),

          // Date range footer
          if (r.fromDate != null && r.toDate != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Row(
                children: [
                  const Icon(Icons.date_range_rounded, size: 11, color: _K.t3),
                  const SizedBox(width: 4),
                  Text(
                    '${r.fromDate!.substring(0, 10)} → ${r.toDate!.substring(0, 10)}',
                    style: const TextStyle(fontSize: 10, color: _K.t3),
                  ),
                  if (r.candleCount != null) ...[
                    const SizedBox(width: 6),
                    const Text('·', style: TextStyle(fontSize: 10, color: _K.t3)),
                    const SizedBox(width: 6),
                    Text('${r.candleCount} bars', style: const TextStyle(fontSize: 10, color: _K.t3)),
                  ],
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: _K.profitBg,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Text(
                      'LIVE DATA',
                      style: TextStyle(fontSize: 8, fontWeight: FontWeight.w800, color: _K.profit, letterSpacing: 0.5),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _InlineMet extends StatelessWidget {
  const _InlineMet({required this.label, required this.value, required this.color});
  final String label, value;
  final Color color;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(children: [
      Text(value, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: color)),
      const SizedBox(height: 2),
      Text(label, style: const TextStyle(fontSize: 9.5, color: _K.t3)),
    ]),
  );
}

Widget _vDiv() => Container(width: 1, height: 28, margin: const EdgeInsets.symmetric(horizontal: 6), color: _K.divider);

// ─────────────────────────────────────────────────────────────────────────────
// Templates sheet — Sensibull-inspired layout with:
//   • Bias filter tabs (Bullish / Bearish / Neutral / Volatile)
//   • Horizontally scrolling mini payoff card row at the top
//   • Full list below with thumbnails + description
// ─────────────────────────────────────────────────────────────────────────────

enum _Bias { all, bullish, bearish, neutral, volatile }

extension _BiasLabel on _Bias {
  String get label {
    switch (this) {
      case _Bias.all:      return 'All';
      case _Bias.bullish:  return '🟢 Bullish';
      case _Bias.bearish:  return '🔴 Bearish';
      case _Bias.neutral:  return '🔵 Neutral';
      case _Bias.volatile: return '🟣 Volatile';
    }
  }
  Color get color {
    switch (this) {
      case _Bias.all:      return _K.t2;
      case _Bias.bullish:  return _K.profit;
      case _Bias.bearish:  return _K.loss;
      case _Bias.neutral:  return _K.primary;
      case _Bias.volatile: return const Color(0xFF7C3AED);
    }
  }
}

_Bias _presetBias(_Preset p) {
  final legs = p.legs;
  final buyCalls  = legs.where((l) => l.side == 'Buy'  && l.optType == 'Call').length;
  final sellCalls = legs.where((l) => l.side == 'Sell' && l.optType == 'Call').length;
  final buyPuts   = legs.where((l) => l.side == 'Buy'  && l.optType == 'Put').length;
  final sellPuts  = legs.where((l) => l.side == 'Sell' && l.optType == 'Put').length;
  if (buyCalls > 0 && buyPuts > 0) return _Bias.volatile;
  if (sellCalls > 0 && sellPuts > 0) return _Bias.neutral;
  if (buyCalls > 0 && sellCalls > 0 && buyPuts == 0) return _Bias.bullish;
  if (buyPuts  > 0 && sellPuts  > 0 && buyCalls == 0) return _Bias.bearish;
  if (buyCalls > 0) return _Bias.bullish;
  if (buyPuts  > 0) return _Bias.bearish;
  if (sellCalls > 0 || sellPuts > 0) return _Bias.neutral;
  return _Bias.neutral;
}

class _TemplatesSheet extends StatefulWidget {
  const _TemplatesSheet({required this.presets, required this.onApply});
  final List<_Preset> presets;
  final ValueChanged<_Preset> onApply;

  @override
  State<_TemplatesSheet> createState() => _TemplatesSheetState();
}

class _TemplatesSheetState extends State<_TemplatesSheet> {
  _Bias _bias = _Bias.all;

  List<_Preset> get _filtered => _bias == _Bias.all
      ? widget.presets
      : widget.presets.where((p) => _presetBias(p) == _bias).toList();

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.82, maxChildSize: 0.95, minChildSize: 0.5,
      builder: (_, sc) => Container(
        decoration: const BoxDecoration(
          color: _K.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(children: [
          // ── Handle ───────────────────────────────────────────────────────
          const SizedBox(height: 8),
          Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: _K.divider, borderRadius: BorderRadius.circular(2)))),
          const SizedBox(height: 14),

          // ── Header ───────────────────────────────────────────────────────
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 2),
            child: Row(children: [
              Text('Strategy Templates', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _K.t1)),
            ]),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 2, 20, 12),
            child: Align(alignment: Alignment.centerLeft,
                child: Text('Tap a card to auto-fill the builder', style: TextStyle(fontSize: 12, color: _K.t3))),
          ),

          // ── Bias filter row ───────────────────────────────────────────────
          SizedBox(
            height: 34,
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              scrollDirection: Axis.horizontal,
              children: _Bias.values.map((b) {
                final sel = b == _bias;
                return GestureDetector(
                  onTap: () => setState(() => _bias = b),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 140),
                    margin: const EdgeInsets.only(right: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    decoration: BoxDecoration(
                      color: sel ? b.color : _K.surfaceAlt,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: sel ? b.color : _K.divider),
                    ),
                    child: Text(b.label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: sel ? Colors.white : _K.t2)),
                  ),
                );
              }).toList(),
            ),
          ),

          const SizedBox(height: 14),

          // ── Horizontal quick-pick card row ────────────────────────────────
          SizedBox(
            height: 118,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              scrollDirection: Axis.horizontal,
              itemCount: _filtered.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (_, i) {
                final p = _filtered[i];
                final thumbLegs = kPresetLegs[p.name] ??
                    p.legs.map((l) => PayoffLeg(side: l.side, optType: l.optType, strikeN: l.strikeN, qty: l.qty)).toList();
                final bias = _presetBias(p);
                return GestureDetector(
                  onTap: () => widget.onApply(p),
                  child: Container(
                    width: 130,
                    padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
                    decoration: BoxDecoration(
                      color: _K.surfaceAlt,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: _K.divider),
                    ),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      // Mini payoff curve
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: PayoffThumbnail(
                          legs:         thumbLegs,
                          spotPrice:    24500,
                          width:        114,
                          height:       60,
                          borderRadius: 0,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Row(children: [
                        Expanded(child: Text(p.name, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: _K.t1), maxLines: 1, overflow: TextOverflow.ellipsis)),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                          decoration: BoxDecoration(color: bias.color.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(4)),
                          child: Text('${p.legs.length}L', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: bias.color)),
                        ),
                      ]),
                    ]),
                  ),
                );
              },
            ),
          ),

          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text('All templates', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _K.t3)),
            ),
          ),

          // ── Full list ─────────────────────────────────────────────────────
          Expanded(child: ListView.separated(
            controller: sc,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
            itemCount: _filtered.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (_, i) {
              final p = _filtered[i];
              final thumbLegs = kPresetLegs[p.name] ??
                  p.legs.map((l) => PayoffLeg(side: l.side, optType: l.optType, strikeN: l.strikeN, qty: l.qty)).toList();
              final bias = _presetBias(p);
              return GestureDetector(
                onTap: () => widget.onApply(p),
                child: Container(
                  padding: const EdgeInsets.all(14), decoration: _K.card(),
                  child: Row(children: [
                    // Thumbnail
                    Container(
                      width: 104, height: 62,
                      decoration: BoxDecoration(
                        color: _K.surfaceAlt,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: _K.divider),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: PayoffThumbnail(
                          legs:         thumbLegs,
                          spotPrice:    24500,
                          width:        104,
                          height:       62,
                          borderRadius: 0,
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(p.name, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _K.t1)),
                      const SizedBox(height: 3),
                      Text(p.description, style: const TextStyle(fontSize: 11, color: _K.t3), maxLines: 2, overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 6),
                      Wrap(spacing: 6, children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(color: bias.color.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(8)),
                          child: Text(bias.label, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: bias.color)),
                        ),
                        _RChip(label: p.style, color: _K.primary),
                        _RChip(label: '${p.legs.length}L', color: _K.t2),
                      ]),
                    ])),
                    const Icon(Icons.arrow_forward_ios_rounded, size: 13, color: _K.t4),
                  ]),
                ),
              );
            },
          )),
        ]),
      ),
    );
  }
}
