import 'dart:convert';
import 'ai_mode.dart';

class ProjectSpace {
  final String id;
  final String name;
  final String description;
  final int createdAt;

  const ProjectSpace({
    required this.id,
    required this.name,
    this.description = '',
    required this.createdAt,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'description': description,
        'created_at': createdAt,
      };

  factory ProjectSpace.fromMap(Map<String, dynamic> map) {
    return ProjectSpace(
      id: map['id'] as String,
      name: map['name'] as String,
      description: map['description'] as String? ?? '',
      createdAt: map['created_at'] as int,
    );
  }
}

class PdfDocumentRecord {
  final String id;
  final String projectId;
  final String title;
  final String filePath;
  final String? contentHash;
  final String? relativePath;
  final int lastPage;
  final int totalPages;
  final int indexedPages;
  final int updatedAt;

  const PdfDocumentRecord({
    required this.id,
    this.projectId = 'default_project',
    required this.title,
    required this.filePath,
    this.contentHash,
    this.relativePath,
    this.lastPage = 1,
    this.totalPages = 0,
    this.indexedPages = 0,
    required this.updatedAt,
  });

  PdfDocumentRecord copyWith({
    String? projectId,
    String? title,
    String? filePath,
    String? contentHash,
    String? relativePath,
    int? lastPage,
    int? totalPages,
    int? indexedPages,
    int? updatedAt,
  }) {
    return PdfDocumentRecord(
      id: id,
      projectId: projectId ?? this.projectId,
      title: title ?? this.title,
      filePath: filePath ?? this.filePath,
      contentHash: contentHash ?? this.contentHash,
      relativePath: relativePath ?? this.relativePath,
      lastPage: lastPage ?? this.lastPage,
      totalPages: totalPages ?? this.totalPages,
      indexedPages: indexedPages ?? this.indexedPages,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'project_id': projectId,
        'title': title,
        'file_path': filePath,
        'content_hash': contentHash,
        'relative_path': relativePath,
        'last_page': lastPage,
        'total_pages': totalPages,
        'indexed_pages': indexedPages,
        'updated_at': updatedAt,
      };

  factory PdfDocumentRecord.fromMap(Map<String, dynamic> map) {
    return PdfDocumentRecord(
      id: map['id'] as String,
      projectId: map['project_id'] as String? ?? 'default_project',
      title: map['title'] as String,
      filePath: map['file_path'] as String,
      contentHash: map['content_hash'] as String?,
      relativePath: map['relative_path'] as String?,
      lastPage: map['last_page'] as int? ?? 1,
      totalPages: map['total_pages'] as int? ?? 0,
      indexedPages: map['indexed_pages'] as int? ?? 0,
      updatedAt: map['updated_at'] as int,
    );
  }
}

class DocumentPageText {
  final String docId;
  final int pageNumber;
  final String text;
  final int updatedAt;

  const DocumentPageText({
    required this.docId,
    required this.pageNumber,
    required this.text,
    required this.updatedAt,
  });

  factory DocumentPageText.fromMap(Map<String, dynamic> map) {
    return DocumentPageText(
      docId: map['doc_id'] as String,
      pageNumber: map['page_number'] as int,
      text: map['content'] as String,
      updatedAt: map['updated_at'] as int,
    );
  }
}

class MemoryChunk {
  final String id;
  final MemoryScope scopeType; // document | project | global
  final String scopeId;        // docId | projectId | 'global'
  final String docId;
  final String docTitle;
  final int pageNumber;
  final String sourceType;     // 'pdf_page' | 'chat_qa' | 'note_summary'
  final String content;
  final List<double>? embedding;
  final int createdAt;

  const MemoryChunk({
    required this.id,
    this.scopeType = MemoryScope.document,
    required this.scopeId,
    required this.docId,
    required this.docTitle,
    required this.pageNumber,
    required this.sourceType,
    required this.content,
    this.embedding,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'scope_type': scopeType.value,
        'scope_id': scopeId,
        'doc_id': docId,
        'doc_title': docTitle,
        'page_number': pageNumber,
        'source_type': sourceType,
        'content': content,
        'embedding_json': embedding != null ? jsonEncode(embedding) : null,
        'created_at': createdAt,
      };

  factory MemoryChunk.fromMap(Map<String, dynamic> map) {
    final embRaw = map['embedding_json'] as String?;
    List<double>? emb;
    if (embRaw != null && embRaw.isNotEmpty) {
      emb = (jsonDecode(embRaw) as List<dynamic>)
          .map((e) => (e as num).toDouble())
          .toList();
    }
    return MemoryChunk(
      id: map['id'] as String,
      scopeType: MemoryScope.fromValue(map['scope_type'] as String?),
      scopeId: map['scope_id'] as String? ?? (map['doc_id'] as String? ?? ''),
      docId: map['doc_id'] as String,
      docTitle: map['doc_title'] as String? ?? '',
      pageNumber: map['page_number'] as int? ?? 1,
      sourceType: map['source_type'] as String? ?? 'pdf_page',
      content: map['content'] as String,
      embedding: emb,
      createdAt: map['created_at'] as int,
    );
  }
}

class RetrievedMemory {
  final MemoryChunk chunk;
  final double score;

  const RetrievedMemory({
    required this.chunk,
    required this.score,
  });
}

class ChatMessage {
  final String id;
  final String docId;
  final int pageNumber;
  final String role; // 'user' | 'model'
  final String mode;
  final String text;
  final int memoryHitCount;
  final int crossPageHitCount;
  final int createdAt;

  const ChatMessage({
    required this.id,
    required this.docId,
    required this.pageNumber,
    required this.role,
    this.mode = 'study',
    required this.text,
    this.memoryHitCount = 0,
    this.crossPageHitCount = 0,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'doc_id': docId,
        'page_number': pageNumber,
        'role': role,
        'mode': mode,
        'text': text,
        'memory_hit_count': memoryHitCount,
        'cross_page_hit_count': crossPageHitCount,
        'created_at': createdAt,
      };

  factory ChatMessage.fromMap(Map<String, dynamic> map) {
    return ChatMessage(
      id: map['id'] as String,
      docId: map['doc_id'] as String,
      pageNumber: map['page_number'] as int? ?? 1,
      role: map['role'] as String,
      mode: map['mode'] as String? ?? 'study',
      text: map['text'] as String,
      memoryHitCount: map['memory_hit_count'] as int? ?? 0,
      crossPageHitCount: map['cross_page_hit_count'] as int? ?? 0,
      createdAt: map['created_at'] as int,
    );
  }
}
