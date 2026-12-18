import 'package:material_ui/material_ui.dart';
import '../models/stroke.dart';
import '../theme/inkmind_theme.dart';

/// Floating Swiss Monochrome ink toolbar dock.
///
/// Follows concentric radius geometry (outer 12px = inner 8px + 4px padding),
/// groups related controls with crisp 1px hairlines, replaces text width chips
/// with intuitive size-scaled dot selectors, and stays scrollable on narrow
/// viewports so controls never clip.
class FloatingInkToolbar extends StatelessWidget {
  final InkTool activeTool;
  final Color activeColor;
  final double strokeWidthRatio;
  final bool stylusOnlyMode;
  final bool canUndo;
  final bool canRedo;
  final ValueChanged<InkTool> onToolChanged;
  final ValueChanged<Color> onColorChanged;
  final ValueChanged<double> onWidthChanged;
  final ValueChanged<bool> onStylusOnlyChanged;
  final VoidCallback onUndo;
  final VoidCallback onRedo;

  const FloatingInkToolbar({
    super.key,
    required this.activeTool,
    required this.activeColor,
    required this.strokeWidthRatio,
    required this.stylusOnlyMode,
    required this.canUndo,
    required this.canRedo,
    required this.onToolChanged,
    required this.onColorChanged,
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

  @override
  Widget build(BuildContext context) {
    final c = InkMindColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      constraints: const BoxConstraints(maxWidth: 740),
      padding: const EdgeInsets.all(4), // 4px inset + 8px inner radius = 12px outer
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(InkMindRadius.xl),
        border: Border.all(color: c.border),
        boxShadow: [
          BoxShadow(
            color: c.shadowColor,
            blurRadius: isDark ? 18 : 14,
            offset: const Offset(0, 4),
          ),
          BoxShadow(
            color: c.shadowColor.withValues(alpha: isDark ? 0.25 : 0.05),
            blurRadius: 3,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Group 1: Primary Tools
            _ToolButton(
              icon: Icons.pan_tool_outlined,
              label: '浏览',
              tooltip: '浏览与滚页模式',
              selected: activeTool == InkTool.pan,
              onTap: () => onToolChanged(InkTool.pan),
            ),
            const SizedBox(width: 2),
            _ToolButton(
              icon: Icons.edit_outlined,
              label: '钢笔',
              tooltip: '压感钢笔',
              selected: activeTool == InkTool.pen,
              onTap: () => onToolChanged(InkTool.pen),
            ),
            const SizedBox(width: 2),
            _ToolButton(
              icon: Icons.border_color_outlined,
              label: '荧光笔',
              tooltip: '荧光高亮笔',
              selected: activeTool == InkTool.highlighter,
              onTap: () => onToolChanged(InkTool.highlighter),
            ),
            const SizedBox(width: 2),
            _ToolButton(
              icon: Icons.cleaning_services_outlined,
              label: '橡皮',
              tooltip: '笔迹橡皮擦',
              selected: activeTool == InkTool.eraser,
              onTap: () => onToolChanged(InkTool.eraser),
            ),

            _DockDivider(color: c.border),

            // Group 2: Visual Stroke Width Dots
            for (final preset in widthPresets) ...[
              _WidthDotButton(
                tooltip: preset.$1,
                dotSize: preset.$3,
                selected: (strokeWidthRatio - preset.$2).abs() < 0.0005,
                onTap: () => onWidthChanged(preset.$2),
              ),
              const SizedBox(width: 2),
            ],

            _DockDivider(color: c.border),

            // Group 3: Ink Color Swatches
            for (final swatch in palette) ...[
              _ColorSwatchButton(
                tooltip: swatch.$1,
                color: swatch.$2,
                selected: activeColor.toARGB32() == swatch.$2.toARGB32(),
                onTap: () => onColorChanged(swatch.$2),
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

class _ToolButton extends StatefulWidget {
  final IconData icon;
  final String label;
  final String tooltip;
  final bool selected;
  final VoidCallback onTap;

  const _ToolButton({
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.selected,
    required this.onTap,
  });

  @override
  State<_ToolButton> createState() => _ToolButtonState();
}

class _ToolButtonState extends State<_ToolButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final c = InkMindColors.of(context);
    final bg = widget.selected
        ? c.surfaceSelected
        : _hovered
            ? c.surfaceSubtle
            : Colors.transparent;
    final fg = widget.selected ? c.onSurfaceSelected : c.textSecondary;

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
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(InkMindRadius.md),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(widget.icon, size: 15, color: fg),
                const SizedBox(width: 5),
                Text(
                  widget.label,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight:
                        widget.selected ? FontWeight.w600 : FontWeight.w500,
                    color: fg,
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
            width: 30,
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
            padding: const EdgeInsets.symmetric(horizontal: 9),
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
                const SizedBox(width: 5),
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
