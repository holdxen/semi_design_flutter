// The view model behind the diff editor.
//
// Two jobs:
//
//   1. turn `LinesDiff.changes` into an **aligned row list** — every row is a
//      (original line | spacer, modified line | spacer) pair, so both panes have
//      the same number of rows and one shared scroll offset keeps them in sync;
//   2. turn that list (plus the unchanged-region collapse settings) into two
//      display documents, per-row line numbers, and the decoration ranges the
//      panes paint.
//
// 1:1 reference: `DiffEditorViewModel` + the view-zone creation in
// `diffEditorViewZones.ts`. Monaco inserts view zones for spacers and hidden
// regions; this port materialises them as empty lines in a display document,
// which lets the existing virtualised viewer do the rendering unchanged.

import 'dart:math' as math;
import 'dart:ui' show Color;

import '../../editor_view/editor_decoration.dart';
import '../../textbuffer/range.dart';
import '../diff.dart';
import 'diff_theme.dart';

/// What a row represents.
enum DiffRowKind {
  unchanged,
  inserted,
  deleted,
  modified,

  /// A placeholder for a collapsed run of unchanged rows.
  collapsed,
}

/// One aligned row in the diff.
class DiffRow {
  const DiffRow(this.originalLine, this.modifiedLine, this.kind);

  /// 1-based model line, or null when this side is a spacer.
  final int? originalLine;
  final int? modifiedLine;
  final DiffRowKind kind;

  bool get isSpacer => originalLine == null || modifiedLine == null;

  @override
  String toString() =>
      'DiffRow(orig: $originalLine, mod: $modifiedLine, $kind)';
}

/// Where a collapsed unchanged region sits in the display document.
class DiffCollapsedBand {
  const DiffCollapsedBand({
    required this.displayRowIndex,
    required this.hiddenLineCount,
    required this.expandId,
  });

  /// 0-based display row covered by the band.
  final int displayRowIndex;

  /// Number of original rows the band replaces.
  final int hiddenLineCount;

  /// Key used by the editor's expanded-set.
  final int expandId;
}

/// Everything both panes need for one frame.
class DiffRender {
  const DiffRender({
    required this.rows,
    required this.originalText,
    required this.modifiedText,
    required this.originalLineNumbers,
    required this.modifiedLineNumbers,
    required this.originalDecorations,
    required this.modifiedDecorations,
    required this.collapsedBands,
  });

  final List<DiffRow> rows;
  final List<String> originalText;
  final List<String> modifiedText;

  /// 1-based model line per display row; `0` for spacers and collapsed rows.
  final List<int> originalLineNumbers;
  final List<int> modifiedLineNumbers;

  final List<EditorDecoration> originalDecorations;
  final List<EditorDecoration> modifiedDecorations;
  final List<DiffCollapsedBand> collapsedBands;
}

/// A single-column (inline) rendering of the diff.
///
/// `deleted` rows are original lines shown above the `inserted` rows that
/// replace them; `unchanged` rows appear once. Monaco's `renderSideBySide:
/// false` shows the same information with deleted content in inline view zones.
class UnifiedDiffRender {
  const UnifiedDiffRender({
    required this.rows,
    required this.text,
    required this.lineNumbers,
    required this.decorations,
    required this.collapsedBands,
  });

  final List<DiffRow> rows;
  final List<String> text;

  /// Source model line per display row; `0` for a collapsed row.
  final List<int> lineNumbers;
  final List<EditorDecoration> decorations;
  final List<DiffCollapsedBand> collapsedBands;
}

/// The computed diff, before collapse/rendering.
class DiffModel {
  DiffModel._(
    this.originalSource,
    this.modifiedSource,
    this.rows,
    this.changes,
  );

  final List<String> originalSource;
  final List<String> modifiedSource;
  final List<DiffRow> rows;
  final List<DetailedLineRangeMapping> changes;

  /// Runs the diff algorithm and aligns the two sides.
  factory DiffModel.compute({
    required List<String> originalLines,
    required List<String> modifiedLines,
    bool ignoreTrimWhitespace = true,
    int maxComputationTimeMs = 5000,
  }) {
    final LinesDiff diff = DefaultLinesDiffComputer().computeDiff(
      originalLines,
      modifiedLines,
      ILinesDiffComputerOptions(
        ignoreTrimWhitespace: ignoreTrimWhitespace,
        maxComputationTimeMs: maxComputationTimeMs,
        computeMoves: false,
        extendToSubwords: false,
      ),
    );

    final List<DiffRow> rows = <DiffRow>[];
    int original = 1;
    int modified = 1;

    for (final DetailedLineRangeMapping change in diff.changes) {
      final int originalStart = change.original.startLineNumber;
      final int modifiedStart = change.modified.startLineNumber;

      // Unchanged lines between changes. The diff guarantees equal counts, but
      // handling each side independently keeps a malformed diff from silently
      // dropping lines.
      while (original < originalStart || modified < modifiedStart) {
        final int? o = original < originalStart ? original : null;
        final int? m = modified < modifiedStart ? modified : null;
        rows.add(
          DiffRow(
            o,
            m,
            o != null && m != null
                ? DiffRowKind.unchanged
                : (o != null ? DiffRowKind.deleted : DiffRowKind.inserted),
          ),
        );
        if (o != null) original++;
        if (m != null) modified++;
      }

      final int originalCount = change.original.length;
      final int modifiedCount = change.modified.length;
      final int pairCount = math.max(originalCount, modifiedCount);
      for (int i = 0; i < pairCount; i++) {
        final int? o = i < originalCount ? originalStart + i : null;
        final int? m = i < modifiedCount ? modifiedStart + i : null;
        final DiffRowKind kind = o != null && m != null
            ? DiffRowKind.modified
            : (o != null ? DiffRowKind.deleted : DiffRowKind.inserted);
        rows.add(DiffRow(o, m, kind));
      }
      original = originalStart + originalCount;
      modified = modifiedStart + modifiedCount;
    }

    while (original <= originalLines.length ||
        modified <= modifiedLines.length) {
      final int? o = original <= originalLines.length ? original : null;
      final int? m = modified <= modifiedLines.length ? modified : null;
      rows.add(
        DiffRow(
          o,
          m,
          o != null && m != null
              ? DiffRowKind.unchanged
              : (o != null ? DiffRowKind.deleted : DiffRowKind.inserted),
        ),
      );
      if (o != null) original++;
      if (m != null) modified++;
    }

    return DiffModel._(originalLines, modifiedLines, rows, diff.changes);
  }

  /// Applies the collapse settings and produces the frame data.
  DiffRender render({
    required SemiDiffTheme theme,
    bool hideUnchangedRegions = false,
    int contextLineCount = 3,
    int minimumLineCount = 3,
    Set<int> expanded = const <int>{},
  }) {
    final List<_UnchangedRun> runs = hideUnchangedRegions
        ? _unchangedRuns(rows, contextLineCount, minimumLineCount)
        : const <_UnchangedRun>[];

    final Map<int, _UnchangedRun> collapseAt = <int, _UnchangedRun>{};
    for (final _UnchangedRun run in runs) {
      if (!expanded.contains(run.id)) collapseAt[run.hiddenStart] = run;
    }

    final List<DiffRow> display = <DiffRow>[];
    final List<DiffCollapsedBand> bands = <DiffCollapsedBand>[];
    int i = 0;
    while (i < rows.length) {
      final _UnchangedRun? run = collapseAt[i];
      if (run != null) {
        bands.add(
          DiffCollapsedBand(
            displayRowIndex: display.length,
            hiddenLineCount: run.hiddenEnd - run.hiddenStart,
            expandId: run.id,
          ),
        );
        display.add(const DiffRow(null, null, DiffRowKind.collapsed));
        i = run.hiddenEnd;
      } else {
        display.add(rows[i]);
        i++;
      }
    }

    final List<String> originalText = <String>[];
    final List<String> modifiedText = <String>[];
    final List<int> originalLineNumbers = <int>[];
    final List<int> modifiedLineNumbers = <int>[];
    final Map<int, int> originalToDisplay = <int, int>{};
    final Map<int, int> modifiedToDisplay = <int, int>{};

    for (int index = 0; index < display.length; index++) {
      final DiffRow row = display[index];
      final int displayLine = index + 1;
      originalText.add(
        row.originalLine == null ? '' : originalSource[row.originalLine! - 1],
      );
      modifiedText.add(
        row.modifiedLine == null ? '' : modifiedSource[row.modifiedLine! - 1],
      );
      originalLineNumbers.add(row.originalLine ?? 0);
      modifiedLineNumbers.add(row.modifiedLine ?? 0);
      if (row.originalLine != null) {
        originalToDisplay[row.originalLine!] = displayLine;
      }
      if (row.modifiedLine != null) {
        modifiedToDisplay[row.modifiedLine!] = displayLine;
      }
    }

    final List<EditorDecoration> originalDecorations = <EditorDecoration>[];
    final List<EditorDecoration> modifiedDecorations = <EditorDecoration>[];

    // Empty alignment rows get the diagonal fill.
    for (int index = 0; index < display.length; index++) {
      final DiffRow row = display[index];
      if (row.kind == DiffRowKind.collapsed) continue;
      final int line = index + 1;
      if (row.originalLine == null) {
        originalDecorations.add(
          EditorDecoration.spacer(
            range: Range(line, 1, line, 1),
            color: theme.diagonalFill,
          ),
        );
      }
      if (row.modifiedLine == null) {
        modifiedDecorations.add(
          EditorDecoration.spacer(
            range: Range(line, 1, line, 1),
            color: theme.diagonalFill,
          ),
        );
      }
    }

    for (final DetailedLineRangeMapping change in changes) {
      if (change.original.length > 0) {
        final int start =
            originalToDisplay[change.original.startLineNumber] ?? 0;
        final int end =
            originalToDisplay[change.original.endLineNumberExclusive - 1] ?? 0;
        if (start > 0 && end > 0) {
          originalDecorations.add(
            EditorDecoration.line(
              range: Range(start, 1, end, 1),
              color: theme.removedLine,
            ),
          );
        }
      }
      if (change.modified.length > 0) {
        final int start =
            modifiedToDisplay[change.modified.startLineNumber] ?? 0;
        final int end =
            modifiedToDisplay[change.modified.endLineNumberExclusive - 1] ?? 0;
        if (start > 0 && end > 0) {
          modifiedDecorations.add(
            EditorDecoration.line(
              range: Range(start, 1, end, 1),
              color: theme.insertedLine,
            ),
          );
        }
      }

      for (final RangeMapping mapping
          in change.innerChanges ?? const <RangeMapping>[]) {
        _addInline(
          mapping.originalRange,
          originalSource,
          originalToDisplay,
          theme.removedText,
          originalDecorations,
        );
        _addInline(
          mapping.modifiedRange,
          modifiedSource,
          modifiedToDisplay,
          theme.insertedText,
          modifiedDecorations,
        );
      }
    }

    return DiffRender(
      rows: display,
      originalText: originalText,
      modifiedText: modifiedText,
      originalLineNumbers: originalLineNumbers,
      modifiedLineNumbers: modifiedLineNumbers,
      originalDecorations: originalDecorations,
      modifiedDecorations: modifiedDecorations,
      collapsedBands: bands,
    );
  }

  /// Renders the inline / unified variant: one column, with removed rows shown
  /// above the modified rows that replace them.
  UnifiedDiffRender renderUnified({
    required SemiDiffTheme theme,
    bool hideUnchangedRegions = false,
    int contextLineCount = 3,
    int minimumLineCount = 3,
    Set<int> expanded = const <int>{},
  }) {
    final List<DiffRow> base = <DiffRow>[];
    for (final DiffRow row in rows) {
      switch (row.kind) {
        case DiffRowKind.unchanged:
        case DiffRowKind.deleted:
        case DiffRowKind.inserted:
          base.add(row);
        case DiffRowKind.modified:
          base.add(DiffRow(row.originalLine, null, DiffRowKind.deleted));
          base.add(DiffRow(null, row.modifiedLine, DiffRowKind.inserted));
        case DiffRowKind.collapsed:
          break;
      }
    }

    final List<_UnchangedRun> runs = hideUnchangedRegions
        ? _unchangedRuns(base, contextLineCount, minimumLineCount)
        : const <_UnchangedRun>[];
    final Map<int, _UnchangedRun> collapseAt = <int, _UnchangedRun>{};
    for (final _UnchangedRun run in runs) {
      if (!expanded.contains(run.id)) collapseAt[run.hiddenStart] = run;
    }

    final List<DiffRow> display = <DiffRow>[];
    final List<DiffCollapsedBand> bands = <DiffCollapsedBand>[];
    int i = 0;
    while (i < base.length) {
      final _UnchangedRun? run = collapseAt[i];
      if (run != null) {
        bands.add(
          DiffCollapsedBand(
            displayRowIndex: display.length,
            hiddenLineCount: run.hiddenEnd - run.hiddenStart,
            expandId: run.id,
          ),
        );
        display.add(const DiffRow(null, null, DiffRowKind.collapsed));
        i = run.hiddenEnd;
      } else {
        display.add(base[i]);
        i++;
      }
    }

    final List<String> text = <String>[];
    final List<int> lineNumbers = <int>[];
    final Map<int, int> originalToDisplay = <int, int>{};
    final Map<int, int> modifiedToDisplay = <int, int>{};

    for (int index = 0; index < display.length; index++) {
      final DiffRow row = display[index];
      final int displayLine = index + 1;
      if (row.originalLine != null) {
        text.add(originalSource[row.originalLine! - 1]);
      } else if (row.modifiedLine != null) {
        text.add(modifiedSource[row.modifiedLine! - 1]);
      } else {
        text.add('');
      }
      lineNumbers.add(
        row.kind == DiffRowKind.deleted
            ? (row.originalLine ?? 0)
            : (row.modifiedLine ?? row.originalLine ?? 0),
      );
      if (row.originalLine != null) {
        originalToDisplay[row.originalLine!] = displayLine;
      }
      if (row.modifiedLine != null) {
        modifiedToDisplay[row.modifiedLine!] = displayLine;
      }
    }

    final List<EditorDecoration> decorations = <EditorDecoration>[];
    for (final DetailedLineRangeMapping change in changes) {
      if (change.original.length > 0) {
        final int start =
            originalToDisplay[change.original.startLineNumber] ?? 0;
        final int end =
            originalToDisplay[change.original.endLineNumberExclusive - 1] ?? 0;
        if (start > 0 && end > 0) {
          decorations.add(
            EditorDecoration.line(
              range: Range(start, 1, end, 1),
              color: theme.removedLine,
            ),
          );
        }
      }
      if (change.modified.length > 0) {
        final int start =
            modifiedToDisplay[change.modified.startLineNumber] ?? 0;
        final int end =
            modifiedToDisplay[change.modified.endLineNumberExclusive - 1] ?? 0;
        if (start > 0 && end > 0) {
          decorations.add(
            EditorDecoration.line(
              range: Range(start, 1, end, 1),
              color: theme.insertedLine,
            ),
          );
        }
      }
      for (final RangeMapping mapping
          in change.innerChanges ?? const <RangeMapping>[]) {
        _addInline(
          mapping.originalRange,
          originalSource,
          originalToDisplay,
          theme.removedText,
          decorations,
        );
        _addInline(
          mapping.modifiedRange,
          modifiedSource,
          modifiedToDisplay,
          theme.insertedText,
          decorations,
        );
      }
    }

    return UnifiedDiffRender(
      rows: display,
      text: text,
      lineNumbers: lineNumbers,
      decorations: decorations,
      collapsedBands: bands,
    );
  }

  void _addInline(
    Range range,
    List<String> source,
    Map<int, int> lineToDisplay,
    Color color,
    List<EditorDecoration> out,
  ) {
    final int startLine = range.startLineNumber;
    final int endLine = range.endLineNumber;

    for (int line = startLine; line <= endLine; line++) {
      final int? displayLine = lineToDisplay[line];
      if (displayLine == null) continue;

      final int max = source[line - 1].length + 1;
      final int start = math.min(
        math.max(line == startLine ? range.startColumn : 1, 1),
        max,
      );
      final int end = math.min(
        math.max(line == endLine ? range.endColumn : max, 1),
        max,
      );
      if (end <= start) continue;

      out.add(
        EditorDecoration.inline(
          range: Range(displayLine, start, displayLine, end),
          color: color,
        ),
      );
    }
  }

  /// Runs of unchanged rows that can be collapsed.
  ///
  /// 1:1: `UnchangedRegion.fromDiffs` — keep `context` rows at the ends that
  /// touch a change (or the document edge), and collapse the middle when it is at
  /// least `minimum` rows long.
  static List<_UnchangedRun> _unchangedRuns(
    List<DiffRow> rows,
    int context,
    int minimum,
  ) {
    final List<_UnchangedRun> result = <_UnchangedRun>[];
    int i = 0;
    while (i < rows.length) {
      if (rows[i].kind != DiffRowKind.unchanged) {
        i++;
        continue;
      }
      int j = i;
      while (j < rows.length && rows[j].kind == DiffRowKind.unchanged) {
        j++;
      }
      final bool atStart = i == 0;
      final bool atEnd = j == rows.length;

      // A document with no changes at all: never collapse everything.
      if (atStart && atEnd) {
        i = j;
        continue;
      }

      final int hiddenStart;
      final int hiddenEnd;
      if (atStart) {
        hiddenStart = i;
        hiddenEnd = j - context;
      } else if (atEnd) {
        hiddenStart = i + context;
        hiddenEnd = j;
      } else {
        hiddenStart = i + context;
        hiddenEnd = j - context;
      }

      if (hiddenEnd - hiddenStart >= minimum) {
        result.add(_UnchangedRun(i, hiddenStart, hiddenEnd));
      }
      i = j;
    }
    return result;
  }
}

class _UnchangedRun {
  const _UnchangedRun(this.start, this.hiddenStart, this.hiddenEnd);

  /// Index of the first row of the run; also the expansion key.
  final int start;
  final int hiddenStart;
  final int hiddenEnd;

  int get id => start;
}
