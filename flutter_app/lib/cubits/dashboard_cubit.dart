import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../repositories/dashboard_repository.dart';

export '../repositories/dashboard_repository.dart'
    show AlgoStats, DashboardStrategy, DashboardTrade;

part 'dashboard_state.dart';

/// Manages all data needs for [HomeDashboardScreen].
///
/// Subscribes to four independent Firestore streams and merges their latest
/// snapshots into a single [DashboardState]:
///   1. `app_config/algo_stats`         → platform KPIs
///   2. `positions` (open, uid-scoped)  → open-position count
///   3. `notifications` (unread)        → unread badge count
///   4. `algo_signals` + user strategies → strategy overview cards
///   5. `orders` (filled)               → recent trades
///
/// Usage:
/// ```dart
/// BlocProvider(
///   create: (_) => DashboardCubit(
///     repository: context.read<DashboardRepository>(),
///     userId: uid,            // empty string when unauthenticated
///   )..load(),
/// )
/// ```
class DashboardCubit extends Cubit<DashboardState> {
  DashboardCubit({
    required DashboardRepository repository,
    required String userId,
  })  : _repository = repository,
        _userId = userId,
        super(const DashboardState.initial());

  final DashboardRepository _repository;
  final String _userId;

  StreamSubscription<AlgoStats>? _statsSub;
  StreamSubscription<int>? _positionsSub;
  StreamSubscription<int>? _notifSub;
  StreamSubscription<List<DashboardStrategy>>? _strategiesSub;
  StreamSubscription<List<DashboardTrade>>? _tradesSub;

  // ── load ───────────────────────────────────────────────────────────────────

  /// Starts all subscriptions. Safe to call multiple times — cancels existing
  /// subscriptions first so the state is always fresh.
  void load() {
    _cancelAll();
    emit(const DashboardState.initial());

    // 1. Platform algo stats — always visible (no auth required).
    _statsSub = _repository.watchAlgoStats().listen(
      (stats) {
        if (isClosed) return;
        emit(state.copyWith(stats: StatsReady(stats)));
      },
      onError: (_) {
        if (isClosed) return;
        emit(state.copyWith(stats: const StatsUnavailable()));
      },
    );

    // 2–5 require an authenticated userId.
    if (_userId.isEmpty) return;

    // 2. Open positions count.
    _positionsSub = _repository
        .watchOpenPositionCount(_userId)
        .listen(
          (count) {
            if (isClosed) return;
            emit(state.copyWith(openPositions: count));
          },
          onError: (_) {}, // non-critical — count stays at previous value
        );

    // 3. Unread notification count.
    _notifSub = _repository
        .watchUnreadNotificationCount(_userId)
        .listen(
          (count) {
            if (isClosed) return;
            emit(state.copyWith(unreadNotifications: count));
          },
          onError: (_) {},
        );

    // 4. Strategy overview.
    _strategiesSub = _repository
        .watchStrategies(_userId)
        .listen(
          (strategies) {
            if (isClosed) return;
            emit(state.copyWith(strategies: StrategiesReady(strategies)));
          },
          onError: (_) {
            if (isClosed) return;
            emit(state.copyWith(strategies: const StrategiesReady([])));
          },
        );

    // 5. Recent filled trades.
    _tradesSub = _repository.watchRecentTrades(_userId).listen(
          (trades) {
            if (isClosed) return;
            emit(state.copyWith(trades: TradesReady(trades)));
          },
          onError: (_) {
            if (isClosed) return;
            emit(state.copyWith(trades: const TradesReady([])));
          },
        );
  }

  // ── refresh ────────────────────────────────────────────────────────────────

  /// Re-subscribes all streams. Use for pull-to-refresh.
  void refresh() => load();

  // ── _cancelAll ─────────────────────────────────────────────────────────────

  void _cancelAll() {
    _statsSub?.cancel();
    _positionsSub?.cancel();
    _notifSub?.cancel();
    _strategiesSub?.cancel();
    _tradesSub?.cancel();
  }

  // ── close ──────────────────────────────────────────────────────────────────

  @override
  Future<void> close() {
    _cancelAll();
    return super.close();
  }
}
