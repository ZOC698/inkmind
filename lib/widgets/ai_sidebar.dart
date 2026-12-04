import 'dart:async';
import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';
import '../models/ai_mode.dart';
import '../models/memory_item.dart';
import '../services/database_service.dart';
import '../services/gemini_service.dart';
import '../services/memory_service.dart';

class AiSidebar extends StatefulWidget {
  final PdfDocumentRecord? currentDoc;
  final ProjectSpace? currentProject;
  final int currentPage;
  final int totalPages;
  final int indexedPages;
  final Future<String> Function() onExtractCurrentPageText;
  final Future<Uint8List?> Function() onCapturePageSnapshot;
  final VoidCallback? onMemoryUpdated;

  const AiSidebar({
    super.key,
    required this.currentDoc,
    required this.currentProject,
    required this.currentPage,
    required this.totalPages,
    required this.indexedPages,
    required this.onExtractCurrentPageText,
    required this.onCapturePageSnapshot,
    this.onMemoryUpdated,
  });

  @override
  State<AiSidebar> createState() => _AiSidebarState();
}

class _AiSidebarState extends State<AiSidebar> {
  static const _uuid = Uuid();
  final _inputController = TextEditingController();
  final _scrollController = ScrollController();

  List<ChatMessage> _messages = [];
  AiMode _activeMode = AiMode.study;

  // Effortless ambient context toggles (like Gemini in Chrome, zero lasso needed)
  bool _watchScreen = true;
  bool _crossPageLink = true;
  bool _useGlobalMemory = true;

  bool _isStreaming = false;
  String _streamingBuffer = '';
  String? _errorMessage;
  int _lastMemoryHits = 0;
  int _lastCrossPageHits = 0;
  GeminiCancelToken? _cancelToken;

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  @override
  void didUpdateWidget(covariant AiSidebar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentDoc?.id != widget.currentDoc?.id) {
      _cancelGeneration();
      _loadHistory();
    }
  }

  Future<void> _loadHistory() async {
    final doc = widget.currentDoc;
    if (doc == null) {
      if (mounted) {
        setState(() {
          _messages = [];
          _errorMessage = null;
        });
      }
      return;
    }
    final list = await DatabaseService.instance.loadChatMessages(doc.id);
    if (mounted) {
      setState(() {
        _messages = list;
        _errorMessage = null;
      });
      _scrollToBottom();
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _cancelGeneration() {
    _cancelToken?.cancel();
  }

  Future<void> _pinAnswerToMemory(ChatMessage msg, MemoryScope scope) async {
    final docId = widget.currentDoc?.id ?? 'scratchpad';
    final projectId =
        widget.currentProject?.id ?? DatabaseService.defaultProjectId;
    final docTitle = widget.currentDoc?.title ?? '自由笔记';

    try {
      await MemoryService.instance.saveMemoryEntry(
        docId: docId,
        projectId: projectId,
        docTitle: docTitle,
        pageNumber: msg.pageNumber,
        content: msg.text,
        sourceType: 'note_summary',
        scope: scope,
      );
      widget.onMemoryUpdated?.call();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已归档到「${scope.label}」长期记忆')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('归档记忆失败：$e')),
        );
      }
    }
  }

  Future<void> _sendQuestion() async {
    final question = _inputController.text.trim();
    if (question.isEmpty || _isStreaming) return;

    final config = await GeminiService.instance.loadConfig();
    if (!config.isConfigured) {
      if (mounted) {
        setState(() {
          _errorMessage = '请先点击右上角设置图标，填入你的 Gemini API Key。';
        });
      }
      return;
    }

    final docId = widget.currentDoc?.id ?? 'scratchpad';
    final projectId =
        widget.currentProject?.id ?? DatabaseService.defaultProjectId;
    final docTitle = widget.currentDoc?.title ?? '未打开文档';
    final currentPage = widget.currentPage;
    _inputController.clear();

    final cancelToken = GeminiCancelToken();
    _cancelToken = cancelToken;

    final userMsg = ChatMessage(
      id: _uuid.v4(),
      docId: docId,
      pageNumber: currentPage,
      role: 'user',
      mode: _activeMode.name,
      text: question,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );

    final historySnapshot = List<ChatMessage>.of(_messages);

    setState(() {
      _messages = [..._messages, userMsg];
      _isStreaming = true;
      _streamingBuffer = '';
      _errorMessage = null;
      _lastMemoryHits = 0;
      _lastCrossPageHits = 0;
    });
    await DatabaseService.instance.insertChatMessage(userMsg);
    _scrollToBottom();

    CrossPageBundle crossPages = const CrossPageBundle();
    DualMemoryBundle dualMemories = const DualMemoryBundle();

    try {
      String? pageText;
      Uint8List? snapshot;
      if (_watchScreen && widget.currentDoc != null) {
        pageText = await widget.onExtractCurrentPageText();
        snapshot = await widget.onCapturePageSnapshot();
      }

      if (_crossPageLink && widget.currentDoc != null) {
        crossPages = await MemoryService.instance.retrieveCrossPageContext(
          docId: docId,
          currentPage: currentPage,
          query: question,
          currentPageText: pageText,
        );
      }

      dualMemories = await MemoryService.instance.retrieveDualMemories(
        query: question,
        docId: docId,
        projectId: projectId,
        includeGlobal: _useGlobalMemory,
      );

      if (mounted) {
        setState(() {
          _lastMemoryHits = dualMemories.totalHits;
          _lastCrossPageHits = crossPages.totalLinkedPages;
        });
      }

      final stream = GeminiService.instance.streamChat(
        userQuestion: question,
        mode: _activeMode,
        recentHistory: historySnapshot,
        currentPageText: pageText,
        currentPageNumber: currentPage,
        totalPages: widget.totalPages,
        docTitle: docTitle,
        projectName: widget.currentProject?.name,
        pageSnapshotPng: snapshot,
        crossPageContext: crossPages,
        dualMemories: dualMemories,
        cancelToken: cancelToken,
      );

      await for (final chunk in stream) {
        if (!mounted || cancelToken.isCancelled) break;
        setState(() => _streamingBuffer += chunk);
        _scrollToBottom();
      }

      final finalAnswer = _streamingBuffer.trim();
      if (finalAnswer.isEmpty) {
        if (mounted) {
          setState(() {
            _isStreaming = false;
            _streamingBuffer = '';
            _errorMessage = '未收到模型回复，请检查网络、模型 ID 或 API Key。';
          });
        }
        return;
      }

      final modelMsg = ChatMessage(
        id: _uuid.v4(),
        docId: docId,
        pageNumber: currentPage,
        role: 'model',
        mode: _activeMode.name,
        text: finalAnswer,
        memoryHitCount: dualMemories.totalHits,
        crossPageHitCount: crossPages.totalLinkedPages,
        createdAt: DateTime.now().millisecondsSinceEpoch,
      );

      await DatabaseService.instance.insertChatMessage(modelMsg);

      // Only persist successful answers into long-term memory when explicitly
      // enabled in settings, avoiding memory pollution from casual turns or errors.
      if (config.autoSaveQaToMemory) {
        final qaText =
            '问：$question\n答：${finalAnswer.length > 600 ? finalAnswer.substring(0, 600) : finalAnswer}';
        unawaited(
          MemoryService.instance
              .saveMemoryEntry(
                docId: docId,
                projectId: projectId,
                docTitle: docTitle,
                pageNumber: currentPage,
                content: qaText,
                sourceType: 'chat_qa',
                scope: MemoryScope.project,
              )
              .then((_) => widget.onMemoryUpdated?.call())
              .catchError((_) {}),
        );
      }

      if (mounted) {
        setState(() {
          _messages = [..._messages, modelMsg];
          _streamingBuffer = '';
          _isStreaming = false;
        });
        _scrollToBottom();
      }
    } on GeminiApiException catch (e) {
      await _handleStreamFailure(
        error: e,
        docId: docId,
        currentPage: currentPage,
        dualMemories: dualMemories,
        crossPages: crossPages,
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _isStreaming = false;
          _streamingBuffer = '';
          _errorMessage = 'AI 对话出错：$e';
        });
      }
    } finally {
      if (identical(_cancelToken, cancelToken)) {
        _cancelToken = null;
      }
    }
  }

  Future<void> _handleStreamFailure({
    required GeminiApiException error,
    required String docId,
    required int currentPage,
    required DualMemoryBundle dualMemories,
    required CrossPageBundle crossPages,
  }) async {
    if (error.code == GeminiErrorCode.cancelled) {
      final partial = _streamingBuffer.trim();
      if (partial.isNotEmpty) {
        final partialMsg = ChatMessage(
          id: _uuid.v4(),
          docId: docId,
          pageNumber: currentPage,
          role: 'model',
          mode: _activeMode.name,
          text: '$partial\n\n（已停止生成）',
          memoryHitCount: dualMemories.totalHits,
          crossPageHitCount: crossPages.totalLinkedPages,
          createdAt: DateTime.now().millisecondsSinceEpoch,
        );
        await DatabaseService.instance.insertChatMessage(partialMsg);
        if (mounted) {
          setState(() {
            _messages = [..._messages, partialMsg];
            _streamingBuffer = '';
            _isStreaming = false;
          });
          _scrollToBottom();
        }
      } else if (mounted) {
        setState(() {
          _streamingBuffer = '';
          _isStreaming = false;
        });
      }
      return;
    }

    // Never persist API/network error text into long-term memory or chat context.
    if (mounted) {
      setState(() {
        _streamingBuffer = '';
        _isStreaming = false;
        _errorMessage = error.message;
      });
    }
  }

  @override
  void dispose() {
    _cancelToken?.cancel();
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final pageStatus = widget.totalPages > 0
        ? '第 ${widget.currentPage}/${widget.totalPages} 页 · 已联动 ${widget.indexedPages} 页'
        : '第 ${widget.currentPage} 页';

    return Container(
      decoration: BoxDecoration(
        color: cs.surfaceContainerLowest,
        border: Border(left: BorderSide(color: cs.outlineVariant)),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: Row(
              children: [
                Icon(Icons.auto_awesome, size: 18, color: cs.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'InkMind AI · $pageStatus',
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
              ],
            ),
          ),
          // AI Operating Modes Bar
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              children: AiMode.values.map((mode) {
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(
                      mode.label,
                      style: const TextStyle(fontSize: 12),
                    ),
                    selected: _activeMode == mode,
                    onSelected: (_) => setState(() => _activeMode = mode),
                    visualDensity: VisualDensity.compact,
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 4),
          // Ambient Context Bar (Gemini in Chrome style)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                FilterChip(
                  label: const Text('实时看屏', style: TextStyle(fontSize: 11.5)),
                  selected: _watchScreen,
                  onSelected: (v) => setState(() => _watchScreen = v),
                  visualDensity: VisualDensity.compact,
                ),
                FilterChip(
                  label: const Text('跨页联动', style: TextStyle(fontSize: 11.5)),
                  selected: _crossPageLink,
                  onSelected: (v) => setState(() => _crossPageLink = v),
                  visualDensity: VisualDensity.compact,
                ),
                FilterChip(
                  label: const Text('跨项目记忆', style: TextStyle(fontSize: 11.5)),
                  selected: _useGlobalMemory,
                  onSelected: (v) => setState(() => _useGlobalMemory = v),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
          ),
          const Divider(height: 12),
          Expanded(
            child: ListView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.all(12),
              itemCount: _messages.length + (_isStreaming ? 1 : 0),
              itemBuilder: (context, index) {
                if (_isStreaming && index == _messages.length) {
                  return _MessageBubble(
                    isUser: false,
                    text: _streamingBuffer.isEmpty
                        ? '正在看屏与跨页思考...'
                        : _streamingBuffer,
                    memoryHits: _lastMemoryHits,
                    crossPageHits: _lastCrossPageHits,
                  );
                }
                final msg = _messages[index];
                return _MessageBubble(
                  isUser: msg.role == 'user',
                  text: msg.text,
                  memoryHits: msg.memoryHitCount,
                  crossPageHits: msg.crossPageHitCount,
                  onArchive: msg.role == 'model'
                      ? (scope) => _pinAnswerToMemory(msg, scope)
                      : null,
                );
              },
            ),
          ),
          if (_errorMessage != null)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(10, 0, 10, 4),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: cs.errorContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Icon(Icons.error_outline, size: 16, color: cs.onErrorContainer),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _errorMessage!,
                      style: TextStyle(
                        fontSize: 12,
                        color: cs.onErrorContainer,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close, size: 16, color: cs.onErrorContainer),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(() => _errorMessage = null),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _inputController,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _sendQuestion(),
                    decoration: InputDecoration(
                      hintText: '${_activeMode.shortDesc}（可直接在页上画圈再问）...',
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                if (_isStreaming)
                  IconButton.filledTonal(
                    tooltip: '停止生成',
                    onPressed: _cancelGeneration,
                    icon: const Icon(Icons.stop_rounded),
                  )
                else
                  IconButton.filled(
                    tooltip: '发送提问',
                    onPressed: _sendQuestion,
                    icon: const Icon(Icons.send_rounded),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  final bool isUser;
  final String text;
  final int memoryHits;
  final int crossPageHits;
  final ValueChanged<MemoryScope>? onArchive;

  const _MessageBubble({
    required this.isUser,
    required this.text,
    this.memoryHits = 0,
    this.crossPageHits = 0,
    this.onArchive,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final badges = <String>[
      if (crossPageHits > 0) '跨页联动 $crossPageHits 页',
      if (memoryHits > 0) '命中记忆 $memoryHits 条',
    ];

    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        constraints: const BoxConstraints(maxWidth: 330),
        decoration: BoxDecoration(
          color: isUser ? cs.primaryContainer : cs.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!isUser && badges.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  badges.join(' · '),
                  style: TextStyle(
                    fontSize: 11,
                    color: cs.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            SelectableText(
              text,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.45,
                color: isUser ? cs.onPrimaryContainer : cs.onSurface,
              ),
            ),
            if (!isUser && onArchive != null)
              Align(
                alignment: Alignment.centerRight,
                child: PopupMenuButton<MemoryScope>(
                  tooltip: '归档此回复到长期记忆',
                  icon: Icon(
                    Icons.bookmark_add_outlined,
                    size: 16,
                    color: cs.onSurfaceVariant,
                  ),
                  onSelected: onArchive,
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: MemoryScope.project,
                      child: Text('存入当前项目专用记忆'),
                    ),
                    PopupMenuItem(
                      value: MemoryScope.global,
                      child: Text('存入跨项目全局统一记忆'),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
