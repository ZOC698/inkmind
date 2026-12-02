import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/ai_mode.dart';
import '../models/memory_item.dart';
import 'memory_service.dart';

class GeminiConfig {
  final String apiKey;
  final String chatModel;
  final String embeddingModel;
  final String baseUrl;

  const GeminiConfig({
    required this.apiKey,
    this.chatModel = 'gemini-2.5-flash',
    this.embeddingModel = 'gemini-embedding-001',
    this.baseUrl = 'https://generativelanguage.googleapis.com',
  });

  bool get isConfigured => apiKey.trim().isNotEmpty;
}

class GeminiService {
  GeminiService._();
  static final GeminiService instance = GeminiService._();

  static const _kApiKey = 'gemini_api_key';
  static const _kChatModel = 'gemini_chat_model';
  static const _kBaseUrl = 'gemini_base_url';

  Future<GeminiConfig> loadConfig() async {
    final prefs = await SharedPreferences.getInstance();
    return GeminiConfig(
      apiKey: prefs.getString(_kApiKey) ?? '',
      chatModel: prefs.getString(_kChatModel) ?? 'gemini-2.5-flash',
      baseUrl: prefs.getString(_kBaseUrl) ??
          'https://generativelanguage.googleapis.com',
    );
  }

  Future<void> saveConfig({
    required String apiKey,
    required String chatModel,
    String? baseUrl,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kApiKey, apiKey.trim());
    await prefs.setString(_kChatModel, chatModel.trim());
    if (baseUrl != null && baseUrl.trim().isNotEmpty) {
      await prefs.setString(
        _kBaseUrl,
        baseUrl.trim().replaceAll(RegExp(r'/+$'), ''),
      );
    }
  }

  /// Generates a 768-dim Matryoshka text embedding via gemini-embedding-001.
  Future<List<double>?> embedText(String text) async {
    final config = await loadConfig();
    if (!config.isConfigured || text.trim().isEmpty) return null;

    final uri = Uri.parse(
      '${config.baseUrl}/v1beta/models/${config.embeddingModel}:embedContent',
    );

    final response = await http.post(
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
    );

    if (response.statusCode != 200) {
      return null;
    }

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    final values = decoded['embedding']?['values'] as List<dynamic>?;
    if (values == null) return null;
    return values.map((e) => (e as num).toDouble()).toList();
  }

  /// Streams an effortless full-screen + cross-page + dual-memory response.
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
  }) async* {
    final config = await loadConfig();
    if (!config.isConfigured) {
      yield '请先点击右上角设置图标，填入你的 Gemini API Key。';
      return;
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
      final totalStr = (totalPages != null && totalPages > 0) ? '/$totalPages' : '';
      final projStr = projectName != null ? ' | 项目：$projectName' : '';
      promptBuffer.writeln('【当前阅读】$docTitle（第 $currentPageNumber$totalStr 页$projStr）');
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

    final client = http.Client();
    try {
      final streamed = await client.send(request);
      if (streamed.statusCode != 200) {
        final errBody = await streamed.stream.bytesToString();
        yield '请求失败 (${streamed.statusCode})：$errBody';
        return;
      }

      await for (final line in streamed.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())) {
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
          // Ignore partial or heartbeat SSE chunks
        }
      }
    } finally {
      client.close();
    }
  }
}
