// Port of `LineTokens`, `BalancedBracketSelectors`, `FontInfo`, `LineFonts` and
// `TokenHandler` from vscode-textmate `src/grammar/grammar.ts` @faa1ee7b (v9.4.0).
//
// The tokenizer calls `handle(scopes, endIndex)` whenever the style changes; these
// classes turn that stream of (scopes, end) pairs into the two output shapes the API
// offers:
//
//   `tokenizeLine`   → a list of `{startIndex, endIndex, scopes}` records
//   `tokenizeLine2`  → a flat `[start, metadata, start, metadata, …]` list
//
// The binary form exists because a token's scopes are usually only needed for
// inspection; once the theme has been resolved, the packed metadata is all the
// renderer needs, and it is a third the size and far cheaper to compare.

import 'encoded_token_attributes.dart';
import 'attributed_scope_stack.dart';
import 'matcher.dart';
import 'state_stack.dart';
import 'utils.dart';

/// 1:1: `TokenTypeMatcher`.
class TokenTypeMatcher {
  const TokenTypeMatcher(this.matcher, this.type);

  final bool Function(List<String>) matcher;
  final int type;
}

/// 1:1: `BalancedBracketSelectors`.
///
/// Decides whether a token's brackets are balanced, which editors use to colour
/// mismatched brackets differently. `matchesAlways`/`matchesNever` short-circuit the
/// per-token work in the overwhelmingly common configurations.
class BalancedBracketSelectors {
  BalancedBracketSelectors(
    List<String> balancedBracketScopes,
    List<String> unbalancedBracketScopes,
  ) {
    for (final String selector in balancedBracketScopes) {
      if (selector == '*') {
        _allowAny = true;
        continue;
      }
      for (final MatcherWithPriority<List<String>> m
          in createMatchers<List<String>>(selector, nameMatcher)) {
        _balancedBracketScopes.add(m.matcher);
      }
    }
    for (final String selector in unbalancedBracketScopes) {
      for (final MatcherWithPriority<List<String>> m
          in createMatchers<List<String>>(selector, nameMatcher)) {
        _unbalancedBracketScopes.add(m.matcher);
      }
    }
  }

  final List<bool Function(List<String>)> _balancedBracketScopes =
      <bool Function(List<String>)>[];
  final List<bool Function(List<String>)> _unbalancedBracketScopes =
      <bool Function(List<String>)>[];

  bool _allowAny = false;

  /// 1:1: `matchesAlways`.
  bool get matchesAlways => _allowAny && _unbalancedBracketScopes.isEmpty;

  /// 1:1: `matchesNever`.
  bool get matchesNever => _balancedBracketScopes.isEmpty && !_allowAny;

  /// 1:1: `match` — excluders first, then includers, then the `*` default.
  bool match(List<String> scopes) {
    for (final bool Function(List<String>) excluder
        in _unbalancedBracketScopes) {
      if (excluder(scopes)) return false;
    }
    for (final bool Function(List<String>) includer
        in _balancedBracketScopes) {
      if (includer(scopes)) return true;
    }
    return _allowAny;
  }
}

/// 1:1: `nameMatcher` — whether a selector's identifiers appear in order in the
/// scope list.
///
/// Order matters and gaps are allowed: `a c` matches `a b c` but not `c a`.
bool nameMatcher(List<String> identifiers, List<String> scopes) {
  if (scopes.length < identifiers.length) return false;
  int lastIndex = 0;
  for (final String identifier in identifiers) {
    bool found = false;
    for (int i = lastIndex; i < scopes.length; i++) {
      if (scopesAreMatching(scopes[i], identifier)) {
        lastIndex = i + 1;
        found = true;
        break;
      }
    }
    if (!found) return false;
  }
  return true;
}

/// 1:1: `scopesAreMatching` — exact or dot-prefixed.
bool scopesAreMatching(String thisScopeName, String scopeName) {
  if (thisScopeName.isEmpty) return false;
  if (thisScopeName == scopeName) return true;
  final int len = scopeName.length;
  return thisScopeName.length > len &&
      thisScopeName.startsWith(scopeName) &&
      thisScopeName.codeUnitAt(len) == 0x2E /* . */;
}

/// 1:1: `IToken`.
class IToken {
  const IToken({
    required this.startIndex,
    required this.endIndex,
    required this.scopes,
  });

  final int startIndex;
  final int endIndex;
  final List<String> scopes;

  @override
  String toString() => 'IToken($startIndex-$endIndex, $scopes)';
}

/// 1:1: `LineTokens`.
class LineTokens {
  LineTokens(
    this._emitBinaryTokens,
    String lineText,
    List<TokenTypeMatcher> tokenTypeOverrides,
    this._balancedBracketSelectors,
  )   : _tokenTypeOverrides = tokenTypeOverrides,
        _lineText = DebugFlagsForTokens.inDebugMode ? lineText : null,
        // Don't merge tokens when the line contains RTL characters: adjacent
        // identifiers in a bidi run are not visually adjacent, so merging them
        // would produce a token whose display order is wrong.
        _mergeConsecutiveTokensWithEqualMetadata = !containsRTL(lineText);

  final bool _emitBinaryTokens;

  /// Defined only in debug mode, where it is used to print token text.
  // ignore: unused_field
  final String? _lineText;

  final List<IToken> _tokens = <IToken>[];

  /// Flat pairs of `[startIndex, metadata]` when [_emitBinaryTokens].
  final List<int> _binaryTokens = <int>[];

  int _lastTokenEndIndex = 0;

  final List<TokenTypeMatcher> _tokenTypeOverrides;
  final BalancedBracketSelectors? _balancedBracketSelectors;
  final bool _mergeConsecutiveTokensWithEqualMetadata;

  /// 1:1: `produceFromScopes` — closes off a run of text at [endIndex].
  void produceFromScopes(AttributedScopeStack? scopesList, int endIndex) {
    if (_lastTokenEndIndex >= endIndex) return;

    if (_emitBinaryTokens) {
      int metadata = scopesList?.tokenAttributes ?? 0;
      bool containsBalancedBrackets = false;
      final BalancedBracketSelectors? selectors = _balancedBracketSelectors;
      if (selectors != null && selectors.matchesAlways) {
        containsBalancedBrackets = true;
      }

      // Only build the scope array when something actually needs it.
      if (_tokenTypeOverrides.isNotEmpty ||
          (selectors != null &&
              !selectors.matchesAlways &&
              !selectors.matchesNever)) {
        final List<String> scopes = scopesList?.getScopeNames() ?? <String>[];
        for (final TokenTypeMatcher tokenType in _tokenTypeOverrides) {
          if (tokenType.matcher(scopes)) {
            metadata = EncodedTokenAttributes.set(
              metadata,
              tokenType: toOptionalTokenType(tokenType.type),
            );
          }
        }
        if (selectors != null) {
          containsBalancedBrackets = selectors.match(scopes);
        }
      }

      if (containsBalancedBrackets) {
        metadata = EncodedTokenAttributes.set(
          metadata,
          containsBalancedBrackets_: containsBalancedBrackets,
        );
      }

      if (_mergeConsecutiveTokensWithEqualMetadata &&
          _binaryTokens.isNotEmpty &&
          _binaryTokens[_binaryTokens.length - 1] == metadata) {
        // Extends the previous run instead of opening a new one.
        _lastTokenEndIndex = endIndex;
        return;
      }

      _binaryTokens.add(_lastTokenEndIndex);
      _binaryTokens.add(metadata);
      _lastTokenEndIndex = endIndex;
      return;
    }

    final List<String> scopes = scopesList?.getScopeNames() ?? <String>[];
    _tokens.add(IToken(
      startIndex: _lastTokenEndIndex,
      endIndex: endIndex,
      scopes: scopes,
    ));
    _lastTokenEndIndex = endIndex;
  }

  /// 1:1: `getResult`.
  ///
  /// The tokenizer appends a synthetic `\n`, so the last token covers it; that token
  /// is dropped. If the line produced no tokens at all, one covering the whole line
  /// is synthesised from the final stack.
  List<IToken> getResult(StateStackImpl stack, int lineLength) {
    if (_tokens.isNotEmpty &&
        _tokens[_tokens.length - 1].startIndex == lineLength - 1) {
      // Pop the token produced for the newline.
      _tokens.removeLast();
    }

    if (_tokens.isEmpty) {
      _lastTokenEndIndex = -1;
      produceFromScopes(stack.contentNameScopesList, lineLength);
      final IToken last = _tokens[_tokens.length - 1];
      _tokens[_tokens.length - 1] = IToken(
        startIndex: 0,
        endIndex: last.endIndex,
        scopes: last.scopes,
      );
    }

    return _tokens;
  }

  /// 1:1: `getBinaryResult`.
  List<int> getBinaryResult(StateStackImpl stack, int lineLength) {
    if (_binaryTokens.isNotEmpty &&
        _binaryTokens[_binaryTokens.length - 2] == lineLength - 1) {
      // Pop the pair produced for the newline.
      _binaryTokens.removeLast();
      _binaryTokens.removeLast();
    }

    if (_binaryTokens.isEmpty) {
      _lastTokenEndIndex = -1;
      produceFromScopes(stack.contentNameScopesList, lineLength);
      _binaryTokens[_binaryTokens.length - 2] = 0;
    }

    return List<int>.of(_binaryTokens);
  }
}

/// Indirection so this file does not import `debug.dart` solely for one flag.
class DebugFlagsForTokens {
  const DebugFlagsForTokens._();
  static const bool inDebugMode = bool.fromEnvironment('VSCODE_TEXTMATE_DEBUG');
}

/// 1:1: `FontInfo`.
class FontInfo {
  FontInfo({
    required this.startIndex,
    required this.endIndex,
    required this.fontFamily,
    required this.fontSizeMultiplier,
    required this.lineHeightMultiplier,
  });

  int startIndex;
  int endIndex;
  final String? fontFamily;
  final double? fontSizeMultiplier;
  final double? lineHeightMultiplier;

  /// 1:1: `optionsEqual` — everything except the range.
  bool optionsEqual(FontInfo other) =>
      fontFamily == other.fontFamily &&
      fontSizeMultiplier == other.fontSizeMultiplier &&
      lineHeightMultiplier == other.lineHeightMultiplier;

  @override
  String toString() => 'FontInfo($startIndex-$endIndex, $fontFamily)';
}

/// 1:1: `LineFonts` — the font overrides a theme applied, as ranges.
class LineFonts {
  final List<FontInfo> _fonts = <FontInfo>[];
  int _lastIndex = 0;

  /// 1:1: `produceFromScopes`.
  void produceFromScopes(AttributedScopeStack? scopesList, int endIndex) {
    final FontAttribute? attrs = scopesList?.fontAttributes;
    if (attrs == null) {
      _lastIndex = endIndex;
      return;
    }
    final String? fontFamily = attrs.fontFamily;
    final int? fontSizeMultiplier = attrs.fontSize;
    final int? lineHeightMultiplier = attrs.lineHeight;
    if ((fontFamily == null || fontFamily.isEmpty) &&
        (fontSizeMultiplier == null || fontSizeMultiplier == 0) &&
        (lineHeightMultiplier == null || lineHeightMultiplier == 0)) {
      _lastIndex = endIndex;
      return;
    }
    final FontInfo font = FontInfo(
      startIndex: _lastIndex,
      endIndex: endIndex,
      fontFamily: fontFamily,
      fontSizeMultiplier: fontSizeMultiplier?.toDouble(),
      lineHeightMultiplier: lineHeightMultiplier?.toDouble(),
    );
    if (_fonts.isNotEmpty &&
        _fonts[_fonts.length - 1].endIndex == _lastIndex &&
        _fonts[_fonts.length - 1].optionsEqual(font)) {
      // Extend the previous range rather than opening a new one.
      _fonts[_fonts.length - 1].endIndex = font.endIndex;
    } else {
      _fonts.add(font);
    }
    _lastIndex = endIndex;
  }

  List<FontInfo> getResult() => _fonts;
}

/// 1:1: `ITokenHandler`.
abstract class ITokenHandler {
  void handle(AttributedScopeStack? scopes, int endIndex);

  List<IToken> getTokenResult(StateStackImpl stack, int lineLength);

  List<int> getBinaryTokenResult(StateStackImpl stack, int lineLength);

  List<FontInfo> getFontResult();
}

/// 1:1: `TokenHandler`.
class TokenHandler implements ITokenHandler {
  TokenHandler(
    bool emitBinaryTokens,
    String lineText,
    List<TokenTypeMatcher> tokenTypeOverrides,
    BalancedBracketSelectors? balancedBracketSelectors,
  )   : _lineTokens = LineTokens(
          emitBinaryTokens,
          lineText,
          tokenTypeOverrides,
          balancedBracketSelectors,
        ),
        _lineFonts = LineFonts();

  final LineTokens _lineTokens;
  final LineFonts _lineFonts;

  @override
  void handle(AttributedScopeStack? scopes, int endIndex) {
    _lineTokens.produceFromScopes(scopes, endIndex);
    _lineFonts.produceFromScopes(scopes, endIndex);
  }

  @override
  List<IToken> getTokenResult(StateStackImpl stack, int lineLength) =>
      _lineTokens.getResult(stack, lineLength);

  @override
  List<int> getBinaryTokenResult(StateStackImpl stack, int lineLength) =>
      _lineTokens.getBinaryResult(stack, lineLength);

  @override
  List<FontInfo> getFontResult() => _lineFonts.getResult();
}

/// Re-exported so callers need only import this file for the tokenizer's data
/// types.
typedef GrammarToken = IToken;
