import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:uuid/uuid.dart';
import '../brushes/brush_preset.dart';
import '../brushes/brush_tip_cache.dart';
import '../models/ai_mode.dart';
import '../models/memory_item.dart';
import '../models/stroke.dart';
import '../services/database_service.dart';
import '../services/document_library_service.dart';
import '../services/gemini_service.dart';
import '../services/memory_service.dart';
import '../services/page_stroke_manager.dart';
import '../theme/inkmind_theme.dart';
import '../widgets/ai_sidebar.dart';
import '../widgets/brush_library_sheet.dart';
import '../widgets/canvas_brush_sliders.dart';
import '../widgets/color_picker_dialog.dart';
import '../widgets/floating_ink_toolbar.dart';
import '../widgets/ink_overlay.dart';
import '../widgets/library_view.dart';
import '../widgets/skin_picker_sheet.dart';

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

  // Tool & Procreate-style brush states (pen/art brush and highlighter keep independent settings)
  InkTool _activeTool = InkTool.pen;
  ActiveBrushSettings _brushSettings =
      ActiveBrushSettings.fromPreset(BrushCatalog.byId('technical_pen'));
  ActiveBrushSettings _highlighterSettings =
      ActiveBrushSettings.fromPreset(BrushCatalog.byId('highlighter'));
  EraserMode _eraserMode = EraserMode.wholeStroke;
  Color _activeColor = FloatingInkToolbar.palette.first.$2;
  bool _stylusOnlyMode = InkOverlay.defaultStylusOnly;
  bool _showAiSidebar = true;
  bool _showLibraryHome = true;
  bool _isIndexingPage = false;
  bool _isImportingPdf = false;
  double _sidebarWidth = 380;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(BrushTipCache.instance.ensureLoaded());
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
        content: SizedBox(
          width: 380,
          child: TextField(
            controller: ctrl,
            autofocus: true,
            onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
            decoration: const InputDecoration(
              labelText: '项目名称',
              hintText: '例如：2027 考研数学 / 电路原理',
            ),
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
    final moveCurrent = !_showLibraryHome && _currentDoc != null;
    if (moveCurrent) {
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
            moveCurrent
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
              '找不到文件「${record.title}」，请点击「导入 PDF」重新导入原文件（内容一致会自动恢复全部笔记）',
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
      _showLibraryHome = false;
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
          unawaited(_refreshRecentDocs());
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
    ThemeMode selectedTheme = InkMindThemeController.instance.mode.value;
    InkMindSkin selectedSkin = InkMindThemeController.instance.skin.value;

    if (!mounted) {
      keyCtrl.dispose();
      modelCtrl.dispose();
      baseCtrl.dispose();
      return;
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final c = InkMindColors.of(ctx);
          return AlertDialog(
            title: const Text('设置'),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '界面外观',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: c.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: c.surfaceSubtle,
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(color: c.border),
                      ),
                      child: Row(
                        children: [
                          for (final item in const [
                            (ThemeMode.system, '跟随系统'),
                            (ThemeMode.light, '浅色极简'),
                            (ThemeMode.dark, '暗夜极简'),
                          ])
                            Expanded(
                              child: GestureDetector(
                                onTap: () {
                                  setDialogState(() => selectedTheme = item.$1);
                                  unawaited(InkMindThemeController.instance
                                      .setMode(item.$1));
                                },
                                child: Container(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 6),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: selectedTheme == item.$1
                                        ? c.segmentedThumb
                                        : Colors.transparent,
                                    borderRadius:
                                        BorderRadius.circular(InkMindRadius.sm),
                                  ),
                                  child: Text(
                                    item.$2,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: selectedTheme == item.$1
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                      color: selectedTheme == item.$1
                                          ? c.textPrimary
                                          : c.textSecondary,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '视觉皮肤',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: c.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: c.surfaceSubtle,
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(color: c.border),
                      ),
                      child: Row(
                        children: [
                          for (final skin in InkMindSkin.values)
                            Expanded(
                              child: GestureDetector(
                                onTap: () {
                                  setDialogState(() => selectedSkin = skin);
                                  unawaited(InkMindThemeController.instance
                                      .setSkin(skin));
                                },
                                child: Container(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 6),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: selectedSkin == skin
                                        ? c.segmentedThumb
                                        : Colors.transparent,
                                    borderRadius:
                                        BorderRadius.circular(InkMindRadius.sm),
                                  ),
                                  child: Text(
                                    skin.label,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: selectedSkin == skin
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                      color: selectedSkin == skin
                                          ? c.textPrimary
                                          : c.textSecondary,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      'AI 模型与凭据（OS 级安全加密存储）',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: c.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 10),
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
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: c.surfaceSubtle,
                        borderRadius: BorderRadius.circular(InkMindRadius.md),
                        border: Border.all(color: c.border),
                      ),
                      child: SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          '自动沉淀问答到项目记忆',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: c.textPrimary,
                          ),
                        ),
                        subtitle: Text(
                          '关闭时仅在点击「归档记忆」后写入长期记忆',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: c.textSecondary,
                          ),
                        ),
                        value: autoSaveQa,
                        onChanged: (v) => setDialogState(() => autoSaveQa = v),
                      ),
                    ),
                  ],
                ),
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
                child: const Text('保存设置'),
              ),
            ],
          );
        },
      ),
    );
    keyCtrl.dispose();
    modelCtrl.dispose();
    baseCtrl.dispose();
  }

  Widget _buildMainCanvas() {
    final c = InkMindColors.of(context);
    final doc = _currentDoc;
    final pdfPath = _currentPdfPath;

    if (_showLibraryHome || doc == null || pdfPath == null) {
      return LibraryView(
        projects: _projects,
        documents: _recentDocs,
        activeDocId: doc?.id,
        memoryCount: _memoryCount,
        isImporting: _isImportingPdf,
        onOpenDocument: _openDocumentRecord,
        onImportPdf: _pickPdf,
        onCreateProject: _createProjectDialog,
      );
    }

    return Container(
      color: c.canvasBg,
      child: Stack(
        children: [
          Positioned.fill(
            child: RepaintBoundary(
              key: _viewerBoundaryKey,
              child: PdfViewer.file(
                pdfPath,
                key: ValueKey('pdf_${doc.id}'),
                controller: _pdfController,
                initialPageNumber: doc.lastPage < 1 ? 1 : doc.lastPage,
                params: PdfViewerParams(
                  backgroundColor: c.canvasBg,
                  onDocumentChanged: (pdfDoc) {
                    _loadedPdfDoc = pdfDoc;
                    if (pdfDoc != null) {
                      _indexWholeDocumentInBackground(doc, pdfDoc);
                    }
                  },
                  onPageChanged: (pageNumber) {
                    if (pageNumber == null) return;
                    setState(() => _currentPage = pageNumber);
                    unawaited(
                      DatabaseService.instance.updateLastPage(doc.id, pageNumber),
                    );
                    unawaited(_strokeManager.ensurePageLoaded(pageNumber));
                  },
                  pageOverlaysBuilder: (context, pageRect, page) {
                    unawaited(_strokeManager.ensurePageLoaded(page.pageNumber));
                    return [
                      Positioned.fill(
                        child: InkOverlay(
                          key: ValueKey('ink_${doc.id}_${page.pageNumber}'),
                          strokes:
                              _strokeManager.strokesForPage(page.pageNumber),
                          activeTool: _activeTool,
                          activeColor: _activeColor,
                          strokeWidthRatio: _activeTool == InkTool.highlighter
                              ? _highlighterSettings.widthRatio
                              : _brushSettings.widthRatio,
                          brushSettings: _activeTool == InkTool.highlighter
                              ? _highlighterSettings
                              : _brushSettings,
                          eraserMode: _eraserMode,
                          stylusOnlyMode: _stylusOnlyMode,
                          onStrokesChanged: (updated) => _strokeManager
                              .updatePageStrokes(page.pageNumber, updated),
                        ),
                      ),
                    ];
                  },
                ),
              ),
            ),
          ),

          // Floating Studio Ink Dock anchored cleanly at top-center
          Positioned(
            top: InkMindSpace.sm,
            left: InkMindSpace.sm,
            right: InkMindSpace.sm,
            child: Center(
              child: FloatingInkToolbar(
                activeTool: _activeTool,
                brushSettings: _brushSettings,
                eraserMode: _eraserMode,
                activeColor: _activeColor,
                strokeWidthRatio: _activeTool == InkTool.highlighter
                    ? _highlighterSettings.widthRatio
                    : _brushSettings.widthRatio,
                stylusOnlyMode: _stylusOnlyMode,
                canUndo: _strokeManager.canUndo(_currentPage),
                canRedo: _strokeManager.canRedo(_currentPage),
                onToolChanged: (t) => setState(() => _activeTool = t),
                onOpenBrushLibrary: () => showBrushLibraryDialog(
                  context: context,
                  initialSettings: _activeTool == InkTool.highlighter
                      ? _highlighterSettings
                      : _brushSettings,
                  activeColor: _activeColor,
                  onChanged: (next) => setState(() {
                    if (next.preset.isHighlighter) {
                      _highlighterSettings = next;
                      _activeTool = InkTool.highlighter;
                    } else {
                      _brushSettings = next;
                      _activeTool = InkTool.pen;
                    }
                  }),
                ),
                onEraserModeChanged: (m) => setState(() => _eraserMode = m),
                onColorChanged: (col) => setState(() => _activeColor = col),
                onOpenColorPicker: () => showStudioColorPickerDialog(
                  context: context,
                  initialColor: _activeColor,
                  onColorSelected: (col) => setState(() => _activeColor = col),
                ),
                onWidthChanged: (w) => setState(() {
                  if (_activeTool == InkTool.highlighter) {
                    _highlighterSettings =
                        _highlighterSettings.copyWith(widthRatio: w);
                  } else {
                    _brushSettings = _brushSettings.copyWith(widthRatio: w);
                  }
                }),
                onStylusOnlyChanged: (v) => setState(() => _stylusOnlyMode = v),
                onUndo: () => _strokeManager.undo(_currentPage),
                onRedo: () => _strokeManager.redo(_currentPage),
              ),
            ),
          ),

          // Procreate-inspired left-edge vertical Size & Opacity sliders
          if (_activeTool == InkTool.pen || _activeTool == InkTool.highlighter)
            Positioned(
              left: InkMindSpace.sm,
              top: 72,
              bottom: 24,
              child: Center(
                child: CanvasBrushSliders(
                  settings: _activeTool == InkTool.highlighter
                      ? _highlighterSettings
                      : _brushSettings,
                  activeColor: _activeColor,
                  onWidthChanged: (w) => setState(() {
                    if (_activeTool == InkTool.highlighter) {
                      _highlighterSettings =
                          _highlighterSettings.copyWith(widthRatio: w);
                    } else {
                      _brushSettings = _brushSettings.copyWith(widthRatio: w);
                    }
                  }),
                  onOpacityChanged: (o) => setState(() {
                    if (_activeTool == InkTool.highlighter) {
                      _highlighterSettings =
                          _highlighterSettings.copyWith(opacity: o);
                    } else {
                      _brushSettings = _brushSettings.copyWith(opacity: o);
                    }
                  }),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context, bool isWide) {
    final c = InkMindColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hasDoc = _currentDoc != null;
    final isReading = hasDoc && !_showLibraryHome;

    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: Row(
        children: [
          // Brand / Home trigger
          Tooltip(
            message: isReading ? '返回本地书库' : 'InkMind 书库',
            child: InkWell(
              borderRadius: BorderRadius.circular(InkMindRadius.sm),
              onTap: hasDoc
                  ? () => setState(() => _showLibraryHome = !_showLibraryHome)
                  : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const InkMindBrandMark(size: 22),
                    const SizedBox(width: 8),
                    Text(
                      'InkMind',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                        color: c.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Breadcrumb separator + Project Space selector
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              '/',
              style: TextStyle(fontSize: 14, color: c.borderStrong),
            ),
          ),
          PopupMenuButton<String>(
            tooltip: '切换或新建项目空间（项目记忆彼此隔离）',
            onSelected: (value) async {
              if (value == '__new__') {
                await _createProjectDialog();
                return;
              }
              final selected = _projects.firstWhere((p) => p.id == value);
              if (isReading && _currentDoc != null) {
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
                  child: Row(
                    children: [
                      Icon(
                        proj.id == _currentProject?.id
                            ? Icons.check_rounded
                            : Icons.folder_outlined,
                        size: 16,
                        color: proj.id == _currentProject?.id
                            ? c.accentText
                            : c.textSecondary,
                      ),
                      const SizedBox(width: 8),
                      Text(proj.name),
                    ],
                  ),
                ),
              const PopupMenuDivider(),
              const PopupMenuItem(
                value: '__new__',
                child: Row(
                  children: [
                    Icon(Icons.add_rounded, size: 16),
                    SizedBox(width: 8),
                    Text('新建项目空间…'),
                  ],
                ),
              ),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _currentProject?.name ?? '默认项目',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: c.textSecondary,
                    ),
                  ),
                  const SizedBox(width: 3),
                  Icon(
                    Icons.unfold_more_rounded,
                    size: 14,
                    color: c.textMuted,
                  ),
                ],
              ),
            ),
          ),

          // Active document breadcrumb & tabular page pill
          if (isReading) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                '/',
                style: TextStyle(fontSize: 14, color: c.borderStrong),
              ),
            ),
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      _currentDoc!.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: c.surfaceSubtle,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      _totalPages > 0
                          ? 'P $_currentPage/$_totalPages'
                          : 'P $_currentPage',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: c.textSecondary,
                        fontFeatures: InkMindTheme.tabularFigures,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ] else
            const Spacer(),

          // Right-aligned compact utility actions
          if (hasDoc)
            _HeaderIconButton(
              icon: isReading
                  ? Icons.grid_view_rounded
                  : Icons.menu_book_outlined,
              tooltip: isReading ? '切换到本地书库' : '返回正在阅读的文档',
              active: !isReading,
              onTap: () => setState(() => _showLibraryHome = !_showLibraryHome),
            ),
          if (isReading) ...[
            const SizedBox(width: 2),
            _HeaderIconButton(
              icon: Icons.upload_file_outlined,
              tooltip: '导入 / 打开 PDF',
              loading: _isImportingPdf,
              onTap: _isImportingPdf ? null : _pickPdf,
            ),
            const SizedBox(width: 2),
            _HeaderIconButton(
              icon: Icons.bookmark_add_outlined,
              tooltip: '将当前页写入项目记忆（共 $_memoryCount 条记忆）',
              loading: _isIndexingPage,
              onTap: _isIndexingPage ? null : _indexCurrentPageToMemory,
            ),
          ],
          const SizedBox(width: 2),
          _HeaderIconButton(
            icon: Icons.palette_outlined,
            tooltip: '切换皮肤与主题（${c.skin.label}）',
            onTap: () => showSkinPickerDialog(context),
          ),
          const SizedBox(width: 2),
          _HeaderIconButton(
            icon: isDark
                ? Icons.light_mode_outlined
                : Icons.dark_mode_outlined,
            tooltip: isDark ? '切换浅色模式' : '切换暗夜模式',
            onTap: () =>
                InkMindThemeController.instance.toggleLightDark(context),
          ),
          const SizedBox(width: 2),
          _HeaderIconButton(
            icon: Icons.auto_awesome_outlined,
            tooltip: isWide
                ? (_showAiSidebar ? '隐藏 AI 伴读栏' : '展开 AI 伴读栏')
                : '打开 AI 伴读助手',
            active: isWide && _showAiSidebar,
            onTap: () {
              if (isWide) {
                setState(() => _showAiSidebar = !_showAiSidebar);
              } else {
                showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => SizedBox(
                    height: MediaQuery.of(context).size.height * 0.80,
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
          ),
          const SizedBox(width: 2),
          _HeaderIconButton(
            icon: Icons.tune_rounded,
            tooltip: '外观与 AI 设置',
            onTap: _openSettingsDialog,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.of(context).size.width >= 820;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(context, isWide),
            Expanded(
              child: Row(
                children: [
                  Expanded(child: _buildMainCanvas()),
                  if (isWide) ...[
                    if (_showAiSidebar)
                      _SidebarResizeHandle(
                        onDragDelta: (dx) {
                          setState(() {
                            _sidebarWidth =
                                (_sidebarWidth - dx).clamp(320.0, 520.0);
                          });
                        },
                      ),
                    AnimatedContainer(
                      duration: InkMindMotion.resolve(
                        context,
                        InkMindMotion.panel,
                      ),
                      curve: InkMindMotion.easeOut,
                      width: _showAiSidebar ? _sidebarWidth : 48,
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final showRail =
                              !_showAiSidebar || constraints.maxWidth < 280;
                          return AiSidebar(
                            currentDoc: _currentDoc,
                            currentProject: _currentProject,
                            currentPage: _currentPage,
                            totalPages: _totalPages,
                            indexedPages: _indexedPages,
                            collapsed: showRail,
                            onToggleCollapse: () => setState(
                              () => _showAiSidebar = !_showAiSidebar,
                            ),
                            onExtractCurrentPageText: _extractCurrentPageText,
                            onCapturePageSnapshot: _captureViewerSnapshot,
                            onMemoryUpdated: _refreshMemoryCount,
                          );
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeaderIconButton extends StatefulWidget {
  final IconData icon;
  final String tooltip;
  final bool active;
  final bool loading;
  final VoidCallback? onTap;

  const _HeaderIconButton({
    required this.icon,
    required this.tooltip,
    this.active = false,
    this.loading = false,
    this.onTap,
  });

  @override
  State<_HeaderIconButton> createState() => _HeaderIconButtonState();
}

class _HeaderIconButtonState extends State<_HeaderIconButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final c = InkMindColors.of(context);
    final enabled = widget.onTap != null && !widget.loading;
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: enabled ? widget.onTap : null,
          child: AnimatedContainer(
            duration: InkMindMotion.resolve(context, InkMindMotion.fast),
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: widget.active
                  ? c.surfaceSubtle
                  : (enabled && _hovered)
                      ? c.surfaceSubtle
                      : Colors.transparent,
              borderRadius: BorderRadius.circular(InkMindRadius.md),
              border: widget.active ? Border.all(color: c.border) : null,
            ),
            child: widget.loading
                ? SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.8,
                      color: c.accent,
                    ),
                  )
                : Icon(
                    widget.icon,
                    size: 18,
                    color: widget.active
                        ? c.textPrimary
                        : enabled
                            ? c.textSecondary
                            : c.textMuted.withValues(alpha: 0.45),
                  ),
          ),
        ),
      ),
    );
  }
}

class _SidebarResizeHandle extends StatefulWidget {
  final ValueChanged<double> onDragDelta;

  const _SidebarResizeHandle({required this.onDragDelta});

  @override
  State<_SidebarResizeHandle> createState() => _SidebarResizeHandleState();
}

class _SidebarResizeHandleState extends State<_SidebarResizeHandle> {
  bool _hovered = false;
  bool _dragging = false;

  @override
  Widget build(BuildContext context) {
    final c = InkMindColors.of(context);
    final highlight = _hovered || _dragging;
    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragStart: (_) => setState(() => _dragging = true),
        onHorizontalDragEnd: (_) => setState(() => _dragging = false),
        onHorizontalDragCancel: () => setState(() => _dragging = false),
        onHorizontalDragUpdate: (details) => widget.onDragDelta(details.delta.dx),
        child: SizedBox(
          width: 5,
          child: Center(
            child: AnimatedContainer(
              duration: InkMindMotion.resolve(context, InkMindMotion.fast),
              width: highlight ? 2 : 1,
              color: highlight ? c.accent : c.border,
            ),
          ),
        ),
      ),
    );
  }
}
