import 'package:material_ui/material_ui.dart';
import '../theme/inkmind_theme.dart';

/// Procreate-inspired Studio Color Picker with interactive Saturation/Value
/// canvas, Hue spectrum bar, Hex readout, and curated artistic palettes.
Future<void> showStudioColorPickerDialog({
  required BuildContext context,
  required Color initialColor,
  required ValueChanged<Color> onColorSelected,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => _StudioColorPickerDialog(
      initialColor: initialColor,
      onColorSelected: onColorSelected,
    ),
  );
}

class _StudioColorPickerDialog extends StatefulWidget {
  final Color initialColor;
  final ValueChanged<Color> onColorSelected;

  const _StudioColorPickerDialog({
    required this.initialColor,
    required this.onColorSelected,
  });

  @override
  State<_StudioColorPickerDialog> createState() =>
      _StudioColorPickerDialogState();
}

class _StudioColorPickerDialogState extends State<_StudioColorPickerDialog> {
  late HSVColor _hsv;

  static const _palettes = <(String, List<Color>)>[
    (
      '学习批注经典',
      [
        Color(0xFF18181B),
        Color(0xFFDC2626),
        Color(0xFF2563EB),
        Color(0xFF15803D),
        Color(0xFFEAB308),
        Color(0xFF9333EA),
        Color(0xFFEA580C),
      ],
    ),
    (
      '水彩莫兰迪',
      [
        Color(0xFF475569),
        Color(0xFF7C8B99),
        Color(0xFFB5838D),
        Color(0xFFD4A373),
        Color(0xFF84A59D),
        Color(0xFF6D597A),
        Color(0xFFE5989B),
      ],
    ),
    (
      '暗夜霓虹高亮',
      [
        Color(0xFF38BDF8),
        Color(0xFFA78BFA),
        Color(0xFFF472B6),
        Color(0xFF34D399),
        Color(0xFFFACC15),
        Color(0xFFFB7185),
        Color(0xFFFAFAFA),
      ],
    ),
  ];

  @override
  void initState() {
    super.initState();
    _hsv = HSVColor.fromColor(widget.initialColor);
  }

  void _applyHsv(HSVColor next) {
    setState(() => _hsv = next);
    widget.onColorSelected(next.toColor());
  }

  String _hexString(Color color) {
    final rgb = color.toARGB32() & 0xFFFFFF;
    return '#${rgb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  @override
  Widget build(BuildContext context) {
    final c = InkMindColors.of(context);
    final current = _hsv.toColor();

    return AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
      contentPadding: const EdgeInsets.fromLTRB(20, 6, 20, 18),
      title: Row(
        children: [
          Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: current,
              border: Border.all(color: c.borderStrong),
            ),
          ),
          const SizedBox(width: 10),
          const Text('调色盘'),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
            decoration: BoxDecoration(
              color: c.surfaceSubtle,
              borderRadius: BorderRadius.circular(5),
            ),
            child: Text(
              _hexString(current),
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: c.textSecondary,
                fontFeatures: InkMindTheme.tabularFigures,
              ),
            ),
          ),
          const Spacer(),
          IconButton(
            tooltip: '关闭',
            icon: const Icon(Icons.close_rounded, size: 18),
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
      content: SizedBox(
        width: 340,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 2D Saturation / Value Picker Square
              LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth;
                  const height = 160.0;
                  void pickAt(Offset local) {
                    final s = (local.dx / width).clamp(0.0, 1.0);
                    final v = (1.0 - local.dy / height).clamp(0.0, 1.0);
                    _applyHsv(_hsv.withSaturation(s).withValue(v));
                  }

                  return GestureDetector(
                    onPanDown: (d) => pickAt(d.localPosition),
                    onPanUpdate: (d) => pickAt(d.localPosition),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(InkMindRadius.md),
                      child: SizedBox(
                        width: width,
                        height: height,
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: CustomPaint(
                                painter: _SvBoxPainter(hue: _hsv.hue),
                              ),
                            ),
                            Positioned(
                              left: (_hsv.saturation * width - 8)
                                  .clamp(0.0, width - 16),
                              top: ((1.0 - _hsv.value) * height - 8)
                                  .clamp(0.0, height - 16),
                              child: Container(
                                width: 16,
                                height: 16,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: current,
                                  border: Border.all(
                                    color: Colors.white,
                                    width: 2.2,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(alpha: 0.4),
                                      blurRadius: 4,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 12),
              // Rainbow Hue Slider Bar
              LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth;
                  const height = 18.0;
                  void pickHue(Offset local) {
                    final hue = (local.dx / width).clamp(0.0, 1.0) * 360.0;
                    _applyHsv(_hsv.withHue(hue));
                  }

                  return GestureDetector(
                    onPanDown: (d) => pickHue(d.localPosition),
                    onPanUpdate: (d) => pickHue(d.localPosition),
                    child: SizedBox(
                      width: width,
                      height: height,
                      child: Stack(
                        alignment: Alignment.centerLeft,
                        children: [
                          Container(
                            height: 12,
                            decoration: BoxDecoration(
                              borderRadius:
                                  BorderRadius.circular(InkMindRadius.pill),
                              gradient: const LinearGradient(
                                colors: [
                                  Color(0xFFFF0000),
                                  Color(0xFFFFFF00),
                                  Color(0xFF00FF00),
                                  Color(0xFF00FFFF),
                                  Color(0xFF0000FF),
                                  Color(0xFFFF00FF),
                                  Color(0xFFFF0000),
                                ],
                              ),
                            ),
                          ),
                          Positioned(
                            left: ((_hsv.hue / 360.0) * width - 8)
                                .clamp(0.0, width - 16),
                            child: Container(
                              width: 16,
                              height: 16,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: HSVColor.fromAHSV(1, _hsv.hue, 1, 1)
                                    .toColor(),
                                border:
                                    Border.all(color: Colors.white, width: 2.2),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.35),
                                    blurRadius: 4,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 16),
              // Curated Artistic Palettes
              for (final group in _palettes) ...[
                Text(
                  group.$1,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: c.textSecondary,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (final swatch in group.$2)
                      GestureDetector(
                        onTap: () => _applyHsv(HSVColor.fromColor(swatch)),
                        child: MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: Container(
                            width: 32,
                            height: 26,
                            decoration: BoxDecoration(
                              color: swatch,
                              borderRadius:
                                  BorderRadius.circular(InkMindRadius.sm),
                              border: Border.all(
                                color: current.toARGB32() == swatch.toARGB32()
                                    ? c.textPrimary
                                    : Colors.black.withValues(alpha: 0.14),
                                width: current.toARGB32() == swatch.toARGB32()
                                    ? 2
                                    : 0.8,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SvBoxPainter extends CustomPainter {
  final double hue;

  const _SvBoxPainter({required this.hue});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final pureHue = HSVColor.fromAHSV(1.0, hue, 1.0, 1.0).toColor();

    // Horizontal white -> pure hue
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          colors: [Colors.white, pureHue],
        ).createShader(rect),
    );

    // Vertical transparent -> black
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.transparent, Colors.black],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _SvBoxPainter oldDelegate) =>
      oldDelegate.hue != hue;
}
