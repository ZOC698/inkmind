import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkmind/models/ai_mode.dart';
import 'package:inkmind/models/layer.dart';
import 'package:inkmind/models/stroke.dart';
import 'package:inkmind/services/database_service.dart';
import 'package:inkmind/services/memory_service.dart';
import 'package:inkmind/widgets/ink_overlay.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    SharedPreferences.setMockInitialValues({});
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

  group('Cross-page linkage & dual-layer memory (SQLite v2)', () {
    setUp(() async {
      await DatabaseService.instance.closeForTest();
      await DatabaseService.instance.init(customPath: inMemoryDatabasePath);
    });

    tearDown(() async {
      await DatabaseService.instance.closeForTest();
    });

    test('retrieves adjacent & earlier related pages across a document', () async {
      final doc = await DatabaseService.instance.upsertDocument(
        id: 'doc-la',
        title: 'LinearAlgebra.pdf',
        filePath: '/tmp/LinearAlgebra.pdf',
      );

      await DatabaseService.instance.upsertDocumentPageText(
        docId: doc.id,
        pageNumber: 3,
        content: 'Definition: An orthogonal matrix Q satisfies Q^T Q = E and preserves Euclidean norm.',
      );
      await DatabaseService.instance.upsertDocumentPageText(
        docId: doc.id,
        pageNumber: 10,
        content: 'Previous derivation step: HH^T = 3E so B reduces to 3GG^T.',
      );
      await DatabaseService.instance.upsertDocumentPageText(
        docId: doc.id,
        pageNumber: 11,
        content: 'Problem (II): Find orthogonal transformation x = Qy to canonical form.',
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

    test('isolates project memory while uniting global memory across projects', () async {
      final projMath = await DatabaseService.instance.createProject(
        id: 'proj-math',
        name: '考研数学',
      );
      final projCircuit = await DatabaseService.instance.createProject(
        id: 'proj-circuit',
        name: '电路原理',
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
        content: 'Two-port symmetric network satisfies A = D and AD - BC = 1.',
        sourceType: 'note_summary',
        scope: MemoryScope.project,
      );
      await MemoryService.instance.saveMemoryEntry(
        docId: 'doc-1',
        projectId: projMath.id,
        docTitle: '通用方法论.pdf',
        pageNumber: 1,
        content: 'Global study habit: Always verify matrix symmetry before computing eigenvalues.',
        sourceType: 'note_summary',
        scope: MemoryScope.global,
      );

      final mathResult = await MemoryService.instance.retrieveDualMemories(
        query: 'matrix symmetry eigenvalues',
        docId: 'doc-1',
        projectId: projMath.id,
        includeGlobal: true,
      );

      expect(mathResult.projectMemories.any((m) => m.chunk.content.contains('r(AA^T)')), true);
      expect(mathResult.projectMemories.any((m) => m.chunk.content.contains('Two-port')), false);
      expect(mathResult.globalMemories.any((m) => m.chunk.content.contains('Global study habit')), true);
    });
  });

  group('InkOverlay dual-layer rendering & gesture capture', () {
    testWidgets('captures freehand circle/underline effortlessly without lasso', (tester) async {
      List<InkStroke> captured = [];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 400,
                height: 400,
                child: InkOverlay(
                  strokes: const [],
                  activeTool: InkTool.pen,
                  activeColor: const Color(0xFFDC2626),
                  strokeWidthRatio: 0.004,
                  onStrokesChanged: (updated) => captured = updated,
                ),
              ),
            ),
          ),
        ),
      );

      final overlayFinder = find.byType(InkOverlay);
      final topLeft = tester.getTopLeft(overlayFinder);
      final gesture = await tester.startGesture(topLeft + const Offset(40, 40));
      await gesture.moveTo(topLeft + const Offset(200, 200));
      await gesture.up();
      await tester.pump();

      expect(captured.length, 1);
      expect(captured.first.tool, InkTool.pen);
      expect(captured.first.points.length, greaterThanOrEqualTo(2));
      expect(captured.first.points.first.x, closeTo(0.1, 0.02));
      expect(captured.first.points.last.x, closeTo(0.5, 0.02));
    });
  });
}
