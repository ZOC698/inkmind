import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import '../theme/inkmind_theme.dart';

enum AiPipelineStage {
  idle('待命', ''),
  watchingScreen('看屏识别', '正在看屏识别手写标记与当前页…'),
  linkingPages('跨页联动', '正在检索相邻页与前文定义定理…'),
  recallingMemory('检索记忆', '正在匹配项目与全局长期记忆…'),
  drafting('推演生成', '正在结合上下文推演回答…');

  final String shortLabel;
  final String statusText;

  const AiPipelineStage(this.shortLabel, this.statusText);
}

/// Monochrome breathing particle dot-cloud + active-stage capsule strip
/// inspired by spatial AI reasoning interfaces.
///
/// Automatically respects `MediaQuery.disableAnimations` by rendering a static
/// geometric dot ring with zero ticking when reduced motion is enabled.
class AiReasoningStageIndicator extends StatefulWidget {
  final AiPipelineStage stage;
  final int crossPageHits;
  final int memoryHits;

  const AiReasoningStageIndicator({
    super.key,
    required this.stage,
    this.crossPageHits = 0,
    this.memoryHits = 0,
  });

  @override
  State<AiReasoningStageIndicator> createState() =>
      _AiReasoningStageIndicatorState();
}

class _AiReasoningStageIndicatorState extends State<AiReasoningStageIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3600),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduced) {
      _controller.stop();
      _controller.value = 0.25;
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _stageCaption() {
    return switch (widget.stage) {
      AiPipelineStage.linkingPages when widget.crossPageHits > 0 =>
        '已联动 ${widget.crossPageHits} 页上下文…',
      AiPipelineStage.recallingMemory when widget.memoryHits > 0 =>
        '已命中 ${widget.memoryHits} 条长期记忆…',
      _ => widget.stage.statusText,
    };
  }

  @override
  Widget build(BuildContext context) {
    final c = InkMindColors.of(context);
    final activeIdx = widget.stage.index;
    const stages = [
      AiPipelineStage.watchingScreen,
      AiPipelineStage.linkingPages,
      AiPipelineStage.recallingMemory,
      AiPipelineStage.drafting,
    ];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
      decoration: BoxDecoration(
        color: c.surfaceSubtle,
        borderRadius: BorderRadius.circular(InkMindRadius.lg),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(
                width: 34,
                height: 34,
                child: AnimatedBuilder(
                  animation: _controller,
                  builder: (_, _) => CustomPaint(
                    painter: _DotCloudPainter(
                      progress: _controller.value,
                      stageIndex: activeIdx,
                      dotColor: c.textPrimary,
                      accentColor: c.accent,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.stage.shortLabel,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: c.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _stageCaption(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: c.textSecondary,
                        fontFeatures: InkMindTheme.tabularFigures,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: [
              for (final s in stages)
                _StagePill(
                  label: s.shortLabel,
                  isActive: widget.stage == s,
                  isDone: activeIdx > s.index,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StagePill extends StatelessWidget {
  final String label;
  final bool isActive;
  final bool isDone;

  const _StagePill({
    required this.label,
    required this.isActive,
    required this.isDone,
  });

  @override
  Widget build(BuildContext context) {
    final c = InkMindColors.of(context);
    return AnimatedContainer(
      duration: InkMindMotion.resolve(context, InkMindMotion.fast),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(
        color: isActive ? c.surfaceSelected : c.surface,
        borderRadius: BorderRadius.circular(InkMindRadius.pill),
        border: Border.all(
          color: isActive ? c.surfaceSelected : c.border,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isDone) ...[
            Icon(Icons.check_rounded, size: 11, color: c.success),
            const SizedBox(width: 3),
          ] else if (isActive) ...[
            Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: c.accent,
              ),
            ),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
              color: isActive
                  ? c.onSurfaceSelected
                  : isDone
                      ? c.textSecondary
                      : c.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}

class _DotCloudPainter extends CustomPainter {
  final double progress;
  final int stageIndex;
  final Color dotColor;
  final Color accentColor;

  const _DotCloudPainter({
    required this.progress,
    required this.stageIndex,
    required this.dotColor,
    required this.accentColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final maxR = math.min(cx, cy) - 2.5;
    final phase = progress * 2 * math.pi;

    // Subtle converging radius factor across pipeline stages
    final convergence = (stageIndex / 4.0).clamp(0.25, 1.0);
    const dotCount = 16;

    for (int i = 0; i < dotCount; i++) {
      final t = i / dotCount;
      final angle = t * 2 * math.pi + phase * (i.isEven ? 1.0 : -0.6);
      final ringWave = math.sin(phase * 2 + i * 0.9) * (1.8 * (1.15 - convergence));
      final baseRadius = i % 3 == 0 ? maxR * 0.52 : maxR * 0.88;
      final r = (baseRadius + ringWave).clamp(2.5, maxR);

      final x = cx + math.cos(angle) * r;
      final y = cy + math.sin(angle) * r;
      final alpha = (0.35 + 0.6 * (0.5 + 0.5 * math.sin(phase + i))).clamp(0.2, 0.95);
      final paint = Paint()
        ..color = (i == 0 ? accentColor : dotColor).withValues(alpha: alpha);
      canvas.drawCircle(Offset(x, y), i % 4 == 0 ? 1.7 : 1.2, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _DotCloudPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.stageIndex != stageIndex ||
      oldDelegate.dotColor != dotColor;
}
