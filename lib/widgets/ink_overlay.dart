import 'dart:async';
import 'dart:collection';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';
import '../brushes/brush_engine.dart';
import '../brushes/brush_preset.dart';
import '../brushes/brush_tip_cache.dart';
import '../models/stroke.dart';

/// Custom gesture recognizer that ONLY claims stylus pointers when
/// [stylusOnlyMode] is enabled, allowing finger touches (scroll / pinch-zoom)
/// to pass straight through to PdfViewer — matching Goodnotes & Procreate on iPad.
class _StylusAwareDragRecognizer extends OneSequenceGestureRecognizer {
  bool stylusOnlyMode;
  ValueChanged<PointerDownEvent> onDown;
  ValueChanged<PointerMoveEvent> onMove;
  ValueChanged<PointerUpEvent> onUp;
  ValueChanged<PointerCancelEvent> onCancel;

  int? _trackedPointer;

  _StylusAwareDragRecognizer({
    required this.stylusOnlyMode,
    required this.onDown,
    required this.onMove,
    required this.onUp,
    required this.onCancel,
  });

  bool _isStylus(PointerDeviceKind kind) =>
      kind == PointerDeviceKind.stylus ||
      kind == PointerDeviceKind.invertedStylus;

  @override
  bool isPointerAllowed(PointerDownEvent event) {
    if (_trackedPointer != null) return false;
    if (stylusOnlyMode && !_isStylus(event.kind)) {
      return false;
    }
    return super.isPointerAllowed(event);
  }

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    _trackedPointer = event.pointer;
    // Immediately win the gesture arena for stylus / active pen strokes
    // so there is zero start-of-stroke latency.
    resolve(GestureDisposition.accepted);
    onDown(event);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event.pointer != _trackedPointer) return;
    if (event is PointerMoveEvent) {
      onMove(event);
    } else if (event is PointerUpEvent) {
      _trackedPointer = null;
      stopTrackingPointer(event.pointer);
      onUp(event);
    } else if (event is PointerCancelEvent) {
      _trackedPointer = null;
      stopTrackingPointer(event.pointer);
      onCancel(event);
    }
  }

  @override
  String get debugDescription => 'stylus_aware_ink_drag';

  @override
  void didStopTrackingLastPointer(int pointer) {}
}

/// Bounded LRU cache of recorded `ui.Picture` GPU command buffers per completed
/// stroke so heavy textured brushes (6B pencil, charcoal, oil bristle,
/// watercolor) replay in microseconds with zero native leak.
class _StrokePictureCache {
  static const int _maxEntries = 320;
  final LinkedHashMap<String, ui.Picture> _entries = LinkedHashMap();

  ui.Picture obtain({
    required InkStroke stroke,
    required Size size,
    required bool tipsReady,
  }) {
    // Bucket size to nearest 16px so tiny float noise doesn't thrash cache
    final bw = (size.width / 16).round();
    final bh = (size.height / 16).round();
    final key = '${stroke.id}_${bw}x${bh}_${tipsReady ? 1 : 0}';

    final existing = _entries.remove(key);
    if (existing != null) {
      _entries[key] = existing;
      return existing;
    }

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    BrushEngine.renderStroke(canvas, size, stroke, isComplete: true);
    final picture = recorder.endRecording();

    _entries[key] = picture;
    while (_entries.length > _maxEntries) {
      final oldestKey = _entries.keys.first;
      _entries.remove(oldestKey)?.dispose();
    }
    return picture;
  }

  void clear() {
    for (final pic in _entries.values) {
      pic.dispose();
    }
    _entries.clear();
  }
}

/// High-performance dual-layer handwriting & Procreate-grade brush overlay:
/// - Full 12-brush dual engine (vector calligraphy + procedural stamp/grain/wet media)
/// - Per-stroke `ui.Picture` GPU cache + static RepaintBoundary for 120Hz ProMotion
/// - Proper Apple Pencil pressure normalization across hardware ranges
/// - Live RenderBox page-size normalization across pinch-zoom resizes
/// - Segment-distance smart eraser (whole stroke / partial split / highlighter-only)
class InkOverlay extends StatefulWidget {
  final List<InkStroke> strokes;
  final InkTool activeTool;
  final Color activeColor;
  final double strokeWidthRatio;
  final ActiveBrushSettings? brushSettings;
  final EraserMode eraserMode;
  final bool stylusOnlyMode;
  final ValueChanged<List<InkStroke>> onStrokesChanged;

  const InkOverlay({
    super.key,
    required this.strokes,
    required this.activeTool,
    required this.activeColor,
    required this.strokeWidthRatio,
    this.brushSettings,
    this.eraserMode = EraserMode.wholeStroke,
    this.stylusOnlyMode = false,
    required this.onStrokesChanged,
  });

  static bool get defaultStylusOnly => !kIsWeb && Platform.isIOS;

  @override
  State<InkOverlay> createState() => _InkOverlayState();
}

class _InkOverlayState extends State<InkOverlay> {
  static const _uuid = Uuid();

  final _StrokePictureCache _pictureCache = _StrokePictureCache();
  InkStroke? _activeStroke;
  List<NormalizedPoint>? _activePoints;
  int _activeStrokeVersion = 0;
  int _tipCacheVersion = 0;
  Size _latestPageSize = Size.zero;

  bool get _isDrawingTool =>
      widget.activeTool == InkTool.pen ||
      widget.activeTool == InkTool.highlighter;

  @override
  void initState() {
    super.initState();
    BrushTipCache.instance.addListener(_onTipsReady);
    unawaited(BrushTipCache.instance.ensureLoaded());
  }

  void _onTipsReady() {
    if (!mounted) return;
    _pictureCache.clear();
    setState(() => _tipCacheVersion++);
  }

  @override
  void dispose() {
    BrushTipCache.instance.removeListener(_onTipsReady);
    _pictureCache.clear();
    super.dispose();
  }

  Size _currentPageSize() {
    final renderObj = context.findRenderObject();
    if (renderObj is RenderBox && renderObj.hasSize) {
      final sz = renderObj.size;
      if (sz.width > 0 && sz.height > 0) {
        return sz;
      }
    }
    return _latestPageSize;
  }

  double _normalizePressure(PointerEvent event) {
    final isStylus = event.kind == PointerDeviceKind.stylus ||
        event.kind == PointerDeviceKind.invertedStylus;
    if (!isStylus) return 0.5;

    final span = event.pressureMax - event.pressureMin;
    if (span <= 0.0001) {
      return event.pressure.clamp(0.05, 1.0);
    }
    final normalized = (event.pressure - event.pressureMin) / span;
    return normalized.clamp(0.05, 1.0);
  }

  NormalizedPoint _toNormalized(
    Offset localPos,
    Size size,
    PointerEvent event,
  ) {
    final safeW = size.width <= 0 ? 1.0 : size.width;
    final safeH = size.height <= 0 ? 1.0 : size.height;
    return NormalizedPoint(
      x: (localPos.dx / safeW).clamp(0.0, 1.0),
      y: (localPos.dy / safeH).clamp(0.0, 1.0),
      pressure: _normalizePressure(event),
    );
  }

  /// Shortest squared distance from point [p] to line segment [a]-[b].
  static double _distToSegmentSq(
    double px,
    double py,
    double ax,
    double ay,
    double bx,
    double by,
  ) {
    final abx = bx - ax;
    final aby = by - ay;
    final lenSq = abx * abx + aby * aby;
    if (lenSq <= 1e-12) {
      final dx = px - ax;
      final dy = py - ay;
      return dx * dx + dy * dy;
    }
    final t = (((px - ax) * abx + (py - ay) * aby) / lenSq).clamp(0.0, 1.0);
    final cx = ax + abx * t;
    final cy = ay + aby * t;
    final dx = px - cx;
    final dy = py - cy;
    return dx * dx + dy * dy;
  }

  bool _strokeHitByPoint(InkStroke stroke, NormalizedPoint norm, double rSq) {
    final pts = stroke.points;
    if (pts.isEmpty) return false;
    if (pts.length == 1) {
      final dx = pts.first.x - norm.x;
      final dy = pts.first.y - norm.y;
      return dx * dx + dy * dy <= rSq;
    }
    for (int i = 0; i < pts.length - 1; i++) {
      if (_distToSegmentSq(
            norm.x,
            norm.y,
            pts[i].x,
            pts[i].y,
            pts[i + 1].x,
            pts[i + 1].y,
          ) <=
          rSq) {
        return true;
      }
    }
    return false;
  }

  void _eraseAt(Offset localPos, Size size, PointerEvent event) {
    final norm = _toNormalized(localPos, size, event);
    const hitRadius = 0.022;
    const hitRadiusSq = hitRadius * hitRadius;
    bool changed = false;
    final nextStrokes = <InkStroke>[];

    for (final stroke in widget.strokes) {
      final isHighlighter =
          stroke.tool == InkTool.highlighter || stroke.brushId == 'highlighter';
      if (widget.eraserMode == EraserMode.highlighterOnly && !isHighlighter) {
        nextStrokes.add(stroke);
        continue;
      }

      if (!_strokeHitByPoint(stroke, norm, hitRadiusSq)) {
        nextStrokes.add(stroke);
        continue;
      }

      changed = true;
      if (widget.eraserMode == EraserMode.partial && stroke.points.length >= 3) {
        // Split stroke around erased points, keeping surviving sub-segments.
        var currentRun = <NormalizedPoint>[];
        for (final pt in stroke.points) {
          final dx = pt.x - norm.x;
          final dy = pt.y - norm.y;
          final inside = dx * dx + dy * dy <= hitRadiusSq * 1.15;
          if (inside) {
            if (currentRun.length >= 2) {
              nextStrokes.add(
                stroke.copyWith(
                  id: _uuid.v4(),
                  points: List<NormalizedPoint>.unmodifiable(currentRun),
                ),
              );
            }
            currentRun = [];
          } else {
            currentRun.add(pt);
          }
        }
        if (currentRun.length >= 2) {
          nextStrokes.add(
            stroke.copyWith(
              id: _uuid.v4(),
              points: List<NormalizedPoint>.unmodifiable(currentRun),
            ),
          );
        }
      }
      // Whole-stroke & highlighter-only modes drop the hit stroke completely.
    }

    if (changed) {
      widget.onStrokesChanged(nextStrokes);
    }
  }

  Widget _buildLayeredCanvas() {
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: CustomPaint(
            painter: _StaticInkPainter(
              strokes: widget.strokes,
              pictureCache: _pictureCache,
              tipCacheVersion: _tipCacheVersion,
            ),
            isComplex: true,
            willChange: false,
            size: Size.infinite,
          ),
        ),
        if (_activeStroke != null)
          CustomPaint(
            painter: _ActiveInkPainter(
              activeStroke: _activeStroke!,
              version: _activeStrokeVersion,
            ),
            willChange: true,
            size: Size.infinite,
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.activeTool == InkTool.pan) {
      return IgnorePointer(child: _buildLayeredCanvas());
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        _latestPageSize = Size(constraints.maxWidth, constraints.maxHeight);
        return RawGestureDetector(
          behavior: HitTestBehavior.translucent,
          gestures: <Type, GestureRecognizerFactory>{
            _StylusAwareDragRecognizer:
                GestureRecognizerFactoryWithHandlers<_StylusAwareDragRecognizer>(
              () => _StylusAwareDragRecognizer(
                stylusOnlyMode: widget.stylusOnlyMode,
                onDown: _handleDown,
                onMove: _handleMove,
                onUp: _handleUp,
                onCancel: _handleCancel,
              ),
              (_StylusAwareDragRecognizer instance) {
                instance
                  ..stylusOnlyMode = widget.stylusOnlyMode
                  ..onDown = _handleDown
                  ..onMove = _handleMove
                  ..onUp = _handleUp
                  ..onCancel = _handleCancel;
              },
            ),
          },
          child: _buildLayeredCanvas(),
        );
      },
    );
  }

  void _handleDown(PointerDownEvent event) {
    final pageSize = _currentPageSize();
    if (widget.activeTool == InkTool.eraser ||
        event.kind == PointerDeviceKind.invertedStylus) {
      _eraseAt(event.localPosition, pageSize, event);
      return;
    }

    if (_isDrawingTool) {
      final isStylus = event.kind == PointerDeviceKind.stylus;
      final firstPt = _toNormalized(event.localPosition, pageSize, event);
      final settings = widget.brushSettings;

      final String brushId;
      final double widthRatio;
      final double opacity;
      double? thinningOverride;
      double? streamlineOverride;
      double? grainOverride;

      if (widget.activeTool == InkTool.highlighter) {
        final hlPreset = BrushCatalog.byId('highlighter');
        brushId = hlPreset.id;
        widthRatio = settings != null && settings.brushId == hlPreset.id
            ? settings.widthRatio
            : math.max(widget.strokeWidthRatio * 3.4, hlPreset.minWidthRatio);
        opacity = settings != null && settings.brushId == hlPreset.id
            ? settings.opacity
            : hlPreset.defaultOpacity;
      } else if (settings != null) {
        final preset = settings.preset;
        brushId = settings.brushId;
        widthRatio = settings.widthRatio;
        opacity = settings.opacity;
        if ((settings.thinning - preset.thinning).abs() > 0.01) {
          thinningOverride = settings.thinning;
        }
        if ((settings.streamline - preset.streamline).abs() > 0.01) {
          streamlineOverride = settings.streamline;
        }
        if ((settings.grain - preset.grainIntensity).abs() > 0.01) {
          grainOverride = settings.grain;
        }
      } else {
        brushId = 'technical_pen';
        widthRatio = widget.strokeWidthRatio;
        opacity = 1.0;
      }

      final pts = <NormalizedPoint>[firstPt];
      setState(() {
        _activePoints = pts;
        _activeStrokeVersion++;
        _activeStroke = InkStroke(
          id: _uuid.v4(),
          tool: brushId == 'highlighter' ? InkTool.highlighter : InkTool.pen,
          brushId: brushId,
          colorValue: widget.activeColor.toARGB32(),
          widthRatio: widthRatio,
          opacity: opacity,
          thinningOverride: thinningOverride,
          streamlineOverride: streamlineOverride,
          grainOverride: grainOverride,
          isStylus: isStylus,
          points: pts,
        );
      });
    }
  }

  void _handleMove(PointerMoveEvent event) {
    final pageSize = _currentPageSize();
    if (widget.activeTool == InkTool.eraser ||
        event.kind == PointerDeviceKind.invertedStylus) {
      _eraseAt(event.localPosition, pageSize, event);
      return;
    }
    final activePoints = _activePoints;
    if (_activeStroke == null || activePoints == null || activePoints.isEmpty) {
      return;
    }

    final nextPt = _toNormalized(event.localPosition, pageSize, event);
    final lastPt = activePoints.last;
    final dx = nextPt.x - lastPt.x;
    final dy = nextPt.y - lastPt.y;
    if (dx * dx + dy * dy < 0.00000064) return;

    activePoints.add(nextPt);
    setState(() {
      _activeStrokeVersion++;
    });
  }

  void _handleUp(PointerUpEvent _) {
    final active = _activeStroke;
    final pts = _activePoints;
    if (active != null && pts != null && pts.isNotEmpty) {
      final finished = active.copyWith(
        points: List<NormalizedPoint>.unmodifiable(pts),
      );
      setState(() {
        _activeStroke = null;
        _activePoints = null;
      });
      widget.onStrokesChanged([...widget.strokes, finished]);
    }
  }

  void _handleCancel(PointerCancelEvent _) {
    if (_activeStroke != null) {
      setState(() {
        _activeStroke = null;
        _activePoints = null;
      });
    }
  }
}

class _StaticInkPainter extends CustomPainter {
  final List<InkStroke> strokes;
  final _StrokePictureCache pictureCache;
  final int tipCacheVersion;

  _StaticInkPainter({
    required this.strokes,
    required this.pictureCache,
    required this.tipCacheVersion,
  });

  static bool _isUnderlayBrush(InkStroke stroke) {
    final preset = BrushCatalog.byId(stroke.brushId);
    return preset.multiplyBlend ||
        preset.renderMode == BrushRenderMode.watercolorWash;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final tipsReady = BrushTipCache.instance.isReady;
    // Draw translucent highlighters & watercolor washes beneath opaque ink
    // so notes remain razor-sharp over highlights.
    for (final stroke in strokes) {
      if (_isUnderlayBrush(stroke)) {
        canvas.drawPicture(
          pictureCache.obtain(stroke: stroke, size: size, tipsReady: tipsReady),
        );
      }
    }
    for (final stroke in strokes) {
      if (!_isUnderlayBrush(stroke)) {
        canvas.drawPicture(
          pictureCache.obtain(stroke: stroke, size: size, tipsReady: tipsReady),
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _StaticInkPainter oldDelegate) {
    return oldDelegate.strokes != strokes ||
        oldDelegate.tipCacheVersion != tipCacheVersion;
  }
}

class _ActiveInkPainter extends CustomPainter {
  final InkStroke activeStroke;
  final int version;

  _ActiveInkPainter({
    required this.activeStroke,
    required this.version,
  });

  @override
  void paint(Canvas canvas, Size size) {
    BrushEngine.renderStroke(canvas, size, activeStroke, isComplete: false);
  }

  @override
  bool shouldRepaint(covariant _ActiveInkPainter oldDelegate) {
    return oldDelegate.version != version ||
        oldDelegate.activeStroke != activeStroke;
  }
}
