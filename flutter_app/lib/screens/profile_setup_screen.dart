import 'dart:ui' show ImageFilter;
import 'package:shimmer/shimmer.dart';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../blocs/auth_bloc.dart';
import '../repositories/user_repository.dart';

class ProfileSetupScreen extends StatefulWidget {
  const ProfileSetupScreen({super.key, this.onSaved, this.isEditing = false});

  final VoidCallback? onSaved;

  /// When true, loads existing profile data and shows "Edit Profile" UI.
  /// On save, pops back instead of navigating to onboarding.
  final bool isEditing;

  @override
  State<ProfileSetupScreen> createState() => _ProfileSetupScreenState();
}

class _ProfileSetupScreenState extends State<ProfileSetupScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  bool _saving = false;
  bool _loadingProfile = false;

  @override
  void initState() {
    super.initState();
    if (widget.isEditing) {
      _loadExistingProfile();
    }
  }

  Future<void> _loadExistingProfile() async {
    setState(() => _loadingProfile = true);
    try {
      final authState = context.read<AuthBloc>().state;
      if (authState is! AuthAuthenticated) return;
      final profile = await context
          .read<UserRepository>()
          .getUserProfile(authState.uid);
      if (profile != null && mounted) {
        _nameController.text = profile.name ?? '';
        _emailController.text = profile.email ?? '';
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loadingProfile = false);
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);

    final authState = context.read<AuthBloc>().state;
    if (authState is! AuthAuthenticated) {
      setState(() => _saving = false);
      return;
    }

    try {
      await context.read<UserRepository>().updateProfile(
        authState.uid,
        name: _nameController.text.trim(),
        email: _emailController.text.trim(),
      );
      widget.onSaved?.call();
      if (mounted) {
        if (widget.isEditing) {
          // Show success feedback then go back
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Profile updated successfully'),
              behavior: SnackBarBehavior.floating,
              backgroundColor: Color(0xFF087F59),
            ),
          );
          context.pop();
        } else {
          context.go('/onboarding-plans');
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to save: $e'),
            behavior: SnackBarBehavior.floating,
            backgroundColor: const Color(0xFFC43853),
          ),
        );
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.isEditing;

    return Scaffold(
      backgroundColor: const Color(0xFFF4F7FC),
      // appBar: null,
      appBar: AppBar(
        backgroundColor: Colors.white.withOpacity(0.6),
        elevation: 0,
        scrolledUnderElevation: 0,
        automaticallyImplyLeading: false,
        titleSpacing: 12,

        /// 🌫 Glass blur
        flexibleSpace: ClipRect(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
            child: Container(color: Colors.transparent),
          ),
        ),

        /// 🔙 Back button (FIXED)
        leading: context.canPop()
            ? Padding(
          padding: const EdgeInsets.only(left: 12),
          child: GestureDetector(
            onTap: () => context.pop(),
            child: Container(
              height: 44,
              width: 44,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),

                /// glass gradient
                gradient: LinearGradient(
                  colors: [
                    Colors.white.withOpacity(0.7),
                    Colors.white.withOpacity(0.3),
                  ],
                ),

                /// border
                border: Border.all(
                  color: Colors.white.withOpacity(0.6),
                ),

                /// shadow
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.06),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: const Icon(
                Icons.arrow_back_ios_new_rounded,
                size: 18,
                color: Color(0xFF14253C),
              ),
            ),
          ),
        )
            : null,

        /// 🧠 Title
        title: Row(
          children: [
            /// Logo (glass style)
            Container(
              height: 38,
              width: 38,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),

                gradient: LinearGradient(
                  colors: [
                    Colors.white.withOpacity(0.8),
                    Colors.white.withOpacity(0.4),
                  ],
                ),

                border: Border.all(
                  color: Colors.white.withOpacity(0.6),
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.asset('assets/images/small_logo.png'),
              ),
            ),

            const SizedBox(width: 10),

            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Account',
                  style: TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 18,
                    color: Color(0xFF14253C),
                    letterSpacing: -0.3,
                  ),
                ),
                Text(
                  'Manage profile',
                  style: TextStyle(
                    fontSize: 11,
                    color: const Color(0xFF52647B),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          Container(
            width: double.infinity,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFFF4F7FC), Color(0xFFE0F3F1), Color(0xFFDCE8FC)],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
            ),
            child: SafeArea(
              child: _loadingProfile
                  ? const _ProfileSetupSkeleton()
                  : SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.symmetric(
                    horizontal: 20, vertical: 20),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const SizedBox(height: 32),

                      /// Icon + Title
                      Center(
                        child: Column(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(18),
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  colors: [
                                    Color(0xFF087F83),
                                    Color(0xFF3467B5),
                                  ],
                                ),
                                borderRadius:
                                BorderRadius.circular(22),
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(0xFF087F83)
                                        .withOpacity(0.25),
                                    blurRadius: 20,
                                    offset: const Offset(0, 8),
                                  )
                                ],
                              ),
                              child: Icon(
                                isEdit
                                    ? Icons.edit_rounded
                                    : Icons.person_add_rounded,
                                size: 30,
                                color: Colors.white,
                              ),
                            ),

                            const SizedBox(height: 20),

                            Text(
                              isEdit
                                  ? 'Edit Profile'
                                  : 'Create your profile',
                              style: const TextStyle(
                                fontSize: 26,
                                color: Color(0xFF14253C),
                                fontWeight: FontWeight.w800,
                              ),
                            ),

                            const SizedBox(height: 6),

                            Text(
                              isEdit
                                  ? 'Update your personal information'
                                  : 'Let\'s personalize your experience',
                              style: TextStyle(
                                color: const Color(0xFF52647B),
                                fontSize: 14,
                              ),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 28),

                      /// Form card
                      ClipRRect(
                        borderRadius: BorderRadius.circular(22),
                        child: BackdropFilter(
                          filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                          child: Container(
                            padding: const EdgeInsets.all(20),
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(0.72),
                              border: Border.all(color: const Color(0xFFD5E0ED)),
                              borderRadius: BorderRadius.circular(22),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withOpacity(0.05),
                                  blurRadius: 20,
                                  offset: const Offset(0, 10),
                                )
                              ],
                            ),
                            child: Column(
                              children: [
                                _buildField(
                                  label: "Full Name",
                                  controller: _nameController,
                                  hint: "Enter your name",
                                  icon: Icons.badge_outlined,
                                  validator: (v) =>
                                  v == null || v.trim().isEmpty
                                      ? 'Required'
                                      : null,
                                ),

                                const SizedBox(height: 18),

                                _buildField(
                                  label: "Email Address",
                                  controller: _emailController,
                                  hint: "Enter your email",
                                  icon: Icons.alternate_email_rounded,
                                  keyboardType:
                                  TextInputType.emailAddress,
                                  validator: (v) {
                                    if (v == null || v.trim().isEmpty)
                                      return 'Required';
                                    if (!RegExp(r'^[^@]+@[^@]+\.[^@]+')
                                        .hasMatch(v.trim())) {
                                      return 'Invalid email';
                                    }
                                    return null;
                                  },
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                      const SizedBox(height: 28),

                      /// CTA button
                      SizedBox(
                        width: double.infinity,
                        height: 56,
                        child: ElevatedButton(
                          onPressed: _saving ? null : _save,
                          style: ElevatedButton.styleFrom(
                            elevation: 0,
                            backgroundColor:
                            const Color(0xFF087F83),
                            disabledBackgroundColor: const Color(0xFF52647B),
                            shape: RoundedRectangleBorder(
                              borderRadius:
                              BorderRadius.circular(16),
                            ),
                          ),
                          child: _saving
                              ? Shimmer.fromColors(
                            baseColor: const Color(0xFFD5E0ED),
                            highlightColor: Colors.white,
                            child: const Text('Saving changes…',
                                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                          )
                              : Text(
                            isEdit
                                ? 'Save Changes'
                                : 'Continue',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Back button

        ],
      ),
    );
  }

  Widget _buildField({
    required String label,
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    TextInputType? keyboardType,
    String? Function(String?)? validator,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 13,
          ),
        ),
        const SizedBox(height: 6),
        TextFormField(
          controller: controller,
          keyboardType: keyboardType,
          validator: validator,
          readOnly: _saving,
          style: const TextStyle(fontWeight: FontWeight.w600, color: Color(0xFF14253C)),
          decoration: InputDecoration(
            hintText: hint,
            prefixIcon: Icon(icon, color: const Color(0xFF087F83)),
            filled: true,
            fillColor: Colors.white,
            contentPadding:
            const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide.none,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide:
              const BorderSide(color: Color(0xFFD5E0ED)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(
                color: Color(0xFF087F83),
                width: 1.5,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// Layout-matched skeleton while the existing profile is fetched.
class _ProfileSetupSkeleton extends StatelessWidget {
  const _ProfileSetupSkeleton();

  static Widget _block(double height, {double? width, double radius = 10}) =>
      Container(height: height, width: width,
          decoration: BoxDecoration(color: Colors.white,
              borderRadius: BorderRadius.circular(radius)));

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading profile',
    child: Shimmer.fromColors(
      baseColor: const Color(0xFFD5E0ED),
      highlightColor: const Color(0xFFF8FAFC),
      child: SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.all(20),
        child: Column(children: [
          const SizedBox(height: 32),
          _block(66, width: 66, radius: 22),
          const SizedBox(height: 20),
          _block(26, width: 180),
          const SizedBox(height: 10),
          _block(14, width: 220),
          const SizedBox(height: 28),
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: Colors.white, width: 1.5),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _block(13, width: 84),
              const SizedBox(height: 6),
              _block(56, radius: 14),
              const SizedBox(height: 18),
              _block(13, width: 105),
              const SizedBox(height: 6),
              _block(56, radius: 14),
            ]),
          ),
          const SizedBox(height: 28),
          _block(56, radius: 16),
        ]),
      ),
    ),
  );
}
