import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../cubits/cubits.dart';
import '../models/broker_connection.dart';
import '../repositories/broker_repository.dart';
import 'dart:ui' show ImageFilter;
import 'package:shimmer/shimmer.dart';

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
  // ── selected broker (picker) ───────────────────────────────────────────────
  //
  // Tracks which broker chip is active. Starts at Angel One.
  // ONLY auto-preselects on the FIRST load (when _initialPreselect is false)
  // so that the user can freely switch chips afterwards without getting
  // snapped back to the connected broker on every BrokerLoaded rebuild.
  BrokerType _selected = BrokerType.angelOne;
  bool _initialPreselect = false; // flips to true once we've auto-preselected

  // ── overlay latch ──────────────────────────────────────────────────────────
  //
  // Keeps the overlay visible from the moment the user taps "Connect" until
  // either navigation fires (onboarding) or the connected-card is fully
  // rendered (standalone). Set eagerly in _submit() — not in the listener —
  // so there is zero frame gap between the tap and the overlay appearing.
  bool _showOverlay = false;

  /// Called by the form's submit button directly, before cubit.save().
  /// Setting _showOverlay here (synchronously, in the same frame as the tap)
  /// guarantees the overlay is visible on the very first build after the tap.
  void _beginSave(BrokerConnectionInput input) {
    setState(() => _showOverlay = true);
    // Dismiss keyboard after the overlay is on screen, not before —
    // avoids the keyboard-dismiss layout animation fighting the overlay.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) FocusScope.of(context).unfocus();
    });
    context.read<BrokerCubit>().save(input);
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<BrokerCubit, BrokerState>(
      listener: (context, state) async {
        if (state is BrokerSaveSuccess) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Row(
                children: [
                  Icon(Icons.check_circle_rounded,
                      color: Colors.white, size: 18),
                  SizedBox(width: 10),
                  Text('Broker connected successfully'),
                ],
              ),
              backgroundColor: const Color(0xFF087F59),
              behavior: SnackBarBehavior.floating,
              margin: const EdgeInsets.all(16),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
          );
          if (widget.isOnboarding) {
            await Future<void>.delayed(const Duration(milliseconds: 350));
            if (!mounted) return;
            await widget.onDone?.call();
            if (context.mounted) context.go('/home/dashboard');
          } else {
            // Wait for Firestore stream to push BrokerLoaded (connected-card)
            // before dropping the overlay so there is no form flash.
            await Future<void>.delayed(const Duration(milliseconds: 350));
            if (mounted) setState(() => _showOverlay = false);
          }
        }

        if (state is BrokerSaveFailed) {
          if (mounted) setState(() => _showOverlay = false);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Row(
                children: [
                  const Icon(Icons.error_outline_rounded,
                      color: Colors.white, size: 18),
                  const SizedBox(width: 10),
                  Expanded(child: Text(state.message)),
                ],
              ),
              backgroundColor: const Color(0xFFC43853),
              behavior: SnackBarBehavior.floating,
              margin: const EdgeInsets.all(16),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
          );
        }
      },
      builder: (context, state) {
        final isSaving = state is BrokerSaving || _showOverlay;

        // Auto-preselect: runs exactly ONCE when the first BrokerLoaded
        // arrives. After that the user owns _selected freely.
        if (state is BrokerLoaded && !_initialPreselect) {
          final connected =
              state.connections.where((c) => c.isConnected).toList();
          if (connected.isNotEmpty) {
            final preferred = connected.firstWhere(
              (c) => c.broker == BrokerType.angelOne,
              orElse: () => connected.first,
            );
            // Defer so we don't call setState inside build.
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) {
                setState(() {
                  _selected = preferred.broker;
                  _initialPreselect = true;
                });
              }
            });
          } else {
            // No connected broker — still mark done so we don't loop.
            _initialPreselect = true;
          }
        }

        return Stack(
          fit: StackFit.expand,
          children: [
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Color(0xFFF4F7FC), Color(0xFFE0F3F1), Color(0xFFDCE8FC)],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                ),
              ),
            ),
            Scaffold(
              backgroundColor: Colors.transparent,
              appBar: _buildAppBar(context),
              body: SizedBox.expand(
                child: _buildBody(context, state, isSaving),
              ),
            ),
            // Overlay is always in the tree — AnimatedOpacity drives
            // visibility so it fades in/out instead of popping.
            Positioned.fill(
              child: IgnorePointer(
                ignoring: !isSaving,
                child: AnimatedOpacity(
                  opacity: isSaving ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 160),
                  curve: Curves.easeOut,
                  child: const _BrokerSavingOverlay(),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  PreferredSizeWidget _buildAppBar(BuildContext context) {
    return AppBar(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleSpacing: widget.isOnboarding ? 20 : 0,
      automaticallyImplyLeading: !widget.isOnboarding,
      leading: widget.isOnboarding
          ? null // no back button during onboarding
          : IconButton(
        icon: const Icon(Icons.arrow_back_ios_new_rounded,
            color: Color(0xFF14253C), size: 20),
        onPressed: () => Navigator.of(context).pop(),
      ),
      title: Text(
        widget.isOnboarding ? 'Connect Your Broker' : 'Broker Setup',
        style: const TextStyle(
          fontWeight: FontWeight.w800,
          fontSize: 20,
          color: Color(0xFF14253C),
        ),
      ),
      actions: widget.isOnboarding
          ? [
        TextButton(
          onPressed: () async {
            await widget.onDone?.call();
            if (context.mounted) context.go('/home/dashboard');
          },
          child: const Text(
            'Skip',
            style: TextStyle(
              color: Color(0xFF52647B),
              fontWeight: FontWeight.w600,
              fontSize: 14,
            ),
          ),
        ),
      ]
          : null,
    );
  }

  Widget _buildBody(BuildContext context, BrokerState state, bool isSaving) {
    // Show layout-matched shimmer on initial load (no data yet)
    if (state is BrokerLoading) {
      return const _BrokerSkeleton();
    }

    // Connection (if any) for the currently selected broker
    BrokerConnection? existing;
    if (state is BrokerLoaded) {
      existing = state.connectionFor(_selected);
    }

    return SizedBox.expand(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          12,
          20,
          MediaQuery.of(context).padding.bottom + 24,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Onboarding progress hint
            if (widget.isOnboarding) ...[
              _OnboardingStepBanner(),
              const SizedBox(height: 20),
            ],
            _BrokerPicker(
              selected: _selected,
              onChanged: (b) => setState(() => _selected = b),
              connectedIds: state is BrokerLoaded
                  ? state.connections
                      .where((c) => c.isConnected)
                      .map((c) => c.broker)
                      .toSet()
                  : const <BrokerType>{},
            ),
            const SizedBox(height: 14),
            if (existing != null && existing.isConnected)
              _ConnectedCard(
                connection: existing,
                isSaving: isSaving,
              )
            else
              _SetupForm(
                broker: _selected,
                isSaving: isSaving,
                isOnboarding: widget.isOnboarding,
                onSave: _beginSave,
              ),
            const SizedBox(height: 14),
            _HelpCard(broker: _selected),
            // Onboarding skip nudge at bottom
            if (widget.isOnboarding) ...[
              const SizedBox(height: 8),
              _SkipNudge(onSkip: () async {
                await widget.onDone?.call();
                if (context.mounted) context.go('/home/dashboard');
              }),
            ],
          ],
        ),
      ),
    );
  }
}

// ── _BrokerPicker ─────────────────────────────────────────────────────────────
//
// Horizontal broker chips. Every BrokerType enum value shows up here
// automatically; connected brokers get a small check badge.

class _BrokerPicker extends StatelessWidget {
  const _BrokerPicker({
    required this.selected,
    required this.onChanged,
    this.connectedIds = const <BrokerType>{},
  });

  final BrokerType selected;
  final ValueChanged<BrokerType> onChanged;
  final Set<BrokerType> connectedIds;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: BrokerType.values.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (context, i) {
          final broker = BrokerType.values[i];
          final isSelected = broker == selected;
          final isConnected = connectedIds.contains(broker);
          return GestureDetector(
            onTap: () => onChanged(broker),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                color: isSelected ? const Color(0xFF087F83) : Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isSelected
                      ? const Color(0xFF087F83)
                      : const Color(0xFFD5E0ED),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    isConnected
                        ? Icons.verified_rounded
                        : Icons.account_balance_rounded,
                    size: 15,
                    color: isSelected ? Colors.white : const Color(0xFF087F83),
                  ),
                  const SizedBox(width: 7),
                  Text(
                    broker.displayName,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: isSelected ? Colors.white : const Color(0xFF14253C),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

// ── _ConnectedCard ────────────────────────────────────────────────────────────
//
// Shown when the user already has a verified Angel One connection.

class _ConnectedCard extends StatelessWidget {
  const _ConnectedCard({
    required this.connection,
    required this.isSaving,
  });

  final BrokerConnection connection;
  final bool isSaving;

  @override
  Widget build(BuildContext context) {
    final lastVerified = connection.lastVerifiedAt;
    final verifiedText = lastVerified != null
        ? DateFormat('d MMM yyyy, h:mm a').format(lastVerified)
        : 'Not verified';

    return Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [Color(0xFF064C58), Color(0xFF087F83), Color(0xFF197E78)]),
            borderRadius: BorderRadius.circular(18),
            boxShadow: [BoxShadow(color: const Color(0xFF087F83).withOpacity(.18), blurRadius: 20, offset: const Offset(0, 8))],
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.verified_rounded, color: Colors.white, size: 27),
              const SizedBox(width: 10),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('BROKER ACCOUNT', style: TextStyle(color: Color(0xFFD3F3EB), fontSize: 10, letterSpacing: 1)),
                const SizedBox(height: 4),
                Text(connection.displayName, style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w700)),
              ])),
              Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5), decoration: BoxDecoration(color: const Color(0xFFD3F3EB), borderRadius: BorderRadius.circular(6)), child: const Text('Connected', style: TextStyle(color: Color(0xFF075D52), fontWeight: FontWeight.w700, fontSize: 11))),
            ]),
            const SizedBox(height: 18),
            const Divider(color: Color(0x55FFFFFF), height: 1),
            const SizedBox(height: 14),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: _memberDetail('CLIENT ID', connection.clientId)),
              const SizedBox(width: 12),
              Expanded(child: _memberDetail('LAST VERIFIED', verifiedText)),
            ]),
          ]),
        ),
        const SizedBox(height: 14),
        // ── Action buttons ───────────────────────────────────────────────────
        Row(
          children: [
            Expanded(
              child: _OutlineButton(
                label: 'Re-verify',
                icon: Icons.refresh_rounded,
                loading: isSaving,
                onTap: () => context
                    .read<BrokerCubit>()
                    .reverify(connection.brokerId),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _OutlineButton(
                label: 'Reconfigure',
                icon: Icons.edit_rounded,
                loading: false,
                onTap: () => _showReconfigureSheet(context),
                color: Color(0xFF087F83),
              ),
            ),
          ],
        ),

        const SizedBox(height: 12),

        // ── Disconnect ───────────────────────────────────────────────────────
        _DangerButton(
          label: 'Disconnect Broker',
          onTap: () => _confirmDisconnect(context),
        ),
      ],
    );
  }

  Widget _memberDetail(String label, String value) => Column(
    crossAxisAlignment: CrossAxisAlignment.start, children: [
    Text(label, style: const TextStyle(color: Color(0xFFD3F3EB), fontSize: 10, letterSpacing: .5)),
    const SizedBox(height: 5),
    Text(value, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
  ],
  );

  Widget _detailRow(IconData icon, String label, String value) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: const Color(0xFFE0F3F1),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: 14, color: Color(0xFF087F83)),
        ),
        const SizedBox(width: 10),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(fontSize: 11, color: Colors.grey),
            ),
            Text(
              value,
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
          ],
        ),
      ],
    );
  }

  void _showReconfigureSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => BlocProvider.value(
        value: context.read<BrokerCubit>(),
        child: _AngelOneFormSheet(broker: connection.broker),
      ),
    );
  }

  void _confirmDisconnect(BuildContext context) {
    final cubit = context.read<BrokerCubit>();
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                height: 56,
                width: 56,
                decoration: BoxDecoration(
                  color: Colors.red.shade50,
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.link_off_rounded,
                    color: Colors.red.shade400, size: 28),
              ),
              const SizedBox(height: 16),
              const Text(
                'Disconnect Broker?',
                style: TextStyle(
                    fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Text(
                'Auto-trading will stop working until you reconnect.',
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: Colors.grey.shade600, fontSize: 13),
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(
                    child: TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      style: TextButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: () {
                        Navigator.pop(ctx);
                        cubit.delete(connection.brokerId);
                      },
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFC43853),
                        minimumSize: const Size.fromHeight(48),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      child: const Text('Disconnect'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── _SetupForm ────────────────────────────────────────────────────────────────
//
// Inline form shown when no broker is connected yet.
// Routes to the correct credential form based on [broker].

class _SetupForm extends StatelessWidget {
  const _SetupForm({
    required this.broker,
    required this.isSaving,
    this.isOnboarding = false,
    required this.onSave,
  });
  final BrokerType broker;
  final bool isSaving;
  final bool isOnboarding;
  final void Function(BrokerConnectionInput) onSave;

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
        if (broker == BrokerType.upstox)
          _UpstoxForm(isSaving: isSaving, onSave: onSave)
        else
          _AngelOneForm(isSaving: isSaving, onSave: onSave),
      ]),
    );
  }
}

// ── _AngelOneForm ─────────────────────────────────────────────────────────────
//
// The actual form fields + submit button, reused in both the inline view
// and the reconfigure bottom sheet.

class _AngelOneForm extends StatefulWidget {
  const _AngelOneForm({this.isSaving = false, required this.onSave});
  final bool isSaving;
  final void Function(BrokerConnectionInput) onSave;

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

// ── _ConnectButton ────────────────────────────────────────────────────────────
// Shared gradient submit button used by both broker forms.

class _ConnectButton extends StatelessWidget {
  const _ConnectButton({required this.saving, required this.onPressed});
  final bool saving;
  final VoidCallback? onPressed;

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
                child: const Text('Connecting & verifying…'))
            : const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Text('Connect & Verify', style: TextStyle(fontWeight: FontWeight.w700)),
                SizedBox(width: 12),
                Icon(Icons.arrow_forward_rounded, size: 17),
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
  const _UpstoxForm({this.isSaving = false, required this.onSave});
  final bool isSaving;
  final void Function(BrokerConnectionInput) onSave;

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

// ── _AngelOneFormSheet ────────────────────────────────────────────────────────
//
// Reconfigure bottom sheet — wraps the correct form for [broker].

class _AngelOneFormSheet extends StatelessWidget {
  const _AngelOneFormSheet({required this.broker});
  final BrokerType broker;

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return SingleChildScrollView(
      child: Container(
        padding: EdgeInsets.fromLTRB(20, 24, 20, 24 + bottomInset),
        decoration: const BoxDecoration(
          gradient: LinearGradient(colors: [Color(0xFFF4F7FC), Color(0xFFE0F3F1)]),
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40, height: 4,
                decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(2)),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'Reconfigure ${broker.displayName}',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              'Enter new credentials to replace the existing ones.',
              style: TextStyle(fontSize: 13, color: Colors.grey.shade500),
            ),
            const SizedBox(height: 20),
            _AngelOneFormSheetBody(broker: broker),
          ],
        ),
      ),
    );
  }
}

// ── _AngelOneFormSheetBody ────────────────────────────────────────────────────
//
// Stateful inner body for the reconfigure sheet. Latches the overlay through
// BrokerSaveSuccess so the sheet doesn't flash the form before popping.

class _AngelOneFormSheetBody extends StatefulWidget {
  const _AngelOneFormSheetBody({required this.broker});
  final BrokerType broker;

  @override
  State<_AngelOneFormSheetBody> createState() => _AngelOneFormSheetBodyState();
}

class _AngelOneFormSheetBodyState extends State<_AngelOneFormSheetBody> {
  bool _showOverlay = false;

  void _beginSave(BrokerConnectionInput input) {
    setState(() => _showOverlay = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) FocusScope.of(context).unfocus();
    });
    context.read<BrokerCubit>().save(input);
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<BrokerCubit, BrokerState>(
      listener: (context, state) async {
        if (state is BrokerSaveSuccess) {
          await Future<void>.delayed(const Duration(milliseconds: 350));
          if (mounted) Navigator.of(context).pop();
        }
        if (state is BrokerSaveFailed) {
          if (mounted) setState(() => _showOverlay = false);
        }
      },
      builder: (context, state) {
        final isSaving = state is BrokerSaving || _showOverlay;
        return Stack(
          children: [
            if (widget.broker == BrokerType.upstox)
              _UpstoxForm(isSaving: isSaving, onSave: _beginSave)
            else
              _AngelOneForm(isSaving: isSaving, onSave: _beginSave),
            // Always in tree — AnimatedOpacity handles visibility.
            Positioned.fill(
              child: IgnorePointer(
                ignoring: !isSaving,
                child: AnimatedOpacity(
                  opacity: isSaving ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 160),
                  curve: Curves.easeOut,
                  child: const _BrokerSavingOverlay(),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

// ── _OnboardingStepBanner ─────────────────────────────────────────────────────
// Shows onboarding progress: step 3 of 3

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
  const _HelpCard({required this.broker});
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
              child: widget.broker == BrokerType.upstox
                  ? _buildUpstoxSteps()
                  : _buildAngelOneSteps(),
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

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: Color(0xFF52647B),
          ),
        ),
        const SizedBox(height: 6),
        TextFormField(
          controller: controller,
          obscureText: obscureText,
          autocorrect: false,
          enableSuggestions: false,
          readOnly: context.watch<BrokerCubit>().state is BrokerSaving,
          inputFormatters: inputFormatters,
          validator: validator,
          keyboardType: keyboardType,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
          decoration: InputDecoration(
            isDense: true,
            labelText: null,
            prefixIconConstraints: const BoxConstraints(minWidth: 40, minHeight: 44),
            hintText: hint,
            hintStyle:
            TextStyle(color: Colors.grey.shade600, fontSize: 13),
            prefixIcon: Icon(icon, size: 18, color: Color(0xFF087F83)),
            suffixIcon: suffixIcon,
            filled: true,
            fillColor: const Color(0xFFF4F7FC),
            contentPadding: const EdgeInsets.symmetric(
                horizontal: 12, vertical: 13),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(9),
              borderSide: BorderSide(color: const Color(0xFFD5E0ED)),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(9),
              borderSide: BorderSide(color: const Color(0xFFD5E0ED)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(9),
              borderSide:
              const BorderSide(color: Color(0xFF087F83), width: 1.5),
            ),
            errorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(9),
              borderSide: const BorderSide(color: Color(0xFFC43853)),
            ),
            focusedErrorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(9),
              borderSide:
              const BorderSide(color: Color(0xFFC43853), width: 1.5),
            ),
          ),
        ),
      ],
    );
  }
}

class _OutlineButton extends StatelessWidget {
  const _OutlineButton({
    required this.label,
    required this.icon,
    required this.loading,
    required this.onTap,
    this.color,
  });

  final String label;
  final IconData icon;
  final bool loading;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? const Color(0xFF52647B);
    return OutlinedButton.icon(
      onPressed: loading ? null : onTap,
      icon: loading
          ? Shimmer.fromColors(
        baseColor: c.withOpacity(0.35),
        highlightColor: c,
        child: Icon(icon, size: 16, color: c),
      )
          : Icon(icon, size: 16, color: c),
      label: Text(
        loading ? 'Verifying…' : label,
        style: TextStyle(
          color: c,
          fontWeight: FontWeight.w600,
          fontSize: 13,
        ),
      ),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(46),
        side: BorderSide(color: c.withOpacity(0.4)),
        shape:
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }
}

class _DangerButton extends StatelessWidget {
  const _DangerButton({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 48,
      child: OutlinedButton.icon(
        onPressed: context.watch<BrokerCubit>().state is BrokerSaving ? null : onTap,
        icon: const Icon(Icons.link_off_rounded,
            size: 16, color: Color(0xFFC43853)),
        label: Text(
          label,
          style: const TextStyle(
            color: Color(0xFFC43853),
            fontWeight: FontWeight.w600,
            fontSize: 13,
          ),
        ),
        style: OutlinedButton.styleFrom(
          side: BorderSide.none,
          shape:
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
    );
  }
}

// ── Shared card decoration ────────────────────────────────────────────────────

BoxDecoration _cardDecoration() => BoxDecoration(
  borderRadius: BorderRadius.circular(20),
  gradient: LinearGradient(
    colors: [
      const Color(0xF0FFFFFF),
      const Color(0xCFEAF4FA),
    ],
  ),
  border: Border.all(color: const Color(0xFFD5E0ED)),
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
                  const SizedBox(
                    width: 48,
                    height: 48,
                    child: CircularProgressIndicator(
                      strokeWidth: 3,
                      valueColor: AlwaysStoppedAnimation<Color>(
                          Color(0xFF087F83)),
                    ),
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
