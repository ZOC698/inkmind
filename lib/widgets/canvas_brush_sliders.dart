import 'package:material_ui/material_ui.dart';
import '../brushes/brush_preset.dart';
import '../theme/inkmind_theme.dart';

/// Procreate-inspired vertical Size & Opacity floating slider dock positioned
/// cleanly along the left edge of the PDF canvas while drawing.
class CanvasBrushSliders extends StatefulWidget {
  final ActiveBrushSettings settings;
  final Color activeColor;
  final ValueChanged<double> onWidthChanged;
  final ValueChanged<double> onOpacityChanged;

  const CanvasBrushSliders({
    super.key,
    required this.settings,
    required this.activeColor,
    required this.onWidthChanged,
    required this.onOpacityChanged,
  });

  @override
  State<CanvasBrushSliders> createState() => _CanvasBrushSlidersState();
}

class _CanvasBrushSlidersState extends State<CanvasBrushSliders> {
  bool _draggingSize = false;
  bool _draggingOpacity = false;

  @override
  Widget build(BuildContext context) {
    final c = InkMindColors.of(context);
    final preset = widget.settings.preset;
    final sizeNorm = ((widget.settings.widthRatio - preset.minWidthRatio) /
            (preset.maxWidthRatio - preset.minWidthRatio))
        .clamp(0.0, 1.0);
    final opacityNorm = ((widget.settings.opacity - 0.10) / 0.90).clamp(0.0, 1.0);

    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        InkMindSurface(
          borderRadius: InkMindRadius.xl,
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 10),
          frosted: true,
          elevated: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Size vertical slider
              Tooltip(
                message: '笔刷大小（上下拖动）',
                child: _VerticalTrackSlider(
                  value: sizeNorm,
                  label: '粗细',
                  accentColor: c.accent,
                  onDragStateChanged: (v) => setState(() => _draggingSize = v),
                  onChanged: (norm) {
                    final next = preset.minWidthRatio +
                        norm * (preset.maxWidthRatio - preset.minWidthRatio);
                    widget.onWidthChanged(next);
                  },
                ),
              ),
              Container(
                width: 18,
                height: 1,
                margin: const EdgeInsets.symmetric(vertical: 8),
                color: c.border,
              ),
              // Opacity vertical slider
              Tooltip(
                message: '不透明度（上下拖动）',
                child: _VerticalTrackSlider(
                  value: opacityNorm,
                  label: '透明',
                  accentColor: c.textPrimary,
                  onDragStateChanged: (v) =>
                      setState(() => _draggingOpacity = v),
                  onChanged: (norm) {
                    widget.onOpacityChanged(0.10 + norm * 0.90);
                  },
                ),
              ),
            ],
          ),
        ),
        if (_draggingSize || _draggingOpacity) ...[
          const SizedBox(width: 10),
          InkMindSurface(
            borderRadius: InkMindRadius.md,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            frosted: true,
            elevated: true,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_draggingSize) ...[
                  Container(
                    width: (6 + sizeNorm * 20).clamp(6.0, 26.0),
                    height: (6 + sizeNorm * 20).clamp(6.0, 26.0),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: widget.activeColor
                          .withValues(alpha: widget.settings.opacity),
                      border: Border.all(
                        color: Colors.black.withValues(alpha: 0.14),
                        width: 0.8,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Text(
                  _draggingSize
                      ? '大小 ${(sizeNorm * 100).round()}%'
                      : '不透明度 ${(widget.settings.opacity * 100).round()}%',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: c.textPrimary,
                    fontFeatures: InkMindTheme.tabularFigures,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _VerticalTrackSlider extends StatelessWidget {
  final double value; // 0..1 (bottom to top)
  final String label;
  final Color accentColor;
  final ValueChanged<double> onChanged;
  final ValueChanged<bool> onDragStateChanged;

  const _VerticalTrackSlider({
    required this.value,
    required this.label,
    required this.accentColor,
    required this.onChanged,
    required this.onDragStateChanged,
  });

  static const double _trackHeight = 96;

  void _updateFromDy(double dy) {
    final norm = (1.0 - dy / _trackHeight).clamp(0.0, 1.0);
    onChanged(norm);
  }

  @override
  Widget build(BuildContext context) {
    final c = InkMindColors.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        MouseRegion(
          cursor: SystemMouseCursors.resizeUpDown,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onVerticalDragStart: (d) {
              onDragStateChanged(true);
              _updateFromDy(d.localPosition.dy);
            },
            onVerticalDragUpdate: (d) => _updateFromDy(d.localPosition.dy),
            onVerticalDragEnd: (_) => onDragStateChanged(false),
            onVerticalDragCancel: () => onDragStateChanged(false),
            onTapDown: (d) => _updateFromDy(d.localPosition.dy),
            child: SizedBox(
              width: 26,
              height: _trackHeight,
              child: Stack(
                alignment: Alignment.bottomCenter,
                children: [
                  Container(
                    width: 6,
                    height: _trackHeight,
                    decoration: BoxDecoration(
                      color: c.surfaceHover,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  Container(
                    width: 6,
                    height: (value * _trackHeight).clamp(4.0, _trackHeight),
                    decoration: BoxDecoration(
                      color: accentColor,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  Positioned(
                    bottom: (value * (_trackHeight - 12))
                        .clamp(0.0, _trackHeight - 12),
                    child: Container(
                      width: 14,
                      height: 12,
                      decoration: BoxDecoration(
                        color: c.surface,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: c.borderStrong, width: 1.2),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 5),
        Text(
          label,
          style: TextStyle(
            fontSize: 9.5,
            fontWeight: FontWeight.w600,
            color: c.textMuted,
          ),
        ),
      ],
    );
  }
}
