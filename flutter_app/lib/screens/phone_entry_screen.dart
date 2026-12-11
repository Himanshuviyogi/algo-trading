
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:shimmer/shimmer.dart';

import '../blocs/auth_bloc.dart';

class PhoneEntryScreen extends StatefulWidget {
  const PhoneEntryScreen({super.key});

  @override
  State<PhoneEntryScreen> createState() =>
      _PhoneEntryScreenState();
}

class _PhoneEntryScreenState extends State<PhoneEntryScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  // ==================================================
  // THEME
  // ==================================================

  static const Color _primary = Color(0xFF087F83);
  static const Color _navy = Color(0xFF14253C);
  static const Color _blue = Color(0xFF3467B5);
  static const Color _muted = Color(0xFF64748B);
  static const Color _background = Color(0xFFF4F7FC);

  // ==================================================
  // CONTROLLERS
  // ==================================================

  final TextEditingController _controller =
  TextEditingController();

  final FocusNode _phoneFocus = FocusNode();

  final ScrollController _scrollController =
  ScrollController();

  final GlobalKey _phoneInputKey = GlobalKey();

  final GlobalKey _continueButtonKey = GlobalKey();

  late final AnimationController _animationController;

  bool _keyboardVisible = false;

  bool _hasScrolledForKeyboard = false;

  bool _keyboardScrollScheduled = false;

  bool get _isPhoneValid =>
      RegExp(r'^[0-9]{10}$')
          .hasMatch(_controller.text.trim());

  // ==================================================
  // LIFECYCLE
  // ==================================================

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);

    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    )..repeat(reverse: true);

    _controller.addListener(_onTextChanged);

    _phoneFocus.addListener(_onFocusChanged);

    // Keep keyboard hidden when the page first opens.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      FocusScope.of(context).unfocus();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);

    _controller.removeListener(_onTextChanged);

    _phoneFocus.removeListener(_onFocusChanged);

    _controller.dispose();

    _phoneFocus.dispose();

    _scrollController.dispose();

    _animationController.dispose();

    super.dispose();
  }

  // ==================================================
  // KEYBOARD MANAGEMENT
  // ==================================================

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();

    if (!mounted) return;

    final view = View.of(context);

    final keyboardHeight =
        view.viewInsets.bottom / view.devicePixelRatio;

    final isVisible = keyboardHeight > 0;

    if (_keyboardVisible != isVisible) {
      _keyboardVisible = isVisible;

      if (!isVisible) {
        _hasScrolledForKeyboard = false;

        _resetScrollPosition();
      }
    }

    if (isVisible && _phoneFocus.hasFocus) {
      _scrollToPhoneField();
    }
  }

  void _onTextChanged() {
    if (!mounted) return;

    setState(() {});
  }

  void _onFocusChanged() {
    if (!mounted) return;

    setState(() {});

    if (_phoneFocus.hasFocus && _keyboardVisible) {
      _hasScrolledForKeyboard = false;

      _scrollToPhoneField();
    }
  }

  void _scrollToPhoneField() {
    if (_keyboardScrollScheduled) return;

    _keyboardScrollScheduled = true;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _keyboardScrollScheduled = false;

      if (!mounted ||
          !_phoneFocus.hasFocus ||
          !_keyboardVisible ||
          !_scrollController.hasClients) {
        return;
      }

      final inputContext = _phoneInputKey.currentContext;

      final buttonContext =
          _continueButtonKey.currentContext;

      if (inputContext == null) return;

      final inputBox =
      inputContext.findRenderObject() as RenderBox?;

      final buttonBox =
      buttonContext?.findRenderObject() as RenderBox?;

      if (inputBox == null || !inputBox.hasSize) {
        return;
      }

      final mediaQuery = MediaQuery.of(context);

      final visibleBottom =
          mediaQuery.size.height -
              mediaQuery.viewInsets.bottom -
              20;

      final inputTop =
          inputBox.localToGlobal(Offset.zero).dy;

      final inputBottom =
          inputTop + inputBox.size.height;

      double targetBottom = inputBottom;

      // Keep the Continue button visible as well,
      // whenever the available viewport allows it.
      if (buttonBox != null && buttonBox.hasSize) {
        final buttonBottom =
            buttonBox.localToGlobal(Offset.zero).dy +
                buttonBox.size.height;

        final availableHeight =
            visibleBottom - mediaQuery.padding.top - 16;

        final formHeight = buttonBottom - inputTop;

        if (formHeight <= availableHeight) {
          targetBottom = buttonBottom;
        }
      }

      final requiredScroll =
          targetBottom - visibleBottom;

      if (requiredScroll > 4) {
        final targetOffset = (
            _scrollController.offset + requiredScroll
        ).clamp(
          0.0,
          _scrollController.position.maxScrollExtent,
        ).toDouble();

        _hasScrolledForKeyboard = true;

        _scrollController.animateTo(
          targetOffset,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        );
      } else if (!_hasScrolledForKeyboard) {
        _hasScrolledForKeyboard = true;
      }
    });
  }

  void _resetScrollPosition() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !_scrollController.hasClients ||
          _keyboardVisible) {
        return;
      }

      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    });
  }

  void _dismissKeyboard() {
    FocusScope.of(context).unfocus();
  }

  // ==================================================
  // SUBMIT MOBILE NUMBER
  // ==================================================

  void _submit(BuildContext context) {
    if (!mounted) return;

    if (context.read<AuthBloc>().state
    is AuthPhoneSubmitting) {
      return;
    }

    if (!_isPhoneValid) return;

    _dismissKeyboard();

    context.read<AuthBloc>().add(
      AuthPhoneSubmitted(
        phoneNumber: '+91${_controller.text.trim()}',
      ),
    );
  }

  // ==================================================
  // MAIN SCREEN
  // ==================================================

  @override
  Widget build(BuildContext context) {
    return BlocListener<AuthBloc, AuthState>(
      listener: (context, state) {
        if (state is AuthOtpSent) {
          _dismissKeyboard();

          context.go('/otp-verify');
        }
      },
      child: Scaffold(
        backgroundColor: _background,

        resizeToAvoidBottomInset: true,

        body: BlocBuilder<AuthBloc, AuthState>(
          builder: (context, state) {
            final isLoading =
            state is AuthPhoneSubmitting;

            final errorMessage =
            state is AuthFailure
                ? state.message
                : null;

            return GestureDetector(
              behavior: HitTestBehavior.translucent,

              onTap: _dismissKeyboard,

              child: Stack(
                fit: StackFit.expand,
                children: [
                  _buildBackground(),

                  SafeArea(
                    bottom: false,
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        return SingleChildScrollView(
                          controller: _scrollController,

                          keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior
                              .onDrag,

                          physics:
                          const ClampingScrollPhysics(),

                          child: Center(
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: 520,
                                minHeight:
                                constraints.maxHeight,
                              ),
                              child: IntrinsicHeight(
                                child: Column(
                                  crossAxisAlignment:
                                  CrossAxisAlignment
                                      .stretch,
                                  children: [
                                    _buildBrandHeader(),

                                    _buildHeroSection(),

                                    const SizedBox(
                                      height: 16,
                                    ),

                                    Expanded(
                                      child:
                                      _buildAuthenticationPanel(
                                        context: context,
                                        isLoading: isLoading,
                                        errorMessage:
                                        errorMessage,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  // ==================================================
  // ANIMATED GRADIENT BACKGROUND
  // ==================================================

  Widget _buildBackground() {
    return Stack(
      fit: StackFit.expand,
      children: [
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color(0xFFF5FAFA),
                Color(0xFFE1F2F0),
                Color(0xFFDDE8FC),
                Color(0xFFF4F7FC),
              ],
            ),
          ),
        ),

        AnimatedBuilder(
          animation: _animationController,
          builder: (context, child) {
            return Positioned(
              top: -100,
              right: -70 +
                  (_animationController.value * 40),
              child: child!,
            );
          },
          child: Container(
            width: 290,
            height: 290,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  Color(0x45087F83),
                  Color(0x00087F83),
                ],
              ),
            ),
          ),
        ),

        Positioned(
          top: 230,
          left: -100,
          child: Container(
            width: 260,
            height: 260,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  Color(0x353467B5),
                  Color(0x003467B5),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ==================================================
  // BRAND HEADER
  // ==================================================

  Widget _buildBrandHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        24,
        20,
        24,
        12,
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  _primary,
                  _blue,
                ],
              ),
              borderRadius: BorderRadius.circular(15),
              boxShadow: [
                BoxShadow(
                  color: _primary.withOpacity(0.20),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Image.asset(
              'assets/images/small_logo.png',
              fit: BoxFit.contain,
            ),
          ),

          const SizedBox(width: 12),

          const Expanded(
            child: Column(
              crossAxisAlignment:
              CrossAxisAlignment.start,
              children: [
                Text(
                  'STOCKARA',
                  style: TextStyle(
                    color: _navy,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.8,
                  ),
                ),

                SizedBox(height: 3),

                Text(
                  'SMART MARKET ANALYSIS',
                  style: TextStyle(
                    color: _muted,
                    fontSize: 9,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1.1,
                  ),
                ),
              ],
            ),
          ),

          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.55),
              shape: BoxShape.circle,
              border: Border.all(
                color: Colors.white,
              ),
            ),
            child: const Icon(
              Icons.shield_outlined,
              color: _primary,
              size: 20,
            ),
          ),
        ],
      ),
    );
  }

  // ==================================================
  // ANIMATED HERO GRAPHIC
  // ==================================================

  Widget _buildHeroSection() {
    return SizedBox(
      height: 222,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact =
              constraints.maxWidth < 360;

          return AnimatedBuilder(
            animation: _animationController,
            builder: (context, child) {
              final movement =
                  _animationController.value * 8;

              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    top: 28,
                    left: compact ? 24 : 38,
                    right: compact ? 24 : 38,
                    bottom: 18,
                    child: _buildChartCard(),
                  ),

                  Positioned(
                    left: 12,
                    bottom: 8 + movement,
                    child: _buildFloatingCard(
                      icon: Icons.analytics_outlined,
                      title: 'Technical tools',
                      subtitle: 'Market insights',
                      color: _primary,
                    ),
                  ),

                  Positioned(
                    top: 5 + movement,
                    right: 12,
                    child: _buildFloatingCard(
                      icon:
                      Icons.candlestick_chart_rounded,
                      title: 'Chart analysis',
                      subtitle: 'Smart workspace',
                      color: _blue,
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  // ==================================================
  // GLASS MARKET CHART
  // ==================================================

  Widget _buildChartCard() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: BackdropFilter(
        filter: ImageFilter.blur(
          sigmaX: 16,
          sigmaY: 16,
        ),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.white.withOpacity(0.88),
                Colors.white.withOpacity(0.40),
              ],
            ),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: Colors.white.withOpacity(0.95),
              width: 1.4,
            ),
          ),
          child: Column(
            crossAxisAlignment:
            CrossAxisAlignment.start,
            children: [
              const Text(
                'MARKET ANALYTICS',
                style: TextStyle(
                  color: _muted,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.1,
                ),
              ),

              const SizedBox(height: 8),

              Expanded(
                child: SizedBox(
                  width: double.infinity,
                  child: CustomPaint(
                    painter: _MarketChartPainter(),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ==================================================
  // FLOATING GLASS INFORMATION CARDS
  // ==================================================

  Widget _buildFloatingCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 10,
        vertical: 10,
      ),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.95),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: Colors.white,
        ),
        boxShadow: [
          BoxShadow(
            color: _navy.withOpacity(0.07),
            blurRadius: 22,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 31,
            height: 31,
            decoration: BoxDecoration(
              color: color.withOpacity(0.10),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(
              icon,
              size: 17,
              color: color,
            ),
          ),

          const SizedBox(width: 8),

          Column(
            crossAxisAlignment:
            CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: _muted,
                ),
              ),

              const SizedBox(height: 3),

              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ==================================================
  // MINIMAL AUTHENTICATION PANEL
  // ==================================================

  Widget _buildAuthenticationPanel({
    required BuildContext context,
    required bool isLoading,
    required String? errorMessage,
  }) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(
        24,
        30,
        24,
        24 + MediaQuery.of(context).padding.bottom,
      ),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withOpacity(0.98),
            const Color(0xFFF8FBFD),
          ],
        ),
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(32),
        ),
        border: Border.all(
          color: Colors.white,
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: _navy.withOpacity(0.04),
            blurRadius: 30,
            offset: const Offset(0, -5),
          ),
        ],
      ),
      child: AutofillGroup(
        child: Column(
          crossAxisAlignment:
          CrossAxisAlignment.start,
          children: [
            _buildWelcomeSection(),

            const SizedBox(height: 32),

            _buildPhoneInput(
              isLoading: isLoading,
            ),

            if (errorMessage != null) ...[
              const SizedBox(height: 14),

              _buildErrorMessage(errorMessage),
            ],

            const SizedBox(height: 26),

            _buildContinueButton(
              context: context,
              isLoading: isLoading,
            ),

            const Spacer(),

            const SizedBox(height: 24),

            _buildSecurityFooter(),
          ],
        ),
      ),
    );
  }

  // ==================================================
  // CLEAN WELCOME SECTION
  // ==================================================

  Widget _buildWelcomeSection() {
    return const Column(
      crossAxisAlignment:
      CrossAxisAlignment.start,
      children: [
        Text(
          'Welcome back.',
          style: TextStyle(
            color: _navy,
            fontSize: 30,
            fontWeight: FontWeight.w800,
            letterSpacing: -1,
            height: 1.2,
          ),
        ),

        SizedBox(height: 8),

        Text(
          'Sign in with your mobile number.',
          style: TextStyle(
            color: _muted,
            fontSize: 14,
            fontWeight: FontWeight.w400,
            height: 1.5,
          ),
        ),
      ],
    );
  }

  // ==================================================
  // MOBILE NUMBER INPUT
  // ==================================================

  Widget _buildPhoneInput({
    required bool isLoading,
  }) {
    final hasFocus = _phoneFocus.hasFocus;

    final isValid = _isPhoneValid;

    return Column(
      key: _phoneInputKey,
      crossAxisAlignment:
      CrossAxisAlignment.start,
      children: [
        const Text(
          'Mobile number',
          style: TextStyle(
            color: _navy,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),

        const SizedBox(height: 12),

        Row(
          crossAxisAlignment:
          CrossAxisAlignment.center,
          children: [
            // Separate country code field
            Container(
              width: 64,
              height: 58,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xFFEDF5F4),
                borderRadius:
                BorderRadius.circular(14),
                border: Border.all(
                  color: const Color(0xFFD6E6E5),
                ),
              ),
              child: const Text(
                '+91',
                style: TextStyle(
                  color: _primary,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),

            const SizedBox(width: 10),

            // Mobile number field
            Expanded(
              child: AnimatedContainer(
                duration:
                const Duration(milliseconds: 200),

                constraints: const BoxConstraints(
                  minHeight: 58,
                ),

                decoration: BoxDecoration(
                  color: Colors.white,

                  borderRadius:
                  BorderRadius.circular(14),

                  border: Border.all(
                    color: hasFocus
                        ? _primary
                        : isValid
                        ? _primary.withOpacity(0.4)
                        : const Color(0xFFD4DFE8),

                    width: hasFocus ? 1.5 : 1,
                  ),

                  boxShadow: hasFocus
                      ? [
                    BoxShadow(
                      color:
                      _primary.withOpacity(0.07),
                      spreadRadius: 3,
                      blurRadius: 0,
                    ),
                  ]
                      : [],
                ),

                child: TextField(
                  controller: _controller,

                  focusNode: _phoneFocus,

                  // Keyboard does not open automatically.
                  autofocus: false,

                  readOnly: isLoading,

                  keyboardType: TextInputType.phone,

                  textInputAction:
                  TextInputAction.done,

                  cursorColor: _primary,

                  scrollPadding:
                  const EdgeInsets.only(
                    bottom: 24,
                  ),

                  autofillHints: const [
                    AutofillHints.telephoneNumberNational,
                  ],

                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,

                    LengthLimitingTextInputFormatter(10),
                  ],

                  onTap: () {
                    if (_keyboardVisible) {
                      _scrollToPhoneField();
                    }
                  },

                  onSubmitted: (_) {
                    _submit(context);
                  },

                  textAlignVertical:
                  TextAlignVertical.center,

                  style: const TextStyle(
                    color: _navy,
                    fontSize: 17,
                    fontWeight: FontWeight.w500,
                    letterSpacing: 0.8,
                  ),

                  decoration: const InputDecoration(
                    hintText: '00000 00000',

                    hintStyle: TextStyle(
                      color: Color(0xFF94A3B8),
                      fontSize: 16,
                      fontWeight: FontWeight.w400,
                      letterSpacing: 0.8,
                    ),

                    isDense: true,

                    filled: false,

                    border: InputBorder.none,

                    enabledBorder: InputBorder.none,

                    focusedBorder: InputBorder.none,

                    contentPadding:
                    EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 18,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),

        const SizedBox(height: 12),

        const Text(
          "We'll send an OTP to verify your number.",
          style: TextStyle(
            color: _muted,
            fontSize: 12,
            fontWeight: FontWeight.w400,
            height: 1.5,
          ),
        ),
      ],
    );
  }

  // ==================================================
  // ERROR MESSAGE
  // ==================================================

  Widget _buildErrorMessage(String message) {
    return Container(
      width: double.infinity,

      padding: const EdgeInsets.all(14),

      decoration: BoxDecoration(
        color: const Color(0xFFFFF1F2),

        borderRadius:
        BorderRadius.circular(14),

        border: Border.all(
          color: const Color(0xFFFECACA),
        ),
      ),

      child: Row(
        crossAxisAlignment:
        CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.error_outline_rounded,
            color: Color(0xFFDC2626),
            size: 20,
          ),

          const SizedBox(width: 10),

          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: Color(0xFFB91C1C),
                fontSize: 13,
                fontWeight: FontWeight.w500,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ==================================================
  // CONTINUE BUTTON
  // ==================================================

  Widget _buildContinueButton({
    required BuildContext context,
    required bool isLoading,
  }) {
    final isEnabled =
        _isPhoneValid && !isLoading;

    return AnimatedContainer(
      key: _continueButtonKey,

      duration:
      const Duration(milliseconds: 200),

      width: double.infinity,

      height: 56,

      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,

          colors: isEnabled || isLoading
              ? const [
            _primary,
            _blue,
          ]
              : const [
            Color(0xFFDCE5EB),
            Color(0xFFD1DCE6),
          ],
        ),

        borderRadius:
        BorderRadius.circular(14),

        boxShadow: isEnabled || isLoading
            ? [
          BoxShadow(
            color: _primary.withOpacity(0.16),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ]
            : [],
      ),

      child: Material(
        color: Colors.transparent,

        borderRadius:
        BorderRadius.circular(14),

        clipBehavior: Clip.antiAlias,

        child: InkWell(
          onTap: isEnabled
              ? () => _submit(context)
              : null,

          child: Center(
            child: isLoading
                ? _buildShimmerLoading()
                : Padding(
              padding:
              const EdgeInsets.symmetric(
                horizontal: 18,
              ),

              child: Row(
                children: [
                  const SizedBox(width: 20),

                  Expanded(
                    child: Text(
                      'Continue',
                      textAlign: TextAlign.center,

                      style: TextStyle(
                        color: isEnabled
                            ? Colors.white
                            : _muted,

                        fontSize: 16,

                        fontWeight: FontWeight.w700,

                        letterSpacing: 0.2,
                      ),
                    ),
                  ),

                  Icon(
                    Icons.arrow_forward_rounded,

                    size: 20,

                    color: isEnabled
                        ? Colors.white
                        : _muted,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ==================================================
  // SHIMMER LOADING
  // ==================================================

  Widget _buildShimmerLoading() {
    return Semantics(
      label: 'Sending OTP',
      liveRegion: true,

      child: Shimmer.fromColors(
        baseColor: const Color(0xFFB5D8E7),

        highlightColor: Colors.white,

        period: const Duration(
          milliseconds: 1100,
        ),

        child: const Text(
          'Sending OTP...',
          style: TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  // ==================================================
  // MINIMAL SECURITY FOOTER
  // ==================================================

  Widget _buildSecurityFooter() {
    return const Row(
      mainAxisAlignment:
      MainAxisAlignment.center,
      children: [
        Icon(
          Icons.verified_user_outlined,
          color: _primary,
          size: 15,
        ),

        SizedBox(width: 7),

        Flexible(
          child: Text(
            'Secure OTP authentication',

            textAlign: TextAlign.center,

            style: TextStyle(
              color: _muted,
              fontSize: 12,
              fontWeight: FontWeight.w400,
            ),
          ),
        ),
      ],
    );
  }
}

// ====================================================
// CUSTOM MARKET CHART PAINTER
// ====================================================

class _MarketChartPainter extends CustomPainter {
  static const Color _teal = Color(0xFF087F83);

  static const List<double> _values = [
    0.20,
    0.37,
    0.29,
    0.48,
    0.41,
    0.60,
    0.49,
    0.72,
    0.62,
    0.81,
    0.70,
    0.88,
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) {
      return;
    }

    final gridPaint = Paint()
      ..color = const Color(0xFFD7E4EB)
      ..strokeWidth = 0.7;

    // Horizontal dashed grid lines
    for (int i = 0; i <= 4; i++) {
      final y = size.height * i / 4;

      for (double x = 0; x < size.width; x += 8) {
        canvas.drawLine(
          Offset(x, y),
          Offset(
            (x + 4)
                .clamp(0.0, size.width)
                .toDouble(),
            y,
          ),
          gridPaint,
        );
      }
    }

    final points = List<Offset>.generate(
      _values.length,
          (index) => Offset(
        size.width * index / (_values.length - 1),
        size.height * (1 - _values[index]),
      ),
    );

    final linePath = Path()
      ..moveTo(
        points.first.dx,
        points.first.dy,
      );

    for (int i = 1; i < points.length; i++) {
      linePath.lineTo(
        points[i].dx,
        points[i].dy,
      );
    }

    final areaPath = Path.from(linePath)
      ..lineTo(
        points.last.dx,
        size.height,
      )
      ..lineTo(
        points.first.dx,
        size.height,
      )
      ..close();

    final areaPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0x40087F83),
          Color(0x00087F83),
        ],
      ).createShader(
        Rect.fromLTWH(
          0,
          0,
          size.width,
          size.height,
        ),
      );

    canvas.drawPath(
      areaPath,
      areaPaint,
    );

    final chartPaint = Paint()
      ..color = _teal
      ..strokeWidth = 2.6
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;

    canvas.drawPath(
      linePath,
      chartPaint,
    );

    // End-point glow
    canvas.drawCircle(
      points.last,
      6,
      Paint()
        ..color = _teal.withOpacity(0.14),
    );

    canvas.drawCircle(
      points.last,
      3.5,
      Paint()
        ..color = _teal,
    );
  }

  @override
  bool shouldRepaint(
      covariant _MarketChartPainter oldDelegate,
      ) {
    return false;
  }
}
