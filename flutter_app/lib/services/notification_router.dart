import 'dart:convert';

/// Shared notification → route resolver.
///
/// One mapping is used everywhere a notification can be opened:
///  • push notification tap (cold start + background resume)
///  • in-app foreground banner tap
///  • notification history card tap
///  • local notification "View Trade" action
///
/// The ids needed for routing (signal_id, strategy_id, order_id, plan_id,
/// broker_id) are written into both the Firestore notification docs and the
/// FCM data payloads by the Cloud Functions.
class NotificationRoutes {
  NotificationRoutes._();

  /// Types whose tap should open the order book.
  static const _orderBookTypes = {
    'order_filled',
    'order_rejected',
    'order_cancelled',
  };

  /// Types whose tap should open the strategy that produced the event.
  static const _strategyTypes = {
    'order_placed',
    'paper_order_placed',
    'manual_entry_required',
    'target_hit',
    'stoploss_hit',
    'sl_hit',
    'position_closed',
    'mis_squareoff',
    'strategy_expired',
    'admin_strategy',
  };

  /// Types whose tap should open the plans screen.
  static const _planTypes = {
    'subscription_expiry',
    'plan_activated',
    'plan_rejected',
    'plan_expiring',
    'subscription_activated',
  };

  /// Returns the route to push for this notification, or null when the
  /// notification is informational only (morning summary, news, …).
  ///
  /// Every returned location is suffixed with a unique `_nk` nonce. Identical
  /// locations pushed twice (deferred push racing a card tap, rapid
  /// double-taps) otherwise create two navigator pages with the same page
  /// key, which trips NavigatorState's duplicate-page-key assertion.
  static String _u(String route) {
    final sep = route.contains('?') ? '&' : '?';
    return '$route${sep}_nk=${DateTime.now().microsecondsSinceEpoch}';
  }

  static String? routeFor({
    required String type,
    String? recommendationId,
    String? signalId,
    String? strategyId,
    String? orderId,
    String? planId,
    String? brokerId,
    String? uid,
  }) {
    final t = type.toLowerCase();

    // New trade call / signal update → signal detail screen.
    if (t == 'trade' || t == 'recommendation') {
      final id = signalId ?? recommendationId;
      if (id != null && id.isNotEmpty) return _u('/recommendation/$id');
      return null;
    }

    // Broker session expired → reconnect flow.
    if (t == 'broker_expired') {
      final b = brokerId;
      return _u((b != null && b.isNotEmpty)
          ? '/broker-setup?broker=$b'
          : '/broker-setup');
    }

    // Order lifecycle → order book.
    if (_orderBookTypes.contains(t)) return _u('/orders');

    // Strategy lifecycle → strategy detail (own strategy or admin strategy).
    if (_strategyTypes.contains(t)) {
      // Auto-executed signal orders persist strategy_id = the algo-signal doc
      // id, not a user strategy doc — those must open the signal detail, so a
      // present signal_id wins over the strategy link.
      if ((signalId ?? '').isNotEmpty) {
        return _u('/recommendation/$signalId');
      }
      if (strategyId != null && strategyId.isNotEmpty) {
        // Admin publishes land on the Admin section of the strategies page
        // (bottom-nav shell branch), not a stacked detail page — pushing a
        // nested /home/... location duplicates the shell page key. The shell
        // branch is reached with go(), which swaps the active branch.
        if (t == 'admin_strategy') {
          return _u('/home/strategies?tab=admin');
        }
        final u = uid;
        if (u == null || u.isEmpty) return _u('/positions');
        return _u('/strategy-detail-link?id=$strategyId&uid=$u&source=own');
      }
      // No usable id on the notification doc (pre-fix broadcast docs).
      return t == 'admin_strategy' ? _u('/home/strategies?tab=admin') : _u('/positions');
    }
    // Subscription / plan lifecycle → plans screen.
    if (_planTypes.contains(t)) return _u('/plans');
    if ((planId ?? '').isNotEmpty &&
        (signalId ?? '').isEmpty &&
        (strategyId ?? '').isEmpty) {
      return _u('/plans');
    }

    // Anything carrying a recommendation/signal id still deep links.
    final id = signalId ?? recommendationId;
    if (id != null && id.isNotEmpty) return _u('/recommendation/$id');

    // Informational (morning_summary, general alerts) — no action.
    return null;
  }

  /// Resolves a route from an FCM `data` payload map.
  static String? routeForData(Map<String, dynamic> data) => routeFor(
        type: _s(data['type']) ?? 'general',
        recommendationId: _s(data['recommendation_id']),
        signalId: _s(data['signal_id']),
        strategyId: _s(data['strategy_id']),
        orderId: _s(data['order_id']),
        planId: _s(data['plan_id']),
        brokerId: _s(data['brokerId']) ?? _s(data['broker_id']),
        uid: _s(data['uid']),
      );

  /// Resolves a route from a local-notification payload string. Payloads are
  /// either a bare recommendation id (legacy) or a JSON data map.
  static String? routeForPayload(String payload) {
    final trimmed = payload.trim();
    if (trimmed.startsWith('{')) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map<String, dynamic>) return routeForData(decoded);
      } catch (_) {}
      return null;
    }
    if (trimmed.isEmpty) return null;
    return _u('/recommendation/$trimmed');
  }

  /// Display label for a broker id, mirroring the backend label map.
  static String brokerLabel(String? brokerId) {
    if (brokerId == null || brokerId.isEmpty) return '';
    const names = {
      'angel_one': 'Angel One',
      'upstox': 'Upstox',
      'dhan': 'Dhan',
      'alice_blue': 'Alice Blue',
      'kotak_neo': 'Kotak Neo',
      'mstock': 'mStock',
      'shoonya': 'Shoonya',
      'zerodha': 'Zerodha',
      'fyers': 'Fyers',
      'groww': 'Groww',
      'paper': 'Paper',
    };
    return names[brokerId] ?? brokerId;
  }

  static String? _s(Object? v) {
    if (v == null) return null;
    final s = v.toString();
    return s.isEmpty ? null : s;
  }
}
