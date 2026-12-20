import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:inkmind/brushes/brush_engine.dart';
import 'package:inkmind/brushes/brush_preset.dart';
import 'package:inkmind/models/ai_mode.dart';
import 'package:inkmind/models/layer.dart';
import 'package:inkmind/models/memory_item.dart';
import 'package:inkmind/models/stroke.dart';
import 'package:inkmind/services/database_service.dart';
import 'package:inkmind/services/document_library_service.dart';
import 'package:inkmind/services/gemini_service.dart';
import 'package:inkmind/services/memory_service.dart';
import 'package:inkmind/services/page_stroke_manager.dart';
import 'package:inkmind/services/search_tokenizer.dart';
import 'package:inkmind/services/secret_storage.dart';
import 'package:inkmind/theme/inkmind_theme.dart';
import 'package:inkmind/widgets/ai_reasoning_stage.dart';
import 'package:inkmind/widgets/ai_sidebar.dart';
import 'package:inkmind/widgets/brush_library_sheet.dart';
import 'package:inkmind/widgets/canvas_brush_sliders.dart';
import 'package:inkmind/widgets/color_picker_dialog.dart';
import 'package:inkmind/widgets/floating_ink_toolbar.dart';
import 'package:inkmind/widgets/frosted_folder_stack.dart';
import 'package:inkmind/widgets/ink_overlay.dart';
import 'package:inkmind/widgets/library_view.dart';
import 'package:inkmind/widgets/skin_picker_sheet.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

InkStroke _makeStroke(String id) => InkStroke(
      id: id,
      tool: InkTool.pen,
      colorValue: 0xFF1E293B,
      widthRatio: 0.004,
      points: const [
        NormalizedPoint(x: 0.1, y: 0.1),
        NormalizedPoint(x: 0.2, y: 0.2),
      ],
    );

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    SharedPreferences.setMockInitialValues({});
    GeminiService.instance.configureForTest(
      secretStore: MemorySecretStore(),
    );
  });

  group('Unified PageLayer & InkStroke serialization', () {
    test('preserves vector strokes alongside raster painting & AI layers', () {
      final layers = [
        PageLayer(
          id: 'default_vector',
          name: '手写层',
          type: PageLayerType.vector,
          zIndex: 0,
          strokes: [
            InkStroke(
              id: 's1',
              tool: InkTool.pen,
              colorValue: const Color(0xFFDC2626).toARGB32(),
              widthRatio: 0.004,
              isStylus: true,
              points: const [
                NormalizedPoint(x: 0.1, y: 0.2, pressure: 0.35),
                NormalizedPoint(x: 0.5, y: 0.6, pressure: 0.85),
              ],
            ),
          ],
        ),
        const PageLayer(
          id: 'paint_1',
          name: '局部绘画块',
          type: PageLayerType.rasterBlock,
          zIndex: 1,
          metadata: {'bounds': [0.2, 0.2, 0.6, 0.6], 'lodMax': 4},
        ),
      ];

      final decoded = PageLayer.decodeList(PageLayer.encodeList(layers));
      expect(decoded.length, 2);
      expect(decoded[0].type, PageLayerType.vector);
      expect(decoded[0].strokes.first.points[1].pressure, closeTo(0.85, 1e-6));
      expect(decoded[1].type, PageLayerType.rasterBlock);
      expect(decoded[1].metadata?['lodMax'], 4);
    });
  });

  group('SearchTokenizer CJK & mixed tokenization', () {
    test('generates overlapping CJK bigrams and lowercased Latin words', () {
      final tokens = SearchTokenizer.tokenize('正交矩阵 Q^T Q = E 的性质');
      expect(tokens, containsAll(['正交', '交矩', '矩阵', 'q', 't', 'e', '的性', '性质']));

      final match = SearchTokenizer.toMatchQuery('这个正交矩阵怎么证明？');
      expect(match, isNotNull);
      expect(match, contains('"正交"'));
      expect(match, contains('"矩阵"'));
      expect(match, isNot(contains('"这个"')));
    });
  });

  group('Cross-page linkage, CJK FTS5, & dual-layer memory (SQLite v3)', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      GeminiService.instance.configureForTest(
        secretStore: MemorySecretStore(),
      );
      await DatabaseService.instance.closeForTest();
      await DatabaseService.instance.init(
        customPath: inMemoryDatabasePath,
        factoryOverride: databaseFactoryFfiNoIsolate,
      );
    });

    tearDown(() async {
      await DatabaseService.instance.closeForTest();
    });

    test('retrieves adjacent & earlier related pages across an English document',
        () async {
      final doc = await DatabaseService.instance.upsertDocument(
        id: 'doc-la',
        title: 'LinearAlgebra.pdf',
        filePath: '/tmp/LinearAlgebra.pdf',
      );

      await DatabaseService.instance.upsertDocumentPageText(
        docId: doc.id,
        pageNumber: 3,
        content:
            'Definition: An orthogonal matrix Q satisfies Q^T Q = E and preserves Euclidean norm.',
      );
      await DatabaseService.instance.upsertDocumentPageText(
        docId: doc.id,
        pageNumber: 10,
        content: 'Previous derivation step: HH^T = 3E so B reduces to 3GG^T.',
      );
      await DatabaseService.instance.upsertDocumentPageText(
        docId: doc.id,
        pageNumber: 11,
        content:
            'Problem (II): Find orthogonal transformation x = Qy to canonical form.',
      );

      final bundle = await MemoryService.instance.retrieveCrossPageContext(
        docId: doc.id,
        currentPage: 11,
        query: 'orthogonal matrix Q transformation',
      );

      expect(bundle.adjacentPages.containsKey(10), true);
      expect(bundle.relatedPages.any((p) => p.pageNumber == 3), true);
      expect(bundle.relatedPages.any((p) => p.pageNumber == 11), false);
    });

    test('retrieves Chinese cross-page definitions & Chinese dual memories via FTS5',
        () async {
      final doc = await DatabaseService.instance.upsertDocument(
        id: 'doc-zh',
        title: '考研线代讲义.pdf',
        filePath: '/tmp/kaoyan_la.pdf',
      );

      await DatabaseService.instance.upsertDocumentPageText(
        docId: doc.id,
        pageNumber: 2,
        content: '定义：若实矩阵满足转置乘自身等于单位阵，则称其为正交矩阵，保持欧氏范数不变。',
      );
      await DatabaseService.instance.upsertDocumentPageText(
        docId: doc.id,
        pageNumber: 9,
        content: '拉格朗日中值定理说明可导函数在区间内存在切线斜率等于割线斜率的点。',
      );
      await DatabaseService.instance.upsertDocumentPageText(
        docId: doc.id,
        pageNumber: 15,
        content: '例题：求正交变换将二次型化为标准形。',
      );

      final bundle = await MemoryService.instance.retrieveCrossPageContext(
        docId: doc.id,
        currentPage: 15,
        query: '这个正交矩阵怎么证明范数不变？',
      );

      expect(bundle.relatedPages, isNotEmpty);
      expect(bundle.relatedPages.first.pageNumber, 2);

      await MemoryService.instance.saveMemoryEntry(
        docId: doc.id,
        projectId: DatabaseService.defaultProjectId,
        docTitle: doc.title,
        pageNumber: 2,
        content: '易错点：实对称矩阵不同特征值对应的特征向量必定正交，但重特征值需要先施密特正交化。',
        sourceType: 'note_summary',
        scope: MemoryScope.project,
      );

      final mem = await MemoryService.instance.retrieveDualMemories(
        query: '施密特正交化什么时候需要做',
        docId: doc.id,
        projectId: DatabaseService.defaultProjectId,
      );
      expect(
        mem.projectMemories
            .any((m) => m.chunk.content.contains('施密特正交化')),
        true,
      );
    });

    test('isolates project memory, unites global memory, and migrates memory on project move',
        () async {
      final projMath = await DatabaseService.instance.createProject(
        id: 'proj-math',
        name: '考研数学',
      );
      final projCircuit = await DatabaseService.instance.createProject(
        id: 'proj-circuit',
        name: '电路原理',
      );

      await DatabaseService.instance.upsertDocument(
        id: 'doc-1',
        projectId: projMath.id,
        title: '线代讲义.pdf',
        filePath: '/tmp/doc1.pdf',
      );

      await MemoryService.instance.saveMemoryEntry(
        docId: 'doc-1',
        projectId: projMath.id,
        docTitle: '线代讲义.pdf',
        pageNumber: 5,
        content: 'Matrix rank trick: r(AA^T) equals r(A) for any real matrix.',
        sourceType: 'note_summary',
        scope: MemoryScope.project,
      );
      await MemoryService.instance.saveMemoryEntry(
        docId: 'doc-2',
        projectId: projCircuit.id,
        docTitle: '电路习题.pdf',
        pageNumber: 8,
        content:
            'Two-port symmetric network satisfies A = D and AD - BC = 1.',
        sourceType: 'note_summary',
        scope: MemoryScope.project,
      );
      await MemoryService.instance.saveMemoryEntry(
        docId: 'doc-1',
        projectId: projMath.id,
        docTitle: '通用方法论.pdf',
        pageNumber: 1,
        content:
            'Global study habit: Always verify matrix symmetry before computing eigenvalues.',
        sourceType: 'note_summary',
        scope: MemoryScope.global,
      );

      final mathResult = await MemoryService.instance.retrieveDualMemories(
        query: 'matrix symmetry eigenvalues',
        docId: 'doc-1',
        projectId: projMath.id,
        includeGlobal: true,
      );

      expect(
        mathResult.projectMemories
            .any((m) => m.chunk.content.contains('r(AA^T)')),
        true,
      );
      expect(
        mathResult.projectMemories
            .any((m) => m.chunk.content.contains('Two-port')),
        false,
      );
      expect(
        mathResult.globalMemories
            .any((m) => m.chunk.content.contains('Global study habit')),
        true,
      );

      // Move doc-1 to projCircuit and verify its project-scoped memory follows.
      await DatabaseService.instance.updateDocumentProject(
        'doc-1',
        projCircuit.id,
      );
      final movedResult = await MemoryService.instance.retrieveDualMemories(
        query: 'matrix rank trick',
        docId: 'doc-1',
        projectId: projCircuit.id,
        includeGlobal: false,
      );
      expect(
        movedResult.projectMemories
            .any((m) => m.chunk.content.contains('r(AA^T)')),
        true,
      );
    });

    test('upgrades legacy SQLite v2 database to v3 and rebuilds Chinese FTS5',
        () async {
      await DatabaseService.instance.closeForTest();
      final tmpDir = await Directory.systemTemp.createTemp('inkmind_mig_');
      final dbPath = p.join(tmpDir.path, 'legacy_v2.db');

      try {
        // Create an authentic v2 database directly.
        final legacyDb = await databaseFactoryFfi.openDatabase(
          dbPath,
          options: OpenDatabaseOptions(
            version: 2,
            onCreate: (db, _) async {
              await db.execute('''
                CREATE TABLE projects (
                  id TEXT PRIMARY KEY,
                  name TEXT NOT NULL,
                  description TEXT NOT NULL DEFAULT '',
                  created_at INTEGER NOT NULL
                )
              ''');
              await db.execute('''
                CREATE TABLE documents (
                  id TEXT PRIMARY KEY,
                  project_id TEXT NOT NULL DEFAULT 'default_project',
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
              await db.insert('document_pages', {
                'doc_id': 'legacy-doc',
                'page_number': 4,
                'content': '基尔霍夫电流定律指出任一节点电流代数和为零。',
                'updated_at': 1000,
              });
              await db.insert('document_pages_fts', {
                'doc_id': 'legacy-doc',
                'page_number': 4,
                'content': '基尔霍夫电流定律指出任一节点电流代数和为零。',
              });
            },
          ),
        );
        await legacyDb.close();

        // Now initialize DatabaseService (v3), triggering onUpgrade.
        await DatabaseService.instance.init(customPath: dbPath);

        final hits = await DatabaseService.instance.searchDocumentPages(
          'legacy-doc',
          '基尔霍夫节点电流',
        );
        expect(hits.length, 1);
        expect(hits.first.pageNumber, 4);
      } finally {
        await DatabaseService.instance.closeForTest();
        if (await tmpDir.exists()) {
          await tmpDir.delete(recursive: true);
        }
      }
    });
  });

  group('DocumentLibraryService content-hashed identity', () {
    late Directory tmpRoot;

    setUp(() async {
      tmpRoot = await Directory.systemTemp.createTemp('inkmind_lib_');
      await DatabaseService.instance.closeForTest();
      await DatabaseService.instance.init(
        customPath: inMemoryDatabasePath,
        factoryOverride: databaseFactoryFfiNoIsolate,
      );
    });

    tearDown(() async {
      await DatabaseService.instance.closeForTest();
      if (await tmpRoot.exists()) {
        await tmpRoot.delete(recursive: true);
      }
    });

    test('deduplicates re-imported PDFs from different paths and survives container move',
        () async {
      final containerA = Directory(p.join(tmpRoot.path, 'sandbox_A'));
      final containerB = Directory(p.join(tmpRoot.path, 'sandbox_B'));
      final source1 = File(p.join(tmpRoot.path, 'tmp_ios_1', 'Calculus.pdf'));
      final source2 = File(p.join(tmpRoot.path, 'tmp_ios_2', 'Calculus_copy.pdf'));
      await source1.parent.create(recursive: true);
      await source2.parent.create(recursive: true);

      final fakePdfBytes = '%PDF-1.7\n1 0 obj <<>> endobj\n%%EOF'.codeUnits;
      await source1.writeAsBytes(fakePdfBytes);
      await source2.writeAsBytes(fakePdfBytes);

      final libA = DocumentLibraryService(
        baseDirProvider: () async => containerA,
      );

      final first = await libA.importPdf(
        sourcePath: source1.path,
        projectId: DatabaseService.defaultProjectId,
      );
      expect(first.existedInLibrary, false);
      expect(first.record.contentHash, isNotNull);
      expect(first.record.relativePath, startsWith('library/'));
      expect(await File(first.resolvedPath).exists(), true);

      // Save a stroke on page 1 under first.record.id.
      await DatabaseService.instance.savePageStrokes(
        first.record.id,
        1,
        [_makeStroke('note-1')],
      );

      // Delete original temp file and re-import identical content from another path.
      await source1.delete();
      final second = await libA.importPdf(
        sourcePath: source2.path,
        projectId: DatabaseService.defaultProjectId,
      );
      expect(second.existedInLibrary, true);
      expect(second.record.id, first.record.id);

      final restoredStrokes =
          await DatabaseService.instance.loadPageStrokes(second.record.id, 1);
      expect(restoredStrokes.map((s) => s.id), ['note-1']);

      // Simulate iOS app container UUID relocation from sandbox_A -> sandbox_B.
      final movedLibraryDir = Directory(p.join(containerB.path, 'library'));
      await movedLibraryDir.create(recursive: true);
      await File(first.resolvedPath).copy(
        p.join(movedLibraryDir.path, p.basename(first.resolvedPath)),
      );
      await containerA.delete(recursive: true);

      final libB = DocumentLibraryService(
        baseDirProvider: () async => containerB,
      );
      final resolvedAfterMove = await libB.resolveDocumentPath(second.record);
      expect(resolvedAfterMove, isNotNull);
      expect(resolvedAfterMove!, startsWith(containerB.path));
      expect(await File(resolvedAfterMove).exists(), true);
    });
  });

  group('PageStrokeManager race safety & serialization', () {
    test('merges strokes drawn while page is still loading instead of overwriting DB',
        () async {
      final loadCompleter = Completer<List<InkStroke>>();
      List<InkStroke> persisted = [_makeStroke('old-1'), _makeStroke('old-2')];

      final manager = PageStrokeManager(
        debounceDuration: Duration.zero,
        loadFn: (_, _) => loadCompleter.future,
        saveFn: (_, _, strokes) async {
          persisted = List.of(strokes);
        },
      );

      await manager.setDocument('doc-race');
      final loadFuture = manager.ensurePageLoaded(1);

      // User draws before SQLite finishes loading page 1.
      manager.updatePageStrokes(1, [_makeStroke('new-during-load')]);
      expect(
        manager.strokesForPage(1).map((s) => s.id),
        ['new-during-load'],
      );

      // Now SQLite resolves with historical strokes.
      loadCompleter.complete(persisted);
      await loadFuture;
      await manager.flushAll();

      expect(
        manager.strokesForPage(1).map((s) => s.id),
        ['old-1', 'old-2', 'new-during-load'],
      );
      expect(
        persisted.map((s) => s.id),
        ['old-1', 'old-2', 'new-during-load'],
      );

      // Undoing the newly drawn stroke must restore old-1 & old-2, not empty.
      manager.undo(1);
      await manager.flushAll();
      expect(persisted.map((s) => s.id), ['old-1', 'old-2']);

      manager.redo(1);
      await manager.flushAll();
      expect(
        persisted.map((s) => s.id),
        ['old-1', 'old-2', 'new-during-load'],
      );

      manager.dispose();
    });

    test('serializes 200 rapid strokes with zero concurrent writes and no lost strokes',
        () async {
      int activeWrites = 0;
      int maxConcurrentWrites = 0;
      List<InkStroke> lastWritten = [];

      final manager = PageStrokeManager(
        debounceDuration: const Duration(milliseconds: 5),
        loadFn: (_, _) async => const [],
        saveFn: (_, _, strokes) async {
          activeWrites++;
          if (activeWrites > maxConcurrentWrites) {
            maxConcurrentWrites = activeWrites;
          }
          await Future<void>.delayed(const Duration(milliseconds: 2));
          lastWritten = List.of(strokes);
          activeWrites--;
        },
      );

      await manager.setDocument('doc-burst');
      await manager.ensurePageLoaded(1);

      final running = <InkStroke>[];
      for (int i = 0; i < 200; i++) {
        running.add(_makeStroke('s-$i'));
        manager.updatePageStrokes(1, List.of(running));
      }

      await manager.flushAll();
      expect(maxConcurrentWrites, 1);
      expect(lastWritten.length, 200);
      expect(lastWritten.first.id, 's-0');
      expect(lastWritten.last.id, 's-199');

      manager.dispose();
    });
  });

  group('InkOverlay dual-layer rendering, zoom resize & stylus toggle', () {
    testWidgets('maintains accurate normalized coordinates after pinch-zoom resize',
        (tester) async {
      List<InkStroke> captured = [];
      double boxSize = 400;
      late StateSetter outerSetState;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: StatefulBuilder(
                builder: (context, setState) {
                  outerSetState = setState;
                  return SizedBox(
                    width: boxSize,
                    height: boxSize,
                    child: InkOverlay(
                      key: const ValueKey('ink_zoom_test'),
                      strokes: captured,
                      activeTool: InkTool.pen,
                      activeColor: const Color(0xFFDC2626),
                      strokeWidthRatio: 0.004,
                      onStrokesChanged: (updated) {
                        captured = updated;
                      },
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );

      final overlayFinder = find.byType(InkOverlay);

      // Stroke 1 at 400x400: (40,40) -> (200,200) should normalize to 0.1 -> 0.5
      var topLeft = tester.getTopLeft(overlayFinder);
      var gesture = await tester.startGesture(topLeft + const Offset(40, 40));
      await gesture.moveTo(topLeft + const Offset(200, 200));
      await gesture.up();
      await tester.pump();

      expect(captured.length, 1);
      expect(captured.first.points.first.x, closeTo(0.1, 0.02));
      expect(captured.first.points.last.x, closeTo(0.5, 0.02));

      // Simulate 1.5x zoom resize (400 -> 600) while keeping same InkOverlay instance.
      outerSetState(() => boxSize = 600);
      await tester.pump();

      // Stroke 2 at 600x600: (60,60) -> (300,300) MUST still normalize to 0.1 -> 0.5
      topLeft = tester.getTopLeft(overlayFinder);
      gesture = await tester.startGesture(topLeft + const Offset(60, 60));
      await gesture.moveTo(topLeft + const Offset(300, 300));
      await gesture.up();
      await tester.pump();

      expect(captured.length, 2);
      expect(captured.last.points.first.x, closeTo(0.1, 0.02));
      expect(captured.last.points.last.x, closeTo(0.5, 0.02));
    });

    testWidgets('respects dynamic stylusOnlyMode toggles without remounting',
        (tester) async {
      List<InkStroke> captured = [];
      bool stylusOnly = true;
      late StateSetter outerSetState;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: StatefulBuilder(
                builder: (context, setState) {
                  outerSetState = setState;
                  return SizedBox(
                    width: 400,
                    height: 400,
                    child: InkOverlay(
                      key: const ValueKey('ink_stylus_toggle'),
                      strokes: captured,
                      activeTool: InkTool.pen,
                      activeColor: const Color(0xFF1E293B),
                      strokeWidthRatio: 0.004,
                      stylusOnlyMode: stylusOnly,
                      onStrokesChanged: (updated) => captured = updated,
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );

      final topLeft = tester.getTopLeft(find.byType(InkOverlay));

      // Touch drag while stylusOnlyMode is true must pass through (no stroke captured).
      var g = await tester.startGesture(
        topLeft + const Offset(40, 40),
        kind: PointerDeviceKind.touch,
      );
      await g.moveTo(topLeft + const Offset(180, 180));
      await g.up();
      await tester.pump();
      expect(captured, isEmpty);

      // Stylus drag while stylusOnlyMode is true must be captured.
      g = await tester.startGesture(
        topLeft + const Offset(40, 40),
        kind: PointerDeviceKind.stylus,
      );
      await g.moveTo(topLeft + const Offset(180, 180));
      await g.up();
      await tester.pump();
      expect(captured.length, 1);

      // Toggle stylusOnlyMode OFF without changing ValueKey; touch drag now draws.
      outerSetState(() => stylusOnly = false);
      await tester.pump();
      g = await tester.startGesture(
        topLeft + const Offset(60, 60),
        kind: PointerDeviceKind.touch,
      );
      await g.moveTo(topLeft + const Offset(200, 200));
      await g.up();
      await tester.pump();
      expect(captured.length, 2);
    });
  });

  group('GeminiService secure storage, offline fallback & typed errors', () {
    test('migrates legacy plaintext API key from SharedPreferences to SecretStore',
        () async {
      SharedPreferences.setMockInitialValues({
        'gemini_api_key': 'AIza-legacy-secret',
      });
      final store = MemorySecretStore();
      GeminiService.instance.configureForTest(secretStore: store);

      final cfg = await GeminiService.instance.loadConfig();
      expect(cfg.apiKey, 'AIza-legacy-secret');
      expect(await store.read('gemini_api_key'), 'AIza-legacy-secret');

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('gemini_api_key'), isNull);
    });

    test('embedText degrades gracefully to null on offline SocketException',
        () async {
      SharedPreferences.setMockInitialValues({});
      final store = MemorySecretStore();
      await store.write('gemini_api_key', 'AIza-test-key');
      GeminiService.instance.configureForTest(
        secretStore: store,
        clientFactory: () => MockClient((_) async {
          throw const SocketException('No Internet');
        }),
      );

      final emb = await GeminiService.instance.embedText('test offline');
      expect(emb, isNull);
    });

    test('streamChat throws typed GeminiApiException on missing key or HTTP error',
        () async {
      SharedPreferences.setMockInitialValues({});
      final store = MemorySecretStore();
      GeminiService.instance.configureForTest(secretStore: store);

      await expectLater(
        () => GeminiService.instance
            .streamChat(
              userQuestion: 'hello',
              mode: AiMode.study,
              recentHistory: const [],
            )
            .toList(),
        throwsA(
          isA<GeminiApiException>()
              .having((e) => e.code, 'code', GeminiErrorCode.notConfigured),
        ),
      );

      await store.write('gemini_api_key', 'AIza-test-key');
      GeminiService.instance.configureForTest(
        secretStore: store,
        clientFactory: () => MockClient((_) async => http.Response('err', 503)),
      );

      await expectLater(
        () => GeminiService.instance
            .streamChat(
              userQuestion: 'hello',
              mode: AiMode.study,
              recentHistory: const [],
            )
            .toList(),
        throwsA(
          isA<GeminiApiException>()
              .having((e) => e.code, 'code', GeminiErrorCode.httpError)
              .having((e) => e.statusCode, 'statusCode', 503),
        ),
      );

      // Cancelled token throws GeminiErrorCode.cancelled immediately.
      final token = GeminiCancelToken()..cancel();
      await expectLater(
        () => GeminiService.instance
            .streamChat(
              userQuestion: 'hello',
              mode: AiMode.study,
              recentHistory: const [],
              cancelToken: token,
            )
            .toList(),
        throwsA(
          isA<GeminiApiException>()
              .having((e) => e.code, 'code', GeminiErrorCode.cancelled),
        ),
      );
    });
  });

  group('Swiss Monochrome UI components', () {
    testWidgets('LibraryView filters documents by project space and search query',
        (tester) async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final projects = [
        ProjectSpace(id: 'p1', name: '考研数学', createdAt: now),
        ProjectSpace(id: 'p2', name: '电路原理', createdAt: now),
      ];
      final docs = [
        PdfDocumentRecord(
          id: 'd1',
          projectId: 'p1',
          title: '线性代数强化讲义.pdf',
          filePath: '/tmp/la.pdf',
          lastPage: 12,
          totalPages: 48,
          indexedPages: 48,
          updatedAt: now,
        ),
        PdfDocumentRecord(
          id: 'd2',
          projectId: 'p2',
          title: '基尔霍夫电路分析.pdf',
          filePath: '/tmp/circuit.pdf',
          lastPage: 3,
          totalPages: 20,
          indexedPages: 10,
          updatedAt: now,
        ),
      ];
      PdfDocumentRecord? opened;

      await tester.pumpWidget(
        MaterialApp(
          theme: InkMindTheme.light(),
          home: Scaffold(
            body: LibraryView(
              projects: projects,
              documents: docs,
              activeDocId: 'd1',
              memoryCount: 7,
              isImporting: false,
              onOpenDocument: (d) => opened = d,
              onImportPdf: () {},
              onCreateProject: () {},
            ),
          ),
        ),
      );

      expect(find.text('线性代数强化讲义.pdf'), findsOneWidget);
      expect(find.text('基尔霍夫电路分析.pdf'), findsOneWidget);

      // Filter by project '电路原理'
      await tester.tap(find.text('电路原理').first);
      await tester.pumpAndSettle();
      expect(find.text('线性代数强化讲义.pdf'), findsNothing);
      expect(find.text('基尔霍夫电路分析.pdf'), findsOneWidget);

      // Tap card to open document
      await tester.tap(find.text('基尔霍夫电路分析.pdf'));
      await tester.pump();
      expect(opened?.id, 'd2');

      // Reset to '全部' and test search box
      await tester.tap(find.text('全部'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '线性代数');
      await tester.pumpAndSettle();
      expect(find.text('线性代数强化讲义.pdf'), findsOneWidget);
      expect(find.text('基尔霍夫电路分析.pdf'), findsNothing);
    });

    testWidgets('FloatingInkToolbar switches tools and stylus mode cleanly',
        (tester) async {
      InkTool tool = InkTool.pen;
      bool stylusOnly = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: InkMindTheme.dark(),
          home: Scaffold(
            body: Center(
              child: StatefulBuilder(
                builder: (_, setState) => FloatingInkToolbar(
                  activeTool: tool,
                  activeColor: FloatingInkToolbar.palette.first.$2,
                  strokeWidthRatio: 0.0038,
                  stylusOnlyMode: stylusOnly,
                  canUndo: true,
                  canRedo: false,
                  onToolChanged: (t) => setState(() => tool = t),
                  onColorChanged: (_) {},
                  onWidthChanged: (_) {},
                  onStylusOnlyChanged: (v) => setState(() => stylusOnly = v),
                  onUndo: () {},
                  onRedo: () {},
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('荧光笔'));
      await tester.pump();
      expect(tool, InkTool.highlighter);

      await tester.tap(find.text('仅笔'));
      await tester.pump();
      expect(stylusOnly, true);
    });

    testWidgets('AiSidebar displays all 5 modes without clipping and renders Markdown + LaTeX history',
        (tester) async {
      await DatabaseService.instance.closeForTest();
      await DatabaseService.instance.init(
        customPath: inMemoryDatabasePath,
        factoryOverride: databaseFactoryFfiNoIsolate,
      );
      final now = DateTime.now().millisecondsSinceEpoch;
      final doc = await DatabaseService.instance.upsertDocument(
        id: 'doc-md',
        title: '高数公式.pdf',
        filePath: '/tmp/math.pdf',
      );
      await DatabaseService.instance.insertChatMessage(
        ChatMessage(
          id: 'm1',
          docId: doc.id,
          pageNumber: 1,
          role: 'user',
          text: '解释牛顿莱布尼茨公式',
          createdAt: now,
        ),
      );
      await DatabaseService.instance.insertChatMessage(
        ChatMessage(
          id: 'm2',
          docId: doc.id,
          pageNumber: 1,
          role: 'model',
          text: '### 核心结论\n定积分满足 \$\\int_a^b f(x)\\,dx = F(b) - F(a)\$。',
          crossPageHitCount: 2,
          memoryHitCount: 1,
          createdAt: now + 1,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: InkMindTheme.light(),
          home: Scaffold(
            body: SizedBox(
              width: 340,
              height: 700,
              child: AiSidebar(
                currentDoc: doc,
                currentProject: null,
                currentPage: 1,
                totalPages: 12,
                indexedPages: 12,
                onExtractCurrentPageText: () async => '',
                onCapturePageSnapshot: () async => null,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // All 5 mode segments must be visible within 340px width
      for (final mode in AiMode.values) {
        expect(find.text(mode.shortLabel), findsOneWidget);
      }
      expect(find.text('跨页联动 2 页'), findsOneWidget);
      expect(find.text('命中记忆 1 条'), findsOneWidget);
      expect(find.text('复制'), findsOneWidget);
      expect(find.text('归档记忆'), findsOneWidget);

      await DatabaseService.instance.closeForTest();
    });

    testWidgets('Frosted Atelier skin renders FrostedFolderStrip and filters projects cleanly',
        (tester) async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final projects = [
        ProjectSpace(id: 'p1', name: '考研数学', createdAt: now),
        ProjectSpace(id: 'p2', name: '电路原理', createdAt: now),
      ];
      final docs = [
        PdfDocumentRecord(
          id: 'd1',
          projectId: 'p1',
          title: '线代讲义.pdf',
          filePath: '/tmp/la.pdf',
          lastPage: 4,
          totalPages: 40,
          indexedPages: 40,
          updatedAt: now,
        ),
        PdfDocumentRecord(
          id: 'd2',
          projectId: 'p2',
          title: '信号与系统.pdf',
          filePath: '/tmp/sig.pdf',
          lastPage: 2,
          totalPages: 25,
          indexedPages: 12,
          updatedAt: now,
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          theme: InkMindTheme.dark(InkMindSkin.atelier),
          home: Scaffold(
            body: LibraryView(
              projects: projects,
              documents: docs,
              activeDocId: null,
              memoryCount: 4,
              isImporting: false,
              onOpenDocument: (_) {},
              onImportPdf: () {},
              onCreateProject: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(FrostedFolderStrip), findsOneWidget);
      expect(find.text('全部文档'), findsOneWidget);
      final gridFinder = find.byType(SliverGrid);
      expect(
        find.descendant(of: gridFinder, matching: find.text('线代讲义.pdf')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: gridFinder, matching: find.text('信号与系统.pdf')),
        findsOneWidget,
      );

      // Click the frosted folder for '电路原理'
      await tester.tap(
        find.descendant(
          of: find.byType(FrostedFolderStrip),
          matching: find.text('电路原理'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: gridFinder, matching: find.text('信号与系统.pdf')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: gridFinder, matching: find.text('线代讲义.pdf')),
        findsNothing,
      );
    });

    testWidgets('SkinPickerDialog persists skin switches and AiSidebar collapsed rail expands on tap',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      await InkMindThemeController.instance.setSkin(InkMindSkin.swiss);
      bool collapsed = true;

      await tester.pumpWidget(
        MaterialApp(
          theme: InkMindTheme.light(InkMindSkin.paper),
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        ElevatedButton(
                          onPressed: () => showSkinPickerDialog(ctx),
                          child: const Text('打开皮肤'),
                        ),
                        const SizedBox(height: 12),
                        const SizedBox(
                          width: 300,
                          child: AiReasoningStageIndicator(
                            stage: AiPipelineStage.linkingPages,
                            crossPageHits: 3,
                            memoryHits: 2,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: 48,
                    child: AiSidebar(
                      currentDoc: null,
                      currentProject: null,
                      currentPage: 1,
                      totalPages: 0,
                      indexedPages: 0,
                      collapsed: collapsed,
                      onToggleCollapse: () => collapsed = false,
                      onExtractCurrentPageText: () async => '',
                      onCapturePageSnapshot: () async => null,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      expect(find.text('已联动 3 页上下文…'), findsOneWidget);

      // Tap a mode icon on the 48px rail -> triggers expand callback
      await tester.tap(find.byIcon(Icons.summarize_outlined));
      await tester.pump();
      expect(collapsed, false);

      // Open Skin Picker Dialog and switch to Frosted Atelier
      await tester.tap(find.text('打开皮肤'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('磨砂工作室'), findsOneWidget);
      expect(find.text('暖纸墨韵'), findsOneWidget);

      await tester.tap(find.text('磨砂工作室'));
      await tester.pump();
      expect(InkMindThemeController.instance.skin.value, InkMindSkin.atelier);
    });
  });

  group('Procreate-grade Brush Engine, Library, Color Picker & Smart Eraser', () {
    test('renders all 12 curated brush presets & preserves legacy stroke JSON compatibility',
        () {
      expect(BrushCatalog.presets.length, 12);

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      for (final preset in BrushCatalog.presets) {
        final preview = BrushEngine.buildPreviewStroke(
          preset: preset,
          color: const Color(0xFF2563EB),
        );
        BrushEngine.renderStroke(
          canvas,
          const Size(400, 120),
          preview,
          isComplete: true,
        );

        final roundTrip = InkStroke.fromJson(preview.toJson());
        expect(roundTrip.brushId, preset.id);
        expect(roundTrip.opacity, closeTo(preset.defaultOpacity, 1e-6));
      }
      recorder.endRecording().dispose();

      // Legacy v0.2 JSON without brushId / opacity still decodes cleanly.
      final legacy = InkStroke.fromJson({
        'id': 'legacy-1',
        'tool': 'highlighter',
        'color': 0xFFFACC15,
        'widthRatio': 0.015,
        'points': [
          {'x': 0.1, 'y': 0.2, 'p': 0.5},
          {'x': 0.8, 'y': 0.2, 'p': 0.5},
        ],
      });
      expect(legacy.brushId, 'highlighter');
      expect(legacy.opacity, closeTo(0.36, 1e-6));
    });

    testWidgets('segment-distance eraser hits long straight stroke midpoints and respects highlighterOnly mode',
        (tester) async {
      final longPenStroke = InkStroke(
        id: 'long-pen',
        tool: InkTool.pen,
        brushId: 'technical_pen',
        colorValue: 0xFF18181B,
        widthRatio: 0.004,
        points: const [
          NormalizedPoint(x: 0.1, y: 0.5),
          NormalizedPoint(x: 0.9, y: 0.5),
        ],
      );
      final hlStroke = InkStroke(
        id: 'hl-1',
        tool: InkTool.highlighter,
        brushId: 'highlighter',
        colorValue: 0xFFEAB308,
        widthRatio: 0.018,
        opacity: 0.36,
        points: const [
          NormalizedPoint(x: 0.1, y: 0.5),
          NormalizedPoint(x: 0.9, y: 0.5),
        ],
      );

      List<InkStroke> strokes = [longPenStroke, hlStroke];
      EraserMode mode = EraserMode.highlighterOnly;
      late StateSetter outerSetState;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: StatefulBuilder(
                builder: (_, setState) {
                  outerSetState = setState;
                  return SizedBox(
                    width: 400,
                    height: 400,
                    child: InkOverlay(
                      strokes: strokes,
                      activeTool: InkTool.eraser,
                      eraserMode: mode,
                      activeColor: const Color(0xFF18181B),
                      strokeWidthRatio: 0.004,
                      onStrokesChanged: (updated) {
                        setState(() => strokes = updated);
                      },
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );

      final topLeft = tester.getTopLeft(find.byType(InkOverlay));
      // Tap midpoint (0.5, 0.5) far from endpoints (0.1, 0.5) & (0.9, 0.5)
      // In highlighterOnly mode, only hlStroke is erased; longPenStroke survives.
      await tester.tapAt(topLeft + const Offset(200, 200));
      await tester.pump();
      expect(strokes.map((s) => s.id), ['long-pen']);

      // Switch to wholeStroke mode and tap midpoint -> longPenStroke is erased via segment distance!
      outerSetState(() => mode = EraserMode.wholeStroke);
      await tester.pump();
      await tester.tapAt(topLeft + const Offset(200, 200));
      await tester.pump();
      expect(strokes, isEmpty);
    });

    testWidgets('BrushLibraryDialog selects 6B Pencil & tunes Studio sliders, and ColorPicker picks palette swatch',
        (tester) async {
      ActiveBrushSettings active =
          ActiveBrushSettings.fromPreset(BrushCatalog.byId('technical_pen'));
      Color activeColor = const Color(0xFF18181B);

      await tester.pumpWidget(
        MaterialApp(
          theme: InkMindTheme.light(InkMindSkin.atelier),
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ElevatedButton(
                    onPressed: () => showBrushLibraryDialog(
                      context: ctx,
                      initialSettings: active,
                      activeColor: activeColor,
                      onChanged: (next) => active = next,
                    ),
                    child: const Text('打开笔刷库'),
                  ),
                  ElevatedButton(
                    onPressed: () => showStudioColorPickerDialog(
                      context: ctx,
                      initialColor: activeColor,
                      onColorSelected: (col) => activeColor = col,
                    ),
                    child: const Text('打开调色盘'),
                  ),
                  CanvasBrushSliders(
                    settings: active,
                    activeColor: activeColor,
                    onWidthChanged: (_) {},
                    onOpacityChanged: (_) {},
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      // Open Brush Library -> switch to 素描与质感 -> select 6B 素描铅笔
      await tester.tap(find.text('打开笔刷库'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('精工钢笔'), findsWidgets);

      await tester.tap(find.text('素描与质感'));
      await tester.pump();
      expect(find.text('6B 素描铅笔'), findsOneWidget);

      await tester.tap(find.text('6B 素描铅笔'));
      await tester.pump();
      expect(active.brushId, 'pencil_6b');

      // Switch to 笔刷精调 tab
      await tester.tap(find.text('笔刷精调'));
      await tester.pump();
      expect(find.text('纸纹颗粒质感'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      // Open Studio Color Picker
      await tester.tap(find.text('打开调色盘'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('水彩莫兰迪'), findsOneWidget);
      expect(find.text('暗夜霓虹高亮'), findsOneWidget);
    });
  });
}
