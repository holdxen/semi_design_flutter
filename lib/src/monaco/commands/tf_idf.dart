// TF-IDF ranking for the command palette's "similar commands" tier.
//
// Port of `src/vs/base/common/tfIdf.ts`. Upstream uses it in
// `src/vs/platform/quickinput/browser/commandsQuickAccess.ts`
// (`AbstractCommandsQuickAccessProvider`): for filters of at least 3 characters
// that do not match a command label/alias/id directly, the provider computes
// TF-IDF similarities, keeps the normalized scores above `0.5`, adds at most
// `5` results and labels them with the `similar commands` separator.
//
// Differences from upstream (documented, not silent):
//  * The term splitter mirrors upstream's `/\b\p{Letter}[\p{Letter}\d]{2,}\b/`
//    rule but Dart's `RegExp` does not implement Unicode property escapes,
//    so a manual code-unit scan classifies letters/digits (ASCII, Latin-1 and
//    CJK ideographs). Runs are lower-cased and camel-case parts are split like
//    upstream.
//
// Pure Dart: no Flutter dependency.

import 'dart:math' as math;

/// One command document indexed by the calculator.
class TfIdfDocument {
  const TfIdfDocument({required this.key, required this.textChunks});

  /// Stable document identity (the command id upstream).
  final String key;

  /// Text chunks; a document's score is the best chunk score.
  final List<String> textChunks;
}

/// Unbounded similarity score for one document.
class TfIdfScore {
  const TfIdfScore(this.key, this.score);

  final String key;
  final double score;
}

/// Similarity score normalized into `[0, 1]`.
class NormalizedTfIdfScore {
  const NormalizedTfIdfScore(this.key, this.score);

  final String key;
  final double score;
}

class _ChunkEntry {
  const _ChunkEntry(this.termFrequencies);

  final Map<String, int> termFrequencies;
}

/// Implementation of TF-IDF for documents made of one or more text chunks.
class TfIdfCalculator {
  final Map<String, List<_ChunkEntry>> _documents =
      <String, List<_ChunkEntry>>{};
  final Map<String, int> _chunkOccurrences = <String, int>{};
  int _chunkCount = 0;

  /// Replaces the indexed documents with [documents].
  TfIdfCalculator updateDocuments(List<TfIdfDocument> documents) {
    for (final TfIdfDocument document in documents) {
      deleteDocument(document.key);
    }
    for (final TfIdfDocument document in documents) {
      final List<_ChunkEntry> chunks = <_ChunkEntry>[];
      for (final String text in document.textChunks) {
        final Map<String, int> termFrequencies = termFrequenciesOf(text);
        for (final String term in termFrequencies.keys) {
          _chunkOccurrences[term] = (_chunkOccurrences[term] ?? 0) + 1;
        }
        chunks.add(_ChunkEntry(termFrequencies));
      }
      _chunkCount += chunks.length;
      _documents[document.key] = chunks;
    }
    return this;
  }

  /// Removes [key] from the index; no-op when absent.
  void deleteDocument(String key) {
    final List<_ChunkEntry>? chunks = _documents.remove(key);
    if (chunks == null) return;
    _chunkCount -= chunks.length;
    for (final _ChunkEntry chunk in chunks) {
      for (final String term in chunk.termFrequencies.keys) {
        final int? current = _chunkOccurrences[term];
        if (current == null) continue;
        final int next = current - 1;
        if (next <= 0) {
          _chunkOccurrences.remove(term);
        } else {
          _chunkOccurrences[term] = next;
        }
      }
    }
  }

  /// Scores every document against [query]; documents with score `0` are
  /// omitted, mirroring upstream `calculateScores`.
  List<TfIdfScore> calculateScores(String query) {
    final Map<String, double> embedding = _computeEmbedding(query);
    final Map<String, double> idfCache = <String, double>{};
    final List<TfIdfScore> scores = <TfIdfScore>[];
    for (final MapEntry<String, List<_ChunkEntry>> document
        in _documents.entries) {
      for (final _ChunkEntry chunk in document.value) {
        final double score = _computeSimilarityScore(
          chunk,
          embedding,
          idfCache,
        );
        if (score > 0) {
          scores.add(TfIdfScore(document.key, score));
        }
      }
    }
    return scores;
  }

  double _computeSimilarityScore(
    _ChunkEntry chunk,
    Map<String, double> queryEmbedding,
    Map<String, double> idfCache,
  ) {
    double sum = 0;
    for (final MapEntry<String, double> term in queryEmbedding.entries) {
      final int? chunkTf = chunk.termFrequencies[term.key];
      if (chunkTf == null) continue;
      double? chunkIdf = idfCache[term.key];
      if (chunkIdf == null) {
        chunkIdf = _computeIdf(term.key);
        idfCache[term.key] = chunkIdf;
      }
      final double chunkTfidf = chunkTf * chunkIdf;
      sum += chunkTfidf * term.value;
    }
    return sum;
  }

  Map<String, double> _computeEmbedding(String input) {
    return _computeTfidf(termFrequenciesOf(input));
  }

  double _computeIdf(String term) {
    final int chunkOccurrences = _chunkOccurrences[term] ?? 0;
    if (chunkOccurrences <= 0) return 0;
    return _log((_chunkCount + 1) / chunkOccurrences);
  }

  Map<String, double> _computeTfidf(Map<String, int> termFrequencies) {
    final Map<String, double> embedding = <String, double>{};
    for (final MapEntry<String, int> term in termFrequencies.entries) {
      final double idf = _computeIdf(term.key);
      if (idf > 0) embedding[term.key] = term.value * idf;
    }
    return embedding;
  }

  static double _log(double value) =>
      value <= 0 ? 0 : (value == 1 ? 0 : math.log(value));

  /// Counts term occurrences in [input] (upstream `termFrequencies`).
  static Map<String, int> termFrequenciesOf(String input) {
    final Map<String, int> map = <String, int>{};
    for (final String term in splitTerms(input)) {
      map[term] = (map[term] ?? 0) + 1;
    }
    return map;
  }

  /// Splits [input] into lower-cased terms of at least 3 letters/digits that
  /// start with a letter, plus their camel-case parts.
  static List<String> splitTerms(String input) {
    final List<String> terms = <String>[];
    final StringBuffer run = StringBuffer();
    void flush() {
      if (run.isEmpty) return;
      final String word = run.toString();
      run.clear();
      if (word.length < 3) return;
      if (!_isLetter(word.codeUnitAt(0))) return;
      terms.add(word.toLowerCase());
      final List<String> camelParts = _camelParts(word);
      if (camelParts.length > 1) {
        for (final String part in camelParts) {
          if (part.length > 2 && _isLetter(part.codeUnitAt(0))) {
            terms.add(part.toLowerCase());
          }
        }
      }
    }

    for (int i = 0; i < input.length; i++) {
      final int code = input.codeUnitAt(i);
      if (_isLetter(code) || _isDigit(code)) {
        run.writeCharCode(code);
      } else {
        flush();
      }
    }
    flush();
    return terms;
  }

  static List<String> _camelParts(String word) {
    // `word.replace(/([a-z])([A-Z])/g, '$1 $2').split(/\s+/g)`
    final List<String> parts = <String>[];
    final StringBuffer buffer = StringBuffer();
    for (int i = 0; i < word.length; i++) {
      final int code = word.codeUnitAt(i);
      buffer.writeCharCode(code);
      final bool nextIsUpper =
          i + 1 < word.length && _isUpper(word.codeUnitAt(i + 1));
      if (_isLower(code) && nextIsUpper) {
        parts.add(buffer.toString());
        buffer.clear();
      }
    }
    if (buffer.isNotEmpty) parts.add(buffer.toString());
    return parts;
  }

  static bool _isLower(int code) => code >= 0x61 && code <= 0x7A;
  static bool _isUpper(int code) => code >= 0x41 && code <= 0x5A;
  static bool _isDigit(int code) => code >= 0x30 && code <= 0x39;

  static bool _isLetter(int code) =>
      _isLower(code) ||
      _isUpper(code) ||
      (code >= 0x00C0 && code <= 0x024F) || // Latin-1 supplement / extended
      (code >= 0x4E00 && code <= 0x9FFF); // CJK unified ideographs
}

/// Normalizes scores into `[0, 1]` and sorts descending, mirroring upstream
/// `normalizeTfIdfScores`.
List<NormalizedTfIdfScore> normalizeTfIdfScores(List<TfIdfScore> scores) {
  final List<NormalizedTfIdfScore> result = <NormalizedTfIdfScore>[
    for (final TfIdfScore score in scores)
      NormalizedTfIdfScore(score.key, score.score),
  ];
  result.sort(
    (NormalizedTfIdfScore a, NormalizedTfIdfScore b) =>
        b.score.compareTo(a.score),
  );
  final double max = result.isEmpty ? 0 : result.first.score;
  if (max > 0) {
    for (int i = 0; i < result.length; i++) {
      result[i] = NormalizedTfIdfScore(
        result[i].key,
        result[i].score / max,
      );
    }
  }
  return result;
}
