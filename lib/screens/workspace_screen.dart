import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';
import 'package:uuid/uuid.dart';
import '../models/ai_mode.dart';
import '../models/memory_item.dart';
import '../models/stroke.dart';
import '../services/database_service.dart';
import '../services/gemini_service.dart';
import '../services/memory_service.dart';
import '../widgets/ai_sidebar.dart';
import '../widgets/ink_overlay.dart';

class WorkspaceScreen extends StatefulWidget {
  const WorkspaceScreen({super.key});

  @override
  State<WorkspaceScreen> createState() => _WorkspaceScreenState();
}

class _WorkspaceScreenState extends State<WorkspaceScreen> {
  static const _uuid = Uuid();

  final PdfViewerController _pdfController = PdfViewerController();
  final GlobalKey _viewerBoundaryKey = GlobalKey();

  List<ProjectSpace> _projects = [];
  ProjectSpace? _currentProject;
  PdfDocumentRecord? _currentDoc;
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

  // Per-page stroke cache + undo history
  final Map<int, List<InkStroke>> _pageStrokes = {};
  final Map<int, List<List<InkStroke>>> _undoStack = {};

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
    _loadInitialState();
  }

  Future<void> _loadInitialState() async {
    final projects = await DatabaseService.instance.getProjects();
    final count = await DatabaseService.instance.countMemoryChunks();
    if (mounted) {
      setState(() {
        _projects = projects;
        _currentProject = projects.isNotEmpty ? projects.first : null;
        _memoryCount = count;
      });
    }
  }

  Future<void> _refreshMemoryCount() async {
    final count = await DatabaseService.instance.countMemoryChunks();
    if (mounted) setState(() => _memoryCount = count);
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
    }
    if (mounted) {
      setState(() {
        _projects = projects;
        _currentProject = created;
      });
    }
  }

  Future<void> _pickPdf() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
    );
    final path = result?.files.single.path;
    if (path == null) return;

    final projectId =
        _currentProject?.id ?? DatabaseService.defaultProjectId;
    final record = await DatabaseService.instance.upsertDocument(
      id: _uuid.v4(),
      projectId: projectId,
      title: p.basename(path),
      filePath: path,
    );

    final alreadyIndexed =
        await DatabaseService.instance.countIndexedDocumentPages(record.id);

    setState(() {
      _currentDoc = record;
      _currentPage = record.lastPage;
      _totalPages = record.totalPages;
      _indexedPages = alreadyIndexed;
      _pageStrokes.clear();
      _undoStack.clear();
    });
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

  Future<void> _ensurePageStrokesLoaded(int pageNumber) async {
    final doc = _currentDoc;
    if (doc == null || _pageStrokes.containsKey(pageNumber)) return;
    final loaded = await DatabaseService.instance.loadPageStrokes(
      doc.id,
      pageNumber,
    );
    if (mounted) {
      setState(() {
        _pageStrokes[pageNumber] = loaded;
      });
    }
  }

  void _updatePageStrokes(int pageNumber, List<InkStroke> updated) {
    final doc = _currentDoc;
    if (doc == null) return;
    final prev = _pageStrokes[pageNumber] ?? const [];
    _undoStack.putIfAbsent(pageNumber, () => []).add(List.of(prev));
    if (_undoStack[pageNumber]!.length > 40) {
      _undoStack[pageNumber]!.removeAt(0);
    }

    setState(() {
      _pageStrokes[pageNumber] = updated;
    });
    DatabaseService.instance.savePageStrokes(doc.id, pageNumber, updated);
  }

  void _undoCurrentPage() {
    final doc = _currentDoc;
    final stack = _undoStack[_currentPage];
    if (doc == null || stack == null || stack.isEmpty) return;
    final previous = stack.removeLast();
    setState(() {
      _pageStrokes[_currentPage] = previous;
    });
    DatabaseService.instance.savePageStrokes(doc.id, _currentPage, previous);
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
    } finally {
      if (mounted) setState(() => _isIndexingPage = false);
    }
  }

  Future<void> _openSettingsDialog() async {
    final current = await GeminiService.instance.loadConfig();
    final keyCtrl = TextEditingController(text: current.apiKey);
    final modelCtrl = TextEditingController(text: current.chatModel);
    final baseCtrl = TextEditingController(text: current.baseUrl);

    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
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
                  labelText: 'Gemini API Key (BYOK)',
                  hintText: 'AIza...',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: modelCtrl,
                decoration: const InputDecoration(
                  labelText: '对话模型 ID',
                  hintText: 'gemini-2.5-flash',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: baseCtrl,
                decoration: const InputDecoration(
                  labelText: 'API Base URL（可选代理）',
                ),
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
                    ? 'gemini-2.5-flash'
                    : modelCtrl.text,
                baseUrl: baseCtrl.text,
              );
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('保存'),
          ),
        ],
      ),
    );
  }

  Widget _buildPdfCanvas() {
    final doc = _currentDoc;
    if (doc == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.picture_as_pdf_outlined,
              size: 64,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(height: 12),
            const Text('打开本地 PDF，Apple Pencil 直接书写，手指自然滚页缩放'),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _pickPdf,
              icon: const Icon(Icons.folder_open),
              label: const Text('打开 PDF 文件'),
            ),
          ],
        ),
      );
    }

    return RepaintBoundary(
      key: _viewerBoundaryKey,
      child: PdfViewer.file(
        doc.filePath,
        controller: _pdfController,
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
            DatabaseService.instance.updateLastPage(doc.id, pageNumber);
            _ensurePageStrokesLoaded(pageNumber);
          },
          pageOverlaysBuilder: (context, pageRect, page) {
            _ensurePageStrokesLoaded(page.pageNumber);
            return [
              Positioned.fill(
                child: InkOverlay(
                  key: ValueKey('ink_${doc.id}_${page.pageNumber}_$_stylusOnlyMode'),
                  strokes: _pageStrokes[page.pageNumber] ?? const [],
                  activeTool: _activeTool,
                  activeColor: _activeColor,
                  strokeWidthRatio: _strokeWidthRatio,
                  stylusOnlyMode: _stylusOnlyMode,
                  onStrokesChanged: (updated) =>
                      _updatePageStrokes(page.pageNumber, updated),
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
                }
                setState(() => _currentProject = selected);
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
            tooltip: '打开 PDF',
            onPressed: _pickPdf,
            icon: const Icon(Icons.folder_open_outlined),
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
            onPressed: _undoCurrentPage,
            icon: const Icon(Icons.undo_rounded),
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
