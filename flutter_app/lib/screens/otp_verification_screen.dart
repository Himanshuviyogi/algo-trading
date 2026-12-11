import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:shimmer/shimmer.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../blocs/auth_bloc.dart';
import 'package:flutter/services.dart';

class OtpVerificationScreen extends StatefulWidget {
  const OtpVerificationScreen({super.key});

  @override
  State<OtpVerificationScreen> createState() =>
      _OtpVerificationScreenState();
}

class _OtpVerificationScreenState
    extends State<OtpVerificationScreen>
    with SingleTickerProviderStateMixin {

  String verificationId = '';
  String phoneNumber = '';

  int secondsLeft = 60;
  Timer? timer;

  late final AnimationController _animationController;

  final List<TextEditingController> _controllers =
  List.generate(6, (_) => TextEditingController());

  final List<FocusNode> _focusNodes =
  List.generate(6, (_) => FocusNode());

  String get otp =>
      _controllers.map((e) => e.text).join();

  void _handleOtpInput(int index, String value) {
    if (value.length > 1) {
      final otpValue =
      value.replaceAll(RegExp(r'[^0-9]'), '');

      for (int i = 0; i < 6; i++) {
        _controllers[i].text =
        i < otpValue.length ? otpValue[i] : '';
      }

      setState(() {});

      FocusScope.of(context).unfocus();

      if (otpValue.length == 6) {
        Future.delayed(
          const Duration(milliseconds: 200),
          _verifyOtp,
        );
      }

      return;
    }

    setState(() {});

    if (value.isNotEmpty) {
      if (index < 5) {
        FocusScope.of(context).requestFocus(
          _focusNodes[index + 1],
        );
      } else {
        FocusScope.of(context).unfocus();

        if (otp.length == 6) {
          Future.delayed(
            const Duration(milliseconds: 200),
            _verifyOtp,
          );
        }
      }
    } else {
      if (index > 0) {
        FocusScope.of(context).requestFocus(
          _focusNodes[index - 1],
        );
      }
    }
  }

  @override
  void initState() {
    super.initState();
    for (final node in _focusNodes) {
      node.addListener(_refreshFocus);
    }

    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    )..repeat(reverse: true);

    _initFromBloc();
    _startTimer();
  }

  void _refreshFocus() {
    if (mounted) setState(() {});
  }

  void _initFromBloc() {
    final state = context.read<AuthBloc>().state;

    if (state is AuthOtpSent) {
      verificationId = state.verificationId;
      phoneNumber = state.phoneNumber;
    }
  }

  void _startTimer() {
    timer?.cancel();

    secondsLeft = 60;

    timer = Timer.periodic(
      const Duration(seconds: 1),
          (t) {
        if (!mounted) return t.cancel();

        if (secondsLeft == 0) {
          t.cancel();
        } else {
          setState(() => secondsLeft--);
        }
      },
    );
  }

  void _verifyOtp() {
    if (!mounted || otp.length != 6 || verificationId.isEmpty ||
        context.read<AuthBloc>().state is AuthOtpVerifying) return;

    context.read<AuthBloc>().add(
      AuthOtpSubmitted(
        verificationId: verificationId,
        smsCode: otp,
        phoneNumber: phoneNumber,
      ),
    );
  }

  void _resendOtp() {
    if (!mounted || phoneNumber.isEmpty || secondsLeft > 0 ||
        context.read<AuthBloc>().state is AuthOtpVerifying) return;

    _startTimer();

    context.read<AuthBloc>().add(
      AuthResendOtpRequested(
        phoneNumber: phoneNumber,
      ),
    );
  }

  String _errorMessage(String msg) {
    final m = msg.toLowerCase();

    if (m.contains('invalid')) {
      return "Invalid OTP";
    }

    if (m.contains('expired')) {
      return "OTP expired";
    }

    if (m.contains('network')) {
      return "Network error";
    }

    return "Something went wrong";
  }

  @override
  void dispose() {
    timer?.cancel();

    for (var c in _controllers) {
      c.dispose();
    }

    for (var f in _focusNodes) {
      f.removeListener(_refreshFocus);
      f.dispose();
    }

    _animationController.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {

    return Scaffold(
      resizeToAvoidBottomInset: true,
      backgroundColor: const Color(0xFFF4F7FC),

      body: BlocConsumer<AuthBloc, AuthState>(
        listener: (context, state) {
          if (state is AuthOtpSent) {
            verificationId = state.verificationId;
            phoneNumber = state.phoneNumber;
          }
        },

        builder: (context, state) {

          final isLoading =
          state is AuthOtpVerifying;

          final isError =
          state is AuthOtpFailure;

          return Stack(
            fit: StackFit.expand,
            children: [
              const Positioned.fill(child: DecoratedBox(
                decoration: BoxDecoration(gradient: LinearGradient(
                  begin: Alignment.topLeft, end: Alignment.bottomRight,
                  colors: [Color(0xFFF4F7FC), Color(0xFFE0F3F1), Color(0xFFDCE8FC)],
                )),
              )),

              AnimatedBuilder(
                animation: _animationController,
                builder: (_, __) {
                  return Positioned(
                    top: -120,
                    right: -80 +
                        (_animationController.value * 40),
                    child: Container(
                      width: 260,
                      height: 260,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(
                          0xFF087F83,
                        ).withOpacity(0.12),
                      ),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(
                          sigmaX: 90,
                          sigmaY: 90,
                        ),
                        child: Container(),
                      ),
                    ),
                  );
                },
              ),

              Positioned(
                bottom: -100,
                left: -80,
                child: Container(
                  width: 220,
                  height: 220,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFFB5E7DD).withOpacity(0.45),
                  ),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(
                      sigmaX: 90,
                      sigmaY: 90,
                    ),
                    child: Container(),
                  ),
                ),
              ),

              Positioned.fill(
                child: SafeArea(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 480),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(24, 18, 24, 0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [

                                GestureDetector(
                                  onTap: () {
                                    Navigator.pop(context);
                                  },

                                  child: Container(
                                    width: 48,
                                    height: 48,
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius:
                                      BorderRadius.circular(
                                        16,
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black
                                              .withOpacity(0.04),
                                          blurRadius: 14,
                                          offset:
                                          const Offset(
                                            0,
                                            6,
                                          ),
                                        ),
                                      ],
                                    ),

                                    child: const Icon(
                                      Icons
                                          .arrow_back_ios_new_rounded,
                                      size: 18,
                                    ),
                                  ),
                                ),

                                const Spacer(),

                                Container(
                                  width: 48,
                                  height: 48,
                                  padding:
                                  const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    gradient:
                                    const LinearGradient(
                                      colors: [
                                        Color(0xFF087F83),
                                        Color(0xFF3467B5),
                                      ],
                                    ),
                                    borderRadius:
                                    BorderRadius.circular(
                                      16,
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color:
                                        const Color(
                                          0xFF087F83,
                                        ).withOpacity(0.25),
                                        blurRadius: 20,
                                        offset:
                                        const Offset(
                                          0,
                                          8,
                                        ),
                                      ),
                                    ],
                                  ),

                                  child: Image.asset(
                                    'assets/images/small_logo.png',
                                  ),
                                ),
                              ],
                            ),

                            Expanded(
                              child: LayoutBuilder(
                                builder: (context, constraints) {
                                  return SingleChildScrollView(
                                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                                    padding: const EdgeInsets.symmetric(vertical: 24),
                                    child: ConstrainedBox(
                                      constraints: BoxConstraints(
                                        minHeight: (constraints.maxHeight - 48).clamp(0.0, double.infinity).toDouble(),
                                      ),
                                      child: Column(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        crossAxisAlignment: CrossAxisAlignment.stretch,
                                        children: [

                                          const Text(
                                            "OTP Verification",
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              fontSize: 28,
                                              fontWeight: FontWeight.w800,
                                              color: Color(0xFF14253C),
                                              letterSpacing: -0.6,
                                            ),
                                          ),

                                          const SizedBox(height: 12),

                                          Text(
                                            "Enter the 6-digit code sent to\n$phoneNumber",
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              fontSize: 15,
                                              height: 1.6,
                                              color:
                                              Colors.black.withOpacity(0.55),
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),

                                          const SizedBox(height: 30),


                                          AutofillGroup(
                                            child: Row(
                                              crossAxisAlignment: CrossAxisAlignment.center,
                                              children: List.generate(6, (index) {
                                                final isFocused = _focusNodes[index].hasFocus;
                                                final hasValue = _controllers[index].text.isNotEmpty;

                                                return Expanded(
                                                  child: Container(
                                                    margin: EdgeInsets.only(
                                                      left: index == 0 ? 0 : 4,
                                                      right: index == 5 ? 0 : 4,
                                                    ),
                                                    child: AnimatedContainer(
                                                      duration: const Duration(milliseconds: 220),
                                                      height: 56,
                                                      alignment: Alignment.center,

                                                      decoration: BoxDecoration(
                                                        color: Colors.white.withOpacity(0.82),

                                                        borderRadius: BorderRadius.circular(12),

                                                        // Only one border
                                                        border: Border.all(
                                                          color: isFocused
                                                              ? const Color(0xFF087F83)
                                                              : hasValue
                                                              ? const Color(0xFFBBDCD8)
                                                              : Colors.white.withOpacity(0.7),
                                                          width: 1.5,
                                                        ),

                                                        boxShadow: [
                                                          BoxShadow(
                                                            color: isFocused
                                                                ? const Color(0xFF087F83)
                                                                .withOpacity(0.12)
                                                                : Colors.black.withOpacity(0.035),
                                                            blurRadius: isFocused ? 14 : 12,
                                                            offset: const Offset(0, 4),
                                                          ),
                                                        ],
                                                      ),

                                                      child: TextField(
                                                        controller: _controllers[index],
                                                        focusNode: _focusNodes[index],

                                                        readOnly: isLoading,
                                                        autofocus: false,

                                                        keyboardType: TextInputType.number,
                                                        textAlign: TextAlign.center,
                                                        textAlignVertical: TextAlignVertical.center,

                                                        scrollPadding: const EdgeInsets.all(24),

                                                        maxLength: index == 0 ? 6 : 1,

                                                        autofillHints: const [
                                                          AutofillHints.oneTimeCode,
                                                        ],

                                                        inputFormatters: [
                                                          FilteringTextInputFormatter.digitsOnly,
                                                        ],

                                                        cursorColor: const Color(0xFF087F83),
                                                        cursorWidth: 1.5,
                                                        cursorHeight: 24,

                                                        style: const TextStyle(
                                                          fontSize: 22,
                                                          fontWeight: FontWeight.w700,
                                                          color: Color(0xFF14253C),
                                                          height: 1.2,
                                                        ),

                                                        decoration: const InputDecoration(
                                                          counterText: "",
                                                          isCollapsed: true,
                                                          isDense: true,

                                                          // Remove theme background
                                                          filled: false,
                                                          fillColor: Colors.transparent,

                                                          contentPadding: EdgeInsets.zero,

                                                          // Remove ALL internal borders
                                                          border: InputBorder.none,
                                                          enabledBorder: InputBorder.none,
                                                          focusedBorder: InputBorder.none,
                                                          disabledBorder: InputBorder.none,
                                                          errorBorder: InputBorder.none,
                                                          focusedErrorBorder: InputBorder.none,
                                                        ),

                                                        onChanged: (value) {
                                                          _handleOtpInput(index, value);
                                                        },
                                                      ),
                                                    ),
                                                  ),
                                                );
                                              }),
                                            ),
                                          ),


                                          if (isError)
                                            Padding(
                                              padding:
                                              const EdgeInsets.only(
                                                top: 16,
                                              ),

                                              child: Container(
                                                width: double.infinity,
                                                padding:
                                                const EdgeInsets.symmetric(
                                                  horizontal: 14,
                                                  vertical: 12,
                                                ),

                                                decoration: BoxDecoration(
                                                  color: Colors.red.shade50,
                                                  borderRadius:
                                                  BorderRadius.circular(
                                                    14,
                                                  ),
                                                ),

                                                child: Row(
                                                  children: [

                                                    Icon(
                                                      Icons.error_outline,
                                                      color:
                                                      Colors.red.shade700,
                                                      size: 18,
                                                    ),

                                                    const SizedBox(width: 8),

                                                    Expanded(
                                                      child: Text(
                                                        _errorMessage(
                                                          (
                                                              state
                                                              as AuthOtpFailure)
                                                              .message,
                                                        ),

                                                        style: TextStyle(
                                                          color: Colors
                                                              .red.shade700,
                                                          fontSize: 13,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),

                                          const SizedBox(height: 28),

                                          SizedBox(
                                            width: double.infinity,
                                            height: 56,

                                            child: DecoratedBox(
                                              decoration: BoxDecoration(
                                                gradient:
                                                const LinearGradient(
                                                  colors: [
                                                    Color(0xFF087F83),
                                                    Color(0xFF3467B5),
                                                  ],
                                                ),
                                                borderRadius:
                                                BorderRadius.circular(16),
                                                boxShadow: [
                                                  BoxShadow(
                                                    color: const Color(
                                                      0xFF087F83,
                                                    ).withOpacity(0.35),
                                                    blurRadius: 22,
                                                    offset:
                                                    const Offset(0, 10),
                                                  ),
                                                ],
                                              ),

                                              child: ElevatedButton(
                                                onPressed:
                                                isLoading || otp.length != 6
                                                    ? null
                                                    : _verifyOtp,

                                                style:
                                                ElevatedButton.styleFrom(
                                                  backgroundColor:
                                                  Colors.transparent,
                                                  shadowColor:
                                                  Colors.transparent,
                                                  shape:
                                                  RoundedRectangleBorder(
                                                    borderRadius:
                                                    BorderRadius
                                                        .circular(
                                                      16,
                                                    ),
                                                  ),
                                                ),

                                                child:
                                                isLoading
                                                    ? Shimmer.fromColors(
                                                  baseColor: const Color(0xFFBBDCD8),
                                                  highlightColor: Colors.white,
                                                  child: const Text('Verifying code…',
                                                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                                                )
                                                    : const Text(
                                                  "Verify & Continue",
                                                  style: TextStyle(
                                                    fontSize: 16,
                                                    fontWeight:
                                                    FontWeight
                                                        .w700,
                                                    color:
                                                    Colors.white,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),

                                          const SizedBox(height: 24),

                                          AnimatedSwitcher(
                                            duration:
                                            const Duration(
                                              milliseconds: 300,
                                            ),

                                            child: secondsLeft > 0
                                                ? Text(
                                              "Resend OTP in ${secondsLeft}s",
                                              textAlign: TextAlign.center,
                                              key: ValueKey(secondsLeft),
                                              style: TextStyle(
                                                fontSize: 14,
                                                color: Colors.black
                                                    .withOpacity(
                                                  0.45,
                                                ),
                                                fontWeight:
                                                FontWeight.w500,
                                              ),
                                            )
                                                : GestureDetector(
                                              onTap: isLoading ? null : _resendOtp,

                                              child: const Text(
                                                "Resend OTP",
                                                textAlign: TextAlign.center,
                                                style: TextStyle(
                                                  fontSize: 15,
                                                  fontWeight:
                                                  FontWeight.w700,
                                                  color:
                                                  Color(0xFF087F83),
                                                ),
                                              ),
                                            ),
                                          ),

                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}