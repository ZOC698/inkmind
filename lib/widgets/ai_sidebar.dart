import 'dart:typed_data';
import 'package:flutter/material.dart';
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

  const AiSidebar({
    super.key,
    required this.currentDoc,
    required this.currentProject,
    required this.currentPage,
    required this.totalPages,
    required this.indexedPages,
    required this.onExtractCurrentPageText,
    required this.onCapturePageSnapshot,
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
  int _lastMemoryHits = 0;
  int _lastCrossPageHits = 0;

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  @override
  void didUpdateWidget(covariant AiSidebar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentDoc?.id != widget.currentDoc?.id) {
      _loadHistory();
    }
  }

  Future<void> _loadHistory() async {
    final doc = widget.currentDoc;
    if (doc == null) {
      setState(() => _messages = []);
      return;
    }
    final list = await DatabaseService.instance.loadChatMessages(doc.id);
    if (mounted) {
      setState(() => _messages = list);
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

  Future<void> _pinAnswerToMemory(ChatMessage msg, MemoryScope scope) async {
    final docId = widget.currentDoc?.id ?? 'scratchpad';
    final projectId =
        widget.currentProject?.id ?? DatabaseService.defaultProjectId;
    final docTitle = widget.currentDoc?.title ?? '自由笔记';

    await MemoryService.instance.saveMemoryEntry(
      docId: docId,
      projectId: projectId,
      docTitle: docTitle,
      pageNumber: msg.pageNumber,
      content: msg.text,
      sourceType: 'note_summary',
      scope: scope,
    );

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已归档到「${scope.label}」长期记忆')),
      );
    }
  }

  Future<void> _sendQuestion() async {
    final question = _inputController.text.trim();
    if (question.isEmpty || _isStreaming) return;

    final docId = widget.currentDoc?.id ?? 'scratchpad';
    final projectId =
        widget.currentProject?.id ?? DatabaseService.defaultProjectId;
    final docTitle = widget.currentDoc?.title ?? '未打开文档';
    _inputController.clear();

    final userMsg = ChatMessage(
      id: _uuid.v4(),
      docId: docId,
      pageNumber: widget.currentPage,
      role: 'user',
      mode: _activeMode.name,
      text: question,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );

    setState(() {
      _messages = [..._messages, userMsg];
      _isStreaming = true;
      _streamingBuffer = '';
      _lastMemoryHits = 0;
      _lastCrossPageHits = 0;
    });
    await DatabaseService.instance.insertChatMessage(userMsg);
    _scrollToBottom();

    try {
      String? pageText;
      Uint8List? snapshot;
      if (_watchScreen && widget.currentDoc != null) {
        pageText = await widget.onExtractCurrentPageText();
        snapshot = await widget.onCapturePageSnapshot();
      }

      CrossPageBundle crossPages = const CrossPageBundle();
      if (_crossPageLink && widget.currentDoc != null) {
        crossPages = await MemoryService.instance.retrieveCrossPageContext(
          docId: docId,
          currentPage: widget.currentPage,
          query: question,
          currentPageText: pageText,
        );
      }

      final dualMemories = await MemoryService.instance.retrieveDualMemories(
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
        recentHistory: _messages.take(_messages.length - 1).toList(),
        currentPageText: pageText,
        currentPageNumber: widget.currentPage,
        totalPages: widget.totalPages,
        docTitle: docTitle,
        projectName: widget.currentProject?.name,
        pageSnapshotPng: snapshot,
        crossPageContext: crossPages,
        dualMemories: dualMemories,
      );

      await for (final chunk in stream) {
        if (!mounted) break;
        setState(() => _streamingBuffer += chunk);
        _scrollToBottom();
      }

      final finalAnswer = _streamingBuffer.trim().isEmpty
          ? '（未收到模型回复，请检查网络或 API Key）'
          : _streamingBuffer;

      final modelMsg = ChatMessage(
        id: _uuid.v4(),
        docId: docId,
        pageNumber: widget.currentPage,
        role: 'model',
        mode: _activeMode.name,
        text: finalAnswer,
        memoryHitCount: dualMemories.totalHits,
        crossPageHitCount: crossPages.totalLinkedPages,
        createdAt: DateTime.now().millisecondsSinceEpoch,
      );

      await DatabaseService.instance.insertChatMessage(modelMsg);

      if (!finalAnswer.startsWith('请求失败')) {
        final qaText =
            '问：$question\n答：${finalAnswer.length > 600 ? finalAnswer.substring(0, 600) : finalAnswer}';
        MemoryService.instance.saveMemoryEntry(
          docId: docId,
          projectId: projectId,
          docTitle: docTitle,
          pageNumber: widget.currentPage,
          content: qaText,
          sourceType: 'chat_qa',
          scope: MemoryScope.project,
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
    } catch (e) {
      if (mounted) {
        setState(() {
          _isStreaming = false;
          _streamingBuffer = '';
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('AI 对话出错：$e')),
        );
      }
    }
  }

  @override
  void dispose() {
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
                    label: Text(mode.label, style: const TextStyle(fontSize: 12)),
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
                    text: _streamingBuffer.isEmpty ? '正在看屏与跨页思考...' : _streamingBuffer,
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
                IconButton.filled(
                  onPressed: _isStreaming ? null : _sendQuestion,
                  icon: _isStreaming
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send_rounded),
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
