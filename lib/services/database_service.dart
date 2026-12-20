import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../models/ai_mode.dart';
import '../models/layer.dart';
import '../models/memory_item.dart';
import '../models/stroke.dart';
import 'search_tokenizer.dart';

class DatabaseService {
  DatabaseService._();
  static final DatabaseService instance = DatabaseService._();

  static const int currentSchemaVersion = 3;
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

  Future<void> init({
    String? customPath,
    DatabaseFactory? factoryOverride,
  }) async {
    if (_db != null) return;
    final String dbPath;
    if (customPath != null) {
      dbPath = customPath;
    } else {
      final dir = await getApplicationSupportDirectory();
      dbPath = p.join(dir.path, 'inkmind_v2.db');
    }

    final factory = factoryOverride ?? databaseFactoryFfi;
    _db = await factory.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: currentSchemaVersion,
        onCreate: _onCreate,
        onUpgrade: _onUpgrade,
      ),
    );
  }

  Future<void> _onCreate(Database db, int version) async {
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
        content_hash TEXT,
        relative_path TEXT,
        last_page INTEGER NOT NULL DEFAULT 1,
        total_pages INTEGER NOT NULL DEFAULT 0,
        indexed_pages INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE UNIQUE INDEX idx_documents_content_hash
      ON documents(content_hash)
      WHERE content_hash IS NOT NULL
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
      CREATE INDEX idx_memory_chunks_scope
      ON memory_chunks(scope_type, scope_id, created_at DESC)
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

    await db.execute('''
      CREATE INDEX idx_chat_messages_doc_created
      ON chat_messages(doc_id, created_at ASC)
    ''');
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 3) {
      await _migrateV2ToV3(db);
    }
  }

  /// v2 -> v3:
  /// 1. Adds `content_hash` and `relative_path` to `documents` for sandbox-safe
  ///    document identity across iPadOS container UUID changes.
  /// 2. Adds query indexes on `memory_chunks` and `chat_messages`.
  /// 3. Rebuilds FTS5 tables with CJK-aware bigram tokenization.
  Future<void> _migrateV2ToV3(Database db) async {
    final columns = await db.rawQuery('PRAGMA table_info(documents)');
    final colNames = columns.map((r) => r['name'] as String).toSet();

    if (!colNames.contains('content_hash')) {
      await db.execute('ALTER TABLE documents ADD COLUMN content_hash TEXT');
    }
    if (!colNames.contains('relative_path')) {
      await db.execute('ALTER TABLE documents ADD COLUMN relative_path TEXT');
    }

    await db.execute('''
      CREATE UNIQUE INDEX IF NOT EXISTS idx_documents_content_hash
      ON documents(content_hash)
      WHERE content_hash IS NOT NULL
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_memory_chunks_scope
      ON memory_chunks(scope_type, scope_id, created_at DESC)
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_chat_messages_doc_created
      ON chat_messages(doc_id, created_at ASC)
    ''');

    // Rebuild document_pages_fts with SearchTokenizer.
    await db.execute('DELETE FROM document_pages_fts');
    final pages = await db.query('document_pages');
    for (final row in pages) {
      final raw = row['content'] as String? ?? '';
      final indexed = SearchTokenizer.toIndexText(raw);
      if (indexed.isEmpty) continue;
      await db.insert('document_pages_fts', {
        'doc_id': row['doc_id'],
        'page_number': row['page_number'],
        'content': indexed,
      });
    }

    // Rebuild memory_chunks_fts with SearchTokenizer.
    await db.execute('DELETE FROM memory_chunks_fts');
    final chunks = await db.query('memory_chunks', columns: ['id', 'content']);
    for (final row in chunks) {
      final raw = row['content'] as String? ?? '';
      final indexed = SearchTokenizer.toIndexText(raw);
      if (indexed.isEmpty) continue;
      await db.insert('memory_chunks_fts', {
        'chunk_id': row['id'],
        'content': indexed,
      });
    }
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

  Future<PdfDocumentRecord?> findDocumentByContentHash(
    String contentHash,
  ) async {
    final rows = await db.query(
      'documents',
      where: 'content_hash = ?',
      whereArgs: [contentHash],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return PdfDocumentRecord.fromMap(rows.first);
  }

  Future<PdfDocumentRecord?> findDocumentById(String docId) async {
    final rows = await db.query(
      'documents',
      where: 'id = ?',
      whereArgs: [docId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return PdfDocumentRecord.fromMap(rows.first);
  }

  /// Primary import path: identifies documents by SHA-256 [contentHash],
  /// seamlessly migrating any legacy v2 record matched by [legacySourcePath].
  Future<PdfDocumentRecord> upsertDocumentByHash({
    required String id,
    required String contentHash,
    required String title,
    required String filePath,
    required String relativePath,
    String? legacySourcePath,
    String projectId = defaultProjectId,
    int lastPage = 1,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;

    // 1) Exact match by SHA-256 content hash.
    final byHash = await findDocumentByContentHash(contentHash);
    if (byHash != null) {
      await db.update(
        'documents',
        {
          'file_path': filePath,
          'relative_path': relativePath,
          'updated_at': now,
        },
        where: 'id = ?',
        whereArgs: [byHash.id],
      );
      return byHash.copyWith(
        filePath: filePath,
        relativePath: relativePath,
        updatedAt: now,
      );
    }

    // 2) Legacy v2 record matched by original source path or canonical path.
    final legacyPaths = <String>{
      filePath,
      if (legacySourcePath != null && legacySourcePath.isNotEmpty)
        legacySourcePath,
    };
    for (final candidate in legacyPaths) {
      final rows = await db.query(
        'documents',
        where: 'file_path = ?',
        whereArgs: [candidate],
        limit: 1,
      );
      if (rows.isNotEmpty) {
        final existing = PdfDocumentRecord.fromMap(rows.first);
        await db.update(
          'documents',
          {
            'file_path': filePath,
            'content_hash': contentHash,
            'relative_path': relativePath,
            'updated_at': now,
          },
          where: 'id = ?',
          whereArgs: [existing.id],
        );
        return existing.copyWith(
          filePath: filePath,
          contentHash: contentHash,
          relativePath: relativePath,
          updatedAt: now,
        );
      }
    }

    // 3) Brand-new document.
    final record = PdfDocumentRecord(
      id: id,
      projectId: projectId,
      title: title,
      filePath: filePath,
      contentHash: contentHash,
      relativePath: relativePath,
      lastPage: lastPage,
      updatedAt: now,
    );
    await db.insert('documents', record.toMap());
    return record;
  }

  /// Legacy path-based upsert retained for backward compatibility with direct
  /// unit tests and callers that do not pass a content hash.
  Future<PdfDocumentRecord> upsertDocument({
    required String id,
    required String title,
    required String filePath,
    String? contentHash,
    String? relativePath,
    String projectId = defaultProjectId,
    int lastPage = 1,
  }) async {
    if (contentHash != null &&
        contentHash.isNotEmpty &&
        relativePath != null &&
        relativePath.isNotEmpty) {
      return upsertDocumentByHash(
        id: id,
        contentHash: contentHash,
        title: title,
        filePath: filePath,
        relativePath: relativePath,
        projectId: projectId,
        lastPage: lastPage,
      );
    }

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
      return record.copyWith(updatedAt: now);
    }
    final record = PdfDocumentRecord(
      id: id,
      projectId: projectId,
      title: title,
      filePath: filePath,
      contentHash: contentHash,
      relativePath: relativePath,
      lastPage: lastPage,
      updatedAt: now,
    );
    await db.insert('documents', record.toMap());
    return record;
  }

  /// Reassigns a document to [projectId] and migrates that document's
  /// project-scoped memories along with it so project isolation stays intact.
  Future<void> updateDocumentProject(String docId, String projectId) async {
    await db.transaction((txn) async {
      await txn.update(
        'documents',
        {
          'project_id': projectId,
          'updated_at': DateTime.now().millisecondsSinceEpoch,
        },
        where: 'id = ?',
        whereArgs: [docId],
      );
      await txn.update(
        'memory_chunks',
        {'scope_id': projectId},
        where: 'doc_id = ? AND scope_type = ?',
        whereArgs: [docId, MemoryScope.project.value],
      );
    });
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

  Future<List<PdfDocumentRecord>> getRecentDocuments({
    String? projectId,
    int limit = 30,
  }) async {
    final rows = await db.query(
      'documents',
      where: projectId != null ? 'project_id = ?' : null,
      whereArgs: projectId != null ? [projectId] : null,
      orderBy: 'updated_at DESC',
      limit: limit,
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

  /// Atomically replaces the vector handwriting layer while preserving any
  /// rasterBlock or aiOverlay layers on the same page.
  Future<void> savePageStrokes(
    String docId,
    int pageNumber,
    List<InkStroke> strokes,
  ) async {
    await db.transaction((txn) async {
      final rows = await txn.query(
        'page_layers',
        where: 'doc_id = ? AND page_number = ?',
        whereArgs: [docId, pageNumber],
        limit: 1,
      );
      final existing = rows.isEmpty
          ? const <PageLayer>[]
          : PageLayer.decodeList(rows.first['layers_json'] as String? ?? '');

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

      await txn.insert(
        'page_layers',
        {
          'doc_id': docId,
          'page_number': pageNumber,
          'layers_json': PageLayer.encodeList(updatedLayers),
          'updated_at': DateTime.now().millisecondsSinceEpoch,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
  }

  // --- Full-Document Cross-Page Text Index ---

  Future<void> upsertDocumentPageText({
    required String docId,
    required int pageNumber,
    required String content,
  }) async {
    final cleaned = content.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleaned.isEmpty) return;
    final indexed = SearchTokenizer.toIndexText(cleaned);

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
      if (indexed.isNotEmpty) {
        await txn.insert('document_pages_fts', {
          'doc_id': docId,
          'page_number': pageNumber,
          'content': indexed,
        });
      }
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
    return (res.firstOrNull?['cnt'] as num?)?.toInt() ?? 0;
  }

  Future<List<DocumentPageText>> searchDocumentPages(
    String docId,
    String query, {
    int? excludePage,
    int limit = 4,
  }) async {
    final matchExpr = SearchTokenizer.toMatchQuery(query);
    if (matchExpr != null) {
      try {
        final rows = await db.rawQuery('''
          SELECT p.*
          FROM document_pages_fts f
          JOIN document_pages p
            ON p.doc_id = f.doc_id AND p.page_number = f.page_number
          WHERE f.doc_id = ? AND document_pages_fts MATCH ?
            ${excludePage != null ? 'AND p.page_number != ?' : ''}
          ORDER BY bm25(document_pages_fts) ASC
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
        // Fall through to LIKE fallback.
      }
    }

    final likeTokens = _extractLikeTokens(query);
    if (likeTokens.isEmpty) return [];

    final likeConditions =
        List.filled(likeTokens.length, 'content LIKE ?').join(' OR ');
    final args = <Object?>[
      docId,
      if (excludePage != null) excludePage,
      ...likeTokens.map((t) => '%$t%'),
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
    final indexed = SearchTokenizer.toIndexText(chunk.content);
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
      if (indexed.isNotEmpty) {
        await txn.insert('memory_chunks_fts', {
          'chunk_id': chunk.id,
          'content': indexed,
        });
      }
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

    final matchExpr = SearchTokenizer.toMatchQuery(query);
    if (matchExpr != null) {
      try {
        final rows = await db.rawQuery('''
          SELECT m.*
          FROM memory_chunks_fts f
          JOIN memory_chunks m ON m.id = f.chunk_id
          WHERE memory_chunks_fts MATCH ? $extraSql
          ORDER BY bm25(memory_chunks_fts) ASC
          LIMIT ?
        ''', [matchExpr, ...extraArgs, limit]);
        if (rows.isNotEmpty) {
          return rows.map(MemoryChunk.fromMap).toList();
        }
      } catch (_) {
        // Fall through to LIKE fallback.
      }
    }

    final likeTokens = _extractLikeTokens(query);
    if (likeTokens.isEmpty) return [];

    final likeWhere =
        List.filled(likeTokens.length, 'content LIKE ?').join(' OR ');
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
      ...likeTokens.map((t) => '%$t%'),
      limit,
    ]);
    return rows.map(MemoryChunk.fromMap).toList();
  }

  Future<int> countMemoryChunks({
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
    final whereSql =
        whereParts.isEmpty ? '' : 'WHERE ${whereParts.join(' AND ')}';
    final result = await db.rawQuery(
      'SELECT COUNT(*) as cnt FROM memory_chunks $whereSql',
      args,
    );
    return (result.firstOrNull?['cnt'] as num?)?.toInt() ?? 0;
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

  List<String> _extractLikeTokens(String query) {
    final unique = <String>{};
    for (final t in SearchTokenizer.tokenize(query)) {
      unique.add(t);
      if (unique.length >= 8) break;
    }
    if (unique.isEmpty && query.trim().isNotEmpty) {
      unique.add(query.trim());
    }
    return unique.toList();
  }
}
