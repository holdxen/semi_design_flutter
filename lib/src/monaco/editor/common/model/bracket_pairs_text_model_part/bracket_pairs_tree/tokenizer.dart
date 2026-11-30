// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/model/bracketPairsTextModelPart/
// bracketPairsTree/tokenizer.ts (396 lines). Translated 1:1. Do not refactor.
// `Token.astNode` is `BracketAstNode | TextAstNode | undefined` in the source
// (both extend BaseAstNode) -> [AstNode?]. JS stateful `regexp.lastIndex/exec`
// scans become `RegExp.firstMatch`/`allMatches` (the source always resets
// `lastIndex = 0` before scanning). `brackets.regExpGlobal` is a precompiled
// `RegExp` in the Dart brackets.dart port.
// ---------------------------------------------------------------------------

import '../../../../../base/common/errors.dart' show NotSupportedError;
import '../../../core/text/text_length.dart' show TextLength;
import '../../../encoded_token_attributes.dart'
    show StandardTokenType, TokenMetadata;
import '../../../tokens/line_tokens.dart' show IViewLineTokens;
import './ast.dart' show AstNode, TextAstNode;
import './brackets.dart' show BracketTokens, LanguageAgnosticBracketTokens;
import './length.dart'
    show
        Length,
        lengthAdd,
        lengthDiff,
        lengthGetColumnCountIfZeroLineCount,
        lengthToObj,
        lengthZero,
        toLength;
import '../../bracketPairsTextModelPart/bracketPairsTree/small_immutable_set.dart' show SmallImmutableSet;

/// 1:1: `export interface Tokenizer`.
abstract class Tokenizer {
  Length get offset;

  Length get length;

  Token? read();

  Token? peek();

  void skip(Length length);

  String getText();
}

/// 1:1: `const enum TokenKind`
class TokenKind {
  static const int Text = 0;
  static const int OpeningBracket = 1;
  static const int ClosingBracket = 2;
}

/// 1:1: `export type OpeningBracketId = number`.
typedef OpeningBracketId = int;

/// 1:1: `export class Token`.
class Token {
  Token(this.length, this.kind, this.bracketId, this.bracketIds,
      [this.astNode]);

  final Length length;

  final int kind;

  /// If this token is an opening bracket, this is the id of the opening
  /// bracket. If this token is a closing bracket, this is the id of the first
  /// opening bracket that is closed by this bracket. Otherwise, it is -1.
  final OpeningBracketId bracketId;

  /// If this token is an opening bracket, this just contains `bracketId`.
  /// If this token is a closing bracket, this lists all opening bracket ids,
  /// that it closes. Otherwise, it is empty.
  final SmallImmutableSet<OpeningBracketId> bracketIds;

  final AstNode? astNode;
}

/// 1:1: `export interface ITokenizerSource` (the nested `tokenization`
/// object is carried by [ITokenizerTokenization]).
abstract class ITokenizerSource {
  String getValue();

  int getLineCount();

  int getLineLength(int lineNumber);

  ITokenizerTokenization get tokenization;
}

/// 1:1: the nested `tokenization: { getLineTokens(lineNumber) }` contract.
abstract class ITokenizerTokenization {
  IViewLineTokens getLineTokens(int lineNumber);
}

/// 1:1: `export class TextBufferTokenizer`.
class TextBufferTokenizer implements Tokenizer {
  TextBufferTokenizer(this.textModel, this.bracketTokens) {
    _reader = NonPeekableTextBufferTokenizer(textModel, bracketTokens);
    _textBufferLineCount = textModel.getLineCount();
    _textBufferLastLineLength = textModel.getLineLength(_textBufferLineCount);
  }

  final ITokenizerSource textModel;
  final LanguageAgnosticBracketTokens bracketTokens;

  late final NonPeekableTextBufferTokenizer _reader;
  late final int _textBufferLineCount;
  late final int _textBufferLastLineLength;

  Length _offset = lengthZero;
  bool _didPeek = false;
  Token? _peeked;

  @override
  Length get offset => _offset;

  @override
  Length get length =>
      toLength(_textBufferLineCount - 1, _textBufferLastLineLength);

  @override
  String getText() {
    return textModel.getValue();
  }

  @override
  void skip(Length length) {
    _didPeek = false;
    _offset = lengthAdd(_offset, length);
    final TextLength obj = lengthToObj(_offset);
    _reader.setPosition(obj.lineCount, obj.columnCount);
  }

  @override
  Token? read() {
    Token? token;
    if (_peeked != null) {
      _didPeek = false;
      token = _peeked;
    } else {
      token = _reader.read();
    }
    if (token != null) {
      _offset = lengthAdd(_offset, token.length);
    }
    return token;
  }

  @override
  Token? peek() {
    if (!_didPeek) {
      _peeked = _reader.read();
      _didPeek = true;
    }
    return _peeked;
  }
}

/// Does not support peek.
/// 1:1: `class NonPeekableTextBufferTokenizer`.
class NonPeekableTextBufferTokenizer {
  NonPeekableTextBufferTokenizer(this.textModel, this.bracketTokens) {
    _textBufferLineCount = textModel.getLineCount();
    _textBufferLastLineLength = textModel.getLineLength(_textBufferLineCount);
  }

  final ITokenizerSource textModel;
  final LanguageAgnosticBracketTokens bracketTokens;

  late final int _textBufferLineCount;
  late final int _textBufferLastLineLength;

  int _lineIdx = 0;
  String? _line;
  int _lineCharOffset = 0;
  IViewLineTokens? _lineTokens;
  int _lineTokenOffset = 0;

  /// Must be a zero line token. The end of the document cannot be peeked.
  Token? _peekedToken;

  void setPosition(int lineIdx, int column) {
    // We must not jump into a token!
    if (lineIdx == _lineIdx) {
      _lineCharOffset = column;
      if (_line != null) {
        _lineTokenOffset = _lineCharOffset == 0
            ? 0
            : _lineTokens!.findTokenIndexAtOffset(_lineCharOffset);
      }
    } else {
      _lineIdx = lineIdx;
      _lineCharOffset = column;
      _line = null;
    }
    _peekedToken = null;
  }

  Token? read() {
    if (_peekedToken != null) {
      final Token token = _peekedToken!;
      _peekedToken = null;
      _lineCharOffset += lengthGetColumnCountIfZeroLineCount(token.length);
      return token;
    }

    if (_lineIdx > _textBufferLineCount - 1 ||
        (_lineIdx == _textBufferLineCount - 1 &&
            _lineCharOffset >= _textBufferLastLineLength)) {
      // We are after the end
      return null;
    }

    if (_line == null) {
      _lineTokens = textModel.tokenization.getLineTokens(_lineIdx + 1);
      _line = _lineTokens!.getLineContent();
      _lineTokenOffset = _lineCharOffset == 0
          ? 0
          : _lineTokens!.findTokenIndexAtOffset(_lineCharOffset);
    }

    final int startLineIdx = _lineIdx;
    final int startLineCharOffset = _lineCharOffset;

    // limits the length of text tokens.
    // If text tokens get too long, incremental updates will be slow
    int lengthHeuristic = 0;
    while (true) {
      final IViewLineTokens lineTokens = _lineTokens!;
      final int tokenCount = lineTokens.getCount();

      Token? peekedBracketToken;

      if (_lineTokenOffset < tokenCount) {
        final int tokenMetadata = lineTokens.getMetadata(_lineTokenOffset);
        while (_lineTokenOffset + 1 < tokenCount &&
            tokenMetadata == lineTokens.getMetadata(_lineTokenOffset + 1)) {
          // Skip tokens that are identical.
          // Sometimes, (bracket) identifiers are split up into multiple tokens.
          _lineTokenOffset++;
        }

        final bool isOther =
            TokenMetadata.getTokenType(tokenMetadata) == StandardTokenType.other;
        final bool containsBracketType =
            TokenMetadata.containsBalancedBrackets(tokenMetadata);

        final int endOffset = lineTokens.getEndOffset(_lineTokenOffset);
        // Is there a bracket token next? Only consume text.
        if (containsBracketType && isOther && _lineCharOffset < endOffset) {
          final String languageId = lineTokens.getLanguageId(_lineTokenOffset);
          final String text = _line!.substring(_lineCharOffset, endOffset);

          final BracketTokens brackets =
              bracketTokens.getSingleLanguageBracketTokens(languageId);
          final RegExp? regexp = brackets.regExpGlobal;
          if (regexp != null) {
            // JS: `regexp.lastIndex = 0; regexp.exec(text)` -> first match.
            final RegExpMatch? match = regexp.firstMatch(text);
            if (match != null) {
              peekedBracketToken = brackets.getToken(match[0]!);
              if (peekedBracketToken != null) {
                // Consume leading text of the token
                _lineCharOffset += match.start;
              }
            }
          }
        }

        lengthHeuristic += endOffset - _lineCharOffset;

        if (peekedBracketToken != null) {
          // Don't skip the entire token, as a single token could contain
          // multiple brackets.

          if (startLineIdx != _lineIdx ||
              startLineCharOffset != _lineCharOffset) {
            // There is text before the bracket
            _peekedToken = peekedBracketToken;
            break;
          } else {
            // Consume the peeked token
            _lineCharOffset +=
                lengthGetColumnCountIfZeroLineCount(peekedBracketToken.length);
            return peekedBracketToken;
          }
        } else {
          // Skip the entire token, as the token contains no brackets at all.
          _lineTokenOffset++;
          _lineCharOffset = endOffset;
        }
      } else {
        if (_lineIdx == _textBufferLineCount - 1) {
          break;
        }
        _lineIdx++;
        _lineTokens = textModel.tokenization.getLineTokens(_lineIdx + 1);
        _lineTokenOffset = 0;
        _line = _lineTokens!.getLineContent();
        _lineCharOffset = 0;

        lengthHeuristic += 33; // max 1000/33 = 30 lines
        // This limits the amount of work to recompute min-indentation

        if (lengthHeuristic > 1000) {
          // only break (automatically) at the end of line.
          break;
        }
      }

      if (lengthHeuristic > 1500) {
        // Eventually break regardless of the line length so that
        // very long lines do not cause bad performance.
        // This effective limits max indentation to 500, as
        // indentation is not computed across multiple text nodes.
        break;
      }
    }

    // If a token contains some proper indentation, it also contains
    // \n{INDENTATION+}(?!{INDENTATION}),
    // unless the line is too long.
    // Thus, the min indentation of the document is the minimum min indentation
    // of every text node.
    final Length length =
        lengthDiff(startLineIdx, startLineCharOffset, _lineIdx, _lineCharOffset);
    return Token(
        length, TokenKind.Text, -1, SmallImmutableSet.getEmpty(),
        TextAstNode(length));
  }
}

/// 1:1: `export class FastTokenizer`.
class FastTokenizer implements Tokenizer {
  FastTokenizer(this.text, BracketTokens brackets) {
    final String? regExpStr = brackets.getRegExpStr();
    final RegExp? regexp =
        regExpStr != null ? RegExp('$regExpStr|\n', caseSensitive: false) : null;

    final List<Token> tokens = <Token>[];

    int curLineCount = 0;
    int lastLineBreakOffset = 0;

    int lastTokenEndOffset = 0;
    int lastTokenEndLine = 0;

    final List<Token> smallTextTokens0Line = <Token>[];
    for (int i = 0; i < 60; i++) {
      smallTextTokens0Line.add(Token(
        toLength(0, i),
        TokenKind.Text,
        -1,
        SmallImmutableSet.getEmpty(),
        TextAstNode(toLength(0, i)),
      ));
    }

    final List<Token> smallTextTokens1Line = <Token>[];
    for (int i = 0; i < 60; i++) {
      smallTextTokens1Line.add(Token(
        toLength(1, i),
        TokenKind.Text,
        -1,
        SmallImmutableSet.getEmpty(),
        TextAstNode(toLength(1, i)),
      ));
    }

    if (regexp != null) {
      // If a token contains indentation, it also contains
      // \n{INDENTATION+}(?!{INDENTATION})
      for (final RegExpMatch m in regexp.allMatches(text)) {
        final int curOffset = m.start;
        final String value = m[0]!;
        if (value == '\n') {
          curLineCount++;
          lastLineBreakOffset = curOffset + 1;
        } else {
          if (lastTokenEndOffset != curOffset) {
            Token token;
            if (lastTokenEndLine == curLineCount) {
              final int colCount = curOffset - lastTokenEndOffset;
              if (colCount < smallTextTokens0Line.length) {
                token = smallTextTokens0Line[colCount];
              } else {
                final Length length = toLength(0, colCount);
                token = Token(length, TokenKind.Text, -1,
                    SmallImmutableSet.getEmpty(), TextAstNode(length));
              }
            } else {
              final int lineCount = curLineCount - lastTokenEndLine;
              final int colCount = curOffset - lastLineBreakOffset;
              if (lineCount == 1 && colCount < smallTextTokens1Line.length) {
                token = smallTextTokens1Line[colCount];
              } else {
                final Length length = toLength(lineCount, colCount);
                token = Token(length, TokenKind.Text, -1,
                    SmallImmutableSet.getEmpty(), TextAstNode(length));
              }
            }
            tokens.add(token);
          }

          // value is matched by regexp, so the token must exist
          tokens.add(brackets.getToken(value)!);

          lastTokenEndOffset = curOffset + value.length;
          lastTokenEndLine = curLineCount;
        }
      }
    }

    final int offset = text.length;

    if (lastTokenEndOffset != offset) {
      final Length length = (lastTokenEndLine == curLineCount)
          ? toLength(0, offset - lastTokenEndOffset)
          : toLength(curLineCount - lastTokenEndLine, offset - lastLineBreakOffset);
      tokens.add(Token(
          length, TokenKind.Text, -1, SmallImmutableSet.getEmpty(),
          TextAstNode(length)));
    }

    length = toLength(curLineCount, offset - lastLineBreakOffset);
    this.tokens = tokens;
  }

  final String text;

  final Length _offset = lengthZero;
  late final List<Token> tokens;
  late final Length length;
  int idx = 0;

  @override
  Length get offset => _offset;

  @override
  Token? read() {
    // JS: `return this.tokens[this.idx++] || null` — undefined becomes null
    // and the index advances even past the end.
    final Token? token = idx < tokens.length ? tokens[idx] : null;
    idx++;
    return token;
  }

  @override
  Token? peek() {
    return idx < tokens.length ? tokens[idx] : null;
  }

  @override
  void skip(Length length) {
    throw NotSupportedError();
  }

  @override
  String getText() {
    return text;
  }
}
