import 'dart:async';
import 'package:flutter/services.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';
import '../models/ai_mode.dart';
import '../models/memory_item.dart';
import '../services/database_service.dart';
import '../services/gemini_service.dart';
import '../services/memory_service.dart';
import '../theme/inkmind_theme.dart';
import 'ai_reasoning_stage.dart';

class AiSidebar extends StatefulWidget {
  final PdfDocumentRecord? currentDoc;
  final ProjectSpace? currentProject;
  final int currentPage;
  final int totalPages;
  final int indexedPages;
  final Future<String> Function() onExtractCurrentPageText;
  final Future<Uint8List?> Function() onCapturePageSnapshot;
  final VoidCallback? onMemoryUpdated;
  final bool collapsed;
  final VoidCallback? onToggleCollapse;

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
    this.collapsed = false,
    this.onToggleCollapse,
  });

  static IconData iconForMode(AiMode mode) {
    return switch (mode) {
      AiMode.study => Icons.school_outlined,
      AiMode.summary => Icons.summarize_outlined,
      AiMode.quiz => Icons.quiz_outlined,
      AiMode.edit => Icons.edit_note_rounded,
      AiMode.organize => Icons.bookmarks_outlined,
    };
  }

  @override
  State<AiSidebar> createState() => _AiSidebarState();
}

class _AiSidebarState extends State<AiSidebar> {
  static const _uuid = Uuid();
  final _inputController = TextEditingController();
  final _inputFocus = FocusNode();
  final _scrollController = ScrollController();

  List<ChatMessage> _messages = [];
  AiMode _activeMode = AiMode.study;

  // Effortless ambient context toggles (like Gemini in Chrome, zero lasso needed)
  bool _watchScreen = true;
  bool _crossPageLink = true;
  bool _useGlobalMemory = true;

  bool _isStreaming = false;
  bool _composerFocused = false;
  AiPipelineStage _pipelineStage = AiPipelineStage.idle;
  String _streamingBuffer = '';
  String? _errorMessage;
  int _lastMemoryHits = 0;
  int _lastCrossPageHits = 0;
  GeminiCancelToken? _cancelToken;

  @override
  void initState() {
    super.initState();
    _inputFocus.addListener(_onFocusChanged);
    _loadHistory();
  }

  void _onFocusChanged() {
    if (mounted && _composerFocused != _inputFocus.hasFocus) {
      setState(() => _composerFocused = _inputFocus.hasFocus);
    }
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
          duration: InkMindMotion.resolve(context, InkMindMotion.standard),
          curve: InkMindMotion.easeOut,
        );
      }
    });
  }

  void _cancelGeneration() {
    _cancelToken?.cancel();
  }

  Future<void> _copyText(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('已复制到剪贴板'),
          duration: Duration(seconds: 2),
        ),
      );
    }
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

  Future<void> _sendQuestion([String? overridePrompt]) async {
    final question = (overridePrompt ?? _inputController.text).trim();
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
    if (overridePrompt == null) {
      _inputController.clear();
    }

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
      _pipelineStage = _watchScreen
          ? AiPipelineStage.watchingScreen
          : AiPipelineStage.linkingPages;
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
        if (mounted) {
          setState(() => _pipelineStage = AiPipelineStage.linkingPages);
        }
        crossPages = await MemoryService.instance.retrieveCrossPageContext(
          docId: docId,
          currentPage: currentPage,
          query: question,
          currentPageText: pageText,
        );
      }

      if (mounted) {
        setState(() {
          _lastCrossPageHits = crossPages.totalLinkedPages;
          _pipelineStage = AiPipelineStage.recallingMemory;
        });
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
          _pipelineStage = AiPipelineStage.drafting;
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
            _pipelineStage = AiPipelineStage.idle;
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
          _pipelineStage = AiPipelineStage.idle;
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
          _pipelineStage = AiPipelineStage.idle;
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
            _pipelineStage = AiPipelineStage.idle;
          });
          _scrollToBottom();
        }
      } else if (mounted) {
        setState(() {
          _streamingBuffer = '';
          _isStreaming = false;
          _pipelineStage = AiPipelineStage.idle;
        });
      }
      return;
    }

    if (mounted) {
      setState(() {
        _streamingBuffer = '';
        _isStreaming = false;
        _pipelineStage = AiPipelineStage.idle;
        _errorMessage = error.message;
      });
    }
  }

  @override
  void dispose() {
    _cancelToken?.cancel();
    _inputFocus.removeListener(_onFocusChanged);
    _inputFocus.dispose();
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  /// Collapsed 48px morphing icon rail (click any mode icon to expand directly).
  Widget _buildCollapsedRail(BuildContext context) {
    final c = InkMindColors.of(context);
    return Container(
      decoration: BoxDecoration(
        color: c.usesFrostedGlass ? c.glassTint : c.surface,
        border: Border(left: BorderSide(color: c.border)),
      ),
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        children: [
          Tooltip(
            message: '展开 AI 伴读栏',
            child: InkWell(
              borderRadius: BorderRadius.circular(InkMindRadius.md),
              onTap: widget.onToggleCollapse,
              child: Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: c.surfaceSubtle,
                  borderRadius: BorderRadius.circular(InkMindRadius.md),
                  border: Border.all(color: c.border),
                ),
                child: Icon(
                  Icons.chevron_left_rounded,
                  size: 18,
                  color: c.textPrimary,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _isStreaming ? c.accent : c.success,
            ),
          ),
          const SizedBox(height: 12),
          Divider(height: 1, indent: 10, endIndent: 10, color: c.border),
          const SizedBox(height: 10),
          for (final mode in AiMode.values) ...[
            _RailModeIconButton(
              icon: AiSidebar.iconForMode(mode),
              tooltip: '${mode.label}模式：${mode.shortDesc}',
              selected: _activeMode == mode,
              onTap: () {
                setState(() => _activeMode = mode);
                widget.onToggleCollapse?.call();
              },
            ),
            const SizedBox(height: 6),
          ],
          const Spacer(),
          Tooltip(
            message: _watchScreen ? '实时看屏已开启' : '实时看屏已关闭',
            child: Container(
              width: 30,
              height: 30,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: _watchScreen ? c.accentSubtle : Colors.transparent,
                borderRadius: BorderRadius.circular(InkMindRadius.sm),
              ),
              child: Icon(
                Icons.visibility_outlined,
                size: 15,
                color: _watchScreen ? c.accentText : c.textMuted,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.collapsed) {
      return _buildCollapsedRail(context);
    }

    final c = InkMindColors.of(context);
    final hasDoc = widget.currentDoc != null;
    final pageMeta = hasDoc
        ? (widget.totalPages > 0
            ? 'P ${widget.currentPage}/${widget.totalPages} · 已联动 ${widget.indexedPages} 页'
            : 'P ${widget.currentPage}')
        : '书库待命';

    return Container(
      color: c.usesFrostedGlass ? c.glassTint : c.surface,
      child: Column(
        children: [
          // Header strip
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 10, 8),
            child: Row(
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _isStreaming ? c.accent : c.success,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  'InkMind AI',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: c.textPrimary,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: c.surfaceSubtle,
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        pageMeta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: c.textSecondary,
                          fontFeatures: InkMindTheme.tabularFigures,
                        ),
                      ),
                    ),
                  ),
                ),
                if (widget.onToggleCollapse != null) ...[
                  const SizedBox(width: 4),
                  Tooltip(
                    message: '收起为极简图标轨',
                    child: InkWell(
                      borderRadius: BorderRadius.circular(InkMindRadius.sm),
                      onTap: widget.onToggleCollapse,
                      child: Padding(
                        padding: const EdgeInsets.all(5),
                        child: Icon(
                          Icons.chevron_right_rounded,
                          size: 17,
                          color: c.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),

          // Full-width 5-mode segmented control (uses skin-aware elevated thumb)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: _ModeSegmentedBar(
              activeMode: _activeMode,
              onChanged: (m) => setState(() => _activeMode = m),
            ),
          ),
          const SizedBox(height: 8),

          // Ambient Context Controls
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Expanded(
                  child: _ContextTogglePill(
                    icon: Icons.visibility_outlined,
                    label: '实时看屏',
                    active: _watchScreen,
                    onTap: () => setState(() => _watchScreen = !_watchScreen),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _ContextTogglePill(
                    icon: Icons.link_rounded,
                    label: '跨页联动',
                    active: _crossPageLink,
                    onTap: () =>
                        setState(() => _crossPageLink = !_crossPageLink),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _ContextTogglePill(
                    icon: Icons.hub_outlined,
                    label: '全局记忆',
                    active: _useGlobalMemory,
                    onTap: () =>
                        setState(() => _useGlobalMemory = !_useGlobalMemory),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Divider(height: 1, color: c.border),

          // Messages or structured empty starter view
          Expanded(
            child: _messages.isEmpty && !_isStreaming
                ? _AiEmptyStarter(
                    mode: _activeMode,
                    onPickPrompt: (prompt) => _sendQuestion(prompt),
                  )
                : ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
                    itemCount: _messages.length + (_isStreaming ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (_isStreaming && index == _messages.length) {
                        if (_streamingBuffer.isEmpty) {
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 14),
                            child: AiReasoningStageIndicator(
                              stage: _pipelineStage == AiPipelineStage.idle
                                  ? AiPipelineStage.drafting
                                  : _pipelineStage,
                              crossPageHits: _lastCrossPageHits,
                              memoryHits: _lastMemoryHits,
                            ),
                          );
                        }
                        return _ModelReplyBlock(
                          text: _streamingBuffer,
                          isStreaming: true,
                          memoryHits: _lastMemoryHits,
                          crossPageHits: _lastCrossPageHits,
                        );
                      }
                      final msg = _messages[index];
                      if (msg.role == 'user') {
                        return _UserMessageBubble(text: msg.text);
                      }
                      return _ModelReplyBlock(
                        text: msg.text,
                        isStreaming: false,
                        memoryHits: msg.memoryHitCount,
                        crossPageHits: msg.crossPageHitCount,
                        onCopy: () => _copyText(msg.text),
                        onArchive: (scope) => _pinAnswerToMemory(msg, scope),
                      );
                    },
                  ),
          ),

          // Inline error banner
          if (_errorMessage != null)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: c.dangerSubtle,
                borderRadius: BorderRadius.circular(InkMindRadius.md),
                border: Border.all(color: c.danger.withValues(alpha: 0.25)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(
                      Icons.error_outline_rounded,
                      size: 15,
                      color: c.onDangerSubtle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _errorMessage!,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.4,
                        color: c.onDangerSubtle,
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: () => setState(() => _errorMessage = null),
                    borderRadius: BorderRadius.circular(4),
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: Icon(
                        Icons.close_rounded,
                        size: 15,
                        color: c.onDangerSubtle,
                      ),
                    ),
                  ),
                ],
              ),
            ),

          // Refined Composer (concentric outer 12px = inner 8px + 4px pad)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
            child: AnimatedContainer(
              duration: InkMindMotion.resolve(context, InkMindMotion.fast),
              padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius: BorderRadius.circular(InkMindRadius.xl),
                border: Border.all(
                  color: _composerFocused ? c.accent : c.borderStrong,
                  width: _composerFocused ? 1.5 : 1,
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _inputController,
                      focusNode: _inputFocus,
                      minLines: 1,
                      maxLines: 5,
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.45,
                        color: c.textPrimary,
                      ),
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _sendQuestion(),
                      decoration: InputDecoration(
                        hintText: '${_activeMode.shortDesc}（可直接在页上画圈再问）…',
                        hintStyle: TextStyle(
                          fontSize: 13,
                          color: c.textMuted,
                        ),
                        isDense: true,
                        filled: false,
                        contentPadding:
                            const EdgeInsets.symmetric(vertical: 8),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Tooltip(
                      message: _isStreaming ? '停止生成' : '发送提问',
                      child: Material(
                        color: _isStreaming ? c.surfaceSubtle : c.accent,
                        borderRadius: BorderRadius.circular(InkMindRadius.md),
                        child: InkWell(
                          borderRadius:
                              BorderRadius.circular(InkMindRadius.md),
                          onTap: _isStreaming
                              ? _cancelGeneration
                              : () => _sendQuestion(),
                          child: SizedBox(
                            width: 32,
                            height: 32,
                            child: Icon(
                              _isStreaming
                                  ? Icons.stop_rounded
                                  : Icons.arrow_upward_rounded,
                              size: 18,
                              color: _isStreaming
                                  ? c.textPrimary
                                  : c.onAccent,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RailModeIconButton extends StatefulWidget {
  final IconData icon;
  final String tooltip;
  final bool selected;
  final VoidCallback onTap;

  const _RailModeIconButton({
    required this.icon,
    required this.tooltip,
    required this.selected,
    required this.onTap,
  });

  @override
  State<_RailModeIconButton> createState() => _RailModeIconButtonState();
}

class _RailModeIconButtonState extends State<_RailModeIconButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final c = InkMindColors.of(context);
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: InkMindMotion.resolve(context, InkMindMotion.fast),
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: widget.selected
                  ? c.surfaceSelected
                  : _hovered
                      ? c.surfaceSubtle
                      : Colors.transparent,
              borderRadius: BorderRadius.circular(InkMindRadius.md),
            ),
            child: Icon(
              widget.icon,
              size: 17,
              color: widget.selected ? c.onSurfaceSelected : c.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _ModeSegmentedBar extends StatelessWidget {
  final AiMode activeMode;
  final ValueChanged<AiMode> onChanged;

  const _ModeSegmentedBar({
    required this.activeMode,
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
          for (final mode in AiMode.values)
            Expanded(
              child: Tooltip(
                message: '${mode.label}：${mode.shortDesc}',
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    onTap: () => onChanged(mode),
                    child: AnimatedContainer(
                      duration:
                          InkMindMotion.resolve(context, InkMindMotion.fast),
                      curve: InkMindMotion.easeOut,
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: activeMode == mode
                            ? c.segmentedThumb
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(InkMindRadius.sm),
                        boxShadow: activeMode == mode
                            ? [
                                BoxShadow(
                                  color: c.shadowColor,
                                  blurRadius: 3,
                                  offset: const Offset(0, 1),
                                ),
                              ]
                            : const [],
                      ),
                      child: Text(
                        mode.shortLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: activeMode == mode
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: activeMode == mode
                              ? c.textPrimary
                              : c.textSecondary,
                        ),
                      ),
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

class _ContextTogglePill extends StatefulWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _ContextTogglePill({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  State<_ContextTogglePill> createState() => _ContextTogglePillState();
}

class _ContextTogglePillState extends State<_ContextTogglePill> {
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
          curve: InkMindMotion.easeOut,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: widget.active
                ? c.surfaceSubtle
                : _hovered
                    ? c.surfaceSubtle.withValues(alpha: 0.5)
                    : Colors.transparent,
            borderRadius: BorderRadius.circular(InkMindRadius.sm),
            border: Border.all(
              color: widget.active ? c.borderStrong : c.border,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.active ? c.accent : c.borderStrong,
                ),
              ),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight:
                        widget.active ? FontWeight.w600 : FontWeight.w400,
                    color: widget.active ? c.textPrimary : c.textMuted,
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

class _AiEmptyStarter extends StatelessWidget {
  final AiMode mode;
  final ValueChanged<String> onPickPrompt;

  const _AiEmptyStarter({
    required this.mode,
    required this.onPickPrompt,
  });

  @override
  Widget build(BuildContext context) {
    final c = InkMindColors.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: c.surfaceSubtle,
              borderRadius: BorderRadius.circular(5),
            ),
            child: Text(
              '${mode.label}模式',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: c.textSecondary,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            mode.shortDesc,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: c.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '用红笔或荧光笔在页面上直接画圈、打问号，再发问即可自动看屏并跨页呼应。',
            style: TextStyle(
              fontSize: 12.5,
              height: 1.5,
              color: c.textSecondary,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            '快捷提问',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: c.textMuted,
            ),
          ),
          const SizedBox(height: 8),
          for (final prompt in mode.quickPrompts) ...[
            _QuickPromptRow(
              text: prompt,
              onTap: () => onPickPrompt(prompt),
            ),
            const SizedBox(height: 6),
          ],
        ],
      ),
    );
  }
}

class _QuickPromptRow extends StatefulWidget {
  final String text;
  final VoidCallback onTap;

  const _QuickPromptRow({
    required this.text,
    required this.onTap,
  });

  @override
  State<_QuickPromptRow> createState() => _QuickPromptRowState();
}

class _QuickPromptRowState extends State<_QuickPromptRow> {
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
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
          decoration: BoxDecoration(
            color: _hovered ? c.surfaceSubtle : c.surface,
            borderRadius: BorderRadius.circular(InkMindRadius.md),
            border: Border.all(
              color: _hovered ? c.borderStrong : c.border,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  widget.text,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.4,
                    color: c.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.north_east_rounded,
                size: 14,
                color: _hovered ? c.textPrimary : c.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UserMessageBubble extends StatelessWidget {
  final String text;

  const _UserMessageBubble({required this.text});

  @override
  Widget build(BuildContext context) {
    final c = InkMindColors.of(context);
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        margin: const EdgeInsets.only(bottom: 14, left: 36),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: c.surfaceSelected,
          borderRadius: BorderRadius.circular(InkMindRadius.lg),
        ),
        child: SelectableText(
          text,
          style: TextStyle(
            fontSize: 13.5,
            height: 1.45,
            color: c.onSurfaceSelected,
          ),
        ),
      ),
    );
  }
}

class _ModelReplyBlock extends StatelessWidget {
  final String text;
  final bool isStreaming;
  final int memoryHits;
  final int crossPageHits;
  final VoidCallback? onCopy;
  final ValueChanged<MemoryScope>? onArchive;

  const _ModelReplyBlock({
    required this.text,
    required this.isStreaming,
    this.memoryHits = 0,
    this.crossPageHits = 0,
    this.onCopy,
    this.onArchive,
  });

  @override
  Widget build(BuildContext context) {
    final c = InkMindColors.of(context);
    final badges = <String>[
      if (crossPageHits > 0) '跨页联动 $crossPageHits 页',
      if (memoryHits > 0) '命中记忆 $memoryHits 条',
    ];

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      decoration: BoxDecoration(
        color: c.surfaceSubtle.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(InkMindRadius.lg),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (badges.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final badge in badges)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: c.accentSubtle,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        badge,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: c.accentText,
                          fontFeatures: InkMindTheme.tabularFigures,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          if (text.isNotEmpty)
            SelectionArea(
              child: GptMarkdown(
                text,
                useDollarSignsForLatex: true,
                isStreaming: isStreaming,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.55,
                  color: c.textPrimary,
                ),
              ),
            ),
          if (!isStreaming && text.isNotEmpty) ...[
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (onCopy != null)
                  _ReplyActionButton(
                    icon: Icons.content_copy_rounded,
                    label: '复制',
                    onTap: onCopy!,
                  ),
                if (onArchive != null) ...[
                  const SizedBox(width: 4),
                  PopupMenuButton<MemoryScope>(
                    tooltip: '归档此回复到长期记忆',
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
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 4,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.bookmark_add_outlined,
                            size: 14,
                            color: c.textSecondary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '归档记忆',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: c.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _ReplyActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _ReplyActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = InkMindColors.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(InkMindRadius.sm),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13.5, color: c.textSecondary),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: c.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
