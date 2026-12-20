import 'dart:async';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import '../models/memory_item.dart';
import 'database_service.dart';

class ImportedPdf {
  final PdfDocumentRecord record;
  final String resolvedPath;
  final bool existedInLibrary;

  const ImportedPdf({
    required this.record,
    required this.resolvedPath,
    required this.existedInLibrary,
  });
}

class _SingleValueSink<T> implements Sink<T> {
  T? value;

  @override
  void add(T data) {
    value = data;
  }

  @override
  void close() {}
}

/// Manages InkMind's content-addressed PDF library under ApplicationSupportDir.
///
/// Copying picked PDFs into `<baseDir>/library/<sha256>.pdf` and identifying
/// documents by content SHA-256 + relative path ensures:
/// - Re-opening the same PDF on iPadOS (where file_picker returns ephemeral tmp
///   copies and app sandbox container UUIDs change across reinstalls/updates)
///   always reconnects to existing strokes, cross-page indexes, and AI chats.
/// - Picking a PDF on Android 10+ via SAF (`content://` URIs where no local
///   file path exists) works via single-pass streaming into the library.
/// - Importing identical files from different directories never creates duplicate
///   documents or orphaned notes.
class DocumentLibraryService {
  DocumentLibraryService({
    Future<Directory> Function()? baseDirProvider,
    DatabaseService? database,
  })  : _baseDirProvider = baseDirProvider ?? getApplicationSupportDirectory,
        _db = database ?? DatabaseService.instance;

  static final DocumentLibraryService instance = DocumentLibraryService();
  static const _uuid = Uuid();

  final Future<Directory> Function() _baseDirProvider;
  final DatabaseService _db;

  Future<Directory> _libraryDir() async {
    final base = await _baseDirProvider();
    final dir = Directory(p.join(base.path, 'library'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Streams [file] to compute its SHA-256 hex digest with constant memory
  /// usage even on multi-hundred-MB textbooks.
  Future<String> computeSha256(File file) async {
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString();
  }

  /// Imports a PDF from any byte stream (supports Android `content://` SAF URIs
  /// as well as local files) in a single streaming pass: writes to a temp file
  /// while computing SHA-256, then commits atomically to `library/<sha256>.pdf`.
  Future<ImportedPdf> importFromByteStream({
    required Stream<List<int>> byteStream,
    required String displayTitle,
    required String projectId,
    String? legacySourcePath,
  }) async {
    final libDir = await _libraryDir();
    final tmpFile = File(p.join(libDir.path, 'import_${_uuid.v4()}.tmp'));
    final digestSink = _SingleValueSink<Digest>();
    final hashSink = sha256.startChunkedConversion(digestSink);
    int totalBytes = 0;

    IOSink? fileSink;
    try {
      fileSink = tmpFile.openWrite();
      await for (final chunk in byteStream) {
        if (chunk.isEmpty) continue;
        totalBytes += chunk.length;
        hashSink.add(chunk);
        fileSink.add(chunk);
      }
      await fileSink.flush();
      await fileSink.close();
      fileSink = null;
      hashSink.close();

      if (totalBytes == 0 || digestSink.value == null) {
        throw const FileSystemException('Selected PDF file is empty');
      }

      final hash = digestSink.value!.toString();
      final relativePath = p.posix.join('library', '$hash.pdf');
      final targetPath = p.join(libDir.path, '$hash.pdf');
      final targetFile = File(targetPath);

      final alreadyCopied =
          await targetFile.exists() && await targetFile.length() > 0;
      if (alreadyCopied) {
        await tmpFile.delete();
      } else {
        if (await targetFile.exists()) {
          await targetFile.delete();
        }
        await tmpFile.rename(targetPath);
      }

      final existingByHash = await _db.findDocumentByContentHash(hash);
      final cleanTitle =
          displayTitle.trim().isEmpty ? '$hash.pdf' : displayTitle.trim();
      final record = await _db.upsertDocumentByHash(
        id: _uuid.v4(),
        contentHash: hash,
        title: cleanTitle,
        filePath: targetPath,
        relativePath: relativePath,
        legacySourcePath: legacySourcePath,
        projectId: projectId,
      );

      return ImportedPdf(
        record: record,
        resolvedPath: targetPath,
        existedInLibrary: existingByHash != null,
      );
    } catch (_) {
      try {
        await fileSink?.close();
      } catch (_) {}
      if (await tmpFile.exists()) {
        try {
          await tmpFile.delete();
        } catch (_) {}
      }
      rethrow;
    }
  }

  /// Imports a local file at [sourcePath] into the managed library.
  Future<ImportedPdf> importPdf({
    required String sourcePath,
    required String projectId,
    String? displayTitle,
  }) async {
    final sourceFile = File(sourcePath);
    if (!await sourceFile.exists()) {
      throw FileSystemException('Selected PDF does not exist', sourcePath);
    }
    return importFromByteStream(
      byteStream: sourceFile.openRead(),
      displayTitle: displayTitle ?? p.basename(sourcePath),
      projectId: projectId,
      legacySourcePath: sourcePath,
    );
  }

  /// Resolves a [PdfDocumentRecord] to an existing local file path, preferring
  /// its sandbox-safe [PdfDocumentRecord.relativePath] before falling back to
  /// legacy [PdfDocumentRecord.filePath]. Returns `null` if the file is missing.
  Future<String?> resolveDocumentPath(PdfDocumentRecord record) async {
    final rel = record.relativePath;
    if (rel != null && rel.isNotEmpty) {
      final base = await _baseDirProvider();
      final segments = rel.split('/').where((s) => s.isNotEmpty);
      final candidate = p.joinAll([base.path, ...segments]);
      if (await File(candidate).exists()) {
        return candidate;
      }
    }

    if (record.filePath.isNotEmpty && await File(record.filePath).exists()) {
      return record.filePath;
    }

    return null;
  }
}
