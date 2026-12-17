// HTML folding ranges.
//
// Port of `vscode-html-languageservice@5.2.0`'s `services/htmlFolding.js`
// (`HTMLFolding.getFoldingRanges` + `limitRanges`), the implementation Monaco's
// HTML worker exposes through `getFoldingRanges`:
//
//   * elements fold from their start-tag line to the line *before* the closing
//     tag's line (`endLine = closeTokenLine - 1` in 0-based upstream terms), so
//     the closing tag stays visible; a range is only emitted when
//     `endLine > startLine` and its start line differs from the previous
//     emitted range's start line;
//   * matching is done against the scanner's `StartTag`/`EndTag` token text
//     (raw case) with a stack; void elements (from [HtmlData]) close on
//     `StartTagClose`, self-closing tags on `StartTagSelfClose`;
//   * multi-line comments fold as `comment`;
//   * `<!-- #region ... -->` / `<!-- #endregion -->` fold as `region`; the
//     marker detection is `/^\s*#(region\b)|(endregion\b)/` applied to the
//     comment *content* token text (upstream hard-codes that pattern, it does
//     not use the language-configuration markers);
//   * `context.rangeLimit` truncation is `limitRanges` (sort by
//     (startLine, endLine), compute nesting levels, keep every range below the
//     level that would exceed the limit and the first remaining ranges of that
//     level).
//
// Lines exposed here are 1-based inclusive, like the rest of this package; the
// reference capture shifts upstream's 0-based LSP lines by +1.
//
// Pure Dart: no Flutter, no controller, no `Document`.

import 'html_data.dart';
import 'html_scanner.dart';
import 'html_text_document.dart';

/// Kinds emitted by the HTML folding service (upstream `FoldingRangeKind`).
enum HtmlFoldingRangeKind { comment, region }

/// A folding range with 1-based inclusive lines.
class HtmlFoldingRange {
  const HtmlFoldingRange({
    required this.startLine,
    required this.endLine,
    this.kind,
  });

  final int startLine;
  final int endLine;
  final HtmlFoldingRangeKind? kind;

  @override
  bool operator ==(Object other) =>
      other is HtmlFoldingRange &&
      other.startLine == startLine &&
      other.endLine == endLine &&
      other.kind == kind;

  @override
  int get hashCode => Object.hash(startLine, endLine, kind);

  @override
  String toString() =>
      'HtmlFoldingRange($startLine..$endLine, ${kind?.name ?? 'element'})';
}

/// Upstream `HTMLFolding`.
class HtmlFoldingRangeComputer {
  const HtmlFoldingRangeComputer._();

  /// Upstream `text.match(/^\s*#(region\b)|(endregion\b)/)`.
  static final RegExp _regionPattern = RegExp(
    r'^\s*#(region\b)|(endregion\b)',
  );

  /// Computes folding ranges for [document].
  ///
  /// [rangeLimit] mirrors upstream `context.rangeLimit`: `null` or `0` means
  /// unlimited.
  static List<HtmlFoldingRange> compute(
    HtmlTextDocument document, {
    HtmlData data = HtmlData.defaults,
    int? rangeLimit,
  }) {
    final HtmlScanner scanner = HtmlScanner.create(document.text);
    HtmlTokenType token = scanner.scan();
    final List<HtmlFoldingRange> ranges = <HtmlFoldingRange>[];
    final List<({int startLine, String tagName})> stack =
        <({int startLine, String tagName})>[];
    String? lastTagName;
    int prevStart = -1;

    void addRange(HtmlFoldingRange range) {
      ranges.add(range);
      prevStart = range.startLine;
    }

    int lineOf(int offset) => document.positionAt(offset).lineNumber;

    void closeElement(int tokenOffset) {
      int index = stack.length - 1;
      while (index >= 0 && stack[index].tagName != lastTagName) {
        index--;
      }
      if (index >= 0) {
        final ({int startLine, String tagName}) entry = stack[index];
        // `stack.length = i` removes the entry and everything nested inside it.
        while (stack.length > index) {
          stack.removeLast();
        }
        final int startLine = entry.startLine;
        final int endLine = lineOf(tokenOffset) - 1;
        if (endLine > startLine && prevStart != startLine) {
          addRange(HtmlFoldingRange(startLine: startLine, endLine: endLine));
        }
      }
    }

    while (token != HtmlTokenType.eos) {
      switch (token) {
        case HtmlTokenType.startTag: {
          final String tagName = scanner.getTokenText();
          final int startLine = lineOf(scanner.getTokenOffset());
          stack.add((startLine: startLine, tagName: tagName));
          lastTagName = tagName;
        }
        case HtmlTokenType.endTag:
          lastTagName = scanner.getTokenText();
        case HtmlTokenType.startTagClose:
          if (lastTagName == null || !data.isVoidElement(lastTagName)) {
            break;
          }
          closeElement(scanner.getTokenOffset());
        case HtmlTokenType.endTagClose:
        case HtmlTokenType.startTagSelfClose:
          closeElement(scanner.getTokenOffset());
        case HtmlTokenType.comment: {
          final int startLine = lineOf(scanner.getTokenOffset());
          final String text = scanner.getTokenText();
          final Match? match = _regionPattern.firstMatch(text);
          if (match != null) {
            if (match.group(1) != null) {
              // Start pattern match; empty tagName marks a region.
              stack.add((startLine: startLine, tagName: ''));
            } else {
              int index = stack.length - 1;
              while (index >= 0 && stack[index].tagName.isNotEmpty) {
                index--;
              }
              if (index >= 0) {
                final ({int startLine, String tagName}) entry = stack[index];
                while (stack.length > index) {
                  stack.removeLast();
                }
                final int regionStart = entry.startLine;
                final int endLine = startLine;
                if (endLine > regionStart && prevStart != regionStart) {
                  addRange(
                    HtmlFoldingRange(
                      startLine: regionStart,
                      endLine: endLine,
                      kind: HtmlFoldingRangeKind.region,
                    ),
                  );
                }
              }
            }
          } else {
            final int endLine = lineOf(scanner.getTokenOffset() + scanner.getTokenLength());
            if (startLine < endLine) {
              addRange(
                HtmlFoldingRange(
                  startLine: startLine,
                  endLine: endLine,
                  kind: HtmlFoldingRangeKind.comment,
                ),
              );
            }
          }
        }
        case HtmlTokenType.startCommentTag:
        case HtmlTokenType.endCommentTag:
        case HtmlTokenType.startDoctypeTag:
        case HtmlTokenType.doctype:
        case HtmlTokenType.endDoctypeTag:
        case HtmlTokenType.startTagOpen:
        case HtmlTokenType.endTagOpen:
        case HtmlTokenType.delimiterAssign:
        case HtmlTokenType.attributeName:
        case HtmlTokenType.attributeValue:
        case HtmlTokenType.content:
        case HtmlTokenType.whitespace:
        case HtmlTokenType.unknown:
        case HtmlTokenType.script:
        case HtmlTokenType.styles:
        case HtmlTokenType.eos:
          break;
      }
      token = scanner.scan();
    }
    final int limit = rangeLimit == null || rangeLimit <= 0
        ? 0x7fffffff
        : rangeLimit;
    if (ranges.length > limit) {
      return _limitRanges(ranges, limit);
    }
    return ranges;
  }

  /// Upstream `limitRanges(ranges, rangeLimit)`.
  static List<HtmlFoldingRange> _limitRanges(
    List<HtmlFoldingRange> ranges,
    int rangeLimit,
  ) {
    final List<HtmlFoldingRange> sorted = List<HtmlFoldingRange>.of(ranges)
      ..sort((HtmlFoldingRange r1, HtmlFoldingRange r2) {
        int diff = r1.startLine - r2.startLine;
        if (diff == 0) diff = r1.endLine - r2.endLine;
        return diff;
      });

    // Compute each range's nesting level in `nestingLevels` and count the
    // number of ranges per level in `nestingLevelCounts`.
    HtmlFoldingRange? top;
    final List<HtmlFoldingRange> previous = <HtmlFoldingRange>[];
    final List<int?> nestingLevels = List<int?>.filled(sorted.length, null);
    final List<int> nestingLevelCounts = <int>[];
    void setNestingLevel(int index, int level) {
      nestingLevels[index] = level;
      if (level < 30) {
        while (nestingLevelCounts.length <= level) {
          nestingLevelCounts.add(0);
        }
        nestingLevelCounts[level] = nestingLevelCounts[level] + 1;
      }
    }

    for (int i = 0; i < sorted.length; i++) {
      final HtmlFoldingRange entry = sorted[i];
      if (top == null) {
        top = entry;
        setNestingLevel(i, 0);
      } else {
        if (entry.startLine > top.startLine) {
          if (entry.endLine <= top.endLine) {
            previous.add(top);
            top = entry;
            setNestingLevel(i, previous.length);
          } else if (entry.startLine > top.endLine) {
            do {
              top = previous.isEmpty ? null : previous.removeLast();
            } while (top != null && entry.startLine > top.endLine);
            if (top != null) previous.add(top);
            top = entry;
            setNestingLevel(i, previous.length);
          }
        }
      }
    }

    int entries = 0;
    int maxLevel = 0;
    for (int i = 0; i < nestingLevelCounts.length; i++) {
      final int n = nestingLevelCounts[i];
      if (n > 0) {
        if (n + entries > rangeLimit) {
          maxLevel = i;
          break;
        }
        entries += n;
      }
    }
    final List<HtmlFoldingRange> result = <HtmlFoldingRange>[];
    for (int i = 0; i < sorted.length; i++) {
      final int? level = nestingLevels[i];
      if (level != null) {
        if (level < maxLevel || (level == maxLevel && entries++ < rangeLimit)) {
          result.add(sorted[i]);
        }
      }
    }
    return result;
  }
}
