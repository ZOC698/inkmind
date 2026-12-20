import 'dart:convert';
import 'package:material_ui/material_ui.dart';

enum InkTool {
  pan,
  pen,
  highlighter,
  eraser,
}

enum EraserMode {
  wholeStroke('整笔擦除'),
  partial('局部擦除'),
  highlighterOnly('只擦荧光笔');

  final String label;
  const EraserMode(this.label);
}

/// A single point stored in normalized page coordinates [0.0, 1.0]
/// so strokes align identically across Windows, Android, and iPad DPIs.
class NormalizedPoint {
  final double x;
  final double y;
  final double pressure;

  const NormalizedPoint({
    required this.x,
    required this.y,
    this.pressure = 0.5,
  });

  Map<String, dynamic> toJson() => {
        'x': x,
        'y': y,
        'p': pressure,
      };

  factory NormalizedPoint.fromJson(Map<String, dynamic> json) {
    return NormalizedPoint(
      x: (json['x'] as num).toDouble(),
      y: (json['y'] as num).toDouble(),
      pressure: (json['p'] as num?)?.toDouble() ?? 0.5,
    );
  }
}

class InkStroke {
  final String id;
  final InkTool tool;
  final String brushId;
  final int colorValue;
  final double widthRatio; // Relative to page width (e.g. 0.004)
  final double opacity; // 0.05..1.0
  final double? thinningOverride;
  final double? streamlineOverride;
  final double? grainOverride;
  final List<NormalizedPoint> points;
  final bool isStylus;

  const InkStroke({
    required this.id,
    required this.tool,
    String? brushId,
    required this.colorValue,
    required this.widthRatio,
    this.opacity = 1.0,
    this.thinningOverride,
    this.streamlineOverride,
    this.grainOverride,
    required this.points,
    this.isStylus = false,
  }) : brushId = brushId ??
            (tool == InkTool.highlighter ? 'highlighter' : 'technical_pen');

  Color get color => Color(colorValue);

  InkStroke copyWith({
    String? id,
    InkTool? tool,
    String? brushId,
    int? colorValue,
    double? widthRatio,
    double? opacity,
    double? thinningOverride,
    double? streamlineOverride,
    double? grainOverride,
    List<NormalizedPoint>? points,
    bool? isStylus,
  }) {
    return InkStroke(
      id: id ?? this.id,
      tool: tool ?? this.tool,
      brushId: brushId ?? this.brushId,
      colorValue: colorValue ?? this.colorValue,
      widthRatio: widthRatio ?? this.widthRatio,
      opacity: opacity ?? this.opacity,
      thinningOverride: thinningOverride ?? this.thinningOverride,
      streamlineOverride: streamlineOverride ?? this.streamlineOverride,
      grainOverride: grainOverride ?? this.grainOverride,
      points: points ?? this.points,
      isStylus: isStylus ?? this.isStylus,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'tool': tool.name,
        'brushId': brushId,
        'color': colorValue,
        'widthRatio': widthRatio,
        if ((opacity - 1.0).abs() > 0.001) 'opacity': opacity,
        if (thinningOverride != null) 'thinning': thinningOverride,
        if (streamlineOverride != null) 'streamline': streamlineOverride,
        if (grainOverride != null) 'grain': grainOverride,
        'isStylus': isStylus,
        'points': points.map((p) => p.toJson()).toList(),
      };

  factory InkStroke.fromJson(Map<String, dynamic> json) {
    final toolName = json['tool'] as String? ?? 'pen';
    final tool = InkTool.values.firstWhere(
      (e) => e.name == toolName,
      orElse: () => InkTool.pen,
    );
    final rawBrushId = json['brushId'] as String?;
    final brushId = (rawBrushId != null && rawBrushId.isNotEmpty)
        ? rawBrushId
        : (tool == InkTool.highlighter ? 'highlighter' : 'technical_pen');

    return InkStroke(
      id: json['id'] as String,
      tool: tool,
      brushId: brushId,
      colorValue: json['color'] as int,
      widthRatio: (json['widthRatio'] as num).toDouble(),
      opacity: (json['opacity'] as num?)?.toDouble() ??
          (brushId == 'highlighter' ? 0.36 : 1.0),
      thinningOverride: (json['thinning'] as num?)?.toDouble(),
      streamlineOverride: (json['streamline'] as num?)?.toDouble(),
      grainOverride: (json['grain'] as num?)?.toDouble(),
      isStylus: json['isStylus'] as bool? ?? false,
      points: (json['points'] as List<dynamic>)
          .map((e) => NormalizedPoint.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  static String encodeList(List<InkStroke> strokes) {
    return jsonEncode(strokes.map((s) => s.toJson()).toList());
  }

  static List<InkStroke> decodeList(String rawJson) {
    if (rawJson.isEmpty) return [];
    final list = jsonDecode(rawJson) as List<dynamic>;
    return list
        .map((e) => InkStroke.fromJson(e as Map<String, dynamic>))
        .toList();
  }
}
