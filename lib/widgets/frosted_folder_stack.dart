import 'dart:ui' show ImageFilter;
import 'package:material_ui/material_ui.dart';
import '../models/memory_item.dart';
import '../theme/inkmind_theme.dart';

/// Tactile Frosted Acrylic Folder Stack gallery inspired by spatial editorial
/// folder pockets (shown in the `Frosted Atelier` skin).
///
/// Hovering or selecting a folder smoothly fans the tucked paper sheets upward
/// behind a translucent frosted acrylic front sleeve with a 1px specular rim.
class FrostedFolderStrip extends StatelessWidget {
  final List<ProjectSpace> projects;
  final List<PdfDocumentRecord> documents;
  final String? selectedProjectId;
  final ValueChanged<String?> onSelectProject;
  final VoidCallback onCreateProject;

  const FrostedFolderStrip({
    super.key,
    required this.projects,
    required this.documents,
    required this.selectedProjectId,
    required this.onSelectProject,
    required this.onCreateProject,
  });

  // Curated subtle acrylic tint accents per folder index (restrained studio tones)
  static const _lightTints = [
    Color(0xFFE9EEFA), // cool ice blue
    Color(0xFFF4ECF7), // soft studio blush/lavender
    Color(0xFFEAF3EE), // muted sage paper
    Color(0xFFF6EFE6), // warm archival sand
  ];

  static const _darkTints = [
    Color(0xFF1C2338), // deep twilight slate
    Color(0xFF261E34), // deep muted plum
    Color(0xFF192926), // deep pine slate
    Color(0xFF2B241C), // deep espresso
  ];

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tints = isDark ? _darkTints : _lightTints;

    return SizedBox(
      height: 122,
      child: ListView(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        children: [
          _FrostedFolderCard(
            title: '全部文档',
            docCount: documents.length,
            sampleTitles: documents.take(3).map((d) => d.title).toList(),
            selected: selectedProjectId == null,
            tintColor: tints[0],
            onTap: () => onSelectProject(null),
          ),
          for (int i = 0; i < projects.length; i++) ...[
            const SizedBox(width: 14),
            _FrostedFolderCard(
              title: projects[i].name,
              docCount:
                  documents.where((d) => d.projectId == projects[i].id).length,
              sampleTitles: documents
                  .where((d) => d.projectId == projects[i].id)
                  .take(3)
                  .map((d) => d.title)
                  .toList(),
              selected: selectedProjectId == projects[i].id,
              tintColor: tints[(i + 1) % tints.length],
              onTap: () => onSelectProject(projects[i].id),
            ),
          ],
          const SizedBox(width: 14),
          _NewFolderCard(onTap: onCreateProject),
        ],
      ),
    );
  }
}

class _FrostedFolderCard extends StatefulWidget {
  final String title;
  final int docCount;
  final List<String> sampleTitles;
  final bool selected;
  final Color tintColor;
  final VoidCallback onTap;

  const _FrostedFolderCard({
    required this.title,
    required this.docCount,
    required this.sampleTitles,
    required this.selected,
    required this.tintColor,
    required this.onTap,
  });

  @override
  State<_FrostedFolderCard> createState() => _FrostedFolderCardState();
}

class _FrostedFolderCardState extends State<_FrostedFolderCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final c = InkMindColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fanned = _hovered || widget.selected;
    final duration = InkMindMotion.resolve(context, InkMindMotion.standard);
    final paperColor = isDark ? const Color(0xFF23283B) : Colors.white;
    final paperBorder =
        isDark ? Colors.white.withValues(alpha: 0.14) : const Color(0xFFD9DEE8);
    final lineColor = isDark
        ? Colors.white.withValues(alpha: 0.18)
        : const Color(0xFFCBD2E0);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: SizedBox(
          width: 172,
          height: 118,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              // Folder back tab
              Positioned(
                left: 6,
                top: 12,
                width: 64,
                height: 22,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: widget.tintColor,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(8),
                    ),
                    border: Border.all(
                      color: widget.selected ? c.accent : c.border,
                    ),
                  ),
                ),
              ),
              // Folder back body
              Positioned(
                left: 0,
                right: 0,
                top: 22,
                bottom: 0,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: widget.tintColor,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: widget.selected ? c.accent : c.border,
                      width: widget.selected ? 1.5 : 1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: c.shadowColor,
                        blurRadius: fanned ? 18 : 10,
                        offset: Offset(0, fanned ? 8 : 4),
                      ),
                    ],
                  ),
                ),
              ),

              // Fanned Paper Sheet 1 (left-tilted)
              AnimatedPositioned(
                duration: duration,
                curve: InkMindMotion.easeOut,
                left: fanned ? 14 : 18,
                right: fanned ? 36 : 26,
                top: fanned ? 4 : 18,
                height: 68,
                child: AnimatedRotation(
                  duration: duration,
                  curve: InkMindMotion.easeOut,
                  turns: fanned ? -0.018 : -0.004,
                  child: _MiniPaperSheet(
                    color: paperColor,
                    borderColor: paperBorder,
                    lineColor: lineColor,
                    accentDot: c.accent.withValues(alpha: 0.6),
                  ),
                ),
              ),

              // Fanned Paper Sheet 2 (right-tilted)
              AnimatedPositioned(
                duration: duration,
                curve: InkMindMotion.easeOut,
                left: fanned ? 34 : 24,
                right: fanned ? 14 : 18,
                top: fanned ? 8 : 22,
                height: 68,
                child: AnimatedRotation(
                  duration: duration,
                  curve: InkMindMotion.easeOut,
                  turns: fanned ? 0.019 : 0.005,
                  child: _MiniPaperSheet(
                    color: paperColor,
                    borderColor: paperBorder,
                    lineColor: lineColor,
                    label: widget.sampleTitles.isNotEmpty
                        ? widget.sampleTitles.first
                        : null,
                    textColor: c.textSecondary,
                  ),
                ),
              ),

              // Front Frosted Acrylic Sleeve with 1px specular top rim
              Positioned(
                left: 0,
                right: 0,
                top: 44,
                bottom: 0,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        color: isDark
                            ? widget.tintColor.withValues(alpha: 0.72)
                            : Colors.white.withValues(alpha: 0.72),
                        border: Border.all(
                          color: widget.selected
                              ? c.accent
                              : isDark
                                  ? Colors.white.withValues(alpha: 0.16)
                                  : Colors.white.withValues(alpha: 0.92),
                          width: widget.selected ? 1.5 : 1,
                        ),
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          stops: const [0.0, 0.18, 1.0],
                          colors: [
                            Colors.white
                                .withValues(alpha: isDark ? 0.14 : 0.90),
                            (isDark ? widget.tintColor : Colors.white)
                                .withValues(alpha: 0.76),
                            (isDark ? widget.tintColor : Colors.white)
                                .withValues(alpha: 0.86),
                          ],
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.end,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  widget.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: c.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 1),
                                Text(
                                  widget.docCount == 0
                                      ? '空项目空间'
                                      : '${widget.docCount} 份 PDF',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: c.textSecondary,
                                    fontFeatures: InkMindTheme.tabularFigures,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          // Bottom-right inverted contrast badge (like reference)
                          Container(
                            width: 24,
                            height: 24,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: widget.selected
                                  ? c.accent
                                  : c.surfaceSelected,
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: Text(
                              '${widget.docCount}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: widget.selected
                                    ? c.onAccent
                                    : c.onSurfaceSelected,
                                fontFeatures: InkMindTheme.tabularFigures,
                              ),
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
        ),
      ),
    );
  }
}

class _MiniPaperSheet extends StatelessWidget {
  final Color color;
  final Color borderColor;
  final Color lineColor;
  final Color? accentDot;
  final String? label;
  final Color? textColor;

  const _MiniPaperSheet({
    required this.color,
    required this.borderColor,
    required this.lineColor,
    this.accentDot,
    this.label,
    this.textColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 7, 8, 6),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: borderColor, width: 0.9),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (label != null)
            Text(
              label!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 8.5,
                fontWeight: FontWeight.w600,
                color: textColor,
              ),
            )
          else
            Row(
              children: [
                if (accentDot != null) ...[
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: accentDot,
                    ),
                  ),
                  const SizedBox(width: 4),
                ],
                Expanded(
                  child: Container(
                    height: 3.5,
                    decoration: BoxDecoration(
                      color: lineColor,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ],
            ),
          const SizedBox(height: 5),
          Container(
            height: 3,
            width: 56,
            decoration: BoxDecoration(
              color: lineColor.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 4),
          Container(
            height: 3,
            width: 38,
            decoration: BoxDecoration(
              color: lineColor.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ],
      ),
    );
  }
}

class _NewFolderCard extends StatefulWidget {
  final VoidCallback onTap;

  const _NewFolderCard({required this.onTap});

  @override
  State<_NewFolderCard> createState() => _NewFolderCardState();
}

class _NewFolderCardState extends State<_NewFolderCard> {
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
        child: Padding(
          padding: const EdgeInsets.only(top: 22),
          child: AnimatedContainer(
            duration: InkMindMotion.resolve(context, InkMindMotion.fast),
            width: 112,
            height: 96,
            decoration: BoxDecoration(
              color: _hovered ? c.surface : c.surface.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: _hovered ? c.borderStrong : c.border,
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.add_rounded,
                  size: 20,
                  color: _hovered ? c.textPrimary : c.textSecondary,
                ),
                const SizedBox(height: 4),
                Text(
                  '新建项目',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: _hovered ? c.textPrimary : c.textSecondary,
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
