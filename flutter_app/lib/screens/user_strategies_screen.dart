import 'dart:async';
import 'dart:ui';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../blocs/auth_bloc.dart';
import '../cubits/entitlement_cubit.dart';
import '../cubits/live_price_cubit.dart';
import '../services/live_price_service.dart';
import '../utils/app_theme.dart';
import '../widgets/backtest_sheet.dart';
import '../widgets/payoff_thumbnail.dart';

// ── Market hours helper ───────────────────────────────────────────────────────

bool _isMarketOpen() {
  final now = DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30));
  if (now.weekday == DateTime.saturday || now.weekday == DateTime.sunday) {
    return false;
  }
  final mins = now.hour * 60 + now.minute;
  return mins >= (9 * 60 + 15) && mins < (15 * 60 + 30);
}

// ─────────────────────────────────────────────────────────────────────────────
// Light glass palette matching the dashboard and navigation shell.
// Shared AppColors radii and numeral typography are retained.
// ─────────────────────────────────────────────────────────────────────────────

abstract final class _S {
  static const bg        = Color(0xFFF4F7FC);
  static const surface   = Color(0xFFFFFFFF);
  static const surface2  = Color(0xFFEDF3F8);
  static const divider   = Color(0xFFD5E0ED);

  // Brand (legacy token names retained for compatibility)
  static const violet    = Color(0xFF087F83);
  static const pink      = Color(0xFF3467B5);

  // Semantic
  static const profit    = Color(0xFF087F59);
  static const profitBg  = Color(0xFFE0F3EB);
  static const loss      = Color(0xFFC43853);
  static const lossBg    = Color(0xFFFBE6EB);
  static const warning   = Color(0xFFA36308);
  static const warningBg = Color(0xFFFFF1D9);
  static const info      = Color(0xFF3467B5);

  // Text
  static const t1        = Color(0xFF14253C);
  static const t2        = Color(0xFF52647B);
  static const t3        = Color(0xFF64748B);
  static const onDark    = Color(0xFF14253C);
  static const onDarkSub = Color(0xFF52647B);

  // Gradients
  static const gradBrand   = LinearGradient(colors: [Color(0xFF087F83), Color(0xFF32659D)]);
  static const gradProfit  = LinearGradient(colors: [Color(0xFF087F59), Color(0xFF137B70)]);
  static const gradLoss    = LinearGradient(colors: [Color(0xFFC43853), Color(0xFFA83252)]);
  static const gradWarning = LinearGradient(colors: [Color(0xFFA36308), Color(0xFF94600E)]);
  static const gradInfo    = LinearGradient(colors: [Color(0xFF3467B5), Color(0xFF435C9E)]);

  // Radii
  static const r20 = AppColors.r20;
  static const r24 = AppColors.r24;

  // Tabular-figures text
  static TextStyle mono({
    required double size,
    required FontWeight weight,
    required Color color,
    double letterSpacing = -0.4,
  }) => AppColors.numeral(
    size: size, weight: weight, color: color, letterSpacing: letterSpacing,
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Status filter
// ─────────────────────────────────────────────────────────────────────────────

enum _StatusFilter { all, live, watching, drafts, closed }

extension _StatusFilterLabel on _StatusFilter {
  String get label {
    switch (this) {
      case _StatusFilter.all:      return 'All';
      case _StatusFilter.live:     return 'Live';
      case _StatusFilter.watching: return 'Watching';
      case _StatusFilter.drafts:   return 'Drafts';
      case _StatusFilter.closed:   return 'Closed';
    }
  }

  IconData get icon {
    switch (this) {
      case _StatusFilter.all:      return Icons.grid_view_rounded;
      case _StatusFilter.live:     return Icons.bolt_rounded;
      case _StatusFilter.watching: return Icons.radar_rounded;
      case _StatusFilter.drafts:   return Icons.lock_outline_rounded;
      case _StatusFilter.closed:   return Icons.check_circle_outline_rounded;
    }
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// UserStrategiesScreen
// ─────────────────────────────────────────────────────────────────────────────

class UserStrategiesScreen extends StatefulWidget {
  /// 'own' opens the Mine tab, 'admin' opens the Admin strategies tab.
  /// Notification deep links pass ?tab=admin so an admin-strategy publish
  /// lands on the admin section directly.
  const UserStrategiesScreen({super.key, this.initialTab = 'own'});

  final String initialTab;

  @override
  State<UserStrategiesScreen> createState() => _UserStrategiesScreenState();
}

class _UserStrategiesScreenState extends State<UserStrategiesScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tab;
  _StatusFilter _filter = _StatusFilter.all;
  static const double _kAppBarHeight = 56.0;

  @override
  void initState() {
    super.initState();
    _tab = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialTab == 'admin' ? 1 : 0,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<LivePriceCubit>().connect();
    });
  }

  @override
  void didUpdateWidget(covariant UserStrategiesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The shell keeps this branch's state alive, so a fresh deep link to the
    // same location only rebuilds the widget — retarget the tab in place.
    final target = widget.initialTab == 'admin' ? 1 : 0;
    if (_tab.index != target) _tab.animateTo(target);
  }

  @override
  void dispose() {
    _tab.dispose();
    super.dispose();
  }

  String get _uid {
    final s = context.read<AuthBloc>().state;
    return s is AuthAuthenticated ? s.uid : '';
  }

  @override
  Widget build(BuildContext context) {
    // This screen lives inside the home shell, whose floating glass bottom
    // navigation bar (extendBody: true) hovers over the body. The
    // centerFloat FAB location measures from the physical screen bottom,
    // so we must lift the pill by the shell nav's height (+ system nav bar
    // inset) to keep it visible above the bottom navigation bar.
    final navInset = MediaQuery.of(context).viewPadding.bottom;

    return Scaffold(
      backgroundColor: _S.bg,
      extendBodyBehindAppBar: false,
      appBar: _buildAppBar(),
      floatingActionButton: Padding(
        padding: EdgeInsets.only(bottom: _kShellNavClearance + navInset),
        child: _GlossyFab(
          onPressed: () => context.push('/create-strategy'),
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFF4F7FC), Color(0xFFE0F3F1), Color(0xFFDCE8FC)],
          ),
        ),
        child: TabBarView(
          controller: _tab,
          children: [
            // index 0 → Mine tab
            _MyStrategiesTab(
              uid: _uid,
              filter: _filter,
              onFilterChanged: (f) => setState(() => _filter = f),
            ),
            // index 1 → Admin tab
            _AdminStrategiesTab(
              filter: _filter,
              onFilterChanged: (f) => setState(() => _filter = f),
              onSwitchToMine: () => _tab.animateTo(0),
            ),
          ],
        ),
      ),
    );
  }

  PreferredSizeWidget _buildAppBar() {
    return PreferredSize(
      preferredSize: const Size.fromHeight(_kAppBarHeight),
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFFF4F7FC), Color(0xFFE0F3F1)],
          ),
          border: Border(
            bottom: BorderSide(color: Color(0xFFD5E0ED), width: 0.8),
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                // ── Logo ──────────────────────────────────────────────────
                Container(
                  height: 34,
                  width: 34,
                  decoration: BoxDecoration(
                    gradient: _S.gradBrand,
                    borderRadius: BorderRadius.circular(10),
                    boxShadow: [
                      BoxShadow(
                        color: _S.violet.withValues(alpha: 0.30),
                        blurRadius: 8,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.asset('assets/images/small_logo.png'),
                  ),
                ),
                const SizedBox(width: 10),

                // ── Embedded tab bar ───────────────────────────────────────
                Expanded(
                  child: Container(
                    height: 36,
                    decoration: BoxDecoration(
                      color: _S.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: _S.divider, width: 1),
                      boxShadow: [
                        BoxShadow(
                          color: _S.violet.withValues(alpha: 0.05),
                          blurRadius: 6,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: TabBar(
                      controller: _tab,
                      indicator: BoxDecoration(
                        gradient: _S.gradBrand,
                        borderRadius: BorderRadius.circular(10),
                        boxShadow: [
                          BoxShadow(
                            color: _S.violet.withValues(alpha: 0.28),
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      indicatorSize: TabBarIndicatorSize.tab,
                      indicatorPadding: const EdgeInsets.all(3),
                      dividerColor: Colors.transparent,
                      labelColor: Colors.white,
                      unselectedLabelColor: _S.t2,
                      labelStyle: const TextStyle(
                          fontWeight: FontWeight.w700, fontSize: 12.5),
                      unselectedLabelStyle: const TextStyle(
                          fontWeight: FontWeight.w600, fontSize: 12.5),
                      tabs: const [
                        Tab(text: 'Mine'),   // index 0 → _MyStrategiesTab
                        Tab(text: 'Admin'),  // index 1 → _AdminStrategiesTab
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),

                // ValueListenableBuilder<StrategyFooterStyle>(
                //   valueListenable: _strategyFooterStyle,
                //   builder: (context, selected, _) => PopupMenuButton<StrategyFooterStyle>(
                //     tooltip: 'Compare card button styles',
                //     initialValue: selected,
                //     onSelected: (value) => _strategyFooterStyle.value = value,
                //     color: const Color(0xFFF0FAF8),
                //     shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                //     icon: const Icon(Icons.palette_outlined, color: _S.violet, size: 19),
                //     itemBuilder: (_) => const [
                //       PopupMenuItem(value: StrategyFooterStyle.minimal, child: Text('Minimal Pro')),
                //       PopupMenuItem(value: StrategyFooterStyle.asymmetric, child: Text('Asymmetric')),
                //     ],
                //   ),
                // ),
                // ── Config button ─────────────────────────────────────────
                _GlossIconBtn(
                  icon: Icons.tune_rounded,
                  onTap: () => context.push('/algo-config'),
                  tooltip: 'Algo Settings',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Glossy FAB
// ─────────────────────────────────────────────────────────────────────────────

/// Approximate height of the home shell's floating glass bottom navigation
/// bar (content + its own padding), used to lift floating buttons clear of
/// it on every device.
const double _kShellNavClearance = 80.0;

class _GlossyFab extends StatelessWidget {
  const _GlossyFab({required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onPressed,
      child: Container(
        height: 50,
        padding: const EdgeInsets.symmetric(horizontal: 24),
        decoration: BoxDecoration(
          gradient: _S.gradBrand,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: _S.violet.withValues(alpha: 0.45),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.20),
                borderRadius: BorderRadius.circular(7),
              ),
              child: const Icon(Icons.add_rounded, color: Colors.white, size: 16),
            ),
            const SizedBox(width: 10),
            const Text(
              'New Strategy',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 14,
                letterSpacing: 0.1,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Glossy icon button (AppBar action)
// ─────────────────────────────────────────────────────────────────────────────

class _GlossIconBtn extends StatelessWidget {
  const _GlossIconBtn({
    required this.icon,
    required this.onTap,
    this.tooltip = '',
  });
  final IconData icon;
  final VoidCallback onTap;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: _S.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _S.divider, width: 1),
            boxShadow: [
              BoxShadow(
                color: _S.violet.withValues(alpha: 0.07),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Icon(icon, color: _S.violet, size: 18),
        ),
      ),
    );
  }
}


// ─────────────────────────────────────────────────────────────────────────────
// Performance summary header — Aurora gradient surface, glossy stat chips
// ─────────────────────────────────────────────────────────────────────────────

// ─────────────────────────────────────────────────────────────────────────────
// Status filter chips row — pill shape, gradient selected state, with counts
// ─────────────────────────────────────────────────────────────────────────────

class _FilterRow extends StatelessWidget {
  const _FilterRow({
    required this.current,
    required this.onChanged,
    required this.counts,
  });
  final _StatusFilter current;
  final ValueChanged<_StatusFilter> onChanged;
  /// Map from each filter to its doc count. Chips with count == 0 are dimmed.
  final Map<_StatusFilter, int> counts;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 36,
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        scrollDirection: Axis.horizontal,
        children: _StatusFilter.values.map((f) {
          final selected = f == current;
          final count = counts[f] ?? 0;
          return GestureDetector(
            onTap: () => onChanged(f),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeInOut,
              margin: const EdgeInsets.only(right: 8),
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
              decoration: selected
                  ? BoxDecoration(
                gradient: _S.gradBrand,
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: _S.violet.withValues(alpha: 0.35),
                    blurRadius: 8,
                    offset: const Offset(0, 3),
                  ),
                ],
              )
                  : BoxDecoration(
                color: _S.surface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: _S.divider, width: 1),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    f.icon,
                    size: 11,
                    color: selected ? Colors.white : _S.t3,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    f.label,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: selected ? Colors.white : _S.t2,
                    ),
                  ),
                  const SizedBox(width: 5),
                  // Count badge
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      color: selected
                          ? Colors.white.withValues(alpha: 0.22)
                          : _S.violet.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '$count',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: selected ? Colors.white : _S.violet,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Admin strategies tab — reads from admin_strategies collection
// ─────────────────────────────────────────────────────────────────────────────

class _AdminStrategiesTab extends StatelessWidget {
  const _AdminStrategiesTab({
    required this.filter,
    required this.onFilterChanged,
    required this.onSwitchToMine,
  });

  final _StatusFilter filter;
  final ValueChanged<_StatusFilter> onFilterChanged;
  /// Called when the user wants to jump to the Mine tab after copying.
  final VoidCallback onSwitchToMine;

  @override
  Widget build(BuildContext context) {
    final adminQuery = FirebaseFirestore.instance
        .collection('admin_strategies')
        .where('is_published', isEqualTo: true)
        .orderBy('created_at', descending: true)
        .limit(50);

    final adminLimitReason =
        context.watch<EntitlementCubit>().state.adminStrategyLimitReason;

    final auth = context.read<AuthBloc>().state;
    final uid  = auth is AuthAuthenticated ? auth.uid : '';

    // Also stream the user's own strategies so we can mark already-copied ones.
    final userStratQuery = uid.isEmpty
        ? null
        : FirebaseFirestore.instance
            .collection('users')
            .doc(uid)
            .collection('strategies')
            .where('source', isEqualTo: 'admin_copy');

    return StreamBuilder<QuerySnapshot>(
      stream: adminQuery.snapshots(),
      builder: (context, adminSnap) {
        if (adminSnap.connectionState == ConnectionState.waiting) {
          return _LoadingShimmer();
        }
        if (adminSnap.hasError) {
          return const _EmptyState(
            icon: Icons.cloud_off_rounded,
            title: 'Could not load strategies',
            subtitle: 'A Firestore index may be missing.',
          );
        }
        final docs =
            (adminSnap.data?.docs ?? []).cast<QueryDocumentSnapshot>();
        if (docs.isEmpty) {
          return const _EmptyState(
            icon: Icons.business_center_outlined,
            title: 'No admin strategies yet',
            subtitle: 'The admin team will publish strategies here.',
          );
        }

        final symbols = docs
            .map((d) {
              final m = d.data() as Map<String, dynamic>;
              return (m['stock'] as Map?)?['symbol'] as String? ??
                  m['underlying'] as String? ??
                  '';
            })
            .where((s) => s.isNotEmpty)
            .toSet()
            .toList();
        context.read<LivePriceCubit>().subscribe(symbols);

        return StreamBuilder<QuerySnapshot?>(
          stream: userStratQuery?.snapshots(),
          builder: (context, userSnap) {
            // Build a set of original_ids the user already copied.
            final alreadyCopied = <String>{};
            for (final doc in userSnap.data?.docs ?? <QueryDocumentSnapshot>[]) {
              final oid = (doc.data() as Map<String, dynamic>)['original_id'];
              if (oid is String && oid.isNotEmpty) alreadyCopied.add(oid);
            }

            return Column(
              children: [
                const SizedBox(height: 10),
                if (adminLimitReason != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF7ED),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                            color: const Color(0xFFFBBF24)
                                .withValues(alpha: 0.6),
                            width: 1.5),
                      ),
                      child: Row(children: [
                        const Icon(Icons.lock_outline_rounded,
                            size: 18, color: Color(0xFFA36308)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(adminLimitReason,
                              style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF92400E),
                                  height: 1.4)),
                        ),
                      ]),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                  child: Row(children: [
                    const Expanded(
                        child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Admin strategies',
                            style: TextStyle(
                                fontSize: 22,
                                letterSpacing: -.6,
                                fontWeight: FontWeight.w800,
                                color: _S.t1)),
                        SizedBox(height: 4),
                        Text('Ready-to-use strategy templates',
                            style:
                                TextStyle(fontSize: 11, color: _S.t3)),
                      ],
                    )),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 7),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: .70),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.white),
                      ),
                      child: Text('${docs.length} strategies',
                          style: const TextStyle(
                              color: _S.t3,
                              fontSize: 10,
                              fontWeight: FontWeight.w700)),
                    ),
                  ]),
                ),
                Expanded(
                  child: ListView.separated(
                    padding: EdgeInsets.fromLTRB(16, 4, 16,
                        160 + MediaQuery.viewPaddingOf(context).bottom),
                    itemCount: docs.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 12),
                    itemBuilder: (_, i) {
                      final d   = docs[i].data() as Map<String, dynamic>;
                      final id  = docs[i].id;
                      return _AdminStrategyCard(
                        key: ValueKey(id),
                        docId:          id,
                        data:           d,
                        uid:            uid,
                        limitReason:    adminLimitReason,
                        alreadyCopied:  alreadyCopied.contains(id),
                        onCopied:       onSwitchToMine,
                      );
                    },
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Admin strategy card — shows strategy info + "Copy & Use" button
// ─────────────────────────────────────────────────────────────────────────────

class _AdminStrategyCard extends StatefulWidget {
  const _AdminStrategyCard({
    super.key,
    required this.docId,
    required this.data,
    required this.uid,
    this.limitReason,
    required this.alreadyCopied,
    required this.onCopied,
  });

  final String docId;
  final Map<String, dynamic> data;
  final String uid;
  final String? limitReason;
  /// True if the current user already has a copy of this admin strategy.
  final bool alreadyCopied;
  /// Called after a successful copy so the parent can switch to the Mine tab.
  final VoidCallback onCopied;

  @override
  State<_AdminStrategyCard> createState() => _AdminStrategyCardState();
}

class _AdminStrategyCardState extends State<_AdminStrategyCard> {
  bool _copying = false;
  /// Becomes true after a successful copy in this session (mirrors alreadyCopied
  /// for immediate local feedback before Firestore stream updates).
  bool _justCopied = false;

  bool get _isCopied => widget.alreadyCopied || _justCopied;

  Future<void> _copyAndUse() async {
    if (widget.uid.isEmpty) {
      _snack('Please sign in to copy strategies.');
      return;
    }
    if (widget.limitReason != null) {
      _snack(widget.limitReason!);
      return;
    }

    setState(() => _copying = true);
    try {
      final d = Map<String, dynamic>.from(widget.data);

      // Build the user strategy doc from the admin template
      d['source']       = 'admin_copy';
      d['original_id']  = widget.docId;
      d['user_id']      = widget.uid;
      d['status']       = 'active';
      d['is_published'] = false;
      d['auto_execute'] = false;
      d['created_at']   = FieldValue.serverTimestamp();
      d['updated_at']   = FieldValue.serverTimestamp();
      d.remove('copy_count');

      final originalName = d['name'] as String? ?? 'Strategy';
      d['name'] = '$originalName (Admin)';

      final batch = FirebaseFirestore.instance.batch();

      final userStratRef = FirebaseFirestore.instance
          .collection('users')
          .doc(widget.uid)
          .collection('strategies')
          .doc();
      batch.set(userStratRef, d);

      final adminRef = FirebaseFirestore.instance
          .collection('admin_strategies')
          .doc(widget.docId);
      batch.update(adminRef, {'copy_count': FieldValue.increment(1)});

      await batch.commit();

      if (mounted) {
        setState(() => _justCopied = true);
        await _showCopySuccessSheet(context, originalName);
      }
    } catch (e) {
      if (mounted) _snack('Copy failed: $e');
    } finally {
      if (mounted) setState(() => _copying = false);
    }
  }

  /// Bottom sheet shown after a successful copy.
  Future<void> _showCopySuccessSheet(
      BuildContext context, String strategyName) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useRootNavigator: true,
      builder: (_) => _CopySuccessSheet(
        strategyName: strategyName,
        onViewMine: () {
          Navigator.of(context, rootNavigator: true).pop();
          widget.onCopied();
        },
      ),
    );
  }

  void _snack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: _S.loss,
      behavior: SnackBarBehavior.floating,
      margin: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ));
  }

  // Each accordion is independent and starts collapsed.
  final Set<String> _passportOpen = <String>{};

  String _value(dynamic value) => value == null ? '' : value.toString().trim();

  String _first(Iterable<dynamic> values, [String fallback = '']) {
    for (final value in values) {
      final text = _value(value);
      if (text.isNotEmpty) return text;
    }
    return fallback;
  }

  Map<String, dynamic> _map(dynamic value) => value is Map
      ? <String, dynamic>{for (final e in value.entries) e.key.toString(): e.value}
      : <String, dynamic>{};

  List<Map<String, dynamic>> _rows(dynamic value) => value is List
      ? value.whereType<Map>().map(_map).toList()
      : <Map<String, dynamic>>[];

  List<String> _labels(dynamic value) => value is List
      ? value.map(_value).where((s) => s.isNotEmpty).toList()
      : <String>[];

  String _join(Iterable<dynamic> values, [String separator = ' · ']) =>
      values.map(_value).where((s) => s.isNotEmpty).join(separator);

  String _amount(dynamic value, dynamic mode) {
    final text = _value(value);
    if (text.isEmpty) return '—';
    final suffix = _value(mode);
    if (suffix == '%' || suffix.toLowerCase() == 'pct' ||
        suffix.toLowerCase() == 'percent' || suffix.isEmpty) {
      return '$text%';
    }
    return '$text $suffix';
  }

  Widget _passportLabel(String text, {bool dark = false}) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: dark ? const Color(0xFFD9F5E7) : const Color(0xFFE5F0EF),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(text, style: const TextStyle(
      color: Color(0xFF08766A), fontSize: 10, fontWeight: FontWeight.w700,
    )),
  );

  Widget _passportHeader({
    required String name,
    required String symbol,
    required String style,
    required String market,
    required String type,
    required bool options,
    required List<String> plans,
  }) {
    return ClipRect(
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: options
                ? const [Color(0xFF183C54), Color(0xFF197D80)]
                : const [Color(0xFF243F55), Color(0xFF367F8A)],
          ),
        ),
        child: Stack(
          children: [
            Positioned(
              top: -102, right: -70,
              child: IgnorePointer(
                child: Container(
                  width: 242, height: 242,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(colors: [
                      const Color(0xFF8CE8CF).withValues(alpha: .32),
                      const Color(0xFF8CE8CF).withValues(alpha: 0),
                    ]),
                    border: Border.all(color: Colors.white.withValues(alpha: .12)),
                  ),
                ),
              ),
            ),
            Positioned(
              top: -74, right: -46,
              child: IgnorePointer(
                child: Container(width: 186, height: 186,
                    decoration: BoxDecoration(shape: BoxShape.circle,
                        border: Border.all(color: Colors.white.withValues(alpha: .10)))),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                    Container(
                      width: 40, height: 40,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: .13),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.white.withValues(alpha: .35)),
                      ),
                      child: Icon(options ? Icons.bolt_rounded : Icons.show_chart_rounded,
                          color: Colors.white, size: 23),
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name, maxLines: 2, overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontSize: 15,
                                fontWeight: FontWeight.w800, letterSpacing: -.3)),
                        const SizedBox(height: 4),
                        Text(_join([symbol, type]), maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11, color: Color(0xFFD2E8E9))),
                      ],
                    )),
                    if (plans.length == 1 && plans.first.length <= 12) ...[
                      const SizedBox(width: 8),
                      _passportLabel(plans.first.toUpperCase(), dark: true),
                    ],
                  ]),
                  const SizedBox(height: 12),
                  Divider(height: 1, color: Colors.white.withValues(alpha: .24)),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(child: Text(_join([style, 'Admin strategy']),
                        style: const TextStyle(fontSize: 10.5, color: Color(0xFFD8ECEC)))),
                    if (market.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      Flexible(child: Text(market, textAlign: TextAlign.end,
                          style: const TextStyle(fontSize: 10, color: Color(0xFFD8ECEC)))),
                    ],
                  ]),
                  if (plans.isNotEmpty &&
                      !(plans.length == 1 && plans.first.length <= 12)) ...[
                    const SizedBox(height: 8),
                    Wrap(spacing: 5, runSpacing: 5,
                        children: [for (final p in plans) _passportLabel(p, dark: true)]),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _metric(String title, String value, Color color) => Expanded(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 9),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(fontSize: 10, color: _S.t3,
            fontWeight: FontWeight.w500)),
        const SizedBox(height: 5),
        Text(value, style: _S.mono(size: 17, weight: FontWeight.w800, color: color)),
      ]),
    ),
  );

  Widget _metricDivider() => Container(width: 1, height: 31,
      color: const Color(0xFFCEDFDF));

  Widget _passportMetrics(Map<String, dynamic> d) => Container(
    padding: const EdgeInsets.symmetric(vertical: 11),
    decoration: BoxDecoration(
      gradient: const LinearGradient(colors: [Color(0xFFE9F5F3), Color(0xFFF2F6FA)]),
      borderRadius: BorderRadius.circular(11),
      border: Border.all(color: const Color(0xFFE0E9EC)),
    ),
    child: Row(children: [
      _metric('Stop loss', _amount(d['sl_pct'], d['sl_mode']), _S.loss),
      _metricDivider(),
      _metric('Target', _amount(d['target_pct'], d['tgt_mode']), _S.profit),
      _metricDivider(),
      _metric('Timeframe', _first([d['timeframe']], '—'), const Color(0xFF204C65)),
    ]),
  );

  Widget _section({
    required String id,
    required String title,
    required IconData icon,
    int? count,
    required Widget Function() content,
  }) {
    final expanded = _passportOpen.contains(id);
    return Column(children: [
      Semantics(
        button: true,
        expanded: expanded,
        child: Material(
          color: expanded ? const Color(0xFFEDF6F5) : Colors.transparent,
          child: InkWell(
            onTap: () => setState(() {
              if (expanded) {
                _passportOpen.remove(id);
              } else {
                _passportOpen.add(id);
              }
            }),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 46),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                child: Row(children: [
                  Container(
                    width: 25, height: 25,
                    decoration: BoxDecoration(color: const Color(0xFFE0EFED),
                        borderRadius: BorderRadius.circular(7)),
                    child: Icon(icon, size: 15, color: _S.violet),
                  ),
                  const SizedBox(width: 9),
                  Expanded(child: Text(title, style: const TextStyle(fontSize: 12,
                      fontWeight: FontWeight.w700, color: _S.t1))),
                  if (count != null) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(color: const Color(0xFFE8F1F2),
                          borderRadius: BorderRadius.circular(5)),
                      child: Text('$count', style: const TextStyle(fontSize: 10,
                          fontWeight: FontWeight.w700, color: _S.t3)),
                    ),
                    const SizedBox(width: 8),
                  ],
                  AnimatedRotation(
                    turns: expanded ? .5 : 0,
                    duration: const Duration(milliseconds: 180),
                    child: const Icon(Icons.keyboard_arrow_down_rounded,
                        size: 19, color: Color(0xFF7898A1)),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
      AnimatedSize(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeInOutCubic,
        alignment: Alignment.topCenter,
        child: expanded
            ? Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(10, 5, 10, 10),
          color: const Color(0xFFF6FBFA),
          child: content(),
        )
            : const SizedBox(width: double.infinity, height: 0),
      ),
    ]);
  }

  String _conditionExpression(Map<String, dynamic> c) {
    final type = _value(c['lhs_type']);
    final params = _join([c['param_a'], c['param_b'], c['param_c']], ', ');
    final lhsIndicator = _first([c['indicator'], type], '—');
    final lhs = type.toLowerCase() == 'price'
        ? _first([c['lhs_price']], 'Price')
        : params.isEmpty ? lhsIndicator : '$lhsIndicator ($params)';
    final rhsIndicator = _first([c['value_b'], c['rhs_indicator']]);
    final rhsPeriod = _value(c['rhs_period']);
    final rhs = c['rhs_is_indicator'] == true
        ? _join([rhsIndicator, if (rhsPeriod.isNotEmpty) '($rhsPeriod)'], ' ')
        : _value(c['operator']).toLowerCase().contains('between')
        ? _first([_join([c['value_a'], c['value_b']], ' and ')], '—')
        : _first([c['value_a'], c['value_b']], '—');
    return _join([lhs, _first([c['operator']], '—'), rhs.isEmpty ? '—' : rhs], ' ');
  }

  Widget _conditions(List<Map<String, dynamic>> rules) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (var i = 0; i < rules.length; i++) ...[
        if (i > 0) Padding(
          padding: const EdgeInsets.only(left: 12, top: 4, bottom: 4),
          child: Row(children: [
            Container(width: 1, height: 13, color: const Color(0xFFA6CFC6)),
            const SizedBox(width: 7),
            Text(_value(rules[i]['logic']).toUpperCase(),
                style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800,
                    color: _S.violet)),
          ]),
        ),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFE0EBEC))),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text((i + 1).toString().padLeft(2, '0'),
                style: const TextStyle(fontSize: 10, color: _S.t3, fontWeight: FontWeight.w600)),
            const SizedBox(width: 9),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_conditionExpression(rules[i]), style: const TextStyle(
                  fontSize: 12, fontWeight: FontWeight.w700, color: _S.t1)),
              if (_join([rules[i]['lhs_price'], rules[i]['candle_src'],
                rules[i]['timeframe']]).isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(_join([rules[i]['lhs_price'], rules[i]['candle_src'],
                  rules[i]['timeframe']]), style: const TextStyle(fontSize: 10, color: _S.t3)),
              ],
            ])),
          ]),
        ),
      ],
    ],
  );

  String _strike(Map<String, dynamic> leg) {
    final mode = _value(leg['strike_mode']);
    if (mode.toUpperCase() == 'ATM+N') {
      final n = num.tryParse(_value(leg['strike_n']));
      if (n == null) return mode;
      if (n == 0) return 'ATM';
      return n > 0 ? 'ATM + $n' : 'ATM − ${n.abs()}';
    }
    if (mode.toLowerCase().contains('delta')) {
      return _join([mode, leg['delta']], ' ');
    }
    return _join([mode, _first([leg['strike_price'], leg['strike']])], ' ');
  }

  Widget _optionLegs(List<Map<String, dynamic>> legs, Map<String, dynamic> d) =>
      Column(children: [
        for (var i = 0; i < legs.length; i++) ...[
          if (i > 0) const Divider(height: 1, color: Color(0xFFE0EAEC)),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Row(children: [
              Container(
                constraints: const BoxConstraints(minWidth: 42),
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                decoration: BoxDecoration(
                  color: _value(legs[i]['side']).toLowerCase() == 'buy' ? _S.profitBg
                      : _value(legs[i]['side']).toLowerCase() == 'sell' ? _S.lossBg
                      : _S.surface2,
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(_first([legs[i]['side']], '—').toUpperCase(),
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800,
                        color: _value(legs[i]['side']).toLowerCase() == 'buy' ? _S.profit
                            : _value(legs[i]['side']).toLowerCase() == 'sell' ? _S.loss
                            : _S.t3)),
              ),
              const SizedBox(width: 9),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_join([legs[i]['option_type'], _strike(legs[i])]),
                    style: const TextStyle(fontSize: 12, color: _S.t1, fontWeight: FontWeight.w700)),
                const SizedBox(height: 3),
                Text(_first([
                  if (legs[i]['use_setup_expiry'] == true) d['expiry'],
                  legs[i]['expiry'],
                ]), style: const TextStyle(fontSize: 10, color: _S.t3)),
              ])),
              if (_value(legs[i]['quantity']).isNotEmpty) ...[
                const SizedBox(width: 6),
                Text('Qty ${legs[i]['quantity']}', style: const TextStyle(
                    fontSize: 11, color: _S.t2, fontWeight: FontWeight.w700)),
              ],
            ]),
          ),
        ],
      ]);

  Map<String, String> _execution(Map<String, dynamic> d) {
    final trade = _map(d['trade']);
    final result = <String, String>{};
    void add(String label, dynamic value) {
      final text = _value(value);
      if (text.isNotEmpty) result[label] = text;
    }
    add('Action', trade['action']);
    add('Order type', _first([trade['order_type'], d['order_type']]));
    add('Product', _first([trade['product_type'], d['product_type']]));
    add('Expiry', d['expiry']);
    if (_value(d['lots']).isNotEmpty) add('Lots', d['lots']);
    if (_value(d['shares']).isNotEmpty) add('Shares', d['shares']);
    add('Lot size', d['lot_size']);
    add('Entry type', d['entry_condition_type']);
    if (d['entry_condition_type'] != 'at_market') add('Entry price', d['entry_condition_price']);
    if (d['trailing_sl'] == true) {
      add('Trailing SL', _value(d['trailing_sl_value']).isEmpty
          ? 'Enabled' : _amount(d['trailing_sl_value'], d['trailing_sl_mode']));
    }
    return result;
  }

  Widget _settingGrid(Map<String, String> values) => LayoutBuilder(
    builder: (context, constraints) => Wrap(
      spacing: 7, runSpacing: 7,
      children: [
        for (final entry in values.entries)
          Container(
            width: constraints.maxWidth < 200
                ? constraints.maxWidth : (constraints.maxWidth - 7) / 2,
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(color: Colors.white,
                border: Border.all(color: const Color(0xFFE1EAEB)),
                borderRadius: BorderRadius.circular(8)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(entry.key, style: const TextStyle(fontSize: 10, color: _S.t3)),
              const SizedBox(height: 4),
              Text(entry.value, style: const TextStyle(fontSize: 12, color: _S.t1,
                  fontWeight: FontWeight.w700)),
            ]),
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final stock = _map(d['stock']);
    final type = _first([d['strategy_type']], 'options');
    final options = type.toLowerCase() == 'options';
    final symbol = options
        ? _first([d['underlying'], stock['symbol']], '—')
        : _first([d['stock_name'], d['underlying'], stock['symbol'], stock['name']], '—');
    final entry = _rows(d['entry_conditions']);
    final exit = _rows(d['exit_conditions']);
    final legs = _rows(d['legs']);
    final settings = _execution(d);
    final tags = _labels(d['tags']);
    final confidence = _value(d['confidence']);
    final description = _first([d['description'], d['body']]);
    final copies = (d['copy_count'] as num?)?.toInt() ?? 0;
    final sections = <Widget>[
      if (entry.isNotEmpty) _section(
          id: 'entry', title: 'Entry conditions', icon: Icons.rule_rounded,
          count: entry.length, content: () => _conditions(entry)),
      if (exit.isNotEmpty) _section(
          id: 'exit', title: 'Exit conditions', icon: Icons.exit_to_app_rounded,
          count: exit.length, content: () => _conditions(exit)),
      if (legs.isNotEmpty) _section(
          id: 'legs', title: 'Option legs', icon: Icons.layers_rounded,
          count: legs.length, content: () => _optionLegs(legs, d)),
      if (settings.isNotEmpty) _section(
          id: 'execution', title: 'Execution setup', icon: Icons.tune_rounded,
          content: () => _settingGrid(settings)),
      if (tags.isNotEmpty || confidence.isNotEmpty) _section(
          id: 'info', title: 'Strategy information', icon: Icons.info_outline_rounded,
          content: () => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (confidence.isNotEmpty)
              Text('Confidence: $confidence', style: const TextStyle(
                  color: _S.t2, fontSize: 11, fontWeight: FontWeight.w600)),
            if (tags.isNotEmpty) ...[
              const SizedBox(height: 5),
              Wrap(spacing: 5, runSpacing: 5,
                  children: [for (final tag in tags) _passportLabel('#$tag')]),
            ],
          ])),
    ];

    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: .90),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white),
        boxShadow: const [BoxShadow(color: Color(0x10234457),
            blurRadius: 18, offset: Offset(0, 6))],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _passportHeader(
              name: _first([d['name']], 'Unnamed strategy'),
              symbol: symbol, style: _value(d['strategy_style']),
              market: _value(d['market']), type: options ? 'Options' :
            (type.toLowerCase() == 'stocks' ? 'Equity' : type),
              options: options, plans: _labels(d['plan_ids']),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (description.isNotEmpty) ...[
                  Text(description, style: const TextStyle(fontSize: 12,
                      color: _S.t2, height: 1.45)),
                  const SizedBox(height: 11),
                ],
                _passportMetrics(d),
                if (sections.isNotEmpty) ...[
                  const SizedBox(height: 11),
                  Container(
                    decoration: BoxDecoration(
                        border: Border.all(color: const Color(0xFFDCE7E9)),
                        borderRadius: BorderRadius.circular(11)),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Column(children: [
                        for (var i = 0; i < sections.length; i++) ...[
                          if (i > 0) const Divider(height: 1, color: Color(0xFFDCE7E9)),
                          sections[i],
                        ],
                      ]),
                    ),
                  ),
                ],
                const SizedBox(height: 11),
                Row(children: [
                  Expanded(child: Row(children: [
                    const Icon(Icons.copy_outlined, size: 14, color: _S.t3),
                    const SizedBox(width: 5),
                    Flexible(child: Text('$copies copies', style: const TextStyle(
                        fontSize: 11, color: _S.t3))),
                  ])),
                  const SizedBox(width: 8),
                  // ── Already-copied badge ───────────────────────────────
                  if (_isCopied)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 11),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE0F3EB),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                            color: const Color(0xFF087F59).withValues(alpha: 0.35)),
                      ),
                      child: const Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.check_circle_rounded,
                            size: 15, color: Color(0xFF087F59)),
                        SizedBox(width: 6),
                        Text('Copied',
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF087F59))),
                      ]),
                    )
                  else
                    // ── Copy & Use button ────────────────────────────────
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: _copying
                            ? null
                            : const LinearGradient(
                                colors: [Color(0xFF19596B), Color(0xFF0D8C82)]),
                        color: _copying ? const Color(0xFFDCE9EA) : null,
                        borderRadius: BorderRadius.circular(10),
                        boxShadow: _copying
                            ? []
                            : const [
                                BoxShadow(
                                    color: Color(0x24157A75),
                                    blurRadius: 8,
                                    offset: Offset(0, 3))
                              ],
                      ),
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: _copying ? null : _copyAndUse,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 44),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 13, vertical: 11),
                              child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                        widget.limitReason != null
                                            ? Icons.lock_outline_rounded
                                            : _copying
                                                ? Icons.hourglass_top_rounded
                                                : Icons.copy_all_rounded,
                                        size: 15,
                                        color: _copying ? _S.t3 : Colors.white),
                                    const SizedBox(width: 6),
                                    Text(
                                        _copying ? 'Copying…' : 'Copy & Use',
                                        style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: _copying
                                                ? _S.t3
                                                : Colors.white)),
                                    if (!_copying) ...[
                                      const SizedBox(width: 6),
                                      const Icon(Icons.north_east_rounded,
                                          size: 12, color: Colors.white),
                                    ],
                                  ]),
                            ),
                          ),
                        ),
                      ),
                    ),
                ]),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Copy success bottom sheet
// ─────────────────────────────────────────────────────────────────────────────

class _CopySuccessSheet extends StatefulWidget {
  const _CopySuccessSheet({
    required this.strategyName,
    required this.onViewMine,
  });
  final String strategyName;
  final VoidCallback onViewMine;

  @override
  State<_CopySuccessSheet> createState() => _CopySuccessSheetState();
}

class _CopySuccessSheetState extends State<_CopySuccessSheet>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _scale;
  late final Animation<double> _fade;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 480));
    _scale = CurvedAnimation(parent: _ctrl, curve: Curves.elasticOut);
    _fade  = CurvedAnimation(parent: _ctrl, curve: Curves.easeOut);
    _ctrl.forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      padding: EdgeInsets.fromLTRB(24, 28, 24, 20 + bottom),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [
          BoxShadow(
              color: Color(0x1A14253C), blurRadius: 32, offset: Offset(0, -4)),
        ],
      ),
      child: FadeTransition(
        opacity: _fade,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // ── Animated checkmark ─────────────────────────────────────
            ScaleTransition(
              scale: _scale,
              child: Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  gradient: _S.gradProfit,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                        color: _S.profit.withValues(alpha: 0.35),
                        blurRadius: 20,
                        offset: const Offset(0, 6)),
                  ],
                ),
                child: const Icon(Icons.check_rounded,
                    color: Colors.white, size: 36),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'Strategy copied!',
              style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: _S.t1,
                  letterSpacing: -.4),
            ),
            const SizedBox(height: 8),
            Text(
              '"${widget.strategyName} (Admin)" has been added to your strategies.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: _S.t2, height: 1.4),
            ),
            const SizedBox(height: 24),
            // ── View in My Strategies ────────────────────────────────
            SizedBox(
              width: double.infinity,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: _S.gradBrand,
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [
                    BoxShadow(
                        color: _S.violet.withValues(alpha: 0.35),
                        blurRadius: 12,
                        offset: const Offset(0, 4)),
                  ],
                ),
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: widget.onViewMine,
                    child: const Padding(
                      padding: EdgeInsets.symmetric(vertical: 15),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.folder_open_rounded,
                              color: Colors.white, size: 18),
                          SizedBox(width: 8),
                          Text('View in My Strategies',
                              style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            // ── Dismiss ───────────────────────────────────────────────
            SizedBox(
              width: double.infinity,
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                ),
                child: const Text('Done',
                    style: TextStyle(
                        color: _S.t2,
                        fontWeight: FontWeight.w600,
                        fontSize: 14)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// Small chip widget used by _AdminStrategyCard
class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.icon,
    this.color,
    this.bgColor,
  });
  final String label;
  final IconData icon;
  final Color? color;
  final Color? bgColor;

  @override
  Widget build(BuildContext context) {
    final fg = color ?? _S.t2;
    final bg = bgColor ?? _S.surface2;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _S.divider),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 10, color: fg),
          const SizedBox(width: 4),
          Text(label, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: fg)),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// My strategies tab
// ─────────────────────────────────────────────────────────────────────────────

class _MyStrategiesTab extends StatelessWidget {
  const _MyStrategiesTab(
      {required this.uid,
        required this.filter,
        required this.onFilterChanged});

  final String uid;
  final _StatusFilter filter;
  final ValueChanged<_StatusFilter> onFilterChanged;

  @override
  Widget build(BuildContext context) {
    if (uid.isEmpty) {
      return const _EmptyState(
        icon: Icons.lock_outline_rounded,
        title: 'Not logged in',
        subtitle: 'Sign in to see your strategies.',
      );
    }

    final query = FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('strategies')
        .orderBy('created_at', descending: true);

    return StreamBuilder<QuerySnapshot>(
      stream: query.snapshots(),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return _LoadingShimmer();
        }

        final docs = (snap.data?.docs ?? []).cast<QueryDocumentSnapshot>();

        if (docs.isEmpty) {
          return _EmptyState(
            icon: Icons.edit_note_rounded,
            title: 'No strategies yet',
            subtitle: 'Build your first strategy — or seed a prebuilt one to get started.',
            cta: 'Create strategy',
            onCta: () => context.push('/create-strategy'),
            onSeed: () => _showSeedSheet(context, uid),
          );
        }

        final symbols = docs
            .map((d) {
          final m = d.data() as Map<String, dynamic>;
          return (m['stock'] as Map?)?['symbol'] as String? ?? '';
        })
            .where((s) => s.isNotEmpty)
            .toSet()
            .toList();
        context.read<LivePriceCubit>().subscribe(symbols);

        final filtered = _applyFilter(docs, filter);
        final counts = _buildCounts(docs);

        return CustomScrollView(
          slivers: [
            const SliverToBoxAdapter(child: SizedBox(height: 10)),
            SliverToBoxAdapter(
              child: _FilterRow(
                current: filter,
                onChanged: onFilterChanged,
                counts: counts,
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 6)),
            filtered.isEmpty
                ? const SliverFillRemaining(
              child: _EmptyState(
                icon: Icons.filter_list_rounded,
                title: 'No strategies match',
                subtitle: 'Try a different filter.',
              ),
            )
                : SliverPadding(
              padding: EdgeInsets.fromLTRB(16, 4, 16, 160 + MediaQuery.viewPaddingOf(context).bottom),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                      (ctx, i) {
                    final d =
                    filtered[i].data() as Map<String, dynamic>;
                    return Padding(
                      padding: EdgeInsets.only(
                          bottom: i < filtered.length - 1 ? 12 : 0),
                      child: _StrategyCard.fromFirestore(
                        d,
                        filtered[i].id,
                        isOwn: true,
                        uid: uid,
                      ),
                    );
                  },
                  childCount: filtered.length,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

// Apply status filter to docs list
List<QueryDocumentSnapshot> _applyFilter(
    List<QueryDocumentSnapshot> docs, _StatusFilter filter) {
  if (filter == _StatusFilter.all) return docs;
  return docs.where((doc) {
    final d = doc.data() as Map<String, dynamic>;
    final status = d['status'] as String? ?? 'live';
    switch (filter) {
      case _StatusFilter.live:
        return status == 'live' || status == 'in_position';
      case _StatusFilter.watching:
        return status == 'watching' || status == 'order_rejected';
      case _StatusFilter.drafts:
        return status == 'active';
      case _StatusFilter.closed:
        return status == 'closed' ||
            status == 'target_hit' ||
            status == 'sl_hit' ||
            status == 'hit_target' ||
            status == 'stoploss_hit';
      case _StatusFilter.all:
        return true;
    }
  }).toList();
}

/// Builds a count map for every filter value given a list of docs.
Map<_StatusFilter, int> _buildCounts(List<QueryDocumentSnapshot> docs) {
  final m = <_StatusFilter, int>{for (final f in _StatusFilter.values) f: 0};
  for (final doc in docs) {
    final status = (doc.data() as Map<String, dynamic>)['status'] as String? ?? 'live';
    m[_StatusFilter.all] = (m[_StatusFilter.all] ?? 0) + 1;
    if (status == 'live' || status == 'in_position') {
      m[_StatusFilter.live] = (m[_StatusFilter.live] ?? 0) + 1;
    } else if (status == 'watching' || status == 'order_rejected') {
      m[_StatusFilter.watching] = (m[_StatusFilter.watching] ?? 0) + 1;
    } else if (status == 'active') {
      m[_StatusFilter.drafts] = (m[_StatusFilter.drafts] ?? 0) + 1;
    } else if (status == 'closed' || status == 'target_hit' ||
        status == 'sl_hit' || status == 'hit_target' || status == 'stoploss_hit') {
      m[_StatusFilter.closed] = (m[_StatusFilter.closed] ?? 0) + 1;
    }
  }
  return m;
}

// ─────────────────────────────────────────────────────────────────────────────
// STRATEGY CARD — Glossy, chip-rich, gradient-accented
// ─────────────────────────────────────────────────────────────────────────────

class _StrategyCard extends StatelessWidget {
  const _StrategyCard({
    required this.docId,
    required this.label,
    required this.symbol,
    required this.category,
    required this.type,
    required this.action,
    required this.entry,
    required this.target,
    required this.sl,
    required this.duration,
    required this.badge,
    required this.status,
    required this.isOwn,
    required this.dropEnabled,
    required this.isPublished,
    required this.confidence,
    required this.tags,
    required this.quantity,
    this.uid,
    this.description = '',
    this.target2 = 0,
    this.orderType = 'LIMIT',
    this.execMode = 'immediate',
    this.trailingSL = false,
    this.trailingSLMode = 'points',
    this.trailingSLValue = 0,
    this.autoExecute = false,
    this.sizeMode = 'qty',
    this.bracketOrder = false,
    this.rawData = const {},
    this.paperTrade = false,
    this.productType = 'CNC',
    this.validity = 'DAY',
    this.validTill,
    this.deployedAt,
  });

  final String docId;
  final String label;
  final String symbol;
  final String category;
  final String type;
  final String action;
  final double entry;
  final double target;
  final double sl;
  final String duration;
  final String badge;
  final String status;
  final bool isOwn;
  final bool dropEnabled;
  final bool isPublished;
  final String confidence;
  final List<String> tags;
  final int quantity;
  final String? uid;
  final String description;
  final double target2;
  final String orderType;
  final String execMode;
  final bool trailingSL;
  final String trailingSLMode;
  final double trailingSLValue;
  final bool autoExecute;
  final String sizeMode;
  final bool bracketOrder;
  final Map<String, dynamic> rawData;
  final bool paperTrade;
  final String productType;
  final String validity;
  final DateTime? validTill;
  final DateTime? deployedAt;

  factory _StrategyCard.fromFirestore(
      Map<String, dynamic> d, String docId,
      {required bool isOwn, String? uid}) {
    final stock    = d['stock']    as Map? ?? {};
    final trade    = d['trade']    as Map? ?? {};
    final analysis = d['analysis'] as Map? ?? {};
    final meta     = d['meta']     as Map? ?? {};
    return _StrategyCard(
      docId:       docId,
      label:       stock['name']    as String? ?? d['title'] as String? ?? '—',
      symbol:      stock['symbol']  as String? ?? '',
      category:    d['category']    as String? ?? 'stocks',
      type:        d['type']        as String? ?? '',
      action:      trade['action']  as String? ?? 'BUY',
      entry:       (trade['entry_price']   as num?)?.toDouble() ?? 0,
      target:      (analysis['target']     as num?)?.toDouble() ?? 0,
      target2:     (analysis['target2']    as num?)?.toDouble() ?? 0,
      sl:          (analysis['stoploss']   as num?)?.toDouble() ?? 0,
      duration:    analysis['duration']    as String? ?? '',
      badge:       meta['badge']    as String? ?? d['badge'] as String? ?? '',
      status:      d['status']      as String? ?? 'live',
      isOwn:       isOwn,
      dropEnabled: d['drop_enabled']  as bool?   ?? false,
      isPublished: d['is_published']  as bool?   ?? true,
      confidence:  d['confidence']    as String? ?? '',
      tags:        List<String>.from(d['tags'] as List? ?? []),
      quantity:    (d['quantity']     as num?)?.toInt() ?? 1,
      uid:         uid,
      description: d['body'] as String? ?? d['notes'] as String? ?? '',
      orderType:       (trade['order_type']      as String? ?? 'LIMIT').toUpperCase(),
      execMode:        d['execution_mode']        as String? ?? 'immediate',
      trailingSL:      d['trailing_sl_enabled']   as bool?   ?? false,
      trailingSLMode:  d['trailing_sl_mode']       as String? ?? 'points',
      trailingSLValue: (d['trailing_sl_value']    as num?)?.toDouble() ?? 0,
      autoExecute:     d['auto_execute']           as bool?   ?? false,
      sizeMode:        d['position_size_mode']     as String? ?? 'qty',
      bracketOrder:    d['bracket_order']          as bool?   ?? false,
      rawData:         d,
      paperTrade:      d['paper_trade']             as bool?   ?? false,
      productType: (d['product_type'] as String? ?? 'CNC').toUpperCase(),
      validity:    (d['validity']     as String? ?? 'DAY').toUpperCase(),
      validTill: () {
        final v = d['valid_till'];
        if (v is Timestamp) return v.toDate();
        if (v is String) return DateTime.tryParse(v);
        return null;
      }(),
      deployedAt: () {
        final v = d['deployed_at'];
        if (v is Timestamp) return v.toDate();
        if (v is String) return DateTime.tryParse(v);
        return null;
      }(),
    );
  }

  // ── Derived state helpers ────────────────────────────────────────────────

  bool get _isDraft => status == 'active';
  bool get _isClosed => status == 'closed' ||
      status == 'target_hit' ||
      status == 'sl_hit' ||
      status == 'hit_target' ||
      status == 'stoploss_hit';
  bool get _isWatching       => status == 'watching';
  bool get _isInPosition     => status == 'in_position';
  bool get _isOrderRejected  => status == 'order_rejected';

  Color get _statusColor {
    if (dropEnabled && !isPublished && status == 'watching') return _S.warning;
    switch (status) {
      case 'active':          return _S.t3;
      case 'watching':        return _S.warning;
      case 'in_position':     return _S.info;
      case 'target_hit':      return _S.profit;
      case 'sl_hit':          return _S.loss;
      case 'closed':          return _S.t3;
      case 'order_rejected':  return _S.loss;
      default:                return _S.violet;
    }
  }

  Gradient get _statusGradient {
    if (dropEnabled && !isPublished && status == 'watching') return _S.gradWarning;
    switch (status) {
      case 'in_position':     return _S.gradInfo;
      case 'target_hit':      return _S.gradProfit;
      case 'sl_hit':          return _S.gradLoss;
      case 'watching':        return _S.gradWarning;
      case 'order_rejected':  return _S.gradLoss;
      default:                return _S.gradBrand;
    }
  }

  String get _statusLabel {
    switch (status) {
      case 'active':          return 'Draft';
      case 'watching':        return 'Watching';
      case 'in_position':     return 'In Position';
      case 'hit_target':
      case 'target_hit':      return 'Target Hit ✓';
      case 'stoploss_hit':
      case 'sl_hit':          return 'SL Hit';
      case 'closed':          return 'Closed';
      case 'order_rejected':  return '⚠ Order Rejected';
      default:                return 'Live';
    }
  }

  static Color _catColor(String cat) {
    switch (cat) {
      case 'options':   return _S.violet;
      case 'futures':   return _S.info;
      case 'commodity': return _S.warning;
      case 'forex':     return _S.profit;
      default:          return _S.violet;
    }
  }

  static String _catIcon(String cat) {
    switch (cat) {
      case 'options':   return '⚡';
      case 'futures':   return '🔮';
      case 'commodity': return '🌾';
      case 'forex':     return '💱';
      default:          return '📈';
    }
  }

  // ── Delete & backtest ────────────────────────────────────────────────────

  Future<void> _delete(BuildContext context) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _S.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Delete strategy?',
            style: TextStyle(fontWeight: FontWeight.w800, color: _S.t1)),
        content: Text('This will permanently remove "$label".',
            style: const TextStyle(color: _S.t2)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel', style: TextStyle(color: _S.t2))),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete',
                style: TextStyle(color: _S.loss, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
    if (confirm != true || uid == null) return;
    await FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('strategies')
        .doc(docId)
        .delete();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('"$label" deleted'),
        backgroundColor: _S.loss,
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ));
    }
  }

  void _backtest(BuildContext context) {
    if (uid == null) return;
    final stock    = rawData['stock'] as Map? ?? {};
    final trade    = rawData['trade'] as Map? ?? {};
    final analysis = rawData['analysis'] as Map? ?? {};
    final sym      = stock['symbol'] as String? ?? 'NIFTY';
    final tf       = analysis['timeframe'] as String?
        ?? trade['timeframe'] as String? ?? '15m';
    final entryVal = (trade['entry']  as num?)?.toDouble() ?? 0;
    final slVal    = (trade['sl']     as num?)?.toDouble() ?? 0;
    final tgtVal   = (trade['target'] as num?)?.toDouble() ?? 0;
    final slPct    = entryVal > 0 && slVal  > 0
        ? ((entryVal - slVal).abs() / entryVal * 100).toStringAsFixed(1) : '50';
    final tgtPct   = entryVal > 0 && tgtVal > 0
        ? ((tgtVal - entryVal).abs() / entryVal * 100).toStringAsFixed(1) : '100';
    final act      = (trade['action'] as String? ?? 'BUY').toUpperCase();
    final shares   = (trade['quantity'] as num?)?.toInt() ?? 10;
    final payload  = <String, dynamic>{
      'underlying': sym, 'timeframe': tf, 'slPct': slPct, 'tgtPct': tgtPct,
      'action': act, 'shares': shares,
      'entryConds': rawData['entry_conditions'] as List<dynamic>? ?? [],
      'exitConds':  rawData['exit_conditions']  as List<dynamic>? ?? [],
      if ((rawData['legs'] as List<dynamic>? ?? []).isNotEmpty)
        'legs': rawData['legs'],
    };
    showBacktestSheet(context,
        strategyName: label,
        payload:      payload,
        initialRange: rawData['backtest_range'] as String? ?? '3 Months');
  }

  /// One-tap recovery for order_rejected strategies: clear the failure
  /// stamps and hand the strategy back to the engine as watching.
  Future<void> _redeploy(BuildContext context) async {
    if (uid == null || docId.isEmpty) return;
    try {
      await FirebaseFirestore.instance
          .collection('users').doc(uid)
          .collection('strategies').doc(docId)
          .update({
        'status':                 'watching',
        'auto_execute':           true,
        'deployed_at':            FieldValue.serverTimestamp(),
        'last_rejection_reason':  FieldValue.delete(),
        'last_rejected_order_id': FieldValue.delete(),
        'last_rejected_at':       FieldValue.delete(),
        'meta.updated_at':        FieldValue.serverTimestamp(),
      });
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: const Text('Strategy redeployed — engine is watching.'),
          backgroundColor: _S.profit,
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.all(16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ));
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Redeploy failed: $e'),
          backgroundColor: _S.loss,
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.all(16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ));
      }
    }
  }

  Future<void> _deploy(BuildContext context) async {
    if (uid == null || docId.isEmpty) return;

    // ── Subscription limit gates ─────────────────────────────────────────────
    final ent = context.read<EntitlementCubit>().state;
    final isPaper = (rawData['paper_trade'] as bool? ?? false);
    final isAdminSource = (rawData['source'] as String? ?? 'user') == 'admin';

    // Admin-sourced strategies copy from algo_signals into user's collection;
    // they count against adminStrategies, not liveDeployments.
    final String? reason = isAdminSource
        ? ent.adminStrategyLimitReason
        : ent.deployLimitReason(paper: isPaper);

    if (reason != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(reason),
        backgroundColor: _S.loss,
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ));
      return;
    }

    // ── Duration picker bottom sheet ─────────────────────────────────────────
    final navBarBottomInset =
        _kShellNavClearance + MediaQuery.viewPaddingOf(context).bottom;
    final chosen = await showModalBottomSheet<_DeployDuration>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => _DeployDurationSheet(extraBottomPad: navBarBottomInset),
    );
    if (chosen == null || !context.mounted) return;

    // Resolve valid_till from chosen duration
    Timestamp? validTillTs;
    if (chosen.duration != 'forever') {
      DateTime exp;
      switch (chosen.duration) {
        case 'today':
          final nowIst = DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30));
          final eod = DateTime(nowIst.year, nowIst.month, nowIst.day, 23, 59, 0);
          exp = eod.subtract(const Duration(hours: 5, minutes: 30));
        case '1w':
          exp = DateTime.now().toUtc().add(const Duration(days: 7));
        case '30d':
          exp = DateTime.now().toUtc().add(const Duration(days: 30));
        default:
          exp = chosen.customDate?.toUtc() ?? DateTime.now().toUtc().add(const Duration(days: 7));
      }
      validTillTs = Timestamp.fromDate(exp);
    }

    try {
      await FirebaseFirestore.instance
          .collection('users').doc(uid)
          .collection('strategies').doc(docId)
          .update({
        'status':            'watching',
        'auto_execute':      true,
        'deployed_at':       FieldValue.serverTimestamp(),
        'deploy_duration':   chosen.duration,
        if (validTillTs != null) 'valid_till': validTillTs,
        'meta.updated_at':   FieldValue.serverTimestamp(),
      });
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: const Row(children: [
            Icon(Icons.rocket_launch_rounded, color: Colors.white, size: 18),
            SizedBox(width: 10),
            Text('Strategy deployed!'),
          ]),
          backgroundColor: _S.profit,
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.all(16),
          shape:
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ));
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Deploy failed: $e'),
          backgroundColor: _S.loss,
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.all(16),
          shape:
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ));
      }
    }
  }

  /// Cancel watching (reverts to draft) or close if in-position.
  Future<void> _cancelOrClose(BuildContext context) async {
    if (uid == null || docId.isEmpty) return;

    if (_isWatching) {
      // Not yet in a position — safe to revert to draft without an exit price.
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: _S.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Text('Cancel watching?',
              style: TextStyle(fontWeight: FontWeight.w800, color: _S.t1)),
          content: const Text(
              'The engine will stop monitoring this strategy and it will return to draft status.',
              style: TextStyle(color: _S.t2)),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Keep watching', style: TextStyle(color: _S.t2))),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Cancel watch',
                  style: TextStyle(color: _S.warning, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      );
      if (confirm != true) return;
      try {
        await FirebaseFirestore.instance
            .collection('users').doc(uid)
            .collection('strategies').doc(docId)
            .update({
          'status':          'active',
          'auto_execute':    false,
          'meta.updated_at': FieldValue.serverTimestamp(),
        });
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: const Row(children: [
              Icon(Icons.pause_circle_outline_rounded, color: Colors.white, size: 18),
              SizedBox(width: 10),
              Text('Watch cancelled — strategy back in drafts.'),
            ]),
            backgroundColor: _S.warning,
            behavior: SnackBarBehavior.floating,
            margin: const EdgeInsets.all(16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ));
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Failed: $e'),
            backgroundColor: _S.loss,
            behavior: SnackBarBehavior.floating,
            margin: const EdgeInsets.all(16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ));
        }
      }
      return;
    }

    // In-position — confirm close, write status=closed.
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _S.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Stop & close position?',
            style: TextStyle(fontWeight: FontWeight.w800, color: _S.t1)),
        content: const Text(
            'This will mark the strategy as closed. The engine will stop monitoring it.',
            style: TextStyle(color: _S.t2)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Keep running', style: TextStyle(color: _S.t2))),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Stop & close',
                style: TextStyle(color: _S.loss, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      await FirebaseFirestore.instance
          .collection('users').doc(uid)
          .collection('strategies').doc(docId)
          .update({
        'status':          'closed',
        'exited_at':       FieldValue.serverTimestamp(),
        'meta.updated_at': FieldValue.serverTimestamp(),
      });
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: const Row(children: [
            Icon(Icons.check_circle_outline_rounded, color: Colors.white, size: 18),
            SizedBox(width: 10),
            Text('Position closed.'),
          ]),
          backgroundColor: _S.t2,
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.all(16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ));
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Failed: $e'),
          backgroundColor: _S.loss,
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.all(16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ));
      }
    }
  }

  // ── Build ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<LivePriceCubit, LivePriceState>(
      buildWhen: (prev, curr) =>
      prev.prices[symbol]?.ltp != curr.prices[symbol]?.ltp,
      builder: (context, priceState) {
        final ltp = priceState.prices[symbol]?.ltp ??
            (_isClosed
                ? entry
                : LivePriceService.instance.getPrice(symbol)?.ltp ?? entry);

        final isBuy    = action.toUpperCase() == 'BUY';
        // For closed strategies, prefer the engine-stamped realised P&L so the
        // card shows actual exit numbers rather than live-price math vs entry.
        final realisedPnlRs  = (rawData['realised_pnl_rs']  as num?)?.toDouble();
        final realisedPnlPct = (rawData['realised_pnl_pct'] as num?)?.toDouble();
        final double gainPct;
        final double gainRs;
        if (_isClosed && realisedPnlRs != null) {
          gainRs  = realisedPnlRs;
          gainPct = realisedPnlPct ?? (entry > 0 ? (gainRs / (entry * quantity)) * 100 : 0.0);
        } else {
          gainPct = entry > 0
              ? (isBuy ? ((ltp - entry) / entry) * 100 : ((entry - ltp) / entry) * 100)
              : 0.0;
          gainRs = entry > 0 ? (gainPct / 100) * entry * quantity : 0.0;
        }
        return GestureDetector(
          onTap: () => context.push('/strategy-detail', extra: _detailPayload()),
          child: _TradeFlowCard(
            onOpen: () => context.push('/strategy-detail', extra: _detailPayload()),
            configuration: {
              'Order Type': orderType, 'Product Type': productType,
              'Execution': autoExecute ? 'Automatic' : 'Manual',
              'Trailing SL': trailingSL ? 'Enabled' : 'Disabled',
              'Target 2': target2 > 0 ? '₹${target2.toStringAsFixed(2)}' : '—',
              'Validity': validity,
            },
            key: ValueKey(docId),
            name: label, symbol: symbol, category: category, type: type,
            status: _statusLabel, statusColor: _statusColor,
            isBuy: isBuy, quantity: quantity, paperTrade: paperTrade,
            entry: entry, sl: sl, target: target,
            price: _isClosed ? (rawData['exit_ltp'] as num?)?.toDouble() : ltp,
            isClosed: _isClosed,
            pnl: _isClosed ? realisedPnlRs : (_isInPosition ? gainRs : null),
            pnlPct: _isClosed ? (realisedPnlRs != null ? gainPct : realisedPnlPct) : (_isInPosition ? gainPct : null),
            primaryLabel: isOwn && uid != null ? (_isDraft ? 'Deploy Strategy' : _isWatching ? 'Cancel Watch' : _isInPosition ? 'Stop & Close' : _isOrderRejected ? 'Redeploy' : null) : null,
            primaryColor: _isInPosition || _isOrderRejected ? _S.loss : _isWatching ? _S.warning : _S.violet,
            onPrimary: () { if (_isDraft) { _deploy(context); } else if (_isOrderRejected) { _redeploy(context); } else if (_isWatching || _isInPosition) { _cancelOrClose(context); } },
            rejection: _isOrderRejected ? rawData['last_rejection_reason'] as String? ?? '' : null,
            details: [
              if (duration.isNotEmpty) duration,
              if (_watchingSinceLabel() != null) _watchingSinceLabel()!,
              if (_expiryLabel() != null) _expiryLabel()!,
              if (_rrValue() != null) 'R:R ${_rrValue()!.toStringAsFixed(1)}x',
              orderType, productType,
              if (confidence.isNotEmpty) 'Confidence: $confidence',
              if (badge.isNotEmpty) badge,
              ...tags,
            ],
            payoff: category == 'options' ? _GlossyPayoffCard(rawData: rawData) : null,
            actions: isOwn && uid != null ? {
              if (!_isWatching) 'Backtest': () => _backtest(context),
              if (!_isInPosition) 'Edit': () => context.push('/create-strategy', extra: {
                'editDocId': docId, 'editUid': uid, 'prefill': rawData,
              }),
              'Delete': () => _delete(context),
            } : const {},
          ),
        );
      },
    );
  }

  Map<String, dynamic> _detailPayload() => {
    'docId': docId,
    'uid': uid ?? '',
    'isOwn': isOwn,
    'data': {
      'label': label, 'symbol': symbol, 'category': category,
      'type': type, 'action': action, 'entry': entry,
      'target': target, 'target2': target2, 'sl': sl,
      'duration': duration, 'badge': badge, 'status': status,
      'dropEnabled': dropEnabled, 'isPublished': isPublished,
      'confidence': confidence, 'tags': tags, 'quantity': quantity,
      'description': description,
      'orderType': orderType, 'execMode': execMode,
      'trailingSL': trailingSL, 'trailingSLMode': trailingSLMode,
      'trailingSLValue': trailingSLValue,
      'autoExecute': autoExecute, 'sizeMode': sizeMode,
      'bracketOrder': bracketOrder, 'paper_trade': paperTrade,
      'stock': rawData['stock'], 'trade': rawData['trade'],
      'analysis': rawData['analysis'], 'notes': rawData['notes'],
      'body': rawData['body'],
      'entry_condition_type': rawData['entry_condition_type'],
      'entry_condition_price': rawData['entry_condition_price'],
      // Legacy drop_trigger fields — read by _buildConditionText() in strategy_detail_screen.dart
      // as fallback for strategies created before the architecture migration.
      'drop_trigger_type': rawData['drop_trigger_type'],
      'drop_trigger_price': rawData['drop_trigger_price'],
      'drop_trigger_min': rawData['drop_trigger_min'],
      'drop_trigger_max': rawData['drop_trigger_max'],
      'trailing_sl_enabled': trailingSL,
      'trailing_sl_mode': trailingSLMode,
      'trailing_sl_value': trailingSLValue,
      'auto_execute': autoExecute, 'execution_mode': execMode,
      'position_size_mode': sizeMode,
      'lot_size': rawData['lot_size'],
      'capital_pct': rawData['capital_pct'],
      'fixed_rs': rawData['fixed_rs'],
      'bracket_order': bracketOrder,
      'productType': productType, 'validity': validity,
      'validTill': validTill, 'product_type': productType,
      // Engine-stamped entry/exit fields — needed for correct P&L on
      // closed strategies and for the in_position banner.
      'entry_ltp': rawData['entry_ltp'],
      'exit_ltp': rawData['exit_ltp'],
      'realised_pnl_rs': rawData['realised_pnl_rs'],
      'realised_pnl_pct': rawData['realised_pnl_pct'],
    },
  };

  double? _rrValue() {
    if (entry <= 0 || target <= 0 || sl <= 0) return null;
    final upside   = (target - entry).abs();
    final downside = (entry - sl).abs();
    if (downside == 0) return null;
    return upside / downside;
  }

  /// Returns e.g. "Watching 3d" / "Watching 2h" for display on the card footer.
  /// Returns null for non-watching or no deployedAt.
  String? _watchingSinceLabel() {
    if (!_isWatching) return null;
    final d = deployedAt;
    if (d == null) return null;
    final diff = DateTime.now().difference(d);
    if (diff.inMinutes < 60) return 'Watching ${diff.inMinutes}m';
    if (diff.inHours < 24) return 'Watching ${diff.inHours}h';
    return 'Watching ${diff.inDays}d';
  }

  /// Returns e.g. "Expires 25 Dec" if valid_till is set, else null.
  String? _expiryLabel() {
    if (validTill == null) return null;
    if (!_isWatching) return null;
    final diff = validTill!.difference(DateTime.now());
    if (diff.isNegative) return 'Expired';
    if (diff.inHours < 24) return 'Expires today';
    if (diff.inDays == 1) return 'Expires tomorrow';
    return 'Expires in ${diff.inDays}d';
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Card shell — gradient border ring + layered gloss surface
// ─────────────────────────────────────────────────────────────────────────────

class _CardShell extends StatelessWidget {
  const _CardShell({
    required this.child,
    required this.isDraft,
    required this.isWatching,
    required this.accentColor,
  });
  final Widget child;
  final bool isDraft;
  final bool isWatching;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    if (isWatching) {
      return _WatchingCardShell(accentColor: accentColor, child: child);
    }
    // Outer ring — 1.5 px gradient border (or dashed grey for drafts)
    return Container(
      decoration: BoxDecoration(
        gradient: isDraft
            ? null
            : LinearGradient(
          colors: [
            accentColor.withValues(alpha: 0.25),
            _S.pink.withValues(alpha: 0.15),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(_S.r20),
        border: isDraft
            ? Border.all(color: _S.t3.withValues(alpha: 0.28), width: 1.5)
            : null,
        boxShadow: isDraft
            ? null
            : [
          BoxShadow(
            color: accentColor.withValues(alpha: 0.07),
            blurRadius: 24,
            spreadRadius: -2,
            offset: const Offset(0, 8),
          ),
          BoxShadow(
            color: _S.pink.withValues(alpha: 0.03),
            blurRadius: 40,
            spreadRadius: -4,
            offset: const Offset(0, 16),
          ),
        ],
      ),
      padding: isDraft ? EdgeInsets.zero : const EdgeInsets.all(1.5),
      child: ClipRRect(
        borderRadius:
        BorderRadius.circular(isDraft ? _S.r20 : _S.r20 - 1.5),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          child: Container(
            decoration: BoxDecoration(
              color: _S.surface.withValues(alpha: 0.78),
              borderRadius:
              BorderRadius.circular(isDraft ? _S.r20 : _S.r20 - 1.5),
            ),
            child: Stack(
              children: [
                // Subtle gloss sheen — white-to-transparent band at the top
                Positioned(
                  top: 0, left: 0, right: 0,
                  child: Container(
                    height: 80,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Colors.white.withValues(alpha: 0.55),
                          Colors.white.withValues(alpha: 0.0),
                        ],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ),
                    ),
                  ),
                ),
                // Content
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
                  child: child,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Watching card shell — animated amber pulse border ring
// ─────────────────────────────────────────────────────────────────────────────

class _WatchingCardShell extends StatefulWidget {
  const _WatchingCardShell({required this.accentColor, required this.child});
  final Color accentColor;
  final Widget child;

  @override
  State<_WatchingCardShell> createState() => _WatchingCardShellState();
}

class _WatchingCardShellState extends State<_WatchingCardShell>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _borderOpacity;
  late final Animation<double> _glowSpread;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat(reverse: true);
    _borderOpacity = Tween<double>(begin: 0.45, end: 1.0)
        .animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut));
    _glowSpread = Tween<double>(begin: 0.0, end: 6.0)
        .animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut));
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cardChild = widget.child;
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, __) => Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(_S.r20),
          boxShadow: [
            BoxShadow(
              color: _S.warning.withValues(alpha: 0.18 + 0.14 * _ctrl.value),
              blurRadius: 16 + _glowSpread.value * 2,
              spreadRadius: _glowSpread.value,
              offset: const Offset(0, 4),
            ),
          ],
          border: Border.all(
            color: _S.warning.withValues(alpha: _borderOpacity.value),
            width: 2.0,
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(_S.r20 - 2),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
            child: Container(
              decoration: BoxDecoration(
                color: _S.surface.withValues(alpha: 0.78),
                borderRadius: BorderRadius.circular(_S.r20 - 2),
              ),
              child: Stack(
                children: [
                  // Amber tinted gloss sheen at top
                  Positioned(
                    top: 0, left: 0, right: 0,
                    child: Container(
                      height: 80,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            _S.warning.withValues(alpha: 0.08 * _ctrl.value),
                            Colors.transparent,
                          ],
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
                    child: cardChild,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Live P&L bubble — flashes on each price tick
// ─────────────────────────────────────────────────────────────────────────────

class _LivePnlBubble extends StatefulWidget {
  const _LivePnlBubble({
    required this.ltp,
    required this.gainPct,
    required this.gainRs,
    required this.isProfit,
  });
  final double ltp, gainPct, gainRs;
  final bool isProfit;

  @override
  State<_LivePnlBubble> createState() => _LivePnlBubbleState();
}

class _LivePnlBubbleState extends State<_LivePnlBubble>
    with SingleTickerProviderStateMixin {
  late final AnimationController _flash;
  late final Animation<double> _flashOpacity;
  double? _prevLtp;

  @override
  void initState() {
    super.initState();
    _flash = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
    _flashOpacity = Tween<double>(begin: 0.55, end: 0.0)
        .animate(CurvedAnimation(parent: _flash, curve: Curves.easeOut));
  }

  @override
  void didUpdateWidget(_LivePnlBubble old) {
    super.didUpdateWidget(old);
    if (old.ltp != widget.ltp && _prevLtp != null) {
      _flash.forward(from: 0);
    }
    _prevLtp = widget.ltp;
  }

  @override
  void dispose() {
    _flash.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final grad  = widget.isProfit ? _S.gradProfit : _S.gradLoss;
    final color = widget.isProfit ? _S.profit : _S.loss;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          '₹${_fmt(widget.ltp)}',
          style: _S.mono(size: 18, weight: FontWeight.w900, color: _S.t1),
        ),
        const SizedBox(height: 5),
        AnimatedBuilder(
          animation: _flash,
          builder: (_, child) => Stack(
            alignment: Alignment.center,
            children: [
              // Flash overlay
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: _flashOpacity.value),
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child!,
            ],
          ),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              gradient: grad,
              borderRadius: BorderRadius.circular(10),
              boxShadow: [
                BoxShadow(
                  color: color.withValues(alpha: 0.30),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Text(
              '${widget.isProfit ? '+' : ''}${widget.gainPct.toStringAsFixed(2)}%',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: Colors.white,
                letterSpacing: 0.1,
              ),
            ),
          ),
        ),
        const SizedBox(height: 3),
        Text(
          '${widget.isProfit ? '+' : ''}₹${widget.gainRs.abs().toStringAsFixed(0)} P&L',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: color.withValues(alpha: 0.80),
          ),
        ),
      ],
    );
  }

  static String _fmt(double v) =>
      v >= 1000 ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
}

// ─────────────────────────────────────────────────────────────────────────────
// Glossy payoff card (options)
// ─────────────────────────────────────────────────────────────────────────────

class _GlossyPayoffCard extends StatelessWidget {
  const _GlossyPayoffCard({required this.rawData});
  final Map<String, dynamic> rawData;

  @override
  Widget build(BuildContext context) {
    final legs = payoffLegsFromRaw(rawData);
    if (legs.isEmpty) return const SizedBox.shrink();

    final buyCalls  = legs.where((l) => l.side == 'Buy'  && l.optType == 'Call').length;
    final sellCalls = legs.where((l) => l.side == 'Sell' && l.optType == 'Call').length;
    final buyPuts   = legs.where((l) => l.side == 'Buy'  && l.optType == 'Put').length;
    final sellPuts  = legs.where((l) => l.side == 'Sell' && l.optType == 'Put').length;

    String biasLabel;
    Gradient biasGrad;
    if (buyCalls > 0 && buyPuts > 0) {
      biasLabel = '⚡ Volatile';
      biasGrad  = _S.gradBrand;
    } else if (sellCalls > 0 && sellPuts > 0) {
      biasLabel = '⇔ Neutral';
      biasGrad  = _S.gradInfo;
    } else if (buyCalls > sellCalls) {
      biasLabel = '▲ Bullish';
      biasGrad  = _S.gradProfit;
    } else if (buyPuts > sellPuts) {
      biasLabel = '▼ Bearish';
      biasGrad  = _S.gradLoss;
    } else {
      biasLabel = '⬡ Hedged';
      biasGrad  = _S.gradWarning;
    }

    return Container(
      height: 90,
      decoration: BoxDecoration(
        color: _S.surface2,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _S.divider, width: 1),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Stack(
          children: [
            Positioned.fill(
              child: PayoffThumbnail(
                legs:         legs,
                spotPrice:    24500,
                width:        double.infinity,
                height:       90,
                borderRadius: 0,
                profitColor:  _S.profit,
                lossColor:    _S.loss,
              ),
            ),
            // Top-left label row
            Positioned(
              left: 12, top: 10,
              child: Row(children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    gradient: biasGrad,
                    borderRadius: BorderRadius.circular(8),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.15),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Text(
                    biasLabel,
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 7),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      color: Colors.white.withValues(alpha: 0.70),
                      child: Text(
                        '${legs.length} legs · Expiry P&L',
                        style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: _S.t2),
                      ),
                    ),
                  ),
                ),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Price range strip — SL | Entry | LTP | Target in one glassy row
// ─────────────────────────────────────────────────────────────────────────────

class _PriceRangeStrip extends StatelessWidget {
  const _PriceRangeStrip({
    required this.sl,
    required this.entry,
    required this.ltp,
    required this.target,
    required this.progress,
    required this.isBuy,
  });
  final double sl, entry, ltp, target, progress;
  final bool isBuy;

  @override
  Widget build(BuildContext context) {
    final isProfit = isBuy ? ltp > entry : ltp < entry;
    final moveGrad = isProfit ? _S.gradProfit : _S.gradLoss;
    final moveColor = isProfit ? _S.profit : _S.loss;

    return Container(
      decoration: BoxDecoration(
        color: _S.surface2,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _S.divider, width: 1),
      ),
      padding: const EdgeInsets.fromLTRB(0, 14, 0, 12),
      child: Column(
        children: [
          // ── Progress track ─────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: LayoutBuilder(builder: (ctx, c) {
              final w      = c.maxWidth;
              final dotX   = (progress * w).clamp(6.0, w - 6.0);
              final rangeSize = target - sl;
              final entryP = rangeSize > 0
                  ? ((entry - sl) / rangeSize).clamp(0.0, 1.0) : 0.5;
              final entryX = entryP * w;

              return SizedBox(
                height: 10,
                child: Stack(clipBehavior: Clip.none, children: [
                  // Track background
                  Positioned.fill(
                    child: Container(
                      decoration: BoxDecoration(
                        color: _S.divider,
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  // Filled gradient
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      width: dotX,
                      height: 10,
                      decoration: BoxDecoration(gradient: moveGrad),
                    ),
                  ),
                  // Entry tick
                  Positioned(
                    left: entryX - 1.5,
                    top: -2,
                    child: Container(
                      width: 3, height: 14,
                      decoration: BoxDecoration(
                        color: _S.t2,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  // LTP dot
                  Positioned(
                    left: dotX - 8,
                    top: -5,
                    child: Container(
                      width: 20, height: 20,
                      decoration: BoxDecoration(
                        gradient: moveGrad,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2.5),
                        boxShadow: [
                          BoxShadow(
                            color: moveColor.withValues(alpha: 0.45),
                            blurRadius: 8,
                          ),
                        ],
                      ),
                    ),
                  ),
                ]),
              );
            }),
          ),

          const SizedBox(height: 14),

          // ── Four price labels ──────────────────────────────────────
          IntrinsicHeight(
            child: Row(children: [
              _PriceCol(label: 'Stop Loss', value: '₹${_fmtP(sl)}',
                  valueColor: _S.loss),
              _vLine(),
              _PriceCol(label: 'Entry', value: '₹${_fmtP(entry)}',
                  valueColor: _S.t1),
              _vLine(),
              _PriceCol(label: 'LTP', value: '₹${_fmtP(ltp)}',
                  valueColor: moveColor, highlight: true),
              _vLine(),
              _PriceCol(label: 'Target', value: '₹${_fmtP(target)}',
                  valueColor: _S.profit),
            ]),
          ),
        ],
      ),
    );
  }

  static Widget _vLine() => Container(
    width: 1, height: double.infinity,
    color: _S.divider,
    margin: const EdgeInsets.symmetric(vertical: 2),
  );

  static String _fmtP(double v) =>
      v >= 1000 ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
}

class _PriceCol extends StatelessWidget {
  const _PriceCol({
    required this.label,
    required this.value,
    required this.valueColor,
    this.highlight = false,
  });
  final String label, value;
  final Color valueColor;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w600,
              color: _S.t3,
              letterSpacing: 0.2,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: _S.mono(
              size: highlight ? 13.5 : 13,
              weight: FontWeight.w800,
              color: valueColor,
            ),
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Tags row
// ─────────────────────────────────────────────────────────────────────────────

class _TagsRow extends StatelessWidget {
  const _TagsRow({required this.tags});
  final List<String> tags;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 5,
      children: tags.take(4).map((t) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              _S.violet.withValues(alpha: 0.09),
              _S.pink.withValues(alpha: 0.06),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: _S.violet.withValues(alpha: 0.20), width: 1),
        ),
        child: Text(
          '#$t',
          style: const TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: _S.violet,
          ),
        ),
      )).toList(),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Action buttons — slim pill strip at card bottom
// ─────────────────────────────────────────────────────────────────────────────

// ── Rejection feedback row ────────────────────────────────────────────────────
// Shown directly on a strategy card whose entry order was rejected — the
// failure reason plus a nudge toward the detail screen's Fix & Redeploy flow.

class _RejectionRow extends StatelessWidget {
  const _RejectionRow({required this.reason});
  final String reason;

  @override
  Widget build(BuildContext context) {
    final short = reason.trim();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: _S.lossBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _S.loss.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline_rounded,
              size: 15, color: _S.loss),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              short.isEmpty
                  ? 'Entry order rejected — strategy paused. Open for details.'
                  : 'Rejected: $short',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: _S.loss,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionButtonsRow extends StatelessWidget {
  const _ActionButtonsRow({
    required this.isDraft,
    required this.isWatching,
    required this.isInPosition,
    required this.isRejected,
    required this.onBacktest,
    required this.onEdit,
    required this.onDeploy,
    required this.onRedeploy,
    required this.onCancel,
  });
  final bool isDraft;
  final bool isWatching;
  final bool isInPosition;
  final bool isRejected;
  final VoidCallback onBacktest, onEdit, onDeploy, onRedeploy, onCancel;

  @override
  Widget build(BuildContext context) {
    // Rejected — recovery actions instead of normal lifecycle buttons
    if (isRejected) {
      return Row(children: [
        Expanded(
            child: _PillBtn(
                icon: Icons.refresh_rounded,
                label: 'Redeploy',
                color: _S.loss,
                onTap: onRedeploy)),
        const SizedBox(width: 10),
        Expanded(
            child: _PillBtn(
                icon: Icons.edit_rounded,
                label: 'Edit',
                color: _S.t2,
                onTap: onEdit)),
        const SizedBox(width: 10),
        Expanded(
            child: _PillBtn(
                icon: Icons.analytics_rounded,
                label: 'Backtest',
                color: _S.info,
                onTap: onBacktest)),
      ]);
    }

    if (isDraft) {
      return Column(children: [
        // Deploy CTA — full-width gradient
        GestureDetector(
          onTap: onDeploy,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 14),
            decoration: BoxDecoration(
              gradient: _S.gradProfit,
              borderRadius: BorderRadius.circular(14),
              boxShadow: [
                BoxShadow(
                  color: _S.profit.withValues(alpha: 0.32),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.rocket_launch_rounded, color: Colors.white, size: 17),
                  SizedBox(width: 9),
                  Text('Deploy Strategy',
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                          letterSpacing: 0.1)),
                  SizedBox(width: 8),
                  Text('· activate engine',
                      style: TextStyle(fontSize: 12, color: Colors.white70)),
                ]),
          ),
        ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
              child: _PillBtn(
                  icon: Icons.analytics_rounded,
                  label: 'Backtest',
                  color: _S.info,
                  onTap: onBacktest)),
          const SizedBox(width: 10),
          Expanded(
              child: _PillBtn(
                  icon: Icons.edit_rounded,
                  label: 'Edit',
                  color: _S.t2,
                  onTap: onEdit)),
        ]),
      ]);
    }

    // Watching — show Cancel Watch + Edit
    if (isWatching) {
      return Row(children: [
        Expanded(
            child: _PillBtn(
                icon: Icons.cancel_outlined,
                label: 'Cancel Watch',
                color: _S.warning,
                onTap: onCancel)),
        const SizedBox(width: 10),
        Expanded(
            child: _PillBtn(
                icon: Icons.edit_rounded,
                label: 'Edit',
                color: _S.t2,
                onTap: onEdit)),
      ]);
    }

    // In position — show Stop + Backtest
    if (isInPosition) {
      return Row(children: [
        Expanded(
            child: _PillBtn(
                icon: Icons.stop_circle_outlined,
                label: 'Stop & Close',
                color: _S.loss,
                onTap: onCancel)),
        const SizedBox(width: 10),
        Expanded(
            child: _PillBtn(
                icon: Icons.analytics_rounded,
                label: 'Backtest',
                color: _S.info,
                onTap: onBacktest)),
      ]);
    }

    return Row(children: [
      Expanded(
          child: _PillBtn(
              icon: Icons.analytics_rounded,
              label: 'Backtest',
              color: _S.info,
              onTap: onBacktest)),
      const SizedBox(width: 10),
      Expanded(
          child: _PillBtn(
              icon: Icons.edit_rounded,
              label: 'Edit',
              color: _S.t2,
              onTap: onEdit)),
    ]);
  }
}

class _PillBtn extends StatelessWidget {
  const _PillBtn({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 13),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.22), width: 1),
        ),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 7),
          Text(label,
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: color)),
        ]),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Card footer — duration, quantity, R:R
// ─────────────────────────────────────────────────────────────────────────────

class _CardFooter extends StatelessWidget {
  const _CardFooter({
    required this.duration,
    required this.quantity,
    required this.paperTrade,
    this.rrValue,
    this.watchingLabel,
    this.expiryLabel,
  });
  final String duration;
  final int quantity;
  final bool paperTrade;
  final double? rrValue;
  final String? watchingLabel;   // e.g. "Watching 3d"
  final String? expiryLabel;     // e.g. "Expires in 4d"

  @override
  Widget build(BuildContext context) {
    final rrIsGood = rrValue != null && rrValue! >= 2.0;
    final rrColor  = rrIsGood ? _S.profit : _S.warning;

    // Show "Watching Xd" label in place of / alongside duration when watching
    final showDuration = watchingLabel != null
        ? watchingLabel!
        : duration.isNotEmpty ? duration : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Expiry banner (amber, only when valid_till is set) ──────────────
        if (expiryLabel != null) ...[
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: _S.warning.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: _S.warning.withValues(alpha: 0.25)),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(
                expiryLabel == 'Expired'
                    ? Icons.timer_off_rounded
                    : Icons.hourglass_bottom_rounded,
                size: 11,
                color: expiryLabel == 'Expired' ? _S.loss : _S.warning,
              ),
              const SizedBox(width: 5),
              Text(
                expiryLabel!,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: expiryLabel == 'Expired' ? _S.loss : _S.warning,
                ),
              ),
            ]),
          ),
        ],
        // ── Main footer row ────────────────────────────────────────────────
        Row(children: [
          if (showDuration != null) ...[
            Icon(
              watchingLabel != null
                  ? (_isMarketOpen() ? Icons.radar_rounded : Icons.nights_stay_rounded)
                  : Icons.schedule_rounded,
              size: 12,
              color: watchingLabel != null
                  ? (_isMarketOpen() ? _S.warning : const Color(0xFFFFD580))
                  : _S.t3,
            ),
            const SizedBox(width: 4),
            Text(
              showDuration,
              style: TextStyle(
                fontSize: 11,
                color: watchingLabel != null
                    ? (_isMarketOpen() ? _S.warning : const Color(0xFFFFD580))
                    : _S.t3,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (quantity > 1) ...[
            const SizedBox(width: 10),
            Container(
                width: 3,
                height: 3,
                decoration:
                const BoxDecoration(color: _S.t3, shape: BoxShape.circle)),
            const SizedBox(width: 10),
            const Icon(Icons.layers_rounded, size: 12, color: _S.t3),
            const SizedBox(width: 4),
            Text('×$quantity',
                style: const TextStyle(
                    fontSize: 11, color: _S.t3, fontWeight: FontWeight.w500)),
          ],
          if (rrValue != null) ...[
            const SizedBox(width: 10),
            Container(
                width: 3,
                height: 3,
                decoration:
                const BoxDecoration(color: _S.t3, shape: BoxShape.circle)),
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: rrColor.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: rrColor.withValues(alpha: 0.25)),
              ),
              child: Text(
                'R:R ${rrValue!.toStringAsFixed(1)}x',
                style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: rrColor),
              ),
            ),
          ],
          const Spacer(),
          // "View details" — gradient pill
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              gradient: _S.gradBrand,
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: _S.violet.withValues(alpha: 0.22),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: const Row(mainAxisSize: MainAxisSize.min, children: [
              Text('View details',
                  style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: Colors.white)),
              SizedBox(width: 3),
              Icon(Icons.chevron_right_rounded, size: 13, color: Colors.white),
            ]),
          ),
        ]),   // end main footer Row
      ],      // end Column children
    );        // end Column
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Chips — shared atomic widgets
// ─────────────────────────────────────────────────────────────────────────────

/// Soft tinted pill chip.
class _GlossChip extends StatelessWidget {
  const _GlossChip({required this.label, required this.color, this.small = false});
  final String label;
  final Color color;
  final bool small;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: small ? 8 : 10,
        vertical:   small ? 3 : 5,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.25), width: 1),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: small ? 9.5 : 11,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

/// Gradient-filled pill chip.
class _GradientChip extends StatelessWidget {
  const _GradientChip({required this.label, required this.gradient});
  final String label;
  final Gradient gradient;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        gradient: gradient,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.w800,
          color: Colors.white,
          letterSpacing: 0.2,
        ),
      ),
    );
  }
}

/// Status chip with optional pulsing live dot.
class _StatusChip extends StatelessWidget {
  const _StatusChip({
    required this.label,
    required this.gradient,
    required this.isLive,
    required this.dotColor,
  });
  final String label;
  final Gradient gradient;
  final bool isLive;
  final Color dotColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        gradient: gradient,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (isLive) ...[
          _LivePulseDot(color: Colors.white, size: 6.0),
          const SizedBox(width: 5),
        ],
        Text(
          label,
          style: const TextStyle(
            fontSize: 9.5,
            fontWeight: FontWeight.w800,
            color: Colors.white,
          ),
        ),
      ]),
    );
  }
}

/// Confidence badge — gradient tinted.
class _ConfidenceChip extends StatelessWidget {
  const _ConfidenceChip({required this.level});
  final String level;

  @override
  Widget build(BuildContext context) {
    final Color color;
    final String emoji;
    switch (level.toLowerCase()) {
      case 'high':
        color = _S.profit;
        emoji = '🔥';
        break;
      case 'medium':
        color = _S.warning;
        emoji = '⚡';
        break;
      default:
        color = _S.t3;
        emoji = '·';
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.30), width: 1),
      ),
      child: Text(
        '$emoji ${level[0].toUpperCase()}${level.substring(1)}',
        style: TextStyle(
            fontSize: 9.5, fontWeight: FontWeight.w800, color: color),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Loading shimmer placeholder
// ─────────────────────────────────────────────────────────────────────────────

class _LoadingShimmer extends StatefulWidget {
  @override
  State<_LoadingShimmer> createState() => _LoadingShimmerState();
}

class _LoadingShimmerState extends State<_LoadingShimmer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _anim;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
    _anim = CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _anim,
      builder: (_, __) => ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        itemCount: 4,
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (_, __) => _ShimmerCard(opacity: _anim.value),
      ),
    );
  }
}

class _ShimmerCard extends StatelessWidget {
  const _ShimmerCard({required this.opacity});
  final double opacity;

  @override
  Widget build(BuildContext context) {
    final c = Color.lerp(const Color(0xFFEFF6FF), const Color(0xFFDBEAFE), opacity)!;
    return Container(
      height: 160,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _S.surface,
        borderRadius: BorderRadius.circular(_S.r20),
        border: Border.all(color: _S.divider),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(width: 60, height: 20, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(10))),
          const SizedBox(width: 8),
          Container(width: 40, height: 20, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(10))),
          const SizedBox(width: 8),
          Container(width: 70, height: 20, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(10))),
        ]),
        const SizedBox(height: 14),
        Container(width: 180, height: 16, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(8))),
        const SizedBox(height: 8),
        Container(width: 100, height: 12, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(8))),
        const Spacer(),
        Row(children: [
          Expanded(child: Container(height: 36, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(10)))),
          const SizedBox(width: 8),
          Expanded(child: Container(height: 36, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(10)))),
          const SizedBox(width: 8),
          Expanded(child: Container(height: 36, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(10)))),
        ]),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Empty state
// ─────────────────────────────────────────────────────────────────────────────

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.cta,
    this.onCta,
    this.onSeed,
  });
  final IconData icon;
  final String title, subtitle;
  final String? cta;
  final VoidCallback? onCta;
  final VoidCallback? onSeed;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 76,
              height: 76,
              padding: const EdgeInsets.all(1.5),
              decoration: BoxDecoration(
                gradient: _S.gradBrand,
                shape: BoxShape.circle,
              ),
              child: Container(
                decoration: const BoxDecoration(
                  color: _S.surface,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 32, color: _S.violet),
              ),
            ),
            const SizedBox(height: 20),
            Text(title,
                style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: _S.t1,
                    letterSpacing: -0.3)),
            const SizedBox(height: 8),
            Text(subtitle,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13, color: _S.t2, height: 1.5)),
            if (cta != null && onCta != null) ...[
              const SizedBox(height: 28),
              GestureDetector(
                onTap: onCta,
                child: Container(
                  padding:
                  const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
                  decoration: BoxDecoration(
                    gradient: _S.gradBrand,
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [
                      BoxShadow(
                        color: _S.violet.withValues(alpha: 0.35),
                        blurRadius: 14,
                        offset: const Offset(0, 5),
                      ),
                    ],
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: const [
                    Icon(Icons.add_rounded, color: Colors.white, size: 18),
                    SizedBox(width: 8),
                    Text('Create strategy',
                        style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                            color: Colors.white)),
                  ]),
                ),
              ),
            ],
            if (onSeed != null) ...[
              const SizedBox(height: 12),
              GestureDetector(
                onTap: onSeed,
                child: Container(
                  padding:
                  const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                  decoration: BoxDecoration(
                    color: _S.warning.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: _S.warning.withValues(alpha: 0.5)),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: const [
                    Icon(Icons.science_rounded, color: _S.warning, size: 16),
                    SizedBox(width: 6),
                    Text('Seed a prebuilt strategy',
                        style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                            color: _S.warning)),
                  ]),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Animated live-pulse dot
// ─────────────────────────────────────────────────────────────────────────────

class _LivePulseDot extends StatefulWidget {
  const _LivePulseDot({required this.color, this.size = 10.0});
  final Color color;
  final double size;

  @override
  State<_LivePulseDot> createState() => _LivePulseDotState();
}

class _LivePulseDotState extends State<_LivePulseDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _scale, _opacity;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat();
    _scale   = Tween<double>(begin: 0.6, end: 2.4)
        .animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOut));
    _opacity = Tween<double>(begin: 0.8, end: 0.0)
        .animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOut));
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    return SizedBox(
      width: s * 2.4,
      height: s * 2.4,
      child: Stack(alignment: Alignment.center, children: [
        AnimatedBuilder(
          animation: _ctrl,
          builder: (_, __) => Transform.scale(
            scale: _scale.value,
            child: Opacity(
              opacity: _opacity.value,
              child: Container(
                width: s,
                height: s,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.color.withValues(alpha: 0.45),
                ),
              ),
            ),
          ),
        ),
        Container(
          width: s * 0.65,
          height: s * 0.65,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: widget.color,
          ),
        ),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Seed Strategy FAB — floating button to seed prebuilt strategies
// ─────────────────────────────────────────────────────────────────────────────

// ─────────────────────────────────────────────────────────────────────────────
// Seed Sheet — displays prebuilt strategy templates
// ─────────────────────────────────────────────────────────────────────────────

void _showSeedSheet(BuildContext context, String uid) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _SeedStrategySheet(uid: uid),
  );
}

class _SeedStrategySheet extends StatefulWidget {
  const _SeedStrategySheet({required this.uid});
  final String uid;

  @override
  State<_SeedStrategySheet> createState() => _SeedStrategySheetState();
}

class _SeedStrategySheetState extends State<_SeedStrategySheet> {
  String _category = 'All';
  bool _seeding = false;

  @override
  Widget build(BuildContext context) {
    final strategies = _getPrebuiltStrategies();
    final filtered = _category == 'All'
        ? strategies
        : strategies.where((s) => s.category == _category).toList();

    return Container(
      height: MediaQuery.of(context).size.height * 0.85,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFF4F7FC), Color(0xFFE0F3F1), Color(0xFFDCE8FC)],
        ),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        children: [
          // Header
          Container(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [_S.surface.withValues(alpha: 0.95), _S.surface.withValues(alpha: 0.8)],
              ),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
              border: Border(bottom: BorderSide(color: _S.divider, width: 1)),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [_S.warning.withValues(alpha: 0.2), _S.warning.withValues(alpha: 0.1)],
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(Icons.science_rounded, color: _S.warning, size: 24),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Seed Strategies',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                              color: _S.t1,
                              letterSpacing: -0.5,
                            ),
                          ),
                          Text(
                            'Pre-built templates ready to deploy',
                            style: TextStyle(fontSize: 12, color: _S.t3, fontWeight: FontWeight.w500),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, color: _S.t2),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                // Category filter
                SizedBox(
                  height: 36,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: ['All', 'Options', 'Stocks'].map((cat) {
                      final selected = _category == cat;
                      return GestureDetector(
                        onTap: () => setState(() => _category = cat),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          margin: const EdgeInsets.only(right: 8),
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                          decoration: selected
                              ? BoxDecoration(
                            gradient: _S.gradBrand,
                            borderRadius: BorderRadius.circular(18),
                            boxShadow: [
                              BoxShadow(
                                color: _S.violet.withValues(alpha: 0.3),
                                blurRadius: 8,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          )
                              : BoxDecoration(
                            color: _S.surface,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: _S.divider, width: 1),
                          ),
                          child: Text(
                            cat,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: selected ? Colors.white : _S.t2,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
          ),

          // Strategy list
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: filtered.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (ctx, i) => _SeedStrategyCard(
                strategy: filtered[i],
                onSeed: () => _seedStrategy(filtered[i]),
                seeding: _seeding,
              ),
            ),
          ),

          SizedBox(height: 80,)
        ],
      ),
    );
  }

  Future<void> _seedStrategy(_PrebuiltStrategy strategy) async {
    setState(() => _seeding = true);
    try {
      // Deterministic doc id from the template name so re-seeding a
      // template updates the existing doc instead of duplicating it.
      final slug = strategy.name
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
          .replaceAll(RegExp(r'^_|_$'), '');

      await FirebaseFirestore.instance
          .collection('users')
          .doc(widget.uid)
          .collection('strategies')
          .doc('seed_$slug')
          .set({
        ...strategy.toFirestore(widget.uid),
        'meta.seeded': true,
      }, SetOptions(merge: true));

      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.check_circle_rounded, color: Colors.white, size: 18),
                const SizedBox(width: 10),
                Text('${strategy.name} seeded successfully!'),
              ],
            ),
            backgroundColor: _S.profit,
            behavior: SnackBarBehavior.floating,
            margin: const EdgeInsets.all(16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to seed: $e'),
            backgroundColor: _S.loss,
            behavior: SnackBarBehavior.floating,
            margin: const EdgeInsets.all(16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _seeding = false);
    }
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Seed Strategy Card
// ─────────────────────────────────────────────────────────────────────────────

class _SeedStrategyCard extends StatelessWidget {
  const _SeedStrategyCard({
    required this.strategy,
    required this.onSeed,
    required this.seeding,
  });

  final _PrebuiltStrategy strategy;
  final VoidCallback onSeed;
  final bool seeding;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xF5FFFFFF), Color(0xCFEAF4FA)],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _S.divider, width: 1),
        boxShadow: [
          BoxShadow(
            color: _S.violet.withValues(alpha: 0.06),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: seeding ? null : onSeed,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    // Badge
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        gradient: _S.gradBrand,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        strategy.badge,
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    // Category
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: _catColor(strategy.category).withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        strategy.category.toUpperCase(),
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                          color: _catColor(strategy.category),
                        ),
                      ),
                    ),
                    const Spacer(),
                    // Seed button
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [_S.profit.withValues(alpha: 0.9), _S.profit],
                        ),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.add_rounded, color: Colors.white, size: 14),
                          SizedBox(width: 4),
                          Text(
                            'Seed',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                // Name
                Text(
                  strategy.name,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: _S.t1,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 6),
                // Description
                Text(
                  strategy.description,
                  style: const TextStyle(
                    fontSize: 12,
                    color: _S.t2,
                    height: 1.4,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 12),
                // Stats row
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    _StatChip(
                      icon: Icons.trending_up_rounded,
                      label: strategy.action,
                      color: strategy.action == 'BUY' ? _S.profit : _S.loss,
                    ),
                    if (strategy.slPct > 0)
                      _StatChip(
                        icon: Icons.shield_outlined,
                        label: 'SL ${strategy.slPct.toStringAsFixed(1)}%',
                        color: _S.loss,
                      ),
                    if (strategy.targetPct > 0)
                      _StatChip(
                        icon: Icons.flag_outlined,
                        label: 'Target ${strategy.targetPct.toStringAsFixed(1)}%',
                        color: _S.profit,
                      ),
                    _StatChip(
                      icon: Icons.schedule_rounded,
                      label: strategy.timeframe,
                      color: _S.info,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static Color _catColor(String cat) {
    switch (cat.toLowerCase()) {
      case 'options':
        return _S.violet;
      case 'stocks':
        return _S.profit;
      default:
        return _S.t2;
    }
  }
}

class _StatChip extends StatelessWidget {
  const _StatChip({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Prebuilt Strategy Model
// ─────────────────────────────────────────────────────────────────────────────

class _PrebuiltStrategy {
  final String name;
  final String category; // 'Options' or 'Stocks'
  final String badge;
  final String description;
  final String action;
  final double slPct;
  final double targetPct;
  final String timeframe;
  final Map<String, dynamic> data;

  const _PrebuiltStrategy({
    required this.name,
    required this.category,
    required this.badge,
    required this.description,
    required this.action,
    required this.slPct,
    required this.targetPct,
    required this.timeframe,
    required this.data,
  });

  Map<String, dynamic> toFirestore(String uid) {
    return {
      ...data,
      'user_id': uid,
      'created_at': FieldValue.serverTimestamp(),
      'meta': {
        'created_at': FieldValue.serverTimestamp(),
        'updated_at': FieldValue.serverTimestamp(),
      },
    };
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Prebuilt Strategies Data
// ─────────────────────────────────────────────────────────────────────────────

List<_PrebuiltStrategy> _getPrebuiltStrategies() => [
  // ══════════════════════════════════════════════════════════════════════
  // OPTIONS STRATEGIES (6)
  // ══════════════════════════════════════════════════════════════════════

  _PrebuiltStrategy(
    name: 'NIFTY Bull Call Spread',
    category: 'Options',
    badge: 'SPREAD',
    description: 'Buy ATM Call + Sell OTM Call. Capped profit & capped risk. RSI > 50 entry.',
    action: 'BUY',
    slPct: 50.0,
    targetPct: 100.0,
    timeframe: '15m',
    data: {
      'name': 'NIFTY Bull Call Spread',
      'strategy_type': 'options',
      'market': 'NSE F&O',
      'category': 'options',
      'type': 'options_strategy',
      'underlying': 'NIFTY',
      'stock': {'symbol': 'NIFTY', 'name': 'NIFTY', 'exchange': 'NSE'},
      'trade': {'action': 'BUY', 'order_type': 'MARKET', 'product_type': 'NRML'},
      'analysis': {},
      'entry_condition_type': 'at_market',
      'entry_condition_price': 0,
      'auto_execute': true,
      'status': 'active',
      'expiry': 'Current Week',
      'timeframe': '15m',
      'strategy_style': 'Spread',
      'lots': 1,
      'lot_size': 50,
      'sl_pct': 50.0,
      'target_pct': 100.0,
      'paper_trade': false,
      'trailing_sl': false,
      'entry_conditions': [
        {'lhs_type': 'Indicator', 'indicator': 'RSI', 'lhs_price': 'Close', 'param_a': '14', 'param_b': '', 'param_c': '', 'candle_src': 'Current Candle', 'timeframe': '', 'operator': '>', 'rhs_is_indicator': false, 'value_a': '50', 'value_b': '', 'rhs_period': '', 'logic': 'AND'},
        {'lhs_type': 'Indicator', 'indicator': 'EMA', 'lhs_price': 'Close', 'param_a': '20', 'param_b': '', 'param_c': '', 'candle_src': 'Current Candle', 'timeframe': '', 'operator': '>', 'rhs_is_indicator': true, 'value_a': '', 'value_b': 'EMA', 'rhs_period': '50', 'logic': 'AND'},
      ],
      'legs': [
        {'side': 'Buy', 'option_type': 'Call', 'quantity': 1, 'strike_mode': 'ATM+N', 'strike_n': 0, 'delta': 0.50, 'use_setup_expiry': true, 'expiry': 'Current Week'},
        {'side': 'Sell', 'option_type': 'Call', 'quantity': 1, 'strike_mode': 'ATM+N', 'strike_n': 2, 'delta': 0.30, 'use_setup_expiry': true, 'expiry': 'Current Week'},
      ],
      'tags': ['bull-call-spread', 'spread', 'technical'],
    },
  ),

  _PrebuiltStrategy(
    name: 'BANKNIFTY Bear Put Spread',
    category: 'Options',
    badge: 'SPREAD',
    description: 'Buy ATM Put + Sell OTM Put. Bearish with capped risk. RSI < 45 entry.',
    action: 'BUY',
    slPct: 50.0,
    targetPct: 100.0,
    timeframe: '15m',
    data: {
      'name': 'BANKNIFTY Bear Put Spread',
      'strategy_type': 'options',
      'market': 'NSE F&O',
      'category': 'options',
      'type': 'options_strategy',
      'underlying': 'BANKNIFTY',
      'stock': {'symbol': 'BANKNIFTY', 'name': 'BANKNIFTY', 'exchange': 'NSE'},
      'trade': {'action': 'BUY', 'order_type': 'MARKET', 'product_type': 'NRML'},
      'analysis': {},
      'entry_condition_type': 'at_market',
      'entry_condition_price': 0,
      'auto_execute': true,
      'status': 'active',
      'expiry': 'Current Week',
      'timeframe': '15m',
      'strategy_style': 'Spread',
      'lots': 1,
      'lot_size': 15,
      'sl_pct': 50.0,
      'target_pct': 100.0,
      'paper_trade': false,
      'trailing_sl': false,
      'entry_conditions': [
        {'lhs_type': 'Indicator', 'indicator': 'RSI', 'lhs_price': 'Close', 'param_a': '14', 'param_b': '', 'param_c': '', 'candle_src': 'Current Candle', 'timeframe': '', 'operator': '<', 'rhs_is_indicator': false, 'value_a': '45', 'value_b': '', 'rhs_period': '', 'logic': 'AND'},
        {'lhs_type': 'Indicator', 'indicator': 'EMA', 'lhs_price': 'Close', 'param_a': '20', 'param_b': '', 'param_c': '', 'candle_src': 'Current Candle', 'timeframe': '', 'operator': '<', 'rhs_is_indicator': true, 'value_a': '', 'value_b': 'EMA', 'rhs_period': '50', 'logic': 'AND'},
      ],
      'legs': [
        {'side': 'Buy', 'option_type': 'Put', 'quantity': 1, 'strike_mode': 'ATM+N', 'strike_n': 0, 'delta': 0.50, 'use_setup_expiry': true, 'expiry': 'Current Week'},
        {'side': 'Sell', 'option_type': 'Put', 'quantity': 1, 'strike_mode': 'ATM+N', 'strike_n': -2, 'delta': 0.30, 'use_setup_expiry': true, 'expiry': 'Current Week'},
      ],
      'tags': ['bear-put-spread', 'spread', 'bearish'],
    },
  ),

  _PrebuiltStrategy(
    name: 'NIFTY ATM Straddle',
    category: 'Options',
    badge: 'STRADDLE',
    description: 'Buy ATM Call + Buy ATM Put. Profits from large moves. IV 40–70.',
    action: 'BUY',
    slPct: 40.0,
    targetPct: 80.0,
    timeframe: '15m',
    data: {
      'name': 'NIFTY ATM Straddle',
      'strategy_type': 'options',
      'market': 'NSE F&O',
      'category': 'options',
      'type': 'options_strategy',
      'underlying': 'NIFTY',
      'stock': {'symbol': 'NIFTY', 'name': 'NIFTY', 'exchange': 'NSE'},
      'trade': {'action': 'BUY', 'order_type': 'MARKET', 'product_type': 'NRML'},
      'analysis': {},
      'entry_condition_type': 'at_market',
      'entry_condition_price': 0,
      'auto_execute': true,
      'status': 'active',
      'expiry': 'Current Week',
      'timeframe': '15m',
      'strategy_style': 'Buying',
      'lots': 1,
      'lot_size': 50,
      'sl_pct': 40.0,
      'target_pct': 80.0,
      'paper_trade': false,
      'trailing_sl': false,
      'entry_conditions': [
        {'lhs_type': 'Indicator', 'indicator': 'IV / IV Rank', 'lhs_price': 'Close', 'param_a': '', 'param_b': '', 'param_c': '', 'candle_src': 'Current Candle', 'timeframe': '', 'operator': '>', 'rhs_is_indicator': false, 'value_a': '40', 'value_b': '', 'rhs_period': '', 'logic': 'AND'},
        {'lhs_type': 'Indicator', 'indicator': 'IV / IV Rank', 'lhs_price': 'Close', 'param_a': '', 'param_b': '', 'param_c': '', 'candle_src': 'Current Candle', 'timeframe': '', 'operator': '<', 'rhs_is_indicator': false, 'value_a': '70', 'value_b': '', 'rhs_period': '', 'logic': 'AND'},
      ],
      'legs': [
        {'side': 'Buy', 'option_type': 'Call', 'quantity': 1, 'strike_mode': 'ATM+N', 'strike_n': 0, 'delta': 0.50, 'use_setup_expiry': true, 'expiry': 'Current Week'},
        {'side': 'Buy', 'option_type': 'Put', 'quantity': 1, 'strike_mode': 'ATM+N', 'strike_n': 0, 'delta': 0.50, 'use_setup_expiry': true, 'expiry': 'Current Week'},
      ],
      'tags': ['straddle', 'volatility', 'event-play'],
    },
  ),

  _PrebuiltStrategy(
    name: 'NIFTY Iron Condor',
    category: 'Options',
    badge: 'SELLING',
    description: 'Sell OTM strangle + buy wings. Sideways market profit. IV > 50.',
    action: 'SELL',
    slPct: 100.0,
    targetPct: 50.0,
    timeframe: '1H',
    data: {
      'name': 'NIFTY Iron Condor',
      'strategy_type': 'options',
      'market': 'NSE F&O',
      'category': 'options',
      'type': 'options_strategy',
      'underlying': 'NIFTY',
      'stock': {'symbol': 'NIFTY', 'name': 'NIFTY', 'exchange': 'NSE'},
      'trade': {'action': 'SELL', 'order_type': 'MARKET', 'product_type': 'NRML'},
      'analysis': {},
      'entry_condition_type': 'at_market',
      'entry_condition_price': 0,
      'auto_execute': true,
      'status': 'active',
      'expiry': 'Current Week',
      'timeframe': '1H',
      'strategy_style': 'Selling',
      'lots': 1,
      'lot_size': 50,
      'sl_pct': 100.0,
      'target_pct': 50.0,
      'paper_trade': false,
      'trailing_sl': false,
      'entry_conditions': [
        {'lhs_type': 'Indicator', 'indicator': 'IV / IV Rank', 'lhs_price': 'Close', 'param_a': '', 'param_b': '', 'param_c': '', 'candle_src': 'Current Candle', 'timeframe': '', 'operator': '>', 'rhs_is_indicator': false, 'value_a': '50', 'value_b': '', 'rhs_period': '', 'logic': 'AND'},
      ],
      'legs': [
        {'side': 'Buy', 'option_type': 'Put', 'quantity': 1, 'strike_mode': 'ATM+N', 'strike_n': -4, 'delta': 0.10, 'use_setup_expiry': true, 'expiry': 'Current Week'},
        {'side': 'Sell', 'option_type': 'Put', 'quantity': 1, 'strike_mode': 'ATM+N', 'strike_n': -2, 'delta': 0.20, 'use_setup_expiry': true, 'expiry': 'Current Week'},
        {'side': 'Sell', 'option_type': 'Call', 'quantity': 1, 'strike_mode': 'ATM+N', 'strike_n': 2, 'delta': 0.20, 'use_setup_expiry': true, 'expiry': 'Current Week'},
        {'side': 'Buy', 'option_type': 'Call', 'quantity': 1, 'strike_mode': 'ATM+N', 'strike_n': 4, 'delta': 0.10, 'use_setup_expiry': true, 'expiry': 'Current Week'},
      ],
      'tags': ['iron-condor', 'selling', 'sideways'],
    },
  ),

  // ══════════════════════════════════════════════════════════════════════
  // STOCKS STRATEGIES (8)
  // ══════════════════════════════════════════════════════════════════════

  _PrebuiltStrategy(
    name: 'EMA Crossover Swing',
    category: 'Stocks',
    badge: 'SWING',
    description: 'EMA(20) > EMA(50) with RSI > 55. Classic momentum swing strategy.',
    action: 'BUY',
    slPct: 3.0,
    targetPct: 6.0,
    timeframe: '1D',
    data: {
      'name': 'EMA Crossover Swing',
      'strategy_type': 'stocks',
      'market': 'NSE Equity',
      'category': 'stocks',
      'type': 'stocks_strategy',
      'underlying': 'RELIANCE',
      'stock': {'symbol': 'RELIANCE', 'name': 'Reliance Industries', 'exchange': 'NSE'},
      'trade': {'action': 'BUY', 'order_type': 'LIMIT', 'product_type': 'CNC'},
      'analysis': {},
      'entry_condition_type': 'above',
      'entry_condition_price': 2940,
      'auto_execute': true,
      'status': 'active',
      'timeframe': '1D',
      'strategy_style': 'Long',
      'shares': 10,
      'sl_pct': 3.0,
      'target_pct': 6.0,
      'paper_trade': false,
      'trailing_sl': true,
      'trailing_sl_mode': 'pct',
      'trailing_sl_value': 1.5,
      'entry_conditions': [
        {'lhs_type': 'Indicator', 'indicator': 'EMA', 'lhs_price': 'Close', 'param_a': '20', 'param_b': '', 'param_c': '', 'candle_src': 'Current Candle', 'timeframe': '', 'operator': '>', 'rhs_is_indicator': true, 'value_a': '', 'value_b': 'EMA', 'rhs_period': '50', 'logic': 'AND'},
        {'lhs_type': 'Indicator', 'indicator': 'RSI', 'lhs_price': 'Close', 'param_a': '14', 'param_b': '', 'param_c': '', 'candle_src': 'Current Candle', 'timeframe': '', 'operator': '>', 'rhs_is_indicator': false, 'value_a': '55', 'value_b': '', 'rhs_period': '', 'logic': 'AND'},
      ],
      'tags': ['ema-crossover', 'swing', 'momentum'],
    },
  ),

  _PrebuiltStrategy(
    name: 'VWAP Mean Reversion',
    category: 'Stocks',
    badge: 'INTRADAY',
    description: 'Enter long on dips below VWAP with reversal. Intraday scalping.',
    action: 'BUY',
    slPct: 0.5,
    targetPct: 1.0,
    timeframe: '5m',
    data: {
      'name': 'VWAP Mean Reversion',
      'strategy_type': 'stocks',
      'market': 'NSE Equity',
      'category': 'stocks',
      'type': 'stocks_strategy',
      'underlying': 'HDFCBANK',
      'stock': {'symbol': 'HDFCBANK', 'name': 'HDFC Bank', 'exchange': 'NSE'},
      'trade': {'action': 'BUY', 'order_type': 'MARKET', 'product_type': 'MIS'},
      'analysis': {},
      'entry_condition_type': 'at_market',
      'entry_condition_price': 0,
      'auto_execute': true,
      'status': 'active',
      'timeframe': '5m',
      'strategy_style': 'Long',
      'shares': 20,
      'sl_pct': 0.5,
      'target_pct': 1.0,
      'paper_trade': false,
      'trailing_sl': false,
      'entry_conditions': [
        {'lhs_type': 'Price', 'indicator': 'VWAP', 'lhs_price': 'Close', 'param_a': '', 'param_b': '', 'param_c': '', 'candle_src': 'Current Candle', 'timeframe': '', 'operator': '<', 'rhs_is_indicator': true, 'value_a': '', 'value_b': 'VWAP', 'rhs_period': '', 'logic': 'AND'},
        {'lhs_type': 'Indicator', 'indicator': 'RSI', 'lhs_price': 'Close', 'param_a': '9', 'param_b': '', 'param_c': '', 'candle_src': 'Current Candle', 'timeframe': '', 'operator': '>', 'rhs_is_indicator': false, 'value_a': '45', 'value_b': '', 'rhs_period': '', 'logic': 'AND'},
      ],
      'tags': ['vwap', 'intraday', 'mean-reversion'],
    },
  ),

  _PrebuiltStrategy(
    name: 'RSI Oversold Reversal',
    category: 'Stocks',
    badge: 'REVERSAL',
    description: 'RSI < 35 at support. Buy the bounce with tight SL.',
    action: 'BUY',
    slPct: 2.5,
    targetPct: 5.0,
    timeframe: '1D',
    data: {
      'name': 'RSI Oversold Reversal',
      'strategy_type': 'stocks',
      'market': 'NSE Equity',
      'category': 'stocks',
      'type': 'stocks_strategy',
      'underlying': 'ICICIBANK',
      'stock': {'symbol': 'ICICIBANK', 'name': 'ICICI Bank', 'exchange': 'NSE'},
      'trade': {'action': 'BUY', 'order_type': 'LIMIT', 'product_type': 'CNC'},
      'analysis': {},
      'entry_condition_type': 'above',
      'entry_condition_price': 1200,
      'auto_execute': true,
      'status': 'active',
      'timeframe': '1D',
      'strategy_style': 'Long',
      'shares': 25,
      'sl_pct': 2.5,
      'target_pct': 5.0,
      'paper_trade': false,
      'trailing_sl': false,
      'entry_conditions': [
        {'lhs_type': 'Indicator', 'indicator': 'RSI', 'lhs_price': 'Close', 'param_a': '14', 'param_b': '', 'param_c': '', 'candle_src': 'Current Candle', 'timeframe': '', 'operator': '<', 'rhs_is_indicator': false, 'value_a': '35', 'value_b': '', 'rhs_period': '', 'logic': 'AND'},
      ],
      'tags': ['rsi', 'reversal', 'support-bounce'],
    },
  ),

  _PrebuiltStrategy(
    name: 'Volume Breakout',
    category: 'Stocks',
    badge: 'BREAKOUT',
    description: 'Breakout above resistance with 2× volume. RSI > 60.',
    action: 'BUY',
    slPct: 2.0,
    targetPct: 7.0,
    timeframe: '1D',
    data: {
      'name': 'Volume Breakout',
      'strategy_type': 'stocks',
      'market': 'NSE Equity',
      'category': 'stocks',
      'type': 'stocks_strategy',
      'underlying': 'INFY',
      'stock': {'symbol': 'INFY', 'name': 'Infosys', 'exchange': 'NSE'},
      'trade': {'action': 'BUY', 'order_type': 'LIMIT', 'product_type': 'CNC'},
      'analysis': {},
      'entry_condition_type': 'above',
      'entry_condition_price': 1850,
      'auto_execute': true,
      'status': 'active',
      'timeframe': '1D',
      'strategy_style': 'Long',
      'shares': 15,
      'sl_pct': 2.0,
      'target_pct': 7.0,
      'paper_trade': false,
      'trailing_sl': true,
      'trailing_sl_mode': 'pct',
      'trailing_sl_value': 1.5,
      'entry_conditions': [
        {'lhs_type': 'Indicator', 'indicator': 'EMA', 'lhs_price': 'Close', 'param_a': '20', 'param_b': '', 'param_c': '', 'candle_src': 'Current Candle', 'timeframe': '', 'operator': '>', 'rhs_is_indicator': true, 'value_a': '', 'value_b': 'EMA', 'rhs_period': '50', 'logic': 'AND'},
        {'lhs_type': 'Indicator', 'indicator': 'RSI', 'lhs_price': 'Close', 'param_a': '14', 'param_b': '', 'param_c': '', 'candle_src': 'Current Candle', 'timeframe': '', 'operator': '>', 'rhs_is_indicator': false, 'value_a': '60', 'value_b': '', 'rhs_period': '', 'logic': 'AND'},
      ],
      'tags': ['breakout', 'momentum', 'volume'],
    },
  ),

  _PrebuiltStrategy(
    name: 'MACD Crossover Swing',
    category: 'Stocks',
    badge: 'MOMENTUM',
    description: 'MACD bullish crossover on daily. RSI 50–70 zone.',
    action: 'BUY',
    slPct: 2.5,
    targetPct: 8.0,
    timeframe: '1D',
    data: {
      'name': 'MACD Crossover Swing',
      'strategy_type': 'stocks',
      'market': 'NSE Equity',
      'category': 'stocks',
      'type': 'stocks_strategy',
      'underlying': 'TCS',
      'stock': {'symbol': 'TCS', 'name': 'Tata Consultancy Services', 'exchange': 'NSE'},
      'trade': {'action': 'BUY', 'order_type': 'LIMIT', 'product_type': 'CNC'},
      'analysis': {},
      'entry_condition_type': 'above',
      'entry_condition_price': 4200,
      'auto_execute': true,
      'status': 'active',
      'timeframe': '1D',
      'strategy_style': 'Long',
      'shares': 5,
      'sl_pct': 2.5,
      'target_pct': 8.0,
      'paper_trade': false,
      'trailing_sl': false,
      'entry_conditions': [
        {'lhs_type': 'Indicator', 'indicator': 'MACD', 'lhs_price': 'Close', 'param_a': '12', 'param_b': '26', 'param_c': '', 'candle_src': 'Current Candle', 'timeframe': '', 'operator': '>', 'rhs_is_indicator': false, 'value_a': '0', 'value_b': '', 'rhs_period': '', 'logic': 'AND'},
        {'lhs_type': 'Indicator', 'indicator': 'RSI', 'lhs_price': 'Close', 'param_a': '14', 'param_b': '', 'param_c': '', 'candle_src': 'Current Candle', 'timeframe': '', 'operator': '>', 'rhs_is_indicator': false, 'value_a': '50', 'value_b': '', 'rhs_period': '', 'logic': 'AND'},
      ],
      'tags': ['macd', 'swing', 'momentum'],
    },
  ),

  _PrebuiltStrategy(
    name: 'Bollinger Band Squeeze',
    category: 'Stocks',
    badge: 'BREAKOUT',
    description: 'BB width < 10% then breakout above upper band. Volatility expansion.',
    action: 'BUY',
    slPct: 2.0,
    targetPct: 6.0,
    timeframe: '1H',
    data: {
      'name': 'Bollinger Band Squeeze',
      'strategy_type': 'stocks',
      'market': 'NSE Equity',
      'category': 'stocks',
      'type': 'stocks_strategy',
      'underlying': 'WIPRO',
      'stock': {'symbol': 'WIPRO', 'name': 'Wipro', 'exchange': 'NSE'},
      'trade': {'action': 'BUY', 'order_type': 'LIMIT', 'product_type': 'CNC'},
      'analysis': {},
      'entry_condition_type': 'above',
      'entry_condition_price': 450,
      'auto_execute': true,
      'status': 'active',
      'timeframe': '1H',
      'strategy_style': 'Long',
      'shares': 50,
      'sl_pct': 2.0,
      'target_pct': 6.0,
      'paper_trade': false,
      'trailing_sl': true,
      'trailing_sl_mode': 'pct',
      'trailing_sl_value': 1.0,
      'entry_conditions': [
        {'lhs_type': 'Indicator', 'indicator': 'Bollinger Bands', 'lhs_price': 'Close', 'param_a': '20', 'param_b': '2', 'param_c': '', 'candle_src': 'Current Candle', 'timeframe': '', 'operator': '>', 'rhs_is_indicator': false, 'value_a': '0', 'value_b': '', 'rhs_period': '', 'logic': 'AND'},
        {'lhs_type': 'Indicator', 'indicator': 'RSI', 'lhs_price': 'Close', 'param_a': '14', 'param_b': '', 'param_c': '', 'candle_src': 'Current Candle', 'timeframe': '', 'operator': '>', 'rhs_is_indicator': false, 'value_a': '55', 'value_b': '', 'rhs_period': '', 'logic': 'AND'},
      ],
      'tags': ['bollinger', 'squeeze', 'breakout'],
    },
  ),

  _PrebuiltStrategy(
    name: 'Supertrend Momentum',
    category: 'Stocks',
    badge: 'TREND',
    description: 'Supertrend flips bullish on 15m chart. EMA(50) support below.',
    action: 'BUY',
    slPct: 1.5,
    targetPct: 4.0,
    timeframe: '15m',
    data: {
      'name': 'Supertrend Momentum',
      'strategy_type': 'stocks',
      'market': 'NSE Equity',
      'category': 'stocks',
      'type': 'stocks_strategy',
      'underlying': 'AXISBANK',
      'stock': {'symbol': 'AXISBANK', 'name': 'Axis Bank', 'exchange': 'NSE'},
      'trade': {'action': 'BUY', 'order_type': 'MARKET', 'product_type': 'MIS'},
      'analysis': {},
      'entry_condition_type': 'at_market',
      'entry_condition_price': 0,
      'auto_execute': true,
      'status': 'active',
      'timeframe': '15m',
      'strategy_style': 'Long',
      'shares': 30,
      'sl_pct': 1.5,
      'target_pct': 4.0,
      'paper_trade': false,
      'trailing_sl': true,
      'trailing_sl_mode': 'pct',
      'trailing_sl_value': 0.8,
      'entry_conditions': [
        {'lhs_type': 'Indicator', 'indicator': 'Supertrend', 'lhs_price': 'Close', 'param_a': '10', 'param_b': '3', 'param_c': '', 'candle_src': 'Current Candle', 'timeframe': '', 'operator': '>', 'rhs_is_indicator': false, 'value_a': '0', 'value_b': '', 'rhs_period': '', 'logic': 'AND'},
        {'lhs_type': 'Indicator', 'indicator': 'EMA', 'lhs_price': 'Close', 'param_a': '50', 'param_b': '', 'param_c': '', 'candle_src': 'Current Candle', 'timeframe': '', 'operator': '>', 'rhs_is_indicator': false, 'value_a': '', 'value_b': '', 'rhs_period': '', 'logic': 'AND'},
      ],
      'tags': ['supertrend', 'momentum', 'intraday'],
    },
  ),

  _PrebuiltStrategy(
    name: 'Gap & Go Intraday',
    category: 'Stocks',
    badge: 'INTRADAY',
    description: 'Morning gap-up > 2% with volume. Ride the momentum.',
    action: 'BUY',
    slPct: 1.0,
    targetPct: 3.0,
    timeframe: '5m',
    data: {
      'name': 'Gap & Go Intraday',
      'strategy_type': 'stocks',
      'market': 'NSE Equity',
      'category': 'stocks',
      'type': 'stocks_strategy',
      'underlying': 'BHARTIARTL',
      'stock': {'symbol': 'BHARTIARTL', 'name': 'Bharti Airtel', 'exchange': 'NSE'},
      'trade': {'action': 'BUY', 'order_type': 'MARKET', 'product_type': 'MIS'},
      'analysis': {},
      'entry_condition_type': 'at_market',
      'entry_condition_price': 0,
      'auto_execute': true,
      'status': 'active',
      'timeframe': '5m',
      'strategy_style': 'Long',
      'shares': 25,
      'sl_pct': 1.0,
      'target_pct': 3.0,
      'paper_trade': false,
      'trailing_sl': true,
      'trailing_sl_mode': 'pct',
      'trailing_sl_value': 0.5,
      'entry_conditions': [
        {'lhs_type': 'Indicator', 'indicator': 'RSI', 'lhs_price': 'Close', 'param_a': '14', 'param_b': '', 'param_c': '', 'candle_src': 'Current Candle', 'timeframe': '', 'operator': '>', 'rhs_is_indicator': false, 'value_a': '60', 'value_b': '', 'rhs_period': '', 'logic': 'AND'},
      ],
      'tags': ['gap-up', 'intraday', 'momentum'],
    },
  ),
];

// ─────────────────────────────────────────────────────────────────────────────
// Deploy Duration — model + bottom sheet
// ─────────────────────────────────────────────────────────────────────────────

class _DeployDuration {
  const _DeployDuration({required this.duration, this.customDate});
  final String duration;      // 'today' | '1w' | '30d' | 'forever' | 'custom'
  final DateTime? customDate; // used only when duration == 'custom'
}

class _DeployDurationSheet extends StatefulWidget {
  const _DeployDurationSheet({this.extraBottomPad = 0});
  final double extraBottomPad;
  @override
  State<_DeployDurationSheet> createState() => _DeployDurationSheetState();
}

class _DeployDurationSheetState extends State<_DeployDurationSheet> {
  String    _selected   = 'forever';
  DateTime? _customDate;

  String _subtitle(String dur) {
    if (dur == 'today')   return 'Expires at 11:59 PM IST today';
    if (dur == '1w')      return 'Engine watches for 7 days';
    if (dur == '30d')     return 'Engine watches for 30 days';
    if (dur == 'custom' && _customDate != null)
      return 'Expires ${_customDate!.day}/${_customDate!.month}/${_customDate!.year}';
    return 'Watches until you cancel manually';
  }

  IconData _icon(String dur) {
    if (dur == 'today')   return Icons.wb_sunny_rounded;
    if (dur == '1w')      return Icons.date_range_rounded;
    if (dur == '30d')     return Icons.calendar_month_rounded;
    if (dur == 'custom')  return Icons.edit_calendar_rounded;
    return Icons.all_inclusive_rounded;
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: _S.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.fromLTRB(20, 12, 20, 32 + widget.extraBottomPad),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Handle
          Center(
            child: Container(
              width: 36, height: 4,
              margin: const EdgeInsets.only(bottom: 20),
              decoration: BoxDecoration(
                color: _S.t3.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const Text(
            '⏱  How long should it watch?',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _S.t1),
          ),
          const SizedBox(height: 4),
          const Text(
            'Engine auto-cancels the strategy if entry is not triggered before the expiry.',
            style: TextStyle(fontSize: 12, color: _S.t3),
          ),
          const SizedBox(height: 20),
          // Duration options
          ...['today', '1w', '30d', 'forever'].map((opt) {
            final labels = {'today': 'Today Only', '1w': '1 Week', '30d': '30 Days', 'forever': 'No Expiry'};
            final sel = _selected == opt;
            return GestureDetector(
              onTap: () => setState(() => _selected = opt),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                decoration: BoxDecoration(
                  color: sel ? _S.violet.withValues(alpha: 0.08) : _S.surface2,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: sel ? _S.violet : _S.divider,
                    width: sel ? 1.5 : 1,
                  ),
                ),
                child: Row(children: [
                  Container(
                    width: 36, height: 36,
                    decoration: BoxDecoration(
                      color: sel ? _S.violet.withValues(alpha: 0.12) : _S.t3.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(_icon(opt), size: 18, color: sel ? _S.violet : _S.t3),
                  ),
                  const SizedBox(width: 14),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(labels[opt]!, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: sel ? _S.violet : _S.t1)),
                    Text(_subtitle(opt), style: const TextStyle(fontSize: 11, color: _S.t3)),
                  ])),
                  if (sel)
                    const Icon(Icons.check_circle_rounded, color: _S.violet, size: 20),
                ]),
              ),
            );
          }),
          // Custom date picker
          GestureDetector(
            onTap: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: _customDate ?? DateTime.now().add(const Duration(days: 7)),
                firstDate: DateTime.now().add(const Duration(days: 1)),
                lastDate: DateTime.now().add(const Duration(days: 365)),
                builder: (ctx, child) => Theme(
                  data: Theme.of(ctx).copyWith(
                    colorScheme: const ColorScheme.light(primary: _S.violet),
                  ),
                  child: child!,
                ),
              );
              if (picked != null) setState(() { _selected = 'custom'; _customDate = picked; });
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              margin: const EdgeInsets.only(bottom: 20),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: _selected == 'custom' ? _S.violet.withValues(alpha: 0.08) : _S.surface2,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: _selected == 'custom' ? _S.violet : _S.divider,
                  width: _selected == 'custom' ? 1.5 : 1,
                ),
              ),
              child: Row(children: [
                Container(
                  width: 36, height: 36,
                  decoration: BoxDecoration(
                    color: _selected == 'custom' ? _S.violet.withValues(alpha: 0.12) : _S.t3.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.edit_calendar_rounded, size: 18, color: _selected == 'custom' ? _S.violet : _S.t3),
                ),
                const SizedBox(width: 14),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Custom Date', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _selected == 'custom' ? _S.violet : _S.t1)),
                  Text(_subtitle('custom'), style: const TextStyle(fontSize: 11, color: _S.t3)),
                ])),
                if (_selected == 'custom')
                  const Icon(Icons.check_circle_rounded, color: _S.violet, size: 20),
              ]),
            ),
          ),
          // Confirm button
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: _S.violet,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                elevation: 0,
              ),
              onPressed: () => Navigator.pop(
                context,
                _DeployDuration(duration: _selected, customDate: _customDate),
              ),
              child: const Text('Deploy Strategy', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            ),
          ),
        ],
      ),
    );
  }
}


// Compact Trade Flow presentation. Existing strategy operations are unchanged.
// UI-only comparison; shared by Admin and Mine cards.
enum StrategyFooterStyle { minimal, asymmetric }
final ValueNotifier<StrategyFooterStyle> _strategyFooterStyle =
ValueNotifier<StrategyFooterStyle>(StrategyFooterStyle.minimal);

class _TradeFlowCard extends StatefulWidget {
  const _TradeFlowCard({super.key, required this.name, required this.symbol,
    required this.category, required this.type, required this.status,
    required this.statusColor, required this.isBuy, required this.quantity,
    required this.paperTrade, required this.entry, required this.sl,
    required this.target, required this.price, required this.isClosed,
    required this.pnl, required this.pnlPct, required this.primaryLabel,
    required this.primaryColor, required this.onPrimary, required this.rejection,
    required this.details, required this.payoff, required this.actions,
    required this.onOpen, required this.configuration});
  final String name, symbol, category, type, status;
  final Color statusColor, primaryColor;
  final bool isBuy, paperTrade, isClosed;
  final int quantity;
  final double entry, sl, target;
  final double? price, pnl, pnlPct;
  final String? primaryLabel, rejection;
  final VoidCallback onPrimary;
  final List<String> details;
  final Widget? payoff;
  final Map<String, VoidCallback> actions;
  final VoidCallback onOpen;
  final Map<String, String> configuration;
  @override
  State<_TradeFlowCard> createState() => _TradeFlowCardState();
}

class _TradeFlowCardState extends State<_TradeFlowCard> {
  bool _expanded = false;
  bool _menuOpen = false;
  static const double neonIntensity = .35;

  List<Color> get _panelColors {
    final w = widget;
    if (w.rejection != null || (w.pnl ?? w.pnlPct ?? 0) < 0 || w.statusColor == _S.loss) {
      return const [Color(0xFF783047), Color(0xFFB43A55), Color(0xFFCB667A)];
    }
    if (w.status == 'Watching') return const [Color(0xFF70501C), Color(0xFF916523), Color(0xFFA78039)];
    if (w.status == 'Draft') return const [Color(0xFF35465D), Color(0xFF526C87), Color(0xFF627C96)];
    if (w.isClosed) return const [Color(0xFF075445), Color(0xFF087F59), Color(0xFF27856E)];
    return const [Color(0xFF064C58), Color(0xFF087F83), Color(0xFF32659D)];
  }

  IconData _actionIcon(String value) {
    switch (value) {
      case 'Backtest': return Icons.analytics_outlined;
      case 'Edit': return Icons.edit_outlined;
      case 'Delete': return Icons.delete_outline_rounded;
      default: return Icons.open_in_new_rounded;
    }
  }

  Widget _menu() {
    final w = widget;
    final actions = <String, VoidCallback>{'View strategy': w.onOpen, ...w.actions};
    return PopupMenuButton<String>(
      tooltip: 'Strategy actions', padding: EdgeInsets.zero,
      position: PopupMenuPosition.under,
      color: const Color(0xFFF0FAF8), surfaceTintColor: Colors.transparent,
      elevation: 12, shadowColor: const Color(0x4014253C),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: Colors.white)),
      onOpened: () => setState(() => _menuOpen = true),
      onCanceled: () { if (mounted) setState(() => _menuOpen = false); },
      onSelected: (value) { if (mounted) setState(() => _menuOpen = false); actions[value]?.call(); },
      itemBuilder: (_) => [
        const PopupMenuItem<String>(enabled: false, height: 30, child: Text('STRATEGY ACTIONS', style: TextStyle(fontSize: 10, letterSpacing: 1, fontWeight: FontWeight.w700, color: _S.t3))),
        for (final value in actions.keys) ...[
          if (value == 'Delete') const PopupMenuDivider(),
          PopupMenuItem<String>(value: value, height: 48, child: Row(children: [
            Container(width: 30, height: 30, decoration: BoxDecoration(color: value == 'Delete' ? _S.lossBg : const Color(0xFFD6EEEB), borderRadius: BorderRadius.circular(8)), child: Icon(_actionIcon(value), size: 17, color: value == 'Delete' ? _S.loss : _S.violet)),
            const SizedBox(width: 10),
            Expanded(child: Text(value == 'Backtest' ? 'Run backtest' : value == 'Edit' ? 'Edit strategy' : value == 'Delete' ? 'Delete strategy' : value, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: value == 'Delete' ? _S.loss : _S.t1))),
            const Icon(Icons.chevron_right_rounded, size: 16, color: _S.t3),
          ])),
        ],
      ],
      child: AnimatedContainer(duration: const Duration(milliseconds: 180), width: 44, height: 44,
          decoration: BoxDecoration(gradient: LinearGradient(colors: _menuOpen ? const [Color(0xFF087F83), Color(0xFF32659D)] : const [Color(0xEEFFFFFF), Color(0xFFD1EAE6)]), borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.white), boxShadow: const [BoxShadow(color: Color(0x14087F83), blurRadius: 7, offset: Offset(0, 3))]),
          child: Icon(Icons.more_vert_rounded, size: 21, color: _menuOpen ? Colors.white : _S.violet)),
    );
  }

  Widget _panel() {
    final w = widget;
    final hasPnl = w.pnl != null || w.pnlPct != null;
    final amount = w.pnl != null ? '${w.pnl! < 0 ? '−' : '+'}₹${w.pnl!.abs().toStringAsFixed(2)}' : w.pnlPct != null ? '${w.pnlPct! >= 0 ? '+' : ''}${w.pnlPct!.toStringAsFixed(2)}%' : w.rejection != null ? 'Order rejected' : w.status == 'Watching' ? (_isMarketOpen() ? 'Awaiting entry' : 'Market closed') : w.status == 'Draft' ? 'Ready to deploy' : w.isClosed ? 'P&L unavailable' : 'Monitoring';
    final rr = w.details.where((v) => v.startsWith('R:R ')).toList();
    return AnimatedContainer(duration: const Duration(milliseconds: 250),
      decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: _panelColors), borderRadius: BorderRadius.circular(13), boxShadow: const [BoxShadow(color: Color(0x2014253C), blurRadius: 10, offset: Offset(0, 4))]),
      child: ClipRRect(borderRadius: BorderRadius.circular(13), child: Stack(children: [
        Positioned(top: -75, right: -36, child: IgnorePointer(child: SizedBox(width: 200, height: 200, child: Stack(alignment: Alignment.center, children: [for (final size in [120.0, 160.0, 200.0]) Container(width: size, height: size, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0x24FFFFFF))))])))),
        Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Expanded(child: Text(w.isClosed ? 'REALISED P&L' : hasPnl ? 'LIVE P&L' : 'ENGINE STATUS', style: const TextStyle(color: Color(0xE6FFFFFF), fontSize: 10, fontWeight: FontWeight.w600, letterSpacing: .7))),
            // Market closed chip — only shown on watching strategies outside market hours
            if (w.status == 'Watching' && !_isMarketOpen()) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0x33000000),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0x55FFFFFF)),
                ),
                child: const Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.nights_stay_rounded, color: Color(0xFFFFD580), size: 10),
                  SizedBox(width: 4),
                  Text('Market closed', style: TextStyle(color: Color(0xFFFFD580), fontSize: 9, fontWeight: FontWeight.w700, letterSpacing: 0.3)),
                ]),
              ),
            ],
            const SizedBox(width: 6),
            Flexible(child: Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5), decoration: BoxDecoration(color: const Color(0x26FFFFFF), border: Border.all(color: const Color(0x40FFFFFF)), borderRadius: BorderRadius.circular(7)), child: Row(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.circle, color: Colors.white, size: 6), const SizedBox(width: 5), Flexible(child: Text(w.status, style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700)))]))),
          ]),
          const SizedBox(height: 10),
          Row(children: [Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(amount, style: _S.mono(size: hasPnl ? 27 : 18, weight: FontWeight.w800, color: Colors.white))),
            if (w.pnl != null && w.pnlPct != null) Text('${w.pnlPct! >= 0 ? '+' : ''}${w.pnlPct!.toStringAsFixed(2)}%', style: const TextStyle(color: Color(0xE6FFFFFF), fontSize: 11)),
          ])), const SizedBox(width: 8), Column(crossAxisAlignment: CrossAxisAlignment.end, children: [Text(w.isBuy ? 'BUY' : 'SELL', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)), Text('Qty ${w.quantity}', style: const TextStyle(color: Color(0xE6FFFFFF), fontSize: 10))])]),
          const SizedBox(height: 8), const Divider(height: 1, color: Color(0x40FFFFFF)), const SizedBox(height: 7),
          Row(children: [Expanded(child: Text('${w.configuration['Product Type']} · ${w.configuration['Order Type']}', style: const TextStyle(color: Color(0xE6FFFFFF), fontSize: 10))), if (rr.isNotEmpty) Flexible(child: Text(rr.first, textAlign: TextAlign.end, style: const TextStyle(color: Color(0xE6FFFFFF), fontSize: 10)))]),
        ])),
      ])),
    );
  }

  Widget _details() => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xD9FFFFFF), Color(0xBBDCECF5)]), border: Border.all(color: Colors.white), borderRadius: BorderRadius.circular(12)),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Row(children: [Icon(Icons.tune_rounded, size: 17, color: _S.violet), SizedBox(width: 7), Expanded(child: Text('Strategy configuration', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: _S.t1)))]),
      const Divider(height: 18, color: _S.divider),
      LayoutBuilder(builder: (context, c) => Wrap(spacing: 10, runSpacing: 12, children: [for (final e in widget.configuration.entries) SizedBox(width: c.maxWidth < 200 ? c.maxWidth : (c.maxWidth - 10) / 2, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(e.key, style: const TextStyle(color: _S.t3, fontSize: 10)), const SizedBox(height: 3), Text(e.value, style: const TextStyle(color: _S.t1, fontSize: 12, fontWeight: FontWeight.w700))]))])),
      if (widget.details.isNotEmpty) ...[const Divider(height: 20, color: _S.divider), Text(widget.details.join(' · '), style: const TextStyle(color: _S.t2, fontSize: 11, height: 1.5))],
      if (widget.payoff != null) ...[const SizedBox(height: 10), widget.payoff!],
      const SizedBox(height: 10),
      TextButton(onPressed: widget.onOpen, style: TextButton.styleFrom(backgroundColor: const Color(0xFFD8EEEC), minimumSize: const Size(0, 44), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9))), child: const Row(children: [Expanded(child: Text('View Full Strategy', style: TextStyle(color: _S.violet, fontSize: 12, fontWeight: FontWeight.w700))), Icon(Icons.arrow_forward_rounded, size: 16, color: _S.violet)])),
    ]),
  );

  Widget _footer() {
    final w = widget;
    final color = w.primaryLabel == null ? _S.violet : w.primaryColor;
    final icon = switch (w.primaryLabel) {
      'Deploy Strategy' => Icons.rocket_launch_outlined,
      'Redeploy' => Icons.refresh_rounded,
      'Cancel Watch' => Icons.pause_circle_outline_rounded,
      'Stop & Close' => Icons.stop_circle_outlined,
      _ => Icons.open_in_new_rounded,
    };
    return ValueListenableBuilder<StrategyFooterStyle>(
      valueListenable: _strategyFooterStyle,
      builder: (context, style, _) {
        final minimal = style == StrategyFooterStyle.minimal;
        final primary = Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(minimal ? 8 : 10),
          child: Ink(
            decoration: BoxDecoration(
              color: minimal ? color : null,
              gradient: minimal ? null : LinearGradient(colors: [color, Color.lerp(color, const Color(0xFF32659D), .20)!]),
              borderRadius: BorderRadius.circular(minimal ? 8 : 10),
              boxShadow: minimal ? null : [BoxShadow(color: color.withValues(alpha: .22), blurRadius: 8, offset: const Offset(0, 3))],
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(minimal ? 8 : 10),
              onTap: w.primaryLabel != null ? w.onPrimary : w.onOpen,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(icon, size: 17, color: Colors.white),
                  const SizedBox(width: 6),
                  Flexible(child: Text(w.primaryLabel ?? 'View Strategy', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700))),
                ]),
              ),
            ),
          ),
        );
        final secondary = TextButton(
          onPressed: () => setState(() => _expanded = !_expanded),
          style: TextButton.styleFrom(
            minimumSize: const Size(0, 44),
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 9),
            foregroundColor: const Color(0xFF075E63),
            backgroundColor: minimal ? Colors.transparent : Colors.white.withValues(alpha: .55),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: minimal ? BorderSide.none : const BorderSide(color: Colors.white)),
          ),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Flexible(child: Text(_expanded ? 'Less Details' : 'More Details', textAlign: TextAlign.center, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700))),
            const SizedBox(width: 3),
            AnimatedRotation(turns: _expanded ? .5 : 0, duration: const Duration(milliseconds: 200), child: const Icon(Icons.expand_more_rounded, size: 17)),
          ]),
        );
        return Row(children: [
          Expanded(flex: minimal ? 3 : 5, child: primary),
          const SizedBox(width: 8),
          Expanded(flex: minimal ? 2 : 3, child: secondary),
        ]);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final meta = [w.symbol, w.type, w.category, if (w.paperTrade) 'Paper'].where((v) => v.isNotEmpty).toSet().join(' · ');
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.lerp(const Color(0xFFF5FCFA), const Color(0xFF57E3C6), neonIntensity)!, const Color(0xFFF0FAF8), Color.lerp(const Color(0xFFEAF5FA), const Color(0xFF74A4F4), neonIntensity)!]), borderRadius: BorderRadius.circular(18), border: Border.all(color: const Color(0xFFA8DED7)), boxShadow: const [BoxShadow(color: Color(0x18087F83), blurRadius: 16, offset: Offset(0, 5))]),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [Container(width: 38, height: 38, alignment: Alignment.center, decoration: BoxDecoration(gradient: const LinearGradient(colors: [Colors.white, Color(0xFFBCDDD9)]), borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.white)), child: Text(w.symbol.isNotEmpty ? w.symbol.substring(0, 1).toUpperCase() : 'S', style: const TextStyle(color: _S.violet, fontSize: 18, fontWeight: FontWeight.w800))), const SizedBox(width: 10), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(w.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _S.t1, fontSize: 15, fontWeight: FontWeight.w800)), const SizedBox(height: 3), Text(meta, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _S.t2, fontSize: 11))])), const SizedBox(width: 6), _menu()]),
        const SizedBox(height: 12), _panel(),
        if (w.rejection != null) ...[const SizedBox(height: 8), _RejectionRow(reason: w.rejection!)],
        const SizedBox(height: 12),
        _TradeFlowTrack(entry: w.entry, sl: w.sl, target: w.target, price: w.price, isBuy: w.isBuy, priceLabel: w.isClosed ? 'Exit' : 'LTP'),
        const SizedBox(height: 8), const Divider(height: 1, color: Color(0x8091C8CE)), const SizedBox(height: 9),
        _footer(),
        AnimatedSize(duration: const Duration(milliseconds: 220), curve: Curves.easeInOut, alignment: Alignment.topCenter, child: _expanded ? Padding(padding: const EdgeInsets.only(top: 12), child: _details()) : const SizedBox(width: double.infinity)),
      ]),
    );
  }
}

class _TradeFlowTrack extends StatelessWidget {
  const _TradeFlowTrack({required this.entry, required this.sl, required this.target,
    required this.price, required this.isBuy, required this.priceLabel});
  final double entry, sl, target;
  final double? price;
  final bool isBuy;
  final String priceLabel;
  bool _valid(double? v) => v != null && v.isFinite && v > 0;
  String _fmt(double? v) => _valid(v) ? v!.toStringAsFixed(2) : '—';
  @override
  Widget build(BuildContext context) {
    final validRange = _valid(sl) && _valid(entry) && _valid(target) &&
        (isBuy ? sl < entry && entry < target : sl > entry && entry > target);
    final hasPrice = _valid(price);
    return Column(children: [
      if (validRange) ...[
        LayoutBuilder(builder: (context, constraints) {
          final width = constraints.maxWidth;
          const inset = 8.0;
          final span = width > 16 ? width - 16 : 0.0;
          double fraction(double value) => ((value - sl) / (target - sl)).clamp(0.0, 1.0).toDouble();
          final entryX = inset + span * fraction(entry);
          final priceX = hasPrice ? inset + span * fraction(price!) : entryX;
          final outside = hasPrice && ((price! - sl) / (target - sl) < 0 || (price! - sl) / (target - sl) > 1);
          final bubbleWidth = width < 110 ? width : 110.0;
          return SizedBox(height: 59, child: Stack(clipBehavior: Clip.none, children: [
            Positioned(left: inset, right: inset, top: 32, child: Container(height: 5,
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(4), gradient: LinearGradient(
                  colors: const [Color(0xFFE4A5B1), Color(0xFFD5E0ED), Color(0xFF72BCA4)],
                  stops: [0, fraction(entry), 1],
                )))),
            for (final marker in [(inset, _S.loss), (entryX, _S.t3), (inset + span, _S.profit)])
              Positioned(left: marker.$1 - 4, top: 30, child: Container(width: 9, height: 9,
                  decoration: BoxDecoration(color: marker.$2, shape: BoxShape.circle))),
            if (hasPrice) ...[
              Positioned(left: (priceX - bubbleWidth / 2).clamp(0.0, width - bubbleWidth).toDouble(), top: 0,
                  width: bubbleWidth, child: Container(padding: const EdgeInsets.symmetric(vertical: 4),
                      decoration: BoxDecoration(color: _S.violet, borderRadius: BorderRadius.circular(6)),
                      child: Text('$priceLabel ${_fmt(price)}${outside ? (fraction(price!) == 0 ? ' ‹' : ' ›') : ''}',
                          maxLines: 1, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700)))),
              Positioned(left: priceX - .5, top: 21, child: Container(width: 1, height: 13, color: _S.violet)),
              Positioned(left: priceX - 6, top: 28, child: Container(width: 13, height: 13,
                  decoration: BoxDecoration(color: _S.violet, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)))),
            ],
            const Positioned(left: 0, top: 45, child: Text('SL', style: TextStyle(fontSize: 10, color: _S.loss))),
            const Positioned(right: 0, top: 45, child: Text('Target', style: TextStyle(fontSize: 10, color: _S.profit))),
          ]));
        }),
      ],
      Row(children: [
        _PriceCol(label: 'SL', value: _fmt(sl), valueColor: _S.loss),
        _PriceCol(label: 'Entry', value: _fmt(entry), valueColor: _S.t1),
        _PriceCol(label: priceLabel, value: _fmt(price), valueColor: _S.violet, highlight: true),
        _PriceCol(label: 'Target', value: _fmt(target), valueColor: _S.profit),
      ]),
    ]);
  }
}
