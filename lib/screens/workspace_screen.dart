import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:uuid/uuid.dart';
import '../models/ai_mode.dart';
import '../models/memory_item.dart';
import '../models/stroke.dart';
import '../services/database_service.dart';
import '../services/document_library_service.dart';
import '../services/gemini_service.dart';
import '../services/memory_service.dart';
import '../services/page_stroke_manager.dart';
import '../widgets/ai_sidebar.dart';
import '../widgets/ink_overlay.dart';

class WorkspaceScreen extends StatefulWidget {
  const WorkspaceScreen({super.key});

  @override
  State<WorkspaceScreen> createState() => _WorkspaceScreenState();
}

class _WorkspaceScreenState extends State<WorkspaceScreen>
    with WidgetsBindingObserver {
  static const _uuid = Uuid();

  final PdfViewerController _pdfController = PdfViewerController();
  final GlobalKey _viewerBoundaryKey = GlobalKey();
  late final PageStrokeManager _strokeManager;

  List<ProjectSpace> _projects = [];
  List<PdfDocumentRecord> _recentDocs = [];
  ProjectSpace? _currentProject;
  PdfDocumentRecord? _currentDoc;
  String? _currentPdfPath;
  PdfDocument? _loadedPdfDoc;

  int _currentPage = 1;
  int _totalPages = 0;
  int _indexedPages = 0;
  int _memoryCount = 0;

  // Tool states (on iPadOS, stylusOnlyMode defaults ON so Apple Pencil writes
  // while fingers naturally scroll & pinch-zoom PDF pages).
  InkTool _activeTool = InkTool.pen;
  Color _activeColor = const Color(0xFF1E293B);
  double _strokeWidthRatio = 0.0038;
  bool _stylusOnlyMode = InkOverlay.defaultStylusOnly;
  bool _showAiSidebar = true;
  bool _isIndexingPage = false;
  bool _isImportingPdf = false;

  static const _palette = [
    Color(0xFF1E293B),
    Color(0xFFDC2626),
    Color(0xFF2563EB),
    Color(0xFF16A34A),
    Color(0xFFFACC15),
  ];

  static const _widthPresets = [
    ('细', 0.0024),
    ('中', 0.0038),
    ('粗', 0.0062),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _strokeManager = PageStrokeManager(
      onChanged: () {
        if (mounted) setState(() {});
      },
    );
    _loadInitialState();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      unawaited(_strokeManager.flushAll());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_strokeManager.flushAll());
    _strokeManager.dispose();
    super.dispose();
  }

  Future<void> _loadInitialState() async {
    final projects = await DatabaseService.instance.getProjects();
    final recentDocs = await DatabaseService.instance.getRecentDocuments();
    final count = await DatabaseService.instance.countMemoryChunks();
    if (mounted) {
      setState(() {
        _projects = projects;
        _recentDocs = recentDocs;
        _currentProject = projects.isNotEmpty ? projects.first : null;
        _memoryCount = count;
      });
    }
  }

  Future<void> _refreshMemoryCount() async {
    final count = await DatabaseService.instance.countMemoryChunks();
    if (mounted) setState(() => _memoryCount = count);
  }

  Future<void> _refreshRecentDocs() async {
    final docs = await DatabaseService.instance.getRecentDocuments();
    if (mounted) setState(() => _recentDocs = docs);
  }

  Future<void> _createProjectDialog() async {
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('新建项目空间'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: '项目名称',
            hintText: '例如：2027 考研数学 / 电路原理',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('创建'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (name == null || name.isEmpty) return;

    final created = await DatabaseService.instance.createProject(
      id: _uuid.v4(),
      name: name,
    );
    final projects = await DatabaseService.instance.getProjects();
    if (_currentDoc != null) {
      await DatabaseService.instance.updateDocumentProject(
        _currentDoc!.id,
        created.id,
      );
      _currentDoc = _currentDoc!.copyWith(projectId: created.id);
    }
    await _refreshRecentDocs();
    if (mounted) {
      setState(() {
        _projects = projects;
        _currentProject = created;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _currentDoc != null
                ? '已新建项目「${created.name}」并将当前文档移入该项目'
                : '已新建项目「${created.name}」',
          ),
        ),
      );
    }
  }

  Future<void> _pickPdf() async {
    if (_isImportingPdf) return;
    final picked = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
    );
    if (picked == null) return;

    setState(() => _isImportingPdf = true);
    try {
      final projectId =
          _currentProject?.id ?? DatabaseService.defaultProjectId;
      final imported = await DocumentLibraryService.instance.importFromByteStream(
        byteStream: picked.readAsByteStream(),
        displayTitle: picked.name,
        projectId: projectId,
        legacySourcePath: picked.path,
      );

      await _openDocumentRecord(
        imported.record,
        resolvedPathOverride: imported.resolvedPath,
      );

      if (mounted && imported.existedInLibrary) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('已匹配书库中的已有文档，笔记与记忆已恢复：${imported.record.title}'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('导入 PDF 失败：$e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isImportingPdf = false);
    }
  }

  Future<void> _openDocumentRecord(
    PdfDocumentRecord record, {
    String? resolvedPathOverride,
  }) async {
    final resolvedPath = resolvedPathOverride ??
        await DocumentLibraryService.instance.resolveDocumentPath(record);

    if (resolvedPath == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '找不到文件「${record.title}」，请点击「打开 PDF」重新导入原文件（内容一致会自动恢复全部笔记）',
            ),
          ),
        );
      }
      return;
    }

    await _strokeManager.setDocument(record.id);
    final alreadyIndexed =
        await DatabaseService.instance.countIndexedDocumentPages(record.id);
    final targetPage = record.lastPage < 1 ? 1 : record.lastPage;
    unawaited(_strokeManager.ensurePageLoaded(targetPage));

    final matchingProject = _projects.cast<ProjectSpace?>().firstWhere(
          (proj) => proj?.id == record.projectId,
          orElse: () => _currentProject,
        );

    await _refreshRecentDocs();
    if (!mounted) return;
    setState(() {
      _currentDoc = record;
      _currentPdfPath = resolvedPath;
      _loadedPdfDoc = null;
      _currentProject = matchingProject;
      _currentPage = targetPage;
      _totalPages = record.totalPages;
      _indexedPages = alreadyIndexed;
    });
  }

  Future<void> _showRecentDocumentsSheet() async {
    await _refreshRecentDocs();
    if (!mounted) return;

    final projectNames = {
      for (final proj in _projects) proj.id: proj.name,
    };

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(ctx).size.height * 0.65,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 12, 8),
                child: Row(
                  children: [
                    const Icon(Icons.library_books_outlined, size: 20),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        '最近文档与本地书库',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _pickPdf();
                      },
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('导入 PDF'),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: _recentDocs.isEmpty
                    ? const Center(child: Text('暂无已导入文档，点击右上角导入本地 PDF'))
                    : ListView.separated(
                        itemCount: _recentDocs.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (_, index) {
                          final doc = _recentDocs[index];
                          final isCurrent = doc.id == _currentDoc?.id;
                          final projName =
                              projectNames[doc.projectId] ?? '默认项目';
                          final pageInfo = doc.totalPages > 0
                              ? '第 ${doc.lastPage}/${doc.totalPages} 页'
                              : '第 ${doc.lastPage} 页';
                          return ListTile(
                            leading: Icon(
                              Icons.picture_as_pdf_outlined,
                              color: isCurrent
                                  ? Theme.of(context).colorScheme.primary
                                  : null,
                            ),
                            title: Text(
                              doc.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text('$projName · $pageInfo'),
                            trailing: isCurrent
                                ? const Chip(
                                    label: Text(
                                      '当前',
                                      style: TextStyle(fontSize: 11),
                                    ),
                                    visualDensity: VisualDensity.compact,
                                  )
                                : null,
                            onTap: () {
                              Navigator.pop(ctx);
                              _openDocumentRecord(doc);
                            },
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _indexWholeDocumentInBackground(
    PdfDocumentRecord record,
    PdfDocument pdfDoc,
  ) async {
    final total = pdfDoc.pages.length;
    if (mounted) {
      setState(() => _totalPages = total);
    }

    int indexed =
        await DatabaseService.instance.countIndexedDocumentPages(record.id);
    if (indexed >= total && total > 0) {
      if (mounted) setState(() => _indexedPages = indexed);
      return;
    }

    for (int i = 0; i < total; i++) {
      if (!mounted || _currentDoc?.id != record.id) return;
      final pageNum = i + 1;
      final existing = await DatabaseService.instance.getDocumentPageText(
        record.id,
        pageNum,
      );
      if (existing == null) {
        try {
          final pageText = await pdfDoc.pages[i].loadText();
          final fullText = pageText?.fullText ?? '';
          if (fullText.trim().isNotEmpty) {
            await DatabaseService.instance.upsertDocumentPageText(
              docId: record.id,
              pageNumber: pageNum,
              content: fullText,
            );
          }
        } catch (_) {}
        indexed = pageNum;
        if (mounted && (pageNum % 3 == 0 || pageNum == total)) {
          setState(() => _indexedPages = indexed);
          await DatabaseService.instance.updateDocumentIndexProgress(
            record.id,
            totalPages: total,
            indexedPages: indexed,
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 12));
      }
    }
  }

  Future<String> _extractCurrentPageText() async {
    final pdfDoc = _loadedPdfDoc;
    if (pdfDoc == null) return '';
    if (_currentPage < 1 || _currentPage > pdfDoc.pages.length) return '';
    try {
      final page = pdfDoc.pages[_currentPage - 1];
      final text = await page.loadText();
      return text?.fullText ?? '';
    } catch (_) {
      return '';
    }
  }

  Future<Uint8List?> _captureViewerSnapshot() async {
    try {
      final boundary = _viewerBoundaryKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) return null;
      final image = await boundary.toImage(pixelRatio: 1.5);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      return byteData?.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }

  Future<void> _indexCurrentPageToMemory() async {
    final doc = _currentDoc;
    if (doc == null || _isIndexingPage) return;

    setState(() => _isIndexingPage = true);
    try {
      final text = await _extractCurrentPageText();
      if (text.trim().isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('当前页为扫描图像，提问时已自动开启“实时看屏”直接识别')),
          );
        }
        return;
      }
      final count = await MemoryService.instance.indexPageText(
        docId: doc.id,
        projectId: _currentProject?.id ?? DatabaseService.defaultProjectId,
        docTitle: doc.title,
        pageNumber: _currentPage,
        text: text,
        scope: MemoryScope.project,
      );
      await _refreshMemoryCount();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已将第 $_currentPage 页写入项目记忆（新增 $count 条切片）')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('写入记忆失败：$e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isIndexingPage = false);
    }
  }

  Future<void> _openSettingsDialog() async {
    final current = await GeminiService.instance.loadConfig();
    final keyCtrl = TextEditingController(text: current.apiKey);
    final modelCtrl = TextEditingController(text: current.chatModel);
    final baseCtrl = TextEditingController(text: current.baseUrl);
    bool autoSaveQa = current.autoSaveQaToMemory;

    if (!mounted) {
      keyCtrl.dispose();
      modelCtrl.dispose();
      baseCtrl.dispose();
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('AI 与记忆设置'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: keyCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Gemini API Key (BYOK，安全加密存储)',
                    hintText: 'AIza...',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: modelCtrl,
                  decoration: const InputDecoration(
                    labelText: '对话模型 ID',
                    hintText: GeminiConfig.defaultChatModel,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: baseCtrl,
                  decoration: const InputDecoration(
                    labelText: 'API Base URL（可选代理）',
                  ),
                ),
                const SizedBox(height: 12),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    '自动沉淀问答到项目记忆',
                    style: TextStyle(fontSize: 14),
                  ),
                  subtitle: const Text(
                    '关闭时仅在你点击书签归档后写入长期记忆，避免低价值对话稀释检索',
                    style: TextStyle(fontSize: 12),
                  ),
                  value: autoSaveQa,
                  onChanged: (v) => setDialogState(() => autoSaveQa = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () async {
                await GeminiService.instance.saveConfig(
                  apiKey: keyCtrl.text,
                  chatModel: modelCtrl.text.isEmpty
                      ? GeminiConfig.defaultChatModel
                      : modelCtrl.text,
                  baseUrl: baseCtrl.text,
                  autoSaveQaToMemory: autoSaveQa,
                );
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    keyCtrl.dispose();
    modelCtrl.dispose();
    baseCtrl.dispose();
  }

  Widget _buildPdfCanvas() {
    final doc = _currentDoc;
    final pdfPath = _currentPdfPath;
    if (doc == null || pdfPath == null) {
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.picture_as_pdf_outlined,
                  size: 64,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(height: 12),
                const Text(
                  '导入本地 PDF 到安全书库，Apple Pencil 直接书写，手指自然滚页缩放',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _isImportingPdf ? null : _pickPdf,
                  icon: _isImportingPdf
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.folder_open),
                  label: Text(_isImportingPdf ? '正在导入...' : '导入 / 打开 PDF 文件'),
                ),
                if (_recentDocs.isNotEmpty) ...[
                  const SizedBox(height: 24),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '最近文档',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                  const SizedBox(height: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 240),
                    child: Card(
                      margin: EdgeInsets.zero,
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: _recentDocs.length > 6
                            ? 6
                            : _recentDocs.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (_, index) {
                          final item = _recentDocs[index];
                          final pageInfo = item.totalPages > 0
                              ? '第 ${item.lastPage}/${item.totalPages} 页'
                              : '第 ${item.lastPage} 页';
                          return ListTile(
                            dense: true,
                            leading: const Icon(Icons.description_outlined),
                            title: Text(
                              item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(pageInfo),
                            onTap: () => _openDocumentRecord(item),
                          );
                        },
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    return RepaintBoundary(
      key: _viewerBoundaryKey,
      child: PdfViewer.file(
        pdfPath,
        key: ValueKey('pdf_${doc.id}'),
        controller: _pdfController,
        initialPageNumber: doc.lastPage < 1 ? 1 : doc.lastPage,
        params: PdfViewerParams(
          onDocumentChanged: (pdfDoc) {
            _loadedPdfDoc = pdfDoc;
            if (pdfDoc != null) {
              _indexWholeDocumentInBackground(doc, pdfDoc);
            }
          },
          onPageChanged: (pageNumber) {
            if (pageNumber == null) return;
            setState(() => _currentPage = pageNumber);
            unawaited(DatabaseService.instance.updateLastPage(doc.id, pageNumber));
            unawaited(_strokeManager.ensurePageLoaded(pageNumber));
          },
          pageOverlaysBuilder: (context, pageRect, page) {
            unawaited(_strokeManager.ensurePageLoaded(page.pageNumber));
            return [
              Positioned.fill(
                child: InkOverlay(
                  key: ValueKey('ink_${doc.id}_${page.pageNumber}'),
                  strokes: _strokeManager.strokesForPage(page.pageNumber),
                  activeTool: _activeTool,
                  activeColor: _activeColor,
                  strokeWidthRatio: _strokeWidthRatio,
                  stylusOnlyMode: _stylusOnlyMode,
                  onStrokesChanged: (updated) =>
                      _strokeManager.updatePageStrokes(page.pageNumber, updated),
                ),
              ),
            ];
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.of(context).size.width >= 760;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 12,
        title: Row(
          children: [
            const Text('InkMind', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(width: 8),
            PopupMenuButton<String>(
              tooltip: '切换或新建项目空间（专用记忆隔离）',
              onSelected: (value) async {
                if (value == '__new__') {
                  await _createProjectDialog();
                  return;
                }
                final selected = _projects.firstWhere((p) => p.id == value);
                if (_currentDoc != null) {
                  await DatabaseService.instance.updateDocumentProject(
                    _currentDoc!.id,
                    selected.id,
                  );
                  _currentDoc = _currentDoc!.copyWith(projectId: selected.id);
                }
                await _refreshRecentDocs();
                if (mounted) {
                  setState(() => _currentProject = selected);
                }
              },
              itemBuilder: (_) => [
                for (final proj in _projects)
                  PopupMenuItem(
                    value: proj.id,
                    child: Text(proj.name),
                  ),
                const PopupMenuDivider(),
                const PopupMenuItem(
                  value: '__new__',
                  child: Row(
                    children: [
                      Icon(Icons.add, size: 16),
                      SizedBox(width: 6),
                      Text('新建项目空间...'),
                    ],
                  ),
                ),
              ],
              child: Chip(
                label: Text(
                  _currentProject?.name ?? '默认项目',
                  style: const TextStyle(fontSize: 12),
                ),
                avatar: const Icon(Icons.folder_special_outlined, size: 15),
                visualDensity: VisualDensity.compact,
              ),
            ),
            if (_currentDoc != null) ...[
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  '${_currentDoc!.title} · P$_currentPage',
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
            ],
          ],
        ),
        actions: [
          IconButton(
            tooltip: '最近文档与书库',
            onPressed: _showRecentDocumentsSheet,
            icon: const Icon(Icons.library_books_outlined),
          ),
          IconButton(
            tooltip: '导入 / 打开 PDF',
            onPressed: _isImportingPdf ? null : _pickPdf,
            icon: _isImportingPdf
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.folder_open_outlined),
          ),
          IconButton(
            tooltip: '将当前页写入项目记忆（共 $_memoryCount 条记忆）',
            onPressed: _currentDoc == null || _isIndexingPage
                ? null
                : _indexCurrentPageToMemory,
            icon: _isIndexingPage
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.bookmark_add_outlined),
          ),
          IconButton(
            tooltip: '切换 AI 助手',
            onPressed: () {
              if (isWide) {
                setState(() => _showAiSidebar = !_showAiSidebar);
              } else {
                showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => SizedBox(
                    height: MediaQuery.of(context).size.height * 0.78,
                    child: AiSidebar(
                      currentDoc: _currentDoc,
                      currentProject: _currentProject,
                      currentPage: _currentPage,
                      totalPages: _totalPages,
                      indexedPages: _indexedPages,
                      onExtractCurrentPageText: _extractCurrentPageText,
                      onCapturePageSnapshot: _captureViewerSnapshot,
                      onMemoryUpdated: _refreshMemoryCount,
                    ),
                  ),
                );
              }
            },
            icon: const Icon(Icons.auto_awesome),
          ),
          IconButton(
            tooltip: 'AI 设置',
            onPressed: _openSettingsDialog,
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: Column(
        children: [
          _buildToolbar(),
          Expanded(
            child: Row(
              children: [
                Expanded(child: _buildPdfCanvas()),
                if (isWide && _showAiSidebar)
                  SizedBox(
                    width: 360,
                    child: AiSidebar(
                      currentDoc: _currentDoc,
                      currentProject: _currentProject,
                      currentPage: _currentPage,
                      totalPages: _totalPages,
                      indexedPages: _indexedPages,
                      onExtractCurrentPageText: _extractCurrentPageText,
                      onCapturePageSnapshot: _captureViewerSnapshot,
                      onMemoryUpdated: _refreshMemoryCount,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildToolbar() {
    final cs = Theme.of(context).colorScheme;
    final canUndo = _strokeManager.canUndo(_currentPage);
    final canRedo = _strokeManager.canRedo(_currentPage);

    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        border: Border(bottom: BorderSide(color: cs.outlineVariant)),
      ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          _toolChip(InkTool.pan, Icons.pan_tool_outlined, '浏览'),
          _toolChip(InkTool.pen, Icons.edit_outlined, '钢笔'),
          _toolChip(InkTool.highlighter, Icons.highlight_outlined, '荧光笔'),
          _toolChip(InkTool.eraser, Icons.auto_fix_normal_outlined, '橡皮'),
          const VerticalDivider(width: 16, indent: 10, endIndent: 10),
          for (final preset in _widthPresets)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 8),
              child: ChoiceChip(
                label: Text(preset.$1, style: const TextStyle(fontSize: 11.5)),
                selected: (_strokeWidthRatio - preset.$2).abs() < 0.0005,
                onSelected: (_) =>
                    setState(() => _strokeWidthRatio = preset.$2),
                visualDensity: VisualDensity.compact,
              ),
            ),
          const VerticalDivider(width: 16, indent: 10, endIndent: 10),
          for (final color in _palette)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: GestureDetector(
                onTap: () => setState(() => _activeColor = color),
                child: CircleAvatar(
                  radius: 12,
                  backgroundColor: color,
                  child: _activeColor == color
                      ? const Icon(Icons.check, size: 14, color: Colors.white)
                      : null,
                ),
              ),
            ),
          const VerticalDivider(width: 16, indent: 10, endIndent: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 8),
            child: FilterChip(
              avatar: const Icon(Icons.draw_outlined, size: 15),
              label: const Text('仅笔书写', style: TextStyle(fontSize: 11.5)),
              tooltip: '开启后 Apple Pencil 写字，手指直接翻页缩放（防手掌误触）',
              selected: _stylusOnlyMode,
              onSelected: (v) => setState(() => _stylusOnlyMode = v),
              visualDensity: VisualDensity.compact,
            ),
          ),
          IconButton(
            tooltip: '撤销上一笔',
            onPressed: canUndo ? () => _strokeManager.undo(_currentPage) : null,
            icon: const Icon(Icons.undo_rounded),
          ),
          IconButton(
            tooltip: '重做',
            onPressed: canRedo ? () => _strokeManager.redo(_currentPage) : null,
            icon: const Icon(Icons.redo_rounded),
          ),
        ],
      ),
    );
  }

  Widget _toolChip(InkTool tool, IconData icon, String label) {
    final selected = _activeTool == tool;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 7),
      child: ChoiceChip(
        avatar: Icon(icon, size: 16),
        label: Text(label, style: const TextStyle(fontSize: 12)),
        selected: selected,
        onSelected: (_) => setState(() => _activeTool = tool),
        visualDensity: VisualDensity.compact,
      ),
    );
  }
}
