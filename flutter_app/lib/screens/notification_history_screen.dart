import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:shimmer/shimmer.dart';

import '../blocs/auth_bloc.dart';
import '../cubits/cubits.dart';

class NotificationHistoryScreen extends StatefulWidget {
  const NotificationHistoryScreen({super.key});

  @override
  State<NotificationHistoryScreen> createState() =>
      _NotificationHistoryScreenState();
}

class _NotificationHistoryScreenState
    extends State<NotificationHistoryScreen> {
  final _firestore = FirebaseFirestore.instance;

  List<_NotifItem> _items = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  // ── Mark helpers ──────────────────────────────────────────────────────────

  /// Marks a single notification read — optimistic UI update + Firestore write.
  Future<void> _markOneRead(int index) async {
    final item = _items[index];
    if (item.isRead) return;

    // Optimistic: flip the dot immediately in the list.
    setState(() {
      _items = List.of(_items)..[index] = item.copyWithRead(true);
    });

    try {
      await _firestore
          .collection('notifications')
          .doc(item.id)
          .update({'is_read': true});
    } catch (_) {
      // Roll back on failure.
      setState(() {
        _items = List.of(_items)..[index] = item.copyWithRead(false);
      });
    }
  }

  /// Marks ALL unread notifications read — covers both personal and
  /// plan-broadcast docs owned by this user.
  Future<void> _markAllRead(String uid) async {
    // Optimistic: clear every unread dot in memory immediately.
    if (_items.any((n) => !n.isRead)) {
      setState(() {
        _items = _items.map((n) => n.copyWithRead(true)).toList();
      });
    }

    // Firestore: update personal notifications (user_id == uid).
    try {
      final snap = await _firestore
          .collection('notifications')
          .where('user_id', isEqualTo: uid)
          .where('is_read', isEqualTo: false)
          .limit(50)
          .get();
      if (snap.docs.isNotEmpty) {
        final batch = _firestore.batch();
        for (final doc in snap.docs) {
          batch.update(doc.reference, {'is_read': true});
        }
        await batch.commit();
      }
    } catch (_) {}

    // Firestore: update plan-broadcast notifications the user received.
    // These have user_id==null and plan_id set, so they need a separate pass
    // keyed by doc id (we already have the ids from _items).
    try {
      final broadcastIds = _items
          .where((n) => !n.isPersonal)
          .map((n) => n.id)
          .toList();
      if (broadcastIds.isNotEmpty) {
        const chunkSize = 500; // Firestore batch limit
        for (var i = 0; i < broadcastIds.length; i += chunkSize) {
          final batch = _firestore.batch();
          for (final id
              in broadcastIds.sublist(
                  i, (i + chunkSize).clamp(0, broadcastIds.length))) {
            batch.update(
                _firestore.collection('notifications').doc(id),
                {'is_read': true});
          }
          await batch.commit();
        }
      }
    } catch (_) {}
  }

  /// Returns the list of plan IDs the current user is actively subscribed to.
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

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final authState = context.read<AuthBloc>().state;
      final uid = authState is AuthAuthenticated ? authState.uid : null;
      final planIds = _activePlanIds();

      final List<_NotifItem> all = [];

      // ── 1. Personal trade alerts (user_id == current user) ───────────────
      // These are written by _persistNotification in the Cloud Functions
      // for order placed, target hit, SL hit, strategy expired, etc.
      if (uid != null) {
        final personalSnap = await _firestore
            .collection('notifications')
            .where('user_id', isEqualTo: uid)
            .orderBy('sent_at', descending: true)
            .limit(60)
            .get();

        all.addAll(personalSnap.docs.map((doc) {
          final d = doc.data();
          return _NotifItem(
            id:               doc.id,
            title:            d['title']       as String? ?? '',
            body:             d['body']        as String? ?? '',
            type:             d['type']        as String? ?? 'general',
            sentAt:           d['sent_at']     as Timestamp?,
            isRead:           d['is_read']     as bool?   ?? false,
            strategyId:       d['strategy_id'] as String?,
            symbol:           d['symbol']      as String?,
            pnl:              (d['pnl']        as num?)?.toDouble(),
            recommendationId: d['recommendation_id'] as String?,
            isPersonal:       true,
          );
        }));
      }

      // ── 2. Plan-broadcast notifications (plan_id in user's active plans) ─
      // These are written by sendToTopic for admin algo signals.
      if (planIds.isNotEmpty) {
        for (var i = 0; i < planIds.length; i += 30) {
          final chunk = planIds.sublist(i, (i + 30).clamp(0, planIds.length));
          final snap = await _firestore
              .collection('notifications')
              .where('plan_id', whereIn: chunk)
              .orderBy('sent_at', descending: true)
              .limit(40)
              .get();

          all.addAll(snap.docs.map((doc) {
            final d = doc.data();
            return _NotifItem(
              id:               doc.id,
              title:            d['title']       as String? ?? '',
              body:             d['body']        as String? ?? '',
              type:             d['type']        as String? ?? 'trade',
              sentAt:           d['sent_at']     as Timestamp?,
              isRead:           d['is_read']     as bool?   ?? false,
              recommendationId: d['recommendation_id'] as String?,
              symbol:           d['symbol']      as String?,
              isPersonal:       false,
            );
          }));
        }
      }

      // If no uid and no plan → empty
      if (uid == null && planIds.isEmpty) {
        if (mounted) setState(() => _items = []);
        return;
      }

      // ── 3. Deduplicate by doc id, sort newest first, cap at 80 ───────────
      final seen = <String>{};
      final deduped = all.where((n) => seen.add(n.id)).toList()
        ..sort((a, b) {
          if (a.sentAt == null && b.sentAt == null) return 0;
          if (a.sentAt == null) return 1;
          if (b.sentAt == null) return -1;
          return b.sentAt!.compareTo(a.sentAt!);
        });

      if (mounted) setState(() => _items = deduped.take(80).toList());

      // ── 4. Mark all personal unread notifications as read ─────────────────
      // This clears the badge on the bell icon in the app bar.
      if (uid != null) {
        _markAllRead(uid);
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF6F7FB),
      // appBar: AppBar(
      //   backgroundColor: Colors.white,
      //   elevation: 0,
      //   leading: IconButton(
      //     icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
      //     onPressed: () => context.pop(),
      //   ),
      //   title: const Text(
      //     'Notifications',
      //     style: TextStyle(
      //       fontWeight: FontWeight.w800,
      //       fontSize: 18,
      //       color: Color(0xFF111827),
      //     ),
      //   ),
      //   actions: [
      //     IconButton(
      //       icon: const Icon(Icons.refresh_rounded, color: Color(0xFF4C46E5)),
      //       onPressed: _load,
      //     ),
      //   ],
      // ),

      appBar : AppBar(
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
        child: Text("Error: $_error"),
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
                hasNoSub
                    ? 'No active subscription'
                    : 'No notifications yet',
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

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        itemCount: _items.length,
        itemBuilder: (context, i) {
          final item = _items[i];

          return TweenAnimationBuilder(
            duration: Duration(milliseconds: 300 + (i * 50)),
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
              onTap: item.recommendationId != null
                  ? () => context.push(
                  '/recommendation/${item.recommendationId}')
                  : null,
              onMarkRead: () => _markOneRead(i),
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
    this.isPersonal = false,
    this.recommendationId,
    this.strategyId,
    this.symbol,
    this.pnl,
    // legacy gain field kept for plan-broadcast notifications
    this.gain,
  }) : assert(true); // suppress unused_element_parameter warning

  final String id;
  final String title;
  final String body;
  final String type;
  final Timestamp? sentAt;
  final bool isRead;
  final bool isPersonal;      // true = personal trade alert; false = plan broadcast
  final String? recommendationId;
  final String? strategyId;
  final String? symbol;
  final double? pnl;
  final String? gain;         // legacy — plan broadcasts may still use this

  _NotifItem copyWithRead(bool read) => _NotifItem(
        id:               id,
        title:            title,
        body:             body,
        type:             type,
        sentAt:           sentAt,
        isRead:           read,
        isPersonal:       isPersonal,
        recommendationId: recommendationId,
        strategyId:       strategyId,
        symbol:           symbol,
        pnl:              pnl,
        gain:             gain,
      );
}
class _NotifCard extends StatefulWidget {
  const _NotifCard({required this.item, this.onTap, this.onMarkRead});

  final _NotifItem item;
  final VoidCallback? onTap;
  final VoidCallback? onMarkRead;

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
  };

  @override
  void initState() {
    super.initState();
    _controller =
        AnimationController(vsync: this, duration: const Duration(milliseconds: 120));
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

    // Resolve gain/pnl for display — prefer item.pnl (personal), fall back to item.gain (broadcast)
    final gainVal = item.pnl ?? (item.gain != null ? double.tryParse(item.gain!) : null);
    final isProfit = gainVal != null && gainVal >= 0;

    return GestureDetector(
      onTap: () {
        // Mark read on every tap — optimistic update clears the dot instantly.
        widget.onMarkRead?.call();
        // Then navigate if there's a destination.
        widget.onTap?.call();
      },
      onTapDown: _down,
      onTapUp: _up,
      onTapCancel: () => _controller.reverse(),
      child: ScaleTransition(
        scale: _scale,
        child: Container(
          margin: const EdgeInsets.only(bottom: 8),
          child: Stack(
            children: [

              /// 🌈 BACK GLOW (like feed)
              // Positioned.fill(
              //   child: Container(
              //     decoration: BoxDecoration(
              //       borderRadius: BorderRadius.circular(24),
              //       gradient: RadialGradient(
              //         colors: [
              //           color.withValues(alpha: 0.15),
              //           Colors.transparent,
              //         ],
              //         radius: 1.2,
              //         center: Alignment.topRight,
              //       ),
              //     ),
              //   ),
              // ),

              /// 💎 MAIN GLASS CARD
              Container(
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
                    // BoxShadow(
                    //   color: color.withValues(alpha: 0.2),
                    //   blurRadius: 6,
                    //   spreadRadius: 2,
                    // ),
                  ],
                ),

                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [

                    /// 🔥 ICON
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

                          /// 🔹 HEADER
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
                              // "My Trade" badge for personal alerts
                              if (item.isPersonal) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF6366F1).withValues(alpha: 0.1),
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
                              // Unread dot
                              if (!item.isRead) ...[
                                const SizedBox(width: 6),
                                Container(
                                  width: 7, height: 7,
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

                          /// 🔥 TITLE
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

                          /// 📈 PROGRESS BAR (NEW 🔥)
                          if (gainVal != null) ...[
                            const SizedBox(height: 10),

                            Container(
                              height: 5,
                              decoration: BoxDecoration(
                                color: Colors.grey.shade200,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: FractionallySizedBox(
                                widthFactor: (gainVal.abs() / 10)
                                    .clamp(0.1, 1.0),
                                child: Container(
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(10),
                                    gradient: LinearGradient(
                                      colors: isProfit
                                          ? [
                                        Color(0xFF22C55E),
                                        Color(0xFF16A34A)
                                      ]
                                          : [
                                        Color(0xFFEF4444),
                                        Color(0xFFDC2626)
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),

                            const SizedBox(height: 8),

                            /// 💰 PROFIT CHIP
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
                                item.pnl != null
                                    ? '${isProfit ? '+' : ''}₹${gainVal.toStringAsFixed(0)}'
                                    : '${isProfit ? '+' : ''}${gainVal.toStringAsFixed(2)}%',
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
                        ],
                      ),
                    ),

                    if (widget.onTap != null)
                      Icon(Icons.chevron_right_rounded,
                          color: Colors.grey.shade300),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
// class _NotifCard extends StatefulWidget {
//   const _NotifCard({required this.item, this.onTap});
//
//   final _NotifItem item;
//   final VoidCallback? onTap;
//
//   @override
//   State<_NotifCard> createState() => _NotifCardState();
// }
//
// class _NotifCardState extends State<_NotifCard>
//     with SingleTickerProviderStateMixin {
//   late AnimationController _controller;
//   late Animation<double> _scale;
//
//   static const _typeConfig = {
//     'trade': (
//     icon: Icons.trending_up_rounded,
//     color: Color(0xFF10B981),
//     label: 'New Trade',
//     ),
//     'target_hit': (
//     icon: Icons.emoji_events_rounded,
//     color: Color(0xFF22C55E),
//     label: 'Target Hit',
//     ),
//     'stoploss_hit': (
//     icon: Icons.warning_rounded,
//     color: Color(0xFFEF4444),
//     label: 'Stoploss',
//     ),
//     'alert': (
//     icon: Icons.notifications_active_rounded,
//     color: Color(0xFFF59E0B),
//     label: 'Alert',
//     ),
//     'recommendation': (
//     icon: Icons.auto_awesome_rounded,
//     color: Color(0xFF6366F1),
//     label: 'Update',
//     ),
//   };
//
//   @override
//   void initState() {
//     super.initState();
//
//     _controller = AnimationController(
//       vsync: this,
//       duration: const Duration(milliseconds: 120),
//     );
//
//     _scale = Tween(begin: 1.0, end: 0.97).animate(_controller);
//   }
//
//   void _tapDown(_) => _controller.forward();
//   void _tapUp(_) => _controller.reverse();
//
//   String _time(Timestamp? ts) {
//     if (ts == null) return '';
//     final d = ts.toDate();
//     final diff = DateTime.now().difference(d);
//
//     if (diff.inMinutes < 1) return 'now';
//     if (diff.inMinutes < 60) return '${diff.inMinutes}m';
//     if (diff.inHours < 24) return '${diff.inHours}h';
//     return '${diff.inDays}d';
//   }
//
//   @override
//   Widget build(BuildContext context) {
//     final item = widget.item;
//     final cfg = _typeConfig[item.type];
//
//     final color = cfg?.color ?? Colors.grey;
//     final icon = cfg?.icon ?? Icons.notifications;
//     final label = cfg?.label ?? 'Notification';
//
//     final gainVal =
//     item.gain != null ? double.tryParse(item.gain!) : null;
//     final isProfit = gainVal != null && gainVal >= 0;
//
//     return GestureDetector(
//       onTap: widget.onTap,
//       onTapDown: _tapDown,
//       onTapUp: _tapUp,
//       onTapCancel: () => _controller.reverse(),
//       child: ScaleTransition(
//         scale: _scale,
//         child: Container(
//           margin: const EdgeInsets.only(bottom: 14),
//           decoration: BoxDecoration(
//             borderRadius: BorderRadius.circular(20),
//             boxShadow: [
//               BoxShadow(
//                 color: color.withValues(alpha: 0.08),
//                 blurRadius: 2,
//                 offset: const Offset(0, 8),
//               ),
//             ],
//           ),
//           child: Stack(
//             children: [
//               // 🌈 Gradient Accent Strip
//               // Positioned(
//               //   left: 0,
//               //   top: 0,
//               //   bottom: 0,
//               //   child: Container(
//               //     width: 4,
//               //     decoration: BoxDecoration(
//               //       borderRadius: const BorderRadius.horizontal(
//               //           left: Radius.circular(20)),
//               //       gradient: LinearGradient(
//               //         colors: [color, color.withValues(alpha: 0.5)],
//               //         begin: Alignment.topCenter,
//               //         end: Alignment.bottomCenter,
//               //       ),
//               //     ),
//               //   ),
//               // ),
//
//               // 💎 Main Card
//               Container(
//                 margin: const EdgeInsets.only(left: 4),
//                 padding: const EdgeInsets.all(16),
//                 decoration: BoxDecoration(
//                   color: Colors.white.withValues(alpha: 0.9),
//                   borderRadius: BorderRadius.circular(20),
//                   border: Border.all(
//                       color: Colors.grey.withValues(alpha: 0.05)),
//                 ),
//                 child: Row(
//                   crossAxisAlignment: CrossAxisAlignment.start,
//                   children: [
//                     // Icon
//                     Container(
//                       width: 44,
//                       height: 44,
//                       decoration: BoxDecoration(
//                         gradient: LinearGradient(
//                           colors: [
//                             color.withValues(alpha: 0.15),
//                             color.withValues(alpha: 0.05)
//                           ],
//                         ),
//                         borderRadius: BorderRadius.circular(14),
//                       ),
//                       child: Icon(icon, color: color),
//                     ),
//
//                     const SizedBox(width: 14),
//
//                     Expanded(
//                       child: Column(
//                         crossAxisAlignment:
//                         CrossAxisAlignment.start,
//                         children: [
//                           // Header row
//                           Row(
//                             children: [
//                               Text(
//                                 label.toUpperCase(),
//                                 style: TextStyle(
//                                   fontSize: 10,
//                                   fontWeight: FontWeight.w800,
//                                   color: color,
//                                   letterSpacing: 0.5,
//                                 ),
//                               ),
//                               const Spacer(),
//                               Text(
//                                 _time(item.sentAt),
//                                 style: TextStyle(
//                                   fontSize: 11,
//                                   color: Colors.grey.shade400,
//                                 ),
//                               ),
//                             ],
//                           ),
//
//                           const SizedBox(height: 6),
//
//                           Text(
//                             item.title,
//                             style: const TextStyle(
//                               fontSize: 14,
//                               fontWeight: FontWeight.w700,
//                               color: Color(0xFF111827),
//                             ),
//                           ),
//
//                           if (item.body.isNotEmpty) ...[
//                             const SizedBox(height: 4),
//                             Text(
//                               item.body,
//                               style: TextStyle(
//                                 fontSize: 12,
//                                 color: Colors.grey.shade600,
//                                 height: 1.4,
//                               ),
//                             ),
//                           ],
//
//                           // 💰 Profit badge
//                           if (gainVal != null) ...[
//                             const SizedBox(height: 10),
//                             AnimatedContainer(
//                               duration:
//                               const Duration(milliseconds: 300),
//                               padding: const EdgeInsets.symmetric(
//                                   horizontal: 10, vertical: 4),
//                               decoration: BoxDecoration(
//                                 color: isProfit
//                                     ? const Color(0xFFDCFCE7)
//                                     : const Color(0xFFFEE2E2),
//                                 borderRadius:
//                                 BorderRadius.circular(999),
//                               ),
//                               child: Text(
//                                 '${isProfit ? '+' : ''}${gainVal.toStringAsFixed(2)}%',
//                                 style: TextStyle(
//                                   fontWeight: FontWeight.w800,
//                                   fontSize: 12,
//                                   color: isProfit
//                                       ? const Color(0xFF16A34A)
//                                       : const Color(0xFFDC2626),
//                                 ),
//                               ),
//                             ),
//                           ],
//                         ],
//                       ),
//                     ),
//
//                     if (widget.onTap != null)
//                       Icon(Icons.chevron_right_rounded,
//                           color: Colors.grey.shade300),
//                   ],
//                 ),
//               ),
//             ],
//           ),
//         ),
//       ),
//     );
//   }
// }

class _ShimmerCard extends StatelessWidget {
  const _ShimmerCard();

  @override
  Widget build(BuildContext context) {
    return Shimmer.fromColors(
      baseColor: Colors.grey.shade200,
      highlightColor: Colors.grey.shade100,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              color: Colors.grey,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                children: [
                  Container(height: 12, color: Colors.grey),
                  const SizedBox(height: 8),
                  Container(height: 10, color: Colors.grey),
                ],
              ),
            )
          ],
        ),
      ),
    );
  }
}