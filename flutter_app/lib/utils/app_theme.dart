import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

// ════════════════════════════════════════════════════════════════════════════
//  AppColors — single source of truth for every color in the app.
//
//  HOW TO CHANGE THE THEME:
//  ─────────────────────────
//  Edit ONLY the "Brand palette" block below (lines marked "BRAND").
//  Everything else — gradients, semantic colors, text colors — is derived
//  from those two values or is intentionally fixed for legibility.
//
//  Current brand:  cobalt blue (#1D6FED)  →  cyan teal (#06B6D4)
//  To switch to violet-pink:  change brandA = Color(0xFF7C3AED)
//                                      brandB = Color(0xFFDB2777)
//  To switch to green-teal:   change brandA = Color(0xFF059669)
//                                      brandB = Color(0xFF0891B2)
// ════════════════════════════════════════════════════════════════════════════

abstract final class AppColors {

  // ── BRAND palette — change these two values to retheme the entire app ─────

  /// Primary brand color (left-stop of every gradient, active indicators).
  static const brandA = Color(0xFF1D6FED); // cobalt blue

  /// Secondary brand color (right-stop of every gradient, secondary accents).
  static const brandB = Color(0xFF06B6D4); // cyan teal

  // ── Derived brand shades (auto, do not edit) ──────────────────────────────

  static const brandALight = Color(0xFF3B82F6); // lighter blue
  static const brandBLight = Color(0xFF22D3EE); // lighter cyan

  // ── Gradients ─────────────────────────────────────────────────────────────

  /// The primary brand gradient — used on CTAs, headers, chips, logo ring.
  static const gradBrand = LinearGradient(
    colors: [brandA, brandB],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  /// Vertical variant (e.g. hero card background bands).
  static const gradBrandV = LinearGradient(
    colors: [brandA, brandB],
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
  );

  /// Deep hero card background — dark navy → brand primary → brand secondary.
  static const gradHero = LinearGradient(
    colors: [Color(0xFF0C2D6B), brandA, Color(0xFF0891B2)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  /// Very subtle card border tint.
  static const gradCardBorder = LinearGradient(
    colors: [Color(0x401D6FED), Color(0x4006B6D4)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  // ── Semantic gradients (fixed — trading signal meaning) ───────────────────

  static const gradProfit = LinearGradient(
    colors: [Color(0xFF059669), Color(0xFF10B981)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
  static const gradLoss = LinearGradient(
    colors: [Color(0xFFE11D48), Color(0xFFF43F5E)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
  static const gradWarning = LinearGradient(
    colors: [Color(0xFFD97706), Color(0xFFF59E0B)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
  static const gradInfo = LinearGradient(
    colors: [Color(0xFF0284C7), Color(0xFF38BDF8)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  // ── Surfaces ──────────────────────────────────────────────────────────────

  static const bg       = Color(0xFFF0F7FF); // icy blue-white page base
  static const surface  = Color(0xFFFFFFFF); // card/sheet surface
  static const surface2 = Color(0xFFEFF6FF); // inset / shimmer tint
  static const inkDark  = Color(0xFF0D1B3E); // hero dark surface
  static const divider  = Color(0xFFDBEAFE); // hairline border

  // ── Semantic — fixed, do not change (trading signal meaning) ─────────────

  static const profit    = Color(0xFF059669);
  static const profitBg  = Color(0xFFD1FAE5);
  static const loss      = Color(0xFFE11D48);
  static const lossBg    = Color(0xFFFFE4E6);
  static const warning   = Color(0xFFD97706);
  static const warningBg = Color(0xFFFEF3C7);
  static const info      = Color(0xFF0284C7);
  static const infoBg    = Color(0xFFE0F2FE);
  static const orange    = Color(0xFFEA580C);
  static const orangeBg  = Color(0xFFFFEDD5);

  // ── Signal dot ────────────────────────────────────────────────────────────

  /// Live-market pulse indicator.
  static const signal    = Color(0xFF00D18C);

  // ── Text ──────────────────────────────────────────────────────────────────

  static const textPrimary  = Color(0xFF0D1120); // near-black
  static const textSecond   = Color(0xFF475569); // mid-slate
  static const textMuted    = Color(0xFF94A3B8); // subdued
  static const textDisabled = Color(0xFFCBD5E1); // disabled
  static const onDark       = Color(0xFFF0F9FF); // text on dark surface
  static const onDarkSub    = Color(0xFF93C5FD); // secondary text on dark

  // ── Corner radii (design system) ─────────────────────────────────────────

  static const r10 = 10.0;
  static const r14 = 14.0;
  static const r16 = 16.0;
  static const r20 = 20.0;
  static const r24 = 24.0;

  // ── Helpers ───────────────────────────────────────────────────────────────

  static Color brandATint(double opacity) => brandA.withValues(alpha: opacity);
  static Color brandBTint(double opacity) => brandB.withValues(alpha: opacity);

  /// Tabular-figures TextStyle for P&L numerals and price columns.
  static TextStyle numeral({
    required double size,
    required FontWeight weight,
    required Color color,
    double letterSpacing = -0.4,
  }) => TextStyle(
    fontSize: size,
    fontWeight: weight,
    color: color,
    letterSpacing: letterSpacing,
    fontFeatures: const [FontFeature.tabularFigures()],
    height: 1.0,
  );

  // ── Legacy name aliases — keep old AuroraColors property names working ────
  // These allow every screen that hasn't been migrated to compile unchanged.

  /// Was AuroraColors.background — now mapped to AppColors.bg
  static const background    = bg;
  /// Was AuroraColors.card — same as surface
  static const card          = surface;
  /// Was AuroraColors.cardBorder — same as divider
  static const cardBorder    = divider;

  /// Was AuroraColors.violet — mapped to brandA
  static const violet        = brandA;
  /// Was AuroraColors.violetLight — mapped to brandALight
  static const violetLight   = brandALight;
  /// Was AuroraColors.pink — mapped to brandB
  static const pink          = brandB;
  /// Was AuroraColors.pinkLight — mapped to brandBLight
  static const pinkLight     = brandBLight;

  /// Was AuroraColors.gradientBrand
  static const gradientBrand         = gradBrand;
  /// Was AuroraColors.gradientBrandVertical
  static const gradientBrandVertical = gradBrandV;
  /// Was AuroraColors.gradientBorder — legacy subtle border tint
  static const gradientBorder = gradCardBorder;
  /// Was AuroraColors.gradientSurface
  static const gradientSurface = LinearGradient(
    colors: [Color(0xFFF5F9FF), Color(0xFFFFFFFF)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  /// Legacy tint helpers (kept for call-site compatibility)
  static Color violetTint(double opacity) => brandA.withValues(alpha: opacity);
  static Color pinkTint(double opacity)   => brandB.withValues(alpha: opacity);
}

// ── Backward-compat alias so existing screens that import AuroraColors ────────
// still compile without changes.  Remove when all screens are migrated.
typedef AuroraColors = AppColors;

// ═════════════════════════════════════════════════════════════════════════════
//  ThemeData
// ═════════════════════════════════════════════════════════════════════════════

final appTheme = ThemeData(
  brightness: Brightness.light,
  scaffoldBackgroundColor: AppColors.bg,
  colorScheme: const ColorScheme.light(
    primary:     AppColors.brandA,
    secondary:   AppColors.brandB,
    surface:     AppColors.surface,
    error:       AppColors.loss,
    onPrimary:   Colors.white,
    onSecondary: Colors.white,
    onSurface:   AppColors.textPrimary,
    onError:     Colors.white,
  ),
  appBarTheme: const AppBarTheme(
    backgroundColor:        AppColors.surface,
    foregroundColor:        AppColors.textPrimary,
    elevation:              0,
    scrolledUnderElevation: 0,
    systemOverlayStyle: SystemUiOverlayStyle(
      statusBarBrightness:               Brightness.light,
      statusBarIconBrightness:           Brightness.dark,
      systemNavigationBarColor:          AppColors.surface,
      systemNavigationBarIconBrightness: Brightness.dark,
    ),
  ),
  cardTheme: CardThemeData(
    color: AppColors.surface,
    elevation: 0,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppColors.r16),
      side: const BorderSide(color: AppColors.divider, width: 1),
    ),
  ),
  dividerColor: AppColors.divider,
  textTheme: const TextTheme(
    displayLarge:  TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w900),
    displayMedium: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w800),
    titleLarge:    TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w700, fontSize: 18),
    titleMedium:   TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w600, fontSize: 15),
    titleSmall:    TextStyle(color: AppColors.textSecond,  fontWeight: FontWeight.w600, fontSize: 13),
    bodyLarge:     TextStyle(color: AppColors.textPrimary, fontSize: 15),
    bodyMedium:    TextStyle(color: AppColors.textSecond,  fontSize: 13),
    bodySmall:     TextStyle(color: AppColors.textMuted,   fontSize: 11),
    labelLarge:    TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w700, fontSize: 14),
    labelSmall:    TextStyle(color: AppColors.textMuted,   fontWeight: FontWeight.w600, fontSize: 10, letterSpacing: 0.8),
  ),
  inputDecorationTheme: InputDecorationTheme(
    filled:    true,
    fillColor: AppColors.bg,
    hintStyle: const TextStyle(color: AppColors.textMuted),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppColors.r14),
      borderSide: const BorderSide(color: AppColors.divider),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppColors.r14),
      borderSide: const BorderSide(color: AppColors.divider),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppColors.r14),
      borderSide: const BorderSide(color: AppColors.brandA, width: 1.5),
    ),
  ),
  elevatedButtonTheme: ElevatedButtonThemeData(
    style: ElevatedButton.styleFrom(
      backgroundColor: AppColors.brandA,
      foregroundColor: Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppColors.r14)),
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 24),
      textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
    ),
  ),
  progressIndicatorTheme: const ProgressIndicatorThemeData(
    color: AppColors.brandA,
  ),
  iconTheme: const IconThemeData(color: AppColors.textSecond),
);

// Keep the old name so main.dart doesn't need changing.
final auroraTheme = appTheme;

// ═════════════════════════════════════════════════════════════════════════════
//  Reusable UI components
// ═════════════════════════════════════════════════════════════════════════════

/// White card with a 1.5-px brand gradient border and a colored glow.
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.borderRadius = AppColors.r20,
    this.glowColor,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final Color? glowColor;

  @override
  Widget build(BuildContext context) {
    final glow = glowColor ?? AppColors.brandA;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        gradient: AppColors.gradBrand,
      ),
      padding: const EdgeInsets.all(1.5),
      child: Container(
        padding: padding,
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(borderRadius - 1.5),
          boxShadow: [
            BoxShadow(
              color: glow.withValues(alpha: 0.12),
              blurRadius: 20,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: child,
      ),
    );
  }
}

/// Coloured pill badge.
class AppBadge extends StatelessWidget {
  const AppBadge({
    super.key,
    required this.label,
    this.color,
    this.textColor,
    this.small = false,
  });

  final String label;
  final Color? color;
  final Color? textColor;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final accent = color ?? AppColors.brandA;
    final fg = textColor ?? accent;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: small ? 6 : 10,
        vertical:   small ? 2 : 4,
      ),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: accent.withValues(alpha: 0.30), width: 1),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize:      small ? 9 : 11,
          fontWeight:    FontWeight.w800,
          color:         fg,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}

// Keep old names live so existing imports don't break.
typedef AuroraCard  = AppCard;
typedef AuroraBadge = AppBadge;

/// Animated blue-teal blob background used on full-page screens.
class AppBackground extends StatefulWidget {
  const AppBackground({super.key, this.child});
  final Widget? child;

  @override
  State<AppBackground> createState() => _AppBackgroundState();
}

class _AppBackgroundState extends State<AppBackground>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 18),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, __) {
        final t = _ctrl.value;
        return Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [AppColors.bg, Color.lerp(AppColors.bg, AppColors.surface2, 0.6)!],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: Stack(children: [
            // blue blob — top-left
            Positioned(
              top: -80 + t * 80,
              left: -60 + t * 30,
              child: _Blob(220, AppColors.brandA.withValues(alpha: 0.12)),
            ),
            // teal blob — bottom-right
            Positioned(
              bottom: -100 + t * 80,
              right: -60 - t * 20,
              child: _Blob(260, AppColors.brandB.withValues(alpha: 0.09)),
            ),
            // mid-blue blob
            Positioned(
              top: 220 - t * 60,
              right: -40 + t * 20,
              child: _Blob(160, AppColors.brandA.withValues(alpha: 0.07)),
            ),
            // soft amber accent
            Positioned(
              top: 60 + t * 30,
              right: 80 - t * 15,
              child: _Blob(110, AppColors.orange.withValues(alpha: 0.06)),
            ),
            if (widget.child != null) widget.child!,
          ]),
        );
      },
    );
  }

  static Widget _Blob(double size, Color color) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: color,
      boxShadow: [BoxShadow(color: color, blurRadius: size * 0.5)],
    ),
  );
}

// Keep old name live.
typedef AuroraBackground = AppBackground;
