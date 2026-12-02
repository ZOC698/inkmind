import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import '../models/ai_mode.dart';
import '../models/layer.dart';
import '../models/memory_item.dart';
import '../models/stroke.dart';

class DatabaseService {
  DatabaseService._();
  static final DatabaseService instance = DatabaseService._();

  static const defaultProjectId = 'default_project';
  static const defaultVectorLayerId = 'default_vector';

  Database? _db;

  Database get db {
    final database = _db;
    if (database == null) {
      throw StateError('DatabaseService has not been initialized.');
    }
    return database;
  }

  Future<void> init({String? customPath}) async {
    if (_db != null) return;
    final String dbPath;
    if (customPath != null) {
      dbPath = customPath;
    } else {
      final dir = await getApplicationSupportDirectory();
      dbPath = p.join(dir.path, 'inkmind_v2.db');
    }

    _db = await openDatabase(
      dbPath,
      version: 2,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE projects (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            description TEXT NOT NULL DEFAULT '',
            created_at INTEGER NOT NULL
          )
        ''');

        await db.insert('projects', {
          'id': defaultProjectId,
          'name': '默认项目',
          'description': '通用学习与研究空间',
          'created_at': DateTime.now().millisecondsSinceEpoch,
        });

        await db.execute('''
          CREATE TABLE documents (
            id TEXT PRIMARY KEY,
            project_id TEXT NOT NULL DEFAULT '$defaultProjectId',
            title TEXT NOT NULL,
            file_path TEXT NOT NULL UNIQUE,
            last_page INTEGER NOT NULL DEFAULT 1,
            total_pages INTEGER NOT NULL DEFAULT 0,
            indexed_pages INTEGER NOT NULL DEFAULT 0,
            updated_at INTEGER NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE page_layers (
            doc_id TEXT NOT NULL,
            page_number INTEGER NOT NULL,
            layers_json TEXT NOT NULL,
            updated_at INTEGER NOT NULL,
            PRIMARY KEY (doc_id, page_number)
          )
        ''');

        await db.execute('''
          CREATE TABLE document_pages (
            doc_id TEXT NOT NULL,
            page_number INTEGER NOT NULL,
            content TEXT NOT NULL,
            updated_at INTEGER NOT NULL,
            PRIMARY KEY (doc_id, page_number)
          )
        ''');

        await db.execute('''
          CREATE VIRTUAL TABLE document_pages_fts USING fts5(
            doc_id UNINDEXED,
            page_number UNINDEXED,
            content,
            tokenize='unicode61'
          )
        ''');

        await db.execute('''
          CREATE TABLE memory_chunks (
            id TEXT PRIMARY KEY,
            scope_type TEXT NOT NULL DEFAULT 'document',
            scope_id TEXT NOT NULL,
            doc_id TEXT NOT NULL,
            doc_title TEXT NOT NULL,
            page_number INTEGER NOT NULL,
            source_type TEXT NOT NULL,
            content TEXT NOT NULL,
            embedding_json TEXT,
            created_at INTEGER NOT NULL
          )
        ''');

        await db.execute('''
          CREATE VIRTUAL TABLE memory_chunks_fts USING fts5(
            chunk_id UNINDEXED,
            content,
            tokenize='unicode61'
          )
        ''');

        await db.execute('''
          CREATE TABLE chat_messages (
            id TEXT PRIMARY KEY,
            doc_id TEXT NOT NULL,
            page_number INTEGER NOT NULL,
            role TEXT NOT NULL,
            mode TEXT NOT NULL DEFAULT 'study',
            text TEXT NOT NULL,
            memory_hit_count INTEGER NOT NULL DEFAULT 0,
            cross_page_hit_count INTEGER NOT NULL DEFAULT 0,
            created_at INTEGER NOT NULL
          )
        ''');
      },
    );
  }

  Future<void> closeForTest() async {
    await _db?.close();
    _db = null;
  }

  // --- Projects ---

  Future<List<ProjectSpace>> getProjects() async {
    final rows = await db.query('projects', orderBy: 'created_at ASC');
    return rows.map(ProjectSpace.fromMap).toList();
  }

  Future<ProjectSpace> createProject({
    required String id,
    required String name,
    String description = '',
  }) async {
    final project = ProjectSpace(
      id: id,
      name: name.trim(),
      description: description.trim(),
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
    await db.insert(
      'projects',
      project.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return project;
  }

  // --- Documents ---

  Future<PdfDocumentRecord> upsertDocument({
    required String id,
    required String title,
    required String filePath,
    String projectId = defaultProjectId,
    int lastPage = 1,
  }) async {
    final existing = await db.query(
      'documents',
      where: 'file_path = ?',
      whereArgs: [filePath],
      limit: 1,
    );
    final now = DateTime.now().millisecondsSinceEpoch;
    if (existing.isNotEmpty) {
      final record = PdfDocumentRecord.fromMap(existing.first);
      await db.update(
        'documents',
        {'updated_at': now},
        where: 'id = ?',
        whereArgs: [record.id],
      );
      return record;
    }
    final record = PdfDocumentRecord(
      id: id,
      projectId: projectId,
      title: title,
      filePath: filePath,
      lastPage: lastPage,
      updatedAt: now,
    );
    await db.insert('documents', record.toMap());
    return record;
  }

  Future<void> updateDocumentProject(String docId, String projectId) async {
    await db.update(
      'documents',
      {
        'project_id': projectId,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [docId],
    );
  }

  Future<void> updateLastPage(String docId, int page) async {
    await db.update(
      'documents',
      {
        'last_page': page,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [docId],
    );
  }

  Future<void> updateDocumentIndexProgress(
    String docId, {
    required int totalPages,
    required int indexedPages,
  }) async {
    await db.update(
      'documents',
      {
        'total_pages': totalPages,
        'indexed_pages': indexedPages,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [docId],
    );
  }

  Future<List<PdfDocumentRecord>> getRecentDocuments({String? projectId}) async {
    final rows = await db.query(
      'documents',
      where: projectId != null ? 'project_id = ?' : null,
      whereArgs: projectId != null ? [projectId] : null,
      orderBy: 'updated_at DESC',
      limit: 30,
    );
    return rows.map(PdfDocumentRecord.fromMap).toList();
  }

  // --- Unified Page Layers (Handwriting + Future Painting/AI Overlays) ---

  Future<List<PageLayer>> loadPageLayers(String docId, int pageNumber) async {
    final rows = await db.query(
      'page_layers',
      where: 'doc_id = ? AND page_number = ?',
      whereArgs: [docId, pageNumber],
      limit: 1,
    );
    if (rows.isEmpty) return [];
    final raw = rows.first['layers_json'] as String? ?? '';
    return PageLayer.decodeList(raw);
  }

  Future<void> savePageLayers(
    String docId,
    int pageNumber,
    List<PageLayer> layers,
  ) async {
    await db.insert(
      'page_layers',
      {
        'doc_id': docId,
        'page_number': pageNumber,
        'layers_json': PageLayer.encodeList(layers),
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Convenience helper for the primary vector handwriting layer while preserving
  /// any raster painting or AI overlay layers on the same page.
  Future<List<InkStroke>> loadPageStrokes(String docId, int pageNumber) async {
    final layers = await loadPageLayers(docId, pageNumber);
    for (final layer in layers) {
      if (layer.id == defaultVectorLayerId ||
          layer.type == PageLayerType.vector) {
        return layer.strokes;
      }
    }
    return [];
  }

  Future<void> savePageStrokes(
    String docId,
    int pageNumber,
    List<InkStroke> strokes,
  ) async {
    final existing = await loadPageLayers(docId, pageNumber);
    final updatedLayers = <PageLayer>[];
    bool replaced = false;

    for (final layer in existing) {
      if (!replaced &&
          (layer.id == defaultVectorLayerId ||
              layer.type == PageLayerType.vector)) {
        updatedLayers.add(layer.copyWith(strokes: strokes));
        replaced = true;
      } else {
        updatedLayers.add(layer);
      }
    }

    if (!replaced) {
      updatedLayers.insert(
        0,
        PageLayer(
          id: defaultVectorLayerId,
          name: '手写层',
          type: PageLayerType.vector,
          zIndex: 0,
          strokes: strokes,
        ),
      );
    }

    await savePageLayers(docId, pageNumber, updatedLayers);
  }

  // --- Full-Document Cross-Page Text Index ---

  Future<void> upsertDocumentPageText({
    required String docId,
    required int pageNumber,
    required String content,
  }) async {
    final cleaned = content.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleaned.isEmpty) return;

    await db.transaction((txn) async {
      await txn.insert(
        'document_pages',
        {
          'doc_id': docId,
          'page_number': pageNumber,
          'content': cleaned,
          'updated_at': DateTime.now().millisecondsSinceEpoch,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await txn.delete(
        'document_pages_fts',
        where: 'doc_id = ? AND page_number = ?',
        whereArgs: [docId, pageNumber],
      );
      await txn.insert('document_pages_fts', {
        'doc_id': docId,
        'page_number': pageNumber,
        'content': cleaned,
      });
    });
  }

  Future<DocumentPageText?> getDocumentPageText(
    String docId,
    int pageNumber,
  ) async {
    final rows = await db.query(
      'document_pages',
      where: 'doc_id = ? AND page_number = ?',
      whereArgs: [docId, pageNumber],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return DocumentPageText.fromMap(rows.first);
  }

  Future<int> countIndexedDocumentPages(String docId) async {
    final res = await db.rawQuery(
      'SELECT COUNT(*) as cnt FROM document_pages WHERE doc_id = ?',
      [docId],
    );
    return Sqflite.firstIntValue(res) ?? 0;
  }

  Future<List<DocumentPageText>> searchDocumentPages(
    String docId,
    String query, {
    int? excludePage,
    int limit = 4,
  }) async {
    final tokens = _extractSearchTokens(query);
    if (tokens.isEmpty) return [];
    final matchExpr = tokens.join(' OR ');

    try {
      final rows = await db.rawQuery('''
        SELECT p.*
        FROM document_pages_fts f
        JOIN document_pages p
          ON p.doc_id = f.doc_id AND p.page_number = f.page_number
        WHERE f.doc_id = ? AND document_pages_fts MATCH ?
          ${excludePage != null ? 'AND p.page_number != ?' : ''}
        LIMIT ?
      ''', [
        docId,
        matchExpr,
        if (excludePage != null) excludePage,
        limit,
      ]);
      if (rows.isNotEmpty) {
        return rows.map(DocumentPageText.fromMap).toList();
      }
    } catch (_) {
      // Fall through to LIKE fallback for CJK phrases
    }

    // CJK-friendly LIKE fallback across top tokens
    final likeConditions =
        List.filled(tokens.length, 'content LIKE ?').join(' OR ');
    final args = <Object?>[
      docId,
      if (excludePage != null) excludePage,
      ...tokens.map((t) => '%$t%'),
      limit,
    ];
    final rows = await db.rawQuery('''
      SELECT *
      FROM document_pages
      WHERE doc_id = ?
        ${excludePage != null ? 'AND page_number != ?' : ''}
        AND ($likeConditions)
      ORDER BY page_number ASC
      LIMIT ?
    ''', args);
    return rows.map(DocumentPageText.fromMap).toList();
  }

  // --- Dual-Layer Long-Term Memory Chunks ---

  Future<void> insertMemoryChunk(MemoryChunk chunk) async {
    await db.transaction((txn) async {
      await txn.insert(
        'memory_chunks',
        chunk.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await txn.delete(
        'memory_chunks_fts',
        where: 'chunk_id = ?',
        whereArgs: [chunk.id],
      );
      await txn.insert('memory_chunks_fts', {
        'chunk_id': chunk.id,
        'content': chunk.content,
      });
    });
  }

  Future<List<MemoryChunk>> getMemoryChunks({
    MemoryScope? scopeType,
    String? scopeId,
  }) async {
    final whereParts = <String>[];
    final args = <Object?>[];
    if (scopeType != null) {
      whereParts.add('scope_type = ?');
      args.add(scopeType.value);
    }
    if (scopeId != null) {
      whereParts.add('scope_id = ?');
      args.add(scopeId);
    }
    final rows = await db.query(
      'memory_chunks',
      where: whereParts.isEmpty ? null : whereParts.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
      orderBy: 'created_at DESC',
    );
    return rows.map(MemoryChunk.fromMap).toList();
  }

  Future<List<MemoryChunk>> searchMemoryFts(
    String query, {
    MemoryScope? scopeType,
    String? scopeId,
    int limit = 6,
  }) async {
    final tokens = _extractSearchTokens(query);
    if (tokens.isEmpty) return [];
    final matchExpr = tokens.join(' OR ');

    final extraWhere = <String>[];
    final extraArgs = <Object?>[];
    if (scopeType != null) {
      extraWhere.add('m.scope_type = ?');
      extraArgs.add(scopeType.value);
    }
    if (scopeId != null) {
      extraWhere.add('m.scope_id = ?');
      extraArgs.add(scopeId);
    }
    final extraSql =
        extraWhere.isEmpty ? '' : 'AND ${extraWhere.join(' AND ')}';

    try {
      final rows = await db.rawQuery('''
        SELECT m.*
        FROM memory_chunks_fts f
        JOIN memory_chunks m ON m.id = f.chunk_id
        WHERE memory_chunks_fts MATCH ? $extraSql
        LIMIT ?
      ''', [matchExpr, ...extraArgs, limit]);
      if (rows.isNotEmpty) {
        return rows.map(MemoryChunk.fromMap).toList();
      }
    } catch (_) {
      // Fall through to LIKE fallback
    }

    final likeWhere = List.filled(tokens.length, 'content LIKE ?').join(' OR ');
    final plainExtraWhere = <String>[];
    if (scopeType != null) plainExtraWhere.add('scope_type = ?');
    if (scopeId != null) plainExtraWhere.add('scope_id = ?');
    final prefix = plainExtraWhere.isEmpty
        ? ''
        : '${plainExtraWhere.join(' AND ')} AND ';

    final rows = await db.rawQuery('''
      SELECT *
      FROM memory_chunks
      WHERE $prefix ($likeWhere)
      ORDER BY created_at DESC
      LIMIT ?
    ''', [
      ...extraArgs,
      ...tokens.map((t) => '%$t%'),
      limit,
    ]);
    return rows.map(MemoryChunk.fromMap).toList();
  }

  Future<int> countMemoryChunks({MemoryScope? scopeType, String? scopeId}) async {
    final whereParts = <String>[];
    final args = <Object?>[];
    if (scopeType != null) {
      whereParts.add('scope_type = ?');
      args.add(scopeType.value);
    }
    if (scopeId != null) {
      whereParts.add('scope_id = ?');
      args.add(scopeId);
    }
    final whereSql =
        whereParts.isEmpty ? '' : 'WHERE ${whereParts.join(' AND ')}';
    final result = await db.rawQuery(
      'SELECT COUNT(*) as cnt FROM memory_chunks $whereSql',
      args,
    );
    return Sqflite.firstIntValue(result) ?? 0;
  }

  // --- Chat Messages ---

  Future<void> insertChatMessage(ChatMessage msg) async {
    await db.insert('chat_messages', msg.toMap());
  }

  Future<List<ChatMessage>> loadChatMessages(String docId) async {
    final rows = await db.query(
      'chat_messages',
      where: 'doc_id = ?',
      whereArgs: [docId],
      orderBy: 'created_at ASC',
    );
    return rows.map(ChatMessage.fromMap).toList();
  }

  List<String> _extractSearchTokens(String query) {
    final cleaned = query.replaceAll(RegExp(r'["*():^~?!，。？！、；：]'), ' ').trim();
    if (cleaned.isEmpty) return [];
    final rawParts =
        cleaned.split(RegExp(r'\s+')).where((w) => w.length >= 2).toList();
    if (rawParts.isNotEmpty) {
      return rawParts.take(6).toList();
    }
    return [cleaned];
  }
}
