import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'brush_preset.dart';

/// Procedurally synthesizes and caches high-resolution RGBA alpha-mask brush
/// tips (`ui.Image`) in memory so textured artistic brushes (6B pencil,
/// charcoal, oil bristle, watercolor wash, airbrush, ink splatter) render at
/// GPU speed with zero bundled PNG assets.
class BrushTipCache extends ChangeNotifier {
  BrushTipCache._();
  static final BrushTipCache instance = BrushTipCache._();

  static const int _tipSize = 96;

  final Map<BrushTipKind, ui.Image> _tips = {};
  Future<void>? _loadFuture;
  bool _loaded = false;

  bool get isReady => _loaded;

  ui.Image? tipFor(BrushTipKind kind) => _tips[kind];

  /// Lazily generates all procedural brush tips once and notifies listeners.
  Future<void> ensureLoaded() {
    if (_loaded) return Future.value();
    return _loadFuture ??= _generateAll();
  }

  Future<void> _generateAll() async {
    try {
      for (final kind in BrushTipKind.values) {
        final pixels = _buildTipPixels(kind, _tipSize);
        final img = await _decodeRgba(pixels, _tipSize, _tipSize);
        _tips[kind] = img;
      }
      _loaded = true;
      notifyListeners();
    } catch (_) {
      // Allow graceful pure-Canvas fallback if image decoding is unavailable.
      _loadFuture = null;
    }
  }

  Future<ui.Image> _decodeRgba(Uint8List rgba, int width, int height) {
    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      rgba,
      width,
      height,
      ui.PixelFormat.rgba8888,
      completer.complete,
    );
    return completer.future;
  }

  /// Deterministic value noise in [0, 1] for crisp paper grain and organic edges.
  static double _hash2d(int x, int y, int seed) {
    int n = (x * 374761393) ^ (y * 668265263) ^ (seed * 1442695041);
    n = (n ^ (n >> 13)) * 1274126177;
    n = n ^ (n >> 16);
    return (n & 0x7fffffff) / 0x7fffffff;
  }

  static double _smoothNoise(double x, double y, int seed) {
    final ix = x.floor();
    final iy = y.floor();
    final fx = x - ix;
    final fy = y - iy;
    final ux = fx * fx * (3 - 2 * fx);
    final uy = fy * fy * (3 - 2 * fy);
    final a = _hash2d(ix, iy, seed);
    final b = _hash2d(ix + 1, iy, seed);
    final c = _hash2d(ix, iy + 1, seed);
    final d = _hash2d(ix + 1, iy + 1, seed);
    return (a * (1 - ux) + b * ux) * (1 - uy) + (c * (1 - ux) + d * ux) * uy;
  }

  static double _fbm(double x, double y, int seed) {
    double sum = 0;
    double amp = 0.55;
    double freq = 1.0;
    for (int i = 0; i < 3; i++) {
      sum += _smoothNoise(x * freq, y * freq, seed + i * 31) * amp;
      freq *= 2.1;
      amp *= 0.45;
    }
    return sum.clamp(0.0, 1.0);
  }

  Uint8List _buildTipPixels(BrushTipKind kind, int size) {
    final rgba = Uint8List(size * size * 4);
    final half = size / 2.0;

    // Precompute bristle centers for oilBristle
    final bristleRng = math.Random(4207);
    final bristles = <(double, double, double, double)>[];
    if (kind == BrushTipKind.oilBristle) {
      for (int i = 0; i < 26; i++) {
        final angle = bristleRng.nextDouble() * 2 * math.pi;
        final rad = math.sqrt(bristleRng.nextDouble()) * 0.82;
        final bx = math.cos(angle) * rad * 0.92;
        final by = math.sin(angle) * rad * 0.42;
        final br = 0.09 + bristleRng.nextDouble() * 0.13;
        final weight = 0.55 + bristleRng.nextDouble() * 0.45;
        bristles.add((bx, by, br, weight));
      }
    }

    // Precompute splatter drops for splatterDrop
    final splatRng = math.Random(9137);
    final drops = <(double, double, double)>[
      (0.0, 0.0, 0.28),
    ];
    if (kind == BrushTipKind.splatterDrop) {
      for (int i = 0; i < 9; i++) {
        final a = splatRng.nextDouble() * 2 * math.pi;
        final d = 0.24 + splatRng.nextDouble() * 0.62;
        final r = 0.04 + splatRng.nextDouble() * 0.12;
        drops.add((math.cos(a) * d, math.sin(a) * d, r));
      }
    }

    for (int y = 0; y < size; y++) {
      final ny = (y - half + 0.5) / half; // [-1, 1]
      for (int x = 0; x < size; x++) {
        final nx = (x - half + 0.5) / half; // [-1, 1]
        final dist = math.sqrt(nx * nx + ny * ny);
        double alpha = 0.0;

        switch (kind) {
          case BrushTipKind.graphite6b:
            // Tilted graphite ellipse + cold-press paper tooth grain
            final ex = nx * 1.05;
            final ey = ny * 1.32;
            final eDist = math.sqrt(ex * ex + ey * ey);
            if (eDist < 1.0) {
              final edge = (1.0 - eDist).clamp(0.0, 1.0);
              final coarse = _fbm(x * 0.24, y * 0.24, 17);
              final fine = _hash2d(x, y, 91);
              final tooth = (coarse * 0.68 + fine * 0.32);
              // Break up edges organically like graphite catching paper tooth
              final threshold = 0.22 + (1.0 - edge) * 0.52;
              alpha = tooth > threshold
                  ? ((tooth - threshold) / (1.0 - threshold) *
                          math.pow(edge, 0.45))
                      .clamp(0.0, 1.0)
                  : 0.0;
            }
            break;

          case BrushTipKind.charcoal:
            // Ragged dry charcoal stick with heavy gritty voids
            final wobble = (_fbm(x * 0.14, y * 0.14, 53) - 0.5) * 0.34;
            final rDist = dist + wobble;
            if (rDist < 0.96) {
              final edge = ((0.96 - rDist) / 0.96).clamp(0.0, 1.0);
              final grit = _fbm(x * 0.32, y * 0.32, 103);
              final speckle = _hash2d(x, y, 211);
              final mask = grit * 0.62 + speckle * 0.38;
              final cut = 0.30 + (1.0 - edge) * 0.48;
              alpha = mask > cut
                  ? (((mask - cut) / (1.0 - cut)) * 1.15).clamp(0.0, 1.0)
                  : 0.0;
            }
            break;

          case BrushTipKind.softAirbrush:
            if (dist < 1.0) {
              final g = math.exp(-dist * dist * 4.4);
              final edgeFade = (1.0 - dist).clamp(0.0, 1.0);
              alpha = (g * math.pow(edgeFade, 0.35)).clamp(0.0, 1.0);
            }
            break;

          case BrushTipKind.oilBristle:
            double peak = 0.0;
            for (final b in bristles) {
              final dx = nx - b.$1;
              final dy = ny - b.$2;
              final bd = math.sqrt(dx * dx + dy * dy) / b.$3;
              if (bd < 1.0) {
                final v = (1.0 - bd * bd) * b.$4;
                if (v > peak) peak = v;
              }
            }
            if (peak > 0) {
              final grain = 0.72 + 0.28 * _fbm(x * 0.20, y * 0.20, 307);
              alpha = (peak * grain).clamp(0.0, 1.0);
            }
            break;

          case BrushTipKind.watercolorDab:
            // Organic wet drop with darker pigment pooling along perimeter
            final wobble = (_fbm(x * 0.11, y * 0.11, 701) - 0.5) * 0.24;
            final wDist = dist + wobble;
            if (wDist < 0.94) {
              final norm = (wDist / 0.94).clamp(0.0, 1.0);
              final inner = 0.42 * (1.0 - norm * 0.25);
              // Pigment edge ring peaks around norm = 0.80..0.92
              final ringDelta = (norm - 0.84) / 0.11;
              final wetEdge = 0.56 * math.exp(-ringDelta * ringDelta);
              final outerSoft =
                  norm > 0.86 ? ((1.0 - norm) / 0.14).clamp(0.0, 1.0) : 1.0;
              final paper = 0.78 + 0.22 * _fbm(x * 0.22, y * 0.22, 809);
              alpha = ((inner + wetEdge) * outerSoft * paper).clamp(0.0, 1.0);
            }
            break;

          case BrushTipKind.splatterDrop:
            double maxDrop = 0.0;
            for (final d in drops) {
              final dx = nx - d.$1;
              final dy = ny - d.$2;
              final dd = math.sqrt(dx * dx + dy * dy) / d.$3;
              if (dd < 1.0) {
                final v = dd < 0.72 ? 1.0 : ((1.0 - dd) / 0.28).clamp(0.0, 1.0);
                if (v > maxDrop) maxDrop = v;
              }
            }
            alpha = maxDrop;
            break;
        }

        final idx = (y * size + x) * 4;
        rgba[idx] = 255;
        rgba[idx + 1] = 255;
        rgba[idx + 2] = 255;
        rgba[idx + 3] = (alpha * 255).round().clamp(0, 255);
      }
    }
    return rgba;
  }
}
