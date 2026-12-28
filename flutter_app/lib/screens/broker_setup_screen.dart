import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../cubits/cubits.dart';
import '../models/broker_connection.dart';
import '../repositories/broker_repository.dart';
import 'dart:convert';
import 'dart:ui' show ImageFilter;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'package:webview_flutter/webview_flutter.dart';
import 'package:shimmer/shimmer.dart';

// ── Callback URL helpers ───────────────────────────────────────────────────────
//
// The OAuth brokers (Zerodha, Fyers) require the user to register a redirect /
// callback URL in their developer portals. That URL is:
//
//   {server_base}/oauth/callback/{broker_slug}
//
// where {server_base} is built from the user's assigned_ip stored in Firestore.
// When no IP has been assigned we fall back to the hard-coded default so the
// screen still works during development.
//
// Set [bypassIpCheck] = true to skip the "no IP assigned" warning, which is
// useful for testing without a real assigned IP.

const bool kBypassIpCheck = true; // ← flip to false to enforce IP assignment

/// Returns the OAuth callback URL for a given broker slug, using
/// the supplied [assignedIp].  Falls back to [_kDefaultServerBase] when
/// [assignedIp] is null or empty.
///
/// For Zerodha and Fyers the redirect URL registered in the broker's
/// developer portal must be http://localhost/oauth/callback/{slug}.
/// Using localhost avoids Android's cleartext HTTP block — the WebView
/// intercepts the navigation before any real network request is made.
String callbackUrlFor(String brokerSlug, String? assignedIp) {
  return 'http://localhost/oauth/callback/$brokerSlug';
}

/// Slug used in callback URL paths.
extension BrokerCallbackSlug on BrokerType {
  String? get callbackSlug {
    switch (this) {
      case BrokerType.zerodha:
        return 'zerodha';
      case BrokerType.fyers:
        return 'fyers';
      case BrokerType.aliceBlue:
        return 'alice_blue';
      case BrokerType.shoonya:
        return 'shoonya';
      default:
        return null; // non-OAuth brokers have no callback URL
    }
  }
}

// ── _PreflightBanner ──────────────────────────────────────────────────────────
// Shown above the credential form for OAuth brokers. Explains the one-time
// developer portal setup the user must do before they can fill the form.
// Dismissible — collapses once the user confirms they've read it.
class _PreflightBanner extends StatefulWidget {
  const _PreflightBanner({required this.broker});
  final BrokerType broker;
  @override
  State<_PreflightBanner> createState() => _PreflightBannerState();
}

class _PreflightBannerState extends State<_PreflightBanner> {
  bool _dismissed = false;
  bool _copied = false;

  Future<void> _copy(String url) async {
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    setState(() => _copied = true);
    await Future<void>.delayed(const Duration(seconds: 2));
    if (mounted) setState(() => _copied = false);
  }

  String get _portalUrl => switch (widget.broker) {
    BrokerType.zerodha   => 'kite.trade/connect/apps',
    BrokerType.fyers     => 'myapi.fyers.in',
    BrokerType.aliceBlue => 'a3.aliceblueonline.com',
    BrokerType.shoonya   => 'shoonya developer portal',
    _                    => 'broker developer portal',
  };

  String get _keyName => switch (widget.broker) {
    BrokerType.zerodha   => 'API Key & API Secret',
    BrokerType.fyers     => 'App ID & App Secret',
    BrokerType.aliceBlue => 'App Code & API Secret',
    BrokerType.shoonya   => 'App Key & Secret Code',
    _                    => 'API Key & Secret',
  };

  @override
  Widget build(BuildContext context) {
    final slug = widget.broker.callbackSlug;
    if (slug == null || _dismissed) return const SizedBox.shrink();

    final callbackUrl = callbackUrlFor(slug, null);

    return AnimatedSize(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
      child: Container(
        margin: const EdgeInsets.only(bottom: 14),
        decoration: BoxDecoration(
          color: const Color(0xFFF0FAFA),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFB2D8D3)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 10, 0),
              child: Row(children: [
                const Icon(Icons.info_outline_rounded, size: 16, color: Color(0xFF087F83)),
                const SizedBox(width: 7),
                const Expanded(
                  child: Text(
                    'One-time setup required',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF14253C)),
                  ),
                ),
                GestureDetector(
                  onTap: () => setState(() => _dismissed = true),
                  child: const Padding(
                    padding: EdgeInsets.all(6),
                    child: Icon(Icons.close_rounded, size: 16, color: Color(0xFF7A8FA6)),
                  ),
                ),
              ]),
            ),

            // Steps
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _bannerStep('1', 'Open $_portalUrl → create a new app.'),
                  const SizedBox(height: 6),
                  _bannerStep('2', 'Set the Redirect URL to exactly:'),
                  const SizedBox(height: 6),
                  // Copyable callback URL
                  GestureDetector(
                    onTap: () => _copy(callbackUrl),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE3F4F3),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFF9ECFCA)),
                      ),
                      child: Row(children: [
                        Expanded(
                          child: Text(
                            callbackUrl,
                            style: const TextStyle(
                              fontSize: 11,
                              fontFamily: 'monospace',
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF087F83),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 180),
                          child: _copied
                              ? const Icon(Icons.check_circle_rounded, size: 15, color: Color(0xFF087F59), key: ValueKey('chk'))
                              : const Icon(Icons.copy_rounded, size: 14, color: Color(0xFF087F83), key: ValueKey('cpy')),
                        ),
                      ]),
                    ),
                  ),
                  const SizedBox(height: 6),
                  _bannerStep('3', 'Copy your $_keyName and paste them below.'),
                ],
              ),
            ),

            // Got it button
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
              child: GestureDetector(
                onTap: () => setState(() => _dismissed = true),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  decoration: BoxDecoration(
                    color: const Color(0xFF087F83),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Row(mainAxisSize: MainAxisSize.min, children: [
                    Text('Got it, continue', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white)),
                    SizedBox(width: 6),
                    Icon(Icons.arrow_downward_rounded, size: 13, color: Colors.white),
                  ]),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bannerStep(String number, String text) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Container(
        width: 18, height: 18,
        margin: const EdgeInsets.only(top: 1, right: 7),
        decoration: const BoxDecoration(color: Color(0xFFCCECEA), shape: BoxShape.circle),
        child: Center(child: Text(number, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Color(0xFF087F83)))),
      ),
      Expanded(child: Text(text, style: const TextStyle(fontSize: 12, color: Color(0xFF2E3D4F)))),
    ],
  );
}

// ── BrokerSetupScreen ─────────────────────────────────────────────────────────
//
// Entry point. Reads the current BrokerCubit state and shows either:
//   • The connected status card  (BrokerLoaded + connection exists)
//   • The setup form             (no connection, or user tapped "Reconfigure")
//
// The screen hosts a broker picker (Angel One, Upstox, …) so the user can
// connect any supported broker; the selected broker drives the credential
// form shown below it.

class BrokerSetupScreen extends StatefulWidget {
  const BrokerSetupScreen({super.key, this.isOnboarding = false, this.onDone});

  /// True when shown as part of the post-subscription onboarding flow.
  /// Adds a "Skip for now" button and changes the title/subtitle.
  final bool isOnboarding;

  /// Called after a successful connect OR when the user taps "Skip".
  /// The router uses this to mark broker onboarding done and cache the flag.
  final Future<void> Function()? onDone;

  @override
  State<BrokerSetupScreen> createState() => _BrokerSetupScreenState();
}

class _BrokerSetupScreenState extends State<BrokerSetupScreen> {
  BrokerType _selected = BrokerType.angelOne;
  BrokerLoaded? _lastLoaded;
  bool _editing = false;
  bool _reconfiguring = false;
  bool _showOverlay = false;
  Map<String, dynamic>? _existingCreds;
  final ScrollController _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _top() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
    });
  }

  void _openEditor(BrokerType broker, {bool reconfigure = false}) {
    FocusManager.instance.primaryFocus?.unfocus();

    if (reconfigure) {
      // Fetch credentials first, then open the form in one setState so
      // initState on each form widget runs with real data already present.
      // Show a loading state while waiting (usually < 200 ms).
      setState(() {
        _selected      = broker;
        _editing       = true;
        _reconfiguring = true;
        _existingCreds = null; // null = still loading
      });
      _top();
      context.read<BrokerCubit>().fetchRawCredentials(broker.id).then((data) {
        if (!mounted || !_reconfiguring || _selected != broker) return;
        setState(() => _existingCreds = data ?? {}); // {} triggers form rebuild with data
      });
    } else {
      setState(() {
        _selected      = broker;
        _editing       = true;
        _reconfiguring = false;
        _existingCreds = null;
      });
      _top();
    }
  }

  void _closeEditor() {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _editing = false;
      _reconfiguring = false;
      _existingCreds = null;
    });
    _top();
  }

  void _beginSave(BrokerConnectionInput input) {
    if (_showOverlay || context.read<BrokerCubit>().state is BrokerSaving) return;
    // OAuth brokers handle the full flow internally — no overlay needed.
    // Non-OAuth brokers show the saving overlay while the server verifies.
    if (input.broker.authType != BrokerAuthType.oauth) {
      setState(() => _showOverlay = true);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) FocusManager.instance.primaryFocus?.unfocus();
    });
    context.read<BrokerCubit>().save(input);
  }

  Future<void> _completeConnection() async {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: const Text('Broker connected successfully'),
      backgroundColor: const Color(0xFF087F59),
      behavior: SnackBarBehavior.floating,
      margin: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ));
    if (widget.isOnboarding) {
      await Future<void>.delayed(const Duration(milliseconds: 350));
      if (!mounted) return;
      await widget.onDone?.call();
      if (mounted) context.go('/home/dashboard');
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!mounted) return;
    _closeEditor();
    setState(() => _showOverlay = false);
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<BrokerCubit, BrokerState>(
      listener: (context, state) async {
        if (state is BrokerSaveSuccess) {
          // OAuth brokers complete the connection inside _OAuthForm — they
          // call onComplete directly and never reach this listener path.
          // Non-OAuth brokers: save+verify succeeded — connection is done.
          await _completeConnection();
        } else if (state is BrokerSaveFailed) {
          if (!mounted) return;
          setState(() => _showOverlay = false);
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(state.message),
            backgroundColor: const Color(0xFFC43853),
            behavior: SnackBarBehavior.floating,
            margin: const EdgeInsets.all(16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ));
        } else if (state is BrokerSwitchNeedsRelogin) {
          // User tapped a broker whose token has expired.
          // Open the reconfigure editor directly so they can re-authenticate.
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
              '${state.connection.displayName} session has expired. '
              'Please reconnect to continue.',
            ),
            backgroundColor: const Color(0xFFE6A817),
            behavior: SnackBarBehavior.floating,
            margin: const EdgeInsets.all(16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ));
          _openEditor(state.connection.broker, reconfigure: true);
        }
      },
      builder: (context, state) {
        if (state is BrokerLoaded) _lastLoaded = state;
        final isSaving = state is BrokerSaving || _showOverlay;
        return PopScope(
          canPop: !_editing && !isSaving,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && _editing && !isSaving) _closeEditor();
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              const Positioned.fill(child: DecoratedBox(
                decoration: BoxDecoration(gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFFF3F9FC), Color(0xFFDDF2EB), Color(0xFFDCE7FB)],
                )),
              )),
              Scaffold(
                backgroundColor: Colors.transparent,
                resizeToAvoidBottomInset: true,
                appBar: _appBar(context, isSaving),
                body: _buildBody(context, state, isSaving),
                bottomNavigationBar: _buildFloatingAddButton(isSaving),
              ),
              Positioned.fill(child: IgnorePointer(
                ignoring: !isSaving,
                child: AnimatedOpacity(
                  opacity: isSaving ? 1 : 0,
                  duration: const Duration(milliseconds: 160),
                  child: const _BrokerSavingOverlay(),
                ),
              )),
            ],
          ),
        );
      },
    );
  }

  PreferredSizeWidget _appBar(BuildContext context, bool saving) => AppBar(
    backgroundColor: Colors.transparent,
    surfaceTintColor: Colors.transparent,
    elevation: 0,
    scrolledUnderElevation: 0,
    automaticallyImplyLeading: false,
    titleSpacing: widget.isOnboarding && !_editing ? 18 : 0,
    leading: (!widget.isOnboarding || _editing) ? IconButton(
      tooltip: 'Back',
      onPressed: saving ? null : () {
        if (_editing) {
          _closeEditor();
        } else {
          Navigator.of(context).maybePop();
        }
      },
      icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19, color: Color(0xFF14253C)),
    ) : null,
    title: Text(
      _editing ? (_reconfiguring ? 'Reconfigure broker' : 'Add broker')
          : widget.isOnboarding ? 'Connect Your Broker' : 'Broker Setup',
      style: const TextStyle(color: Color(0xFF14253C), fontSize: 20, fontWeight: FontWeight.w800),
    ),
    actions: [
      if (widget.isOnboarding && !_editing)
        TextButton(
          onPressed: saving ? null : () async {
            await widget.onDone?.call();
            if (mounted) context.go('/home/dashboard');
          },
          child: const Text('Skip'),
        )
      else
        const Padding(
          padding: EdgeInsets.only(right: 18),
          child: Icon(Icons.shield_outlined, color: Color(0xFF087F83), size: 22),
        ),
    ],
  );

  // Scaffold reserves the footer's height, so the last list item is
  // never obscured by the floating CTA. No footer while editing credentials.
  Widget? _buildFloatingAddButton(bool saving) {
    final allConnections = _lastLoaded?.connections ?? <BrokerConnection>[];
    // Exclude both connected and expired-but-reconnectable brokers — they
    // already have credentials and appear in their own tiers on screen.
    final linked = allConnections
        .where((c) => c.isConnected || c.wasTokenExpired)
        .map((c) => c.broker)
        .toSet();
    if (_editing || linked.isEmpty) return null;
    final available = BrokerType.values.where((b) => !linked.contains(b)).toList();
    if (available.isEmpty) return null;

    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Container(
        height: 54,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(17),
          gradient: const LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [Color(0xFF087B83), Color(0xFF129889)],
          ),
          boxShadow: const [
            BoxShadow(color: Color(0x33117F83), blurRadius: 16, offset: Offset(0, 6)),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(17),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: saving ? null : () => _openEditor(available.first),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 17),
              child: Row(children: [
                Icon(Icons.add_circle_outline_rounded, color: Colors.white, size: 22),
                SizedBox(width: 9),
                Expanded(child: Text('Add another broker', textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Colors.white))),
                SizedBox(width: 9),
                Icon(Icons.arrow_forward_rounded, color: Colors.white, size: 19),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context, BrokerState state, bool saving) {
    if (state is BrokerLoading && _lastLoaded == null && !_editing) {
      return const _BrokerSkeleton();
    }
    final loaded = _lastLoaded;
    final connected = loaded?.connections.where((c) => c.isConnected).toList()
        ?? <BrokerConnection>[];
    // Expired: disconnected specifically because of token expiry — not brokers
    // the user never set up or manually removed.
    final expired = loaded?.connections
        .where((c) => !c.isConnected && c.wasTokenExpired)
        .toList() ?? <BrokerConnection>[];
    final linkedTypes = {
      ...connected.map((c) => c.broker),
      // Expired brokers still have credentials — exclude them from "add new"
      // dropdown so the user is directed to the reconnect tier instead.
      ...expired.map((c) => c.broker),
    };
    final available = BrokerType.values.where((b) => !linkedTypes.contains(b)).toList();
    BrokerConnection? active;
    // Same fallback as the original ActiveBrokerSection.
    for (final c in connected) {
      if (c.brokerId == loaded?.activeBrokerId) { active = c; break; }
    }
    if (active == null) {
      for (final c in connected) {
        if (c.broker == BrokerType.angelOne) { active = c; break; }
      }
    }
    if (active == null && connected.isNotEmpty) active = connected.first;
    final currentActive = active;
    final showEditor = _editing || currentActive == null;
    final formOptions = _reconfiguring
        ? <BrokerType>[_selected]
        : <BrokerType>{_selected, ...available}.toList();
    final displayBroker = showEditor ? _selected : currentActive!.broker;

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        controller: _scroll,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.isOnboarding && !_editing) ...[
              _OnboardingStepBanner(),
              const SizedBox(height: 16),
            ],
            if (showEditor) ...[
              if (!_reconfiguring) ...[
                _BrokerGlassCard(
                  padding: const EdgeInsets.all(12),
                  child: DropdownButton<BrokerType>(
                    value: _selected,
                    isExpanded: true,
                    underline: const SizedBox.shrink(),
                    borderRadius: BorderRadius.circular(14),
                    dropdownColor: const Color(0xFFF1FAFA),
                    icon: const Icon(Icons.keyboard_arrow_down_rounded),
                    items: formOptions.map((b) => DropdownMenuItem<BrokerType>(
                      value: b,
                      child: Row(children: [
                        _FrostBrokerIcon(broker: b, size: 32),
                        const SizedBox(width: 10),
                        Expanded(child: Text(b.displayName, overflow: TextOverflow.ellipsis)),
                      ]),
                    )).toList(),
                    onChanged: saving ? null : (b) {
                      if (b == null) return;
                      FocusManager.instance.primaryFocus?.unfocus();
                      setState(() => _selected = b);
                    },
                  ),
                ),
                const SizedBox(height: 12),
              ],
              // While reconfiguring, wait for credentials to load before
              // showing the form. This ensures initState fires with real data.
              if (_reconfiguring && _existingCreds == null) ...[
                const _CredentialsLoadingPlaceholder(),
              ] else
              _SetupForm(
                // Include existingCreds identity in the key so Flutter tears
                // down and recreates the form (re-running initState) the
                // moment real credential data arrives.
                key: ValueKey('${_selected.id}_${_existingCreds.hashCode}'),
                broker: _selected,
                isSaving: saving,
                isOnboarding: widget.isOnboarding,
                existingCreds: _reconfiguring ? _existingCreds : null,
                onSave: _beginSave,
                onOAuthComplete: () {
                  if (!mounted) return;
                  setState(() => _showOverlay = false);
                  _completeConnection();
                },
              ),
              if (_editing) ...[
                const SizedBox(height: 8),
                TextButton(
                  onPressed: saving ? null : _closeEditor,
                  child: const Text('Cancel', style: TextStyle(color: Color(0xFF52647B))),
                ),
              ],
            ] else ...[
              _FrostSectionTitle(title: 'Broker connections', trailing: '${connected.length} connected'),
              const SizedBox(height: 12),
              _FrostRail(
                activeBroker: currentActive!,
                connectedBrokers: connected,
                saving: saving,
                onSelect: (connection) {
                  FocusManager.instance.primaryFocus?.unfocus();
                  context.read<BrokerCubit>().setActiveBroker(connection.brokerId);
                },
                onConfigure: (connection) => _openEditor(connection.broker, reconfigure: true),
                onRemove: (connection) => _confirmBrokerDisconnect(context, connection),
              ),
              if (expired.isNotEmpty) ...[
                const SizedBox(height: 20),
                _FrostSectionTitle(
                  title: 'Session expired',
                  trailing: '${expired.length} need reconnect',
                  trailingColor: const Color(0xFFD97706),
                ),
                const SizedBox(height: 10),
                for (final c in expired)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _ExpiredBrokerCard(
                      connection: c,
                      onReconnect: () => _openEditor(c.broker, reconfigure: true),
                      onRemove: () => _confirmBrokerDisconnect(context, c),
                    ),
                  ),
              ],
            ],
            const SizedBox(height: 14),
            _HelpCard(key: ValueKey(displayBroker), broker: displayBroker),
            if (widget.isOnboarding && !_editing) ...[
              const SizedBox(height: 8),
              _SkipNudge(onSkip: () async {
                if (saving) return;
                await widget.onDone?.call();
                if (mounted) context.go('/home/dashboard');
              }),
            ],
          ],
        ),
      ),
    );
  }
}

class _FrostSectionTitle extends StatelessWidget {
  const _FrostSectionTitle({required this.title, required this.trailing, this.trailingColor});
  final String title, trailing;
  final Color? trailingColor;
  @override
  Widget build(BuildContext context) => Row(children: [
    Expanded(child: Text(title, style: const TextStyle(fontSize: 14,
        fontWeight: FontWeight.w800, color: Color(0xFF14253C)))),
    Text(trailing, style: TextStyle(fontSize: 11,
        color: trailingColor ?? const Color(0xFF52647B))),
  ]);
}

// Only fixed public broker domains are sent to the icon service.
// No account identifiers, credentials, or tokens are used in image URLs.
class _FrostBrokerIcon extends StatelessWidget {
  const _FrostBrokerIcon({required this.broker, this.size = 42});
  final BrokerType broker;
  final double size;

  static const Map<BrokerType, String> _domains = {
    BrokerType.angelOne: 'angelone.in',
    BrokerType.upstox: 'upstox.com',
    BrokerType.dhan: 'dhan.co',
    BrokerType.aliceBlue: 'aliceblueonline.com',
    BrokerType.mstock: 'mstock.com',
    BrokerType.kotakNeo: 'kotakneo.com',
    BrokerType.shoonya: 'shoonya.com',
    BrokerType.groww: 'groww.in',
    BrokerType.zerodha: 'zerodha.com',
    BrokerType.fyers: 'fyers.in',
  };

  @override
  Widget build(BuildContext context) {
    final name = broker.displayName.trim();
    final fallback = Text(
      name.isEmpty ? 'B' : name[0].toUpperCase(),
      style: TextStyle(fontWeight: FontWeight.w800, fontSize: size * .43, color: const Color(0xFF087F83)),
    );
    final domain = _domains[broker];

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
      child: domain == null ? fallback : ClipRRect(
        borderRadius: BorderRadius.circular(7),
        child: Image.network(
          Uri.https('www.google.com', '/s2/favicons', {'domain': domain, 'sz': '128'}).toString(),
          width: size - 12,
          height: size - 12,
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

// One unified rail. Active account appears first and isn't repeated.
class _FrostRail extends StatelessWidget {
  const _FrostRail({
    required this.activeBroker,
    required this.connectedBrokers,
    required this.saving,
    required this.onSelect,
    required this.onConfigure,
    required this.onRemove,
  });

  final BrokerConnection activeBroker;
  final List<BrokerConnection> connectedBrokers;
  final bool saving;
  final ValueChanged<BrokerConnection> onSelect, onConfigure, onRemove;

  @override
  Widget build(BuildContext context) {
    final ordered = [
      activeBroker,
      ...connectedBrokers.where((c) => c.brokerId != activeBroker.brokerId),
    ];

    return Stack(
      children: [
        if (ordered.length > 1)
          Positioned(
            left: 5,
            top: 25,
            bottom: 34,
            width: 1.5,
            child: DecoratedBox(decoration: BoxDecoration(
              color: const Color(0xFF9DBFBC),
              borderRadius: BorderRadius.circular(2),
            )),
          ),
        Column(
          children: [
            for (var i = 0; i < ordered.length; i++)
              Padding(
                key: ValueKey(ordered[i].brokerId),
                padding: EdgeInsets.only(bottom: i == ordered.length - 1 ? 0 : 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 21),
                      child: Container(
                        width: 12, height: 12,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: i == 0 ? const Color(0xFF0D8B7B) : const Color(0xFF9CBDB9),
                          border: Border.all(color: const Color(0xFFE8F5F0), width: 2),
                          boxShadow: i == 0 ? const [
                            BoxShadow(color: Color(0x440D8B7B), blurRadius: 7, spreadRadius: 2),
                          ] : null,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: i == 0
                          ? _ConnectedCard(
                        connection: ordered[i],
                        isSaving: saving,
                        onConfigure: () => onConfigure(ordered[i]),
                        onRemove: () => onRemove(ordered[i]),
                      )
                          : _FrostBrokerRow(
                        connection: ordered[i],
                        onSelect: saving ? null : () => onSelect(ordered[i]),
                        onConfigure: saving ? null : () => onConfigure(ordered[i]),
                        onRemove: saving ? null : () => onRemove(ordered[i]),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}

// ── _ExpiredBrokerCard ────────────────────────────────────────────────────────
// Shown for brokers whose token expired overnight (wasTokenExpired == true).
// Visually distinct from regular disconnected brokers — amber warning style,
// credentials still visible, "Reconnect" as the primary CTA.
class _ExpiredBrokerCard extends StatelessWidget {
  const _ExpiredBrokerCard({
    required this.connection,
    required this.onReconnect,
    required this.onRemove,
  });
  final BrokerConnection connection;
  final VoidCallback onReconnect;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: const Color(0xFFFFFBEB),
        border: Border.all(color: const Color(0xFFFBBF24), width: 1.2),
        boxShadow: const [
          BoxShadow(color: Color(0x14D97706), blurRadius: 10, offset: Offset(0, 4)),
        ],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          _FrostBrokerIcon(broker: connection.broker, size: 38),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(connection.displayName,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700,
                    color: Color(0xFF14253C))),
            const SizedBox(height: 3),
            const Row(children: [
              Icon(Icons.warning_amber_rounded, size: 12, color: Color(0xFFD97706)),
              SizedBox(width: 4),
              Text('Session expired — reconnect to trade',
                  style: TextStyle(fontSize: 11, color: Color(0xFFD97706),
                      fontWeight: FontWeight.w600)),
            ]),
          ])),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert_rounded, size: 19, color: Color(0xFF52647B)),
            padding: EdgeInsets.zero,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
            color: const Color(0xFFF4FCFA),
            onSelected: (v) { if (v == 'remove') onRemove(); },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'remove',
                  child: Text('Remove', style: TextStyle(color: Color(0xFFC43853)))),
            ],
          ),
        ]),
        if (connection.clientId.isNotEmpty) ...[
          const SizedBox(height: 10),
          const Divider(height: 1, color: Color(0xFFFDE68A)),
          const SizedBox(height: 10),
          Text('Client ID',
              style: const TextStyle(fontSize: 11, color: Color(0xFF92400E))),
          const SizedBox(height: 2),
          Text(connection.clientId,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700,
                  color: Color(0xFF14253C))),
        ],
        const SizedBox(height: 12),
        SizedBox(
          height: 42,
          child: FilledButton.icon(
            onPressed: onReconnect,
            icon: const Icon(Icons.link_rounded, size: 16),
            label: const Text('Reconnect', style: TextStyle(fontSize: 13)),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFD97706),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
            ),
          ),
        ),
      ]),
    );
  }
}

class _FrostBrokerMenu extends StatelessWidget {
  const _FrostBrokerMenu({required this.connection, this.onConfigure, this.onRemove});
  final BrokerConnection connection;
  final VoidCallback? onConfigure, onRemove;

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    enabled: onConfigure != null || onRemove != null,
    tooltip: 'Manage ${connection.displayName}',
    icon: const Icon(Icons.more_vert_rounded, size: 19, color: Color(0xFF52647B)),
    padding: EdgeInsets.zero,
    constraints: const BoxConstraints(minWidth: 148),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
    color: const Color(0xFFF4FCFA),
    onSelected: (value) {
      if (value == 'configure') onConfigure?.call();
      if (value == 'remove') onRemove?.call();
    },
    itemBuilder: (_) => [
      if (onConfigure != null)
        const PopupMenuItem(value: 'configure', child: Text('Reconfigure')),
      if (onRemove != null)
        const PopupMenuItem(value: 'remove', child: Text('Disconnect',
            style: TextStyle(color: Color(0xFFC43853)))),
    ],
  );
}

class _FrostBrokerRow extends StatelessWidget {
  const _FrostBrokerRow({required this.connection,
    required this.onSelect, required this.onConfigure, required this.onRemove});
  final BrokerConnection connection;
  final VoidCallback? onSelect, onConfigure, onRemove;
  @override
  Widget build(BuildContext context) => _BrokerGlassCard(
    padding: const EdgeInsets.fromLTRB(10, 5, 3, 5),
    child: Row(children: [
      Expanded(child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onSelect,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(children: [
            _FrostBrokerIcon(broker: connection.broker, size: 37),
            const SizedBox(width: 8),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(connection.displayName, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: Color(0xFF14253C))),
              const SizedBox(height: 3),
              Text(connection.clientId.isEmpty ? 'Connected' : connection.clientId,
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: Color(0xFF52647B))),
            ])),
            Semantics(label: 'Set active', child: const Icon(Icons.radio_button_unchecked_rounded,
                size: 20, color: Color(0xFF94A8B3))),
          ]),
        ),
      )),
      _FrostBrokerMenu(connection: connection, onConfigure: onConfigure, onRemove: onRemove),
    ]),
  );
}

class _ConnectedCard extends StatelessWidget {
  const _ConnectedCard({required this.connection, required this.isSaving, required this.onConfigure, required this.onRemove});
  final BrokerConnection connection;
  final bool isSaving;
  final VoidCallback onConfigure, onRemove;
  @override
  Widget build(BuildContext context) {
    final verified = connection.lastVerifiedAt;
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: const LinearGradient(
          begin: Alignment.topLeft, end: Alignment.bottomRight,
          colors: [Color(0xFFF9FFFF), Color(0xFFE0F3EC), Color(0xFFDBEBF4)],
        ),
        border: Border.all(color: const Color(0xFFA5D6CC)),
        boxShadow: const [BoxShadow(color: Color(0x12157C73), blurRadius: 14, offset: Offset(0, 5))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          _FrostBrokerIcon(broker: connection.broker),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(connection.displayName, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: Color(0xFF14253C))),
            const SizedBox(height: 3),
            const Row(children: [
              Icon(Icons.circle, size: 7, color: Color(0xFF087F59)),
              SizedBox(width: 5),
              Flexible(child: Text('Active execution account', maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: Color(0xFF087F59), fontWeight: FontWeight.w600))),
            ]),
          ])),
          _FrostBrokerMenu(
            connection: connection,
            onConfigure: isSaving ? null : onConfigure,
            onRemove: isSaving ? null : onRemove,
          ),
        ]),
        const SizedBox(height: 14),
        const Divider(height: 1, color: Color(0xFFD6E6E7)),
        const SizedBox(height: 12),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: _detail('Client ID', connection.clientId.isEmpty ? '—' : connection.clientId)),
          const SizedBox(width: 10),
          Expanded(child: _detail('Last verified', verified == null ? 'Not verified' : DateFormat('d MMM, h:mm a').format(verified))),
        ]),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: OutlinedButton.icon(
            onPressed: isSaving ? null : () => context.read<BrokerCubit>().reverify(connection.brokerId),
            icon: const Icon(Icons.refresh_rounded, size: 16),
            label: const Text('Re-verify', style: TextStyle(fontSize: 12)),
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF087F83),
              side: const BorderSide(color: Color(0xFFBBD3D6)),
              backgroundColor: const Color(0x99FFFFFF),
              minimumSize: const Size(0, 44),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
            ),
          )),
          const SizedBox(width: 9),
          Expanded(child: FilledButton.icon(
            onPressed: isSaving ? null : onConfigure,
            icon: const Icon(Icons.tune_rounded, size: 16),
            label: const Text('Configure', style: TextStyle(fontSize: 12)),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF087F83),
              minimumSize: const Size(0, 44),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
            ),
          )),
        ]),
      ]),
    );
  }

  Widget _detail(String label, String value) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(fontSize: 11, color: Color(0xFF52647B))),
      const SizedBox(height: 4),
      Text(value, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF14253C))),
    ],
  );
}

void _confirmBrokerDisconnect(BuildContext context, BrokerConnection connection) {
  final cubit = context.read<BrokerCubit>();
  showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text('Disconnect ${connection.displayName}?'),
      content: const Text('Orders routed through this broker may no longer execute until it is reconnected.'),
      actions: [
        TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            Navigator.of(dialogContext).pop();
            cubit.delete(connection.brokerId);
          },
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFFC43853)),
          child: const Text('Disconnect'),
        ),
      ],
    ),
  );
}

class _SetupForm extends StatelessWidget {
  const _SetupForm({
    super.key,
    required this.broker,
    required this.isSaving,
    this.isOnboarding = false,
    this.existingCreds,
    required this.onSave,
    required this.onOAuthComplete,
  });
  final BrokerType broker;
  final bool isSaving;
  final bool isOnboarding;
  /// Raw Firestore credential map — non-null when reconfiguring an existing
  /// connection. Each form widget uses this to prefill its controllers.
  final Map<String, dynamic>? existingCreds;
  final void Function(BrokerConnectionInput) onSave;
  final VoidCallback onOAuthComplete;

  @override
  Widget build(BuildContext context) {
    return _BrokerGlassCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Account credentials', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Color(0xFF14253C))),
            const SizedBox(height: 5),
            Text('Connect your ${broker.displayName} account.', style: const TextStyle(fontSize: 12, color: Color(0xFF52647B))),
          ])),
          Container(width: 36, height: 36, decoration: BoxDecoration(color: const Color(0xFFE0F3F1), borderRadius: BorderRadius.circular(10)), child: const Icon(Icons.lock_outline_rounded, color: Color(0xFF087F83), size: 19)),
        ]),
        const SizedBox(height: 20),
        switch (broker.authType) {
          BrokerAuthType.totp => broker == BrokerType.upstox
              ? _UpstoxForm(isSaving: isSaving, onSave: onSave, existingCreds: existingCreds)
              : _AngelOneForm(isSaving: isSaving, onSave: onSave, existingCreds: existingCreds),
          BrokerAuthType.tokenOnly => broker == BrokerType.dhan
              ? _DhanForm(isSaving: isSaving, onSave: onSave, existingCreds: existingCreds)
              : broker == BrokerType.groww
              ? _GrowwForm(isSaving: isSaving, onSave: onSave, existingCreds: existingCreds)
              : _MStockForm(isSaving: isSaving, onSave: onSave, existingCreds: existingCreds),
          BrokerAuthType.kotakStyle   => _KotakNeoForm(isSaving: isSaving, onSave: onSave, existingCreds: existingCreds),
          BrokerAuthType.oauth        => _OAuthForm(isSaving: isSaving, onSave: onSave, broker: broker, onComplete: onOAuthComplete, existingCreds: existingCreds),
        },
      ]),
    );
  }
}

// ── _AngelOneForm ─────────────────────────────────────────────────────────────
//
// The actual form fields + submit button, reused in both the inline view
// and the reconfigure bottom sheet.

class _AngelOneForm extends StatefulWidget {
  const _AngelOneForm({this.isSaving = false, required this.onSave, this.existingCreds});
  final bool isSaving;
  final void Function(BrokerConnectionInput) onSave;
  final Map<String, dynamic>? existingCreds;
  @override
  State<_AngelOneForm> createState() => _AngelOneFormState();
}

class _AngelOneFormState extends State<_AngelOneForm> {
  final _formKey = GlobalKey<FormState>();
  final _clientIdCtrl = TextEditingController();
  final _apiKeyCtrl = TextEditingController();
  final _totpCtrl = TextEditingController();
  final _pinCtrl = TextEditingController();

  bool _obscureApiKey = true;
  bool _obscureTotp = true;
  bool _obscurePin = true;

  @override
  void initState() {
    super.initState();
    final d = widget.existingCreds;
    if (d != null) {
      _clientIdCtrl.text = d['client_id'] as String? ?? '';
      _apiKeyCtrl.text   = d['api_key']   as String? ?? '';
      _pinCtrl.text      = d['pin']        as String? ?? '';
      _totpCtrl.text     = d['totp_secret'] as String? ?? '';
    }
  }

  @override
  void dispose() {
    _clientIdCtrl.dispose();
    _apiKeyCtrl.dispose();
    _totpCtrl.dispose();
    _pinCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    if (widget.isSaving || context.read<BrokerCubit>().state is BrokerSaving) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final apiKey = _apiKeyCtrl.text.trim();
    widget.onSave(BrokerConnectionInput(
      broker: BrokerType.angelOne,
      clientId: _clientIdCtrl.text.trim().toUpperCase(),
      apiKey: apiKey.isEmpty ? null : apiKey,
      totpSecret: _totpCtrl.text.trim(),
      pin: _pinCtrl.text.trim(),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final saving = widget.isSaving ||
        context.watch<BrokerCubit>().state is BrokerSaving;

    return Form(
      key: _formKey,
      child: Column(
        children: [
          _FormField(
            controller: _clientIdCtrl,
            label: 'Client ID',
            hint: 'e.g. A123456',
            icon: Icons.person_outline_rounded,
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9]')),
              LengthLimitingTextInputFormatter(10),
            ],
            validator: (v) {
              if (v == null || v.trim().isEmpty) return 'Client ID is required';
              if (v.trim().length < 3) return 'Enter a valid client ID';
              return null;
            },
          ),
          const SizedBox(height: 14),
          _FormField(
            controller: _apiKeyCtrl,
            label: 'API Key (optional)',
            hint: 'Your SmartAPI app key — enables real orders',
            icon: Icons.vpn_key_outlined,
            obscureText: _obscureApiKey,
            suffixIcon: IconButton(
              icon: Icon(
                _obscureApiKey
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                size: 18,
                color: Colors.grey,
              ),
              onPressed: () =>
                  setState(() => _obscureApiKey = !_obscureApiKey),
            ),
            validator: (v) {
              // Optional — but Angel One only executes orders for the client
              // that owns the API key, so real users must supply their own.
              if (v == null || v.trim().isEmpty) return null;
              if (v.trim().length < 4) return 'API key looks too short';
              return null;
            },
          ),
          const SizedBox(height: 14),
          _FormField(
            controller: _pinCtrl,
            label: 'MPIN',
            hint: '4-digit login PIN',
            icon: Icons.pin_outlined,
            obscureText: _obscurePin,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(4),
            ],
            suffixIcon: IconButton(
              icon: Icon(
                _obscurePin
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                size: 18,
                color: Colors.grey,
              ),
              onPressed: () =>
                  setState(() => _obscurePin = !_obscurePin),
            ),
            validator: (v) {
              if (v == null || v.trim().isEmpty) return 'MPIN is required';
              if (v.trim().length != 4) return 'MPIN must be exactly 4 digits';
              return null;
            },
          ),
          const SizedBox(height: 14),
          _FormField(
            controller: _totpCtrl,
            label: 'TOTP Secret',
            hint: 'Enter your TOTP secret',
            icon: Icons.lock_outline_rounded,
            obscureText: _obscureTotp,
            suffixIcon: IconButton(
              icon: Icon(
                _obscureTotp
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                size: 18,
                color: Colors.grey,
              ),
              onPressed: () =>
                  setState(() => _obscureTotp = !_obscureTotp),
            ),
            validator: (v) {
              if (v == null || v.trim().isEmpty) {
                return 'TOTP secret is required';
              }
              // Loose base-32 check (chars A-Z, 2-7, optional = padding)
              final clean = v.trim().replaceAll(' ', '').toUpperCase();
              if (!RegExp(r'^[A-Z2-7=]+$').hasMatch(clean)) {
                return 'Enter a valid base-32 TOTP secret';
              }
              return null;
            },
          ),
          const Padding(padding: EdgeInsets.only(top: 8, bottom: 16), child: Align(alignment: Alignment.centerLeft, child: Text('Use the TOTP secret, not the temporary OTP.', style: TextStyle(fontSize: 11, color: Color(0xFF64748B))))),
          _ConnectButton(saving: saving, onPressed: _submit),
        ],
      ),
    );
  }
}



// ── _DhanForm ─────────────────────────────────────────────────────────────────
class _DhanForm extends StatefulWidget {
  const _DhanForm({this.isSaving = false, required this.onSave, this.existingCreds});
  final bool isSaving;
  final void Function(BrokerConnectionInput) onSave;
  final Map<String, dynamic>? existingCreds;
  @override
  State<_DhanForm> createState() => _DhanFormState();
}
class _DhanFormState extends State<_DhanForm> {
  final _formKey       = GlobalKey<FormState>();
  final _clientIdCtrl  = TextEditingController();
  final _tokenCtrl     = TextEditingController();
  bool _obscureToken = true;
  @override
  void initState() {
    super.initState();
    final d = widget.existingCreds;
    if (d != null) {
      _clientIdCtrl.text = d['client_id']    as String? ?? '';
      _tokenCtrl.text    = d['access_token'] as String? ?? '';
    }
  }
  @override
  void dispose() { _clientIdCtrl.dispose(); _tokenCtrl.dispose(); super.dispose(); }
  void _submit() {
    if (widget.isSaving || context.read<BrokerCubit>().state is BrokerSaving) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    widget.onSave(BrokerConnectionInput(broker: BrokerType.dhan, clientId: _clientIdCtrl.text.trim(), accessToken: _tokenCtrl.text.trim()));
  }
  @override
  Widget build(BuildContext context) {
    final saving = widget.isSaving || context.watch<BrokerCubit>().state is BrokerSaving;
    return Form(key: _formKey, child: Column(children: [
      _FormField(controller: _clientIdCtrl, label: 'Client ID', hint: 'e.g. 1234567', icon: Icons.person_outline_rounded,
          validator: (v) => (v == null || v.trim().isEmpty) ? 'Client ID is required' : null),
      const SizedBox(height: 14),
      _FormField(controller: _tokenCtrl, label: 'Access Token', hint: 'Paste your Dhan access token', icon: Icons.key_rounded,
          highlight: widget.existingCreds != null, // existing token is always stale — Dhan tokens are daily
          obscureText: _obscureToken, suffixIcon: IconButton(icon: Icon(_obscureToken ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18, color: Colors.grey), onPressed: () => setState(() => _obscureToken = !_obscureToken)),
          validator: (v) => (v == null || v.trim().isEmpty) ? 'Access token is required' : null),
      const Padding(padding: EdgeInsets.only(top: 6, bottom: 16),
          child: Align(alignment: Alignment.centerLeft,
              child: Text('Get your access token: Dhan app → Profile → Data APIs → Access Token', style: TextStyle(fontSize: 11, color: Color(0xFF64748B))))),
      _ConnectButton(saving: saving, onPressed: _submit),
    ]));
  }
}

// ── _MStockForm ───────────────────────────────────────────────────────────────
// ── _MStockForm ───────────────────────────────────────────────────────────────
// MStock Type-B auth: client ID + API key + account password + optional TOTP secret.
// The portal only issues one key — there is no separate API secret.
class _MStockForm extends StatefulWidget {
  const _MStockForm({this.isSaving = false, required this.onSave, this.existingCreds});
  final bool isSaving;
  final void Function(BrokerConnectionInput) onSave;
  final Map<String, dynamic>? existingCreds;
  @override
  State<_MStockForm> createState() => _MStockFormState();
}
class _MStockFormState extends State<_MStockForm> {
  final _formKey        = GlobalKey<FormState>();
  final _clientIdCtrl   = TextEditingController();
  final _apiKeyCtrl     = TextEditingController();
  final _passwordCtrl   = TextEditingController();
  final _totpCtrl       = TextEditingController();
  bool _obscureKey      = true;
  bool _obscurePassword = true;
  bool _obscureTotp     = true;
  @override
  void initState() {
    super.initState();
    final d = widget.existingCreds;
    if (d != null) {
      _clientIdCtrl.text = d['client_id']   as String? ?? '';
      _apiKeyCtrl.text   = d['api_key']     as String? ?? '';
      _passwordCtrl.text = d['password']    as String? ?? '';
      _totpCtrl.text     = d['totp_secret'] as String? ?? '';
    }
  }
  @override
  void dispose() {
    _clientIdCtrl.dispose(); _apiKeyCtrl.dispose();
    _passwordCtrl.dispose(); _totpCtrl.dispose();
    super.dispose();
  }
  void _submit() {
    if (widget.isSaving || context.read<BrokerCubit>().state is BrokerSaving) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    widget.onSave(BrokerConnectionInput(
      broker:     BrokerType.mstock,
      clientId:   _clientIdCtrl.text.trim(),
      apiKey:     _apiKeyCtrl.text.trim(),
      password:   _passwordCtrl.text.trim(),
      totpSecret: _totpCtrl.text.trim().isEmpty ? null : _totpCtrl.text.trim(),
    ));
  }
  @override
  Widget build(BuildContext context) {
    final saving = widget.isSaving || context.watch<BrokerCubit>().state is BrokerSaving;
    return Form(key: _formKey, child: Column(children: [
      _FormField(controller: _clientIdCtrl, label: 'Client ID', hint: 'Your MStock client ID (e.g. A123456)', icon: Icons.person_outline_rounded,
          validator: (v) => (v == null || v.trim().isEmpty) ? 'Client ID is required' : null),
      const SizedBox(height: 14),
      _FormField(controller: _apiKeyCtrl, label: 'API Key', hint: 'From MStock developer portal', icon: Icons.vpn_key_outlined,
          obscureText: _obscureKey, suffixIcon: IconButton(icon: Icon(_obscureKey ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18, color: Colors.grey), onPressed: () => setState(() => _obscureKey = !_obscureKey)),
          validator: (v) => (v == null || v.trim().isEmpty) ? 'API key is required' : null),
      const SizedBox(height: 14),
      _FormField(controller: _passwordCtrl, label: 'Account Password', hint: 'Your MStock login password', icon: Icons.lock_outline_rounded,
          obscureText: _obscurePassword, suffixIcon: IconButton(icon: Icon(_obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18, color: Colors.grey), onPressed: () => setState(() => _obscurePassword = !_obscurePassword)),
          validator: (v) => (v == null || v.trim().isEmpty) ? 'Password is required' : null),
      const SizedBox(height: 14),
      _FormField(controller: _totpCtrl, label: 'TOTP Secret', hint: 'Base32 secret from authenticator setup', icon: Icons.security_outlined,
          obscureText: _obscureTotp, suffixIcon: IconButton(icon: Icon(_obscureTotp ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18, color: Colors.grey), onPressed: () => setState(() => _obscureTotp = !_obscureTotp)),
          validator: (v) => (v == null || v.trim().isEmpty) ? 'TOTP secret is required' : null),
      const Padding(padding: EdgeInsets.only(top: 8, bottom: 16),
          child: Align(alignment: Alignment.centerLeft, child: Text('Required for automated trading. Find it in your MStock authenticator setup (base32 string).', style: TextStyle(fontSize: 11, color: Color(0xFF64748B))))),
      _ConnectButton(saving: saving, onPressed: _submit),
    ]));
  }
}

// ── _KotakNeoForm ─────────────────────────────────────────────────────────────
// New Kotak Neo API (2025): access token from NEO app + UCC + mobile +
// 6-digit MPIN + TOTP secret. Consumer key/secret are no longer used.
class _KotakNeoForm extends StatefulWidget {
  const _KotakNeoForm({this.isSaving = false, required this.onSave, this.existingCreds});
  final bool isSaving;
  final void Function(BrokerConnectionInput) onSave;
  final Map<String, dynamic>? existingCreds;
  @override
  State<_KotakNeoForm> createState() => _KotakNeoFormState();
}
class _KotakNeoFormState extends State<_KotakNeoForm> {
  final _formKey        = GlobalKey<FormState>();
  final _accessTokenCtrl = TextEditingController();
  final _clientIdCtrl   = TextEditingController(); // UCC / client code
  final _mobileCtrl     = TextEditingController();
  final _mpinCtrl       = TextEditingController();
  final _totpCtrl       = TextEditingController();
  bool _obscureToken = true;
  bool _obscureMpin  = true;
  bool _obscureTotp  = true;
  @override
  void initState() {
    super.initState();
    final d = widget.existingCreds;
    if (d != null) {
      _accessTokenCtrl.text = d['access_token'] as String? ?? '';
      _clientIdCtrl.text    = d['client_id']    as String? ?? '';
      _mobileCtrl.text      = d['mobile']       as String? ?? '';
      _mpinCtrl.text        = d['pin']          as String? ?? '';
      _totpCtrl.text        = d['totp_secret']  as String? ?? '';
    }
  }
  @override
  void dispose() {
    _accessTokenCtrl.dispose();
    _clientIdCtrl.dispose();
    _mobileCtrl.dispose();
    _mpinCtrl.dispose();
    _totpCtrl.dispose();
    super.dispose();
  }
  void _submit() {
    if (widget.isSaving || context.read<BrokerCubit>().state is BrokerSaving) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    widget.onSave(BrokerConnectionInput(
      broker:      BrokerType.kotakNeo,
      clientId:    _clientIdCtrl.text.trim().toUpperCase(),
      accessToken: _accessTokenCtrl.text.trim(),
      mobile:      _mobileCtrl.text.trim(),
      pin:         _mpinCtrl.text.trim(),
      totpSecret:  _totpCtrl.text.trim(),
    ));
  }
  @override
  Widget build(BuildContext context) {
    final saving = widget.isSaving || context.watch<BrokerCubit>().state is BrokerSaving;
    return Form(key: _formKey, child: Column(children: [
      _FormField(
        controller: _accessTokenCtrl,
        label: 'Access Token',
        hint: 'From NEO app → More → Trade API',
        icon: Icons.vpn_key_outlined,
        obscureText: _obscureToken,
        suffixIcon: IconButton(
          icon: Icon(_obscureToken ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18, color: Colors.grey),
          onPressed: () => setState(() => _obscureToken = !_obscureToken),
        ),
        validator: (v) => (v == null || v.trim().isEmpty) ? 'Access token is required' : null,
      ),
      const SizedBox(height: 14),
      _FormField(
        controller: _clientIdCtrl,
        label: 'Client Code (UCC)',
        hint: 'e.g. AB1234',
        icon: Icons.person_outline_rounded,
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9]')),
          LengthLimitingTextInputFormatter(10),
        ],
        validator: (v) {
          if (v == null || v.trim().isEmpty) return 'Client code is required';
          if (v.trim().length < 3) return 'Enter a valid client code';
          return null;
        },
      ),
      const SizedBox(height: 14),
      _FormField(
        controller: _mobileCtrl,
        label: 'Mobile Number',
        hint: '+91XXXXXXXXXX (with country code)',
        icon: Icons.phone_android_rounded,
        keyboardType: TextInputType.phone,
        validator: (v) {
          if (v == null || v.trim().isEmpty) return 'Mobile number is required';
          final digits = v.trim().replaceAll(RegExp(r'[^0-9]'), '');
          if (digits.length < 10) return 'Enter a valid mobile number';
          return null;
        },
      ),
      const SizedBox(height: 14),
      _FormField(
        controller: _mpinCtrl,
        label: 'MPIN',
        hint: '6-digit Kotak Neo MPIN',
        icon: Icons.pin_outlined,
        keyboardType: TextInputType.number,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(6),
        ],
        obscureText: _obscureMpin,
        suffixIcon: IconButton(
          icon: Icon(_obscureMpin ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18, color: Colors.grey),
          onPressed: () => setState(() => _obscureMpin = !_obscureMpin),
        ),
        validator: (v) {
          if (v == null || v.trim().isEmpty) return 'MPIN is required';
          if (v.trim().length != 6) return 'MPIN must be exactly 6 digits';
          return null;
        },
      ),
      const SizedBox(height: 14),
      _FormField(
        controller: _totpCtrl,
        label: 'TOTP Secret',
        hint: 'Base-32 secret decoded from TOTP QR code',
        icon: Icons.security_rounded,
        obscureText: _obscureTotp,
        suffixIcon: IconButton(
          icon: Icon(_obscureTotp ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18, color: Colors.grey),
          onPressed: () => setState(() => _obscureTotp = !_obscureTotp),
        ),
        validator: (v) {
          if (v == null || v.trim().isEmpty) return 'TOTP secret is required';
          final clean = v.trim().replaceAll(' ', '').toUpperCase();
          if (!RegExp(r'^[A-Z2-7=]+$').hasMatch(clean)) return 'Enter a valid base-32 TOTP secret';
          return null;
        },
      ),
      const Padding(
        padding: EdgeInsets.only(top: 8, bottom: 16),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(
            'Access token: NEO app → More → Trade API → Your Applications → copy token.\n'
            'TOTP secret: scan the TOTP registration QR code with any QR decoder app → '
            'copy the value after "secret=" in the decoded URL.',
            style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
          ),
        ),
      ),
      _ConnectButton(saving: saving, onPressed: _submit),
    ]));
  }
}

// ── _ShoonyaForm ──────────────────────────────────────────────────────────────
// ── _ShoonyaForm ──────────────────────────────────────────────────────────────
// Shoonya new OAuth API: app_key + secret_code saved first, then OAuth WebView login.
class _ShoonyaForm extends StatefulWidget {
  const _ShoonyaForm({this.isSaving = false, required this.onSave, this.existingCreds});
  final bool isSaving;
  final void Function(BrokerConnectionInput) onSave;
  final Map<String, dynamic>? existingCreds;
  @override
  State<_ShoonyaForm> createState() => _ShoonyaFormState();
}
class _ShoonyaFormState extends State<_ShoonyaForm> {
  final _formKey       = GlobalKey<FormState>();
  final _appKeyCtrl    = TextEditingController();
  final _secretCtrl    = TextEditingController();
  bool _obscureSecret  = true;
  @override
  void initState() {
    super.initState();
    final d = widget.existingCreds;
    if (d != null) {
      _appKeyCtrl.text   = d['app_key']     as String? ?? '';
      _secretCtrl.text   = d['secret_code'] as String? ?? '';
    }
  }
  @override
  void dispose() { _appKeyCtrl.dispose(); _secretCtrl.dispose(); super.dispose(); }
  void _submit() {
    if (widget.isSaving || context.read<BrokerCubit>().state is BrokerSaving) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    widget.onSave(BrokerConnectionInput(
      broker:    BrokerType.shoonya,
      apiKey:    _appKeyCtrl.text.trim(),    // app_key
      apiSecret: _secretCtrl.text.trim(),    // secret_code
    ));
  }
  @override
  Widget build(BuildContext context) {
    final saving = widget.isSaving || context.watch<BrokerCubit>().state is BrokerSaving;
    return Form(key: _formKey, child: Column(children: [
      _FormField(controller: _appKeyCtrl, label: 'App Key', hint: 'From Shoonya developer portal', icon: Icons.vpn_key_outlined,
          validator: (v) => (v == null || v.trim().isEmpty) ? 'App Key is required' : null),
      const SizedBox(height: 14),
      _FormField(controller: _secretCtrl, label: 'Secret Code', hint: 'From Shoonya developer portal', icon: Icons.shield_outlined,
          obscureText: _obscureSecret, suffixIcon: IconButton(icon: Icon(_obscureSecret ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18, color: Colors.grey), onPressed: () => setState(() => _obscureSecret = !_obscureSecret)),
          validator: (v) => (v == null || v.trim().isEmpty) ? 'Secret code is required' : null),
      const Padding(padding: EdgeInsets.only(top: 8, bottom: 16),
          child: Align(alignment: Alignment.centerLeft, child: Text('After saving these, you will be redirected to Shoonya\'s login page to complete the OAuth connection.', style: TextStyle(fontSize: 11, color: Color(0xFF64748B))))),
      _ConnectButton(saving: saving, onPressed: _submit),
    ]));
  }
}

// ── _GrowwForm ────────────────────────────────────────────────────────────────
class _GrowwForm extends StatefulWidget {
  const _GrowwForm({this.isSaving = false, required this.onSave, this.existingCreds});
  final bool isSaving;
  final void Function(BrokerConnectionInput) onSave;
  final Map<String, dynamic>? existingCreds;
  @override
  State<_GrowwForm> createState() => _GrowwFormState();
}
class _GrowwFormState extends State<_GrowwForm> {
  final _formKey      = GlobalKey<FormState>();
  final _apiKeyCtrl   = TextEditingController();
  final _secretCtrl   = TextEditingController();
  bool _obscureSecret = true;
  @override
  void initState() {
    super.initState();
    final d = widget.existingCreds;
    if (d != null) {
      _apiKeyCtrl.text  = d['api_key']    as String? ?? '';
      _secretCtrl.text  = d['api_secret'] as String? ?? '';
    }
  }
  @override
  void dispose() { _apiKeyCtrl.dispose(); _secretCtrl.dispose(); super.dispose(); }
  void _submit() {
    if (widget.isSaving || context.read<BrokerCubit>().state is BrokerSaving) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    widget.onSave(BrokerConnectionInput(broker: BrokerType.groww, apiKey: _apiKeyCtrl.text.trim(), apiSecret: _secretCtrl.text.trim()));
  }
  @override
  Widget build(BuildContext context) {
    final saving = widget.isSaving || context.watch<BrokerCubit>().state is BrokerSaving;
    return Form(key: _formKey, child: Column(children: [
      _FormField(controller: _apiKeyCtrl, label: 'API Key', hint: 'Your Groww API key', icon: Icons.vpn_key_outlined,
          validator: (v) => (v == null || v.trim().isEmpty) ? 'API key is required' : null),
      const SizedBox(height: 14),
      _FormField(controller: _secretCtrl, label: 'API Secret', hint: 'Your Groww API secret', icon: Icons.lock_outline_rounded,
          obscureText: _obscureSecret, suffixIcon: IconButton(icon: Icon(_obscureSecret ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18, color: Colors.grey), onPressed: () => setState(() => _obscureSecret = !_obscureSecret)),
          validator: (v) => (v == null || v.trim().isEmpty) ? 'API secret is required' : null),
      const Padding(padding: EdgeInsets.only(top: 6, bottom: 16),
          child: Align(alignment: Alignment.centerLeft,
              child: Text('Get your API key and secret: groww.in/trade-api → Generate API Keys', style: TextStyle(fontSize: 11, color: Color(0xFF64748B))))),
      _ConnectButton(saving: saving, onPressed: _submit),
    ]));
  }
}

// ── _OAuthForm ────────────────────────────────────────────────────────────────
// Used for Zerodha and Fyers. Two steps:
//   Step 1 — user saves their API key/secret (no network call)
//   Step 2 — user taps "Login via Browser" → WebView opens OAuth URL
//             → WebView detects success redirect → updates Firestore
class _OAuthForm extends StatefulWidget {
  const _OAuthForm({this.isSaving = false, required this.onSave, required this.broker, required this.onComplete, this.existingCreds});
  final bool isSaving;
  final void Function(BrokerConnectionInput) onSave;
  final BrokerType broker;
  final VoidCallback onComplete;
  final Map<String, dynamic>? existingCreds;
  @override
  State<_OAuthForm> createState() => _OAuthFormState();
}
class _OAuthFormState extends State<_OAuthForm> {
  final _formKey    = GlobalKey<FormState>();
  final _keyCtrl    = TextEditingController();
  final _secretCtrl = TextEditingController();
  bool _obscureSecret = true;
  bool _oauthLoading  = false;
  String? _oauthError;

  @override
  void initState() {
    super.initState();
    final d = widget.existingCreds;
    if (d != null) {
      _keyCtrl.text    = (d['api_key'] ?? d['app_id'] ?? d['app_code'] ?? d['app_key'] ?? '') as String;
      _secretCtrl.text = (d['api_secret'] ?? d['app_secret'] ?? d['secret_code'] ?? '') as String;
    }
  }

  @override
  void dispose() { _keyCtrl.dispose(); _secretCtrl.dispose(); super.dispose(); }

  String get _keyLabel => switch (widget.broker) {
    BrokerType.zerodha   => 'API Key',
    BrokerType.aliceBlue => 'App Code',
    BrokerType.shoonya   => 'App Key',
    _                    => 'App ID',
  };
  String get _keyHint => switch (widget.broker) {
    BrokerType.zerodha   => 'Your Kite Connect API key',
    BrokerType.aliceBlue => 'App Code from Alice Blue developer portal',
    BrokerType.shoonya   => 'App Key from Shoonya developer portal',
    _                    => 'Your Fyers app ID (e.g. CE37BC5HHU-200)',
  };
  String get _secretLabel => switch (widget.broker) {
    BrokerType.shoonya => 'Secret Code',
    _                  => 'API Secret',
  };
  String get _buttonLabel => _oauthLoading
      ? 'Opening ${widget.broker.displayName}…'
      : 'Connect to ${widget.broker.displayName}';

  // Single action: save credentials → auto-open OAuth WebView
  Future<void> _connectNow(BuildContext ctx) async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_oauthLoading || widget.isSaving ||
        ctx.read<BrokerCubit>().state is BrokerSaving) return;

    setState(() { _oauthLoading = true; _oauthError = null; });

    try {
      // 1 ── Save credentials to Firestore
      widget.onSave(BrokerConnectionInput(
        broker:    widget.broker,
        clientId:  widget.broker == BrokerType.fyers ? _keyCtrl.text.trim() : '',
        apiKey:    widget.broker != BrokerType.fyers ? _keyCtrl.text.trim() : null,
        apiSecret: _secretCtrl.text.trim(),
      ));

      // Wait for the BrokerCubit save to complete (BrokerSaveSuccess or BrokerSaveFailed).
      // We wait on the stream rather than a fixed delay so it's instant.
      final cubit = ctx.read<BrokerCubit>();
      await _waitForSave(cubit);
      if (!mounted) return;
      if (cubit.state is BrokerSaveFailed) {
        final msg = (cubit.state as BrokerSaveFailed).message;
        setState(() { _oauthError = msg; _oauthLoading = false; });
        return;
      }

      // 2 ── Fetch login URL from price server
      final currentUser = FirebaseAuth.instance.currentUser;
      if (currentUser == null) throw Exception('Not authenticated');
      final uid = currentUser.uid;

      const serverUrl = String.fromEnvironment('PRICE_SERVER_URL', defaultValue: 'http://31.172.87.141:3002');
      final brokerSlug = switch (widget.broker) {
        BrokerType.zerodha   => 'zerodha',
        BrokerType.aliceBlue => 'alice_blue',
        BrokerType.shoonya   => 'shoonya',
        _                    => 'fyers',
      };

      final loginRes = await http.get(Uri.parse('$serverUrl/oauth/login/$brokerSlug?uid=$uid'));
      if (loginRes.statusCode != 200) throw Exception('Could not get login URL from server');
      final loginBody = jsonDecode(loginRes.body) as Map<String, dynamic>;
      final loginUrl  = loginBody['loginUrl'] as String?;
      if (loginUrl == null || loginUrl.isEmpty) throw Exception('Empty login URL returned');

      if (!mounted) return;

      // 3 ── Open WebView — pops with true on success, error String on failure
      const callbackBase = 'http://localhost/oauth/callback';
      final result = await Navigator.of(ctx).push<Object>(
        MaterialPageRoute(
          builder: (_) => _OAuthWebView(
            loginUrl:    loginUrl,
            callbackUrl: '$callbackBase/$brokerSlug',
            exchangeUrl: '$serverUrl/oauth/exchange/$brokerSlug',
            errorUrl:    '$serverUrl/oauth/error',
            brokerName:  widget.broker.displayName,
            uid:         uid,
          ),
        ),
      );

      if (!mounted) return;
      if (result == true) {
        widget.onComplete();
        ctx.read<BrokerCubit>().load();
      } else {
        final errMsg = result is String ? result : 'Login cancelled — tap Connect to try again.';
        setState(() => _oauthError = errMsg);
      }
    } catch (e) {
      if (mounted) setState(() => _oauthError = e.toString());
    } finally {
      if (mounted) setState(() => _oauthLoading = false);
    }
  }

  /// Waits until the cubit leaves BrokerSaving state (max 30 s).
  Future<void> _waitForSave(BrokerCubit cubit) async {
    if (cubit.state is! BrokerSaving) return;
    final deadline = DateTime.now().add(const Duration(seconds: 30));
    while (cubit.state is BrokerSaving && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 80));
    }
  }

  @override
  Widget build(BuildContext context) {
    final saving = widget.isSaving || context.watch<BrokerCubit>().state is BrokerSaving;
    final busy   = saving || _oauthLoading;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      // Pre-flight banner — explains the one-time portal setup
      _PreflightBanner(broker: widget.broker),

      // Credential fields
      Form(key: _formKey, child: Column(children: [
        _FormField(
          controller: _keyCtrl,
          label: _keyLabel,
          hint: _keyHint,
          icon: Icons.vpn_key_outlined,
          validator: (v) => (v == null || v.trim().isEmpty) ? '$_keyLabel is required' : null,
        ),
        const SizedBox(height: 14),
        _FormField(
          controller: _secretCtrl,
          label: _secretLabel,
          hint: 'Keep this private',
          icon: Icons.lock_outline_rounded,
          obscureText: _obscureSecret,
          suffixIcon: IconButton(
            icon: Icon(_obscureSecret ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18, color: Colors.grey),
            onPressed: () => setState(() => _obscureSecret = !_obscureSecret),
          ),
          validator: (v) => (v == null || v.trim().isEmpty) ? '$_secretLabel is required' : null,
        ),
        const SizedBox(height: 6),
        // Privacy note
        const Align(
          alignment: Alignment.centerLeft,
          child: Text(
            "You'll log in securely on the broker's page. We never see your password.",
            style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
          ),
        ),
        const SizedBox(height: 14),
      ])),

      // Error banner
      if (_oauthError != null) ...[
        Container(
          padding: const EdgeInsets.all(10),
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF0F0),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFFFCCCC)),
          ),
          child: Row(children: [
            const Icon(Icons.error_outline_rounded, size: 15, color: Color(0xFFE05252)),
            const SizedBox(width: 7),
            Expanded(child: Text(_oauthError!, style: const TextStyle(fontSize: 12, color: Color(0xFFE05252)))),
            GestureDetector(
              onTap: () => setState(() => _oauthError = null),
              child: const Icon(Icons.close_rounded, size: 14, color: Color(0xFFE05252)),
            ),
          ]),
        ),
      ],

      // Single connect button
      _ConnectButton(
        saving: busy,
        label: _buttonLabel,
        onPressed: busy ? null : () => _connectNow(context),
      ),
    ]);
  }
}


// ── _OAuthWebView ─────────────────────────────────────────────────────────────
// Opens the broker OAuth login URL in a WebView.
//
// After the user logs in, the broker redirects the WebView to the callback URL
// (e.g. http://server/oauth/callback/zerodha?request_token=...).  The mobile
// device cannot reach that server URL as a browser target, so we intercept the
// navigation in onNavigationRequest, extract the token from the URL, POST it to
// the server's /oauth/exchange endpoint (phone → server, not browser redirect),
// and pop with the result.  The server never needs to be a reachable browser
// redirect target from the mobile network.
class _OAuthWebView extends StatefulWidget {
  const _OAuthWebView({
    required this.loginUrl,
    required this.callbackUrl,   // base URL to intercept, e.g. http://server/oauth/callback/zerodha
    required this.exchangeUrl,   // POST endpoint, e.g. http://server/oauth/exchange/zerodha
    required this.errorUrl,
    required this.brokerName,
    required this.uid,
  });
  final String loginUrl;
  final String callbackUrl;
  final String exchangeUrl;
  final String errorUrl;
  final String brokerName;
  final String uid;
  @override
  State<_OAuthWebView> createState() => _OAuthWebViewState();
}

class _OAuthWebViewState extends State<_OAuthWebView> {
  late final WebViewController _controller;
  bool _loading    = true;
  bool _exchanging = false; // true while POSTing token to server
  String? _lastUrl; // last URL seen in the WebView — shown in debug snackbar

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(
        onPageStarted: (url) {
          if (!mounted) return;
          _lastUrl = url;
          debugPrint('[FyersWebView] onPageStarted: $url');
          // Intercept the callback redirect here — onPageStarted fires
          // reliably for every URL including server-side 302 redirects,
          // unlike onNavigationRequest which can miss them on Android.
          if (url.startsWith(widget.callbackUrl)) {
            // Stop the page load immediately, then handle in Flutter.
            _controller.loadRequest(Uri.parse('about:blank'));
            _handleCallbackUrl(url);
            return;
          }
          if (url.startsWith(widget.errorUrl)) {
            _controller.loadRequest(Uri.parse('about:blank'));
            if (mounted) Navigator.of(context).pop(false);
            return;
          }
          setState(() => _loading = true);
        },
        onPageFinished: (url) {
          if (!mounted) return;
          debugPrint('[FyersWebView] onPageFinished: $url');
          setState(() => _loading = false);
        },
        onWebResourceError: (error) {
          debugPrint('[FyersWebView] onWebResourceError: ${error.errorCode} ${error.description} url=${error.url}');
        },
        onNavigationRequest: (request) {
          final url = request.url;
          debugPrint('[FyersWebView] onNavigationRequest: $url');
          // Belt-and-suspenders: also intercept here for cases where the
          // redirect is a client-side navigation that fires this callback.
          if (url.startsWith(widget.callbackUrl)) {
            _handleCallbackUrl(url);
            return NavigationDecision.prevent;
          }
          if (url.startsWith(widget.errorUrl)) {
            if (mounted) Navigator.of(context).pop(false);
            return NavigationDecision.prevent;
          }
          return NavigationDecision.navigate;
        },
      ))
      ..loadRequest(Uri.parse(widget.loginUrl));
  }

  Future<void> _handleCallbackUrl(String url) async {
    if (!mounted || _exchanging) return;
    _exchanging = true;
    if (mounted) setState(() => _loading = false);
    debugPrint('[OAuthWebView] callback URL: $url');

    try {
      final uri    = Uri.parse(url);
      final token  = await FirebaseAuth.instance.currentUser?.getIdToken(true) ?? '';

      // Extract broker-specific token params from the intercepted URL.
      // Zerodha:    request_token
      // Fyers:      auth_code  (s=ok on success, s=error on failure)
      // Alice Blue: authCode + userId (both required for checksum exchange)
      // Shoonya:    code (+ state = uid)
      final requestToken    = uri.queryParameters['request_token'];
      final authCode        = uri.queryParameters['auth_code']
                           ?? uri.queryParameters['authCode']
                           ?? uri.queryParameters['code'];   // Shoonya uses 'code'
      final aliceUserId     = uri.queryParameters['userId'];
      final action          = uri.queryParameters['action'];
      final status          = uri.queryParameters['s'];

      // Zerodha signals login failure via action=login_failed.
      // Fyers signals failure via s=error (with no auth_code present).
      if (action == 'login_failed' || status == 'error') {
        if (mounted) Navigator.of(context).pop(false);
        return;
      }

      if (requestToken == null && authCode == null) {
        debugPrint('[OAuthWebView] No token in callback — params: ${uri.queryParameters}');
        if (mounted) Navigator.of(context).pop('No auth code in callback URL: $url');
        return;
      }

      final body = <String, String>{'uid': widget.uid};
      if (requestToken  != null) body['request_token'] = requestToken;
      if (authCode      != null) body['auth_code']     = authCode;
      if (aliceUserId   != null) body['user_id']       = aliceUserId;

      final res = await http.post(
        Uri.parse(widget.exchangeUrl),
        headers: {
          'Content-Type':  'application/json',
          'Accept':        'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode(body),
      ).timeout(const Duration(seconds: 20));

      if (!mounted) return;

      final resBody = jsonDecode(res.body) as Map<String, dynamic>;
      final success = resBody['success'] as bool? ?? false;
      if (success) {
        Navigator.of(context).pop(true);
      } else {
        final error = resBody['error'] as String? ?? 'Unknown server error';
        debugPrint('[FyersWebView] Exchange failed: $error');
        Navigator.of(context).pop(error); // pop with error string so caller can display it
      }
    } catch (e) {
      debugPrint('[FyersWebView] Exchange exception: $e');
      if (mounted) Navigator.of(context).pop(e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Connect ${widget.brokerName}',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.of(context).pop(false),
        ),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF14253C),
        elevation: 0,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(color: const Color(0xFFD5E0ED), height: 1),
        ),
      ),
      body: Stack(children: [
        WebViewWidget(controller: _controller),
        if (_loading || _exchanging)
          Container(
            color: Colors.white.withValues(alpha: _exchanging ? 0.9 : 0.0),
            child: Center(child: _exchanging
                ? Column(mainAxisSize: MainAxisSize.min, children: [
                    Shimmer.fromColors(
                      baseColor: const Color(0xFFB9DCD9),
                      highlightColor: const Color(0xFFF1FBFA),
                      child: Container(width: 42, height: 42,
                          decoration: BoxDecoration(color: Colors.white,
                              borderRadius: BorderRadius.circular(12))),
                    ),
                    const SizedBox(height: 14),
                    const Text('Completing login…',
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700,
                            color: Color(0xFF14253C))),
                    const SizedBox(height: 6),
                    const Text('Exchanging token with server',
                        style: TextStyle(fontSize: 12, color: Color(0xFF52647B))),
                  ])
                : Shimmer.fromColors(
                    baseColor: const Color(0xFFB9DCD9),
                    highlightColor: const Color(0xFFF1FBFA),
                    child: Container(width: 144, height: 12,
                        decoration: BoxDecoration(color: Colors.white,
                            borderRadius: BorderRadius.circular(6))),
                  )),
          ),
      ]),
    );
  }
}

// ── _ConnectButton ────────────────────────────────────────────────────────────
// Shared gradient submit button used by both broker forms.

// ── _CredentialsLoadingPlaceholder ───────────────────────────────────────────
// Shown for ~100–200 ms while fetchRawCredentials completes before the form
// is built. Prevents initState from firing with null credentials.
class _CredentialsLoadingPlaceholder extends StatelessWidget {
  const _CredentialsLoadingPlaceholder();
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(24),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(20),
      color: Colors.white.withAlpha(200),
    ),
    child: const Column(
      children: [
        SizedBox(height: 8),
        CircularProgressIndicator(
          strokeWidth: 2,
          color: Color(0xFF087F83),
        ),
        SizedBox(height: 16),
        Text(
          'Loading saved credentials…',
          style: TextStyle(fontSize: 13, color: Color(0xFF52647B)),
        ),
        SizedBox(height: 8),
      ],
    ),
  );
}

class _ConnectButton extends StatelessWidget {
  const _ConnectButton({required this.saving, required this.onPressed, this.label});
  final bool saving;
  final VoidCallback? onPressed;
  final String? label;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: saving
            ? [const Color(0xFF52647B), const Color(0xFF52647B)]
            : [const Color(0xFF087F83), const Color(0xFF245F9D)]),
        borderRadius: BorderRadius.circular(10),
        boxShadow: [BoxShadow(color: const Color(0xFF087F83).withOpacity(.16), blurRadius: 12, offset: const Offset(0, 5))],
      ),
      child: ElevatedButton(
        onPressed: saving ? null : onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.transparent,
          disabledBackgroundColor: Colors.transparent,
          foregroundColor: Colors.white,
          disabledForegroundColor: Colors.white,
          shadowColor: Colors.transparent,
          elevation: 0,
          minimumSize: const Size.fromHeight(48),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
        child: saving
            ? Shimmer.fromColors(
                baseColor: const Color(0xFFBBDCD8),
                highlightColor: Colors.white,
                child: Text(label ?? 'Connecting…'))
            : Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Text(label ?? 'Connect & Verify', style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(width: 12),
                const Icon(Icons.arrow_forward_rounded, size: 17),
              ]),
      ),
    );
  }
}

// ── _UpstoxForm ───────────────────────────────────────────────────────────────
//
// Credential form for Upstox. Fields: API Key, PIN (6-digit), TOTP Secret.
// client_id is not entered — the price server derives user_id on verify.

class _UpstoxForm extends StatefulWidget {
  const _UpstoxForm({this.isSaving = false, required this.onSave, this.existingCreds});
  final bool isSaving;
  final void Function(BrokerConnectionInput) onSave;
  final Map<String, dynamic>? existingCreds;

  @override
  State<_UpstoxForm> createState() => _UpstoxFormState();
}

class _UpstoxFormState extends State<_UpstoxForm> {
  final _formKey     = GlobalKey<FormState>();
  final _apiKeyCtrl  = TextEditingController();
  final _pinCtrl     = TextEditingController();
  final _totpCtrl    = TextEditingController();

  bool _obscureApiKey = true;
  bool _obscurePin    = true;
  bool _obscureTotp   = true;

  @override
  void initState() {
    super.initState();
    final d = widget.existingCreds;
    if (d != null) {
      _apiKeyCtrl.text = d['api_key']     as String? ?? '';
      _pinCtrl.text    = d['pin']         as String? ?? '';
      _totpCtrl.text   = d['totp_secret'] as String? ?? '';
    }
  }

  @override
  void dispose() {
    _apiKeyCtrl.dispose();
    _pinCtrl.dispose();
    _totpCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    if (widget.isSaving || context.read<BrokerCubit>().state is BrokerSaving) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    widget.onSave(BrokerConnectionInput(
      broker:     BrokerType.upstox,
      clientId:   '',
      apiKey:     _apiKeyCtrl.text.trim(),
      pin:        _pinCtrl.text.trim(),
      totpSecret: _totpCtrl.text.trim(),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final saving = widget.isSaving ||
        context.watch<BrokerCubit>().state is BrokerSaving;

    return Form(
      key: _formKey,
      child: Column(
        children: [
          _FormField(
            controller: _apiKeyCtrl,
            label: 'API Key',
            hint: 'Your Upstox app API key',
            icon: Icons.vpn_key_outlined,
            obscureText: _obscureApiKey,
            suffixIcon: IconButton(
              icon: Icon(_obscureApiKey ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18, color: Colors.grey),
              onPressed: () => setState(() => _obscureApiKey = !_obscureApiKey),
            ),
            validator: (v) {
              if (v == null || v.trim().isEmpty) return 'API key is required';
              if (v.trim().length < 8) return 'API key looks too short';
              return null;
            },
          ),
          const SizedBox(height: 14),
          _FormField(
            controller: _pinCtrl,
            label: 'PIN',
            hint: '6-digit Upstox PIN',
            icon: Icons.pin_outlined,
            obscureText: _obscurePin,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(6),
            ],
            suffixIcon: IconButton(
              icon: Icon(_obscurePin ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18, color: Colors.grey),
              onPressed: () => setState(() => _obscurePin = !_obscurePin),
            ),
            validator: (v) {
              if (v == null || v.trim().isEmpty) return 'PIN is required';
              if (v.trim().length != 6) return 'PIN must be exactly 6 digits';
              return null;
            },
          ),
          const SizedBox(height: 14),
          _FormField(
            controller: _totpCtrl,
            label: 'TOTP Secret',
            hint: 'Base-32 secret from Upstox security settings',
            icon: Icons.lock_outline_rounded,
            obscureText: _obscureTotp,
            suffixIcon: IconButton(
              icon: Icon(_obscureTotp ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18, color: Colors.grey),
              onPressed: () => setState(() => _obscureTotp = !_obscureTotp),
            ),
            validator: (v) {
              if (v == null || v.trim().isEmpty) return 'TOTP secret is required';
              final clean = v.trim().replaceAll(' ', '').toUpperCase();
              if (!RegExp(r'^[A-Z2-7=]+$').hasMatch(clean)) return 'Enter a valid base-32 TOTP secret';
              return null;
            },
          ),
          const Padding(
            padding: EdgeInsets.only(top: 8, bottom: 16),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Use the TOTP secret from Upstox → My Account → Security → 2FA, not a live OTP.',
                style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
              ),
            ),
          ),
          _ConnectButton(saving: saving, onPressed: _submit),
        ],
      ),
    );
  }
}

// ── Onboarding ──────────────────────────────────────────────────────────────
//
// Reconfigure bottom sheet — wraps the correct form for [broker].

class _OnboardingStepBanner extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Row(children: List.generate(3, (i) => Expanded(child: Container(
        height: 4, margin: EdgeInsets.only(right: i == 2 ? 0 : 5),
        decoration: BoxDecoration(color: const Color(0xFF087F83), borderRadius: BorderRadius.circular(3)),
      )))),
      const SizedBox(height: 7),
      const Row(children: [
        Text('FINAL STEP', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFF52647B), letterSpacing: 1)),
        Spacer(), Text('03 / 03', style: TextStyle(fontSize: 10, color: Color(0xFF087F83), fontWeight: FontWeight.w700)),
      ]),
    ]);
  }
}

// ── _SkipNudge ────────────────────────────────────────────────────────────────
// Soft skip option at the bottom of onboarding broker screen

class _SkipNudge extends StatelessWidget {
  const _SkipNudge({required this.onSkip});
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: TextButton(
        onPressed: onSkip,
        child: RichText(
          text: const TextSpan(
            style: TextStyle(fontSize: 13, color: Color(0xFF52647B)),
            children: [
              TextSpan(text: "I'll connect my broker later  "),
              TextSpan(
                text: 'Skip →',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF087F83),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── _HelpCard ─────────────────────────────────────────────────────────────────

class _HelpCard extends StatefulWidget {
  const _HelpCard({required this.broker, required ValueKey<BrokerType> key});
  final BrokerType broker;

  @override
  State<_HelpCard> createState() => _HelpCardState();
}

class _HelpCardState extends State<_HelpCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        color: const Color(0xEFFFFFFF),
        border: Border.all(color: const Color(0xFFD5E0ED)),
      ),
      child: Column(
        children: [
          // ── Header (always visible) ──────────────────────────────────────
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            borderRadius: BorderRadius.circular(18),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  const Icon(Icons.help_outline_rounded,
                      color: Color(0xFF087F83), size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Need help connecting ${widget.broker.displayName}?',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF52647B),
                      ),
                    ),
                  ),
                  Icon(
                    _expanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    color: const Color(0xFF087F83),
                    size: 20,
                  ),
                ],
              ),
            ),
          ),

          // ── Expandable step-by-step guide ────────────────────────────────
          if (_expanded) ...[
            const Divider(height: 1, indent: 16, endIndent: 16),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: switch (widget.broker) {
                BrokerType.upstox    => _buildUpstoxSteps(),
                BrokerType.dhan      => _buildDhanSteps(),
                BrokerType.aliceBlue => _buildAliceBlueSteps(),
                BrokerType.kotakNeo  => _buildKotakNeoSteps(),
                BrokerType.mstock    => _buildMStockSteps(),
                BrokerType.shoonya   => _buildShoonyaSteps(),
                BrokerType.zerodha   => _buildZerodhaSteps(),
                BrokerType.fyers     => _buildFyersSteps(),
                BrokerType.groww     => _buildGrowwSteps(),
                _                    => _buildAngelOneSteps(),
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAngelOneSteps() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Use your Angel One account credentials to connect.',
          style: TextStyle(fontSize: 12, color: Color(0xFF14253C), fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 14),
        _step('1', 'Find your Client ID',
            'Open the Angel One app → tap your profile photo (top left) → your Client ID is shown below your name (e.g. A123456).'),
        _step('2', 'Find your MPIN',
            'This is the same 4-digit PIN you use to log into the Angel One app every day.'),
        _step('3', 'Get your TOTP Secret (one-time setup)',
            'Refer to the official Angel One security settings and TOTP setup guide. Keep your secret private.',
            highlight: true),
        _step('4', 'Add your SmartAPI API Key (for real auto-trading)',
            'Go to smartapi.angelone.in → log in → Create App → copy the API Key.\n\nThen Edit App → Primary Static IP → enter 31.172.87.141 (our trading server) and save.',
            highlight: true),
        _securityNote(),
      ],
    );
  }

  Widget _buildUpstoxSteps() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Use your Upstox account to create an API app and connect.',
          style: TextStyle(fontSize: 12, color: Color(0xFF14253C), fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 14),
        _step('1', 'Create an Upstox API app',
            'Log in at upstox.com → My Account → API & Developer → Create App.\nSet Redirect URL to https://localhost (not used for TOTP login).'),
        _step('2', 'Copy your API Key',
            'After saving the app, copy the API Key shown on the app details page.'),
        _step('3', 'Get your TOTP Secret (one-time setup)',
            'Upstox app → My Account → Security → 2-Factor Authentication → Enable TOTP.\nSave the base-32 secret key shown — this is NOT a live OTP.',
            highlight: true),
        _step('4', 'Find your 6-digit PIN',
            'This is the same 6-digit PIN you set when creating your Upstox account.'),
        _step('5', 'Whitelist our server IP',
            'In your Upstox app settings → API → Edit App → IP Whitelist → add 31.172.87.141 and save.',
            highlight: true),
        _securityNote(),
      ],
    );
  }

  Widget _buildDhanSteps() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _step('1', 'Open Dhan web', 'Go to web.dhan.co → Profile → DhanHQ APIs → Access Token'),
      _step('2', 'Generate Access Token', 'Tap "Generate Token" — it creates a daily token valid until market close.', highlight: true),
      _step('3', 'Copy and paste', 'Copy the full token and paste it into the Access Token field above.'),
      _step('4', 'Whitelist trading server IP',
          'In Dhan API settings → Static IP Setting → add the IP shown in your profile under "Trading Server IP". Check the profile screen for the current IP before whitelisting.',
          highlight: true),
      _securityNote(),
    ]);
  }

  Widget _buildAliceBlueSteps() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _step('1', 'Create a developer app', 'Log in at a3.aliceblueonline.com → Apps → Create New App.'),
      _step('2', 'Set Redirect URL', 'Paste: http://localhost/oauth/callback/alice_blue — must be exact.', highlight: true),
      _step('3', 'Copy App Code & API Secret', 'From the app details page copy both values.'),
      _step('4', 'Whitelist server IP', 'In the app settings add 31.172.87.141 as Primary IPv4.', highlight: true),
      _step('5', 'Tap Connect', 'Enter App Code and API Secret, tap Connect. Alice Blue login opens automatically.'),
      _securityNote(),
    ]);
  }

  Widget _buildKotakNeoSteps() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text(
        'Use your Kotak Neo Trade API (new 2025 API) to connect.',
        style: TextStyle(fontSize: 12, color: Color(0xFF14253C), fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 14),
      _step('1', 'Get your Access Token',
          'Open the NEO app → More tab → Trade API → Your Applications → Create App → copy the token shown. This is your static Access Token.'),
      _step('2', 'Find your Client Code (UCC)',
          'Your UCC is your unique client code (e.g. AB1234). You can find it on the NEO app under your profile.'),
      _step('3', 'Register TOTP and extract the secret (one-time)',
          'Go to kotaksecurities.com/platform/kotak-neo-trade-api/totp-registration → verify with mobile + OTP + client code → you will see a QR code.\n\n'
          'The page does NOT show the secret text directly. To get it:\n'
          '• Decode the QR code with any QR scanner app or camera\n'
          '• The decoded text looks like: otpauth://totp/...?secret=XXXXXX\n'
          '• Copy the value after "secret=" — that is your base-32 TOTP secret\n\n'
          'Then scan the same QR code in Google Authenticator to generate live TOTPs.',
          highlight: true),
      _step('4', 'Note your mobile and MPIN',
          'Mobile: use your registered number with country code (+91XXXXXXXXXX).\nMPIN: the 6-digit PIN you use to log into the Kotak Neo app.'),
      _step('5', 'Whitelist our server IP',
          'In the API Dashboard, whitelist 31.172.87.141 as an allowed IP for your app.',
          highlight: true),
      _securityNote(),
    ]);
  }

  Widget _buildMStockSteps() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _step('1', 'Visit MStock developer portal', 'Log in at trade.mstock.com → Profile → Products → Trading APIs → Generate New API Key. Give the app a name and paste our server IP (31.172.87.141) as the whitelisted IP.', highlight: true),
      _step('2', 'Copy API Key and API Secret', 'After creating the app, copy both the API Key and the API Secret shown on the app details page.'),
      _step('3', 'Note your Client ID', 'Your Client ID is shown in the MStock app under your profile (e.g. A123456).'),
      _step('4', 'Enable TOTP (recommended)', 'In MStock app → Security settings → enable TOTP authenticator. When scanning the QR code, also copy the base-32 secret text. Without TOTP, MStock may require a manual OTP each session.', highlight: true),
      _step('5', 'Enter your login password', 'The same password you use to log in to MStock — needed for the two-step auth flow.'),
      _securityNote(),
    ]);
  }

  Widget _buildShoonyaSteps() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _step('1', 'Create a Shoonya developer app', 'Go to shoonya.com → Developer → Create App.'),
      _step('2', 'Set Redirect URL', 'Paste: http://localhost/oauth/callback/shoonya — must be exact.', highlight: true),
      _step('3', 'Copy App Key and Secret Code', 'From the app page, copy the App Key and Secret Code.'),
      _step('4', 'Tap Connect', 'Enter App Key and Secret Code, tap Connect. Shoonya login opens — log in once daily before trading.'),
      _securityNote(),
    ]);
  }

  Widget _buildZerodhaSteps() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _step('1', 'Create a Kite Connect app', 'Go to developers.kite.trade → My Apps → Create App.'),
      _step('2', 'Set Redirect URL', 'Paste: http://localhost/oauth/callback/zerodha — must be exact.', highlight: true),
      _step('3', 'Copy API Key and Secret', 'From the app page, copy your API Key and API Secret.', highlight: true),
      _step('4', 'Whitelist your trading server IP', 'In app settings add 31.172.87.141 to allowed IPs.', highlight: true),
      _step('5', 'Tap Connect', "Enter API Key and Secret, tap Connect. Repeat the Zerodha login once a day before trading."),
      _securityNote(),
    ]);
  }

  Widget _buildFyersSteps() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _step('1', 'Create a Fyers API app', 'Go to myapi.fyers.in → API Dashboard → Create App. Set Type to "Trading".'),
      _step('2', 'Set Redirect URL', 'Paste: http://localhost/oauth/callback/fyers — must be exact.', highlight: true),
      _step('3', 'Whitelist trading server IP', 'In app settings add 31.172.87.141 as the Primary IP.', highlight: true),
      _step('4', 'Copy App ID and Secret', 'App ID ends in -200 (e.g. CE37BC5HHU-200). Reveal and copy the full Secret ID.', highlight: true),
      _step('5', 'Tap Connect', "Enter App ID and Secret, tap Connect. Fyers tokens expire at 6:30 AM — reconnect daily."),
      _securityNote(),
    ]);
  }

  Widget _buildGrowwSteps() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _step('1', 'Go to Groww Trade API portal', 'Visit groww.in/trade-api and log in with your Groww account.'),
      _step('2', 'Generate API Keys',
          'Click "Generate API Keys", enter a name, and click Continue.', highlight: true),
      _step('3', 'Copy API Key and Secret',
          'Copy both values — you will need to paste them above.', highlight: true),
      _step('4', 'Whitelist server IP',
          'Click "Add/Update Static IP" and add your server\'s IP address.', highlight: true),
      _step('5', 'Save once — auto-renews daily',
          'The server generates a fresh token automatically every day. No daily manual step needed.'),
      _securityNote(),
    ]);
  }

  Widget _securityNote() {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFE0F3F1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFD5E0ED)),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.lock_outline_rounded, size: 14, color: Color(0xFF087F83)),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'Never share your broker credentials outside a trusted connection flow.',
              style: TextStyle(fontSize: 11, color: Color(0xFF52647B)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _step(String number, String title, String description,
      {bool highlight = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              color: highlight ? const Color(0xFF087F83) : const Color(0xFFD5E0ED),
              shape: BoxShape.circle,
            ),
            child: Center(
              child: Text(
                number,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: highlight ? Colors.white : const Color(0xFF52647B),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF14253C))),
                const SizedBox(height: 2),
                Text(description,
                    style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF52647B),
                        height: 1.5)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ── Shared helpers ────────────────────────────────────────────────────────────

class _FormField extends StatelessWidget {
  const _FormField({
    required this.controller,
    required this.label,
    required this.hint,
    required this.icon,
    this.obscureText = false,
    this.suffixIcon,
    this.inputFormatters,
    this.validator,
    this.keyboardType,
    this.highlight = false,
  });

  final TextEditingController controller;
  final String label;
  final String hint;
  final IconData icon;
  final bool obscureText;
  final Widget? suffixIcon;
  final List<TextInputFormatter>? inputFormatters;
  final String? Function(String?)? validator;
  final TextInputType? keyboardType;
  /// When true, renders with a red border and auto-selects text on first focus
  /// — used for fields whose saved value is stale (e.g. expired access token).
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final isStale = highlight && controller.text.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: isStale ? const Color(0xFFC43853) : const Color(0xFF52647B),
            ),
          ),
          if (isStale) ...[
            const SizedBox(width: 6),
            const Text(
              '— expired, replace this value',
              style: TextStyle(fontSize: 11, color: Color(0xFFC43853)),
            ),
          ],
        ]),
        const SizedBox(height: 6),
        TextFormField(
          controller: controller,
          autofocus: isStale, // auto-focus expired fields
          scrollPadding: const EdgeInsets.all(32),
          obscureText: obscureText,
          autocorrect: false,
          enableSuggestions: false,
          readOnly: context.watch<BrokerCubit>().state is BrokerSaving,
          inputFormatters: inputFormatters,
          validator: validator,
          keyboardType: keyboardType,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w500,
            color: isStale ? const Color(0xFFC43853) : null,
          ),
          onTap: isStale ? () {
            // Select all text so the user can type the new value immediately
            controller.selection = TextSelection(
              baseOffset: 0,
              extentOffset: controller.text.length,
            );
          } : null,
          decoration: InputDecoration(
            isDense: true,
            labelText: null,
            prefixIconConstraints: const BoxConstraints(minWidth: 40, minHeight: 44),
            hintText: hint,
            hintStyle: TextStyle(color: Colors.grey.shade600, fontSize: 13),
            prefixIcon: Icon(icon, size: 18,
                color: isStale ? const Color(0xFFC43853) : const Color(0xFF087F83)),
            suffixIcon: suffixIcon,
            filled: true,
            fillColor: isStale ? const Color(0xFFFEF2F2) : const Color(0xCCFFFFFF),
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(9),
              borderSide: BorderSide(
                color: isStale ? const Color(0xFFC43853) : const Color(0xFFD5E0ED)),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(9),
              borderSide: BorderSide(
                color: isStale ? const Color(0xFFC43853) : const Color(0xFFD5E0ED),
                width: isStale ? 1.5 : 1.0),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(9),
              borderSide: BorderSide(
                color: isStale ? const Color(0xFFC43853) : const Color(0xFF087F83),
                width: 1.5),
            ),
            errorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(9),
              borderSide: const BorderSide(color: Color(0xFFC43853)),
            ),
            focusedErrorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(9),
              borderSide: const BorderSide(color: Color(0xFFC43853), width: 1.5),
            ),
          ),
        ),
      ],
    );
  }
}

BoxDecoration _cardDecoration() => BoxDecoration(
  borderRadius: BorderRadius.circular(20),
  gradient: LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [const Color(0xF5FFFFFF), const Color(0xDBE5F2F4)],
  ),
  border: Border.all(color: Colors.white),
  boxShadow: [
    BoxShadow(
      color: Colors.black.withOpacity(0.04),
      blurRadius: 16,
      offset: const Offset(0, 8),
    ),
  ],
);


// Local reusable frosted surface. Blur is clipped to the card bounds.
class _BrokerGlassCard extends StatelessWidget {
  const _BrokerGlassCard({required this.child, this.padding = const EdgeInsets.all(16)});
  final EdgeInsetsGeometry padding;
  final Widget child;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(20),
    child: BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
      child: Container(
        width: double.infinity,
        padding: padding,
        decoration: _cardDecoration(),
        child: child,
      ),
    ),
  );
}

// ── _BrokerSavingOverlay ──────────────────────────────────────────────────────
//
// Always kept in the widget tree. Visibility is driven by AnimatedOpacity
// in the parent so the overlay fades in/out rather than being inserted and
// removed — which avoids BackdropFilter re-compositing jitter.

class _BrokerSavingOverlay extends StatelessWidget {
  const _BrokerSavingOverlay();

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
        child: ColoredBox(
          color: const Color(0xFF14253C).withValues(alpha: 0.45),
          child: Center(
            child: Container(
              padding:
              const EdgeInsets.symmetric(horizontal: 32, vertical: 28),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.12),
                    blurRadius: 24,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Shimmer.fromColors(
                    baseColor: const Color(0xFFB9DCD9),
                    highlightColor: const Color(0xFFF1FBFA),
                    child: Column(children: [
                      Container(width: 42, height: 42, decoration: BoxDecoration(
                          color: Colors.white, borderRadius: BorderRadius.circular(12))),
                      const SizedBox(height: 12),
                      Container(width: 126, height: 8, decoration: BoxDecoration(
                          color: Colors.white, borderRadius: BorderRadius.circular(5))),
                    ]),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'Connecting broker…',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF14253C),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Verifying your credentials with\nthe price server. Please wait.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.grey.shade600,
                      height: 1.5,
                    ),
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

// ── _BrokerSkeleton ───────────────────────────────────────────────────────────

class _BrokerSkeleton extends StatelessWidget {
  const _BrokerSkeleton();

  Widget _bar(double height, double width) => Container(
    height: height, width: width,
    decoration: BoxDecoration(color: Colors.white,
        borderRadius: BorderRadius.circular(12)),
  );

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading broker setup',
    child: ExcludeSemantics(
      child: SizedBox.expand(
        child: Shimmer.fromColors(
          baseColor: const Color(0xFFD5E0ED),
          highlightColor: const Color(0xFFF8FAFC),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Align(alignment: Alignment.centerLeft, child: _bar(13, 110)),
              const SizedBox(height: 12),
              Align(alignment: Alignment.centerLeft, child: _bar(44, 150)),
              const SizedBox(height: 24),
              _bar(72, double.infinity),
              const SizedBox(height: 24),
              Align(alignment: Alignment.centerLeft, child: _bar(22, 190)),
              const SizedBox(height: 18),
              for (var i = 0; i < 3; i++) ...[
                Align(alignment: Alignment.centerLeft, child: _bar(12, 100)),
                const SizedBox(height: 8),
                _bar(52, double.infinity),
                const SizedBox(height: 14),
              ],
              _bar(52, double.infinity),
              const SizedBox(height: 24),
              _bar(140, double.infinity),
            ],
          ),
        ),
      ),
    ),
  );
}
