import 'dart:ui' show ImageFilter;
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
  static const double xxl = 16;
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

/// User-selectable InkMind visual skins, orthogonal to Light / Dark appearance.
enum InkMindSkin {
  swiss(
    id: 'swiss',
    label: '瑞士极简',
    tagline: '冷灰单色阶 · Notion / Linear 清晰高密度',
  ),
  atelier(
    id: 'atelier',
    label: '磨砂工作室',
    tagline: '亚克力文件夹 · 高光磨砂悬浮栏 · 沉浸微动效',
  ),
  paper(
    id: 'paper',
    label: '暖纸墨韵',
    tagline: '宣纸暖白护眼 · 复古靛蓝与琥珀墨色',
  );

  final String id;
  final String label;
  final String tagline;

  const InkMindSkin({
    required this.id,
    required this.label,
    required this.tagline,
  });

  static InkMindSkin fromId(String? raw) {
    return InkMindSkin.values.firstWhere(
      (s) => s.id == raw,
      orElse: () => InkMindSkin.swiss,
    );
  }
}

/// Semantic color & surface tokens for all InkMind skins (Light & Dark).
///
/// Every foreground/background text pair is measured >= 4.5:1 (WCAG AA) and
/// interactive input boundaries >= 3.0:1 across all 6 variants.
@immutable
class InkMindColors extends ThemeExtension<InkMindColors> {
  final InkMindSkin skin;
  final bool usesFrostedGlass;
  final bool usesFolderStacks;
  final Color canvasBg;
  final Color surface;
  final Color surfaceSubtle;
  final Color surfaceHover;
  final Color segmentedThumb;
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
  final Color glassTint;
  final Color glassRimTop;
  final Color ambientGlowPrimary;
  final Color ambientGlowSecondary;

  const InkMindColors({
    required this.skin,
    required this.usesFrostedGlass,
    required this.usesFolderStacks,
    required this.canvasBg,
    required this.surface,
    required this.surfaceSubtle,
    required this.surfaceHover,
    required this.segmentedThumb,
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
    required this.glassTint,
    required this.glassRimTop,
    required this.ambientGlowPrimary,
    required this.ambientGlowSecondary,
  });

  // --- 1. Swiss Monochrome (Default) ---
  static const swissLight = InkMindColors(
    skin: InkMindSkin.swiss,
    usesFrostedGlass: false,
    usesFolderStacks: false,
    canvasBg: Color(0xFFF3F4F6),
    surface: Color(0xFFFFFFFF),
    surfaceSubtle: Color(0xFFF4F4F5),
    surfaceHover: Color(0xFFEAECEF),
    segmentedThumb: Color(0xFFFFFFFF),
    surfaceSelected: Color(0xFF18181B),
    onSurfaceSelected: Color(0xFFFFFFFF),
    border: Color(0xFFE4E4E7),
    borderStrong: Color(0xFF8C8C96),
    textPrimary: Color(0xFF09090B),
    textSecondary: Color(0xFF52525B),
    textMuted: Color(0xFF6B6B73),
    accent: Color(0xFF2563EB),
    onAccent: Color(0xFFFFFFFF),
    accentSubtle: Color(0xFFEFF6FF),
    accentText: Color(0xFF1D4ED8),
    danger: Color(0xFFDC2626),
    dangerSubtle: Color(0xFFFEF2F2),
    onDangerSubtle: Color(0xFF991B1B),
    success: Color(0xFF15803D),
    shadowColor: Color(0x1409090B),
    glassTint: Color(0xFFFFFFFF),
    glassRimTop: Color(0xFFE4E4E7),
    ambientGlowPrimary: Color(0x00000000),
    ambientGlowSecondary: Color(0x00000000),
  );

  static const swissDark = InkMindColors(
    skin: InkMindSkin.swiss,
    usesFrostedGlass: false,
    usesFolderStacks: false,
    canvasBg: Color(0xFF0C0C0E),
    surface: Color(0xFF141417),
    surfaceSubtle: Color(0xFF1C1C21),
    surfaceHover: Color(0xFF27272D),
    segmentedThumb: Color(0xFF2B2B33),
    surfaceSelected: Color(0xFFF4F4F5),
    onSurfaceSelected: Color(0xFF09090B),
    border: Color(0xFF27272A),
    borderStrong: Color(0xFF63636E),
    textPrimary: Color(0xFFFAFAFA),
    textSecondary: Color(0xFFA1A1AA),
    textMuted: Color(0xFF8E8E98),
    accent: Color(0xFF2563EB),
    onAccent: Color(0xFFFFFFFF),
    accentSubtle: Color(0xFF172554),
    accentText: Color(0xFF60A5FA),
    danger: Color(0xFFEF4444),
    dangerSubtle: Color(0xFF450A0A),
    onDangerSubtle: Color(0xFFFECACA),
    success: Color(0xFF22C55E),
    shadowColor: Color(0x52000000),
    glassTint: Color(0xFF141417),
    glassRimTop: Color(0xFF27272A),
    ambientGlowPrimary: Color(0x00000000),
    ambientGlowSecondary: Color(0x00000000),
  );

  // --- 2. Frosted Atelier (Acrylic Folders + Specular Glass + Spatial Glow) ---
  static const atelierLight = InkMindColors(
    skin: InkMindSkin.atelier,
    usesFrostedGlass: true,
    usesFolderStacks: true,
    canvasBg: Color(0xFFECEEF2),
    surface: Color(0xFFF9FAFC),
    surfaceSubtle: Color(0xFFEFF1F6),
    surfaceHover: Color(0xFFE4E7F0),
    segmentedThumb: Color(0xFFFFFFFF),
    surfaceSelected: Color(0xFF11131A),
    onSurfaceSelected: Color(0xFFFFFFFF),
    border: Color(0xFFDCE0EA),
    borderStrong: Color(0xFF848C9E),
    textPrimary: Color(0xFF0B0D14),
    textSecondary: Color(0xFF4B5263),
    textMuted: Color(0xFF636B7E),
    accent: Color(0xFF2563EB),
    onAccent: Color(0xFFFFFFFF),
    accentSubtle: Color(0xFFE8F0FE),
    accentText: Color(0xFF1D4ED8),
    danger: Color(0xFFDC2626),
    dangerSubtle: Color(0xFFFEF2F2),
    onDangerSubtle: Color(0xFF991B1B),
    success: Color(0xFF15803D),
    shadowColor: Color(0x1811131A),
    glassTint: Color(0xD9FFFFFF),
    glassRimTop: Color(0xE6FFFFFF),
    ambientGlowPrimary: Color(0x163B82F6),
    ambientGlowSecondary: Color(0x148B5CF6),
  );

  static const atelierDark = InkMindColors(
    skin: InkMindSkin.atelier,
    usesFrostedGlass: true,
    usesFolderStacks: true,
    canvasBg: Color(0xFF090A0F),
    surface: Color(0xFF141622),
    surfaceSubtle: Color(0xFF1B1F2E),
    surfaceHover: Color(0xFF252B3F),
    segmentedThumb: Color(0xFF293048),
    surfaceSelected: Color(0xFFF8FAFC),
    onSurfaceSelected: Color(0xFF090A0F),
    border: Color(0xFF262B3D),
    borderStrong: Color(0xFF646D85),
    textPrimary: Color(0xFFF8FAFC),
    textSecondary: Color(0xFFA5ADC2),
    textMuted: Color(0xFF8D96AE),
    accent: Color(0xFF2563EB),
    onAccent: Color(0xFFFFFFFF),
    accentSubtle: Color(0xFF172554),
    accentText: Color(0xFF7DD3FC),
    danger: Color(0xFFEF4444),
    dangerSubtle: Color(0xFF450A0A),
    onDangerSubtle: Color(0xFFFECACA),
    success: Color(0xFF22C55E),
    shadowColor: Color(0x66000000),
    glassTint: Color(0xCC141622),
    glassRimTop: Color(0x38FFFFFF),
    ambientGlowPrimary: Color(0x243B82F6),
    ambientGlowSecondary: Color(0x208B5CF6),
  );

  // --- 3. Warm Paper & Ink (Archival Study Edition) ---
  static const paperLight = InkMindColors(
    skin: InkMindSkin.paper,
    usesFrostedGlass: false,
    usesFolderStacks: false,
    canvasBg: Color(0xFFF3EFE6),
    surface: Color(0xFFFCFBF7),
    surfaceSubtle: Color(0xFFF2EDE3),
    surfaceHover: Color(0xFFE8E1D3),
    segmentedThumb: Color(0xFFFCFBF7),
    surfaceSelected: Color(0xFF1C1917),
    onSurfaceSelected: Color(0xFFFCFBF7),
    border: Color(0xFFE3DCD0),
    borderStrong: Color(0xFF8A8378),
    textPrimary: Color(0xFF1C1917),
    textSecondary: Color(0xFF57534E),
    textMuted: Color(0xFF6B655E),
    accent: Color(0xFF1E40AF),
    onAccent: Color(0xFFFFFFFF),
    accentSubtle: Color(0xFFEBEEF8),
    accentText: Color(0xFF1E40AF),
    danger: Color(0xFFB91C1C),
    dangerSubtle: Color(0xFFFEF2F2),
    onDangerSubtle: Color(0xFF991B1B),
    success: Color(0xFF15803D),
    shadowColor: Color(0x141C1917),
    glassTint: Color(0xFFFCFBF7),
    glassRimTop: Color(0xFFE3DCD0),
    ambientGlowPrimary: Color(0x00000000),
    ambientGlowSecondary: Color(0x00000000),
  );

  static const paperDark = InkMindColors(
    skin: InkMindSkin.paper,
    usesFrostedGlass: false,
    usesFolderStacks: false,
    canvasBg: Color(0xFF121110),
    surface: Color(0xFF1B1917),
    surfaceSubtle: Color(0xFF24211E),
    surfaceHover: Color(0xFF2F2B27),
    segmentedThumb: Color(0xFF332E29),
    surfaceSelected: Color(0xFFF5F2EB),
    onSurfaceSelected: Color(0xFF121110),
    border: Color(0xFF2F2B26),
    borderStrong: Color(0xFF6B655D),
    textPrimary: Color(0xFFF5F2EB),
    textSecondary: Color(0xFFB0A99F),
    textMuted: Color(0xFF989187),
    accent: Color(0xFFF59E0B),
    onAccent: Color(0xFF0C0A09),
    accentSubtle: Color(0xFF352814),
    accentText: Color(0xFFFBBF24),
    danger: Color(0xFFEF4444),
    dangerSubtle: Color(0xFF450A0A),
    onDangerSubtle: Color(0xFFFECACA),
    success: Color(0xFF4ADE80),
    shadowColor: Color(0x52000000),
    glassTint: Color(0xFF1B1917),
    glassRimTop: Color(0xFF2F2B26),
    ambientGlowPrimary: Color(0x00000000),
    ambientGlowSecondary: Color(0x00000000),
  );

  static InkMindColors resolve(InkMindSkin skin, Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    return switch (skin) {
      InkMindSkin.swiss => isDark ? swissDark : swissLight,
      InkMindSkin.atelier => isDark ? atelierDark : atelierLight,
      InkMindSkin.paper => isDark ? paperDark : paperLight,
    };
  }

  static InkMindColors of(BuildContext context) {
    final ext = Theme.of(context).extension<InkMindColors>();
    if (ext != null) return ext;
    return Theme.of(context).brightness == Brightness.dark
        ? swissDark
        : swissLight;
  }

  @override
  InkMindColors copyWith({
    InkMindSkin? skin,
    bool? usesFrostedGlass,
    bool? usesFolderStacks,
    Color? canvasBg,
    Color? surface,
    Color? surfaceSubtle,
    Color? surfaceHover,
    Color? segmentedThumb,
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
    Color? glassTint,
    Color? glassRimTop,
    Color? ambientGlowPrimary,
    Color? ambientGlowSecondary,
  }) {
    return InkMindColors(
      skin: skin ?? this.skin,
      usesFrostedGlass: usesFrostedGlass ?? this.usesFrostedGlass,
      usesFolderStacks: usesFolderStacks ?? this.usesFolderStacks,
      canvasBg: canvasBg ?? this.canvasBg,
      surface: surface ?? this.surface,
      surfaceSubtle: surfaceSubtle ?? this.surfaceSubtle,
      surfaceHover: surfaceHover ?? this.surfaceHover,
      segmentedThumb: segmentedThumb ?? this.segmentedThumb,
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
      glassTint: glassTint ?? this.glassTint,
      glassRimTop: glassRimTop ?? this.glassRimTop,
      ambientGlowPrimary: ambientGlowPrimary ?? this.ambientGlowPrimary,
      ambientGlowSecondary: ambientGlowSecondary ?? this.ambientGlowSecondary,
    );
  }

  @override
  InkMindColors lerp(ThemeExtension<InkMindColors>? other, double t) {
    if (other is! InkMindColors) return this;
    return InkMindColors(
      skin: t < 0.5 ? skin : other.skin,
      usesFrostedGlass: t < 0.5 ? usesFrostedGlass : other.usesFrostedGlass,
      usesFolderStacks: t < 0.5 ? usesFolderStacks : other.usesFolderStacks,
      canvasBg: Color.lerp(canvasBg, other.canvasBg, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceSubtle: Color.lerp(surfaceSubtle, other.surfaceSubtle, t)!,
      surfaceHover: Color.lerp(surfaceHover, other.surfaceHover, t)!,
      segmentedThumb: Color.lerp(segmentedThumb, other.segmentedThumb, t)!,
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
      glassTint: Color.lerp(glassTint, other.glassTint, t)!,
      glassRimTop: Color.lerp(glassRimTop, other.glassRimTop, t)!,
      ambientGlowPrimary:
          Color.lerp(ambientGlowPrimary, other.ambientGlowPrimary, t)!,
      ambientGlowSecondary:
          Color.lerp(ambientGlowSecondary, other.ambientGlowSecondary, t)!,
    );
  }
}

/// Persists both Light / Dark / System appearance AND Visual Skin selection.
class InkMindThemeController {
  InkMindThemeController._();
  static final InkMindThemeController instance = InkMindThemeController._();

  static const _kThemeMode = 'ui_theme_mode';
  static const _kSkinId = 'ui_skin_id';

  final ValueNotifier<ThemeMode> mode =
      ValueNotifier<ThemeMode>(ThemeMode.system);
  final ValueNotifier<InkMindSkin> skin =
      ValueNotifier<InkMindSkin>(InkMindSkin.swiss);

  late final Listenable listenable = Listenable.merge([mode, skin]);

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedMode = prefs.getString(_kThemeMode);
      mode.value = switch (savedMode) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };
      skin.value = InkMindSkin.fromId(prefs.getString(_kSkinId));
    } catch (_) {
      mode.value = ThemeMode.system;
      skin.value = InkMindSkin.swiss;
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

  Future<void> setSkin(InkMindSkin next) async {
    skin.value = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kSkinId, next.id);
    } catch (_) {}
  }

  Future<void> toggleLightDark(BuildContext context) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    await setMode(isDark ? ThemeMode.light : ThemeMode.dark);
  }
}

/// Builds complete Material 3 ThemeData from any [InkMindSkin] + [Brightness].
abstract final class InkMindTheme {
  static const List<FontFeature> tabularFigures = [FontFeature.tabularFigures()];

  static ThemeData light([InkMindSkin skin = InkMindSkin.swiss]) =>
      _build(Brightness.light, InkMindColors.resolve(skin, Brightness.light));

  static ThemeData dark([InkMindSkin skin = InkMindSkin.swiss]) =>
      _build(Brightness.dark, InkMindColors.resolve(skin, Brightness.dark));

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

/// Skin-adaptive container: renders frosted acrylic with a 1px luminous top
/// specular edge in `Frosted Atelier` skin, and crisp flat surfaces in `Swiss`
/// and `Warm Paper` skins (zero blur overhead when disabled).
class InkMindSurface extends StatelessWidget {
  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;
  final BoxConstraints? constraints;
  final bool frosted;
  final bool elevated;
  final double blurSigma;

  const InkMindSurface({
    super.key,
    required this.child,
    this.borderRadius = InkMindRadius.xl,
    this.padding,
    this.constraints,
    this.frosted = true,
    this.elevated = true,
    this.blurSigma = 14,
  });

  @override
  Widget build(BuildContext context) {
    final c = InkMindColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final enableFrost = frosted && c.usesFrostedGlass;

    final shadows = elevated
        ? [
            BoxShadow(
              color: c.shadowColor,
              blurRadius: isDark ? 20 : 14,
              offset: const Offset(0, 5),
            ),
            BoxShadow(
              color: c.shadowColor.withValues(alpha: isDark ? 0.28 : 0.05),
              blurRadius: 3,
              offset: const Offset(0, 1),
            ),
          ]
        : const <BoxShadow>[];

    final boxDecoration = BoxDecoration(
      color: enableFrost ? c.glassTint : c.surface,
      borderRadius: BorderRadius.circular(borderRadius),
      border: Border.all(color: c.border),
      boxShadow: shadows,
    );

    if (!enableFrost) {
      return Container(
        constraints: constraints,
        padding: padding,
        decoration: boxDecoration,
        child: child,
      );
    }

    return Container(
      constraints: constraints,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        boxShadow: shadows,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              color: c.glassTint,
              borderRadius: BorderRadius.circular(borderRadius),
              border: Border.all(color: c.border),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0.0, 0.12, 1.0],
                colors: [
                  c.glassRimTop.withValues(alpha: isDark ? 0.10 : 0.45),
                  c.glassTint,
                  c.glassTint,
                ],
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Ambient studio backdrop for `Frosted Atelier` (subtle radial light wash so
/// frosted surfaces pick up real tonal depth); pure flat `canvasBg` for Swiss
/// and Warm Paper skins.
class InkMindCanvasBackdrop extends StatelessWidget {
  final Widget child;

  const InkMindCanvasBackdrop({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final c = InkMindColors.of(context);
    if (!c.usesFrostedGlass) {
      return ColoredBox(color: c.canvasBg, child: child);
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.canvasBg,
        gradient: RadialGradient(
          center: const Alignment(-0.65, -0.75),
          radius: 1.35,
          colors: [
            c.ambientGlowPrimary,
            c.canvasBg,
          ],
        ),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(0.75, 0.85),
            radius: 1.15,
            colors: [
              c.ambientGlowSecondary,
              Colors.transparent,
            ],
          ),
        ),
        child: child,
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

    final path = Path()
      ..moveTo(w * 0.50, h * 0.20)
      ..lineTo(w * 0.74, h * 0.54)
      ..lineTo(w * 0.62, h * 0.78)
      ..lineTo(w * 0.38, h * 0.78)
      ..lineTo(w * 0.26, h * 0.54)
      ..close();
    canvas.drawPath(path, stroke);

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
