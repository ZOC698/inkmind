import 'dart:convert';
import 'package:material_ui/material_ui.dart';

enum InkTool {
  pan,
  pen,
  highlighter,
  eraser,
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
  final int colorValue;
  final double widthRatio; // Relative to page width (e.g. 0.004)
  final List<NormalizedPoint> points;
  final bool isStylus;

  const InkStroke({
    required this.id,
    required this.tool,
    required this.colorValue,
    required this.widthRatio,
    required this.points,
    this.isStylus = false,
  });

  Color get color => Color(colorValue);

  InkStroke copyWith({
    List<NormalizedPoint>? points,
  }) {
    return InkStroke(
      id: id,
      tool: tool,
      colorValue: colorValue,
      widthRatio: widthRatio,
      points: points ?? this.points,
      isStylus: isStylus,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'tool': tool.name,
        'color': colorValue,
        'widthRatio': widthRatio,
        'isStylus': isStylus,
        'points': points.map((p) => p.toJson()).toList(),
      };

  factory InkStroke.fromJson(Map<String, dynamic> json) {
    final toolName = json['tool'] as String? ?? 'pen';
    final tool = InkTool.values.firstWhere(
      (e) => e.name == toolName,
      orElse: () => InkTool.pen,
    );
    return InkStroke(
      id: json['id'] as String,
      tool: tool,
      colorValue: json['color'] as int,
      widthRatio: (json['widthRatio'] as num).toDouble(),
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
