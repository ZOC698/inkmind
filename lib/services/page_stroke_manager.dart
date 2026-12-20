import 'dart:async';
import '../models/stroke.dart';
import 'database_service.dart';

typedef LoadPageStrokesFn = Future<List<InkStroke>> Function(
  String docId,
  int pageNumber,
);
typedef SavePageStrokesFn = Future<void> Function(
  String docId,
  int pageNumber,
  List<InkStroke> strokes,
);

/// Manages per-page handwriting strokes with:
/// - deduplicated asynchronous page loads
/// - safe merging if the user draws before a page finishes loading from SQLite
/// - per-page debounced, strictly serialized write queues (preventing races)
/// - undo / redo history per page
/// - explicit [flushAll] for document switch / app lifecycle suspension
class PageStrokeManager {
  final LoadPageStrokesFn _loadFn;
  final SavePageStrokesFn _saveFn;
  final Duration debounceDuration;
  final void Function()? onChanged;

  static const int _maxHistoryDepth = 50;

  String? _docId;
  final Map<int, List<InkStroke>> _strokes = {};
  final Set<int> _loadedPages = {};
  final Map<int, Future<void>> _loadingFutures = {};
  final Map<int, List<List<InkStroke>>> _undoStacks = {};
  final Map<int, List<List<InkStroke>>> _redoStacks = {};

  // Keyed by "$docId::$pageNumber" so document switches never collide.
  final Map<String, Timer> _debounceTimers = {};
  final Map<String, List<InkStroke>> _dirtySnapshots = {};
  final Map<String, Future<void>> _saveQueues = {};

  PageStrokeManager({
    LoadPageStrokesFn? loadFn,
    SavePageStrokesFn? saveFn,
    this.debounceDuration = const Duration(milliseconds: 300),
    this.onChanged,
  })  : _loadFn = loadFn ?? DatabaseService.instance.loadPageStrokes,
        _saveFn = saveFn ?? DatabaseService.instance.savePageStrokes;

  String? get activeDocId => _docId;

  String _key(String docId, int pageNumber) => '$docId::$pageNumber';

  List<InkStroke> strokesForPage(int pageNumber) {
    return _strokes[pageNumber] ?? const [];
  }

  bool isPageLoaded(int pageNumber) => _loadedPages.contains(pageNumber);

  bool canUndo(int pageNumber) =>
      (_undoStacks[pageNumber]?.isNotEmpty ?? false);

  bool canRedo(int pageNumber) =>
      (_redoStacks[pageNumber]?.isNotEmpty ?? false);

  /// Switches the active document after flushing all pending saves for the
  /// previous document.
  Future<void> setDocument(String? docId) async {
    if (_docId == docId) return;
    await flushAll();
    _docId = docId;
    _strokes.clear();
    _loadedPages.clear();
    _loadingFutures.clear();
    _undoStacks.clear();
    _redoStacks.clear();
    onChanged?.call();
  }

  /// Ensures [pageNumber] is loaded from persistence at most once.
  /// Concurrent calls for the same page share the same in-flight Future.
  Future<void> ensurePageLoaded(int pageNumber) {
    final docId = _docId;
    if (docId == null || _loadedPages.contains(pageNumber)) {
      return Future.value();
    }
    final existing = _loadingFutures[pageNumber];
    if (existing != null) return existing;

    final future = _loadPageInternal(docId, pageNumber);
    _loadingFutures[pageNumber] = future;
    return future;
  }

  Future<void> _loadPageInternal(String docId, int pageNumber) async {
    try {
      final loaded = await _loadFn(docId, pageNumber);
      // Document may have switched while load was in flight.
      if (_docId != docId) return;

      final drawnWhileLoading = _strokes[pageNumber] ?? const <InkStroke>[];
      if (drawnWhileLoading.isEmpty) {
        _strokes[pageNumber] = List<InkStroke>.unmodifiable(loaded);
      } else {
        // Preserve both persisted strokes and any strokes drawn before load completed.
        final loadedIds = loaded.map((s) => s.id).toSet();
        final merged = <InkStroke>[
          ...loaded,
          ...drawnWhileLoading.where((s) => !loadedIds.contains(s.id)),
        ];
        _strokes[pageNumber] = List<InkStroke>.unmodifiable(merged);

        // Prepend loaded strokes to any undo snapshots taken during loading so
        // undoing a new stroke won't accidentally erase historical strokes.
        final undoStack = _undoStacks[pageNumber];
        if (undoStack != null) {
          for (int i = 0; i < undoStack.length; i++) {
            final snap = undoStack[i];
            undoStack[i] = List<InkStroke>.unmodifiable([
              ...loaded,
              ...snap.where((s) => !loadedIds.contains(s.id)),
            ]);
          }
        }
        _scheduleSave(docId, pageNumber, merged);
      }

      _loadedPages.add(pageNumber);
      onChanged?.call();
    } finally {
      if (_docId == docId) {
        _loadingFutures.remove(pageNumber);
      }
    }
  }

  /// Applies an updated stroke list for [pageNumber], updates undo history,
  /// and schedules a debounced serialized save.
  void updatePageStrokes(int pageNumber, List<InkStroke> updated) {
    final docId = _docId;
    if (docId == null) return;

    final prev = _strokes[pageNumber] ?? const <InkStroke>[];
    final undoStack = _undoStacks.putIfAbsent(pageNumber, () => []);
    undoStack.add(List<InkStroke>.unmodifiable(prev));
    if (undoStack.length > _maxHistoryDepth) {
      undoStack.removeAt(0);
    }
    _redoStacks[pageNumber]?.clear();

    final immutable = List<InkStroke>.unmodifiable(updated);
    _strokes[pageNumber] = immutable;
    onChanged?.call();

    // Only write immediately once the page's persisted state has been loaded;
    // otherwise _loadPageInternal will merge and schedule the write.
    if (_loadedPages.contains(pageNumber)) {
      _scheduleSave(docId, pageNumber, immutable);
    } else {
      ensurePageLoaded(pageNumber);
    }
  }

  void undo(int pageNumber) {
    final docId = _docId;
    final undoStack = _undoStacks[pageNumber];
    if (docId == null || undoStack == null || undoStack.isEmpty) return;

    final current = _strokes[pageNumber] ?? const <InkStroke>[];
    final redoStack = _redoStacks.putIfAbsent(pageNumber, () => []);
    redoStack.add(List<InkStroke>.unmodifiable(current));

    final previous = undoStack.removeLast();
    _strokes[pageNumber] = previous;
    onChanged?.call();

    if (_loadedPages.contains(pageNumber)) {
      _scheduleSave(docId, pageNumber, previous);
    }
  }

  void redo(int pageNumber) {
    final docId = _docId;
    final redoStack = _redoStacks[pageNumber];
    if (docId == null || redoStack == null || redoStack.isEmpty) return;

    final current = _strokes[pageNumber] ?? const <InkStroke>[];
    final undoStack = _undoStacks.putIfAbsent(pageNumber, () => []);
    undoStack.add(List<InkStroke>.unmodifiable(current));

    final next = redoStack.removeLast();
    _strokes[pageNumber] = next;
    onChanged?.call();

    if (_loadedPages.contains(pageNumber)) {
      _scheduleSave(docId, pageNumber, next);
    }
  }

  void _scheduleSave(String docId, int pageNumber, List<InkStroke> snapshot) {
    final key = _key(docId, pageNumber);
    _dirtySnapshots[key] = snapshot;
    _debounceTimers[key]?.cancel();

    if (debounceDuration == Duration.zero) {
      _enqueueSave(key, docId, pageNumber);
      return;
    }

    _debounceTimers[key] = Timer(debounceDuration, () {
      _debounceTimers.remove(key);
      _enqueueSave(key, docId, pageNumber);
    });
  }

  void _enqueueSave(String key, String docId, int pageNumber) {
    final prev = _saveQueues[key] ?? Future<void>.value();
    final next = prev.catchError((_) {}).then((_) async {
      final latest = _dirtySnapshots.remove(key);
      if (latest == null) return;
      await _saveFn(docId, pageNumber, latest);
    });
    _saveQueues[key] = next;
    next.whenComplete(() {
      if (identical(_saveQueues[key], next)) {
        _saveQueues.remove(key);
      }
    });
  }

  /// Flushes all pending debounced writes and waits for every in-flight
  /// SQLite write to complete.
  Future<void> flushAll() async {
    // Wait for any active page loads that have buffered strokes first.
    if (_loadingFutures.isNotEmpty) {
      await Future.wait(
        _loadingFutures.values.toList(),
        eagerError: false,
      );
    }

    final pendingKeys = _debounceTimers.keys.toList();
    for (final key in pendingKeys) {
      _debounceTimers.remove(key)?.cancel();
      final sep = key.lastIndexOf('::');
      if (sep <= 0) continue;
      final docId = key.substring(0, sep);
      final pageNumber = int.tryParse(key.substring(sep + 2));
      if (pageNumber != null) {
        _enqueueSave(key, docId, pageNumber);
      }
    }

    // Drain any dirty entries that were added while a prior queue was finishing.
    while (_dirtySnapshots.isNotEmpty || _saveQueues.isNotEmpty) {
      for (final key in _dirtySnapshots.keys.toList()) {
        if (!_saveQueues.containsKey(key)) {
          final sep = key.lastIndexOf('::');
          if (sep <= 0) {
            _dirtySnapshots.remove(key);
            continue;
          }
          final docId = key.substring(0, sep);
          final pageNumber = int.tryParse(key.substring(sep + 2));
          if (pageNumber != null) {
            _enqueueSave(key, docId, pageNumber);
          } else {
            _dirtySnapshots.remove(key);
          }
        }
      }
      final inflight = _saveQueues.values.toList();
      if (inflight.isEmpty) break;
      await Future.wait(inflight, eagerError: false);
    }
  }

  void dispose() {
    for (final timer in _debounceTimers.values) {
      timer.cancel();
    }
    _debounceTimers.clear();
  }
}
