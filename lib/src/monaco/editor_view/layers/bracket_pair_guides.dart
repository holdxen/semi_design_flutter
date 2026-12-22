// Bracket-pair guides: the vertical/horizontal rules connecting a bracket pair.
//
// 1:1 reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/common/model/guidesTextModelPart.ts:274-461`
//     — `getLinesBracketGuides`: which pairs get a guide, the
//     `guideVisibleColumn` computation (`min(startVisible, endVisible,
//     minVisibleColumnIndentation + 1)`), the horizontal top/bottom lines, the
//     single-line underline and the wrapped-line flags;
//   * `src/vs/editor/common/viewModel/viewModelLines.ts:586-665`
//     — `getViewLinesBracketGuides`: model→view-line mapping and the
//     `forWrappedLinesAfterColumn` / `forWrappedLinesBeforeOrAtColumn` filters;
//   * `src/vs/editor/browser/viewParts/indentGuides/indentGuides.ts:160-232,268-345`
//     — merging with the indent guides (a vertical bracket guide wins at the
//     same column; the active indent guide is suppressed while bracket guides
//     exist unless `highlightActiveIndentation === 'always'`) and the theme
//     colour fallback (`editorBracketPairGuide.backgroundN` →
//     `editorBracketHighlight.foregroundN` at 30% alpha; active:
//     `editorBracketPairGuide.activeBackgroundN` → `foregroundN`);
//   * `src/vs/editor/common/model/bracketPairsTextModelPart/bracketPairsTree/`
//     — pair parsing: only the active language configuration's `brackets`
//     count, comments/strings/regex tokens are skipped, unclosed openers never
//     produce a guide, unexpected closing brackets are ignored;
//   * `src/vs/editor/common/core/editorColorRegistry.ts:79-100` — colour ids and
//     their registered defaults.
//
// Contained simplifications (kept explicit so the option note stays honest):
//   * the pair scan is a linear token-aware stack walk over the whole document
//     instead of the incremental 2-3 AST; callers may pass a cached result
//     (`SemiCodeEditor` keys its cache on the model version / language /
//     bracket set / tokenizer);
//   * embedded languages inside one document are not modelled (one language
//     configuration for the whole document, like the port's selection-range
//     bracket provider);
//   * wrapped lines follow the upstream view-model filters and column mapping,
//     but `visibleColumn` stays model-relative (the upstream wrapper itself
//     says "visibleColumns stay as they are (this is a bug and needs to be
//     fixed, but it is not a regression)");
//   * an unclosed opener's active-pair range ends at its parent's closing
//     bracket (upstream's AST range can end a little earlier when the unclosed
//     pair has no content).
//
// The scan reads the language configuration's `brackets`, not the colorized
// subset and not `bracketPairColorization.enabled`: upstream bracket-pair guides
// work with colorization turned off (the highlight colours are only the
// fallback for the guide colours).

import 'dart:math' as math;
import 'dart:ui' show Color;

import '../../controller/editor_options.dart'
    show MonacoBracketGuideMode, MonacoHighlightActiveIndentation;
import '../../language/language_configuration.dart' show CharacterPair;
import '../../language/tokenization/line_limit.dart'
    show kDefaultMaxTokenizationLineLength, tokenizeLineWithLineLimit;
import '../../language/tokenization/tokenization_registry.dart';
import '../../language/tokenization/tokenization_types.dart';
import '../../language/unicode_highlighter.dart'
    show UnicodeHighlightTokenType, toStandardTokenType;
import '../../textbuffer/document.dart';
import '../../textbuffer/position.dart';
import '../display_text.dart' show visualColumnForRawIndex;
import '../editor_layer.dart';
import '../view_model.dart';
import 'indent_guides_layer.dart' show BracketGuide, IndentGuideRow;

/// The resolved bracket-pair guide colours, in `editorBracketPairGuide.*1..6`
/// order after upstream's filtering (a slot whose inactive or active colour
/// does not resolve is dropped, so the palette length is 1..6).
///
/// `class="... lvl-N"` maps `N % 30` to `palette[N % 30 % palette.length]`;
/// because 30 is a multiple of every possible palette length that is simply
/// `N % palette.length` (kept as `level % length` in the guide builder).
class BracketGuideColorPalette {
  const BracketGuideColorPalette({
    this.inactive = const <Color>[],
    this.active = const <Color>[],
  });

  /// Inactive guide colours (`editorBracketPairGuide.backgroundN`, falling back
  /// to `editorBracketHighlight.foregroundN` at 30% alpha).
  final List<Color> inactive;

  /// Active guide colours (`editorBracketPairGuide.activeBackgroundN`, falling
  /// back to `editorBracketHighlight.foregroundN`).
  final List<Color> active;

  int get length => inactive.length;

  bool get isEmpty => inactive.isEmpty;
}

Color? _opaqueOrNull(int? argb) {
  if (argb == null) return null;
  final Color color = Color(argb);
  return color.a == 0 ? null : color;
}

/// 1:1: the theming participant in `indentGuides.ts:268-345` plus the registered
/// default colours of `editorBracketHighlight.foreground1..6`
/// (`editorColorRegistry.ts:79-84`).
///
/// [themeColors] is the theme's resolved colour-id table (`SemiCodeTheme.themeColors`);
/// missing keys fall back to the colour registry defaults for the base theme,
/// exactly like `theme.getColor(...)` upstream.
BracketGuideColorPalette resolveBracketGuidePalette(
  Map<String, int> themeColors, {
  required bool isDark,
  bool isHighContrast = false,
}) {
  // Registered defaults: dark / light / hc-dark / hc-light. 4..6 are
  // transparent (`#00000000`) in every base theme.
  const List<int> darkDefaults = <int>[
    0xFFFFD700,
    0xFFDA70D6,
    0xFF179FFF,
    0x00000000,
    0x00000000,
    0x00000000,
  ];
  const List<int> lightDefaults = <int>[
    0xFF0431FA,
    0xFF319331,
    0xFF7B3814,
    0x00000000,
    0x00000000,
    0x00000000,
  ];
  const List<int> hcDarkDefaults = <int>[
    0xFFFFD700,
    0xFFDA70D6,
    0xFF87CEFA,
    0x00000000,
    0x00000000,
    0x00000000,
  ];
  final List<int> defaults = isDark
      ? (isHighContrast ? hcDarkDefaults : darkDefaults)
      : lightDefaults;

  final List<Color> inactive = <Color>[];
  final List<Color> active = <Color>[];
  for (int i = 0; i < 6; i++) {
    final int n = i + 1;
    final Color? guide = _opaqueOrNull(
      themeColors['editorBracketPairGuide.background$n'],
    );
    final Color? guideActive = _opaqueOrNull(
      themeColors['editorBracketPairGuide.activeBackground$n'],
    );
    // `theme.getColor(...)`: a colour the theme defines wins — including an
    // explicit transparent value, which `transparentToUndefined` drops; only a
    // key the theme does not carry falls back to the registered default.
    final String bracketKey = 'editorBracketHighlight.foreground$n';
    final Color? bracket =
        _opaqueOrNull(themeColors[bracketKey]) ??
        (themeColors.containsKey(bracketKey)
            ? null
            : _opaqueOrNull(defaults[i]));
    // `transparentToUndefined(guideColor ?? bracketColor?.transparent(0.3))`
    final Color? effectiveInactive =
        guide ?? bracket?.withValues(alpha: bracket.a * 0.3);
    // `transparentToUndefined(guideColorActive ?? bracketColor)`
    final Color? effectiveActive = guideActive ?? bracket;
    if (effectiveInactive == null || effectiveActive == null) continue;
    inactive.add(effectiveInactive);
    active.add(effectiveActive);
  }
  return BracketGuideColorPalette(
    inactive: List<Color>.unmodifiable(inactive),
    active: List<Color>.unmodifiable(active),
  );
}

/// One bracket pair found by [scanBracketPairs], with the fields
/// `getLinesBracketGuides` reads from upstream
/// `BracketPairWithMinIndentationInfo` (`common/textModelBracketPairs.ts:90-131`).
class BracketPairInfo {
  const BracketPairInfo({
    required this.openLine,
    required this.openColumn,
    required this.openEndColumn,
    required this.closeLine,
    required this.closeColumn,
    required this.closeEndColumn,
    required this.rangeEndLine,
    required this.rangeEndColumn,
    required this.nestingLevel,
    required this.nestingLevelOfEqualBracketType,
    required this.minVisibleColumnIndentation,
  });

  /// Opening bracket start (1-based line/column) and the column just after it.
  final int openLine;
  final int openColumn;
  final int openEndColumn;

  /// Closing bracket start and the column just after it; null for an unclosed
  /// opener (which never produces a guide, `guidesTextModelPart.ts:331`).
  final int? closeLine;
  final int? closeColumn;
  final int? closeEndColumn;

  /// End of the pair's upstream `Range` (after the closing bracket, or the
  /// scope end for an unclosed opener); used for `strictContainsPosition`.
  final int rangeEndLine;
  final int rangeEndColumn;

  /// 0-based nesting level (number of enclosing pairs).
  final int nestingLevel;

  /// 0-based number of enclosing pairs with the same opening bracket text.
  final int nestingLevelOfEqualBracketType;

  /// Upstream `minVisibleColumnIndentation`: 0-based visible column of the
  /// least-indented first non-whitespace character between the brackets, or a
  /// large sentinel when there is none (`ast.ts:613-633`).
  final int minVisibleColumnIndentation;

  bool get isClosed => closeLine != null;

  /// 1:1: `Range.strictContainsPosition` (`core/range.ts:107-118`): the
  /// position is strictly inside the pair's range.
  bool strictlyContains(int lineNumber, int column) {
    if (lineNumber < openLine || lineNumber > rangeEndLine) return false;
    if (lineNumber == openLine && column <= openColumn) return false;
    if (lineNumber == rangeEndLine && column >= rangeEndColumn) return false;
    return true;
  }

  bool sameOpeningAs(BracketPairInfo other) =>
      openLine == other.openLine && openColumn == other.openColumn;
}

// ---------------------------------------------------------------------------
// Pair scan
// ---------------------------------------------------------------------------

class _BracketTokenDef {
  const _BracketTokenDef({
    required this.text,
    required this.lower,
    required this.isOpening,
    required this.matches,
  });

  final String text;
  final String lower;
  final bool isOpening;

  /// For a closing token: the lower-cased opening texts it can close
  /// (`ClosingBracketKind.opening`).
  final Set<String> matches;
}

bool _startsWord(String text) {
  final int c = text.codeUnitAt(0);
  return (c >= 0x30 && c <= 0x39) ||
      (c >= 0x41 && c <= 0x5A) ||
      (c >= 0x61 && c <= 0x7A) ||
      c == 0x5F;
}

bool _endsWord(String text) {
  final int c = text.codeUnitAt(text.length - 1);
  return (c >= 0x30 && c <= 0x39) ||
      (c >= 0x41 && c <= 0x5A) ||
      (c >= 0x61 && c <= 0x7A) ||
      c == 0x5F;
}

bool _isWordChar(int c) =>
    (c >= 0x30 && c <= 0x39) ||
    (c >= 0x41 && c <= 0x5A) ||
    (c >= 0x61 && c <= 0x7A) ||
    c == 0x5F;

/// The token table of `BracketTokens.createFromLanguage` + the regex ordering
/// of `prepareBracketForRegExp` (`bracketPairsTree/brackets.ts:16-123`):
/// longest bracket text first, word boundaries for bracket texts that start or
/// end with word characters, case-insensitive matching.
List<_BracketTokenDef> _bracketTokenDefs(List<CharacterPair> brackets) {
  final Map<String, String> openingTextByLower = <String, String>{};
  final Map<String, Set<String>> closingMatches = <String, Set<String>>{};
  final Map<String, String> closingTextByLower = <String, String>{};
  final List<String> order = <String>[];

  for (final CharacterPair pair in brackets) {
    final String open = pair.open;
    final String close = pair.close;
    if (open.isEmpty || close.isEmpty) continue; // filterValidBrackets
    final String openLower = open.toLowerCase();
    final String closeLower = close.toLowerCase();
    openingTextByLower.putIfAbsent(openLower, () => open);
    closingTextByLower.putIfAbsent(closeLower, () => close);
    final Set<String> matches = closingMatches.putIfAbsent(
      closeLower,
      () => <String>{},
    );
    if (matches.add(openLower)) order.add('c:$closeLower');
  }

  final List<_BracketTokenDef> defs = <_BracketTokenDef>[];
  for (final MapEntry<String, String> entry in openingTextByLower.entries) {
    defs.add(
      _BracketTokenDef(
        text: entry.value,
        lower: entry.key,
        isOpening: true,
        matches: const <String>{},
      ),
    );
  }
  for (final MapEntry<String, String> entry in closingTextByLower.entries) {
    defs.add(
      _BracketTokenDef(
        text: entry.value,
        lower: entry.key,
        isOpening: false,
        matches: closingMatches[entry.key] ?? const <String>{},
      ),
    );
  }
  // Upstream `getRegExpStr` sorts the keys and reverses: longer texts first so
  // `"${"` is preferred over `"{"`. Keep configuration order for equal lengths.
  defs.sort((_BracketTokenDef a, _BracketTokenDef b) {
    final int byLength = b.text.length - a.text.length;
    if (byLength != 0) return byLength;
    return 0;
  });
  return defs;
}

_BracketTokenDef? _matchBracketTokenAt(
  String text,
  int offset,
  int end,
  List<_BracketTokenDef> defs,
) {
  for (final _BracketTokenDef def in defs) {
    final int tokenEnd = offset + def.text.length;
    if (tokenEnd > end) continue;
    if (text.substring(offset, tokenEnd).toLowerCase() != def.lower) continue;
    // `prepareBracketForRegExp`: `\b` before/after bracket texts that start or
    // end with word characters.
    if (_startsWord(def.text) &&
        offset > 0 &&
        _isWordChar(text.codeUnitAt(offset - 1))) {
      continue;
    }
    if (_endsWord(def.text) &&
        tokenEnd < text.length &&
        _isWordChar(text.codeUnitAt(tokenEnd))) {
      continue;
    }
    return def;
  }
  return null;
}

/// Lazy token stream of one scan, the same shape as
/// `BracketSelectionRangeProvider`'s private `_BracketLineTokens`: reads lines
/// through [Document] and applies `editor.maxTokenizationLineLength`.
class _ScanLineTokens {
  _ScanLineTokens(this.document, this.support, this.maxTokenizationLineLength);

  final Document document;
  final TokenizationSupport? support;
  final int maxTokenizationLineLength;
  final Map<int, List<TokenizedToken>> _lines = <int, List<TokenizedToken>>{};
  TokenizerState? _state;
  int _nextLine = 1;

  List<TokenizedToken>? tokensForLine(int lineNumber) {
    final TokenizationSupport? tokenization = support;
    if (tokenization == null) return null;
    if (lineNumber < 1 || lineNumber > document.getLineCount()) return null;
    while (_nextLine <= lineNumber) {
      final String text = document.getLineContent(_nextLine);
      final TokenizerState state = _nextLine == 1
          ? tokenization.initialState
          : _state!;
      final TokenizationLineResult result = tokenizeLineWithLineLimit(
        support: tokenization,
        line: text,
        state: state,
        maxTokenizationLineLength: maxTokenizationLineLength,
      );
      _lines[_nextLine] = result.tokens;
      _state = result.endState;
      _nextLine++;
    }
    return _lines[lineNumber];
  }
}

bool _ignoresBracketsInToken(String tokenType) {
  switch (toStandardTokenType(tokenType)) {
    case UnicodeHighlightTokenType.comment:
    case UnicodeHighlightTokenType.string:
    case UnicodeHighlightTokenType.regex:
      return true;
    case UnicodeHighlightTokenType.other:
      return false;
  }
}

/// Searchable runs of one line: adjacent non-comment/string/regex tokens merged
/// (`supports.ts` `ignoreBracketsInToken`); no tokenizer → the whole line.
List<({int start, int end})> _searchableRuns(
  List<TokenizedToken>? tokens,
  int lineLength,
) {
  if (tokens == null || tokens.isEmpty) {
    return <({int start, int end})>[(start: 0, end: lineLength)];
  }
  final List<({int start, int end})> runs = <({int start, int end})>[];
  int? runStart;
  int runEnd = 0;
  for (final TokenizedToken token in tokens) {
    if (_ignoresBracketsInToken(token.type)) {
      if (runStart != null) {
        runs.add((start: runStart, end: runEnd));
        runStart = null;
      }
      continue;
    }
    if (runStart == null) {
      runStart = token.startIndex;
      runEnd = token.endIndex;
    } else {
      runEnd = token.endIndex;
    }
  }
  if (runStart != null) runs.add((start: runStart, end: runEnd));
  return runs;
}

bool _isHorizontalSpace(int c) => c == 0x20 || c == 0x09;

/// 1:1: `PairAstNode.computeMinIndentation` → `TextAstNode.computeMinIndentation`
/// (`bracketPairsTree/ast.ts:187-189,613-634`): the least-indented
/// first-non-whitespace visible column between the brackets, 0-based.
///
/// The opening line's remainder and the closing line's text before the closing
/// bracket are the only parts of those lines considered; a whitespace-only run
/// does not contribute. Upstream's text nodes can include the closing bracket
/// line's own indentation, but that value is never smaller than the closing
/// bracket's visible column, so it cannot lower `guideVisibleColumn`.
int _minVisibleColumnBetween(
  Document document,
  int openLine,
  int openEndColumn,
  int closeLine,
  int closeColumn,
  int tabSize,
) {
  const int none = 0x3fffffff;
  int best = none;
  for (int line = openLine; line <= closeLine; line++) {
    final String text = document.getLineContent(line);
    int i = line == openLine ? openEndColumn - 1 : 0;
    final int limit = line == closeLine ? closeColumn - 1 : text.length;
    if (i < 0) i = 0;
    if (i > text.length) i = text.length;
    final int end = limit < 0 ? 0 : (limit > text.length ? text.length : limit);
    while (i < end && _isHorizontalSpace(text.codeUnitAt(i))) {
      i++;
    }
    if (i >= end) continue;
    final int visible = visualColumnForRawIndex(text, i, tabSize);
    if (visible < best) best = visible;
  }
  return best;
}

class _OpenBracket {
  const _OpenBracket({
    required this.lower,
    required this.line,
    required this.column,
    required this.endColumn,
    required this.nestingLevel,
    required this.equalTypeLevel,
  });

  final String lower;
  final int line;
  final int column;
  final int endColumn;
  final int nestingLevel;
  final int equalTypeLevel;
}

/// Finds the bracket pairs of [document] for the language configuration's
/// [brackets], token-aware (comments/strings/regexes skipped) and
/// case-insensitive, mirroring upstream `BracketPairsTree.getBracketPairsInRange`
/// on `bracketsNew` (`bracketPairsImpl.ts:160`, `bracketPairsTree.ts:164-180`).
///
/// Returned in document order (by opening position: outer before inner), which
/// is the order upstream's `collectBracketPairs` yields; `getLinesBracketGuides`
/// relies on it for "last containing pair = innermost active pair". Unclosed
/// openers are included with a null closing bracket (so they still count for
/// nesting levels and active-pair lookup) but never produce a guide.
///
/// [tokenizationRegistry] / [languageId] supply the ignored-token ranges;
/// without a tokenizer every character is searchable (null tokenization is
/// `Other`, like upstream).
List<BracketPairInfo> scanBracketPairs(
  Document document,
  List<CharacterPair> brackets, {
  int tabSize = 4,
  LanguageTokenizationRegistry? tokenizationRegistry,
  String languageId = '',
  int maxTokenizationLineLength = kDefaultMaxTokenizationLineLength,
}) {
  final List<_BracketTokenDef> defs = _bracketTokenDefs(brackets);
  final int lineCount = document.getLineCount();
  if (defs.isEmpty || lineCount < 1) return const <BracketPairInfo>[];

  final TokenizationSupport? support = tokenizationRegistry?.supportFor(
    languageId,
  );
  final _ScanLineTokens? lineTokens = support == null
      ? null
      : _ScanLineTokens(document, support, maxTokenizationLineLength);

  final List<_OpenBracket> stack = <_OpenBracket>[];
  // Raw records: (open, closeLine, closeColumn, closeEndColumn, rangeEndLine, rangeEndColumn)
  final List<BracketPairInfo> pairs = <BracketPairInfo>[];

  void closeUnclosedAbove(int index, int endLine, int endColumn) {
    for (int i = index + 1; i < stack.length; i++) {
      final _OpenBracket open = stack[i];
      pairs.add(
        BracketPairInfo(
          openLine: open.line,
          openColumn: open.column,
          openEndColumn: open.endColumn,
          closeLine: null,
          closeColumn: null,
          closeEndColumn: null,
          rangeEndLine: endLine,
          rangeEndColumn: endColumn,
          nestingLevel: open.nestingLevel,
          nestingLevelOfEqualBracketType: open.equalTypeLevel,
          minVisibleColumnIndentation: 0x3fffffff,
        ),
      );
    }
  }

  BracketPairInfo makePair(
    _OpenBracket open, {
    required int? closeLine,
    required int? closeColumn,
    required int? closeEndColumn,
    required int rangeEndLine,
    required int rangeEndColumn,
  }) {
    final int minIndentation = closeLine == null || closeColumn == null
        ? 0x3fffffff
        : _minVisibleColumnBetween(
            document,
            open.line,
            open.endColumn,
            closeLine,
            closeColumn,
            tabSize,
          );
    return BracketPairInfo(
      openLine: open.line,
      openColumn: open.column,
      openEndColumn: open.endColumn,
      closeLine: closeLine,
      closeColumn: closeColumn,
      closeEndColumn: closeEndColumn,
      rangeEndLine: rangeEndLine,
      rangeEndColumn: rangeEndColumn,
      nestingLevel: open.nestingLevel,
      nestingLevelOfEqualBracketType: open.equalTypeLevel,
      minVisibleColumnIndentation: minIndentation,
    );
  }

  for (int line = 1; line <= lineCount; line++) {
    final String text = document.getLineContent(line);
    final List<TokenizedToken>? tokens = lineTokens?.tokensForLine(line);
    for (final ({int start, int end}) run in _searchableRuns(
      tokens,
      text.length,
    )) {
      int offset = run.start;
      while (offset < run.end) {
        final _BracketTokenDef? def = _matchBracketTokenAt(
          text,
          offset,
          run.end,
          defs,
        );
        if (def == null) {
          offset++;
          continue;
        }
        final int tokenEnd = offset + def.text.length;
        if (def.isOpening) {
          int equalTypeLevel = 0;
          for (final _OpenBracket open in stack) {
            if (open.lower == def.lower) equalTypeLevel++;
          }
          stack.add(
            _OpenBracket(
              lower: def.lower,
              line: line,
              column: offset + 1,
              endColumn: tokenEnd + 1,
              nestingLevel: stack.length,
              equalTypeLevel: equalTypeLevel,
            ),
          );
        } else {
          // Nearest enclosing opener this closing bracket can close; openers
          // above it stay unclosed (upstream `parseList` breaks on a closing
          // token intersecting the opened set, `parser.ts:88-100`).
          int matchIndex = stack.length - 1;
          while (matchIndex >= 0 &&
              !def.matches.contains(stack[matchIndex].lower)) {
            matchIndex--;
          }
          if (matchIndex >= 0) {
            closeUnclosedAbove(matchIndex, line, offset + 1);
            final _OpenBracket open = stack[matchIndex];
            stack.removeRange(matchIndex, stack.length);
            pairs.add(
              makePair(
                open,
                closeLine: line,
                closeColumn: offset + 1,
                closeEndColumn: tokenEnd + 1,
                rangeEndLine: line,
                rangeEndColumn: tokenEnd + 1,
              ),
            );
          }
          // No enclosing opener: an unexpected closing bracket, ignored.
        }
        offset = tokenEnd;
      }
    }
  }

  // Openers still on the stack at EOF are unclosed; their range ends at the
  // end of the document (upstream `PairAstNode` range end = child end).
  if (stack.isNotEmpty) {
    final int lastLine = lineCount;
    final int lastMaxColumn = document.getLineContent(lastLine).length + 1;
    for (final _OpenBracket open in stack) {
      pairs.add(
        makePair(
          open,
          closeLine: null,
          closeColumn: null,
          closeEndColumn: null,
          rangeEndLine: lastLine,
          rangeEndColumn: lastMaxColumn,
        ),
      );
    }
  }

  // `collectBracketPairs` yields a pair when it enters the node: document order
  // by opening position (outer before its children).
  pairs.sort((BracketPairInfo a, BracketPairInfo b) {
    final int byLine = a.openLine - b.openLine;
    if (byLine != 0) return byLine;
    return a.openColumn - b.openColumn;
  });
  return pairs;
}

// ---------------------------------------------------------------------------
// Guide construction + merge with the indent guides
// ---------------------------------------------------------------------------

class _RawBracketGuide {
  const _RawBracketGuide({
    this.visibleColumn,
    this.column,
    required this.level,
    required this.active,
    required this.color,
    required this.horizontal,
    this.top = false,
    this.endColumn,
    this.forWrappedAfter,
    this.forWrappedBeforeOrAt,
  });

  final int? visibleColumn;
  final int? column;
  final int level;
  final bool active;
  final Color color;
  final bool horizontal;
  final bool top;
  final int? endColumn;
  final int? forWrappedAfter;
  final int? forWrappedBeforeOrAt;
}

/// Builds the bracket-pair guides for the visible rows, merges them into
/// [indentRows] exactly like `IndentGuidesOverlay.getGuidesByLine`
/// (`indentGuides.ts:160-232`), and returns the rows to paint.
///
/// [indentRows] comes from `computeSimpleIndentGuides` (with
/// `highlightActiveIndentGuide: highlightActiveIndentation != off`); pass an
/// empty list when `editor.guides.indentation` is off. The merge:
///  * a vertical bracket guide at the same column as an indent guide replaces
///    it (`peeked.visibleColumn === indentGuide && !peeked.horizontalLine` →
///    no indent guide is pushed);
///  * the active indent guide is removed on any line that carries a bracket
///    guide unless [highlightActiveIndentation] is `always`.
///
/// Bracket-pair modes (`IGuidesOptions`, `editorOptions.ts:4963-4980`):
///  * [bracketPairs] `off` → no bracket guides at all (default);
///    `active` → only the active bracket pair; `all` → every pair;
///  * [bracketPairsHorizontal] `off` / `active` (default) / `all` → horizontal
///    lines for none / only the active pair / all pairs;
///  * [highlightActiveBracketPair] chooses the active (`activeBackgroundN`
///    fallback `foregroundN`) versus inactive (`backgroundN` fallback
///    `foregroundN` at 30% alpha) colour for the active pair's guides.
///
/// [activePosition] is a *view* position when [EditorLayerContext.viewModel] is
/// present (upstream `getBracketGuidesInRangeByLine` takes `activeViewPosition`
/// and converts it); when omitted, `context.caretPositions.first` is used, then
/// `context.selection`'s end as a model position.
///
/// [scannedPairs] lets the caller supply a cached [scanBracketPairs] result.
List<IndentGuideRow> attachBracketPairGuides(
  EditorLayerContext context, {
  required List<IndentGuideRow> indentRows,
  required MonacoBracketGuideMode bracketPairs,
  required MonacoBracketGuideMode bracketPairsHorizontal,
  required bool highlightActiveBracketPair,
  required MonacoHighlightActiveIndentation highlightActiveIndentation,
  required List<CharacterPair> brackets,
  required BracketGuideColorPalette palette,
  LanguageTokenizationRegistry? tokenizationRegistry,
  String languageId = '',
  int maxTokenizationLineLength = kDefaultMaxTokenizationLineLength,
  bool independentColorPoolPerBracketType = false,
  int tabSize = 4,
  Position? activePosition,
  List<BracketPairInfo>? scannedPairs,
}) {
  // `bracketPairs: off` is the option default: `IndentGuidesOverlay` does not
  // even ask `getBracketGuidesInRangeByLine` for guides (`indentGuides.ts:166`),
  // so the indent rows pass through untouched. `SemiCodeEditor` already takes
  // this fast path without scanning.
  if (bracketPairs == MonacoBracketGuideMode.off) return indentRows;

  final EditorLayerGeometry g = context.geometry;
  final Document document = context.document;
  final ViewModel? viewModel = context.viewModel;
  final int lineCount = document.getLineCount();

  // Visible rows, clamped to the projection (a collapsed/float range can put
  // `lastVisibleLine` past the view lines).
  final List<int> rows = <int>[];
  for (int row = g.firstVisibleLine; row <= g.lastVisibleLine; row++) {
    final int modelLine = viewModel == null
        ? row
        : (row > viewModel.viewLineCount
              ? lineCount + 1
              : viewModel.getLine(row).modelLineNumber);
    if (modelLine < 1 || modelLine > lineCount) continue;
    rows.add(row);
  }
  if (rows.isEmpty || palette.isEmpty) return indentRows;

  final int firstModelLine = viewModel == null
      ? rows.first
      : viewModel.getLine(rows.first).modelLineNumber;
  final int lastModelLine = viewModel == null
      ? rows.last
      : viewModel.getLine(rows.last).modelLineNumber;
  // `IndentGuidesOverlay.getGuidesByLine` asks for
  // `visibleEndLineNumber + 1` (`indentGuides.ts:127-131`, clamped to the
  // line count). The extra request line makes `getLinesBracketGuides`' loop
  // include the last visible row for a pair that continues below the
  // viewport, and keeps its horizontal end line on the last visible row.
  final int queryEndLine = math.min(lastModelLine + 1, lineCount);

  final List<BracketPairInfo> allPairs =
      scannedPairs ??
      scanBracketPairs(
        document,
        brackets,
        tabSize: tabSize,
        tokenizationRegistry: tokenizationRegistry,
        languageId: languageId,
        maxTokenizationLineLength: maxTokenizationLineLength,
      );

  // Pairs intersecting the visible model range
  // (`getBracketPairsInRangeWithMinIndentation(new Range(start,1,end,max))`):
  // the pair's [start, end] offsets intersect the requested range.
  final List<BracketPairInfo> rangePairs = <BracketPairInfo>[
    for (final BracketPairInfo pair in allPairs)
      if (pair.openLine <= queryEndLine && pair.rangeEndLine >= firstModelLine)
        pair,
  ];

  // Active bracket pair: the last pair (outer before inner → innermost) whose
  // range strictly contains the caret. When the caret is outside the visible
  // range, upstream queries the pairs at the caret instead of the visible list.
  Position? activeModel;
  if (activePosition != null) {
    activeModel = viewModel == null
        ? activePosition
        : viewModel.viewToModelPosition(activePosition);
  } else if (context.caretPositions.isNotEmpty) {
    final Position caret = context.caretPositions.first;
    activeModel = viewModel == null
        ? caret
        : viewModel.viewToModelPosition(caret);
  } else {
    activeModel = Position(
      context.selection.endLineNumber,
      context.selection.endColumn,
    );
  }
  BracketPairInfo? activePair;
  if (rangePairs.isNotEmpty) {
    final bool caretInVisibleRange =
        activeModel.lineNumber >= firstModelLine &&
        activeModel.lineNumber <= queryEndLine;
    final List<BracketPairInfo> search = caretInVisibleRange
        ? rangePairs
        : allPairs;
    for (final BracketPairInfo pair in search) {
      if (pair.strictlyContains(activeModel.lineNumber, activeModel.column)) {
        activePair = pair;
      }
    }
  }

  // `getLinesBracketGuides` in model-line space.
  final Map<int, List<_RawBracketGuide>> byModelLine =
      <int, List<_RawBracketGuide>>{};
  void add(_RawBracketGuide guide, int line) {
    byModelLine.putIfAbsent(line, () => <_RawBracketGuide>[]).add(guide);
  }

  final int paletteLength = palette.length;
  final bool includeInactive = bracketPairs == MonacoBracketGuideMode.all;

  for (final BracketPairInfo pair in rangePairs) {
    final int? closeLine = pair.closeLine;
    final int? closeColumn = pair.closeColumn;
    if (closeLine == null || closeColumn == null) continue;

    final bool isActive = activePair != null && pair.sameOpeningAs(activePair);
    if (!isActive && !includeInactive) continue;

    final int level =
        (independentColorPoolPerBracketType
            ? pair.nestingLevelOfEqualBracketType
            : pair.nestingLevel) %
        30;
    final bool useActiveColor = highlightActiveBracketPair && isActive;
    final Color color = useActiveColor
        ? palette.active[level % paletteLength]
        : palette.inactive[level % paletteLength];
    final bool horizontalGuides =
        bracketPairsHorizontal == MonacoBracketGuideMode.all ||
        (bracketPairsHorizontal == MonacoBracketGuideMode.active && isActive);

    if (pair.openLine == closeLine) {
      // Single-line pair: only the horizontal underline from the end of the
      // opening bracket to the start of the closing bracket
      // (`includeSingleLinePairs` is hard-coded true upstream).
      if (horizontalGuides) {
        add(
          _RawBracketGuide(
            column: pair.openEndColumn,
            level: level,
            active: isActive,
            color: color,
            horizontal: true,
            top: false,
            endColumn: closeColumn,
          ),
          pair.openLine,
        );
      }
      continue;
    }

    final String openText = document.getLineContent(pair.openLine);
    final String closeText = document.getLineContent(closeLine);
    final int startVisibleColumn =
        visualColumnForRawIndex(openText, pair.openColumn - 1, tabSize) + 1;
    final int endVisibleColumn =
        visualColumnForRawIndex(closeText, closeColumn - 1, tabSize) + 1;
    int guideVisibleColumn = math.min(startVisibleColumn, endVisibleColumn);
    final int minIndentationPlusOne = pair.minVisibleColumnIndentation + 1;
    if (minIndentationPlusOne < guideVisibleColumn) {
      guideVisibleColumn = minIndentationPlusOne;
    }

    final int firstNonWhitespace = document.getLineFirstNonWhitespaceColumn(
      closeLine,
    );
    final bool renderHorizontalEndLineAtTheBottom =
        firstNonWhitespace > 0 && firstNonWhitespace < closeColumn;

    final int visibleGuideStart = math.max(pair.openLine, firstModelLine);
    final int visibleGuideEnd = math.min(closeLine, queryEndLine);
    final int offset = renderHorizontalEndLineAtTheBottom ? 1 : 0;
    for (int l = visibleGuideStart; l < visibleGuideEnd + offset; l++) {
      add(
        _RawBracketGuide(
          visibleColumn: guideVisibleColumn,
          level: level,
          active: isActive,
          color: color,
          horizontal: false,
          forWrappedAfter: l == pair.openLine ? pair.openColumn : null,
          forWrappedBeforeOrAt: l == closeLine ? closeColumn : null,
        ),
        l,
      );
    }

    if (horizontalGuides) {
      if (pair.openLine >= firstModelLine &&
          startVisibleColumn > guideVisibleColumn) {
        add(
          _RawBracketGuide(
            visibleColumn: guideVisibleColumn,
            level: level,
            active: isActive,
            color: color,
            horizontal: true,
            top: false,
            endColumn: pair.openColumn,
          ),
          pair.openLine,
        );
      }
      if (closeLine <= queryEndLine && endVisibleColumn > guideVisibleColumn) {
        add(
          _RawBracketGuide(
            visibleColumn: guideVisibleColumn,
            level: level,
            active: isActive,
            color: color,
            horizontal: true,
            top: !renderHorizontalEndLineAtTheBottom,
            endColumn: closeColumn,
          ),
          closeLine,
        );
      }
    }
  }

  int toViewColumn(ViewLine line, int modelColumn) =>
      (modelColumn - line.startColumn + 1).clamp(1, line.content.length + 1);

  final Map<int, IndentGuideRow> indentByRow = <int, IndentGuideRow>{
    for (final IndentGuideRow row in indentRows) row.lineNumber: row,
  };

  final List<IndentGuideRow> result = <IndentGuideRow>[];
  for (final int row in rows) {
    final ViewLine? viewLine = viewModel?.getLine(row);
    final int modelLine = viewLine?.modelLineNumber ?? row;
    final List<_RawBracketGuide> raw =
        byModelLine[modelLine] ?? const <_RawBracketGuide>[];

    // `getViewLinesBracketGuides` row mapping.
    final List<BracketGuide> guides = <BracketGuide>[];
    for (final _RawBracketGuide guide in raw) {
      if (!guide.horizontal) {
        // Wrapped-line visibility: the guide is hidden on the row containing
        // `forWrappedLinesAfterColumn` and on rows before the one containing
        // `forWrappedLinesBeforeOrAtColumn`. Without wrapping the "column row"
        // is the model line itself, so the opening line's vertical guide is
        // dropped (upstream's wrapper does the same for non-wrapped lines).
        if (guide.forWrappedAfter != null) {
          final int columnRow =
              viewModel?.modelToViewLine(modelLine, guide.forWrappedAfter!) ??
              modelLine;
          if (columnRow >= row) continue;
        }
        if (guide.forWrappedBeforeOrAt != null) {
          final int columnRow =
              viewModel?.modelToViewLine(
                modelLine,
                guide.forWrappedBeforeOrAt!,
              ) ??
              modelLine;
          if (columnRow < row) continue;
        }
        guides.add(
          BracketGuide(
            visibleColumn: guide.visibleColumn,
            level: guide.level,
            active: guide.active,
            horizontal: false,
            color: guide.color,
          ),
        );
        continue;
      }

      if (guide.column != null) {
        // Single-line pair underline. With wrapping, upstream maps the guide
        // column and the end column to view columns row by row: before the
        // opening end column → clipped to the row start; after the closing
        // column → clipped to the row end.
        if (viewLine == null) {
          guides.add(
            BracketGuide(
              column: guide.column,
              level: guide.level,
              active: guide.active,
              horizontal: true,
              top: guide.top,
              endColumn: guide.endColumn,
              color: guide.color,
            ),
          );
          continue;
        }
        final int startRow = viewModel!.modelToViewLine(
          modelLine,
          guide.column!,
        );
        final int endColumn = guide.endColumn!;
        final int endRow = viewModel.modelToViewLine(modelLine, endColumn);
        if (row < startRow || row > endRow) continue;
        final int startViewColumn = row == startRow
            ? toViewColumn(viewLine, guide.column!)
            : 1;
        final int endViewColumn = row == endRow
            ? toViewColumn(viewLine, endColumn)
            : viewLine.content.length + 1;
        guides.add(
          BracketGuide(
            column: startViewColumn,
            level: guide.level,
            active: guide.active,
            horizontal: true,
            top: guide.top,
            endColumn: endViewColumn,
            color: guide.color,
          ),
        );
        continue;
      }

      // Horizontal line of a multi-line pair, starting at `visibleColumn`; it
      // only appears on the row containing its end column.
      if (viewLine == null) {
        guides.add(
          BracketGuide(
            visibleColumn: guide.visibleColumn,
            level: guide.level,
            active: guide.active,
            horizontal: true,
            top: guide.top,
            endColumn: guide.endColumn,
            color: guide.color,
          ),
        );
        continue;
      }
      final int endColumn = guide.endColumn!;
      final int endRow = viewModel!.modelToViewLine(modelLine, endColumn);
      if (endRow != row) continue;
      guides.add(
        BracketGuide(
          visibleColumn: guide.visibleColumn,
          level: guide.level,
          active: guide.active,
          horizontal: true,
          top: guide.top,
          endColumn: toViewColumn(viewLine, endColumn),
          color: guide.color,
        ),
      );
    }
    // `guides.sort((a, b) => a.visibleColumn - b.visibleColumn)`: single-line
    // horizontal guides (visibleColumn -1 / column-based) come first, then by
    // visible column; a stable sort keeps vertical before a same-column
    // horizontal guide.
    guides.sort((BracketGuide a, BracketGuide b) {
      final int ac = a.visibleColumn ?? -1;
      final int bc = b.visibleColumn ?? -1;
      if (ac != bc) return ac - bc;
      if (a.horizontal == b.horizontal) return 0;
      return a.horizontal ? 1 : -1;
    });

    final IndentGuideRow? indent = indentByRow[row];
    final List<int> originalLevels = indent?.levels ?? const <int>[];
    int? activeLevel = indent?.activeLevel;
    // `activeLevel` is a 1-based level index into `levels`; resolve it to its
    // column before any suppression so filtering columns cannot shift it onto
    // another guide.
    int? activeColumn;
    if (activeLevel != null &&
        activeLevel >= 1 &&
        activeLevel <= originalLevels.length) {
      activeColumn = originalLevels[activeLevel - 1];
    }
    List<int> levels = originalLevels;
    if (guides.isNotEmpty) {
      // A vertical bracket guide at the same column replaces the indent guide
      // (`peeked.visibleColumn === indentGuide && !peeked.horizontalLine`).
      final Set<int> verticalColumns = <int>{
        for (final BracketGuide guide in guides)
          if (!guide.horizontal && guide.visibleColumn != null)
            guide.visibleColumn!,
      };
      if (verticalColumns.isNotEmpty && levels.isNotEmpty) {
        levels = <int>[
          for (final int column in levels)
            if (!verticalColumns.contains(column)) column,
        ];
      }
      // "Disable active indent guide if there are bracket guides."
      if (highlightActiveIndentation !=
          MonacoHighlightActiveIndentation.always) {
        activeColumn = null;
      }
    }
    if (highlightActiveIndentation == MonacoHighlightActiveIndentation.off) {
      activeColumn = null;
    }
    if (activeColumn != null) {
      final int index = levels.indexOf(activeColumn);
      activeLevel = index < 0 ? null : index + 1;
    } else {
      activeLevel = null;
    }

    if (levels.isEmpty && guides.isEmpty && indent == null) continue;
    result.add(
      IndentGuideRow(
        lineNumber: row,
        levels: levels,
        activeLevel: activeLevel,
        bracketGuides: List<BracketGuide>.unmodifiable(guides),
      ),
    );
  }
  return result;
}
