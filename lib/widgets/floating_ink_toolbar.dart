import 'package:material_ui/material_ui.dart';
import '../brushes/brush_preset.dart';
import '../models/stroke.dart';
import '../theme/inkmind_theme.dart';

/// Floating Studio Ink Toolbar dock with Procreate-inspired Brush Library
/// access, Eraser mode switcher, visual stroke width dots, quick swatches +
/// full Studio Color Picker trigger, stylus-only toggle, and undo/redo.
class FloatingInkToolbar extends StatelessWidget {
  final InkTool activeTool;
  final ActiveBrushSettings? brushSettings;
  final EraserMode eraserMode;
  final Color activeColor;
  final double strokeWidthRatio;
  final bool stylusOnlyMode;
  final bool canUndo;
  final bool canRedo;
  final ValueChanged<InkTool> onToolChanged;
  final VoidCallback? onOpenBrushLibrary;
  final ValueChanged<EraserMode>? onEraserModeChanged;
  final ValueChanged<Color> onColorChanged;
  final VoidCallback? onOpenColorPicker;
  final ValueChanged<double> onWidthChanged;
  final ValueChanged<bool> onStylusOnlyChanged;
  final VoidCallback onUndo;
  final VoidCallback onRedo;

  const FloatingInkToolbar({
    super.key,
    required this.activeTool,
    this.brushSettings,
    this.eraserMode = EraserMode.wholeStroke,
    required this.activeColor,
    required this.strokeWidthRatio,
    required this.stylusOnlyMode,
    required this.canUndo,
    required this.canRedo,
    required this.onToolChanged,
    this.onOpenBrushLibrary,
    this.onEraserModeChanged,
    required this.onColorChanged,
    this.onOpenColorPicker,
    required this.onWidthChanged,
    required this.onStylusOnlyChanged,
    required this.onUndo,
    required this.onRedo,
  });

  static const palette = [
    ('墨黑', Color(0xFF18181B)),
    ('朱红', Color(0xFFDC2626)),
    ('钴蓝', Color(0xFF2563EB)),
    ('森绿', Color(0xFF15803D)),
    ('琥珀', Color(0xFFEAB308)),
  ];

  static const widthPresets = [
    ('细笔锋', 0.0024, 4.5),
    ('标准', 0.0038, 7.5),
    ('粗笔锋', 0.0062, 11.0),
  ];

  List<(String, double, double)> _resolvedWidthPresets() {
    final preset = brushSettings?.preset;
    if (preset == null) return widthPresets;
    final min = preset.minWidthRatio;
    final max = preset.maxWidthRatio;
    final medium = preset.defaultWidthRatio.clamp(min, max);
    final small = min + (medium - min) * 0.42;
    final large = medium + (max - medium) * 0.56;
    return [
      ('细', small, 4.5),
      ('中', medium, 7.5),
      ('粗', large, 11.0),
    ];
  }

  int? _selectedWidthIndex(
    List<(String, double, double)> widths,
    BrushPreset activePreset,
  ) {
    final span = (activePreset.maxWidthRatio - activePreset.minWidthRatio)
        .clamp(0.001, 1.0);
    final tolerance = span * 0.055;
    int? bestIdx;
    double bestDiff = double.infinity;
    for (int i = 0; i < widths.length; i++) {
      final diff = (strokeWidthRatio - widths[i].$2).abs();
      if (diff <= tolerance && diff < bestDiff) {
        bestDiff = diff;
        bestIdx = i;
      }
    }
    return bestIdx;
  }

  @override
  Widget build(BuildContext context) {
    final c = InkMindColors.of(context);
    final activePreset = brushSettings?.preset ?? BrushCatalog.byId('technical_pen');
    final widths = _resolvedWidthPresets();
    final isCustomColor = !palette.any(
      (s) => s.$2.toARGB32() == activeColor.toARGB32(),
    );

    return InkMindSurface(
      constraints: const BoxConstraints(maxWidth: 860),
      padding: const EdgeInsets.all(4), // outer 12px = inner 8px + 4px pad
      borderRadius: InkMindRadius.xl,
      frosted: true,
      elevated: true,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Group 1: Primary Tools & Brush Library Trigger
            _ToolButton(
              icon: Icons.pan_tool_outlined,
              label: '浏览',
              tooltip: '浏览与滚页模式',
              selected: activeTool == InkTool.pan,
              onTap: () => onToolChanged(InkTool.pan),
            ),
            const SizedBox(width: 2),
            _ToolButton(
              icon: activePreset.category.icon,
              label: activePreset.name,
              tooltip: activeTool == InkTool.pen
                  ? '再次点击打开 Procreate 风格笔刷库（12 款笔刷 + 精调）'
                  : '切换到「${activePreset.name}」书写/绘画',
              selected: activeTool == InkTool.pen,
              trailingChevron: onOpenBrushLibrary != null,
              onTap: () {
                if (activeTool == InkTool.pen && onOpenBrushLibrary != null) {
                  onOpenBrushLibrary!();
                } else {
                  onToolChanged(InkTool.pen);
                }
              },
            ),
            if (onOpenBrushLibrary != null) ...[
              const SizedBox(width: 2),
              _IconActionButton(
                icon: Icons.collections_bookmark_outlined,
                tooltip: '打开笔刷库（12 款专业笔刷与精调）',
                enabled: true,
                onTap: onOpenBrushLibrary!,
              ),
            ],
            const SizedBox(width: 2),
            _ToolButton(
              icon: Icons.border_color_outlined,
              label: '荧光笔',
              tooltip: '防遮挡荧光笔',
              selected: activeTool == InkTool.highlighter,
              onTap: () => onToolChanged(InkTool.highlighter),
            ),
            const SizedBox(width: 2),
            if (onEraserModeChanged != null && activeTool == InkTool.eraser)
              PopupMenuButton<EraserMode>(
                tooltip: '选择橡皮擦模式（当前：${eraserMode.label}）',
                onSelected: onEraserModeChanged,
                itemBuilder: (_) => [
                  for (final m in EraserMode.values)
                    PopupMenuItem(
                      value: m,
                      child: Row(
                        children: [
                          Icon(
                            m == eraserMode
                                ? Icons.check_rounded
                                : Icons.cleaning_services_outlined,
                            size: 15,
                            color: m == eraserMode
                                ? c.accentText
                                : c.textSecondary,
                          ),
                          const SizedBox(width: 8),
                          Text(m.label),
                        ],
                      ),
                    ),
                ],
                child: _ToolButtonVisual(
                  icon: Icons.cleaning_services_outlined,
                  label: eraserMode == EraserMode.wholeStroke
                      ? '橡皮'
                      : eraserMode == EraserMode.partial
                          ? '局部擦'
                          : '擦荧光',
                  selected: true,
                  trailingChevron: true,
                ),
              )
            else
              _ToolButton(
                icon: Icons.cleaning_services_outlined,
                label: '橡皮',
                tooltip: '智能橡皮擦（选中后再点可切局部擦/只擦荧光笔）',
                selected: activeTool == InkTool.eraser,
                onTap: () => onToolChanged(InkTool.eraser),
              ),

            _DockDivider(color: c.border),

            // Group 2: Visual Stroke Width Dots
            for (int i = 0; i < widths.length; i++) ...[
              _WidthDotButton(
                tooltip: widths[i].$1,
                dotSize: widths[i].$3,
                selected: _selectedWidthIndex(widths, activePreset) == i,
                onTap: () => onWidthChanged(widths[i].$2),
              ),
              const SizedBox(width: 2),
            ],

            _DockDivider(color: c.border),

            // Group 3: Quick Ink Swatches + Studio Color Wheel
            for (final swatch in palette) ...[
              _ColorSwatchButton(
                tooltip: swatch.$1,
                color: swatch.$2,
                selected: activeColor.toARGB32() == swatch.$2.toARGB32(),
                onTap: () => onColorChanged(swatch.$2),
              ),
              const SizedBox(width: 2),
            ],
            if (onOpenColorPicker != null) ...[
              _ColorWheelTrigger(
                currentColor: activeColor,
                isCustomActive: isCustomColor,
                onTap: onOpenColorPicker!,
              ),
              const SizedBox(width: 2),
            ],

            _DockDivider(color: c.border),

            // Group 4: Stylus-Only Palm Rejection Toggle
            _StylusToggleButton(
              active: stylusOnlyMode,
              onTap: () => onStylusOnlyChanged(!stylusOnlyMode),
            ),

            _DockDivider(color: c.border),

            // Group 5: Undo / Redo
            _IconActionButton(
              icon: Icons.undo_rounded,
              tooltip: '撤销上一笔',
              enabled: canUndo,
              onTap: onUndo,
            ),
            const SizedBox(width: 2),
            _IconActionButton(
              icon: Icons.redo_rounded,
              tooltip: '重做',
              enabled: canRedo,
              onTap: onRedo,
            ),
          ],
        ),
      ),
    );
  }
}

class _DockDivider extends StatelessWidget {
  final Color color;

  const _DockDivider({required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 20,
      margin: const EdgeInsets.symmetric(horizontal: 6),
      color: color,
    );
  }
}

class _ToolButtonVisual extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final bool hovered;
  final bool trailingChevron;

  const _ToolButtonVisual({
    required this.icon,
    required this.label,
    required this.selected,
    this.hovered = false,
    this.trailingChevron = false,
  });

  @override
  Widget build(BuildContext context) {
    final c = InkMindColors.of(context);
    final bg = selected
        ? c.surfaceSelected
        : hovered
            ? c.surfaceSubtle
            : Colors.transparent;
    final fg = selected ? c.onSurfaceSelected : c.textSecondary;

    return AnimatedContainer(
      duration: InkMindMotion.resolve(context, InkMindMotion.fast),
      curve: InkMindMotion.easeOut,
      height: 32,
      padding: EdgeInsets.only(
        left: 9,
        right: trailingChevron ? 6 : 9,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(InkMindRadius.md),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: fg),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: fg,
            ),
          ),
          if (trailingChevron) ...[
            const SizedBox(width: 2),
            Icon(Icons.keyboard_arrow_down_rounded, size: 14, color: fg),
          ],
        ],
      ),
    );
  }
}

class _ToolButton extends StatefulWidget {
  final IconData icon;
  final String label;
  final String tooltip;
  final bool selected;
  final bool trailingChevron;
  final VoidCallback onTap;

  const _ToolButton({
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.selected,
    this.trailingChevron = false,
    required this.onTap,
  });

  @override
  State<_ToolButton> createState() => _ToolButtonState();
}

class _ToolButtonState extends State<_ToolButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: _ToolButtonVisual(
            icon: widget.icon,
            label: widget.label,
            selected: widget.selected,
            hovered: _hovered,
            trailingChevron: widget.trailingChevron,
          ),
        ),
      ),
    );
  }
}

class _WidthDotButton extends StatefulWidget {
  final String tooltip;
  final double dotSize;
  final bool selected;
  final VoidCallback onTap;

  const _WidthDotButton({
    required this.tooltip,
    required this.dotSize,
    required this.selected,
    required this.onTap,
  });

  @override
  State<_WidthDotButton> createState() => _WidthDotButtonState();
}

class _WidthDotButtonState extends State<_WidthDotButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final c = InkMindColors.of(context);
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: InkMindMotion.resolve(context, InkMindMotion.fast),
            curve: InkMindMotion.easeOut,
            width: 28,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: widget.selected
                  ? c.surfaceSubtle
                  : _hovered
                      ? c.surfaceSubtle.withValues(alpha: 0.65)
                      : Colors.transparent,
              borderRadius: BorderRadius.circular(InkMindRadius.md),
              border: widget.selected
                  ? Border.all(color: c.borderStrong, width: 1)
                  : null,
            ),
            child: Container(
              width: widget.dotSize,
              height: widget.dotSize,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: widget.selected ? c.textPrimary : c.textSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ColorSwatchButton extends StatefulWidget {
  final String tooltip;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  const _ColorSwatchButton({
    required this.tooltip,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  @override
  State<_ColorSwatchButton> createState() => _ColorSwatchButtonState();
}

class _ColorSwatchButtonState extends State<_ColorSwatchButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final c = InkMindColors.of(context);
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: InkMindMotion.resolve(context, InkMindMotion.fast),
            curve: InkMindMotion.easeOut,
            width: 26,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _hovered ? c.surfaceSubtle : Colors.transparent,
              borderRadius: BorderRadius.circular(InkMindRadius.md),
            ),
            child: Container(
              width: 20,
              height: 20,
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: widget.selected ? c.textPrimary : Colors.transparent,
                  width: 1.5,
                ),
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.color,
                  border: Border.all(
                    color: Colors.black.withValues(alpha: 0.14),
                    width: 0.8,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ColorWheelTrigger extends StatefulWidget {
  final Color currentColor;
  final bool isCustomActive;
  final VoidCallback onTap;

  const _ColorWheelTrigger({
    required this.currentColor,
    required this.isCustomActive,
    required this.onTap,
  });

  @override
  State<_ColorWheelTrigger> createState() => _ColorWheelTriggerState();
}

class _ColorWheelTriggerState extends State<_ColorWheelTrigger> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final c = InkMindColors.of(context);
    return Tooltip(
      message: '打开专业调色盘（自由取色 + 莫兰迪/霓虹色板）',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: InkMindMotion.resolve(context, InkMindMotion.fast),
            width: 28,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _hovered ? c.surfaceSubtle : Colors.transparent,
              borderRadius: BorderRadius.circular(InkMindRadius.md),
            ),
            child: Container(
              width: 20,
              height: 20,
              padding: const EdgeInsets.all(2.4),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const SweepGradient(
                  colors: [
                    Color(0xFFFF3B30),
                    Color(0xFFFFCC00),
                    Color(0xFF34C759),
                    Color(0xFF00C7BE),
                    Color(0xFF007AFF),
                    Color(0xFFAF52DE),
                    Color(0xFFFF3B30),
                  ],
                ),
                border: widget.isCustomActive
                    ? Border.all(color: c.textPrimary, width: 1.4)
                    : null,
              ),
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.isCustomActive ? widget.currentColor : c.surface,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StylusToggleButton extends StatefulWidget {
  final bool active;
  final VoidCallback onTap;

  const _StylusToggleButton({
    required this.active,
    required this.onTap,
  });

  @override
  State<_StylusToggleButton> createState() => _StylusToggleButtonState();
}

class _StylusToggleButtonState extends State<_StylusToggleButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final c = InkMindColors.of(context);
    return Tooltip(
      message: '仅笔书写：开启后手写笔写字，手指直接翻页缩放（防误触）',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: InkMindMotion.resolve(context, InkMindMotion.fast),
            curve: InkMindMotion.easeOut,
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: widget.active
                  ? c.accentSubtle
                  : _hovered
                      ? c.surfaceSubtle
                      : Colors.transparent,
              borderRadius: BorderRadius.circular(InkMindRadius.md),
              border: Border.all(
                color: widget.active
                    ? c.accent.withValues(alpha: 0.35)
                    : Colors.transparent,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.draw_outlined,
                  size: 14.5,
                  color: widget.active ? c.accentText : c.textSecondary,
                ),
                const SizedBox(width: 4),
                Text(
                  '仅笔',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight:
                        widget.active ? FontWeight.w600 : FontWeight.w500,
                    color: widget.active ? c.accentText : c.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _IconActionButton extends StatefulWidget {
  final IconData icon;
  final String tooltip;
  final bool enabled;
  final VoidCallback onTap;

  const _IconActionButton({
    required this.icon,
    required this.tooltip,
    required this.enabled,
    required this.onTap,
  });

  @override
  State<_IconActionButton> createState() => _IconActionButtonState();
}

class _IconActionButtonState extends State<_IconActionButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final c = InkMindColors.of(context);
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor:
            widget.enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.enabled ? widget.onTap : null,
          child: AnimatedContainer(
            duration: InkMindMotion.resolve(context, InkMindMotion.fast),
            curve: InkMindMotion.easeOut,
            width: 30,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: widget.enabled && _hovered
                  ? c.surfaceSubtle
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(InkMindRadius.md),
            ),
            child: Icon(
              widget.icon,
              size: 17,
              color: widget.enabled
                  ? c.textPrimary
                  : c.textMuted.withValues(alpha: 0.4),
            ),
          ),
        ),
      ),
    );
  }
}
