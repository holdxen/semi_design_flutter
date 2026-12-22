// CSS / SCSS / LESS folding ranges.
//
// Port of `vscode-css-languageservice`'s `services/cssFolding.js` (the
// implementation Monaco's CSS worker calls through `getFoldingRanges`):
//
//   * `{ ... }` blocks fold from the opening-brace line to the closing-brace
//     line, except that when the previous token ends on a different line than
//     the closing brace the range ends one line earlier (so the closing brace
//     itself stays visible). Single-line blocks do not fold.
//   * Multi-line block comments fold as `comment`.
//   * `/* #region */` ... `/* #endregion */` comments fold as `region`; the
//     end line is the `#endregion` comment's line. A malformed/multiline
//     region marker that does not match the marker regex falls back to the
//     normal comment folding rule.
//   * SCSS/LESS additionally treat `// #region` / `// #endregion` line
//     comments as region markers (upstream's `getCurrDelimiter` tries the
//     `//` marker regex for `scss`/`less` only). CSS keeps `//` as ordinary
//     tokens, not a comment.
//   * The upstream scanner treats the SCSS interpolation opener `#{` as a
//     brace start token; the port's `allTokens` represent it as `#` + `{`
//     (same line, same offset line), so the brace-delimiter stack produces
//     the same folding ranges for multiline interpolation.
//   * Ranges are sorted by (startLine, endLine); ranges that intersect the
//     previous range are dropped (`start < prevEnd && prevEnd < end`), then
//     the list is truncated to `rangeLimit` when a positive limit is given
//     (upstream `context.rangeLimit`).
//
// Coordinates are 1-based inclusive lines, matching `MonacoFoldingRange`.
// Pure Dart: `CssParseResult`, no Flutter/controller/`Document`.

import 'css_parser.dart';
import 'css_language_mode.dart';
import 'css_scanner.dart';
import 'css_text_document.dart';

/// Kinds emitted by the CSS folding service.
enum CssFoldingRangeKind { comment, region }

/// A folding range with 1-based inclusive lines.
class CssFoldingRange {
  const CssFoldingRange({
    required this.startLine,
    required this.endLine,
    this.kind,
  });

  final int startLine;
  final int endLine;
  final CssFoldingRangeKind? kind;

  @override
  bool operator ==(Object other) =>
      other is CssFoldingRange &&
      other.startLine == startLine &&
      other.endLine == endLine &&
      other.kind == kind;

  @override
  int get hashCode => Object.hash(startLine, endLine, kind);

  @override
  String toString() =>
      'CssFoldingRange($startLine..$endLine, ${kind?.name ?? 'block'})';
}

class CssFoldingRangeComputer {
  const CssFoldingRangeComputer._();

  static final RegExp _blockRegionPattern = RegExp(
    r'^\s*\/\*\s*(#region|#endregion)\b\s*(.*?)\s*\*\/',
  );
  static final RegExp _lineRegionPattern = RegExp(
    r'^\s*\/\/\s*(#region|#endregion)\b\s*(.*?)\s*',
  );

  /// Computes folding ranges for [text] using the already-parsed [parseResult]
  /// (its full token stream, including comments).
  ///
  /// [rangeLimit] mirrors upstream `context.rangeLimit`: `null` or `0` means
  /// unlimited.
  static List<CssFoldingRange> compute(
    CssParseResult parseResult, {
    int? rangeLimit,
  }) {
    final CssTextDocument document = parseResult.document;
    final List<CssToken> tokens = parseResult.allTokens;

    final List<_MutableRange> ranges = <_MutableRange>[];
    final List<_Delimiter> stack = <_Delimiter>[];
    CssToken? previousToken;

    int lineOf(int offset) => document.positionAt(offset).lineNumber;

    for (final CssToken token in tokens) {
      switch (token.type) {
        case CssTokenType.curlyL:
          stack.add(
            _Delimiter(line: lineOf(token.start), type: 'brace', isStart: true),
          );
        case CssTokenType.curlyR:
          final _Delimiter? previous = _popPreviousStart(stack, 'brace');
          if (previous != null) {
            int endLine = lineOf(token.end);
            if (previousToken != null &&
                lineOf(previousToken.end) != endLine) {
              endLine--;
            }
            if (previous.line != endLine) {
              ranges.add(
                _MutableRange(
                  startLine: previous.line,
                  endLine: endLine,
                  kind: null,
                ),
              );
            }
          }
        case CssTokenType.comment:
          final bool lineCommentLanguage =
              parseResult.language == CssLanguage.scss ||
              parseResult.language == CssLanguage.less;
          final RegExpMatch? match =
              _blockRegionPattern.firstMatch(token.text) ??
              (lineCommentLanguage
                  ? _lineRegionPattern.firstMatch(token.text)
                  : null);
          if (match != null) {
            final String marker = match.group(1)!;
            final bool isStart = marker == '#region';
            if (isStart) {
              stack.add(
                _Delimiter(
                  line: lineOf(token.start),
                  type: 'comment',
                  isStart: true,
                ),
              );
            } else {
              final _Delimiter? previous = _popPreviousStart(stack, 'comment');
              if (previous != null) {
                final int endLine = lineOf(token.end);
                if (previous.line != endLine) {
                  ranges.add(
                    _MutableRange(
                      startLine: previous.line,
                      endLine: endLine,
                      kind: CssFoldingRangeKind.region,
                    ),
                  );
                }
              }
            }
          } else {
            final int startLine = lineOf(token.start);
            final int endLine = lineOf(token.end);
            if (startLine != endLine) {
              ranges.add(
                _MutableRange(
                  startLine: startLine,
                  endLine: endLine,
                  kind: CssFoldingRangeKind.comment,
                ),
              );
            }
          }
        default:
          break;
      }
      previousToken = token;
    }

    return _limitFoldingRanges(ranges, rangeLimit);
  }

  /// Upstream `popPrevStartDelimiterOfType`: searches from the top of the
  /// stack for the most recent matching start delimiter and removes it.
  static _Delimiter? _popPreviousStart(List<_Delimiter> stack, String type) {
    if (stack.isEmpty) return null;
    for (int i = stack.length - 1; i >= 0; i--) {
      if (stack[i].type == type && stack[i].isStart) {
        return stack.removeAt(i);
      }
    }
    return null;
  }

  static List<CssFoldingRange> _limitFoldingRanges(
    List<_MutableRange> ranges,
    int? rangeLimit,
  ) {
    final int? maxRanges =
        (rangeLimit == null || rangeLimit <= 0) ? null : rangeLimit;
    final List<({_MutableRange range, int index})> indexed =
        <({_MutableRange range, int index})>[
          for (int i = 0; i < ranges.length; i++)
            (range: ranges[i], index: i),
        ];
    indexed.sort((
      ({_MutableRange range, int index}) a,
      ({_MutableRange range, int index}) b,
    ) {
      final int byStart = a.range.startLine.compareTo(b.range.startLine);
      if (byStart != 0) return byStart;
      final int byEnd = a.range.endLine.compareTo(b.range.endLine);
      if (byEnd != 0) return byEnd;
      return a.index.compareTo(b.index);
    });
    final List<_MutableRange> valid = <_MutableRange>[];
    int prevEndLine = -1;
    for (final ({_MutableRange range, int index}) entry in indexed) {
      final _MutableRange range = entry.range;
      if (!(range.startLine < prevEndLine && prevEndLine < range.endLine)) {
        valid.add(range);
        prevEndLine = range.endLine;
      }
    }
    final List<_MutableRange> selected = maxRanges != null && valid.length > maxRanges
        ? valid.sublist(0, maxRanges)
        : valid;
    return <CssFoldingRange>[
      for (final _MutableRange range in selected)
        CssFoldingRange(
          startLine: range.startLine,
          endLine: range.endLine,
          kind: range.kind,
        ),
    ];
  }
}

class _Delimiter {
  _Delimiter({required this.line, required this.type, required this.isStart});

  final int line;
  final String type;
  final bool isStart;
}

class _MutableRange {
  _MutableRange({required this.startLine, required this.endLine, this.kind});

  final int startLine;
  final int endLine;
  final CssFoldingRangeKind? kind;
}
