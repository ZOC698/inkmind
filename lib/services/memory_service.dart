import 'dart:math' as math;
import 'package:uuid/uuid.dart';
import '../models/ai_mode.dart';
import '../models/memory_item.dart';
import 'database_service.dart';
import 'gemini_service.dart';

class CrossPageBundle {
  final Map<int, String> adjacentPages;
  final List<DocumentPageText> relatedPages;

  const CrossPageBundle({
    this.adjacentPages = const {},
    this.relatedPages = const [],
  });

  int get totalLinkedPages => adjacentPages.length + relatedPages.length;
}

class DualMemoryBundle {
  final List<RetrievedMemory> projectMemories;
  final List<RetrievedMemory> globalMemories;

  const DualMemoryBundle({
    this.projectMemories = const [],
    this.globalMemories = const [],
  });

  int get totalHits => projectMemories.length + globalMemories.length;
}

class MemoryService {
  MemoryService._();
  static final MemoryService instance = MemoryService._();
  static const _uuid = Uuid();

  /// Stores page text into both the full-document cross-page cache and
  /// the scoped long-term memory store (project or global).
  Future<int> indexPageText({
    required String docId,
    required String projectId,
    required String docTitle,
    required int pageNumber,
    required String text,
    MemoryScope scope = MemoryScope.project,
  }) async {
    final cleaned = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleaned.isEmpty) return 0;

    await DatabaseService.instance.upsertDocumentPageText(
      docId: docId,
      pageNumber: pageNumber,
      content: cleaned,
    );

    final chunks = _chunkText(cleaned, chunkSize: 500, overlap: 80);
    final scopeId = _resolveScopeId(scope, docId: docId, projectId: projectId);
    int indexed = 0;

    for (final piece in chunks) {
      final embedding = await GeminiService.instance.embedText(piece);
      final chunk = MemoryChunk(
        id: _uuid.v4(),
        scopeType: scope,
        scopeId: scopeId,
        docId: docId,
        docTitle: docTitle,
        pageNumber: pageNumber,
        sourceType: 'pdf_page',
        content: piece,
        embedding: embedding,
        createdAt: DateTime.now().millisecondsSinceEpoch,
      );
      await DatabaseService.instance.insertMemoryChunk(chunk);
      indexed++;
    }
    return indexed;
  }

  /// Persists a Q&A turn or summarized insight into scoped memory.
  Future<void> saveMemoryEntry({
    required String docId,
    required String projectId,
    required String docTitle,
    required int pageNumber,
    required String content,
    required String sourceType, // 'chat_qa' | 'note_summary'
    MemoryScope scope = MemoryScope.project,
  }) async {
    final trimmed = content.trim();
    if (trimmed.isEmpty) return;

    final embedding = await GeminiService.instance.embedText(trimmed);
    final chunk = MemoryChunk(
      id: _uuid.v4(),
      scopeType: scope,
      scopeId: _resolveScopeId(scope, docId: docId, projectId: projectId),
      docId: docId,
      docTitle: docTitle,
      pageNumber: pageNumber,
      sourceType: sourceType,
      content: trimmed,
      embedding: embedding,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
    await DatabaseService.instance.insertMemoryChunk(chunk);
  }

  /// Builds cross-page context for the currently open PDF:
  /// 1) Adjacent pages (prev/next) for continuous multi-page derivations.
  /// 2) Whole-document semantic/keyword hits from earlier or later pages.
  Future<CrossPageBundle> retrieveCrossPageContext({
    required String docId,
    required int currentPage,
    required String query,
    String? currentPageText,
  }) async {
    final adjacent = <int, String>{};
    for (final neighbor in [currentPage - 1, currentPage + 1]) {
      if (neighbor < 1) continue;
      final page = await DatabaseService.instance.getDocumentPageText(
        docId,
        neighbor,
      );
      if (page != null && page.text.isNotEmpty) {
        adjacent[neighbor] = page.text.length > 900
            ? '${page.text.substring(0, 900)}...'
            : page.text;
      }
    }

    // Enrich search query with key terms from the current page if user prompt is short
    final searchQuery = query.trim().length < 8 &&
            currentPageText != null &&
            currentPageText.trim().isNotEmpty
        ? '$query ${currentPageText.substring(0, math.min(120, currentPageText.length))}'
        : query;

    final rawHits = await DatabaseService.instance.searchDocumentPages(
      docId,
      searchQuery,
      excludePage: currentPage,
      limit: 5,
    );

    final related = rawHits
        .where((p) => !adjacent.containsKey(p.pageNumber))
        .take(3)
        .toList();

    return CrossPageBundle(
      adjacentPages: adjacent,
      relatedPages: related,
    );
  }

  /// Retrieves dual-layer long-term memories:
  /// - Dedicated memories scoped to the current document & project.
  /// - Unified global memories across all projects.
  Future<DualMemoryBundle> retrieveDualMemories({
    required String query,
    required String docId,
    required String projectId,
    bool includeGlobal = true,
    int topKPerLayer = 4,
    double minScore = 0.45,
  }) async {
    final queryEmb = await GeminiService.instance.embedText(query);

    final docChunks = await _retrieveSingleScope(
      query: query,
      queryEmb: queryEmb,
      scopeType: MemoryScope.document,
      scopeId: docId,
      topK: topKPerLayer,
      minScore: minScore,
    );
    final projChunks = await _retrieveSingleScope(
      query: query,
      queryEmb: queryEmb,
      scopeType: MemoryScope.project,
      scopeId: projectId,
      topK: topKPerLayer,
      minScore: minScore,
    );

    final mergedDedicated = <RetrievedMemory>[...docChunks, ...projChunks]
      ..sort((a, b) => b.score.compareTo(a.score));

    final globalChunks = includeGlobal
        ? await _retrieveSingleScope(
            query: query,
            queryEmb: queryEmb,
            scopeType: MemoryScope.global,
            scopeId: 'global',
            topK: topKPerLayer,
            minScore: minScore,
          )
        : const <RetrievedMemory>[];

    return DualMemoryBundle(
      projectMemories: mergedDedicated.take(topKPerLayer).toList(),
      globalMemories: globalChunks,
    );
  }

  Future<List<RetrievedMemory>> _retrieveSingleScope({
    required String query,
    required List<double>? queryEmb,
    required MemoryScope scopeType,
    required String scopeId,
    required int topK,
    required double minScore,
  }) async {
    if (queryEmb != null) {
      final chunks = await DatabaseService.instance.getMemoryChunks(
        scopeType: scopeType,
        scopeId: scopeId,
      );
      final scored = <RetrievedMemory>[];
      for (final chunk in chunks) {
        final emb = chunk.embedding;
        if (emb == null || emb.length != queryEmb.length) continue;
        final sim = _cosineSimilarity(queryEmb, emb);
        if (sim >= minScore) {
          scored.add(RetrievedMemory(chunk: chunk, score: sim));
        }
      }
      if (scored.isNotEmpty) {
        scored.sort((a, b) => b.score.compareTo(a.score));
        return scored.take(topK).toList();
      }
    }

    final ftsHits = await DatabaseService.instance.searchMemoryFts(
      query,
      scopeType: scopeType,
      scopeId: scopeId,
      limit: topK,
    );
    return ftsHits
        .map((chunk) => RetrievedMemory(chunk: chunk, score: 0.5))
        .toList();
  }

  String _resolveScopeId(
    MemoryScope scope, {
    required String docId,
    required String projectId,
  }) {
    switch (scope) {
      case MemoryScope.document:
        return docId;
      case MemoryScope.project:
        return projectId;
      case MemoryScope.global:
        return 'global';
    }
  }

  List<String> _chunkText(
    String text, {
    int chunkSize = 500,
    int overlap = 80,
  }) {
    if (text.length <= chunkSize) return [text];
    final result = <String>[];
    int start = 0;
    while (start < text.length) {
      final end = math.min(start + chunkSize, text.length);
      result.add(text.substring(start, end));
      if (end >= text.length) break;
      start = end - overlap;
    }
    return result;
  }

  double _cosineSimilarity(List<double> a, List<double> b) {
    double dot = 0;
    double normA = 0;
    double normB = 0;
    for (int i = 0; i < a.length; i++) {
      dot += a[i] * b[i];
      normA += a[i] * a[i];
      normB += b[i] * b[i];
    }
    if (normA == 0 || normB == 0) return 0;
    return dot / (math.sqrt(normA) * math.sqrt(normB));
  }
}
