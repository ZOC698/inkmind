/// CJK-aware tokenizer used to build and query the FTS5 indexes.
///
/// SQLite's `unicode61` tokenizer treats an entire run of Chinese characters
/// as a single token, so a query like "正交矩阵" never matches a page that
/// contains "设 Q 为正交矩阵". Instead of relying on a tokenizer that may not be
/// compiled into every SQLite build, we pre-tokenize text in Dart:
///
/// * CJK runs  -> overlapping bigrams ("正交矩阵" -> "正交 交矩 矩阵");
///   a single isolated CJK character is kept as a unigram.
/// * Latin / digits -> lower-cased words.
///
/// The resulting space-separated string is stored in the FTS table, where
/// `unicode61` simply splits on spaces again.
class SearchTokenizer {
  SearchTokenizer._();

  static final RegExp _cjk = RegExp(
    r'[\u3400-\u4DBF\u4E00-\u9FFF\uF900-\uFAFF\u3040-\u30FF\uAC00-\uD7AF]',
  );
  static final RegExp _word = RegExp(r'[A-Za-z0-9\u00C0-\u024F]');

  /// High-frequency conversational bigrams that carry no topical signal.
  static const Set<String> _queryStopBigrams = {
    '这个', '那个', '什么', '怎么', '为什', '么是', '如何', '一下', '请问', '可以',
    '是不', '不是', '我们', '你们', '他们', '一个', '这里', '那里', '这道', '道题',
    '帮我', '告诉', '诉我', '解释', '一些', '这样', '那样', '么做', '么证', '么理',
  };

  /// Tokenizes [text] into a list of index tokens (order preserved).
  static List<String> tokenize(String text) {
    final tokens = <String>[];
    final cjkRun = StringBuffer();
    final wordRun = StringBuffer();

    void flushCjk() {
      if (cjkRun.isEmpty) return;
      final run = cjkRun.toString();
      final chars = run.runes.map(String.fromCharCode).toList();
      if (chars.length == 1) {
        tokens.add(chars.first);
      } else {
        for (int i = 0; i < chars.length - 1; i++) {
          tokens.add('${chars[i]}${chars[i + 1]}');
        }
      }
      cjkRun.clear();
    }

    void flushWord() {
      if (wordRun.isEmpty) return;
      tokens.add(wordRun.toString().toLowerCase());
      wordRun.clear();
    }

    for (final rune in text.runes) {
      final ch = String.fromCharCode(rune);
      if (_cjk.hasMatch(ch)) {
        flushWord();
        cjkRun.write(ch);
      } else if (_word.hasMatch(ch)) {
        flushCjk();
        wordRun.write(ch);
      } else {
        flushCjk();
        flushWord();
      }
    }
    flushCjk();
    flushWord();
    return tokens;
  }

  /// Text to store in an FTS5 column.
  static String toIndexText(String text) => tokenize(text).join(' ');

  /// Builds a safe FTS5 MATCH expression (OR of quoted unique tokens), or
  /// `null` when the query has no usable tokens.
  static String? toMatchQuery(String query, {int maxTokens = 24}) {
    final unique = <String>[];
    final seen = <String>{};
    for (final t in tokenize(query)) {
      final isLatin = _word.hasMatch(t[0]);
      if (isLatin && t.length < 2) continue;
      if (_queryStopBigrams.contains(t)) continue;
      if (seen.add(t)) unique.add(t);
      if (unique.length >= maxTokens) break;
    }
    if (unique.isEmpty) return null;
    // Double quotes make each token a literal phrase, so FTS5 operators or
    // punctuation inside user input can never break the query syntax.
    return unique.map((t) => '"${t.replaceAll('"', '""')}"').join(' OR ');
  }
}
