import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Semantic spacing scale (strict 4/8dp rhythm).
abstract final class InkMindSpace {
  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 20;
  static const double xl = 24;
  static const double xxl = 32;
}

/// Concentric radius tokens (outer = inner + padding).
abstract final class InkMindRadius {
  static const double sm = 6;
  static const double md = 8;
  static const double lg = 10;
  static const double xl = 12;
  static const double pill = 999;
}

/// Context-aware motion durations (respecting reduced-motion preference).
abstract final class InkMindMotion {
  static const Duration fast = Duration(milliseconds: 120);
  static const Duration standard = Duration(milliseconds: 180);
  static const Duration panel = Duration(milliseconds: 240);
  static const Curve easeOut = Cubic(0.2, 0.0, 0.0, 1.0);

  static Duration resolve(BuildContext context, Duration normal) {
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return disable ? Duration.zero : normal;
  }
}

/// Swiss Cool-Gray Minimalist (Notion / Linear inspired) semantic color tokens.
///
/// Every foreground/background text pair is measured >= 4.5:1 (WCAG AA) in both
/// light and dark themes; interactive input borders are measured >= 3.0:1.
@immutable
class InkMindColors extends ThemeExtension<InkMindColors> {
  final Color canvasBg;
  final Color surface;
  final Color surfaceSubtle;
  final Color surfaceHover;
  final Color surfaceSelected;
  final Color onSurfaceSelected;
  final Color border;
  final Color borderStrong;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color accent;
  final Color onAccent;
  final Color accentSubtle;
  final Color accentText;
  final Color danger;
  final Color dangerSubtle;
  final Color onDangerSubtle;
  final Color success;
  final Color shadowColor;

  const InkMindColors({
    required this.canvasBg,
    required this.surface,
    required this.surfaceSubtle,
    required this.surfaceHover,
    required this.surfaceSelected,
    required this.onSurfaceSelected,
    required this.border,
    required this.borderStrong,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.accent,
    required this.onAccent,
    required this.accentSubtle,
    required this.accentText,
    required this.danger,
    required this.dangerSubtle,
    required this.onDangerSubtle,
    required this.success,
    required this.shadowColor,
  });

  static const light = InkMindColors(
    canvasBg: Color(0xFFF3F4F6), // Cool slate-100 workspace backdrop
    surface: Color(0xFFFFFFFF), // Crisp white cards, chrome & sidebar
    surfaceSubtle: Color(0xFFF4F4F5), // Zinc-100 segmented tracks & pills
    surfaceHover: Color(0xFFEAECEF), // Subtle cool-gray hover
    surfaceSelected: Color(0xFF18181B), // Zinc-900 ink black active pill
    onSurfaceSelected: Color(0xFFFFFFFF), // 17.7:1 on surfaceSelected
    border: Color(0xFFE4E4E7), // Crisp 1px structural hairline
    borderStrong: Color(0xFF8C8C96), // 3.37:1 interactive input edge
    textPrimary: Color(0xFF09090B), // 19.9:1 on white
    textSecondary: Color(0xFF52525B), // 7.73:1 on white
    textMuted: Color(0xFF6B6B73), // 5.28:1 on white
    accent: Color(0xFF2563EB), // Single purposeful cobalt accent (5.17:1)
    onAccent: Color(0xFFFFFFFF),
    accentSubtle: Color(0xFFEFF6FF),
    accentText: Color(0xFF1D4ED8), // 6.7:1 on white
    danger: Color(0xFFDC2626),
    dangerSubtle: Color(0xFFFEF2F2),
    onDangerSubtle: Color(0xFF991B1B),
    success: Color(0xFF15803D),
    shadowColor: Color(0x1409090B),
  );

  static const dark = InkMindColors(
    canvasBg: Color(0xFF0C0C0E), // Deep obsidian workspace backdrop
    surface: Color(0xFF141417), // Elevated panel & card surface
    surfaceSubtle: Color(0xFF1C1C21), // Segmented tracks & subtle chips
    surfaceHover: Color(0xFF27272D), // Hover fill
    surfaceSelected: Color(0xFFF4F4F5), // Crisp light ink pill in dark mode
    onSurfaceSelected: Color(0xFF09090B), // 18.1:1 on surfaceSelected
    border: Color(0xFF27272A), // Hairline separator
    borderStrong: Color(0xFF63636E), // 3.15:1 interactive input edge
    textPrimary: Color(0xFFFAFAFA), // 17.6:1 on surface
    textSecondary: Color(0xFFA1A1AA), // 7.17:1 on surface
    textMuted: Color(0xFF8E8E98), // 5.67:1 on surface
    accent: Color(0xFF2563EB), // 5.17:1 with white text
    onAccent: Color(0xFFFFFFFF),
    accentSubtle: Color(0xFF172554),
    accentText: Color(0xFF60A5FA), // 7.23:1 on surface
    danger: Color(0xFFEF4444),
    dangerSubtle: Color(0xFF450A0A),
    onDangerSubtle: Color(0xFFFECACA),
    success: Color(0xFF22C55E),
    shadowColor: Color(0x52000000),
  );

  static InkMindColors of(BuildContext context) {
    final ext = Theme.of(context).extension<InkMindColors>();
    if (ext != null) return ext;
    return Theme.of(context).brightness == Brightness.dark ? dark : light;
  }

  @override
  InkMindColors copyWith({
    Color? canvasBg,
    Color? surface,
    Color? surfaceSubtle,
    Color? surfaceHover,
    Color? surfaceSelected,
    Color? onSurfaceSelected,
    Color? border,
    Color? borderStrong,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? accent,
    Color? onAccent,
    Color? accentSubtle,
    Color? accentText,
    Color? danger,
    Color? dangerSubtle,
    Color? onDangerSubtle,
    Color? success,
    Color? shadowColor,
  }) {
    return InkMindColors(
      canvasBg: canvasBg ?? this.canvasBg,
      surface: surface ?? this.surface,
      surfaceSubtle: surfaceSubtle ?? this.surfaceSubtle,
      surfaceHover: surfaceHover ?? this.surfaceHover,
      surfaceSelected: surfaceSelected ?? this.surfaceSelected,
      onSurfaceSelected: onSurfaceSelected ?? this.onSurfaceSelected,
      border: border ?? this.border,
      borderStrong: borderStrong ?? this.borderStrong,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      accent: accent ?? this.accent,
      onAccent: onAccent ?? this.onAccent,
      accentSubtle: accentSubtle ?? this.accentSubtle,
      accentText: accentText ?? this.accentText,
      danger: danger ?? this.danger,
      dangerSubtle: dangerSubtle ?? this.dangerSubtle,
      onDangerSubtle: onDangerSubtle ?? this.onDangerSubtle,
      success: success ?? this.success,
      shadowColor: shadowColor ?? this.shadowColor,
    );
  }

  @override
  InkMindColors lerp(ThemeExtension<InkMindColors>? other, double t) {
    if (other is! InkMindColors) return this;
    return InkMindColors(
      canvasBg: Color.lerp(canvasBg, other.canvasBg, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceSubtle: Color.lerp(surfaceSubtle, other.surfaceSubtle, t)!,
      surfaceHover: Color.lerp(surfaceHover, other.surfaceHover, t)!,
      surfaceSelected: Color.lerp(surfaceSelected, other.surfaceSelected, t)!,
      onSurfaceSelected:
          Color.lerp(onSurfaceSelected, other.onSurfaceSelected, t)!,
      border: Color.lerp(border, other.border, t)!,
      borderStrong: Color.lerp(borderStrong, other.borderStrong, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      accentSubtle: Color.lerp(accentSubtle, other.accentSubtle, t)!,
      accentText: Color.lerp(accentText, other.accentText, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      dangerSubtle: Color.lerp(dangerSubtle, other.dangerSubtle, t)!,
      onDangerSubtle: Color.lerp(onDangerSubtle, other.onDangerSubtle, t)!,
      success: Color.lerp(success, other.success, t)!,
      shadowColor: Color.lerp(shadowColor, other.shadowColor, t)!,
    );
  }
}

/// Persists Light / Dark / System theme preference.
class InkMindThemeController {
  InkMindThemeController._();
  static final InkMindThemeController instance = InkMindThemeController._();

  static const _kThemeMode = 'ui_theme_mode';

  final ValueNotifier<ThemeMode> mode = ValueNotifier<ThemeMode>(ThemeMode.system);

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_kThemeMode);
      mode.value = switch (saved) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };
    } catch (_) {
      mode.value = ThemeMode.system;
    }
  }

  Future<void> setMode(ThemeMode next) async {
    mode.value = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = switch (next) {
        ThemeMode.light => 'light',
        ThemeMode.dark => 'dark',
        ThemeMode.system => 'system',
      };
      await prefs.setString(_kThemeMode, raw);
    } catch (_) {}
  }

  Future<void> toggleLightDark(BuildContext context) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    await setMode(isDark ? ThemeMode.light : ThemeMode.dark);
  }
}

/// Builds the complete Swiss Cool-Gray Minimalist light & dark ThemeData.
abstract final class InkMindTheme {
  static const List<FontFeature> tabularFigures = [FontFeature.tabularFigures()];

  static ThemeData light() => _build(Brightness.light, InkMindColors.light);
  static ThemeData dark() => _build(Brightness.dark, InkMindColors.dark);

  static ThemeData _build(Brightness brightness, InkMindColors c) {
    final isDark = brightness == Brightness.dark;
    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: c.accent,
      onPrimary: c.onAccent,
      primaryContainer: c.accentSubtle,
      onPrimaryContainer: c.accentText,
      secondary: c.surfaceSelected,
      onSecondary: c.onSurfaceSelected,
      secondaryContainer: c.surfaceSubtle,
      onSecondaryContainer: c.textPrimary,
      tertiary: c.textSecondary,
      onTertiary: c.surface,
      error: c.danger,
      onError: Colors.white,
      errorContainer: c.dangerSubtle,
      onErrorContainer: c.onDangerSubtle,
      surface: c.surface,
      onSurface: c.textPrimary,
      surfaceContainerLowest: c.surface,
      surfaceContainerLow: c.surfaceSubtle,
      surfaceContainer: c.surfaceSubtle,
      surfaceContainerHigh: c.surfaceHover,
      surfaceContainerHighest: c.surfaceHover,
      onSurfaceVariant: c.textSecondary,
      outline: c.borderStrong,
      outlineVariant: c.border,
      shadow: c.shadowColor,
      scrim: const Color(0x66000000),
      inverseSurface: c.surfaceSelected,
      onInverseSurface: c.onSurfaceSelected,
      inversePrimary: c.accentText,
    );

    final baseTextTheme = ThemeData(brightness: brightness).textTheme;
    final textTheme = baseTextTheme.copyWith(
      headlineSmall: TextStyle(
        fontSize: 20,
        height: 1.25,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.3,
        color: c.textPrimary,
      ),
      titleMedium: TextStyle(
        fontSize: 15,
        height: 1.3,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.15,
        color: c.textPrimary,
      ),
      titleSmall: TextStyle(
        fontSize: 13.5,
        height: 1.3,
        fontWeight: FontWeight.w600,
        color: c.textPrimary,
      ),
      bodyMedium: TextStyle(
        fontSize: 13.5,
        height: 1.5,
        fontWeight: FontWeight.w400,
        color: c.textPrimary,
      ),
      bodySmall: TextStyle(
        fontSize: 12.5,
        height: 1.45,
        fontWeight: FontWeight.w400,
        color: c.textSecondary,
      ),
      labelMedium: TextStyle(
        fontSize: 12,
        height: 1.2,
        fontWeight: FontWeight.w500,
        color: c.textSecondary,
      ),
      labelSmall: TextStyle(
        fontSize: 11.5,
        height: 1.2,
        fontWeight: FontWeight.w500,
        color: c.textMuted,
      ),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: c.canvasBg,
      canvasColor: c.surface,
      cardColor: c.surface,
      dividerColor: c.border,
      textTheme: textTheme,
      extensions: [c],
      splashFactory: NoSplash.splashFactory,
      highlightColor: c.surfaceHover,
      hoverColor: c.surfaceHover,
      dividerTheme: DividerThemeData(
        color: c.border,
        thickness: 1,
        space: 1,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: c.surface,
        foregroundColor: c.textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        toolbarHeight: 48,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        elevation: isDark ? 12 : 8,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(InkMindRadius.xl),
          side: BorderSide(color: c.border),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: c.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 6,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(InkMindRadius.lg),
          side: BorderSide(color: c.border),
        ),
        textStyle: TextStyle(
          fontSize: 13,
          color: c.textPrimary,
          fontWeight: FontWeight.w400,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(InkMindRadius.xl),
          ),
          side: BorderSide(color: c.border),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: c.surfaceSelected,
        contentTextStyle: TextStyle(
          fontSize: 13,
          color: c.onSurfaceSelected,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(InkMindRadius.md),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 450),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        textStyle: TextStyle(
          fontSize: 12,
          color: c.onSurfaceSelected,
          fontWeight: FontWeight.w500,
        ),
        decoration: BoxDecoration(
          color: c.surfaceSelected,
          borderRadius: BorderRadius.circular(InkMindRadius.sm),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: c.accent,
          foregroundColor: c.onAccent,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          minimumSize: const Size(0, 36),
          textStyle: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(InkMindRadius.md),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: c.textPrimary,
          backgroundColor: c.surface,
          side: BorderSide(color: c.border),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          minimumSize: const Size(0, 36),
          textStyle: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(InkMindRadius.md),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: c.textSecondary,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          minimumSize: const Size(0, 36),
          textStyle: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(InkMindRadius.md),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.surface,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        hintStyle: TextStyle(fontSize: 13, color: c.textMuted),
        labelStyle: TextStyle(fontSize: 13, color: c.textSecondary),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(InkMindRadius.md),
          borderSide: BorderSide(color: c.borderStrong),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(InkMindRadius.md),
          borderSide: BorderSide(color: c.borderStrong),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(InkMindRadius.md),
          borderSide: BorderSide(color: c.accent, width: 1.5),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: c.textSecondary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(InkMindRadius.md),
          ),
        ),
      ),
    );
  }
}

/// Minimal geometric Swiss nib mark for the InkMind brand.
class InkMindBrandMark extends StatelessWidget {
  final double size;

  const InkMindBrandMark({super.key, this.size = 24});

  @override
  Widget build(BuildContext context) {
    final c = InkMindColors.of(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: c.surfaceSelected,
        borderRadius: BorderRadius.circular(size * 0.28),
      ),
      child: CustomPaint(
        painter: _NibMarkPainter(color: c.onSurfaceSelected),
      ),
    );
  }
}

class _NibMarkPainter extends CustomPainter {
  final Color color;

  const _NibMarkPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.085
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // Minimal geometric fountain-pen nib outline
    final path = Path()
      ..moveTo(w * 0.50, h * 0.20)
      ..lineTo(w * 0.74, h * 0.54)
      ..lineTo(w * 0.62, h * 0.78)
      ..lineTo(w * 0.38, h * 0.78)
      ..lineTo(w * 0.26, h * 0.54)
      ..close();
    canvas.drawPath(path, stroke);

    // Center slit + vent hole
    canvas.drawLine(
      Offset(w * 0.50, h * 0.20),
      Offset(w * 0.50, h * 0.52),
      stroke,
    );
    canvas.drawCircle(
      Offset(w * 0.50, h * 0.56),
      w * 0.06,
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(covariant _NibMarkPainter oldDelegate) =>
      oldDelegate.color != color;
}
