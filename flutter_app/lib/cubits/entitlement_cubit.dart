import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../models/models.dart';
import '../repositories/repositories.dart';

// ─────────────────────────────────────────────────────────────────────────────
// EntitlementCubit — resolves what the CURRENT user is allowed to do based on
// their active subscription plan (limits) and live usage counts:
//
//   • customStrategies   — docs in users/{uid}/strategies with source == 'user'
//   • live/paper deploys — strategies with status watching / in_position
//   • monthlyBacktests   — users/{uid}/usage/subscription  { period, backtests }
//
// The strategies collection is streamed so counts stay accurate as the user
// creates, deploys or cancels strategies; the usage doc is read fresh on every
// quota check and incremented transactionally after each successful backtest.
// ─────────────────────────────────────────────────────────────────────────────

class EntitlementState extends Equatable {
  const EntitlementState({
    this.planId,
    this.planName,
    this.limits = PlanLimits.free,
    this.flags = PlanFeatureFlags.none,
    this.strategyCount = 0,
    this.adminStrategyCount = 0,
    this.deployedCount = 0,
    this.backtestsUsed = 0,
    this.backtestPeriod = '',
  });

  final String? planId;
  final String? planName;
  final PlanLimits limits;
  final PlanFeatureFlags flags;

  final int strategyCount;        // custom (source=='user') strategies created
  final int adminStrategyCount;   // admin strategies the user has deployed/copied
  final int deployedCount;        // watching + in_position strategies (all sources)
  final int backtestsUsed;        // backtests run this calendar month
  final String backtestPeriod;    // 'YYYY-MM'

  bool get hasActivePlan => planId != null;

  // ── Quota checks ──────────────────────────────────────────────────────────

  /// Whether the user can create another custom strategy.
  String? get strategyLimitReason {
    if (strategyCount >= limits.customStrategies) {
      return 'Strategy limit reached (${limits.customStrategies} on your plan). '
          'Upgrade to create more.';
    }
    return null;
  }

  /// Whether the user can apply/copy another admin strategy.
  String? get adminStrategyLimitReason {
    if (adminStrategyCount >= limits.adminStrategies) {
      return 'Admin strategy limit reached (${limits.adminStrategies} on your plan). '
          'Upgrade to apply more admin strategies.';
    }
    return null;
  }

  /// Whether the user can deploy (live or paper).
  String? deployLimitReason({bool paper = false}) {
    final cap = paper ? limits.paperDeployments : limits.liveDeployments;
    if (deployedCount >= cap) {
      return 'Deployment limit reached ($cap on your plan). '
          'Cancel a running strategy or upgrade.';
    }
    return null;
  }

  String? get backtestLimitReason {
    if (backtestsUsed >= limits.monthlyBacktests) {
      return 'Monthly backtest limit reached (${limits.monthlyBacktests} on '
          'your plan). Resets next month or upgrade for more.';
    }
    return null;
  }

  /// Allowed backtest range labels given maxBacktestMonths.
  List<String> allowedRanges(List<String> all) {
    const monthsFor = {
      '1 Month': 1, '3 Months': 3, '6 Months': 6,
      '1 Year': 12, '2 Years': 24,
    };
    return all
        .where((r) => (monthsFor[r] ?? 99) <= limits.maxBacktestMonths)
        .toList();
  }

  EntitlementState copyWith({
    String? planId,
    String? planName,
    PlanLimits? limits,
    PlanFeatureFlags? flags,
    int? strategyCount,
    int? adminStrategyCount,
    int? deployedCount,
    int? backtestsUsed,
    String? backtestPeriod,
  }) =>
      EntitlementState(
        planId: planId,
        planName: planName,
        limits: limits ?? this.limits,
        flags: flags ?? this.flags,
        strategyCount: strategyCount ?? this.strategyCount,
        adminStrategyCount: adminStrategyCount ?? this.adminStrategyCount,
        deployedCount: deployedCount ?? this.deployedCount,
        backtestsUsed: backtestsUsed ?? this.backtestsUsed,
        backtestPeriod: backtestPeriod ?? this.backtestPeriod,
      );

  @override
  List<Object?> get props => [
        planId, planName, limits, flags,
        strategyCount, adminStrategyCount, deployedCount,
        backtestsUsed, backtestPeriod,
      ];
}

class EntitlementCubit extends Cubit<EntitlementState> {
  EntitlementCubit({
    required PlanRepository planRepository,
    required String userId,
  })  : _planRepository = planRepository,
        _userId = userId,
        super(const EntitlementState());

  final PlanRepository _planRepository;
  final String _userId;

  StreamSubscription? _subscriptions;
  StreamSubscription? _strategies;
  List<Subscription> _subs = [];

  FirebaseFirestore get _fs => FirebaseFirestore.instance;
  String get _currentPeriod {
    final n = DateTime.now();
    return '${n.year.toString().padLeft(4, '0')}-'
        '${n.month.toString().padLeft(2, '0')}';
  }

  DocumentReference get _usageDoc =>
      _fs.collection('users').doc(_userId).collection('usage').doc('subscription');

  void load() {
    if (_userId.isEmpty) return;
    // Active subscriptions → resolve the best plan's limits.
    _subscriptions = _fs
        .collection('subscriptions')
        .where('user_id', isEqualTo: _userId)
        .snapshots()
        .listen((snap) async {
      _subs = snap.docs
          .map(Subscription.fromFirestore)
          .where((s) => s.isEffectivelyActive)
          .toList()
        ..sort((a, b) => b.expiryDate.compareTo(a.expiryDate));

      if (_subs.isEmpty) {
        emit(state.copyWith(
          planId: null, planName: null,
          limits: PlanLimits.free, flags: PlanFeatureFlags.none,
        ));
        return;
      }
      try {
        final plans = await _planRepository.getPlans();
        final sub = _subs.first;
        final plan = plans.where((p) => p.id == sub.planId).firstOrNull;
        if (plan != null) {
          emit(state.copyWith(
            planId: plan.id,
            planName: plan.name,
            limits: plan.limits,
            flags: plan.featureFlags,
          ));
        } else {
          emit(state.copyWith(planId: sub.planId, planName: sub.planId));
        }
      } catch (_) {
        emit(state.copyWith(planId: _subs.first.planId));
      }
    });

    // Live strategy + deployment counts.
    _strategies = _fs
        .collection('users')
        .doc(_userId)
        .collection('strategies')
        .snapshots()
        .listen((snap) {
      var custom = 0;
      var adminCopied = 0;
      var deployed = 0;
      for (final doc in snap.docs) {
        final d = doc.data();
        final source = d['source'] as String? ?? 'user';
        if (source == 'user') custom++;
        if (source == 'admin') adminCopied++;
        final st = d['status'] as String? ?? '';
        if (st == 'watching' || st == 'in_position') deployed++;
      }
      emit(state.copyWith(
        strategyCount: custom,
        adminStrategyCount: adminCopied,
        deployedCount: deployed,
      ));
    });
  }

  /// Fresh quota read right before running a backtest.
  /// Returns the number of backtests remaining this month.
  Future<int> remainingBacktests() async {
    if (_userId.isEmpty) return 0;
    final period = _currentPeriod;
    try {
      final snap = await _usageDoc.get();
      final data = snap.data() as Map<String, dynamic>?;
      final docPeriod = data?['period'] as String? ?? '';
      final used = docPeriod == period
          ? (data?['backtests'] as num?)?.toInt() ?? 0
          : 0;
      emit(state.copyWith(
        backtestsUsed: used,
        backtestPeriod: period,
      ));
      return state.limits.monthlyBacktests - used;
    } catch (_) {
      return state.limits.monthlyBacktests;
    }
  }

  /// Increment the monthly backtest counter after a successful run.
  Future<void> recordBacktest() async {
    if (_userId.isEmpty) return;
    final period = _currentPeriod;
    var newCount = state.backtestsUsed + 1;
    await _fs.runTransaction((tx) async {
      final snap = await tx.get(_usageDoc);
      final data = snap.data() as Map<String, dynamic>?;
      final docPeriod = data?['period'] as String? ?? '';
      final used = docPeriod == period
          ? (data?['backtests'] as num?)?.toInt() ?? 0
          : 0;
      newCount = used + 1;
      tx.set(_usageDoc, {
        'period': period,
        'backtests': newCount,
        'updated_at': FieldValue.serverTimestamp(),
      });
    });
    emit(state.copyWith(
      backtestsUsed: newCount,
      backtestPeriod: period,
    ));
  }

  @override
  Future<void> close() {
    _subscriptions?.cancel();
    _strategies?.cancel();
    return super.close();
  }
}
