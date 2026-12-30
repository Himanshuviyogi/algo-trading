import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:shimmer/shimmer.dart';

import '../blocs/auth_bloc.dart';
import '../cubits/cubits.dart';
import '../services/notification_router.dart';

/// Notification history with:
///  • tappable cards — every trade/order/plan/broker notification deep links
///    to its detail screen via [NotificationRoutes]
///  • broker attribution — trade/order cards show which broker executed
///  • per-user read state — broadcast docs use a `read_by` uid array so one
///    subscriber marking read never flips the doc for everyone
///  • scroll pagination — cursor (startAfter) based loading on scroll
class NotificationHistoryScreen extends StatefulWidget {
  const NotificationHistoryScreen({super.key});

  @override
  State<NotificationHistoryScreen> createState() =>
      _NotificationHistoryScreenState();
}

class _NotificationHistoryScreenState extends State<NotificationHistoryScreen> {
  final _firestore = FirebaseFirestore.instance;
  final _scroll = ScrollController();

  static const _personalPageSize = 40;
  static const _broadcastPageSizePerPlan = 20;

  List<_NotifItem> _items = [];
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  String? _uid;

  /// Oldest `sent_at` currently loaded — the pagination cursor.
  Timestamp? _cursor;
  bool _personalDone = false;
  bool _broadcastDone = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _load();
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_loading || _loadingMore || _error != null) return;
    if (_personalDone && _broadcastDone) return;
    if (_scroll.position.pixels >=
        _scroll.position.maxScrollExtent - 240) {
      _loadMore();
    }
  }

  // ── Mark helpers ──────────────────────────────────────────────────────────

  /// Marks a single notification read — optimistic UI + Firestore write.
  /// Personal docs flip `is_read`; broadcast docs add the uid to `read_by`.
  Future<void> _markOneRead(int index) async {
    final item = _items[index];
    if (_isUnread(item)) {
      setState(() {
        _items = List.of(_items)..[index] = item.copyWithRead(true);
      });
    }
    try {
      final ref = _firestore.collection('notifications').doc(item.id);
      if (item.isPersonal) {
        await ref.update({'is_read': true});
      } else {
        await ref.update({
          'read_by': FieldValue.arrayUnion([_uid]),
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _items = List.of(_items)..[index] = item.copyWithRead(false);
        });
      }
    }
  }

  /// Marks ALL loaded unread notifications read for this user only.
  Future<void> _markAllRead() async {
    final uid = _uid;
    if (uid == null) return;
    final unread = _items.where(_isUnread).toList();
    if (unread.isEmpty) return;

    setState(() {
      _items = _items.map((n) => _isUnread(n) ? n.copyWithRead(true) : n).toList();
    });

    final personal = unread.where((n) => n.isPersonal).toList();
    final broadcast = unread.where((n) => !n.isPersonal).toList();

    try {
      const chunkSize = 450; // Firestore batch limit is 500
      for (var i = 0; i < personal.length; i += chunkSize) {
        final batch = _firestore.batch();
        for (final n in personal.sublist(
            i, (i + chunkSize).clamp(0, personal.length))) {
          batch.update(
              _firestore.collection('notifications').doc(n.id),
              {'is_read': true});
        }
        await batch.commit();
      }
      for (var i = 0; i < broadcast.length; i += chunkSize) {
        final batch = _firestore.batch();
        for (final n in broadcast.sublist(
            i, (i + chunkSize).clamp(0, broadcast.length))) {
          batch.update(
              _firestore.collection('notifications').doc(n.id),
              {'read_by': FieldValue.arrayUnion([uid])});
        }
        await batch.commit();
      }
    } catch (_) {}
  }

  bool _isUnread(_NotifItem n) {
    if (n.isPersonal) return !n.isRead;
    final readBy = n.readBy;
    final uid = _uid;
    return !(uid != null && readBy.contains(uid));
  }

  // ── Plan helpers ───────────────────────────────────────────────────────────

  List<String> _activePlanIds() {
    final subState = context.read<SubscriptionCubit>().state;
    if (subState is SubscriptionLoaded) {
      return subState.subscriptions
          .where((s) => s.isEffectivelyActive)
          .map((s) => s.planId)
          .toList();
    }
    return [];
  }

  // ── Fetching ──────────────────────────────────────────────────────────────

  /// Reads one Firestore doc into a [_NotifItem].
  _NotifItem _fromDoc(QueryDocumentSnapshot doc, String uid) {
    final d = doc.data() as Map<String, dynamic>;
    final owner = d['user_id'] as String?;
    final readBy = (d['read_by'] as List?)?.cast<String>() ?? const [];
    final sentAt = d['sent_at'] as Timestamp?;
    return _NotifItem(
      id: doc.id,
      title: d['title'] as String? ?? '',
      body: d['body'] as String? ?? '',
      type: d['type'] as String? ?? 'general',
      sentAt: sentAt,
      isRead: d['is_read'] as bool? ?? false,
      readBy: readBy,
      isPersonal: owner == uid && owner != null,
      recommendationId: d['recommendation_id'] as String?,
      signalId: d['signal_id'] as String?,
      strategyId: d['strategy_id'] as String?,
      orderId: d['order_id'] as String?,
      planId: d['plan_id'] as String?,
      symbol: d['symbol'] as String?,
      pnl: (d['pnl'] as num?)?.toDouble(),
      brokerId: d['broker_id'] as String?,
      brokerName: d['broker_name'] as String?,
    );
  }

  /// Personal trade alerts for the current user (cursor-aware).
  Future<List<_NotifItem>> _fetchPersonal(String uid, Timestamp? cursor) async {
    var q = _firestore
        .collection('notifications')
        .where('user_id', isEqualTo: uid)
        .orderBy('sent_at', descending: true)
        .limit(_personalPageSize);
    if (cursor != null) q = q.startAfter([cursor]);
    final snap = await q.get();
    return snap.docs.map((d) => _fromDoc(d, uid)).toList();
  }

  /// Plan-broadcast notifications for the user's active plans (cursor-aware).
  Future<List<_NotifItem>> _fetchBroadcasts(
      List<String> planIds, String uid, Timestamp? cursor) async {
    final List<_NotifItem> out = [];
    for (var i = 0; i < planIds.length; i += 30) {
      final chunk =
          planIds.sublist(i, (i + 30).clamp(0, planIds.length));
      var q = _firestore
          .collection('notifications')
          .where('plan_id', whereIn: chunk)
          .orderBy('sent_at', descending: true)
          .limit(_broadcastPageSizePerPlan);
      if (cursor != null) q = q.startAfter([cursor]);
      final snap = await q.get();
      out.addAll(snap.docs.map((d) => _fromDoc(d, uid)));
    }
    return out;
  }

  /// Merges fetched items into the list — dedupe by doc id, newest first.
  void _merge(List<_NotifItem> fetched, {bool reset = false}) {
    final base = reset ? <_NotifItem>[] : _items;
    final seen = base.map((n) => n.id).toSet();
    final merged = [...base];
    for (final n in fetched) {
      if (seen.add(n.id)) merged.add(n);
    }
    merged.sort((a, b) {
      if (a.sentAt == null && b.sentAt == null) return 0;
      if (a.sentAt == null) return 1;
      if (b.sentAt == null) return -1;
      return b.sentAt!.compareTo(a.sentAt!);
    });
    _items = merged;
    // Advance the cursor to the OLDEST loaded item that carries a timestamp.
    for (final n in merged.reversed) {
      if (n.sentAt != null) {
        _cursor = n.sentAt;
        break;
      }
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final authState = context.read<AuthBloc>().state;
      final uid = authState is AuthAuthenticated ? authState.uid : null;
      _uid = uid;
      final planIds = _activePlanIds();

      _cursor = null;
      _personalDone = uid == null;
      _broadcastDone = planIds.isEmpty;

      final fetched = <_NotifItem>[
        if (uid != null) ...await _fetchPersonal(uid, null),
        ...await _fetchBroadcasts(planIds, uid ?? '', null),
      ];

      if (uid != null &&
          fetched.where((n) => n.isPersonal).length < _personalPageSize) {
        _personalDone = true;
      }
      if (planIds.isNotEmpty &&
          fetched.where((n) => !n.isPersonal).length <
              _broadcastPageSizePerPlan) {
        _broadcastDone = true;
      }

      _merge(fetched, reset: true);
      // Clear the bell badge: mark everything loaded as read for this user.
      await _markAllRead();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore) return;
    setState(() => _loadingMore = true);
    try {
      final uid = _uid;
      final planIds = _activePlanIds();
      final cursor = _cursor;
      final fetched = <_NotifItem>[
        if (uid != null && !_personalDone)
          ...await _fetchPersonal(uid, cursor),
        if (planIds.isNotEmpty && !_broadcastDone)
          ...await _fetchBroadcasts(planIds, uid ?? '', cursor),
      ];
      final newPersonal =
          fetched.where((n) => n.isPersonal).length;
      final newBroadcast =
          fetched.where((n) => !n.isPersonal).length;
      if (!_personalDone && newPersonal < _personalPageSize) {
        _personalDone = true;
      }
      if (!_broadcastDone && newBroadcast < _broadcastPageSizePerPlan) {
        _broadcastDone = true;
      }
      _merge(fetched);
    } catch (_) {
      // Silent — pagination retries on the next scroll.
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  // ── UI ─────────────────────────────────────────────────────────────────────

  String? _routeFor(_NotifItem item) => NotificationRoutes.routeFor(
        type: item.type,
        recommendationId: item.recommendationId,
        signalId: item.signalId,
        strategyId: item.strategyId,
        orderId: item.orderId,
        planId: item.planId,
        brokerId: item.brokerId,
        uid: _uid,
      );

  // Double-tap guard — pushing the same location twice in quick succession
  // creates two navigator pages with the same page key.
  String? _lastOpenedRoute;
  DateTime _lastOpenedAt = DateTime.fromMillisecondsSinceEpoch(0);

  void _openRoute(String route) {
    final now = DateTime.now();
    if (route == _lastOpenedRoute &&
        now.difference(_lastOpenedAt) < const Duration(milliseconds: 700)) {
      return;
    }
    _lastOpenedRoute = route;
    _lastOpenedAt = now;
    // Shell-branch locations switch the bottom-nav branch rather than
    // stacking a page on top of the shell.
    if (route.startsWith('/home/')) {
      context.go(route);
    } else {
      context.push(route);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF6F7FB),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 16,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: Color(0xFF4C46E5)),
            onPressed: _load,
          ),
        ],
        title: Row(
          children: [
            Container(
              height: 36,
              width: 36,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                color: const Color(0xFFF1F3F7),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.asset('assets/images/small_logo.png'),
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Notifications',
                  style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 20,
                      color: Color(0xFF111827)),
                ),
                Text(
                  'View recent updates',
                  style: TextStyle(
                      fontSize: 12, color: Colors.grey.shade500),
                ),
              ],
            )
          ],
        ),
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        itemCount: 8,
        itemBuilder: (_, __) => const _ShimmerCard(),
      );
    }

    if (_error != null) {
      return Center(
        child: Text('Error: $_error'),
      );
    }

    if (_items.isEmpty) {
      final hasNoSub = _activePlanIds().isEmpty;
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                hasNoSub
                    ? Icons.lock_outline_rounded
                    : Icons.notifications_none_rounded,
                size: 56,
                color: Colors.grey.shade300,
              ),
              const SizedBox(height: 16),
              Text(
                hasNoSub ? 'No active subscription' : 'No notifications yet',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF374151),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                hasNoSub
                    ? 'Subscribe to a plan to receive trade alerts and updates.'
                    : 'Trade alerts will appear here once published.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: Colors.grey.shade500,
                  height: 1.5,
                ),
              ),
              if (hasNoSub) ...[
                const SizedBox(height: 24),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF4C46E5),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 28, vertical: 12),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () => context.push('/plans'),
                  child: const Text('View Plans',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ],
            ],
          ),
        ),
      );
    }

    final exhausted = _personalDone && _broadcastDone;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        itemCount: _items.length + (exhausted ? 0 : 1),
        itemBuilder: (context, i) {
          if (i >= _items.length) {
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: 18),
              child: Center(
                child: SizedBox(
                  height: 22,
                  width: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            );
          }
          final item = _items[i];
          final unread = _isUnread(item);
          final route = _routeFor(item);

          return TweenAnimationBuilder(
            duration: Duration(milliseconds: 300 + (i % 10 * 50)),
            tween: Tween(begin: 0.0, end: 1.0),
            builder: (context, value, child) {
              return Opacity(
                opacity: value,
                child: Transform.translate(
                  offset: Offset(0, 20 * (1 - value)),
                  child: child,
                ),
              );
            },
            child: _NotifCard(
              item: item,
              unread: unread,
              route: route,
              onMarkRead: () => _markOneRead(i),
              onOpen: route != null ? () => _openRoute(route) : null,
            ),
          );
        },
      ),
    );
  }
}

class _NotifItem {
  const _NotifItem({
    required this.id,
    required this.title,
    required this.body,
    required this.type,
    this.sentAt,
    this.isRead = false,
    this.readBy = const [],
    this.isPersonal = false,
    this.recommendationId,
    this.signalId,
    this.strategyId,
    this.orderId,
    this.planId,
    this.symbol,
    this.pnl,
    this.brokerId,
    this.brokerName,
  });

  final String id;
  final String title;
  final String body;
  final String type;
  final Timestamp? sentAt;
  final bool isRead;             // personal docs only
  final List<String> readBy;    // broadcast docs — per-user read markers
  final bool isPersonal;        // true = personal trade alert
  final String? recommendationId;
  final String? signalId;       // plan-broadcast trade call → algo_signals doc
  final String? strategyId;     // own strategy or admin_strategies doc
  final String? orderId;
  final String? planId;
  final String? symbol;
  final double? pnl;
  final String? brokerId;
  final String? brokerName;

  _NotifItem copyWithRead(bool read) => _NotifItem(
        id: id,
        title: title,
        body: body,
        type: type,
        sentAt: sentAt,
        isRead: read,
        readBy: readBy,
        isPersonal: isPersonal,
        recommendationId: recommendationId,
        signalId: signalId,
        strategyId: strategyId,
        orderId: orderId,
        planId: planId,
        symbol: symbol,
        pnl: pnl,
        brokerId: brokerId,
        brokerName: brokerName,
      );
}

class _NotifCard extends StatefulWidget {
  const _NotifCard({
    required this.item,
    required this.unread,
    this.route,
    this.onMarkRead,
    this.onOpen,
  });

  final _NotifItem item;
  final bool unread;
  final String? route;      // null → informational card, no tap action
  final VoidCallback? onMarkRead;
  final VoidCallback? onOpen;

  @override
  State<_NotifCard> createState() => _NotifCardState();
}

class _NotifCardState extends State<_NotifCard>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _scale;

  static const _typeConfig = {
    'trade': (
      icon: Icons.show_chart_rounded,
      color: Color(0xFF10B981),
      label: 'Trade',
    ),
    'admin_strategy': (
      icon: Icons.auto_awesome_rounded,
      color: Color(0xFF8B5CF6),
      label: 'Strategy',
    ),
    'order_placed': (
      icon: Icons.check_circle_rounded,
      color: Color(0xFF10B981),
      label: 'Order Placed',
    ),
    'paper_order_placed': (
      icon: Icons.science_rounded,
      color: Color(0xFF8B5CF6),
      label: 'Paper Order',
    ),
    'manual_entry_required': (
      icon: Icons.pan_tool_rounded,
      color: Color(0xFFF59E0B),
      label: 'Manual Entry',
    ),
    'target_hit': (
      icon: Icons.emoji_events_rounded,
      color: Color(0xFF22C55E),
      label: 'Target Hit',
    ),
    'sl_hit': (
      icon: Icons.warning_rounded,
      color: Color(0xFFEF4444),
      label: 'SL Hit',
    ),
    'stoploss_hit': (
      icon: Icons.warning_rounded,
      color: Color(0xFFEF4444),
      label: 'Stoploss',
    ),
    'position_closed': (
      icon: Icons.flag_rounded,
      color: Color(0xFF6366F1),
      label: 'Closed',
    ),
    'mis_squareoff': (
      icon: Icons.access_time_filled_rounded,
      color: Color(0xFFF59E0B),
      label: 'MIS Squareoff',
    ),
    'strategy_expired': (
      icon: Icons.timer_off_rounded,
      color: Color(0xFF9CA3AF),
      label: 'Expired',
    ),
    'order_filled': (
      icon: Icons.done_all_rounded,
      color: Color(0xFF10B981),
      label: 'Filled',
    ),
    'order_rejected': (
      icon: Icons.cancel_rounded,
      color: Color(0xFFEF4444),
      label: 'Rejected',
    ),
    'alert': (
      icon: Icons.notifications_active_rounded,
      color: Color(0xFFF59E0B),
      label: 'Alert',
    ),
    'recommendation': (
      icon: Icons.auto_awesome_rounded,
      color: Color(0xFF6366F1),
      label: 'Update',
    ),
    'morning_summary': (
      icon: Icons.wb_sunny_rounded,
      color: Color(0xFFF59E0B),
      label: 'Morning',
    ),
    'broker_expired': (
      icon: Icons.link_off_rounded,
      color: Color(0xFFD97706),
      label: 'Broker',
    ),
    'plan_activated': (
      icon: Icons.verified_rounded,
      color: Color(0xFF10B981),
      label: 'Plan',
    ),
    'plan_rejected': (
      icon: Icons.block_rounded,
      color: Color(0xFFEF4444),
      label: 'Plan',
    ),
    'subscription_expiry': (
      icon: Icons.access_time_filled_rounded,
      color: Color(0xFFF97316),
      label: 'Subscription',
    ),
  };

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 120));
    _scale = Tween(begin: 1.0, end: 0.97).animate(_controller);
  }

  void _down(_) => _controller.forward();
  void _up(_) => _controller.reverse();

  String _time(Timestamp? ts) {
    if (ts == null) return '';
    final d = ts.toDate();
    final diff = DateTime.now().difference(d);

    if (diff.inMinutes < 1) return 'now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m';
    if (diff.inHours < 24) return '${diff.inHours}h';
    return '${diff.inDays}d';
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final cfg = _typeConfig[item.type];

    final color = cfg?.color ?? Colors.grey;
    final icon = cfg?.icon ?? Icons.notifications;
    final label = cfg?.label ?? 'Notification';

    final gainVal = item.pnl;
    final isProfit = gainVal != null && gainVal >= 0;

    // Broker attribution — shown on trade/order notifications. Paper trades
    // already carry a "Paper Order" label, so the chip is redundant there.
    final brokerLabel = item.brokerId == 'paper'
        ? null
        : (item.brokerName?.isNotEmpty ?? false)
            ? item.brokerName
            : NotificationRoutes.brokerLabel(item.brokerId);
    final showBrokerChip =
        brokerLabel != null && brokerLabel.isNotEmpty && item.isPersonal;

    return GestureDetector(
      onTap: () {
        // Mark read first — optimistic update clears the dot instantly.
        widget.onMarkRead?.call();
        // Then navigate when the notification has a destination.
        widget.onOpen?.call();
      },
      onTapDown: _down,
      onTapUp: _up,
      onTapCancel: () => _controller.reverse(),
      child: ScaleTransition(
        scale: _scale,
        child: Container(
          margin: const EdgeInsets.only(bottom: 8),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              gradient: LinearGradient(
                colors: [
                  Colors.white.withValues(alpha: 0.75),
                  Colors.white.withValues(alpha: 0.55),
                ],
              ),
              border: Border.all(color: Colors.white.withValues(alpha: 0.6)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.1),
                  blurRadius: 5,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  height: 44,
                  width: 44,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    gradient: LinearGradient(
                      colors: [
                        color.withValues(alpha: 0.6),
                        color,
                      ],
                    ),
                  ),
                  child: Icon(icon, color: Colors.white),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            label.toUpperCase(),
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: color,
                              letterSpacing: 0.5,
                            ),
                          ),
                          if (item.isPersonal) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0xFF6366F1)
                                    .withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: const Text(
                                'MY TRADE',
                                style: TextStyle(
                                  fontSize: 8,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF6366F1),
                                  letterSpacing: 0.5,
                                ),
                              ),
                            ),
                          ],
                          if (widget.unread) ...[
                            const SizedBox(width: 6),
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: color,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ],
                          const Spacer(),
                          Text(
                            _time(item.sentAt),
                            style: TextStyle(
                              fontSize: 11,
                              color: Colors.grey.shade400,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        item.title,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14.5,
                          color: Color(0xFF111827),
                        ),
                      ),
                      if (item.body.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          item.body,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: Colors.grey.shade600,
                            height: 1.4,
                          ),
                        ),
                      ],
                      if (showBrokerChip || gainVal != null) ...[
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            // Broker chip — which broker executed this order.
                            if (showBrokerChip)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFEEF2FF),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.account_balance_rounded,
                                        size: 12,
                                        color: Color(0xFF4F46E5)),
                                    const SizedBox(width: 4),
                                    Text(
                                      brokerLabel,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 11,
                                        color: Color(0xFF4F46E5),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            if (showBrokerChip && gainVal != null)
                              const SizedBox(width: 8),
                            if (gainVal != null)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: isProfit
                                      ? const Color(0xFFDCFCE7)
                                      : const Color(0xFFFEE2E2),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '${isProfit ? '+' : ''}₹${gainVal.toStringAsFixed(0)}',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12,
                                    color: isProfit
                                        ? const Color(0xFF16A34A)
                                        : const Color(0xFFDC2626),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                if (widget.route != null)
                  Icon(Icons.chevron_right_rounded,
                      color: Colors.grey.shade300),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ShimmerCard extends StatelessWidget {
  const _ShimmerCard();

  @override
  Widget build(BuildContext context) {
    return Shimmer.fromColors(
      baseColor: Colors.grey.shade300,
      highlightColor: Colors.grey.shade100,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        height: 92,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
        ),
      ),
    );
  }
}
