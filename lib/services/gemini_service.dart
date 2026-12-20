import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/ai_mode.dart';
import '../models/memory_item.dart';
import 'memory_service.dart';
import 'secret_storage.dart';

class GeminiConfig {
  static const defaultChatModel = 'gemini-2.5-flash';
  static const defaultEmbeddingModel = 'gemini-embedding-001';
  static const defaultBaseUrl = 'https://generativelanguage.googleapis.com';

  final String apiKey;
  final String chatModel;
  final String embeddingModel;
  final String baseUrl;
  final bool autoSaveQaToMemory;

  const GeminiConfig({
    required this.apiKey,
    this.chatModel = defaultChatModel,
    this.embeddingModel = defaultEmbeddingModel,
    this.baseUrl = defaultBaseUrl,
    this.autoSaveQaToMemory = false,
  });

  bool get isConfigured => apiKey.trim().isNotEmpty;
}

enum GeminiErrorCode {
  notConfigured,
  cancelled,
  timeout,
  network,
  httpError,
}

class GeminiApiException implements Exception {
  final GeminiErrorCode code;
  final String message;
  final int? statusCode;

  const GeminiApiException(
    this.code,
    this.message, {
    this.statusCode,
  });

  @override
  String toString() => message;
}

/// Cooperative cancellation handle for aborting an in-flight [GeminiService.streamChat].
class GeminiCancelToken {
  bool _cancelled = false;
  void Function()? _onCancel;

  bool get isCancelled => _cancelled;

  void _attach(void Function() onCancel) {
    if (_cancelled) {
      onCancel();
    } else {
      _onCancel = onCancel;
    }
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    final cb = _onCancel;
    _onCancel = null;
    cb?.call();
  }
}

class GeminiService {
  GeminiService._();
  static final GeminiService instance = GeminiService._();

  static const _kApiKey = 'gemini_api_key';
  static const _kChatModel = 'gemini_chat_model';
  static const _kBaseUrl = 'gemini_base_url';
  static const _kAutoSaveQa = 'ai_auto_save_qa_memory';

  static const Duration _embedTimeout = Duration(seconds: 15);
  static const Duration _connectTimeout = Duration(seconds: 30);
  static const Duration _chunkIdleTimeout = Duration(seconds: 60);

  SecretStore _secretStore = const PlatformSecretStore();
  http.Client Function() _clientFactory = http.Client.new;

  /// Test-only hook to inject an in-memory [SecretStore] and/or mock HTTP client.
  void configureForTest({
    SecretStore? secretStore,
    http.Client Function()? clientFactory,
  }) {
    if (secretStore != null) _secretStore = secretStore;
    if (clientFactory != null) _clientFactory = clientFactory;
  }

  Future<GeminiConfig> loadConfig() async {
    final prefs = await SharedPreferences.getInstance();
    String? apiKey = await _secretStore.read(_kApiKey);

    // One-time transparent migration from legacy plaintext SharedPreferences.
    if (apiKey == null || apiKey.isEmpty) {
      final legacyKey = prefs.getString(_kApiKey);
      if (legacyKey != null && legacyKey.trim().isNotEmpty) {
        apiKey = legacyKey.trim();
        try {
          await _secretStore.write(_kApiKey, apiKey);
          await prefs.remove(_kApiKey);
        } catch (_) {
          // Keep legacy value only if secure storage is unavailable on host.
        }
      }
    }

    return GeminiConfig(
      apiKey: apiKey ?? '',
      chatModel: prefs.getString(_kChatModel) ?? GeminiConfig.defaultChatModel,
      baseUrl: prefs.getString(_kBaseUrl) ?? GeminiConfig.defaultBaseUrl,
      autoSaveQaToMemory: prefs.getBool(_kAutoSaveQa) ?? false,
    );
  }

  Future<void> saveConfig({
    required String apiKey,
    required String chatModel,
    String? baseUrl,
    bool? autoSaveQaToMemory,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final trimmedKey = apiKey.trim();
    if (trimmedKey.isEmpty) {
      await _secretStore.delete(_kApiKey);
    } else {
      await _secretStore.write(_kApiKey, trimmedKey);
    }
    // Always purge any legacy plaintext copy.
    await prefs.remove(_kApiKey);

    final normalizedModel = chatModel.trim().isEmpty
        ? GeminiConfig.defaultChatModel
        : chatModel.trim();
    await prefs.setString(_kChatModel, normalizedModel);

    if (baseUrl != null && baseUrl.trim().isNotEmpty) {
      await prefs.setString(
        _kBaseUrl,
        baseUrl.trim().replaceAll(RegExp(r'/+$'), ''),
      );
    }
    if (autoSaveQaToMemory != null) {
      await prefs.setBool(_kAutoSaveQa, autoSaveQaToMemory);
    }
  }

  /// Generates a 768-dim Matryoshka text embedding via gemini-embedding-001.
  ///
  /// Returns `null` on offline / timeout / HTTP failures so callers gracefully
  /// fall back to local SQLite FTS5 retrieval instead of failing the request.
  Future<List<double>?> embedText(String text) async {
    final config = await loadConfig();
    if (!config.isConfigured || text.trim().isEmpty) return null;

    final uri = Uri.parse(
      '${config.baseUrl}/v1beta/models/${config.embeddingModel}:embedContent',
    );

    final client = _clientFactory();
    try {
      final response = await client
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json',
              'x-goog-api-key': config.apiKey,
            },
            body: jsonEncode({
              'model': 'models/${config.embeddingModel}',
              'content': {
                'parts': [
                  {'text': text.trim()},
                ],
              },
              'outputDimensionality': 768,
            }),
          )
          .timeout(_embedTimeout);

      if (response.statusCode != 200) {
        return null;
      }

      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      final values = decoded['embedding']?['values'] as List<dynamic>?;
      if (values == null) return null;
      return values.map((e) => (e as num).toDouble()).toList();
    } on TimeoutException {
      return null;
    } on SocketException {
      return null;
    } on http.ClientException {
      return null;
    } on FormatException {
      return null;
    } finally {
      client.close();
    }
  }

  /// Streams an effortless full-screen + cross-page + dual-memory response.
  ///
  /// Throws [GeminiApiException] on configuration, cancellation, network,
  /// timeout, or HTTP errors so callers never treat error text as a real answer.
  Stream<String> streamChat({
    required String userQuestion,
    required AiMode mode,
    required List<ChatMessage> recentHistory,
    String? currentPageText,
    int? currentPageNumber,
    int? totalPages,
    String? docTitle,
    String? projectName,
    Uint8List? pageSnapshotPng,
    CrossPageBundle crossPageContext = const CrossPageBundle(),
    DualMemoryBundle dualMemories = const DualMemoryBundle(),
    GeminiCancelToken? cancelToken,
  }) async* {
    final config = await loadConfig();
    if (!config.isConfigured) {
      throw const GeminiApiException(
        GeminiErrorCode.notConfigured,
        '请先点击右上角设置图标，填入你的 Gemini API Key。',
      );
    }

    if (cancelToken?.isCancelled ?? false) {
      throw const GeminiApiException(
        GeminiErrorCode.cancelled,
        '已取消生成。',
      );
    }

    final systemBuffer = StringBuffer()
      ..writeln('你是 InkMind 的深度伴读与创作 AI，具备“无感看屏 + 全文档跨页联动 + 双层长期记忆”能力。')
      ..writeln(mode.systemInstruction)
      ..writeln(
        '视觉感知规则：用户不需要使用任何套索工具，可以直接在画面上随手画圈、划线、打问号或写草稿。请主动识别截图中的手写标记、圈画重点、公式推导与草图，并将其与整份文档的前后页内容有机串联，给出前后呼应、整体化的回答。',
      );

    if (dualMemories.projectMemories.isNotEmpty) {
      systemBuffer.writeln('\n【当前文档/项目专用记忆】');
      for (int i = 0; i < dualMemories.projectMemories.length; i++) {
        final m = dualMemories.projectMemories[i].chunk;
        systemBuffer.writeln(
          '[项目记忆${i + 1} | ${m.docTitle} 第${m.pageNumber}页]: ${m.content}',
        );
      }
    }

    if (dualMemories.globalMemories.isNotEmpty) {
      systemBuffer.writeln('\n【跨项目统一长期记忆】');
      for (int i = 0; i < dualMemories.globalMemories.length; i++) {
        final m = dualMemories.globalMemories[i].chunk;
        systemBuffer.writeln(
          '[全局记忆${i + 1} | ${m.docTitle} 第${m.pageNumber}页]: ${m.content}',
        );
      }
    }

    final contents = <Map<String, dynamic>>[];

    final tail = recentHistory.length > 6
        ? recentHistory.sublist(recentHistory.length - 6)
        : recentHistory;
    for (final msg in tail) {
      contents.add({
        'role': msg.role == 'model' ? 'model' : 'user',
        'parts': [
          {'text': msg.text},
        ],
      });
    }

    final userParts = <Map<String, dynamic>>[];
    if (pageSnapshotPng != null && pageSnapshotPng.isNotEmpty) {
      userParts.add({
        'inlineData': {
          'mimeType': 'image/png',
          'data': base64Encode(pageSnapshotPng),
        },
      });
    }

    final promptBuffer = StringBuffer();
    if (docTitle != null && currentPageNumber != null) {
      final totalStr =
          (totalPages != null && totalPages > 0) ? '/$totalPages' : '';
      final projStr = projectName != null ? ' | 项目：$projectName' : '';
      promptBuffer
          .writeln('【当前阅读】$docTitle（第 $currentPageNumber$totalStr 页$projStr）');
    }

    if (currentPageText != null && currentPageText.trim().isNotEmpty) {
      final clipped = currentPageText.length > 3500
          ? '${currentPageText.substring(0, 3500)}...(已截断)'
          : currentPageText;
      promptBuffer.writeln('【当前页文本】\n$clipped\n');
    }

    if (crossPageContext.adjacentPages.isNotEmpty) {
      promptBuffer.writeln('【相邻页连续上下文】');
      for (final entry in crossPageContext.adjacentPages.entries) {
        promptBuffer.writeln('- 第 ${entry.key} 页：${entry.value}');
      }
      promptBuffer.writeln();
    }

    if (crossPageContext.relatedPages.isNotEmpty) {
      promptBuffer.writeln('【本文档其他相关页（跨页联动）】');
      for (final page in crossPageContext.relatedPages) {
        final snippet = page.text.length > 700
            ? '${page.text.substring(0, 700)}...'
            : page.text;
        promptBuffer.writeln('- 第 ${page.pageNumber} 页：$snippet');
      }
      promptBuffer.writeln();
    }

    promptBuffer.writeln('【用户提问】\n$userQuestion');

    userParts.add({'text': promptBuffer.toString()});
    contents.add({
      'role': 'user',
      'parts': userParts,
    });

    final uri = Uri.parse(
      '${config.baseUrl}/v1beta/models/${config.chatModel}:streamGenerateContent?alt=sse',
    );

    final request = http.Request('POST', uri)
      ..headers.addAll({
        'Content-Type': 'application/json',
        'x-goog-api-key': config.apiKey,
      })
      ..body = jsonEncode({
        'systemInstruction': {
          'parts': [
            {'text': systemBuffer.toString()},
          ],
        },
        'contents': contents,
      });

    final client = _clientFactory();
    cancelToken?._attach(client.close);

    try {
      final streamed = await client.send(request).timeout(_connectTimeout);
      if (streamed.statusCode != 200) {
        final errBody = await streamed.stream
            .bytesToString()
            .timeout(_connectTimeout, onTimeout: () => '');
        throw GeminiApiException(
          GeminiErrorCode.httpError,
          '请求失败 (${streamed.statusCode})：$errBody',
          statusCode: streamed.statusCode,
        );
      }

      final lineStream = streamed.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .timeout(_chunkIdleTimeout);

      await for (final line in lineStream) {
        if (cancelToken?.isCancelled ?? false) {
          throw const GeminiApiException(
            GeminiErrorCode.cancelled,
            '已取消生成。',
          );
        }
        if (!line.startsWith('data:')) continue;
        final payload = line.substring(5).trim();
        if (payload.isEmpty || payload == '[DONE]') continue;

        try {
          final jsonMap = jsonDecode(payload) as Map<String, dynamic>;
          final candidates = jsonMap['candidates'] as List<dynamic>?;
          if (candidates == null || candidates.isEmpty) continue;
          final parts =
              candidates.first['content']?['parts'] as List<dynamic>?;
          if (parts == null) continue;
          for (final part in parts) {
            final text = part['text'] as String?;
            if (text != null && text.isNotEmpty) {
              yield text;
            }
          }
        } catch (_) {
          // Ignore partial or heartbeat SSE chunks.
        }
      }
    } on GeminiApiException {
      rethrow;
    } on TimeoutException {
      throw const GeminiApiException(
        GeminiErrorCode.timeout,
        '请求超时，请检查网络连接或 API 代理地址。',
      );
    } on SocketException catch (e) {
      if (cancelToken?.isCancelled ?? false) {
        throw const GeminiApiException(
          GeminiErrorCode.cancelled,
          '已取消生成。',
        );
      }
      throw GeminiApiException(
        GeminiErrorCode.network,
        '网络连接失败：${e.message}',
      );
    } on http.ClientException catch (e) {
      if (cancelToken?.isCancelled ?? false) {
        throw const GeminiApiException(
          GeminiErrorCode.cancelled,
          '已取消生成。',
        );
      }
      throw GeminiApiException(
        GeminiErrorCode.network,
        '网络请求异常：${e.message}',
      );
    } finally {
      client.close();
    }
  }
}
