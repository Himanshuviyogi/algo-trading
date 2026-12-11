import 'dart:ui' show FontFeature;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:shimmer/shimmer.dart';

import '../cubits/live_price_cubit.dart';
import '../services/live_price_service.dart';

const List<_StripSymbol> _kStripSymbols = [
  _StripSymbol('NIFTY', 'NIFTY 50'),
  _StripSymbol('BANKNIFTY', 'BANK NIFTY'),
  _StripSymbol('SENSEX', 'SENSEX'),
  _StripSymbol('RELIANCE', 'RELIANCE'),
  _StripSymbol('TCS', 'TCS'),
  _StripSymbol('HDFCBANK', 'HDFC BANK'),
  _StripSymbol('INFY', 'INFOSYS'),
  _StripSymbol('SBIN', 'SBI'),
  _StripSymbol('ICICIBANK', 'ICICI BANK'),
  _StripSymbol('GOLD', 'GOLD'),
  _StripSymbol('CRUDEOIL', 'CRUDE OIL'),
  _StripSymbol('USDINR', 'USD/INR'),
];

abstract final class _StripColors {
  static const ink = Color(0xFF14253C);
  static const muted = Color(0xFF64748B);
  static const profit = Color(0xFF059669);
  static const loss = Color(0xFFDC3545);
  static const border = Color(0xFFE2E8F0);
  static const background = Color(0xFFFFFFFF);
  static const navy = Color(0xFF10243E);
  static const teal = Color(0xFF0D9488);
}

class _StripSymbol {
  final String symbol;
  final String label;

  const _StripSymbol(this.symbol, this.label);
}

class AnimatedMarketStrip extends StatefulWidget {
  const AnimatedMarketStrip({super.key});

  @override
  State<AnimatedMarketStrip> createState() =>
      _AnimatedMarketStripState();
}

class _AnimatedMarketStripState
    extends State<AnimatedMarketStrip>
    with SingleTickerProviderStateMixin {

  late final ScrollController _scrollController;
  late final AnimationController _animController;

  final GlobalKey _cycleKey = GlobalKey();

  DateTime? _lastTick;
  bool _reduceMotion = false;
  bool _isTouching = false;

  static const double _pixelsPerSecond = 38.0;
  static const double _stripHeight = 32.0;

  @override
  void initState() {
    super.initState();

    _scrollController = ScrollController();

    _animController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    )..addListener(_onAnimTick);

    _animController.repeat();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      context.read<LivePriceCubit>().subscribe(
        _kStripSymbols.map((s) => s.symbol).toList(),
      );
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    _reduceMotion =
        MediaQuery.of(context).disableAnimations;

    _lastTick = null;

    if (_reduceMotion) {
      _animController.stop();
    } else if (!_animController.isAnimating) {
      _animController.repeat();
    }
  }

  void _onAnimTick() {
    final now = DateTime.now();

    final elapsed = _lastTick == null
        ? 0.0
        : now.difference(_lastTick!).inMicroseconds /
        1000000;

    _lastTick = now;

    if (_reduceMotion ||
        _isTouching ||
        !_scrollController.hasClients) {
      return;
    }

    final position = _scrollController.position;

    if (!position.hasContentDimensions ||
        position.maxScrollExtent <= 0) {
      return;
    }

    final cycleWidth =
        _cycleKey.currentContext?.size?.width ?? 0.0;

    if (cycleWidth <= 0 ||
        position.maxScrollExtent < cycleWidth) {
      return;
    }

    final nextOffset = (
        position.pixels +
            _pixelsPerSecond * elapsed.clamp(0.0, 0.05)
    ) % cycleWidth;

    _scrollController.jumpTo(
      nextOffset
          .clamp(0.0, position.maxScrollExtent)
          .toDouble(),
    );
  }

  @override
  void dispose() {
    _animController.removeListener(_onAnimTick);
    _animController.dispose();
    _scrollController.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<LivePriceCubit, LivePriceState>(
      buildWhen: (previous, current) {
        return _kStripSymbols.any(
              (symbol) =>
          previous.prices[symbol.symbol]?.ltp !=
              current.prices[symbol.symbol]?.ltp ||
              previous.prices[symbol.symbol]?.changePercent !=
                  current.prices[symbol.symbol]?.changePercent,
        );
      },
      builder: (context, state) {

        // Only show symbols that have received a price — skip those without data
        final visibleSymbols = _kStripSymbols
            .where((s) => state.prices[s.symbol] != null)
            .toList();

        // Fall back to all symbols (shimmer) only when nothing has loaded yet
        final stripSymbols =
            visibleSymbols.isNotEmpty ? visibleSymbols : _kStripSymbols;

        Widget buildCycle({Key? key}) {
          return Row(
            key: key,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final symbol in stripSymbols)
                SizedBox(
                  width: 212,
                  child: state.prices[symbol.symbol] == null
                      ? _StripPlaceholder(
                    label: symbol.label,
                    animate: !_reduceMotion,
                  )
                      : _StripItem(
                    label: symbol.label,
                    tick: state.prices[symbol.symbol]!,
                  ),
                ),
            ],
          );
        }

        return Container(
          height: _stripHeight,
          width: double.infinity,
          margin: const EdgeInsets.symmetric(vertical: 4),

          decoration: const BoxDecoration(
            color: _StripColors.background,
            border: Border(
              top: BorderSide(
                color: _StripColors.border,
                width: 0.6,
              ),
              bottom: BorderSide(
                color: _StripColors.teal,
                width: 1.4,
              ),
            ),
          ),

          child: Material(
            color: Colors.transparent,
            child: Row(
              children: [

                // Fixed market label
                InkWell(
                  onTap: () => context.push('/market'),
                  child: Container(
                    height: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                    ),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Color(0xFF10243E),
                          Color(0xFF1E3D57),
                        ],
                      ),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.show_chart_rounded,
                          size: 13,
                          color: Color(0xFF5EEAD4),
                        ),
                        SizedBox(width: 4),
                        Text(
                          'MARKET',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 9,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // Continuous horizontal ticker
                Expanded(
                  child: Listener(
                    onPointerDown: (_) {
                      _isTouching = true;
                    },
                    onPointerUp: (_) {
                      _isTouching = false;
                    },
                    onPointerCancel: (_) {
                      _isTouching = false;
                    },
                    child: ClipRect(
                      child: SingleChildScrollView(
                        controller: _scrollController,
                        scrollDirection: Axis.horizontal,
                        physics: const ClampingScrollPhysics(),
                        child: Row(
                          children: [
                            buildCycle(key: _cycleKey),
                            if (!_reduceMotion) ...[
                              buildCycle(),
                              buildCycle(),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

                // Market navigation
                InkWell(
                  onTap: () => context.push('/market'),
                  child: Container(
                    height: double.infinity,
                    width: 24,
                    decoration: const BoxDecoration(
                      color: Color(0xFFF8FAFC),
                      border: Border(
                        left: BorderSide(
                          color: _StripColors.border,
                        ),
                      ),
                    ),
                    child: const Icon(
                      Icons.chevron_right_rounded,
                      size: 16,
                      color: _StripColors.muted,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// ──────────────────────────────────────────
// SINGLE LINE MARKET TICKER ITEM
// ──────────────────────────────────────────

class _StripItem extends StatelessWidget {
  final String label;
  final PriceTick tick;

  const _StripItem({
    required this.label,
    required this.tick,
  });

  @override
  Widget build(BuildContext context) {

    final change = tick.changePercent;

    final color = change > 0
        ? _StripColors.profit
        : change < 0
        ? _StripColors.loss
        : _StripColors.muted;

    final sign = change > 0
        ? '+'
        : change < 0
        ? '-'
        : '';

    return Container(
      height: double.infinity,
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 10),

      decoration: const BoxDecoration(
        border: Border(
          right: BorderSide(
            color: _StripColors.border,
            width: 0.8,
          ),
        ),
      ),

      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [

            // Instrument name
            Text(
              label,
              style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                color: _StripColors.muted,
                letterSpacing: 0.25,
              ),
            ),

            const SizedBox(width: 8),

            // Current price
            Text(
              tick.ltp.toStringAsFixed(2),
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: _StripColors.ink,
                fontFeatures: [
                  FontFeature.tabularFigures(),
                ],
              ),
            ),

            const SizedBox(width: 6),

            // Price movement
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 4,
                vertical: 2,
              ),
              decoration: BoxDecoration(
                color: color.withOpacity(0.08),
                borderRadius: BorderRadius.circular(3),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    change > 0
                        ? Icons.arrow_drop_up_rounded
                        : change < 0
                        ? Icons.arrow_drop_down_rounded
                        : Icons.remove_rounded,
                    color: color,
                    size: 13,
                  ),

                  Text(
                    '$sign${change.abs().toStringAsFixed(2)}%',
                    style: TextStyle(
                      color: color,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ──────────────────────────────────────────
// COMPACT SINGLE LINE SHIMMER
// ──────────────────────────────────────────

class _StripPlaceholder extends StatelessWidget {
  final String label;
  final bool animate;

  const _StripPlaceholder({
    required this.label,
    required this.animate,
  });

  @override
  Widget build(BuildContext context) {

    final skeleton = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 52,
          height: 8,
          decoration: BoxDecoration(
            color: _StripColors.border,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 6),
        Container(
          width: 33,
          height: 8,
          decoration: BoxDecoration(
            color: _StripColors.border,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      ],
    );

    return Container(
      height: double.infinity,
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 10),

      decoration: const BoxDecoration(
        border: Border(
          right: BorderSide(
            color: _StripColors.border,
          ),
        ),
      ),

      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: const TextStyle(
                fontSize: 10,
                color: _StripColors.muted,
                fontWeight: FontWeight.w700,
              ),
            ),

            const SizedBox(width: 8),

            if (animate)
              Shimmer.fromColors(
                baseColor: const Color(0xFFDCE4ED),
                highlightColor: const Color(0xFFF8FAFC),
                child: skeleton,
              )
            else
              skeleton,
          ],
        ),
      ),
    );
  }
}
