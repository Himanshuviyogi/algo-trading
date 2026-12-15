import 'dart:ui' show ImageFilter;
import 'package:shimmer/shimmer.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../blocs/blocs.dart';
import '../cubits/cubits.dart';
import '../models/models.dart';
import '../repositories/user_repository.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  UserProfile? _profile;
  bool _loading = true;
  bool _loggingOut = false;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    final authState = context.read<AuthBloc>().state;
    if (authState is! AuthAuthenticated) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final profile =
      await context.read<UserRepository>().getUserProfile(authState.uid);
      if (mounted) {
        setState(() {
          _profile = profile;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _initials(String name) {
    if (name.trim().isEmpty) return 'U';
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.length >= 2) {
      return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
    }
    return name.trim()[0].toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AuthBloc, AuthState>(
      builder: (context, authState) {
        final phoneNumber =
        authState is AuthAuthenticated ? authState.phoneNumber : '';

        return Scaffold(
          backgroundColor: const Color(0xFFF4F7FC),
          body: DecoratedBox(
            decoration: const BoxDecoration(gradient: LinearGradient(
              begin: Alignment.topLeft, end: Alignment.bottomRight,
              colors: [Color(0xFFF4F7FC), Color(0xFFE0F3F1), Color(0xFFDCE8FC)],
            )),
            child: _loading
                ? const _ProfileSkeleton()
                : CustomScrollView(
              physics: const BouncingScrollPhysics(),
              slivers: [
                _buildCompactAppBar(),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      20,
                      12,
                      20,
                      MediaQuery.of(context).padding.bottom + 110,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildProfileHeroCard(phoneNumber),
                        const SizedBox(height: 14),
                        _buildQuickStatsBar(),
                        const SizedBox(height: 24),
                        _buildSectionHeader('SUBSCRIPTION & TIER'),
                        const SizedBox(height: 10),
                        _buildSubscriptionSection(),
                        const SizedBox(height: 24),
                        _buildSectionHeader('PORTFOLIO & TRADING'),
                        const SizedBox(height: 10),
                        _buildBrokerCard(),
                        const SizedBox(height: 8),
                        // Algo configuration
                        _FintechCard(
                          onTap: () => context.push('/algo-config'),
                          child: Row(children: [
                            Container(
                              padding: const EdgeInsets.all(9),
                              decoration: BoxDecoration(
                                color: const Color(0xFFE0F3F1),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(Icons.tune_rounded,
                                  color: Color(0xFF087F83), size: 18),
                            ),
                            const SizedBox(width: 12),
                            const Expanded(child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Algo Config',
                                    style: TextStyle(fontWeight: FontWeight.w700,
                                        fontSize: 13, color: Color(0xFF14253C))),
                                SizedBox(height: 1),
                                Text('Capital, risk limits, position sizing',
                                    style: TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                              ],
                            )),
                            const Icon(Icons.chevron_right_rounded,
                                color: Color(0xFF64748B), size: 18),
                          ]),
                        ),
                        const SizedBox(height: 24),
                        _buildSectionHeader('SECURITY & DETAILS'),
                        const SizedBox(height: 10),
                        _buildContactCard(phoneNumber),
                        const SizedBox(height: 8),
                        // Notifications history
                        _FintechCard(
                          onTap: () => context.push('/notifications'),
                          child: Row(children: [
                            Container(
                              padding: const EdgeInsets.all(9),
                              decoration: BoxDecoration(
                                color: const Color(0xFFE0F3EB),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(Icons.notifications_outlined,
                                  color: Color(0xFF087F59), size: 18),
                            ),
                            const SizedBox(width: 12),
                            const Expanded(child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Notifications',
                                    style: TextStyle(fontWeight: FontWeight.w700,
                                        fontSize: 13, color: Color(0xFF14253C))),
                                SizedBox(height: 1),
                                Text('Trade alerts and system messages',
                                    style: TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                              ],
                            )),
                            const Icon(Icons.chevron_right_rounded,
                                color: Color(0xFF64748B), size: 18),
                          ]),
                        ),
                        const SizedBox(height: 24),
                        _buildSectionHeader('DEVELOPER & ADMIN'),
                        const SizedBox(height: 10),
                        _buildAdminTile(),
                        const SizedBox(height: 32),
                        _buildSignOutBtn(),
                      ],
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

  // ── Compact App Bar ────────────────────────────────────────────────────────

  Widget _buildCompactAppBar() {
    return SliverAppBar(
      pinned: true,
      toolbarHeight: 56,
      backgroundColor: const Color(0xFFF4F7FC),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      title: const Text(
        'Account & Security',
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: Color(0xFF14253C),
          letterSpacing: -0.2,
        ),
      ),
      centerTitle: false,
      actions: [
        IconButton(
          tooltip: 'Edit Profile',
          icon: const Icon(Icons.tune_rounded, color: Color(0xFF52647B), size: 20),
          onPressed: () => context.push(
            '/profile-setup',
            extra: {'isEditing': true},
          ),
        ),
        const SizedBox(width: 8),
      ],
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(1),
        child: Container(color: const Color(0xFFD5E0ED), height: 1),
      ),
    );
  }

  // ── Profile Hero Card ──────────────────────────────────────────────────────

  Widget _buildProfileHeroCard(String phone) {
    final name = _profile?.name?.isNotEmpty == true ? _profile!.name! : 'Member';

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft, end: Alignment.bottomRight,
          colors: [Colors.white.withOpacity(0.94), const Color(0xFFE0F3F1).withOpacity(0.72)],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFD5E0ED)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF14253C).withOpacity(0.02),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Stack(
            children: [
              Container(
                height: 54,
                width: 54,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF087F83), Color(0xFF087F59)],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF087F83).withOpacity(0.2),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                alignment: Alignment.center,
                child: Text(
                  _initials(name),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Positioned(
                right: 0,
                bottom: 0,
                child: Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    color: const Color(0xFF087F59),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF14253C),
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Icon(
                      Icons.verified_rounded,
                      size: 16,
                      color: Color(0xFF087F83),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  phone.isNotEmpty ? phone : 'Verified Account',
                  style: const TextStyle(
                    color: Color(0xFF64748B),
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0xFFE0F3F1),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFBBDCD8)),
            ),
            child: const Text(
              'PRO TIER',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                color: Color(0xFF087F83),
                letterSpacing: 0.5,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Quick Summary Metrics ──────────────────────────────────────────────────

  Widget _buildQuickStatsBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft, end: Alignment.bottomRight,
          colors: [Colors.white.withOpacity(0.94), const Color(0xFFE0F3F1).withOpacity(0.72)],
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFD5E0ED)),
      ),
      child: Row(
        children: [
          _buildStatItem('KYC', 'Verified', const Color(0xFF087F59)),
          _buildDivider(),
          _buildStatItem('2FA', 'Active', const Color(0xFF087F59)),
          _buildDivider(),
          _buildStatItem('SECURITY', 'Tier 2', const Color(0xFFA36308)),
        ],
      ),
    );
  }

  Widget _buildStatItem(String label, String value, Color statusColor) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: Color(0xFF64748B),
              letterSpacing: 0.6,
            ),
          ),
          const SizedBox(height: 3),
          Row(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: statusColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 5),
              Text(
                value,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF18304D),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDivider() {
    return Container(
      height: 20,
      width: 1,
      margin: const EdgeInsets.symmetric(horizontal: 6),
      color: const Color(0xFFD5E0ED),
    );
  }

  // ── Section Label ──────────────────────────────────────────────────────────

  Widget _buildSectionHeader(String title) {
    return Text(
      title,
      style: const TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        color: Color(0xFF64748B),
        letterSpacing: 1.0,
      ),
    );
  }

  // ── Subscriptions ──────────────────────────────────────────────────────────

  Widget _buildSubscriptionSection() {
    return BlocBuilder<SubscriptionCubit, SubscriptionState>(
      builder: (context, subState) {
        final activeSubs = subState is SubscriptionLoaded
            ? subState.subscriptions.where((s) => s.isEffectivelyActive).toList()
            : <Subscription>[];

        if (activeSubs.isEmpty) {
          return _FintechCard(
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE0F3F1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.bolt_rounded,
                    color: Color(0xFF087F83),
                    size: 18,
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Standard Access',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                          color: Color(0xFF14253C),
                        ),
                      ),
                      SizedBox(height: 1),
                      Text(
                        'Upgrade for real-time order execution',
                        style: TextStyle(
                          fontSize: 11,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () => context.push('/plans'),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    backgroundColor: const Color(0xFF087F83),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: const Text(
                    'Upgrade',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          );
        }

        return Column(
          children: activeSubs.map((sub) {
            final daysLeft = sub.expiryDate.difference(DateTime.now()).inDays;
            final isWarning = daysLeft <= 7;
            return _FintechCard(
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE0F3EB),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.auto_graph_rounded,
                      color: Color(0xFF087F59),
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Pro Strategy Suite',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                            color: Color(0xFF14253C),
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          'Renews ${sub.expiryDate.day}/${sub.expiryDate.month}/${sub.expiryDate.year}',
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: isWarning
                          ? const Color(0xFFFFFBEB)
                          : const Color(0xFFE0F3EB),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: isWarning
                            ? const Color(0xFFFDE68A)
                            : const Color(0xFFA7F3D0),
                      ),
                    ),
                    child: Text(
                      '$daysLeft d left',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: isWarning
                            ? const Color(0xFFA36308)
                            : const Color(0xFF087F59),
                      ),
                    ),
                  ),
                ],
              ),
            );
          }).toList(),
        );
      },
    );
  }

  // ── Broker Connection ──────────────────────────────────────────────────────

  Widget _buildBrokerCard() {
    return BlocBuilder<BrokerCubit, BrokerState>(
      builder: (context, brokerState) {
        // Find the first connected broker (Angel One preferred, then others).
        BrokerConnection? connected;
        if (brokerState is BrokerLoaded) {
          connected = brokerState.connections
              .where((c) => c.isConnected)
              .fold<BrokerConnection?>(null, (prev, c) {
            if (prev == null) return c;
            if (c.broker == BrokerType.angelOne) return c;
            return prev;
          });
        }
        final isConnected = connected != null;

        return _FintechCard(
          onTap: () => context.push('/broker-setup'),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: isConnected
                      ? const Color(0xFFE0F3EB)
                      : const Color(0xFFE8EEF7),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.account_balance_outlined,
                  color: isConnected
                      ? const Color(0xFF087F59)
                      : const Color(0xFF64748B),
                  size: 18,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isConnected
                          ? connected!.broker.displayName
                          : 'Broker',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                        color: Color(0xFF14253C),
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      isConnected
                          ? 'Linked · ${connected!.clientId.isNotEmpty ? connected.clientId : connected.broker.displayName}'
                          : 'Connect broker API for trading',
                      style: TextStyle(
                        fontSize: 11,
                        color: isConnected
                            ? const Color(0xFF087F59)
                            : const Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: isConnected
                      ? const Color(0xFFE0F3EB)
                      : const Color(0xFFE8EEF7),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  isConnected ? 'LINKED' : 'UNLINKED',
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    color: isConnected
                        ? const Color(0xFF087F59)
                        : const Color(0xFF64748B),
                    letterSpacing: 0.4,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              const Icon(
                Icons.chevron_right_rounded,
                color: Color(0xFF64748B),
                size: 18,
              ),
            ],
          ),
        );
      },
    );
  }

  // ── Contact Details ────────────────────────────────────────────────────────

  Widget _buildContactCard(String phone) {
    return _FintechCard(
      child: Column(
        children: [
          _FintechListRow(
            icon: Icons.alternate_email_rounded,
            title: 'Registered Email',
            subtitle: _profile?.email?.isNotEmpty == true
                ? _profile!.email!
                : 'Not provided',
            onTap: () => context.push('/profile-setup', extra: {'isEditing': true}),
          ),
          const Divider(height: 20, thickness: 1, color: Color(0xFFE8EEF7)),
          _FintechListRow(
            icon: Icons.phone_android_rounded,
            title: 'Primary Phone',
            subtitle: phone.isNotEmpty ? phone : 'Not provided',
            onTap: () => context.push('/profile-setup', extra: {'isEditing': true}),
          ),
        ],
      ),
    );
  }

  // ── Admin Tile ─────────────────────────────────────────────────────────────

  Widget _buildAdminTile() {
    return _FintechCard(
      onTap: () => context.push('/admin'),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: const Color(0xFFE8EEF7),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(
              Icons.terminal_rounded,
              color: Color(0xFF52647B),
              size: 18,
            ),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      'Strategy Seeder',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                        color: Color(0xFF14253C),
                      ),
                    ),
                    SizedBox(width: 6),
                    _DevBadge(label: 'DEBUG'),
                  ],
                ),
                SizedBox(height: 1),
                Text(
                  'Write system strategy configurations',
                  style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                ),
              ],
            ),
          ),
          const Icon(
            Icons.chevron_right_rounded,
            color: Color(0xFF64748B),
            size: 18,
          ),
        ],
      ),
    );
  }

  // ── Sign Out ───────────────────────────────────────────────────────────────

  Widget _buildSignOutBtn() {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: _loggingOut ? null : () => _confirmLogout(context),
      child: Container(
        height: 46,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xFFFBE6EB),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: const Color(0xFFFCA5A5).withOpacity(0.5),
          ),
        ),
        child: _loggingOut
            ? Shimmer.fromColors(
          baseColor: const Color(0xFFC43853),
          highlightColor: const Color(0xFFF4A8B7),
          child: const Text('Signing out…',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13,
                  color: Colors.white)),
        )

          : const Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(
          Icons.power_settings_new_rounded,
          size: 16,
          color: Color(0xFFC43853),
        ),
        SizedBox(width: 8),
        Text(
          'Disconnect & Sign Out',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 13,
            color: Color(0xFFC43853),
          ),
        ),
      ],
    ),
    ),
    );
  }

  // ── Logout Sheet ───────────────────────────────────────────────────────────

  void _confirmLogout(BuildContext context) {
    HapticFeedback.mediumImpact();
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      useRootNavigator: true,
      builder: (_) => SafeArea(
        child: Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 32),
          child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 32,
              height: 4,
              margin: const EdgeInsets.only(bottom: 20),
              decoration: BoxDecoration(
                color: const Color(0xFFD5E0ED),
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            const Text(
              'Sign Out of Session?',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: Color(0xFF14253C),
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'You will need to verify your credentials\nto access your active trades again.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: Color(0xFF64748B),
                height: 1.4,
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context, rootNavigator: true).pop(),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(42),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      side: const BorderSide(color: Color(0xFFD5E0ED)),
                    ),
                    child: const Text(
                      'Cancel',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF52647B),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFC43853),
                      minimumSize: const Size.fromHeight(42),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: () {
                      Navigator.of(context, rootNavigator: true).pop();
                      setState(() => _loggingOut = true);
                      context.read<AuthBloc>().add(const AuthLogoutRequested());
                    },
                    child: const Text(
                      'Sign Out',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ));
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Card & Row Primitives
// ─────────────────────────────────────────────────────────────────────────────

class _FintechCard extends StatelessWidget {
  const _FintechCard({required this.child, this.onTap});
  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final body = ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.78),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFD5E0ED)),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF14253C).withOpacity(0.02),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: child,
        ),
      ),
    );

    if (onTap == null) return body;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: body,
      ),
    );
  }
}

class _FintechListRow extends StatelessWidget {
  const _FintechListRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Row(
        children: [
          Icon(icon, size: 16, color: const Color(0xFF64748B)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w500,
                    color: Color(0xFF64748B),
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                    color: Color(0xFF14253C),
                  ),
                ),
              ],
            ),
          ),
          const Icon(
            Icons.chevron_right_rounded,
            color: Color(0xFF64748B),
            size: 16,
          ),
        ],
      ),
    );
  }
}

class _DevBadge extends StatelessWidget {
  const _DevBadge({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
      decoration: BoxDecoration(
        color: const Color(0xFFE8EEF7),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 8.5,
          fontWeight: FontWeight.w800,
          color: Color(0xFF52647B),
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}

// Skeleton mirrors the profile content rather than displaying a central spinner.
class _ProfileSkeleton extends StatelessWidget {
  const _ProfileSkeleton();

  Widget _block(double height, {double? width, double radius = 8}) => Container(
    height: height, width: width,
    decoration: BoxDecoration(color: Colors.white,
        borderRadius: BorderRadius.circular(radius)),
  );

  Widget _skeletonCard({required Widget child}) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(borderRadius: BorderRadius.circular(16)),
    child: child,
  );

  Widget _tile() => _skeletonCard(child: Row(children: [
    _block(38, width: 38, radius: 11),
    const SizedBox(width: 12),
    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _block(13, width: 125), const SizedBox(height: 8), _block(10, width: 190),
    ])),
    const SizedBox(width: 8), _block(20, width: 20),
  ]));

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading profile',
    child: SafeArea(
      child: Column(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 16, 20, 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Account & Security',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF14253C),
                ),
              ),
            ),
          ),

          Expanded(
            child: Shimmer.fromColors(
              baseColor: const Color(0xFFD5E0ED),
              highlightColor: const Color(0xFFF8FAFC),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  20, 12, 20, 110,
                ),
                children: [
                  // Profile skeleton
                  _skeletonCard(
                    child: Row(
                      children: [
                        _block(54, width: 54, radius: 27),
                        const SizedBox(width: 14),

                        Expanded(
                          child: Column(
                            crossAxisAlignment:
                            CrossAxisAlignment.start,
                            children: [
                              _block(16, width: 140),
                              const SizedBox(height: 9),
                              _block(11, width: 110),
                            ],
                          ),
                        ),

                        const SizedBox(width: 8),
                        _block(23, width: 56),
                      ],
                    ),
                  ),

                  const SizedBox(height: 14),

                  // Account statistics skeleton
                  _skeletonCard(
                    child: Row(
                      children: List.generate(
                        3,
                            (i) => Expanded(
                          child: Padding(
                            padding: const EdgeInsets.all(5),
                            child: Column(
                              crossAxisAlignment:
                              CrossAxisAlignment.start,
                              children: [
                                _block(10, width: 42),
                                const SizedBox(height: 8),
                                _block(14, width: 66),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),

                  // Account and security sections
                  for (final count in [1, 2, 2, 1]) ...[
                    const SizedBox(height: 24),

                    Align(
                      alignment: Alignment.centerLeft,
                      child: _block(11, width: 145),
                    ),

                    const SizedBox(height: 10),

                    for (int i = 0; i < count; i++) ...[
                      _tile(),
                      const SizedBox(height: 8),
                    ],
                  ],

                  const SizedBox(height: 24),

                  // Bottom button skeleton
                  _block(46, radius: 14),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
