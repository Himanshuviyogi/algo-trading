import 'dart:convert';
import 'package:shimmer/shimmer.dart';
import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';

import '../blocs/blocs.dart';
import '../cubits/cubits.dart';
import '../models/models.dart';
import '../repositories/user_repository.dart';

// Temporary developer tooling. Set to false to remove the card and its shimmer
// placeholder from this screen. It is hidden automatically in release builds.
const bool _showDeveloperTools = kDebugMode;

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, this.kycStatus, this.twoFactorStatus, this.securityTier});
  final String? kycStatus;
  final String? twoFactorStatus;
  final String? securityTier;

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
    return BlocBuilder<AuthBloc, AuthState>(builder: (context, authState) {
      final phone = authState is AuthAuthenticated ? authState.phoneNumber : '';
      return Scaffold(
        backgroundColor: const Color(0xFFE1F0F0),
        body: SizedBox.expand(
          child: DecoratedBox(
            decoration: const BoxDecoration(gradient: LinearGradient(
              begin: Alignment.topRight, end: Alignment.bottomLeft,
              colors: [Color(0xFFCFEDE4), Color(0xFFF0F7F7), Color(0xFFDCE9F7)],
            )),
            child: _loading ? const _ProfileSkeleton() : CustomScrollView(
              physics: const BouncingScrollPhysics(),
              slivers: [
                _buildCompactAppBar(),
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(16, 12, 16,
                      MediaQuery.of(context).padding.bottom + 110),
                  sliver: SliverToBoxAdapter(child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildPassport(phone),
                      const SizedBox(height: 10),
                      _buildQuickStatsBar(),
                      const SizedBox(height: 12),
                      _buildSectionHeader('Trading workspace'),
                      const SizedBox(height: 9),
                      _buildTradingWorkspace(),
                      const SizedBox(height: 18),
                      _buildSectionHeader('Account preferences'),
                      const SizedBox(height: 9),
                      _buildAccountPreferences(phone),

                      // Temporary developer tool. Comment out this ONE line
                      // to remove the entire independent card, including its gap.
                      if (_showDeveloperTools) _buildDeveloperToolsCard(),

                      const SizedBox(height: 16),
                      _buildSignOutBtn(),
                    ],
                  )),
                ),
              ],
            ),
          ),
        ),
      );
    });
  }

  Future<void> _editProfile() async {
    await context.push('/profile-setup', extra: {'isEditing': true});
    if (mounted) await _loadProfile();
  }

  Widget _buildCompactAppBar() => SliverAppBar(
    pinned: true,
    toolbarHeight: 60,
    backgroundColor: const Color(0xFFF0F7F7),
    flexibleSpace: const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
      colors: [Color(0xFFF0F7F7), Color(0xFFCFEDE4)],
    ))),
    surfaceTintColor: Colors.transparent,
    elevation: 0,
    title: const Text('Account & Security', style: TextStyle(
        fontSize: 20, fontWeight: FontWeight.w800, color: Color(0xFF152C3C),
        letterSpacing: -.65)),
    actions: [
      Padding(padding: const EdgeInsets.only(right: 16), child: Material(
        color: Colors.white.withOpacity(.76), borderRadius: BorderRadius.circular(12),
        child: IconButton(tooltip: 'Edit profile', onPressed: _editProfile,
            icon: const Icon(Icons.edit_outlined, size: 19, color: Color(0xFF31646A))),
      )),
    ],
  );

  String _maskedPhone(String phone) {
    if (phone.length <= 5) return phone.isEmpty ? 'No phone provided' : phone;
    return '${phone.startsWith('+91') ? '+91 ' : ''}••••• ${phone.substring(phone.length - 5)}';
  }

  Widget _buildPassport(String phone) {
    final name = _profile?.name?.trim().isNotEmpty == true
        ? _profile!.name! : 'Member';

    return BlocBuilder<SubscriptionCubit, SubscriptionState>(
      builder: (context, state) {
        final loaded = state is SubscriptionLoaded;
        final activeSubs = state is SubscriptionLoaded
            ? state.subscriptions.where((s) => s.isEffectivelyActive).toList()
            : <Subscription>[];
        // Show the plan expiring soonest when multiple plans are active.
        activeSubs.sort((a, b) => a.expiryDate.compareTo(b.expiryDate));
        final subscription = activeSubs.isNotEmpty ? activeSubs.first : null;
        final expiry = subscription?.expiryDate.toLocal();
        final days = expiry == null ? null :
        (expiry.difference(DateTime.now()).inSeconds / 86400).ceil().clamp(0, 999999);

        // The plans screen already uses planId and plan.name. If its cubit
        // is not provided on the profile route, the card safely falls back.
        final plansCubit = context.read<PlansCubit?>();
        Widget render(PlansState? plansState) {
          String? resolvedName;
          if (subscription != null && plansState is PlansLoaded) {
            for (final plan in plansState.plans) {
              if (plan.id == subscription.planId) {
                resolvedName = plan.name.trim();
                break;
              }
            }
          }
          final active = subscription != null;
          final planName = resolvedName?.isNotEmpty == true ? resolvedName! :
          active ? 'Active subscription' : loaded ? 'Standard Access' : 'Subscription';
          final tier = resolvedName?.isNotEmpty == true
              ? resolvedName!.split(RegExp(r'\s+')).first.toUpperCase()
              : active ? 'ACTIVE' : loaded ? 'MEMBER' : 'ACCOUNT';
          final durationLabel = expiry == null
              ? (loaded ? 'Explore available plans' : 'Check your membership')
              : '${activeSubs.length > 1 ? 'Next expiry' : 'Expires'} ${DateFormat('dd MMM yyyy').format(expiry)}';
          return Container(
            padding: const EdgeInsets.fromLTRB(15, 15, 15, 18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft, end: Alignment.bottomRight,
                colors: [Color(0xFF19465A), Color(0xFF2E7C80), Color(0xFF08777A)],
                stops: [0, .58, 1],
              ),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFF9AC8C5)),
              boxShadow: const [BoxShadow(color: Color(0x26305D68), blurRadius: 20, offset: Offset(0, 8))],
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(
                  width: 48, height: 48,
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(.15),
                    borderRadius: BorderRadius.circular(15),
                    border: Border.all(color: Colors.white.withOpacity(.35)),
                  ),
                  alignment: Alignment.center,
                  child: Text(_initials(name), style: const TextStyle(
                      fontSize: 20, fontWeight: FontWeight.w800, color: Colors.white)),
                ),
                const SizedBox(width: 10),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(
                      fontSize: 20, fontWeight: FontWeight.w800, color: Colors.white, letterSpacing: -.45)),
                  const SizedBox(height: 3),
                  Text(_maskedPhone(phone), maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: Color(0xFFC5E1E3), letterSpacing: .15)),
                ])),
                const SizedBox(width: 7),
                ConstrainedBox(constraints: const BoxConstraints(maxWidth: 78), child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
                  decoration: BoxDecoration(color: const Color(0xFFDBF8E9), borderRadius: BorderRadius.circular(7)),
                  child: Text(tier, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(
                      fontSize: 10.5, fontWeight: FontWeight.w800, color: Color(0xFF087453), letterSpacing: .25)),
                )),
              ]),
              const SizedBox(height: 11),
              Divider(height: 1, thickness: 1, color: Colors.white.withOpacity(.23)),
              const SizedBox(height: 13),
              Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Current subscription', style: TextStyle(fontSize: 12, color: Color(0xFFC1DFE2), fontWeight: FontWeight.w500)),
                  const SizedBox(height: 3),
                  Text(planName, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(
                      fontSize: 17, fontWeight: FontWeight.w800, color: Colors.white, letterSpacing: -.2)),
                  const SizedBox(height: 3),
                  Text(durationLabel, style: const TextStyle(fontSize: 12, color: Color(0xFFC1DFE2))),
                ])),
                const SizedBox(width: 8),
                Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
                  if (days != null) Text.rich(TextSpan(children: [
                    TextSpan(text: '$days', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800,
                        color: days <= 7 ? const Color(0xFFFFDEA6) : Colors.white)),
                    const TextSpan(text: ' d', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white)),
                  ]), semanticsLabel: '$days days remaining'),
                  TextButton(
                    onPressed: () => context.push('/plans'),
                    style: TextButton.styleFrom(foregroundColor: Colors.white,
                        minimumSize: const Size(0, 44), padding: const EdgeInsets.only(left: 5, right: 2),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(active || !loaded ? 'Manage' : 'Upgrade', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                      const SizedBox(width: 7), const Icon(Icons.north_east_rounded, size: 16),
                    ]),
                  ),
                ]),
              ]),
              if (activeSubs.length > 1) Text('${activeSubs.length} active plans', style: const TextStyle(fontSize: 10, color: Color(0xFFC1DFE2))),
            ]),
          );
        }
        return plansCubit == null ? render(null) : BlocBuilder<PlansCubit, PlansState>(
          bloc: plansCubit, builder: (context, planState) => render(planState),
        );
      },
    );
  }

  // These values are optional because the supplied UserProfile / AuthBloc
  // code does not expose verified KYC, 2FA, or security-tier fields.
  // Pass actual verified statuses to ProfileScreen; never imply verification
  // from a login or an active subscription alone.
  Widget _buildQuickStatsBar() => _PassportGroup(children: [
    Padding(padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6), child: Row(children: [
      _buildStatItem('KYC', widget.kycStatus),
      _buildDivider(),
      _buildStatItem('2FA', widget.twoFactorStatus),
      _buildDivider(),
      _buildStatItem('Security', widget.securityTier),
    ])),
  ]);

  Widget _buildStatItem(String label, String? value) {
    final hasValue = value?.trim().isNotEmpty == true;
    final text = hasValue ? value!.trim() : '—';
    final positive = const ['verified', 'active', 'enabled'].contains(text.toLowerCase()) || (label == 'Security' && hasValue);
    return Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8), child: Column(children: [
      Text(label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: Color(0xFF193445))),
      const SizedBox(height: 4),
      Text(text, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(
          fontSize: 12, fontWeight: FontWeight.w700,
          color: positive ? const Color(0xFF007C62) : const Color(0xFF657C89))),
    ])));
  }
  Widget _buildDivider() => Container(height: 48, width: 1, color: const Color(0xFFCCE1DF));
  Widget _buildSectionHeader(String title) => Padding(padding: const EdgeInsets.symmetric(horizontal: 3), child: Text(title,
      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Color(0xFF152C3C), letterSpacing: -.15)));

  Widget _buildBrokerCard() => BlocBuilder<BrokerCubit, BrokerState>(builder: (context, brokerState) {
    final broker = brokerState is BrokerLoaded ? brokerState.activeBroker : null;
    final count = brokerState is BrokerLoaded ? brokerState.connections.where((c) => c.isConnected).length : 0;
    return _PassportRow(icon: Icons.account_balance_outlined,
        leading: broker == null ? null : _PassportBrokerIcon(broker: broker.broker, size: 36),
        title: broker?.broker.displayName ?? 'Broker',
        subtitle: broker == null ? 'Connect broker API' : count > 1 ? 'Active execution account · $count linked' : 'Active execution account',
        trailing: _PassportBadge(text: broker != null ? 'Linked' : 'Not linked', neutral: broker == null),
        onTap: () => context.push('/broker-setup'));
  });

  // ── Execution Deck ────────────────────────────────────────────────────────
  // One frosted card: active broker above two equal-width actions. The IP
  // request/copy panel expands inside the same card, below the two actions.
  Widget _buildTradingWorkspace() {
    final auth = context.read<AuthBloc>().state;
    final uid = auth is AuthAuthenticated ? auth.uid : '';
    return _PassportGroup(children: [
      _buildBrokerCard(),
      _IpAddressCard(
        key: ValueKey(uid),
        userId: uid,
        onAlgoConfig: () => context.push('/algo-config'),
      ),
    ]);
  }

  // Contact information stays visible at all times. The edit action opens
  // the existing profile setup screen and reloads the profile on return.
  Widget _buildAccountPreferences(String phone) => _PassportGroup(children: [
    _buildContactCard(phone),
    _PassportRow(
      icon: Icons.notifications_outlined,
      title: 'Notifications',
      subtitle: 'Trade alerts & system messages',
      onTap: () => context.push('/notifications'),
    ),
  ]);

  Widget _buildContactCard(String phone) {
    final email = _profile?.email?.trim() ?? '';
    final primaryPhone = phone.trim();
    return Padding(
      padding: const EdgeInsets.fromLTRB(13, 6, 13, 11),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(child: Text('Contact details', style: TextStyle(
            fontSize: 13, color: Color(0xFF203A48), fontWeight: FontWeight.w700,
          ))),
          TextButton.icon(
            onPressed: _editProfile,
            icon: const Icon(Icons.edit_outlined, size: 15),
            label: const Text('Edit', style: TextStyle(
              fontSize: 11, fontWeight: FontWeight.w700,
            )),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFF087F83),
              padding: const EdgeInsets.symmetric(horizontal: 6),
              minimumSize: const Size(44, 44),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
        ]),
        _ContactDetailRow(
          icon: Icons.mail_outline_rounded,
          label: 'Registered email',
          value: email.isEmpty ? 'Not provided' : email,
        ),
        const SizedBox(height: 11),
        _ContactDetailRow(
          icon: Icons.phone_android_rounded,
          label: 'Primary phone',
          value: primaryPhone.isEmpty ? 'Not provided' : primaryPhone,
        ),
      ]),
    );
  }

  // Standalone debug widget, deliberately outside the account preferences.
  Widget _buildDeveloperToolsCard() => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: _DeveloperToolsCard(onTap: () => context.push('/admin')),
  );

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

// ── IP Address Card Widget ─────────────────────────────────────────────────────
//
// Shows the user's assigned static IP, a copy button, and a "Request IP"
// button when no IP has been assigned yet. Data is fetched from
// users/{uid}.assigned_ip on demand (tap → fetch, not on screen load).

enum _IpCardState { idle, loading, loaded, requesting, requested, error }

class _IpAddressCard extends StatefulWidget {
  const _IpAddressCard({
    super.key,
    required this.userId,
    required this.onAlgoConfig,
  });
  final String userId;
  final VoidCallback onAlgoConfig;

  @override
  State<_IpAddressCard> createState() => _IpAddressCardState();
}

class _IpAddressCardState extends State<_IpAddressCard> {
  _IpCardState _state   = _IpCardState.idle;
  String?      _ip;           // per-user assigned IP (from ip pool)
  String?      _serverIp;     // server's actual outbound IP (what brokers see)
  bool         _copied  = false;
  bool         _copiedServer = false;
  bool _expanded = false;
  // null = no request yet, 'pending'/'approved'/'rejected'
  String?      _requestStatus;

  static const _priceServerUrl = String.fromEnvironment(
    'PRICE_SERVER_URL', defaultValue: 'http://31.172.87.141:3002',
  );

  Future<void> _fetchIp() async {
    if (widget.userId.isEmpty || _state == _IpCardState.loading || _state == _IpCardState.requesting) return;
    setState(() { _state = _IpCardState.loading; });
    try {
      // Fetch both: server outbound IP + user's assigned IP
      final results = await Future.wait([
        FirebaseFirestore.instance.collection('users').doc(widget.userId).get(),
        http.get(Uri.parse('$_priceServerUrl/server-ip')).timeout(
          const Duration(seconds: 8),
          onTimeout: () => http.Response('{}', 408),
        ),
        FirebaseFirestore.instance
            .collection('ip_requests')
            .where('user_id', isEqualTo: widget.userId)
            .limit(1)
            .get(),
      ]);

      final userSnap  = results[0] as DocumentSnapshot;
      final serverRes = results[1] as http.Response;
      final reqSnap   = results[2] as QuerySnapshot;

      final ip = (userSnap.data() as Map<String, dynamic>?)?['assigned_ip'] as String?;

      String? serverIp;
      try {
        final body = jsonDecode(serverRes.body) as Map<String, dynamic>;
        serverIp = body['ip'] as String?;
      } catch (_) {}

      String? reqStatus;
      if (reqSnap.docs.isNotEmpty) {
        reqStatus = (reqSnap.docs.first.data() as Map<String, dynamic>?)?['status'] as String?;
      }

      if (mounted) {
        setState(() {
          _ip            = ip;
          _serverIp      = serverIp;
          _requestStatus = reqStatus;
          _state         = _IpCardState.loaded;
        });
      }
    } catch (_) {
      if (mounted) setState(() { _state = _IpCardState.error; });
    }
  }

  Future<void> _copyServerIp() async {
    if (_serverIp == null) return;
    await Clipboard.setData(ClipboardData(text: _serverIp!));
    if (!mounted) return;
    setState(() => _copiedServer = true);
    await Future<void>.delayed(const Duration(seconds: 2));
    if (mounted) setState(() => _copiedServer = false);
  }

  Future<void> _requestIp() async {
    if (widget.userId.isEmpty || _state == _IpCardState.requesting) return;
    setState(() { _state = _IpCardState.requesting; });
    try {
      // Prevent duplicate pending requests — fetch by user_id, check status client-side
      final existing = await FirebaseFirestore.instance
          .collection('ip_requests')
          .where('user_id', isEqualTo: widget.userId)
          .get();
      final alreadyPending = existing.docs.any(
            (d) => d.data()['status'] == 'pending',
      );
      if (alreadyPending) {
        if (mounted) {
          setState(() {
            _state         = _IpCardState.loaded;
            _requestStatus = 'pending';
          });
        }
        return;
      }
      await FirebaseFirestore.instance.collection('ip_requests').add({
        'user_id':      widget.userId,
        'status':       'pending',
        'requested_at': FieldValue.serverTimestamp(),
        'resolved_at':  null,
        'note':         null,
      });
      if (mounted) {
        setState(() {
          _state         = _IpCardState.requested;
          _requestStatus = 'pending';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _state = _IpCardState.error;
        });
      }
    }
  }

  Future<void> _copyIp() async {
    if (_ip == null) return;
    await Clipboard.setData(ClipboardData(text: _ip!));
    if (!mounted) return;
    setState(() => _copied = true);
    await Future<void>.delayed(const Duration(seconds: 2));
    if (mounted) setState(() => _copied = false);
  }

  void _toggleIpPanel() {
    if (_state == _IpCardState.loading ||
        _state == _IpCardState.requesting) return;
    if (_expanded && _state != _IpCardState.error) {
      setState(() => _expanded = false);
      return;
    }
    setState(() => _expanded = true);
    if (widget.userId.isEmpty) {
      setState(() => _state = _IpCardState.error);
      return;
    }
    _fetchIp();
  }

  @override
  Widget build(BuildContext context) {
    final busy = _state == _IpCardState.loading || _state == _IpCardState.requesting;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 5, 12, 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Expanded(child: _DeckAction(
              icon: Icons.dns_outlined,
              title: 'Static IP',
              onTap: busy ? null : _toggleIpPanel,
              selected: _expanded,
            )),
            Container(width: 1, height: 26, color: const Color(0xFFD2E5E1)),
            Expanded(child: _DeckAction(
              icon: Icons.tune_rounded,
              title: 'Algo Config',
              onTap: widget.onAlgoConfig,
            )),
          ]),
          if (_expanded && busy) ...[
            const SizedBox(height: 5),
            Shimmer.fromColors(
              baseColor: const Color(0xFFCEE1E0),
              highlightColor: Colors.white,
              child: Container(
                height: 42,
                decoration: BoxDecoration(color: Colors.white,
                    borderRadius: BorderRadius.circular(10)),
              ),
            ),
            const SizedBox(height: 9),
          ],

          // ── Expanded content (after fetch) ───────────────────────────────
          if (_expanded && (_state == _IpCardState.loaded ||
              _state == _IpCardState.requested)) ...[
            const SizedBox(height: 8),

            if (_ip != null) ...[
              // IP display + copy row
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF0FAF7),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFBBDCD8)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.circle, size: 8, color: Color(0xFF087F59)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _ip!,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF14253C),
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: _copyIp,
                      tooltip: _copied ? 'IP copied' : 'Copy static IP',
                      icon: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 200),
                        child: _copied
                            ? const Icon(Icons.check_circle_rounded,
                            key: ValueKey('check'),
                            color: Color(0xFF087F59), size: 20)
                            : const Icon(Icons.copy_rounded,
                            key: ValueKey('copy'),
                            color: Color(0xFF64748B), size: 20),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'Whitelist this IP in your broker\'s API settings.',
                style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
              ),
            ] else ...[
              // No IP assigned yet
              _requestStatus == 'pending'
                  ? _buildPendingChip()
                  : _requestStatus == 'approved'
                  ? _buildApprovedChip()
                  : _requestStatus == 'rejected'
                  ? _buildRejectedState()
                  : _buildRequestButton(),
            ],

            // ── Server trading IP — always show, this is what brokers check ──
            if (_serverIp != null) ...[
              const SizedBox(height: 12),
              const Divider(height: 1, color: Color(0xFFE8EEF7)),
              const SizedBox(height: 10),
              Row(
                children: [
                  const Icon(Icons.router_rounded, size: 13, color: Color(0xFF64748B)),
                  const SizedBox(width: 6),
                  const Text(
                    'Trading server IP (whitelist this with your broker)',
                    style: TextStyle(fontSize: 11, color: Color(0xFF64748B), fontWeight: FontWeight.w600),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF4F7FC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFD5E0ED)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.circle, size: 8, color: Color(0xFF087F59)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _serverIp!,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF14253C),
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                    GestureDetector(
                      onTap: _copyServerIp,
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 200),
                        child: _copiedServer
                            ? const Icon(Icons.check_circle_rounded,
                                key: ValueKey('sc'), color: Color(0xFF087F59), size: 20)
                            : const Icon(Icons.copy_rounded,
                                key: ValueKey('sc2'), color: Color(0xFF64748B), size: 20),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Add this IP in your broker API settings for all orders to work.',
                style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
              ),
            ],

            const SizedBox(height: 9),
          ],

          // ── Error state ──────────────────────────────────────────────────
          if (_expanded && _state == _IpCardState.error) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 5, 4, 9),
              child: Text(
                widget.userId.isEmpty
                    ? 'Sign in to manage your static IP.'
                    : 'Could not load IP. Tap Static IP to retry.',
                style: const TextStyle(fontSize: 11, color: Color(0xFFE05252)),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildRequestButton() {
    return SizedBox(
      width: double.infinity,
      child: GestureDetector(
        onTap: _requestIp,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 11),
          decoration: BoxDecoration(
            color: const Color(0xFF087F83),
            borderRadius: BorderRadius.circular(10),
          ),
          alignment: Alignment.center,
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.add_circle_outline_rounded, color: Colors.white, size: 15),
              SizedBox(width: 6),
              Text(
                'Request Static IP',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPendingChip() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF8E6),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFFFD580)),
      ),
      child: const Row(
        children: [
          Icon(Icons.access_time_rounded, color: Color(0xFFB8860B), size: 15),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'Request submitted — admin will assign your IP shortly.',
              style: TextStyle(fontSize: 12, color: Color(0xFF7A5C00)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildApprovedChip() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFE0F3EB),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFBBDCD8)),
      ),
      child: const Row(
        children: [
          Icon(Icons.check_circle_rounded, color: Color(0xFF087F59), size: 15),
          SizedBox(width: 8),
          Expanded(child: Text(
            'Request approved. Reopen to refresh.',
            style: TextStyle(fontSize: 12, color: Color(0xFF087F59)),
          )),
        ],
      ),
    );
  }

  Widget _buildRejectedState() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF0F0),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFFFFCCCC)),
          ),
          child: const Row(
            children: [
              Icon(Icons.cancel_rounded, color: Color(0xFFE05252), size: 15),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Previous request was rejected. You can submit a new one.',
                  style: TextStyle(fontSize: 12, color: Color(0xFF7A2020)),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _buildRequestButton(),
      ],
    );
  }
}

// ── Execution Deck shared controls ────────────────────────────────────────
class _DeckAction extends StatelessWidget {
  const _DeckAction({
    required this.icon,
    required this.title,
    required this.onTap,
    this.selected = false,
  });
  final IconData icon;
  final String title;
  final VoidCallback? onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onTap,
    style: TextButton.styleFrom(
      foregroundColor: const Color(0xFF197A7B),
      disabledForegroundColor: const Color(0xFF7B969A),
      backgroundColor: selected ? const Color(0xFFE5F2EF) : Colors.transparent,
      minimumSize: const Size(0, 44),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      Icon(icon, size: 18),
      const SizedBox(width: 7),
      Flexible(child: Text(title, textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700))),
    ]),
  );
}

class _ContactDetailRow extends StatelessWidget {
  const _ContactDetailRow({
    required this.icon, required this.label, required this.value,
  });
  final IconData icon;
  final String label, value;

  @override
  Widget build(BuildContext context) => Row(children: [
    _PassportIcon(icon: icon),
    const SizedBox(width: 10),
    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: const TextStyle(
        fontSize: 10, color: Color(0xFF64808C), fontWeight: FontWeight.w500,
      )),
      const SizedBox(height: 3),
      Text(value, style: const TextStyle(
        fontSize: 13, color: Color(0xFF203A48), fontWeight: FontWeight.w700,
      ), softWrap: true),
    ])),
  ]);
}

class _DeveloperToolsCard extends StatelessWidget {
  const _DeveloperToolsCard({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => CustomPaint(
    foregroundPainter: const _DashedDeveloperBorder(),
    child: Material(
      color: const Color(0x80F4F9FA),
      borderRadius: BorderRadius.circular(13),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            Container(
              width: 36, height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xFFE5ECF0),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.terminal_rounded,
                  color: Color(0xFF607789), size: 19),
            ),
            const SizedBox(width: 10),
            const Expanded(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Developer tools', style: TextStyle(
                    fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF203A48))),
                SizedBox(height: 3),
                Text('Strategy Seeder', style: TextStyle(
                    fontSize: 11, color: Color(0xFF6B7F89))),
              ],
            )),
            const SizedBox(width: 6),
            const _DevBadge(label: 'DEBUG'),
            const SizedBox(width: 5),
            const Icon(Icons.chevron_right_rounded, size: 17, color: Color(0xFF8AA2A7)),
          ]),
        ),
      ),
    ),
  );
}

// Native dashed border, without adding a dotted-border package.
class _DashedDeveloperBorder extends CustomPainter {
  const _DashedDeveloperBorder();

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 1 || size.height <= 1) return;
    final outline = Path()..addRRect(RRect.fromRectAndRadius(
      Rect.fromLTWH(.5, .5, size.width - 1, size.height - 1),
      const Radius.circular(13),
    ));
    final brush = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = const Color(0xFFAFC5CE);
    for (final metric in outline.computeMetrics()) {
      for (double offset = 0; offset < metric.length; offset += 8) {
        final end = (offset + 4).clamp(0.0, metric.length).toDouble();
        canvas.drawPath(metric.extractPath(offset, end), brush);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedDeveloperBorder oldDelegate) => false;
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

// ── Shimmer loading state ─────────────────────────────────────────────────
// Match the finished passport, security panel and two compact decks.
class _ProfileSkeleton extends StatelessWidget {
  const _ProfileSkeleton();

  Widget _block(double height, {double? width, double radius = 7}) => Container(
    height: height,
    width: width,
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(radius)),
  );

  Widget _surface(Widget child, {bool hero = false}) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      gradient: hero ? const LinearGradient(colors: [Color(0xFFD0E3E5), Color(0xFFC0DFDA)]) : null,
      color: hero ? null : Colors.white.withOpacity(.72),
      borderRadius: BorderRadius.circular(hero ? 20 : 17),
      border: Border.all(color: Colors.white.withOpacity(.9)),
    ),
    child: Shimmer.fromColors(
      baseColor: const Color(0xFFD5E5E7),
      highlightColor: const Color(0xFFF8FCFB),
      child: child,
    ),
  );

  Widget _tile() => Row(children: [
    _block(36, width: 36, radius: 10),
    const SizedBox(width: 10),
    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _block(12, width: 112),
      const SizedBox(height: 7),
      _block(10, width: 156),
    ])),
  ]);

  Widget _heading(double width) => Shimmer.fromColors(
    baseColor: const Color(0xFFCDDFE2),
    highlightColor: Colors.white,
    child: Align(alignment: Alignment.centerLeft, child: _block(14, width: width)),
  );

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading profile',
    child: SafeArea(
      child: ListView(
        padding: EdgeInsets.fromLTRB(16, 12, 16, MediaQuery.of(context).padding.bottom + 110),
        children: [
          const SizedBox(height: 9),
          const Padding(
            padding: EdgeInsets.only(bottom: 22),
            child: Text('Account & Security', style: TextStyle(
                fontSize: 20, fontWeight: FontWeight.w800, color: Color(0xFF152C3C))),
          ),
          _surface(Column(children: [
            Row(children: [
              _block(48, width: 48, radius: 15),
              const SizedBox(width: 10),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _block(18, width: 130), const SizedBox(height: 8), _block(12, width: 106),
              ])),
              _block(23, width: 42),
            ]),
            const SizedBox(height: 12),
            const Divider(height: 1, color: Colors.white),
            const SizedBox(height: 15),
            Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _block(11, width: 112), const SizedBox(height: 6), _block(17, width: 155),
                const SizedBox(height: 8), _block(10, width: 114),
              ])),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                _block(26, width: 40), const SizedBox(height: 11), _block(11, width: 55),
              ]),
            ]),
          ]), hero: true),
          const SizedBox(height: 10),
          _surface(Row(children: [for (var i = 0; i < 3; i++)
            Expanded(child: Column(children: [
              _block(11, width: 41), const SizedBox(height: 7), _block(12, width: 52),
            ])),
          ])),
          const SizedBox(height: 14), _heading(145), const SizedBox(height: 9),
          _surface(Column(children: [
            _tile(), const SizedBox(height: 14), const Divider(height: 1, color: Colors.white),
            const SizedBox(height: 14),
            Row(children: [for (var i = 0; i < 2; i++)
              Expanded(child: Center(child: _block(16, width: 95))),
            ]),
          ])),
          const SizedBox(height: 18), _heading(150), const SizedBox(height: 9),
          _surface(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [Expanded(child: _block(13, width: 115)), const SizedBox(width: 30), _block(13, width: 32)]),
            const SizedBox(height: 14), _tile(), const SizedBox(height: 11), _tile(),
            const SizedBox(height: 13), const Divider(height: 1, color: Colors.white),
            const SizedBox(height: 13), _tile(),
          ])),
          if (_showDeveloperTools) ...[const SizedBox(height: 14), _surface(_tile())],
          const SizedBox(height: 16),
          _surface(Center(child: _block(17, width: 160))),
        ],
      ),
    ),
  );
}

class _PassportBrokerIcon extends StatelessWidget {
  const _PassportBrokerIcon({required this.broker, this.size = 42});
  final BrokerType broker;
  final double size;

  static const Map<BrokerType, String> _logoUrls = {
    BrokerType.angelOne:
    'https://is1-ssl.mzstatic.com/image/thumb/Purple211/v4/f3/51/b8/f351b828-d094-62d5-af7f-1e46d63cc40b/AppIcon-v2-0-0-1x_U007epad-0-11-0-sRGB-85-220.png/640x640bb.webp',
    BrokerType.upstox:
    'https://cdn-1.webcatalog.io/catalog/upstox/upstox-icon.png?v=1773016964295',
    BrokerType.dhan:
    'https://fastly.mwm-storage.mwmcdn.com/raw_files/a6cfd79f-004c-49e1-8b57-b1bdea678053?format=webp&height=640',
    BrokerType.aliceBlue:
    'https://images.seeklogo.com/logo-png/49/1/alice-blue-logo-png_seeklogo-492628.png',
    BrokerType.mstock:
    'https://fastly.mwm-storage.mwmcdn.com/raw_files/5403adff-724a-47ec-8b86-1d55b8d1b049',
    BrokerType.kotakNeo:
    'https://fastly.mwm-storage.mwmcdn.com/raw_files/6d824a73-9fac-4643-931e-4a2982dc2581?format=webp&height=640',
    BrokerType.shoonya:
    'https://fastly.mwm-storage.mwmcdn.com/raw_files/b30cd002-a12a-47bf-b12d-7c742ca96438',
    BrokerType.groww:
    'https://assets-netstorage.groww.in/stocks-ipo/logos/GROWW.png',
    BrokerType.zerodha:
    'https://cdn-1.webcatalog.io/catalog/zerodha-kite/zerodha-kite-icon.png?v=1769992359144',
    BrokerType.fyers:
    'https://media.ipoji.com/broker/images/fyers-logo.jpeg',
  };

  @override
  Widget build(BuildContext context) {
    final name = broker.displayName.trim();
    final fallback = Text(
      name.isEmpty ? 'B' : name[0].toUpperCase(),
      style: TextStyle(fontWeight: FontWeight.w800, fontSize: size * .43, color: const Color(0xFF087F83)),
    );
    final logoUrl = _logoUrls[broker];

    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft, end: Alignment.bottomRight,
          colors: [Colors.white, Color(0xFFE3F1F2)],
        ),
        border: Border.all(color: Colors.white),
        borderRadius: BorderRadius.circular(11),
      ),
      child: logoUrl == null ? fallback : ClipRRect(
        borderRadius: BorderRadius.circular(7),
        child: Image.network(
          logoUrl,
          width: size - 8,
          height: size - 8,
          fit: BoxFit.contain,
          excludeFromSemantics: true,
          frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
            if (wasSynchronouslyLoaded || frame != null) return child;
            return fallback;
          },
          errorBuilder: (context, error, stackTrace) => fallback,
        ),
      ),
    );
  }
}

class _PassportGroup extends StatelessWidget {
  const _PassportGroup({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Container(
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(17),
      gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
          colors: [Colors.white.withOpacity(.94), const Color(0xFFF7FCFB).withOpacity(.86)]),
      border: Border.all(color: Colors.white),
      boxShadow: [BoxShadow(color: const Color(0xFF264F52).withOpacity(.055), blurRadius: 12, offset: const Offset(0, 5))],
    ),
    child: Column(children: [for (var i = 0; i < children.length; i++) ...[
      if (i != 0) const Divider(height: 1, thickness: 1, indent: 12, endIndent: 12, color: Color(0xFFE0EBEB)),
      children[i],
    ]]),
  );
}

class _PassportIcon extends StatelessWidget {
  const _PassportIcon({required this.icon});
  final IconData icon;
  @override
  Widget build(BuildContext context) => Container(width: 36, height: 36,
      decoration: BoxDecoration(color: const Color(0xFFDCEEEB), borderRadius: BorderRadius.circular(10)),
      child: Icon(icon, color: const Color(0xFF128184), size: 19));
}

class _PassportRow extends StatelessWidget {
  const _PassportRow({required this.icon, required this.title, required this.subtitle,
    required this.onTap, this.leading, this.trailing});
  final IconData icon;
  final String title, subtitle;
  final VoidCallback onTap;
  final Widget? leading, trailing;
  @override
  Widget build(BuildContext context) => Material(color: Colors.transparent, child: InkWell(
    onTap: onTap, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11), child: Row(children: [
    leading ?? _PassportIcon(icon: icon), const SizedBox(width: 10),
    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF203A48))),
      const SizedBox(height: 3), Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Color(0xFF6B7F89))),
    ])),
    if (trailing != null) ...[const SizedBox(width: 5), trailing!],
    const SizedBox(width: 4), const Icon(Icons.chevron_right_rounded, size: 18, color: Color(0xFF8AA2A7)),
  ])),
  ));
}

class _PassportBadge extends StatelessWidget {
  const _PassportBadge({required this.text, this.dark = false, this.warning = false, this.neutral = false});
  final String text;
  final bool dark, warning, neutral;
  @override
  Widget build(BuildContext context) {
    final fg = dark ? (warning ? const Color(0xFFFFD99B) : const Color(0xFFBEF1DA)) : neutral ? const Color(0xFF657C82) : const Color(0xFF167657);
    return Container(padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5), decoration: BoxDecoration(
        color: dark ? fg.withOpacity(.12) : neutral ? const Color(0xFFEAF0F1) : const Color(0xFFDBEEE4),
        borderRadius: BorderRadius.circular(7)), child: Row(mainAxisSize: MainAxisSize.min, children: [
      if (!neutral && !dark) ...[Container(width: 6, height: 6, decoration: const BoxDecoration(color: Color(0xFF169F74), shape: BoxShape.circle)), const SizedBox(width: 4)],
      Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: fg)),
    ]));
  }
}
