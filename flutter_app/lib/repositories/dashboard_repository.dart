import 'package:cloud_firestore/cloud_firestore.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Models
// ─────────────────────────────────────────────────────────────────────────────

class AlgoStats {
  const AlgoStats({
    required this.deployedStrategies,
    required this.activeBots,
    required this.todayPnl,
    required this.overallPnl,
  });

  final int deployedStrategies;
  final int activeBots;
  final double todayPnl;
  final double overallPnl;

  static const empty = AlgoStats(
    deployedStrategies: 0,
    activeBots: 0,
    todayPnl: 0,
    overallPnl: 0,
  );

  factory AlgoStats.fromMap(Map<String, dynamic> data) => AlgoStats(
        deployedStrategies:
            (data['deployed_strategies'] as num?)?.toInt() ?? 0,
        activeBots: (data['active_bots'] as num?)?.toInt() ?? 0,
        todayPnl: (data['today_pnl'] as num?)?.toDouble() ?? 0,
        overallPnl: (data['overall_pnl'] as num?)?.toDouble() ?? 0,
      );
}

class DashboardStrategy {
  const DashboardStrategy({
    required this.id,
    required this.name,
    required this.instrument,
    required this.isActive,
    required this.isAdmin,
    required this.pnl,
  });

  final String id;
  final String name;
  final String instrument;
  final bool isActive;
  final bool isAdmin;
  final double pnl;
}

class DashboardTrade {
  const DashboardTrade({
    required this.id,
    required this.symbol,
    required this.action,
    required this.quantity,
    required this.price,
    required this.executedAt,
  });

  final String id;
  final String symbol;
  final String action;
  final int quantity;
  final double price;
  final DateTime? executedAt;
}

// ─────────────────────────────────────────────────────────────────────────────
// Abstract interface
// ─────────────────────────────────────────────────────────────────────────────

abstract class DashboardRepository {
  /// Live stream of platform-wide algo stats from `app_config/algo_stats`.
  Stream<AlgoStats> watchAlgoStats();

  /// Live stream of open-position count for [userId].
  Stream<int> watchOpenPositionCount(String userId);

  /// Live stream of unread notification count for [userId].
  Stream<int> watchUnreadNotificationCount(String userId);

  /// Live stream of the most recent admin + user strategies (up to [limit]).
  Stream<List<DashboardStrategy>> watchStrategies(
    String userId, {
    int adminLimit = 3,
    int userLimit = 2,
  });

  /// Live stream of the most recent filled orders for [userId].
  Stream<List<DashboardTrade>> watchRecentTrades(String userId, {int limit = 5});
}

// ─────────────────────────────────────────────────────────────────────────────
// Implementation
// ─────────────────────────────────────────────────────────────────────────────

class DashboardRepositoryImpl implements DashboardRepository {
  DashboardRepositoryImpl({required FirebaseFirestore firestore})
      : _db = firestore;

  final FirebaseFirestore _db;

  // ── watchAlgoStats ─────────────────────────────────────────────────────────

  @override
  Stream<AlgoStats> watchAlgoStats() {
    return _db
        .collection('app_config')
        .doc('algo_stats')
        .snapshots()
        .map((snap) =>
            snap.exists ? AlgoStats.fromMap(snap.data()!) : AlgoStats.empty);
  }

  // ── watchOpenPositionCount ─────────────────────────────────────────────────

  @override
  Stream<int> watchOpenPositionCount(String userId) {
    return _db
        .collection('positions')
        .where('user_id', isEqualTo: userId)
        .where('status', isEqualTo: 'open')
        .snapshots()
        .map((snap) => snap.docs.length);
  }

  // ── watchUnreadNotificationCount ───────────────────────────────────────────

  @override
  Stream<int> watchUnreadNotificationCount(String userId) {
    return _db
        .collection('notifications')
        .where('user_id', isEqualTo: userId)
        .where('is_read', isEqualTo: false)
        .snapshots()
        .map((snap) => snap.docs.length);
  }

  // ── watchStrategies ────────────────────────────────────────────────────────

  /// Merges two Firestore streams (admin signals + user strategies) using
  /// [StreamZip]-style combination so both are always in sync.
  ///
  /// Implemented as two independent snapshots whose latest values are cached
  /// and re-merged whenever either fires, keeping the stream combinators
  /// simple without an external package.
  @override
  Stream<List<DashboardStrategy>> watchStrategies(
    String userId, {
    int adminLimit = 3,
    int userLimit = 2,
  }) {
    final adminStream = _db
        .collection('algo_signals')
        .where('source', isEqualTo: 'admin')
        .where('is_published', isEqualTo: true)
        .where('status', isEqualTo: 'live')
        .orderBy('posted_at', descending: true)
        .limit(adminLimit)
        .snapshots()
        .map((snap) => snap.docs.map((d) {
              final data = d.data();
              final stock = data['stock'] as Map? ?? {};
              return DashboardStrategy(
                id: d.id,
                name: stock['name'] as String? ??
                    data['title'] as String? ??
                    'Admin Strategy',
                instrument: stock['symbol'] as String? ?? '—',
                isActive: data['status'] == 'live',
                isAdmin: true,
                pnl: (data['performance']?['gain_so_far'] as num?)
                        ?.toDouble() ??
                    0.0,
              );
            }).toList());

    final userStream = _db
        .collection('users')
        .doc(userId)
        .collection('strategies')
        .orderBy('created_at', descending: true)
        .limit(userLimit)
        .snapshots()
        .map((snap) => snap.docs.map((d) {
              final data = d.data();
              final stock = data['stock'] as Map? ?? {};
              return DashboardStrategy(
                id: d.id,
                name:
                    stock['name'] as String? ?? 'My Strategy',
                instrument: stock['symbol'] as String? ?? '—',
                isActive: data['status'] == 'live',
                isAdmin: false,
                pnl: 0.0,
              );
            }).toList());

    // Cache the latest snapshot from each stream and emit a merged list
    // whenever either fires.
    List<DashboardStrategy>? latestAdmin;
    List<DashboardStrategy>? latestUser;

    return Stream<List<DashboardStrategy>>.multi((controller) {
      void emit() {
        if (latestAdmin == null && latestUser == null) return;
        controller.add([
          ...?latestAdmin,
          ...?latestUser,
        ]);
      }

      final adminSub = adminStream.listen(
        (list) {
          latestAdmin = list;
          emit();
        },
        onError: (Object e) {
          latestAdmin = [];
          emit();
        },
      );

      final userSub = userStream.listen(
        (list) {
          latestUser = list;
          emit();
        },
        onError: (Object e) {
          latestUser = [];
          emit();
        },
      );

      controller.onCancel = () {
        adminSub.cancel();
        userSub.cancel();
      };
    });
  }

  // ── watchRecentTrades ──────────────────────────────────────────────────────

  @override
  Stream<List<DashboardTrade>> watchRecentTrades(
    String userId, {
    int limit = 5,
  }) {
    return _db
        .collection('orders')
        .where('user_id', isEqualTo: userId)
        .where('status', isEqualTo: 'complete')
        .orderBy('placed_at', descending: true)
        .limit(limit)
        .snapshots()
        .map((snap) => snap.docs.map((d) {
              final data = d.data();
              final ts = data['placed_at'];
              return DashboardTrade(
                id: d.id,
                symbol: data['symbol'] as String? ?? '—',
                action: data['action'] as String? ?? 'BUY',
                quantity: (data['quantity'] as num?)?.toInt() ?? 0,
                price: (data['price'] as num?)?.toDouble() ?? 0.0,
                executedAt: ts is Timestamp ? ts.toDate() : null,
              );
            }).toList());
  }
}
