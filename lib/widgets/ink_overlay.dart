import 'dart:io' show Platform;
import 'dart:ui';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:uuid/uuid.dart';
import '../models/stroke.dart';

/// Custom gesture recognizer that ONLY claims stylus pointers when
/// [stylusOnlyMode] is enabled, allowing finger touches (scroll / pinch-zoom)
/// to pass straight through to PdfViewer — matching Goodnotes on iPad.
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

/// High-performance dual-layer handwriting overlay tuned for iPad + Apple Pencil:
/// - Proper Apple Pencil pressure normalization using [pressureMin, pressureMax]
/// - True finger-pan / pinch-zoom coexistence when [stylusOnlyMode] is on
/// - Live page-size coordinate normalization across pinch-zoom resizes
/// - Static RepaintBoundary + lightweight active-stroke painter for 120Hz ProMotion
class InkOverlay extends StatefulWidget {
  final List<InkStroke> strokes;
  final InkTool activeTool;
  final Color activeColor;
  final double strokeWidthRatio;
  final bool stylusOnlyMode;
  final ValueChanged<List<InkStroke>> onStrokesChanged;

  const InkOverlay({
    super.key,
    required this.strokes,
    required this.activeTool,
    required this.activeColor,
    required this.strokeWidthRatio,
    this.stylusOnlyMode = false,
    required this.onStrokesChanged,
  });

  static bool get defaultStylusOnly => !kIsWeb && Platform.isIOS;

  @override
  State<InkOverlay> createState() => _InkOverlayState();
}

class _InkOverlayState extends State<InkOverlay> {
  static const _uuid = Uuid();

  // Mutable active stroke buffer avoids O(n^2) list reallocations during drag.
  InkStroke? _activeStroke;
  List<NormalizedPoint>? _activePoints;
  int _activeStrokeVersion = 0;

  Size _latestPageSize = Size.zero;

  bool get _isDrawingTool =>
      widget.activeTool == InkTool.pen ||
      widget.activeTool == InkTool.highlighter;

  /// Resolves the live rendered size of this overlay at the moment a pointer
  /// event arrives, preventing stale coordinates after pinch-zoom resizes.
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

  /// Normalizes Apple Pencil / stylus pressure properly across hardware ranges
  /// (Apple Pencil reports pressure up to ~4.17 instead of 1.0).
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

  void _eraseAt(Offset localPos, Size size, PointerEvent event) {
    final norm = _toNormalized(localPos, size, event);
    const hitRadius = 0.022;
    const hitRadiusSq = hitRadius * hitRadius;
    final remaining = widget.strokes.where((stroke) {
      for (final pt in stroke.points) {
        final dx = pt.x - norm.x;
        final dy = pt.y - norm.y;
        if (dx * dx + dy * dy <= hitRadiusSq) {
          return false;
        }
      }
      return true;
    }).toList();

    if (remaining.length != widget.strokes.length) {
      widget.onStrokesChanged(remaining);
    }
  }

  Widget _buildLayeredCanvas() {
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: CustomPaint(
            painter: _StaticInkPainter(strokes: widget.strokes),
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
      final ratio = widget.activeTool == InkTool.highlighter
          ? widget.strokeWidthRatio * 3.4
          : widget.strokeWidthRatio;
      final pts = <NormalizedPoint>[firstPt];
      setState(() {
        _activePoints = pts;
        _activeStrokeVersion++;
        _activeStroke = InkStroke(
          id: _uuid.v4(),
          tool: widget.activeTool,
          colorValue: widget.activeColor.toARGB32(),
          widthRatio: ratio,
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
    // Filter micro-jitter points closer than 0.0008 in normalized space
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

void _renderStroke(
  Canvas canvas,
  Size size,
  InkStroke stroke, {
  required bool isComplete,
}) {
  if (stroke.points.isEmpty) return;

  final isHighlighter = stroke.tool == InkTool.highlighter;
  final pixelSize = (stroke.widthRatio * size.width).clamp(1.5, 48.0);

  final inputPoints = stroke.points
      .map(
        (p) => PointVector(
          p.x * size.width,
          p.y * size.height,
          p.pressure,
        ),
      )
      .toList();

  final outline = getStroke(
    inputPoints,
    options: StrokeOptions(
      size: pixelSize,
      thinning: isHighlighter ? 0.0 : 0.6,
      smoothing: 0.6,
      streamline: 0.45,
      simulatePressure: !stroke.isStylus && !isHighlighter,
      isComplete: isComplete,
    ),
  );

  if (outline.isEmpty) return;

  final paint = Paint()
    ..style = PaintingStyle.fill
    ..isAntiAlias = true
    ..color = isHighlighter
        ? stroke.color.withValues(alpha: 0.35)
        : stroke.color
    ..blendMode = isHighlighter ? BlendMode.multiply : BlendMode.srcOver;

  if (outline.length == 1) {
    canvas.drawCircle(outline.first, pixelSize / 2, paint);
    return;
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
  canvas.drawPath(path, paint);
}

class _StaticInkPainter extends CustomPainter {
  final List<InkStroke> strokes;

  _StaticInkPainter({required this.strokes});

  @override
  void paint(Canvas canvas, Size size) {
    for (final stroke in strokes) {
      _renderStroke(canvas, size, stroke, isComplete: true);
    }
  }

  @override
  bool shouldRepaint(covariant _StaticInkPainter oldDelegate) {
    return oldDelegate.strokes != strokes;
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
    _renderStroke(canvas, size, activeStroke, isComplete: false);
  }

  @override
  bool shouldRepaint(covariant _ActiveInkPainter oldDelegate) {
    return oldDelegate.version != version ||
        oldDelegate.activeStroke != activeStroke;
  }
}
