import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import '../models/stroke.dart';
import 'brush_preset.dart';
import 'brush_tip_cache.dart';

/// Multi-engine Procreate-inspired brush renderer supporting:
/// 1. Crisp variable-width calligraphy & technical vector ink (`perfect_freehand`)
/// 2. Angled chisel-nib markers & multiply highlighters
/// 3. Arc-length resampled procedural stamp dabs (6B pencil, charcoal, oil
///    bristle, soft airbrush) with deterministic seeded jitter
/// 4. Layered wet-edge watercolor wash
/// 5. Luminous neon glow (outer gaussian halo + bright core)
/// 6. Deterministic multi-droplet ink splatter
abstract final class BrushEngine {
  static void renderStroke(
    Canvas canvas,
    Size size,
    InkStroke stroke, {
    required bool isComplete,
  }) {
    if (stroke.points.isEmpty || size.width <= 0 || size.height <= 0) return;

    final preset = BrushCatalog.byId(stroke.brushId);
    final baseDiameter = (stroke.widthRatio * size.width).clamp(1.4, 96.0);
    final baseOpacity = stroke.opacity.clamp(0.05, 1.0);

    switch (preset.renderMode) {
      case BrushRenderMode.vectorRibbon:
        _renderVectorRibbon(
          canvas,
          size,
          stroke,
          preset,
          baseDiameter,
          baseOpacity,
          isComplete: isComplete,
        );
        break;
      case BrushRenderMode.chiselMarker:
        _renderChiselMarker(
          canvas,
          size,
          stroke,
          preset,
          baseDiameter,
          baseOpacity,
        );
        break;
      case BrushRenderMode.texturedStamp:
        _renderTexturedStamp(
          canvas,
          size,
          stroke,
          preset,
          baseDiameter,
          baseOpacity,
        );
        break;
      case BrushRenderMode.watercolorWash:
        _renderWatercolorWash(
          canvas,
          size,
          stroke,
          preset,
          baseDiameter,
          baseOpacity,
        );
        break;
      case BrushRenderMode.neonGlow:
        _renderNeonGlow(
          canvas,
          size,
          stroke,
          preset,
          baseDiameter,
          baseOpacity,
          isComplete: isComplete,
        );
        break;
      case BrushRenderMode.inkSplatter:
        _renderInkSplatter(
          canvas,
          size,
          stroke,
          preset,
          baseDiameter,
          baseOpacity,
        );
        break;
    }
  }

  /// Generates a realistic pressure-ramped sine-wave preview stroke for Brush
  /// Library cards and Brush Studio live previews.
  static InkStroke buildPreviewStroke({
    required BrushPreset preset,
    required Color color,
    double? widthRatio,
    double? opacity,
    double? thinning,
    double? streamline,
    double? grain,
  }) {
    const steps = 38;
    final pts = <NormalizedPoint>[];
    for (int i = 0; i <= steps; i++) {
      final t = i / steps;
      final x = 0.08 + t * 0.84;
      final y = 0.50 + math.sin(t * math.pi * 2.0) * 0.24;
      // Natural calligraphy pressure arc: gentle entry, fuller body, tapered exit
      final pressure = (0.18 + math.sin(t * math.pi) * 0.78).clamp(0.12, 0.98);
      pts.add(NormalizedPoint(x: x, y: y, pressure: pressure));
    }

    return InkStroke(
      id: 'preview_${preset.id}',
      tool: preset.isHighlighter ? InkTool.highlighter : InkTool.pen,
      brushId: preset.id,
      colorValue: color.toARGB32(),
      widthRatio: widthRatio ?? preset.defaultWidthRatio,
      opacity: opacity ?? preset.defaultOpacity,
      thinningOverride: thinning,
      streamlineOverride: streamline,
      grainOverride: grain,
      isStylus: true,
      points: pts,
    );
  }

  // --- 1. Variable-Width Vector Ink Ribbon ---

  static Path? _buildRibbonPath(
    Size size,
    InkStroke stroke,
    BrushPreset preset,
    double pixelSize, {
    required bool isComplete,
  }) {
    final inputPoints = stroke.points
        .map(
          (p) => PointVector(
            p.x * size.width,
            p.y * size.height,
            p.pressure,
          ),
        )
        .toList();

    final thinning = stroke.thinningOverride ?? preset.thinning;
    final streamline = stroke.streamlineOverride ?? preset.streamline;

    final outline = getStroke(
      inputPoints,
      options: StrokeOptions(
        size: pixelSize,
        thinning: thinning,
        smoothing: preset.smoothing,
        streamline: streamline,
        simulatePressure: !stroke.isStylus && thinning > 0.05,
        isComplete: isComplete,
        start: preset.taperEnds
            ? StrokeEndOptions.start(
                taperEnabled: true,
                customTaper: pixelSize * 1.4,
              )
            : StrokeEndOptions.start(taperEnabled: false),
        end: preset.taperEnds
            ? StrokeEndOptions.end(
                taperEnabled: true,
                customTaper: pixelSize * 1.8,
              )
            : StrokeEndOptions.end(taperEnabled: false),
      ),
    );

    if (outline.isEmpty) return null;
    if (outline.length == 1) {
      return Path()
        ..addOval(
          Rect.fromCircle(center: outline.first, radius: pixelSize / 2),
        );
    }

    final path = Path()..moveTo(outline.first.dx, outline.first.dy);
    for (int i = 1; i < outline.length - 1; i++) {
      final p0 = outline[i];
      final p1 = outline[i + 1];
      path.quadraticBezierTo(
        p0.dx,
        p0.dy,
        (p0.dx + p1.dx) / 2,
        (p0.dy + p1.dy) / 2,
      );
    }
    path.close();
    return path;
  }

  static void _renderVectorRibbon(
    Canvas canvas,
    Size size,
    InkStroke stroke,
    BrushPreset preset,
    double pixelSize,
    double opacity, {
    required bool isComplete,
  }) {
    final path = _buildRibbonPath(
      size,
      stroke,
      preset,
      pixelSize,
      isComplete: isComplete,
    );
    if (path == null) return;

    final paint = Paint()
      ..style = PaintingStyle.fill
      ..isAntiAlias = true
      ..color = stroke.color.withValues(alpha: opacity)
      ..blendMode =
          preset.multiplyBlend ? BlendMode.multiply : BlendMode.srcOver;

    canvas.drawPath(path, paint);
  }

  // --- 2. Chisel-Nib Marker & Highlighter ---

  static void _renderChiselMarker(
    Canvas canvas,
    Size size,
    InkStroke stroke,
    BrushPreset preset,
    double pixelSize,
    double opacity,
  ) {
    final pts = stroke.points
        .map((p) => Offset(p.x * size.width, p.y * size.height))
        .toList();

    final isHighlighter = preset.isHighlighter;
    final paint = Paint()
      ..isAntiAlias = true
      ..color = stroke.color.withValues(alpha: opacity)
      ..blendMode =
          preset.multiplyBlend ? BlendMode.multiply : BlendMode.srcOver;

    if (pts.length == 1) {
      // Single tap chisel mark
      canvas.save();
      canvas.translate(pts.first.dx, pts.first.dy);
      canvas.rotate(-0.45);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset.zero,
            width: pixelSize,
            height: pixelSize * (isHighlighter ? 0.36 : 0.44),
          ),
          Radius.circular(pixelSize * 0.14),
        ),
        paint,
      );
      canvas.restore();
      return;
    }

    if (isHighlighter) {
      // Smooth translucent ribbon with crisp flat/soft caps (classic Goodnotes highlighter)
      final path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (int i = 1; i < pts.length - 1; i++) {
        final mid = Offset(
          (pts[i].dx + pts[i + 1].dx) / 2,
          (pts[i].dy + pts[i + 1].dy) / 2,
        );
        path.quadraticBezierTo(pts[i].dx, pts[i].dy, mid.dx, mid.dy);
      }
      path.lineTo(pts.last.dx, pts.last.dy);

      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = pixelSize
        ..strokeCap = StrokeCap.butt
        ..strokeJoin = StrokeJoin.round;
      canvas.drawPath(path, paint);
      return;
    }

    // Architectural Chisel Marker: swept 35-degree beveled nib polygon
    // Uses saveLayer so semi-transparent chisel segments don't double-darken internally
    final bounds = _boundsForPoints(pts, pixelSize);
    final layerPaint = Paint()
      ..color = Color.fromRGBO(255, 255, 255, opacity)
      ..blendMode =
          preset.multiplyBlend ? BlendMode.multiply : BlendMode.srcOver;
    canvas.saveLayer(bounds, layerPaint);

    const nibAngle = -0.58; // ~-33 degrees architectural chisel angle
    final halfNib = Offset(
      math.cos(nibAngle) * pixelSize * 0.52,
      math.sin(nibAngle) * pixelSize * 0.52,
    );
    final solidPaint = Paint()
      ..style = PaintingStyle.fill
      ..isAntiAlias = true
      ..color = stroke.color;

    for (int i = 0; i < pts.length - 1; i++) {
      final a = pts[i];
      final b = pts[i + 1];
      final quad = Path()
        ..moveTo(a.dx - halfNib.dx, a.dy - halfNib.dy)
        ..lineTo(a.dx + halfNib.dx, a.dy + halfNib.dy)
        ..lineTo(b.dx + halfNib.dx, b.dy + halfNib.dy)
        ..lineTo(b.dx - halfNib.dx, b.dy - halfNib.dy)
        ..close();
      canvas.drawPath(quad, solidPaint);
    }
    canvas.restore();
  }

  // --- 3. Procedural Textured Stamp Engine (6B Pencil / Charcoal / Oil Bristle / Airbrush) ---

  static void _renderTexturedStamp(
    Canvas canvas,
    Size size,
    InkStroke stroke,
    BrushPreset preset,
    double pixelSize,
    double opacity,
  ) {
    final tipKind = preset.tipKind ?? BrushTipKind.graphite6b;
    final tipImage = BrushTipCache.instance.tipFor(tipKind);
    final dabs = _resampleDabs(size, stroke, preset, pixelSize);
    if (dabs.isEmpty) return;

    final grain = (stroke.grainOverride ?? preset.grainIntensity).clamp(0.1, 1.0);
    final thinning = (stroke.thinningOverride ?? preset.thinning).clamp(0.0, 0.95);
    final rng = math.Random(stroke.id.hashCode);

    // Cap total dabs per stroke for guaranteed 60-120fps on very long scribbles
    final stride = dabs.length > 900 ? (dabs.length / 900).ceil() : 1;

    final srcRect = tipImage != null
        ? Rect.fromLTWH(
            0,
            0,
            tipImage.width.toDouble(),
            tipImage.height.toDouble(),
          )
        : Rect.zero;

    for (int i = 0; i < dabs.length; i += stride) {
      final dab = dabs[i];
      final pressureScale = (1.0 - thinning) + thinning * (0.35 + dab.pressure * 0.95);
      final jitterScale = preset.sizeJitter > 0
          ? (1.0 + (rng.nextDouble() * 2 - 1) * preset.sizeJitter)
          : 1.0;
      final diameter = (pixelSize * pressureScale * jitterScale).clamp(1.2, 120.0);

      final scatterRadius = preset.scatter * pixelSize;
      final ox = scatterRadius > 0
          ? (rng.nextDouble() * 2 - 1) * scatterRadius
          : 0.0;
      final oy = scatterRadius > 0
          ? (rng.nextDouble() * 2 - 1) * scatterRadius
          : 0.0;

      final dabAlpha = (opacity *
              preset.opacityFlow *
              (0.45 + dab.pressure * 0.65) *
              (0.65 + grain * 0.45))
          .clamp(0.02, 1.0);

      final cx = dab.pos.dx + ox;
      final cy = dab.pos.dy + oy;
      final angle = preset.followStrokeAngle
          ? dab.angle
          : (preset.randomRotation ? rng.nextDouble() * math.pi * 2 : 0.0);

      if (tipImage != null) {
        final paint = Paint()
          ..filterQuality = FilterQuality.low
          ..colorFilter = ui.ColorFilter.mode(
            stroke.color.withValues(alpha: dabAlpha),
            BlendMode.srcIn,
          );
        if (angle != 0.0) {
          canvas.save();
          canvas.translate(cx, cy);
          canvas.rotate(angle);
          canvas.drawImageRect(
            tipImage,
            srcRect,
            Rect.fromCenter(center: Offset.zero, width: diameter, height: diameter),
            paint,
          );
          canvas.restore();
        } else {
          canvas.drawImageRect(
            tipImage,
            srcRect,
            Rect.fromCenter(center: Offset(cx, cy), width: diameter, height: diameter),
            paint,
          );
        }
      } else {
        // Pure-Canvas graceful fallback before tip textures finish decoding
        final fallbackPaint = Paint()
          ..color = stroke.color.withValues(alpha: dabAlpha)
          ..maskFilter = tipKind == BrushTipKind.softAirbrush
              ? MaskFilter.blur(BlurStyle.normal, diameter * 0.35)
              : null;
        canvas.drawCircle(Offset(cx, cy), diameter * 0.42, fallbackPaint);
      }
    }
  }

  // --- 4. Watercolor Wet-Edge Wash ---

  static void _renderWatercolorWash(
    Canvas canvas,
    Size size,
    InkStroke stroke,
    BrushPreset preset,
    double pixelSize,
    double opacity,
  ) {
    final pts = stroke.points
        .map((p) => Offset(p.x * size.width, p.y * size.height))
        .toList();
    final bounds = _boundsForPoints(pts, pixelSize * 1.4);

    // Composite whole wash inside a single multiply layer for translucent pigment pooling
    final layerPaint = Paint()
      ..color = Color.fromRGBO(255, 255, 255, opacity)
      ..blendMode = BlendMode.multiply;
    canvas.saveLayer(bounds, layerPaint);

    // Soft under-bleed body
    if (pts.length >= 2) {
      final washPath = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (int i = 1; i < pts.length - 1; i++) {
        final mid = Offset(
          (pts[i].dx + pts[i + 1].dx) / 2,
          (pts[i].dy + pts[i + 1].dy) / 2,
        );
        washPath.quadraticBezierTo(pts[i].dx, pts[i].dy, mid.dx, mid.dy);
      }
      washPath.lineTo(pts.last.dx, pts.last.dy);

      final underPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = pixelSize * 0.92
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = stroke.color.withValues(alpha: 0.42)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, pixelSize * 0.14);
      canvas.drawPath(washPath, underPaint);
    }

    // Layered wet-edge pigment dabs on top
    _renderTexturedStamp(
      canvas,
      size,
      stroke.copyWith(opacity: 0.92),
      preset,
      pixelSize * 1.06,
      0.92,
    );

    canvas.restore();
  }

  // --- 5. Luminous Neon Glow ---

  static void _renderNeonGlow(
    Canvas canvas,
    Size size,
    InkStroke stroke,
    BrushPreset preset,
    double pixelSize,
    double opacity, {
    required bool isComplete,
  }) {
    final outerPath = _buildRibbonPath(
      size,
      stroke,
      preset,
      pixelSize * 1.25,
      isComplete: isComplete,
    );
    if (outerPath == null) return;

    // Wide luminous outer aura
    final outerGlow = Paint()
      ..style = PaintingStyle.fill
      ..isAntiAlias = true
      ..color = stroke.color.withValues(alpha: (0.48 * opacity).clamp(0.0, 1.0))
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, pixelSize * 1.15);
    canvas.drawPath(outerPath, outerGlow);

    // Mid saturated halo
    final midGlow = Paint()
      ..style = PaintingStyle.fill
      ..isAntiAlias = true
      ..color = stroke.color.withValues(alpha: (0.85 * opacity).clamp(0.0, 1.0))
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, pixelSize * 0.35);
    canvas.drawPath(outerPath, midGlow);

    // Bright incandescent inner core
    final corePath = _buildRibbonPath(
      size,
      stroke,
      preset,
      (pixelSize * 0.46).clamp(1.2, 24.0),
      isComplete: isComplete,
    );
    if (corePath != null) {
      final coreColor = Color.lerp(stroke.color, Colors.white, 0.78)!;
      final corePaint = Paint()
        ..style = PaintingStyle.fill
        ..isAntiAlias = true
        ..color = coreColor.withValues(alpha: opacity);
      canvas.drawPath(corePath, corePaint);
    }
  }

  // --- 6. Deterministic Multi-Droplet Ink Splatter ---

  static void _renderInkSplatter(
    Canvas canvas,
    Size size,
    InkStroke stroke,
    BrushPreset preset,
    double pixelSize,
    double opacity,
  ) {
    final dabs = _resampleDabs(size, stroke, preset, pixelSize);
    if (dabs.isEmpty) return;

    final tipImage = BrushTipCache.instance.tipFor(BrushTipKind.splatterDrop);
    final rng = math.Random(stroke.id.hashCode ^ 0x5A3C);
    final stride = dabs.length > 360 ? (dabs.length / 360).ceil() : 1;

    final srcRect = tipImage != null
        ? Rect.fromLTWH(
            0,
            0,
            tipImage.width.toDouble(),
            tipImage.height.toDouble(),
          )
        : Rect.zero;

    for (int i = 0; i < dabs.length; i += stride) {
      final dab = dabs[i];
      final spread = pixelSize * (0.65 + preset.scatter * 0.75);
      final cx = dab.pos.dx + (rng.nextDouble() * 2 - 1) * spread;
      final cy = dab.pos.dy + (rng.nextDouble() * 2 - 1) * spread;
      final sz = pixelSize * (0.35 + rng.nextDouble() * 0.95) * (0.6 + dab.pressure * 0.6);
      final alpha = (opacity * (0.45 + rng.nextDouble() * 0.55)).clamp(0.05, 1.0);

      if (tipImage != null) {
        final angle = rng.nextDouble() * math.pi * 2;
        final paint = Paint()
          ..filterQuality = FilterQuality.low
          ..colorFilter = ui.ColorFilter.mode(
            stroke.color.withValues(alpha: alpha),
            BlendMode.srcIn,
          );
        canvas.save();
        canvas.translate(cx, cy);
        canvas.rotate(angle);
        canvas.drawImageRect(
          tipImage,
          srcRect,
          Rect.fromCenter(center: Offset.zero, width: sz, height: sz),
          paint,
        );
        canvas.restore();
      } else {
        final dotPaint = Paint()
          ..color = stroke.color.withValues(alpha: alpha);
        canvas.drawCircle(Offset(cx, cy), sz * 0.18, dotPaint);
      }
    }
  }

  // --- Geometry & Arc-Length Dab Resampling ---

  static List<_DabSample> _resampleDabs(
    Size size,
    InkStroke stroke,
    BrushPreset preset,
    double pixelSize,
  ) {
    final pts = stroke.points;
    if (pts.isEmpty) return const [];

    final firstOffset = Offset(pts.first.x * size.width, pts.first.y * size.height);
    if (pts.length == 1) {
      return [_DabSample(firstOffset, pts.first.pressure, 0.0)];
    }

    final step = math.max(1.2, pixelSize * preset.spacing);
    final result = <_DabSample>[];
    var prevPos = firstOffset;
    var prevPressure = pts.first.pressure;
    double carry = 0.0;

    // Emit initial dab
    final initialDx = pts[1].x * size.width - prevPos.dx;
    final initialDy = pts[1].y * size.height - prevPos.dy;
    result.add(
      _DabSample(prevPos, prevPressure, math.atan2(initialDy, initialDx)),
    );

    for (int i = 1; i < pts.length; i++) {
      final currPos = Offset(pts[i].x * size.width, pts[i].y * size.height);
      final currPressure = pts[i].pressure;
      final dx = currPos.dx - prevPos.dx;
      final dy = currPos.dy - prevPos.dy;
      final segLen = math.sqrt(dx * dx + dy * dy);
      if (segLen < 0.001) continue;

      final angle = math.atan2(dy, dx);
      double dist = step - carry;
      while (dist <= segLen) {
        final t = dist / segLen;
        result.add(
          _DabSample(
            Offset(prevPos.dx + dx * t, prevPos.dy + dy * t),
            prevPressure + (currPressure - prevPressure) * t,
            angle,
          ),
        );
        dist += step;
      }
      carry = segLen - (dist - step);
      prevPos = currPos;
      prevPressure = currPressure;
    }

    return result;
  }

  static Rect _boundsForPoints(List<Offset> pts, double pad) {
    double minX = pts.first.dx;
    double maxX = pts.first.dx;
    double minY = pts.first.dy;
    double maxY = pts.first.dy;
    for (final p in pts) {
      if (p.dx < minX) minX = p.dx;
      if (p.dx > maxX) maxX = p.dx;
      if (p.dy < minY) minY = p.dy;
      if (p.dy > maxY) maxY = p.dy;
    }
    return Rect.fromLTRB(minX - pad, minY - pad, maxX + pad, maxY + pad);
  }
}

class _DabSample {
  final Offset pos;
  final double pressure;
  final double angle;

  const _DabSample(this.pos, this.pressure, this.angle);
}
