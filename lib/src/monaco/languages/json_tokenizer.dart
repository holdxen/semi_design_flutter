// JSON / JSONC tokenizer.
//
// Port of the JSON tokenizer registered by Monaco's JSON language feature
// (`monaco-editor/src/languages/features/json/tokenization.ts`,
// `createTokenizationSupport(true)`; the `json` mode enables comments, so
// JSONC comments are tokenized). Token vocabularies and the key/value decision
// follow that source:
//
//   delimiter.bracket  `{` `}`      delimiter.array  `[` `]`
//   delimiter.colon    `:`          delimiter.comma  `,`
//   keyword            true/false/null
//   string.key         object property names (including quotes)
//   string.value       string values (including quotes)
//   number             numeric literals
//   comment.line       // ...       comment.block    /* ... */
//
// State carried across lines: the parent stack (object vs array) and
// `lastWasColon` (for key vs value), plus the multi-line block comment and
// string states. Strings cannot legally span lines in JSON, but JSONC's
// scanner reports an `UnexpectedEndOfString` scan error and the upstream
// tokenizer continues on the next line: the continuation line re-enters the
// string scanner with the *carried* `lastWasColon`/parents, so a value string
// that started after a colon continues as `string.key` in an object (the
// upstream scanner sets `lastWasColon = false` when it scans the string
// token) and as `string.value` inside an array. We reproduce that recovery
// exactly.

import '../language/tokenization/tokenization_types.dart';

/// Whether the current JSON container is an object or an array.
enum JsonParent { object, array }

/// Immutable state carried between JSON lines.
class JsonTokenizerState extends TokenizerState {
  const JsonTokenizerState({
    this.parents = const <JsonParent>[],
    this.lastWasColon = false,
    this.inBlockComment = false,
    this.inString = false,
  });

  /// Open containers from outermost to innermost.
  final List<JsonParent> parents;

  /// Whether the last significant token was `:` (so a following string is a
  /// value rather than a property name).
  final bool lastWasColon;

  /// Inside a `/* ... */` block comment that started on an earlier line.
  final bool inBlockComment;

  /// Inside a string that started on an earlier line.
  final bool inString;

  bool get inArray => parents.isNotEmpty && parents.last == JsonParent.array;

  JsonTokenizerState copyWith({
    List<JsonParent>? parents,
    bool? lastWasColon,
    bool? inBlockComment,
    bool? inString,
  }) {
    return JsonTokenizerState(
      parents: parents ?? this.parents,
      lastWasColon: lastWasColon ?? this.lastWasColon,
      inBlockComment: inBlockComment ?? this.inBlockComment,
      inString: inString ?? this.inString,
    );
  }

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) {
    if (other is! JsonTokenizerState) return false;
    if (other.lastWasColon != lastWasColon ||
        other.inBlockComment != inBlockComment ||
        other.inString != inString ||
        other.parents.length != parents.length) {
      return false;
    }
    for (int i = 0; i < parents.length; i++) {
      if (other.parents[i] != parents[i]) return false;
    }
    return true;
  }

  @override
  bool operator ==(Object other) =>
      other is JsonTokenizerState && equals(other);

  @override
  int get hashCode => Object.hash(
    Object.hashAll(parents),
    lastWasColon,
    inBlockComment,
    inString,
  );

  @override
  String toString() =>
      'JsonTokenizerState(parents: ${parents.map((JsonParent p) => p.name).toList()}, '
      'lastWasColon: $lastWasColon, inBlockComment: $inBlockComment, '
      'inString: $inString)';
}

/// JSON/JSONC tokenizer matching Monaco's JSON language feature.
class JsonTokenizer extends StatefulTokenizationSupport<JsonTokenizerState> {
  const JsonTokenizer({this.languageId = 'json'});

  @override
  final String languageId;

  @override
  String get tokenPostfix => 'json';

  @override
  JsonTokenizerState get initialState => const JsonTokenizerState();

  static final RegExp _numberPattern = RegExp(
    r'-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?',
  );
  static const Set<String> _keywords = <String>{'true', 'false', 'null'};

  @override
  TokenizationLineResult tokenizeLineWithState(
    String line,
    JsonTokenizerState state,
  ) {
    final TokenLineBuilder builder = TokenLineBuilder(
      line: line,
      defaultPostfix: tokenPostfix,
      // The upstream JSON tokenizer pushes one token per scanner result and
      // does not merge adjacent same-scope tokens (`}}` is two tokens).
      mergeAdjacent: false,
    );
    final int length = line.length;
    int i = 0;
    final List<JsonParent> parents = List<JsonParent>.of(state.parents);
    bool lastWasColon = state.lastWasColon;
    bool inBlockComment = state.inBlockComment;
    bool inString = state.inString;

    bool inArray() => parents.isNotEmpty && parents.last == JsonParent.array;

    while (i < length) {
      // Continue a block comment from a previous line.
      if (inBlockComment) {
        final int close = line.indexOf('*/', i);
        if (close < 0) {
          builder.add(i, length, 'comment.block');
          i = length;
          break;
        }
        builder.add(i, close + 2, 'comment.block');
        i = close + 2;
        inBlockComment = false;
        continue;
      }

      // Continue a string from a previous line.
      if (inString) {
        // The continuation re-enters the scanner with the carried state:
        // upstream sets `lastWasColon = false` while scanning the string on
        // the previous line, so a value string in an object continues as
        // `string.key`, while strings in arrays stay `string.value`.
        final String type = lastWasColon || inArray()
            ? 'string.value'
            : 'string.key';
        final ({int end, bool closed}) scan = _scanString(
          line,
          i,
          openQuotePending: false,
        );
        builder.add(i, scan.end, type);
        i = scan.end;
        if (scan.closed) {
          inString = false;
          lastWasColon = false;
        }
        continue;
      }

      final String char = line[i];

      // Whitespace and other unrecognized characters are unscoped; advancing
      // one character at a time is fine because the builder fills gaps with
      // one merged text token.
      if (char == ' ' || char == '\t' || char == '\r' || char == '\f') {
        i++;
        continue;
      }

      // Comments (JSONC: the json mode registers supportComments = true).
      if (char == '/' && i + 1 < length) {
        final String next = line[i + 1];
        if (next == '/') {
          builder.add(i, length, 'comment.line');
          i = length;
          break;
        }
        if (next == '*') {
          final int close = line.indexOf('*/', i + 2);
          if (close < 0) {
            builder.add(i, length, 'comment.block');
            inBlockComment = true;
            i = length;
            break;
          }
          builder.add(i, close + 2, 'comment.block');
          i = close + 2;
          continue;
        }
      }

      switch (char) {
        case '"':
          final String type = lastWasColon || inArray()
              ? 'string.value'
              : 'string.key';
          final ({int end, bool closed}) scan = _scanString(
            line,
            i,
            openQuotePending: true,
          );
          builder.add(i, scan.end, type);
          i = scan.end;
          lastWasColon = false;
          if (!scan.closed) {
            inString = true;
          }
          continue;
        case '{':
          parents.add(JsonParent.object);
          lastWasColon = false;
          builder.add(i, i + 1, 'delimiter.bracket');
          i++;
          continue;
        case '}':
          if (parents.isNotEmpty) parents.removeLast();
          lastWasColon = false;
          builder.add(i, i + 1, 'delimiter.bracket');
          i++;
          continue;
        case '[':
          parents.add(JsonParent.array);
          lastWasColon = false;
          builder.add(i, i + 1, 'delimiter.array');
          i++;
          continue;
        case ']':
          if (parents.isNotEmpty) parents.removeLast();
          lastWasColon = false;
          builder.add(i, i + 1, 'delimiter.array');
          i++;
          continue;
        case ':':
          lastWasColon = true;
          builder.add(i, i + 1, 'delimiter.colon');
          i++;
          continue;
        case ',':
          lastWasColon = false;
          builder.add(i, i + 1, 'delimiter.comma');
          i++;
          continue;
      }

      // Keywords: true / false / null, only as whole words.
      if (_isIdentifierStart(char)) {
        int end = i + 1;
        while (end < length && _isIdentifierPart(line[end])) {
          end++;
        }
        final String word = line.substring(i, end);
        if (_keywords.contains(word)) {
          builder.add(i, end, 'keyword');
          i = end;
          lastWasColon = false;
          continue;
        }
        // Unknown words are unscoped text (upstream's scanner produces a
        // Trivia/Unknown token without a JSON scope).
        i = end;
        continue;
      }

      // Numbers; a lone `-` or malformed literal falls through to text.
      if (char == '-' || _isDigit(char)) {
        final Match? match = _numberPattern.matchAsPrefix(line, i);
        if (match != null) {
          builder.add(i, match.end, 'number');
          i = match.end;
          lastWasColon = false;
          continue;
        }
      }

      i++;
    }

    final JsonTokenizerState endState = JsonTokenizerState(
      parents: List<JsonParent>.unmodifiable(parents),
      lastWasColon: lastWasColon,
      inBlockComment: inBlockComment,
      inString: inString,
    );
    return TokenizationLineResult(tokens: builder.build(), endState: endState);
  }

  /// Scans a JSON string starting at [start].
  ///
  /// When [openQuotePending] is true, `line[start]` is the opening `"`; when
  /// false, the string continues from the previous line and [start] is its
  /// first content character. Returns the index just past the closing quote
  /// (or the line length when unterminated) and whether it closed.
  static ({int end, bool closed}) _scanString(
    String line,
    int start, {
    required bool openQuotePending,
  }) {
    int i = openQuotePending ? start + 1 : start;
    final int length = line.length;
    while (i < length) {
      final String char = line[i];
      if (char == '\\') {
        i += 2;
        continue;
      }
      if (char == '"') {
        return (end: i + 1, closed: true);
      }
      i++;
    }
    return (end: length, closed: false);
  }

  static bool _isDigit(String char) {
    final int code = char.codeUnitAt(0);
    return code >= 0x30 && code <= 0x39;
  }

  static bool _isIdentifierStart(String char) {
    final int code = char.codeUnitAt(0);
    return (code >= 0x41 && code <= 0x5A) ||
        (code >= 0x61 && code <= 0x7A) ||
        code == 0x5F ||
        code == 0x24;
  }

  static bool _isIdentifierPart(String char) {
    return _isIdentifierStart(char) || _isDigit(char);
  }
}
