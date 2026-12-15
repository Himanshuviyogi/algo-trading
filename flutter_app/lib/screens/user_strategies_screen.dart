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
  const UserStrategiesScreen({super.key});

  @override
  State<UserStrategiesScreen> createState() => _UserStrategiesScreenState();
}

class _UserStrategiesScreenState extends State<UserStrategiesScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tab;
  _StatusFilter _filter = _StatusFilter.all;

  @override
  void initState() {
    super.initState();
    _tab = TabController(length: 2, vsync: this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<LivePriceCubit>().connect();
    });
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
            _AdminStrategiesTab(
              filter: _filter,
              onFilterChanged: (f) => setState(() => _filter = f),
            ),
            _MyStrategiesTab(
              uid: _uid,
              filter: _filter,
              onFilterChanged: (f) => setState(() => _filter = f),
            ),
          ],
        ),
      ),
    );
  }

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      backgroundColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      flexibleSpace: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFFF4F7FC), Color(0xFFE0F3F1)],
          ),
        ),
      ),
      titleSpacing: 16,
      title: Row(
        children: [
          // Logo
          Container(
            height: 38,
            width: 38,
            decoration: BoxDecoration(
              gradient: _S.gradBrand,
              borderRadius: BorderRadius.circular(12),
              boxShadow: [
                BoxShadow(
                  color: _S.violet.withValues(alpha: 0.35),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.asset('assets/images/small_logo.png'),
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ShaderMask(
                blendMode: BlendMode.srcIn,
                shaderCallback: (b) => _S.gradBrand.createShader(b),
                child: const Text(
                  'Strategies',
                  style: TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 20,
                    letterSpacing: -0.5,
                    color: Colors.white, // masked
                  ),
                ),
              ),
              const Text(
                'Admin picks & your plays',
                style: TextStyle(fontSize: 11.5, color: _S.t3, fontWeight: FontWeight.w500),
              ),
            ],
          ),
        ],
      ),
      actions: [
        _GlossIconBtn(
          icon: Icons.tune_rounded,
          onTap: () => context.push('/algo-config'),
          tooltip: 'Algo Settings',
        ),
        const SizedBox(width: 6),
        _StratNotificationBell(onTap: () => context.push('/notifications')),
        const SizedBox(width: 10),
      ],
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(48),
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          height: 42,
          decoration: BoxDecoration(
            color: _S.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _S.divider, width: 1),
          ),
          child: TabBar(
            controller: _tab,
            indicator: BoxDecoration(
              gradient: _S.gradBrand,
              borderRadius: BorderRadius.circular(11),
              boxShadow: [
                BoxShadow(
                  color: _S.violet.withValues(alpha: 0.3),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            indicatorSize: TabBarIndicatorSize.tab,
            indicatorPadding: const EdgeInsets.all(3),
            dividerColor: Colors.transparent,
            labelColor: Colors.white,
            unselectedLabelColor: _S.t2,
            labelStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
            unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            tabs: const [
              Tab(text: 'Admin'),
              Tab(text: 'Mine'),
            ],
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
// Notification bell — app bar action with live unread badge
// ─────────────────────────────────────────────────────────────────────────────

class _StratNotificationBell extends StatelessWidget {
  const _StratNotificationBell({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final authState = context.read<AuthBloc>().state;
    final uid = authState is AuthAuthenticated ? authState.uid : null;

    if (uid == null) {
      return GestureDetector(
        onTap: onTap,
        child: Container(
          width: 38, height: 38,
          decoration: BoxDecoration(
            color: _S.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _S.divider, width: 1),
          ),
          child: const Icon(Icons.notifications_outlined, color: _S.violet, size: 18),
        ),
      );
    }

    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('notifications')
          .where('user_id', isEqualTo: uid)
          .where('is_read', isEqualTo: false)
          .snapshots(),
      builder: (context, snap) {
        final unread = snap.data?.docs.length ?? 0;
        return GestureDetector(
          onTap: onTap,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: 38, height: 38,
                decoration: BoxDecoration(
                  color: unread > 0
                      ? _S.violet.withValues(alpha: 0.08)
                      : _S.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: unread > 0
                        ? _S.violet.withValues(alpha: 0.35)
                        : _S.divider,
                    width: 1,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: _S.violet.withValues(alpha: 0.07),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Icon(
                  unread > 0
                      ? Icons.notifications_rounded
                      : Icons.notifications_outlined,
                  color: _S.violet,
                  size: 18,
                ),
              ),
              if (unread > 0)
                Positioned(
                  top: -4,
                  right: -4,
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 15, minHeight: 15),
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    decoration: const BoxDecoration(
                      color: Color(0xFFEF4444),
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: Text(
                        unread > 9 ? '9+' : '$unread',
                        style: const TextStyle(
                          fontSize: 8.5,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                          height: 1.2,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Performance summary header — Aurora gradient surface, glossy stat chips
// ─────────────────────────────────────────────────────────────────────────────

class _PerformanceHeader extends StatelessWidget {
  const _PerformanceHeader({required this.docs});
  final List<QueryDocumentSnapshot> docs;

  @override
  Widget build(BuildContext context) {
    int live = 0, watching = 0, closed = 0, drafts = 0, profitable = 0, rejected = 0;

    for (final doc in docs) {
      final d = doc.data() as Map<String, dynamic>;
      final status = d['status'] as String? ?? 'live';
      if (status == 'active') {
        drafts++;
      } else if (status == 'watching') {
        watching++;
      } else if (status == 'order_rejected') {
        rejected++;
      } else if (status == 'in_position' || status == 'live') {
        live++;
      } else if (status == 'closed' ||
          status == 'target_hit' ||
          status == 'sl_hit' ||
          status == 'hit_target' ||
          status == 'stoploss_hit') {
        closed++;
        final perf = d['performance'] as Map? ?? {};
        final gain = (perf['gain_so_far'] as num?)?.toDouble() ?? 0;
        if (gain > 0) profitable++;
      }
    }

    final winRate = closed > 0 ? (profitable / closed * 100) : null;

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.all(1.5),
      decoration: BoxDecoration(
        gradient: _S.gradBrand,
        borderRadius: BorderRadius.circular(_S.r24),
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xF2FFFFFF), Color(0xDDE2F5F3)],
          ),
          borderRadius: BorderRadius.circular(_S.r24 - 1.5),
        ),
        child: Row(
          children: [
            _HeaderStatChip(
              label: 'Live',
              value: '$live',
              icon: Icons.bolt_rounded,
              color: _S.profit,
            ),
            _HeaderDivider(),
            _HeaderStatChip(
              label: 'Watching',
              value: '${watching + rejected}',
              icon: Icons.radar_rounded,
              color: rejected > 0 ? _S.loss : _S.warning,
            ),
            _HeaderDivider(),
            _HeaderStatChip(
              label: 'Closed',
              value: '$closed',
              icon: Icons.check_circle_outline_rounded,
              color: _S.onDark,
            ),
            if (drafts > 0) ...[
              _HeaderDivider(),
              _HeaderStatChip(
                label: 'Drafts',
                value: '$drafts',
                icon: Icons.lock_outline_rounded,
                color: _S.onDarkSub,
              ),
            ],
            if (winRate != null) ...[
              _HeaderDivider(),
              _HeaderStatChip(
                label: 'Win',
                value: '${winRate.toStringAsFixed(0)}%',
                icon: Icons.emoji_events_outlined,
                color: _S.profit,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _HeaderStatChip extends StatelessWidget {
  const _HeaderStatChip({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });
  final String label, value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: color, size: 15),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: _S.mono(size: 18, weight: FontWeight.w900, color: color),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w600,
              color: color.withValues(alpha: 0.65),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeaderDivider extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Container(
    width: 1,
    height: 36,
    color: _S.divider,
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Status filter chips row — pill shape, gradient selected state
// ─────────────────────────────────────────────────────────────────────────────

class _FilterRow extends StatelessWidget {
  const _FilterRow({required this.current, required this.onChanged});
  final _StatusFilter current;
  final ValueChanged<_StatusFilter> onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 38,
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        scrollDirection: Axis.horizontal,
        children: _StatusFilter.values.map((f) {
          final selected = f == current;
          return GestureDetector(
            onTap: () => onChanged(f),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeInOut,
              margin: const EdgeInsets.only(right: 8),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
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
                    size: 12,
                    color: selected ? Colors.white : _S.t3,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    f.label,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: selected ? Colors.white : _S.t2,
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
// Admin strategies tab
// ─────────────────────────────────────────────────────────────────────────────

class _AdminStrategiesTab extends StatelessWidget {
  const _AdminStrategiesTab(
      {required this.filter, required this.onFilterChanged});

  final _StatusFilter filter;
  final ValueChanged<_StatusFilter> onFilterChanged;

  @override
  Widget build(BuildContext context) {
    final query = FirebaseFirestore.instance
        .collection('algo_signals')
        .where('is_published', isEqualTo: true)
        .where('source', isEqualTo: 'admin')
        .where('status', isEqualTo: 'live')
        .orderBy('posted_at', descending: true)
        .limit(30);

    return StreamBuilder<QuerySnapshot>(
      stream: query.snapshots(),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return _LoadingShimmer();
        }
        if (snap.hasError) {
          return const _EmptyState(
            icon: Icons.cloud_off_rounded,
            title: 'Could not load strategies',
            subtitle: 'A Firestore index may be missing.',
          );
        }
        final docs = (snap.data?.docs ?? []).cast<QueryDocumentSnapshot>();
        if (docs.isEmpty) {
          return const _EmptyState(
            icon: Icons.business_center_outlined,
            title: 'No admin strategies yet',
            subtitle: 'Published strategies will appear here.',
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

        return Column(
          children: [
            const SizedBox(height: 10),
            _FilterRow(current: filter, onChanged: onFilterChanged),
            const SizedBox(height: 10),
            Expanded(
              child: filtered.isEmpty
                  ? const _EmptyState(
                icon: Icons.filter_list_rounded,
                title: 'No strategies match',
                subtitle: 'Try a different filter.',
              )
                  : ListView.separated(
                padding: EdgeInsets.fromLTRB(16, 4, 16, 160 + MediaQuery.viewPaddingOf(context).bottom),
                itemCount: filtered.length,
                separatorBuilder: (_, __) => const SizedBox(height: 12),
                itemBuilder: (_, i) {
                  final d = filtered[i].data() as Map<String, dynamic>;
                  return _StrategyCard.fromFirestore(
                    d, filtered[i].id,
                    isOwn: false,
                  );
                },
              ),
            ),
          ],
        );
      },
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

        return CustomScrollView(
          slivers: [
                SliverToBoxAdapter(child: _PerformanceHeader(docs: docs)),
                const SliverToBoxAdapter(child: SizedBox(height: 14)),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        Container(
                          width: 3,
                          height: 16,
                          decoration: BoxDecoration(
                            gradient: _S.gradBrand,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(width: 8),
                        const Text(
                          'My Strategies',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: _S.t1,
                            letterSpacing: -0.2,
                          ),
                        ),
                        const Spacer(),
                        // Quick shortcut — seed a prebuilt strategy template
                        // (replaces the old floating seed FAB).
                        GestureDetector(
                          onTap: () => _showSeedSheet(context, uid),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 6),
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  _S.warning.withValues(alpha: 0.9),
                                  _S.warning,
                                ],
                              ),
                              borderRadius: BorderRadius.circular(20),
                              boxShadow: [
                                BoxShadow(
                                  color: _S.warning.withValues(alpha: 0.3),
                                  blurRadius: 8,
                                  offset: const Offset(0, 3),
                                ),
                              ],
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.science_rounded,
                                    color: Colors.white, size: 14),
                                SizedBox(width: 4),
                                Text(
                                  'Seed',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SliverToBoxAdapter(child: SizedBox(height: 10)),
                SliverToBoxAdapter(
                  child: _FilterRow(
                    current: filter,
                    onChanged: onFilterChanged,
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
      case 'target_hit':      return 'Target Hit ✓';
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

    // ── Subscription deploy-limit gate ──────────────────────────────────────
    final ent = context.read<EntitlementCubit>().state;
    final isPaper = (rawData['paper_trade'] as bool? ?? false);
    final reason = ent.deployLimitReason(paper: isPaper);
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
    final chosen = await showModalBottomSheet<_DeployDuration>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => const _DeployDurationSheet(),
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
        final isProfit = gainPct >= 0;

        final rangeSize = (target > 0 && sl > 0) ? (target - sl) : 0.0;
        final progress  = (rangeSize > 0 && entry > 0)
            ? ((ltp - sl) / rangeSize).clamp(0.0, 1.0) : null;

        return GestureDetector(
          onTap: () => context.push('/strategy-detail', extra: {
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
          }),
          child: Opacity(
            opacity: _isDraft ? 0.80 : 1.0,
            child: _CardShell(
              isDraft: _isDraft,
              isWatching: _isWatching,
              accentColor: _catColor(category),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [

                  // ── Header row: icon + name/symbol + live P&L ─────────
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Category icon bubble
                      Container(
                        width: 50,
                        height: 50,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              _catColor(category).withValues(alpha: 0.15),
                              _catColor(category).withValues(alpha: 0.06),
                            ],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(15),
                          border: Border.all(
                            color: _catColor(category).withValues(alpha: 0.25),
                            width: 1,
                          ),
                        ),
                        child: Center(
                          child: Text(
                            _catIcon(category),
                            style: const TextStyle(fontSize: 22),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              label,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 16,
                                color: _S.t1,
                                letterSpacing: -0.4,
                                height: 1.1,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 5),
                            // Symbol + type inline
                            Row(children: [
                              ShaderMask(
                                blendMode: BlendMode.srcIn,
                                shaderCallback: (b) => _S.gradBrand.createShader(b),
                                child: Text(
                                  symbol,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13,
                                    color: Colors.white,
                                    letterSpacing: 0.2,
                                  ),
                                ),
                              ),
                              if (type.isNotEmpty) ...[
                                const SizedBox(width: 6),
                                Text('·', style: const TextStyle(color: _S.t3)),
                                const SizedBox(width: 6),
                                Text(type,
                                    style: const TextStyle(
                                        fontSize: 11.5, color: _S.t3,
                                        fontWeight: FontWeight.w500)),
                              ],
                            ]),
                          ],
                        ),
                      ),
                      // Live P&L (right-aligned, only when active & not watching)
                      if (!_isClosed && !_isWatching && symbol.isNotEmpty && entry > 0)
                        _LivePnlBubble(
                          ltp: ltp,
                          gainPct: gainPct,
                          gainRs: gainRs,
                          isProfit: isProfit,
                        ),
                    ],
                  ),

                  const SizedBox(height: 14),

                  // ── Chip strip: category | BUY/SELL | status | paper | confidence | delete ──
                  Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    _GlossChip(label: category.toUpperCase(),
                        color: _catColor(category), small: true),
                    _GradientChip(
                        label: isBuy ? '▲ BUY' : '▼ SELL',
                        gradient: isBuy ? _S.gradProfit : _S.gradLoss),
                    if (_isDraft)
                      _GlossChip(label: 'Draft', color: _S.t3, small: true)
                    else
                      _StatusChip(
                        label: _statusLabel,
                        gradient: _statusGradient,
                        isLive: _isWatching || _isInPosition,
                        dotColor: _statusColor,
                      ),
                    if (paperTrade) ...[
                      _GlossChip(label: '🧪 Paper', color: _S.warning, small: true),
                    ],
                    if (confidence.isNotEmpty) ...[
                      _ConfidenceChip(level: confidence),
                    ],
                    if (isOwn && uid != null)
                      GestureDetector(
                        onTap: () => _delete(context),
                        child: Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: _S.lossBg,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.delete_outline_rounded,
                              size: 15, color: _S.loss),
                        ),
                      ),
                  ]),

                  // ── Inline rejection feedback ─────────────────────────
                  // Failure visibility right on the card: reason + tap to fix.
                  if (_isOrderRejected) ...[
                    const SizedBox(height: 10),
                    _RejectionRow(
                      reason:
                          rawData['last_rejection_reason'] as String? ?? '',
                    ),
                  ],

                  // ── Payoff thumbnail (options only) ───────────────────
                  if (category == 'options') ...[
                    const SizedBox(height: 16),
                    _GlossyPayoffCard(rawData: rawData),
                  ],

                  // ── Price range strip (progress + 4 price labels) ─────
                  if (progress != null) ...[
                    const SizedBox(height: 16),
                    _PriceRangeStrip(
                      sl: sl,
                      entry: entry,
                      ltp: ltp,
                      target: target,
                      progress: progress,
                      isBuy: isBuy,
                    ),
                  ],

                  // ── Tags ──────────────────────────────────────────────
                  if (tags.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    _TagsRow(tags: tags),
                  ],

                  // ── Action buttons (own strategies) ───────────────────
                  if (isOwn && uid != null) ...[
                    const SizedBox(height: 16),
                    _ActionButtonsRow(
                      isDraft:      _isDraft,
                      isWatching:   _isWatching,
                      isInPosition: _isInPosition,
                      isRejected:   _isOrderRejected,
                      onBacktest:   () => _backtest(context),
                      onEdit:       () => context.push('/create-strategy', extra: {
                        'editDocId': docId,
                        'editUid':   uid,
                        'prefill':   rawData,
                      }),
                      onDeploy:     () => _deploy(context),
                      onRedeploy:   () => _redeploy(context),
                      onCancel:     () => _cancelOrClose(context),
                    ),
                  ],

                  // ── Footer: duration · qty · R:R + "View details" ─────
                  const SizedBox(height: 14),
                  _CardFooter(
                    duration:     duration,
                    quantity:     quantity,
                    paperTrade:   paperTrade,
                    rrValue:      _rrValue(),
                    watchingLabel: _watchingSinceLabel(),
                    expiryLabel:  _expiryLabel(),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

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
                  ? Icons.radar_rounded
                  : Icons.schedule_rounded,
              size: 12,
              color: watchingLabel != null ? _S.warning : _S.t3,
            ),
            const SizedBox(width: 4),
            Text(
              showDuration,
              style: TextStyle(
                fontSize: 11,
                color: watchingLabel != null ? _S.warning : _S.t3,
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
  const _DeployDurationSheet();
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
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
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
