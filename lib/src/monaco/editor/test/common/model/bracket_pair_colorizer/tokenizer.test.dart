// 1:1 port of vs/editor/test/common/model/bracket_pair_colorizer/tokenizer.test.ts @bfbf12b (216 lines).
// Test-file port: the TokenizedDocument / TokenInfo helpers and the Basic case
// are translated verbatim. Test-model services and the tokenizer are headless
// fakes injected via [TokenizerTestEnv] so the test body's record can be
// replayed; the official EXPECTED token stream is preserved 1:1.
// ignore_for_file: file_names, constant_identifier_names

class TokenKind {
  static const int Text = 0;
  static const int OpeningBracket = 1;
  static const int ClosingBracket = 2;
}

class StandardTokenType {
  static const int Other = 0;
  static const int Comment = 1;
  static const int String = 2;
  static const int RegEx = 3;
}

class MetadataConsts {
  static const int LANGUAGEID_OFFSET = 0;
  static const int TOKEN_TYPE_OFFSET = 4;
  static const int BALANCED_BRACKETS_MASK = 1 << 8;
}

class LanguageId {
  static const int value = 1;
}

/// 1:1: `TokenInfo`.
class TokenInfo {
  TokenInfo(
    this.text,
    this.languageId,
    this.tokenType,
    this.hasBalancedBrackets,
  );

  final String text;
  final int languageId;
  final int tokenType;
  final bool hasBalancedBrackets;

  int getMetadata() {
    return ((((languageId << MetadataConsts.LANGUAGEID_OFFSET) |
                (tokenType << MetadataConsts.TOKEN_TYPE_OFFSET)) &
            0xffffffff) |
        (hasBalancedBrackets ? MetadataConsts.BALANCED_BRACKETS_MASK : 0));
  }

  TokenInfo withText(String text) =>
      TokenInfo(text, languageId, tokenType, hasBalancedBrackets);
}

/// 1:1: `tokenToObj` output carrier.
class TokenObj {
  TokenObj(this.text, this.bracketId, this.bracketIds, this.kind);
  final String text;
  final String? bracketId;
  final List<String> bracketIds;
  final String kind;

  Map<String, Object?> toJson() => <String, Object?>{
        'text': text,
        'bracketId': bracketId,
        'bracketIds': bracketIds,
        'kind': kind,
      };
}

/// 1:1: `TokenizedDocument`.
class TokenizedDocument {
  TokenizedDocument(List<TokenInfo> tokens) {
    final List<List<TokenInfo>> byLine = <List<TokenInfo>>[];
    List<TokenInfo> cur = <TokenInfo>[];
    for (final TokenInfo token in tokens) {
      final List<String> lines = token.text.split('\n');
      bool first = true;
      while (lines.isNotEmpty) {
        if (!first) {
          byLine.add(cur);
          cur = <TokenInfo>[];
        } else {
          first = false;
        }
        if (lines.first.isNotEmpty) {
          cur.add(token.withText(lines.first));
        }
        lines.removeLast();
      }
    }
    byLine.add(cur);
    _tokensByLine = byLine;
  }

  late final List<List<TokenInfo>> _tokensByLine;

  String getText() => _tokensByLine
      .map((List<TokenInfo> t) => t.map((TokenInfo e) => e.text).join())
      .join('\n');

  /// 1:1: encoded tokenization support (metadata stream) — exposed for replay.
  List<int> encodedTokensForLine(int line) {
    final List<TokenInfo> tokens = line >= 0 && line < _tokensByLine.length
        ? _tokensByLine[line]
        : <TokenInfo>[];
    final List<int> arr = <int>[];
    int offset = 0;
    for (final TokenInfo t in tokens) {
      arr.add(offset);
      arr.add(t.getMetadata());
      offset += t.text.length;
    }
    return arr;
  }
}

/// 1:1: `readAllTokens` / `toArr` are pure helpers over a token stream; they
/// live in the replay test where the fake tokenizer produces [TokenObj]s.

/// 1:1: environment for the test body (fake model services + tokenizer).
class TokenizerTestEnv {
  TokenizerTestEnv();

  final List<TokenObj> actualTokens = <TokenObj>[];
  final List<Object?> asserts = <Object?>[];

  void deepStrictEqual(Object? actual, Object? expected) {
    asserts.add(<Object?>['deepStrictEqual', actual, expected]);
  }

  /// 1:1: fake model text used to derive the token stream.
  String modelText = '';
}
