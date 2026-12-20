import 'dart:async';
import 'package:material_ui/material_ui.dart';
import '../brushes/brush_engine.dart';
import '../brushes/brush_preset.dart';
import '../brushes/brush_tip_cache.dart';
import '../theme/inkmind_theme.dart';

/// Opens the Procreate-inspired Brush Library & Studio modal where users can
/// browse 12 curated brushes across 4 categories with live rendered stroke
/// previews, and fine-tune size, opacity, pressure dynamics, streamline & grain.
Future<void> showBrushLibraryDialog({
  required BuildContext context,
  required ActiveBrushSettings initialSettings,
  required Color activeColor,
  required ValueChanged<ActiveBrushSettings> onChanged,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => _BrushLibraryDialog(
      initialSettings: initialSettings,
      activeColor: activeColor,
      onChanged: onChanged,
    ),
  );
}

class _BrushLibraryDialog extends StatefulWidget {
  final ActiveBrushSettings initialSettings;
  final Color activeColor;
  final ValueChanged<ActiveBrushSettings> onChanged;

  const _BrushLibraryDialog({
    required this.initialSettings,
    required this.activeColor,
    required this.onChanged,
  });

  @override
  State<_BrushLibraryDialog> createState() => _BrushLibraryDialogState();
}

class _BrushLibraryDialogState extends State<_BrushLibraryDialog> {
  late ActiveBrushSettings _settings;
  late BrushCategory _selectedCategory;
  bool _showStudioTuner = false;

  @override
  void initState() {
    super.initState();
    _settings = widget.initialSettings;
    _selectedCategory = _settings.preset.category;
    BrushTipCache.instance.addListener(_onTipsUpdated);
    unawaited(BrushTipCache.instance.ensureLoaded());
  }

  void _onTipsUpdated() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    BrushTipCache.instance.removeListener(_onTipsUpdated);
    super.dispose();
  }

  void _update(ActiveBrushSettings next) {
    setState(() => _settings = next);
    widget.onChanged(next);
  }

  void _selectPreset(BrushPreset preset) {
    final next = ActiveBrushSettings.fromPreset(preset);
    _update(next);
  }

  @override
  Widget build(BuildContext context) {
    final c = InkMindColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final categoryBrushes = BrushCatalog.byCategory(_selectedCategory);
    // Keep preview stroke high-contrast against preview card background
    final previewColor = _ensureReadablePreviewColor(
      widget.activeColor,
      isDark: isDark,
      preset: _settings.preset,
    );

    return AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
      contentPadding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      title: Row(
        children: [
          Icon(Icons.brush_outlined, size: 19, color: c.textPrimary),
          const SizedBox(width: 8),
          const Text('笔刷库'),
          const SizedBox(width: 10),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                decoration: BoxDecoration(
                  color: c.surfaceSubtle,
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  _settings.preset.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: c.textSecondary,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          // Toggle between Library browse & Studio fine-tuning
          Container(
            padding: const EdgeInsets.all(2.5),
            decoration: BoxDecoration(
              color: c.surfaceSubtle,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: c.border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _MiniTab(
                  label: '笔刷库',
                  selected: !_showStudioTuner,
                  onTap: () => setState(() => _showStudioTuner = false),
                ),
                _MiniTab(
                  label: '笔刷精调',
                  selected: _showStudioTuner,
                  onTap: () => setState(() => _showStudioTuner = true),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          IconButton(
            tooltip: '关闭',
            icon: const Icon(Icons.close_rounded, size: 18),
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
      content: SizedBox(
        width: 620,
        height: 440,
        child: _showStudioTuner
            ? _buildStudioTuner(context, c, previewColor)
            : LayoutBuilder(
                builder: (context, constraints) {
                  final compact = constraints.maxWidth < 460;
                  if (compact) {
                    return Column(
                      children: [
                        _buildHorizontalCategories(c),
                        const SizedBox(height: 10),
                        Expanded(
                          child: _buildBrushList(
                            c,
                            categoryBrushes,
                            isDark,
                          ),
                        ),
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Left Procreate-style Category Rail
                      Container(
                        width: 136,
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: c.surfaceSubtle,
                          borderRadius:
                              BorderRadius.circular(InkMindRadius.lg),
                          border: Border.all(color: c.border),
                        ),
                        child: Column(
                          children: [
                            for (final cat in BrushCategory.values) ...[
                              _CategoryTile(
                                category: cat,
                                count: BrushCatalog.byCategory(cat).length,
                                selected: _selectedCategory == cat,
                                onTap: () =>
                                    setState(() => _selectedCategory = cat),
                              ),
                              const SizedBox(height: 4),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      // Right Live Stroke Preview Cards
                      Expanded(
                        child: _buildBrushList(
                          c,
                          categoryBrushes,
                          isDark,
                        ),
                      ),
                    ],
                  );
                },
              ),
      ),
    );
  }

  Color _ensureReadablePreviewColor(
    Color color, {
    required bool isDark,
    required BrushPreset preset,
  }) {
    final lum = color.computeLuminance();
    if (preset.renderMode == BrushRenderMode.neonGlow) {
      return lum < 0.08 ? const Color(0xFF38BDF8) : color;
    }
    // Multiply-blend brushes (highlighter, chisel marker, watercolor) preview
    // on a dedicated light paper strip so translucent pigment layering is vivid
    // in both Light and Dark themes.
    if (preset.multiplyBlend) {
      if (preset.isHighlighter) {
        return (lum < 0.08 || lum > 0.90) ? const Color(0xFFEAB308) : color;
      }
      if (preset.renderMode == BrushRenderMode.watercolorWash) {
        return (lum < 0.06 || lum > 0.85) ? const Color(0xFF2563EB) : color;
      }
      return lum > 0.85 ? const Color(0xFF18181B) : color;
    }
    if (isDark && lum < 0.06) return const Color(0xFFE4E4E7);
    if (!isDark && lum > 0.92) return const Color(0xFF18181B);
    return color;
  }

  Widget _buildHorizontalCategories(InkMindColors c) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final cat in BrushCategory.values) ...[
            GestureDetector(
              onTap: () => setState(() => _selectedCategory = cat),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: _selectedCategory == cat
                      ? c.surfaceSelected
                      : c.surfaceSubtle,
                  borderRadius: BorderRadius.circular(InkMindRadius.sm),
                ),
                child: Text(
                  cat.label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: _selectedCategory == cat
                        ? c.onSurfaceSelected
                        : c.textSecondary,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
          ],
        ],
      ),
    );
  }

  Widget _buildBrushList(
    InkMindColors c,
    List<BrushPreset> brushes,
    bool isDark,
  ) {
    return ListView.separated(
      itemCount: brushes.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final preset = brushes[index];
        final isSelected = _settings.brushId == preset.id;
        final color = _ensureReadablePreviewColor(
          widget.activeColor,
          isDark: isDark,
          preset: preset,
        );
        return _BrushPreviewCard(
          preset: preset,
          color: color,
          selected: isSelected,
          customSettings: isSelected ? _settings : null,
          onTap: () => _selectPreset(preset),
          onTune: () {
            if (!isSelected) _selectPreset(preset);
            setState(() => _showStudioTuner = true);
          },
        );
      },
    );
  }

  Widget _buildStudioTuner(
    BuildContext context,
    InkMindColors c,
    Color previewColor,
  ) {
    final preset = _settings.preset;
    final previewBg = preset.renderMode == BrushRenderMode.neonGlow
        ? const Color(0xFF0E1018)
        : preset.multiplyBlend
            ? const Color(0xFFF6F5F1)
            : c.surfaceSubtle;

    final widthNorm = ((_settings.widthRatio - preset.minWidthRatio) /
            (preset.maxWidthRatio - preset.minWidthRatio))
        .clamp(0.0, 1.0);

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Live Brush Stroke Preview Canvas
          Container(
            height: 92,
            width: double.infinity,
            decoration: BoxDecoration(
              color: previewBg,
              borderRadius: BorderRadius.circular(InkMindRadius.lg),
              border: Border.all(color: c.border),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(InkMindRadius.lg),
              child: CustomPaint(
                painter: _BrushSamplePainter(
                  preset: preset,
                  color: previewColor,
                  settings: _settings,
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          _StudioSliderRow(
            label: '笔刷大小',
            valueLabel: '${(widthNorm * 100).round()}%',
            value: _settings.widthRatio.clamp(
              preset.minWidthRatio,
              preset.maxWidthRatio,
            ),
            min: preset.minWidthRatio,
            max: preset.maxWidthRatio,
            onChanged: (v) => _update(_settings.copyWith(widthRatio: v)),
          ),
          _StudioSliderRow(
            label: '不透明度',
            valueLabel: '${(_settings.opacity * 100).round()}%',
            value: _settings.opacity.clamp(0.10, 1.0),
            min: 0.10,
            max: 1.0,
            onChanged: (v) => _update(_settings.copyWith(opacity: v)),
          ),
          _StudioSliderRow(
            label: '压感粗细变化',
            valueLabel: '${(_settings.thinning * 100).round()}%',
            value: _settings.thinning.clamp(0.0, 0.95),
            min: 0.0,
            max: 0.95,
            onChanged: (v) => _update(_settings.copyWith(thinning: v)),
          ),
          _StudioSliderRow(
            label: '防抖平滑（Streamline）',
            valueLabel: '${(_settings.streamline * 100).round()}%',
            value: _settings.streamline.clamp(0.0, 0.90),
            min: 0.0,
            max: 0.90,
            onChanged: (v) => _update(_settings.copyWith(streamline: v)),
          ),
          if (preset.tipKind != null)
            _StudioSliderRow(
              label: '纸纹颗粒质感',
              valueLabel: '${(_settings.grain * 100).round()}%',
              value: _settings.grain.clamp(0.1, 1.0),
              min: 0.1,
              max: 1.0,
              onChanged: (v) => _update(_settings.copyWith(grain: v)),
            ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton.icon(
              onPressed: () =>
                  _update(ActiveBrushSettings.fromPreset(preset)),
              icon: const Icon(Icons.restart_alt_rounded, size: 16),
              label: const Text('恢复该笔刷默认参数'),
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniTab extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _MiniTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = InkMindColors.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: selected ? c.segmentedThumb : Colors.transparent,
            borderRadius: BorderRadius.circular(5.5),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected ? c.textPrimary : c.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _CategoryTile extends StatefulWidget {
  final BrushCategory category;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  const _CategoryTile({
    required this.category,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  @override
  State<_CategoryTile> createState() => _CategoryTileState();
}

class _CategoryTileState extends State<_CategoryTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final c = InkMindColors.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: InkMindMotion.resolve(context, InkMindMotion.fast),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            color: widget.selected
                ? c.surfaceSelected
                : _hovered
                    ? c.surfaceHover
                    : Colors.transparent,
            borderRadius: BorderRadius.circular(InkMindRadius.md),
          ),
          child: Row(
            children: [
              Icon(
                widget.category.icon,
                size: 15,
                color: widget.selected ? c.onSurfaceSelected : c.textSecondary,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  widget.category.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight:
                        widget.selected ? FontWeight.w600 : FontWeight.w500,
                    color:
                        widget.selected ? c.onSurfaceSelected : c.textPrimary,
                  ),
                ),
              ),
              Text(
                '${widget.count}',
                style: TextStyle(
                  fontSize: 10.5,
                  color: widget.selected
                      ? c.onSurfaceSelected.withValues(alpha: 0.72)
                      : c.textMuted,
                  fontFeatures: InkMindTheme.tabularFigures,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BrushPreviewCard extends StatefulWidget {
  final BrushPreset preset;
  final Color color;
  final bool selected;
  final ActiveBrushSettings? customSettings;
  final VoidCallback onTap;
  final VoidCallback onTune;

  const _BrushPreviewCard({
    required this.preset,
    required this.color,
    required this.selected,
    required this.customSettings,
    required this.onTap,
    required this.onTune,
  });

  @override
  State<_BrushPreviewCard> createState() => _BrushPreviewCardState();
}

class _BrushPreviewCardState extends State<_BrushPreviewCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final c = InkMindColors.of(context);
    final isNeon = widget.preset.renderMode == BrushRenderMode.neonGlow;
    final strokeCanvasBg = isNeon
        ? const Color(0xFF0E1018)
        : widget.preset.multiplyBlend
            ? const Color(0xFFF6F5F1)
            : c.surfaceSubtle;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: InkMindMotion.resolve(context, InkMindMotion.fast),
          padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(InkMindRadius.lg),
            border: Border.all(
              color: widget.selected
                  ? c.accent
                  : _hovered
                      ? c.borderStrong
                      : c.border,
              width: widget.selected ? 1.5 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                widget.preset.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: c.textPrimary,
                                ),
                              ),
                            ),
                            if (widget.selected) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: c.accentSubtle,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  '使用中',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                    color: c.accentText,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.preset.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Tooltip(
                    message: '精调此笔刷参数',
                    child: InkWell(
                      onTap: widget.onTune,
                      borderRadius: BorderRadius.circular(InkMindRadius.sm),
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Icon(
                          Icons.tune_rounded,
                          size: 15,
                          color: c.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              // Live rendered brush stroke strip
              Container(
                height: 44,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: strokeCanvasBg,
                  borderRadius: BorderRadius.circular(InkMindRadius.sm),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(InkMindRadius.sm),
                  child: CustomPaint(
                    painter: _BrushSamplePainter(
                      preset: widget.preset,
                      color: widget.color,
                      settings: widget.customSettings,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BrushSamplePainter extends CustomPainter {
  final BrushPreset preset;
  final Color color;
  final ActiveBrushSettings? settings;

  const _BrushSamplePainter({
    required this.preset,
    required this.color,
    this.settings,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // Scale normalized preview width slightly so fine pens remain readable in a 44px strip
    final rawWidth = settings?.widthRatio ?? preset.defaultWidthRatio;
    final previewWidth = (rawWidth * 2.2).clamp(0.012, 0.085);
    final stroke = BrushEngine.buildPreviewStroke(
      preset: preset,
      color: color,
      widthRatio: previewWidth,
      opacity: settings?.opacity ?? preset.defaultOpacity,
      thinning: settings?.thinning,
      streamline: settings?.streamline,
      grain: settings?.grain,
    );
    BrushEngine.renderStroke(canvas, size, stroke, isComplete: true);
  }

  @override
  bool shouldRepaint(covariant _BrushSamplePainter oldDelegate) =>
      oldDelegate.preset.id != preset.id ||
      oldDelegate.color != color ||
      oldDelegate.settings != settings;
}

class _StudioSliderRow extends StatelessWidget {
  final String label;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;

  const _StudioSliderRow({
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final c = InkMindColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: c.textPrimary,
                ),
              ),
              const Spacer(),
              Text(
                valueLabel,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: c.textSecondary,
                  fontFeatures: InkMindTheme.tabularFigures,
                ),
              ),
            ],
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 4,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
              activeTrackColor: c.accent,
              inactiveTrackColor: c.surfaceHover,
              thumbColor: c.surfaceSelected,
            ),
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }
}
