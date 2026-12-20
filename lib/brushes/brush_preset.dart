import 'package:material_ui/material_ui.dart';

enum BrushCategory {
  inking('书写与勾线', Icons.edit_outlined),
  sketching('素描与质感', Icons.brush_outlined),
  painting('绘画与湿媒', Icons.water_drop_outlined),
  effects('特效与点缀', Icons.auto_awesome_outlined);

  final String label;
  final IconData icon;

  const BrushCategory(this.label, this.icon);
}

enum BrushRenderMode {
  /// Crisp variable-width polygon ribbon via `perfect_freehand`.
  vectorRibbon,

  /// Angled flat-chisel marker/calligraphy ribbon with layered opacity.
  chiselMarker,

  /// Procedural textured alpha-mask stamp dabs along arc-length (Procreate-style).
  texturedStamp,

  /// Translucent pigment wash with wet darkened boundary & soft inner bleed.
  watercolorWash,

  /// Luminous outer gaussian glow + bright core stroke.
  neonGlow,

  /// Multi-particle deterministic artistic splatter / stipple spray.
  inkSplatter,
}

enum BrushTipKind {
  graphite6b,
  charcoal,
  softAirbrush,
  oilBristle,
  watercolorDab,
  splatterDrop,
}

/// Complete Procreate-inspired brush preset specification.
@immutable
class BrushPreset {
  final String id;
  final String name;
  final String subtitle;
  final BrushCategory category;
  final BrushRenderMode renderMode;
  final BrushTipKind? tipKind;
  final double defaultWidthRatio;
  final double minWidthRatio;
  final double maxWidthRatio;
  final double defaultOpacity;

  /// Vector ribbon dynamics (`perfect_freehand`).
  final double thinning;
  final double smoothing;
  final double streamline;
  final bool taperEnds;

  /// Stamp engine parameters (fraction of brush diameter).
  final double spacing;
  final double scatter;
  final double sizeJitter;
  final double opacityFlow;
  final double grainIntensity;
  final bool followStrokeAngle;
  final bool randomRotation;
  final bool multiplyBlend;

  const BrushPreset({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.category,
    required this.renderMode,
    this.tipKind,
    required this.defaultWidthRatio,
    this.minWidthRatio = 0.0012,
    this.maxWidthRatio = 0.045,
    this.defaultOpacity = 1.0,
    this.thinning = 0.55,
    this.smoothing = 0.58,
    this.streamline = 0.45,
    this.taperEnds = false,
    this.spacing = 0.16,
    this.scatter = 0.0,
    this.sizeJitter = 0.0,
    this.opacityFlow = 0.65,
    this.grainIntensity = 0.5,
    this.followStrokeAngle = false,
    this.randomRotation = false,
    this.multiplyBlend = false,
  });

  bool get isHighlighter => id == 'highlighter';
}

/// Curated 12-brush Procreate-inspired studio catalog.
abstract final class BrushCatalog {
  static const List<BrushPreset> presets = [
    // --- 1. Inking (书写与勾线) ---
    BrushPreset(
      id: 'technical_pen',
      name: '精工钢笔',
      subtitle: '日常笔记与数学推导，压感细腻流畅',
      category: BrushCategory.inking,
      renderMode: BrushRenderMode.vectorRibbon,
      defaultWidthRatio: 0.0038,
      minWidthRatio: 0.0012,
      maxWidthRatio: 0.018,
      defaultOpacity: 1.0,
      thinning: 0.58,
      smoothing: 0.60,
      streamline: 0.48,
    ),
    BrushPreset(
      id: 'monoline_fineliner',
      name: '极细针管笔',
      subtitle: '等宽制图线稿，适合电路图与几何辅助线',
      category: BrushCategory.inking,
      renderMode: BrushRenderMode.vectorRibbon,
      defaultWidthRatio: 0.0028,
      minWidthRatio: 0.0010,
      maxWidthRatio: 0.014,
      defaultOpacity: 1.0,
      thinning: 0.06,
      smoothing: 0.65,
      streamline: 0.55,
    ),
    BrushPreset(
      id: 'calligraphy_brush',
      name: '书法毛笔',
      subtitle: '强压感提按笔锋，适合中英文手写标题',
      category: BrushCategory.inking,
      renderMode: BrushRenderMode.vectorRibbon,
      defaultWidthRatio: 0.0075,
      minWidthRatio: 0.0020,
      maxWidthRatio: 0.028,
      defaultOpacity: 1.0,
      thinning: 0.84,
      smoothing: 0.55,
      streamline: 0.58,
      taperEnds: true,
    ),
    BrushPreset(
      id: 'highlighter',
      name: '防遮挡荧光笔',
      subtitle: '半透叠色高亮，不遮挡 PDF 正文文字',
      category: BrushCategory.inking,
      renderMode: BrushRenderMode.chiselMarker,
      defaultWidthRatio: 0.018,
      minWidthRatio: 0.008,
      maxWidthRatio: 0.042,
      defaultOpacity: 0.36,
      thinning: 0.0,
      smoothing: 0.50,
      streamline: 0.40,
      multiplyBlend: true,
    ),

    // --- 2. Sketching (素描与质感) ---
    BrushPreset(
      id: 'pencil_6b',
      name: '6B 素描铅笔',
      subtitle: '纸纹颗粒石墨触感，轻重压感层次丰富',
      category: BrushCategory.sketching,
      renderMode: BrushRenderMode.texturedStamp,
      tipKind: BrushTipKind.graphite6b,
      defaultWidthRatio: 0.0072,
      minWidthRatio: 0.0022,
      maxWidthRatio: 0.028,
      defaultOpacity: 0.88,
      thinning: 0.45,
      streamline: 0.35,
      spacing: 0.14,
      scatter: 0.06,
      sizeJitter: 0.08,
      opacityFlow: 0.52,
      grainIntensity: 0.85,
      randomRotation: true,
    ),
    BrushPreset(
      id: 'charcoal_stick',
      name: '粗颗粒炭笔',
      subtitle: '干涩飞白颗粒边缘，适合速写与阴影铺调',
      category: BrushCategory.sketching,
      renderMode: BrushRenderMode.texturedStamp,
      tipKind: BrushTipKind.charcoal,
      defaultWidthRatio: 0.015,
      minWidthRatio: 0.005,
      maxWidthRatio: 0.045,
      defaultOpacity: 0.82,
      thinning: 0.50,
      streamline: 0.30,
      spacing: 0.17,
      scatter: 0.14,
      sizeJitter: 0.16,
      opacityFlow: 0.46,
      grainIntensity: 0.95,
      randomRotation: true,
    ),
    BrushPreset(
      id: 'chisel_marker',
      name: '平头马克笔',
      subtitle: '建筑手绘与产品草图，叠涂自然加深',
      category: BrushCategory.sketching,
      renderMode: BrushRenderMode.chiselMarker,
      defaultWidthRatio: 0.014,
      minWidthRatio: 0.005,
      maxWidthRatio: 0.038,
      defaultOpacity: 0.72,
      thinning: 0.12,
      smoothing: 0.52,
      streamline: 0.42,
      multiplyBlend: true,
    ),

    // --- 3. Painting (绘画与湿媒) ---
    BrushPreset(
      id: 'oil_bristle',
      name: '鬃毛油画笔',
      subtitle: '顺笔向多簇刷毛肌理，厚涂笔触质感',
      category: BrushCategory.painting,
      renderMode: BrushRenderMode.texturedStamp,
      tipKind: BrushTipKind.oilBristle,
      defaultWidthRatio: 0.018,
      minWidthRatio: 0.005,
      maxWidthRatio: 0.048,
      defaultOpacity: 0.90,
      thinning: 0.42,
      streamline: 0.44,
      spacing: 0.11,
      scatter: 0.02,
      sizeJitter: 0.05,
      opacityFlow: 0.62,
      grainIntensity: 0.65,
      followStrokeAngle: true,
    ),
    BrushPreset(
      id: 'watercolor_wash',
      name: '水彩湿画笔',
      subtitle: '半透水渍晕染与湿边色素沉淀质感',
      category: BrushCategory.painting,
      renderMode: BrushRenderMode.watercolorWash,
      tipKind: BrushTipKind.watercolorDab,
      defaultWidthRatio: 0.024,
      minWidthRatio: 0.008,
      maxWidthRatio: 0.055,
      defaultOpacity: 0.48,
      thinning: 0.35,
      streamline: 0.50,
      spacing: 0.18,
      scatter: 0.05,
      sizeJitter: 0.12,
      opacityFlow: 0.34,
      grainIntensity: 0.75,
      randomRotation: true,
      multiplyBlend: true,
    ),
    BrushPreset(
      id: 'soft_airbrush',
      name: '柔边喷枪',
      subtitle: '高斯柔和羽化过渡，适合光影与渐变着色',
      category: BrushCategory.painting,
      renderMode: BrushRenderMode.texturedStamp,
      tipKind: BrushTipKind.softAirbrush,
      defaultWidthRatio: 0.028,
      minWidthRatio: 0.008,
      maxWidthRatio: 0.065,
      defaultOpacity: 0.55,
      thinning: 0.25,
      streamline: 0.45,
      spacing: 0.14,
      scatter: 0.0,
      sizeJitter: 0.0,
      opacityFlow: 0.22,
      grainIntensity: 0.0,
    ),

    // --- 4. Effects (特效与点缀) ---
    BrushPreset(
      id: 'neon_glow',
      name: '霓虹光晕笔',
      subtitle: '外圈柔光辉映 + 高亮笔芯，暗夜批注神器',
      category: BrushCategory.effects,
      renderMode: BrushRenderMode.neonGlow,
      defaultWidthRatio: 0.0055,
      minWidthRatio: 0.002,
      maxWidthRatio: 0.022,
      defaultOpacity: 1.0,
      thinning: 0.35,
      smoothing: 0.62,
      streamline: 0.52,
    ),
    BrushPreset(
      id: 'ink_splatter',
      name: '墨点喷雾',
      subtitle: '有机飞墨与星点散射，插画与重点氛围点缀',
      category: BrushCategory.effects,
      renderMode: BrushRenderMode.inkSplatter,
      tipKind: BrushTipKind.splatterDrop,
      defaultWidthRatio: 0.022,
      minWidthRatio: 0.008,
      maxWidthRatio: 0.055,
      defaultOpacity: 0.85,
      thinning: 0.30,
      streamline: 0.30,
      spacing: 0.42,
      scatter: 0.85,
      sizeJitter: 0.65,
      opacityFlow: 0.75,
      grainIntensity: 0.4,
      randomRotation: true,
    ),
  ];

  static final Map<String, BrushPreset> _byId = {
    for (final p in presets) p.id: p,
  };

  static BrushPreset byId(String id) =>
      _byId[id] ?? presets.first;

  static List<BrushPreset> byCategory(BrushCategory category) =>
      presets.where((p) => p.category == category).toList();
}

/// Active customizable brush configuration (live Brush Studio parameters).
@immutable
class ActiveBrushSettings {
  final String brushId;
  final double widthRatio;
  final double opacity;
  final double thinning;
  final double streamline;
  final double grain;

  const ActiveBrushSettings({
    required this.brushId,
    required this.widthRatio,
    required this.opacity,
    required this.thinning,
    required this.streamline,
    required this.grain,
  });

  factory ActiveBrushSettings.fromPreset(BrushPreset preset) {
    return ActiveBrushSettings(
      brushId: preset.id,
      widthRatio: preset.defaultWidthRatio,
      opacity: preset.defaultOpacity,
      thinning: preset.thinning,
      streamline: preset.streamline,
      grain: preset.grainIntensity,
    );
  }

  BrushPreset get preset => BrushCatalog.byId(brushId);

  ActiveBrushSettings copyWith({
    String? brushId,
    double? widthRatio,
    double? opacity,
    double? thinning,
    double? streamline,
    double? grain,
  }) {
    return ActiveBrushSettings(
      brushId: brushId ?? this.brushId,
      widthRatio: widthRatio ?? this.widthRatio,
      opacity: opacity ?? this.opacity,
      thinning: thinning ?? this.thinning,
      streamline: streamline ?? this.streamline,
      grain: grain ?? this.grain,
    );
  }
}
