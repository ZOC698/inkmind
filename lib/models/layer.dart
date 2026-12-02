import 'dart:convert';
import 'stroke.dart';

enum PageLayerType {
  vector,
  rasterBlock, // Reserved for future Procreate-grade tile/block painting
  aiOverlay,   // Reserved for AI-generated diagrams/annotations
}

/// Unified layer abstraction so handwriting (vector), painting (raster/tile),
/// and AI annotations coexist seamlessly inside the same document page.
class PageLayer {
  final String id;
  final String name;
  final PageLayerType type;
  final int zIndex;
  final bool visible;
  final double opacity;
  final List<InkStroke> strokes;
  final Map<String, dynamic>? metadata;

  const PageLayer({
    required this.id,
    required this.name,
    required this.type,
    this.zIndex = 0,
    this.visible = true,
    this.opacity = 1.0,
    this.strokes = const [],
    this.metadata,
  });

  PageLayer copyWith({
    String? name,
    int? zIndex,
    bool? visible,
    double? opacity,
    List<InkStroke>? strokes,
    Map<String, dynamic>? metadata,
  }) {
    return PageLayer(
      id: id,
      name: name ?? this.name,
      type: type,
      zIndex: zIndex ?? this.zIndex,
      visible: visible ?? this.visible,
      opacity: opacity ?? this.opacity,
      strokes: strokes ?? this.strokes,
      metadata: metadata ?? this.metadata,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'type': type.name,
        'zIndex': zIndex,
        'visible': visible,
        'opacity': opacity,
        'strokes': strokes.map((s) => s.toJson()).toList(),
        if (metadata != null) 'metadata': metadata,
      };

  factory PageLayer.fromJson(Map<String, dynamic> json) {
    final typeName = json['type'] as String? ?? 'vector';
    final layerType = PageLayerType.values.firstWhere(
      (e) => e.name == typeName,
      orElse: () => PageLayerType.vector,
    );
    final rawStrokes = json['strokes'] as List<dynamic>? ?? const [];
    return PageLayer(
      id: json['id'] as String? ?? 'default_vector',
      name: json['name'] as String? ?? '手写层',
      type: layerType,
      zIndex: json['zIndex'] as int? ?? 0,
      visible: json['visible'] as bool? ?? true,
      opacity: (json['opacity'] as num?)?.toDouble() ?? 1.0,
      strokes: rawStrokes
          .map((e) => InkStroke.fromJson(e as Map<String, dynamic>))
          .toList(),
      metadata: json['metadata'] as Map<String, dynamic>?,
    );
  }

  static String encodeList(List<PageLayer> layers) =>
      jsonEncode(layers.map((l) => l.toJson()).toList());

  static List<PageLayer> decodeList(String rawJson) {
    if (rawJson.isEmpty) return [];
    final list = jsonDecode(rawJson) as List<dynamic>;
    return list
        .map((e) => PageLayer.fromJson(e as Map<String, dynamic>))
        .toList();
  }
}
