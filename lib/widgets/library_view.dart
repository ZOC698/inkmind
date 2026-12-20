import 'package:material_ui/material_ui.dart';
import '../models/memory_item.dart';
import '../theme/inkmind_theme.dart';
import 'frosted_folder_stack.dart';

/// Notion / Linear inspired Swiss Monochrome Document Library workspace.
///
/// Features project space filtering, instant title search, single primary CTA,
/// responsive multi-column document cards with reading & indexing progress,
/// and a calm, structured empty state.
class LibraryView extends StatefulWidget {
  final List<ProjectSpace> projects;
  final List<PdfDocumentRecord> documents;
  final String? activeDocId;
  final int memoryCount;
  final bool isImporting;
  final ValueChanged<PdfDocumentRecord> onOpenDocument;
  final VoidCallback onImportPdf;
  final VoidCallback onCreateProject;

  const LibraryView({
    super.key,
    required this.projects,
    required this.documents,
    required this.activeDocId,
    required this.memoryCount,
    required this.isImporting,
    required this.onOpenDocument,
    required this.onImportPdf,
    required this.onCreateProject,
  });

  @override
  State<LibraryView> createState() => _LibraryViewState();
}

class _LibraryViewState extends State<LibraryView> {
  final TextEditingController _searchCtrl = TextEditingController();
  String? _selectedProjectId; // null => All projects
  String _searchQuery = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<PdfDocumentRecord> get _filteredDocuments {
    final q = _searchQuery.trim().toLowerCase();
    return widget.documents.where((doc) {
      if (_selectedProjectId != null && doc.projectId != _selectedProjectId) {
        return false;
      }
      if (q.isNotEmpty && !doc.title.toLowerCase().contains(q)) {
        return false;
      }
      return true;
    }).toList();
  }

  int _countForProject(String projectId) =>
      widget.documents.where((d) => d.projectId == projectId).length;

  @override
  Widget build(BuildContext context) {
    final c = InkMindColors.of(context);
    final filtered = _filteredDocuments;
    final projectNames = {
      for (final proj in widget.projects) proj.id: proj.name,
    };

    return InkMindCanvasBackdrop(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isCompact = constraints.maxWidth < 640;
          final hPadding = isCompact ? InkMindSpace.md : InkMindSpace.xl;
          final isEmptyLibrary = widget.documents.isEmpty;

          return CustomScrollView(
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  hPadding,
                  InkMindSpace.xl,
                  hPadding,
                  InkMindSpace.md,
                ),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Full-width Title + flush-right actions row
                      SizedBox(
                        width: double.infinity,
                        child: Wrap(
                          spacing: InkMindSpace.md,
                          runSpacing: InkMindSpace.sm,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '本地书库',
                                  style:
                                      Theme.of(context).textTheme.headlineSmall,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${widget.documents.length} 份文档 · ${widget.projects.length} 个项目空间 · ${widget.memoryCount} 条长期记忆',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: c.textSecondary,
                                    fontFeatures: InkMindTheme.tabularFigures,
                                  ),
                                ),
                              ],
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: widget.onCreateProject,
                                  icon: const Icon(
                                    Icons.create_new_folder_outlined,
                                    size: 16,
                                  ),
                                  label: const Text('新建项目'),
                                ),
                                if (!isEmptyLibrary) ...[
                                  const SizedBox(width: InkMindSpace.xs),
                                  FilledButton.icon(
                                    onPressed: widget.isImporting
                                        ? null
                                        : widget.onImportPdf,
                                    icon: widget.isImporting
                                        ? const SizedBox(
                                            width: 14,
                                            height: 14,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: Colors.white,
                                            ),
                                          )
                                        : const Icon(
                                            Icons.add_rounded,
                                            size: 18,
                                          ),
                                    label: Text(
                                      widget.isImporting
                                          ? '正在导入…'
                                          : '导入 PDF',
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: InkMindSpace.lg),
                      // Frosted Acrylic Folder Stack gallery (Frosted Atelier skin)
                      if (c.usesFolderStacks) ...[
                        FrostedFolderStrip(
                          projects: widget.projects,
                          documents: widget.documents,
                          selectedProjectId: _selectedProjectId,
                          onSelectProject: (id) =>
                              setState(() => _selectedProjectId = id),
                          onCreateProject: widget.onCreateProject,
                        ),
                        const SizedBox(height: InkMindSpace.md),
                      ],
                      // Filter bar: Project tabs (Swiss/Paper) + Search input
                      Container(
                        padding: const EdgeInsets.all(InkMindSpace.xs),
                        decoration: BoxDecoration(
                          color: c.surface,
                          borderRadius:
                              BorderRadius.circular(InkMindRadius.lg),
                          border: Border.all(color: c.border),
                        ),
                        child: c.usesFolderStacks
                            ? _buildSearchField(c)
                            : isCompact
                                ? Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      _buildSearchField(c),
                                      const SizedBox(height: InkMindSpace.xs),
                                      _buildProjectStrip(c),
                                    ],
                                  )
                                : Row(
                                    children: [
                                      Expanded(child: _buildProjectStrip(c)),
                                      const SizedBox(width: InkMindSpace.sm),
                                      SizedBox(
                                        width: 240,
                                        child: _buildSearchField(c),
                                      ),
                                    ],
                                  ),
                      ),
                    ],
                  ),
                ),
              ),
              if (widget.documents.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: hPadding,
                      vertical: InkMindSpace.lg,
                    ),
                    child: _EmptyLibraryState(
                      isImporting: widget.isImporting,
                      onImportPdf: widget.onImportPdf,
                    ),
                  ),
                )
              else if (filtered.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(InkMindSpace.xl),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.search_off_rounded,
                            size: 36,
                            color: c.textMuted,
                          ),
                          const SizedBox(height: InkMindSpace.sm),
                          Text(
                            '当前筛选条件下没有匹配的文档',
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          const SizedBox(height: 6),
                          TextButton(
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() {
                                _selectedProjectId = null;
                                _searchQuery = '';
                              });
                            },
                            child: const Text('清除筛选'),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    hPadding,
                    InkMindSpace.xs,
                    hPadding,
                    InkMindSpace.xxl,
                  ),
                  sliver: SliverGrid(
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 340,
                      mainAxisExtent: 154,
                      mainAxisSpacing: InkMindSpace.md,
                      crossAxisSpacing: InkMindSpace.md,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        final doc = filtered[index];
                        return _DocumentCard(
                          doc: doc,
                          projectName: projectNames[doc.projectId] ?? '默认项目',
                          isActive: doc.id == widget.activeDocId,
                          onTap: () => widget.onOpenDocument(doc),
                        );
                      },
                      childCount: filtered.length,
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildProjectStrip(InkMindColors c) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _FilterPill(
            label: '全部',
            count: widget.documents.length,
            selected: _selectedProjectId == null,
            onTap: () => setState(() => _selectedProjectId = null),
          ),
          for (final proj in widget.projects) ...[
            const SizedBox(width: 4),
            _FilterPill(
              label: proj.name,
              count: _countForProject(proj.id),
              selected: _selectedProjectId == proj.id,
              onTap: () => setState(() => _selectedProjectId = proj.id),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSearchField(InkMindColors c) {
    return SizedBox(
      height: 34,
      child: TextField(
        controller: _searchCtrl,
        onChanged: (v) => setState(() => _searchQuery = v),
        style: TextStyle(fontSize: 13, color: c.textPrimary),
        decoration: InputDecoration(
          hintText: '搜索文档标题…',
          isDense: true,
          filled: true,
          fillColor: c.surfaceSubtle,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          prefixIcon: Icon(Icons.search_rounded, size: 16, color: c.textMuted),
          prefixIconConstraints: const BoxConstraints(minWidth: 32),
          suffixIcon: _searchQuery.isEmpty
              ? null
              : IconButton(
                  tooltip: '清空搜索',
                  icon: Icon(Icons.close_rounded, size: 15, color: c.textMuted),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 28),
                  onPressed: () {
                    _searchCtrl.clear();
                    setState(() => _searchQuery = '');
                  },
                ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(InkMindRadius.sm),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(InkMindRadius.sm),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(InkMindRadius.sm),
            borderSide: BorderSide(color: c.accent, width: 1.2),
          ),
        ),
      ),
    );
  }
}

class _FilterPill extends StatefulWidget {
  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  const _FilterPill({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  @override
  State<_FilterPill> createState() => _FilterPillState();
}

class _FilterPillState extends State<_FilterPill> {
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

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: InkMindMotion.resolve(context, InkMindMotion.fast),
          curve: InkMindMotion.easeOut,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(InkMindRadius.sm),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight:
                      widget.selected ? FontWeight.w600 : FontWeight.w500,
                  color: fg,
                ),
              ),
              const SizedBox(width: 5),
              Text(
                '${widget.count}',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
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

class _DocumentCard extends StatefulWidget {
  final PdfDocumentRecord doc;
  final String projectName;
  final bool isActive;
  final VoidCallback onTap;

  const _DocumentCard({
    required this.doc,
    required this.projectName,
    required this.isActive,
    required this.onTap,
  });

  @override
  State<_DocumentCard> createState() => _DocumentCardState();
}

class _DocumentCardState extends State<_DocumentCard> {
  bool _hovered = false;

  String _formatRelativeTime(int epochMs) {
    final diff = DateTime.now()
        .difference(DateTime.fromMillisecondsSinceEpoch(epochMs));
    if (diff.inMinutes < 1) return '刚刚';
    if (diff.inHours < 1) return '${diff.inMinutes} 分钟前';
    if (diff.inDays < 1) return '${diff.inHours} 小时前';
    if (diff.inDays == 1) return '昨天';
    if (diff.inDays < 30) return '${diff.inDays} 天前';
    final dt = DateTime.fromMillisecondsSinceEpoch(epochMs);
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final c = InkMindColors.of(context);
    final doc = widget.doc;
    final progress = doc.totalPages > 0
        ? (doc.lastPage / doc.totalPages).clamp(0.0, 1.0)
        : 0.0;
    final pageLabel = doc.totalPages > 0
        ? 'P ${doc.lastPage}/${doc.totalPages}'
        : 'P ${doc.lastPage}';
    final isIndexed = doc.totalPages > 0 && doc.indexedPages >= doc.totalPages;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: InkMindMotion.resolve(context, InkMindMotion.fast),
          curve: InkMindMotion.easeOut,
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(InkMindRadius.lg),
            border: Border.all(
              color: widget.isActive
                  ? c.accent
                  : _hovered
                      ? c.borderStrong
                      : c.border,
              width: widget.isActive ? 1.5 : 1,
            ),
            boxShadow: _hovered
                ? [
                    BoxShadow(
                      color: c.shadowColor,
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : const [],
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top preview strip: minimal PDF paper emblem + page progress
                Row(
                  children: [
                    Container(
                      width: 32,
                      height: 36,
                      decoration: BoxDecoration(
                        color: c.surfaceSubtle,
                        borderRadius: BorderRadius.circular(InkMindRadius.sm),
                        border: Border.all(color: c.border),
                      ),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Icon(
                            Icons.description_outlined,
                            size: 17,
                            color: widget.isActive ? c.accentText : c.textSecondary,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                pageLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: c.textSecondary,
                                  fontFeatures: InkMindTheme.tabularFigures,
                                ),
                              ),
                              if (doc.indexedPages > 0) ...[
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    children: [
                                      Container(
                                        width: 6,
                                        height: 6,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: isIndexed
                                              ? c.success
                                              : c.accentText,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      Flexible(
                                        child: Text(
                                          isIndexed
                                              ? '全书已联动'
                                              : '已联动 ${doc.indexedPages} 页',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: c.textMuted,
                                            fontFeatures:
                                                InkMindTheme.tabularFigures,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 6),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(2),
                            child: LinearProgressIndicator(
                              value: doc.totalPages > 0 ? progress : 0,
                              minHeight: 3,
                              backgroundColor: c.surfaceSubtle,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                widget.isActive ? c.accent : c.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: InkMindSpace.sm),
                // Document Title
                Expanded(
                  child: Text(
                    doc.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.35,
                      fontWeight: FontWeight.w600,
                      color: c.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(height: InkMindSpace.xs),
                // Footer metadata: project pill + updated time
                Row(
                  children: [
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: c.surfaceSubtle,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          widget.projectName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: c.textSecondary,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _formatRelativeTime(doc.updatedAt),
                      style: TextStyle(
                        fontSize: 11.5,
                        color: c.textMuted,
                        fontFeatures: InkMindTheme.tabularFigures,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyLibraryState extends StatelessWidget {
  final bool isImporting;
  final VoidCallback onImportPdf;

  const _EmptyLibraryState({
    required this.isImporting,
    required this.onImportPdf,
  });

  @override
  Widget build(BuildContext context) {
    final c = InkMindColors.of(context);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Container(
          padding: const EdgeInsets.all(InkMindSpace.xl),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(InkMindRadius.xl),
            border: Border.all(color: c.border),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const InkMindBrandMark(size: 32),
                  const SizedBox(width: InkMindSpace.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '导入第一份 PDF 开始专注阅读',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '内容寻址本地书库 · 手写批注与 AI 记忆永久随文档绑定',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: InkMindSpace.lg),
              const _WorkflowRow(
                index: '01',
                title: '导入即入库，换路径不丢笔记',
                desc: '按文件 SHA-256 托管副本，重开同一教材自动恢复全部笔迹与对话。',
              ),
              const SizedBox(height: InkMindSpace.sm),
              const _WorkflowRow(
                index: '02',
                title: '压感手写，笔指自然共存',
                desc: '开启「仅笔」后手写笔直接落墨，手指自由滚动与双指缩放。',
              ),
              const SizedBox(height: InkMindSpace.sm),
              const _WorkflowRow(
                index: '03',
                title: '随手画圈即问，全书跨页联动',
                desc: '无需套索框选，AI 自动看屏并关联前文定义、定理与项目长期记忆。',
              ),
              const SizedBox(height: InkMindSpace.lg),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: isImporting ? null : onImportPdf,
                  icon: isImporting
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.upload_file_outlined, size: 18),
                  label: Text(isImporting ? '正在导入到安全书库…' : '导入本地 PDF 文件'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WorkflowRow extends StatelessWidget {
  final String index;
  final String title;
  final String desc;

  const _WorkflowRow({
    required this.index,
    required this.title,
    required this.desc,
  });

  @override
  Widget build(BuildContext context) {
    final c = InkMindColors.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 26,
          height: 22,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: c.surfaceSubtle,
            borderRadius: BorderRadius.circular(5),
          ),
          child: Text(
            index,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: c.textSecondary,
              fontFeatures: InkMindTheme.tabularFigures,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: c.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                desc,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.45,
                  color: c.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
