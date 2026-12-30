part of 'dashboard_cubit.dart';

// ── AlgoStats availability ─────────────────────────────────────────────────

sealed class StatsAvailability extends Equatable {
  const StatsAvailability();
}

class StatsLoading extends StatsAvailability {
  const StatsLoading();
  @override
  List<Object?> get props => [];
}

class StatsUnavailable extends StatsAvailability {
  const StatsUnavailable();
  @override
  List<Object?> get props => [];
}

class StatsReady extends StatsAvailability {
  const StatsReady(this.stats);
  final AlgoStats stats;
  @override
  List<Object?> get props => [stats];
}

// ── Strategies availability ────────────────────────────────────────────────

sealed class StrategiesAvailability extends Equatable {
  const StrategiesAvailability();
}

class StrategiesLoading extends StrategiesAvailability {
  const StrategiesLoading();
  @override
  List<Object?> get props => [];
}

class StrategiesReady extends StrategiesAvailability {
  const StrategiesReady(this.strategies);
  final List<DashboardStrategy> strategies;
  @override
  List<Object?> get props => [strategies];
}

// ── Recent trades availability ─────────────────────────────────────────────

sealed class TradesAvailability extends Equatable {
  const TradesAvailability();
}

class TradesLoading extends TradesAvailability {
  const TradesLoading();
  @override
  List<Object?> get props => [];
}

class TradesReady extends TradesAvailability {
  const TradesReady(this.trades);
  final List<DashboardTrade> trades;
  @override
  List<Object?> get props => [trades];
}

// ── Top-level dashboard state ──────────────────────────────────────────────

class DashboardState extends Equatable {
  const DashboardState({
    required this.stats,
    required this.openPositions,
    required this.unreadNotifications,
    required this.strategies,
    required this.trades,
  });

  const DashboardState.initial()
      : stats = const StatsLoading(),
        openPositions = 0,
        unreadNotifications = 0,
        strategies = const StrategiesLoading(),
        trades = const TradesLoading();

  final StatsAvailability stats;
  final int openPositions;
  final int unreadNotifications;
  final StrategiesAvailability strategies;
  final TradesAvailability trades;

  DashboardState copyWith({
    StatsAvailability? stats,
    int? openPositions,
    int? unreadNotifications,
    StrategiesAvailability? strategies,
    TradesAvailability? trades,
  }) =>
      DashboardState(
        stats: stats ?? this.stats,
        openPositions: openPositions ?? this.openPositions,
        unreadNotifications: unreadNotifications ?? this.unreadNotifications,
        strategies: strategies ?? this.strategies,
        trades: trades ?? this.trades,
      );

  @override
  List<Object?> get props => [
        stats,
        openPositions,
        unreadNotifications,
        strategies,
        trades,
      ];
}
