import 'dart:async';
import 'package:material_ui/material_ui.dart';
import '../theme/inkmind_theme.dart';

/// Opens a live-preview Skin & Appearance picker dialog so users can switch
/// between `瑞士极简`, `磨砂工作室`, and `暖纸墨韵` plus Light / Dark / System.
Future<void> showSkinPickerDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => const _SkinPickerDialog(),
  );
}

class _SkinPickerDialog extends StatelessWidget {
  const _SkinPickerDialog();

  @override
  Widget build(BuildContext context) {
    final controller = InkMindThemeController.instance;
    return AnimatedBuilder(
      animation: controller.listenable,
      builder: (context, _) {
        final c = InkMindColors.of(context);
        final activeSkin = controller.skin.value;
        final activeMode = controller.mode.value;
        final previewBrightness = Theme.of(context).brightness;

        return AlertDialog(
          titlePadding: const EdgeInsets.fromLTRB(20, 18, 14, 6),
          contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
          title: Row(
            children: [
              Icon(Icons.palette_outlined, size: 19, color: c.textPrimary),
              const SizedBox(width: 8),
              const Expanded(child: Text('皮肤与外观')),
              IconButton(
                tooltip: '关闭',
                icon: const Icon(Icons.close_rounded, size: 18),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '明暗模式',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: c.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _AppearanceSegmented(
                    mode: activeMode,
                    onChanged: (m) => unawaited(controller.setMode(m)),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    '视觉皮肤（实时切换）',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: c.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final stacked = constraints.maxWidth < 430;
                      final cards = [
                        for (final skin in InkMindSkin.values)
                          _SkinPreviewCard(
                            skin: skin,
                            previewBrightness: previewBrightness,
                            selected: activeSkin == skin,
                            onTap: () => unawaited(controller.setSkin(skin)),
                          ),
                      ];
                      if (stacked) {
                        return Column(
                          children: [
                            for (int i = 0; i < cards.length; i++) ...[
                              cards[i],
                              if (i < cards.length - 1)
                                const SizedBox(height: 10),
                            ],
                          ],
                        );
                      }
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (int i = 0; i < cards.length; i++) ...[
                            Expanded(child: cards[i]),
                            if (i < cards.length - 1) const SizedBox(width: 10),
                          ],
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _AppearanceSegmented extends StatelessWidget {
  final ThemeMode mode;
  final ValueChanged<ThemeMode> onChanged;

  const _AppearanceSegmented({
    required this.mode,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final c = InkMindColors.of(context);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: c.surfaceSubtle,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: c.border),
      ),
      child: Row(
        children: [
          for (final item in const [
            (ThemeMode.system, Icons.brightness_auto_outlined, '跟随系统'),
            (ThemeMode.light, Icons.light_mode_outlined, '浅色'),
            (ThemeMode.dark, Icons.dark_mode_outlined, '暗夜'),
          ])
            Expanded(
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  onTap: () => onChanged(item.$1),
                  child: AnimatedContainer(
                    duration: InkMindMotion.resolve(context, InkMindMotion.fast),
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    decoration: BoxDecoration(
                      color: mode == item.$1
                          ? c.segmentedThumb
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(InkMindRadius.sm),
                      boxShadow: mode == item.$1
                          ? [
                              BoxShadow(
                                color: c.shadowColor,
                                blurRadius: 3,
                                offset: const Offset(0, 1),
                              ),
                            ]
                          : const [],
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          item.$2,
                          size: 14,
                          color: mode == item.$1
                              ? c.textPrimary
                              : c.textSecondary,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          item.$3,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: mode == item.$1
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: mode == item.$1
                                ? c.textPrimary
                                : c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SkinPreviewCard extends StatefulWidget {
  final InkMindSkin skin;
  final Brightness previewBrightness;
  final bool selected;
  final VoidCallback onTap;

  const _SkinPreviewCard({
    required this.skin,
    required this.previewBrightness,
    required this.selected,
    required this.onTap,
  });

  @override
  State<_SkinPreviewCard> createState() => _SkinPreviewCardState();
}

class _SkinPreviewCardState extends State<_SkinPreviewCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final c = InkMindColors.of(context);
    final preview = InkMindColors.resolve(widget.skin, widget.previewBrightness);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: InkMindMotion.resolve(context, InkMindMotion.fast),
          padding: const EdgeInsets.all(10),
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
              // Miniature live UI swatch preview
              Container(
                height: 76,
                width: double.infinity,
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: preview.canvasBg,
                  borderRadius: BorderRadius.circular(InkMindRadius.sm),
                  border: Border.all(color: preview.border),
                  gradient: preview.usesFrostedGlass
                      ? RadialGradient(
                          center: const Alignment(-0.6, -0.6),
                          radius: 1.4,
                          colors: [
                            preview.ambientGlowPrimary,
                            preview.canvasBg,
                          ],
                        )
                      : null,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Mini floating pill bar
                    Row(
                      children: [
                        Container(
                          width: 48,
                          height: 11,
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          decoration: BoxDecoration(
                            color: preview.surface,
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(color: preview.border, width: 0.7),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 12,
                                height: 5,
                                decoration: BoxDecoration(
                                  color: preview.surfaceSelected,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                              const SizedBox(width: 3),
                              Container(
                                width: 5,
                                height: 5,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: preview.accent,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Spacer(),
                        if (preview.usesFrostedGlass)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: preview.accentSubtle,
                              borderRadius: BorderRadius.circular(3),
                            ),
                            child: Text(
                              '毛玻璃',
                              style: TextStyle(
                                fontSize: 8,
                                fontWeight: FontWeight.w600,
                                color: preview.accentText,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    // Mini content cards / frosted folder silhouette
                    Expanded(
                      child: Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: Container(
                              padding: const EdgeInsets.all(5),
                              decoration: BoxDecoration(
                                color: preview.surface,
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(
                                  color: preview.usesFrostedGlass
                                      ? preview.glassRimTop
                                      : preview.border,
                                  width: 0.8,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  Container(
                                    height: 4,
                                    width: 34,
                                    decoration: BoxDecoration(
                                      color: preview.textPrimary
                                          .withValues(alpha: 0.75),
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Container(
                                    height: 3,
                                    width: 22,
                                    decoration: BoxDecoration(
                                      color: preview.textMuted
                                          .withValues(alpha: 0.6),
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            flex: 2,
                            child: Container(
                              padding: const EdgeInsets.all(5),
                              decoration: BoxDecoration(
                                color: preview.surfaceSubtle,
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(
                                  color: preview.border,
                                  width: 0.7,
                                ),
                              ),
                              child: Align(
                                alignment: Alignment.bottomRight,
                                child: Container(
                                  width: 14,
                                  height: 10,
                                  decoration: BoxDecoration(
                                    color: preview.accent,
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.skin.label,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                  if (widget.selected)
                    Icon(
                      Icons.check_circle_rounded,
                      size: 15,
                      color: c.accent,
                    ),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                widget.skin.tagline,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  height: 1.35,
                  color: c.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
