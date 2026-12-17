// Read-only accessible diff viewer.
//
// Simplified port of upstream `components/accessibleDiffViewer.ts`
// (`AccessibleDiffViewer` + `computeViewElementGroups` + `View`):
//
//   * the changes are grouped when the modified gap between two consecutive
//     changes is smaller than `2 * viewElementGroupLineMargin` (3 lines);
//   * each group starts with a `i/N: @@ -a,len +b,len @@` header and shows up to
//     `viewElementGroupLineMargin` unchanged context lines around the changed
//     lines, with removed lines (`-`) before added lines (`+`);
//   * F7 / Shift+F7 (handled by `SemiDiffEditor`) move between groups, Up/Down
//     move between rows of the current group, Enter/Space (or a tap) closes the
//     viewer and reveals the selected line in the editor, Escape closes it;
//   * the action bar carries Previous / Next / Close buttons so the viewer is
//     reachable without the keyboard.
//
// Differences from upstream 1.148:
//   * this port renders the current group only (upstream also renders only the
//     current group) and does not play accessibility audio cues;
//   * upstream constructs the group's `LineRangeMapping` with
//     `(modified, original)` in this revision and then prints `range.original` as
//     the `-` side; the port keeps `original` / `modified` in their named order
//     so the header's `@@ -original +modified @@` and its ARIA label are
//     consistent.
//
// 1:1 reference: `src/vs/editor/browser/widget/diffEditor/components/
// accessibleDiffViewer.ts`.

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../line_range.dart';
import '../range_mapping.dart';
import '../../editor_view/semi_code_view.dart' show SemiCodeTheme;
import 'diff_theme.dart';

/// 1:1: `viewElementGroupLineMargin` — context lines shown around a change and
/// half of the gap below which adjacent changes share one group.
const int accessibleDiffViewerLineMargin = 3;

/// What one row of the accessible diff viewer is.
enum DiffAccessibleElementKind { header, unchanged, deleted, added }

/// One row of an accessible diff viewer group.
class DiffAccessibleElement {
  const DiffAccessibleElement.header()
    : kind = DiffAccessibleElementKind.header,
      originalLineNumber = null,
      modifiedLineNumber = null,
      changeIndex = null;

  const DiffAccessibleElement.unchanged({
    required this.originalLineNumber,
    required this.modifiedLineNumber,
  }) : kind = DiffAccessibleElementKind.unchanged,
       changeIndex = null;

  const DiffAccessibleElement.deleted({
    required this.originalLineNumber,
    required this.changeIndex,
  }) : kind = DiffAccessibleElementKind.deleted,
       modifiedLineNumber = null;

  const DiffAccessibleElement.added({
    required this.modifiedLineNumber,
    required this.changeIndex,
  }) : kind = DiffAccessibleElementKind.added,
       originalLineNumber = null;

  final DiffAccessibleElementKind kind;
  final int? originalLineNumber;
  final int? modifiedLineNumber;

  /// Index into the editor's change list, or `null` for header/unchanged rows.
  final int? changeIndex;

  /// The text shown for this row, following upstream `blank` for empty lines.
  String textFor(List<String> originalLines, List<String> modifiedLines) {
    final String content;
    if (modifiedLineNumber != null) {
      content = modifiedLines[modifiedLineNumber! - 1];
    } else {
      content = originalLines[originalLineNumber! - 1];
    }
    return content.isEmpty ? 'blank' : content;
  }

  /// The ARIA label upstream assigns to the row (see `_createRow`).
  String ariaLabelFor(List<String> originalLines, List<String> modifiedLines) {
    final String content = textFor(originalLines, modifiedLines);
    switch (kind) {
      case DiffAccessibleElementKind.header:
        return '';
      case DiffAccessibleElementKind.unchanged:
        if (originalLineNumber == modifiedLineNumber) {
          return '$content unchanged line $originalLineNumber';
        }
        return '$content original line $originalLineNumber '
            'modified line $modifiedLineNumber';
      case DiffAccessibleElementKind.added:
        return '+ $content modified line $modifiedLineNumber';
      case DiffAccessibleElementKind.deleted:
        return '- $content original line $originalLineNumber';
    }
  }

  String get marker {
    switch (kind) {
      case DiffAccessibleElementKind.header:
        return '';
      case DiffAccessibleElementKind.unchanged:
        return ' ';
      case DiffAccessibleElementKind.added:
        return '+';
      case DiffAccessibleElementKind.deleted:
        return '-';
    }
  }
}

/// One group of the accessible diff viewer: a header plus the context and
/// changed rows of one or more adjacent changes.
class DiffAccessibleGroup {
  const DiffAccessibleGroup({
    required this.range,
    required this.lines,
    required this.changeIndexes,
  });

  /// The group's overall line ranges: the first change's original range joined
  /// with the last one's (`ViewElementGroup.range`).
  final LineRangeMapping range;

  final List<DiffAccessibleElement> lines;

  /// Indices into the editor's change list that this group covers.
  final List<int> changeIndexes;
}

/// 1:1: `computeViewElementGroups`.
///
/// Groups adjacent changes whose modified gap is below `2 * margin`, keeps
/// [margin] unchanged context lines around each group (clamped to the document
/// edges), and emits removed lines before added lines for every change. A
/// change with an empty modified range only emits removed lines, and a change
/// with an empty original range only emits added lines.
List<DiffAccessibleGroup> computeAccessibleDiffViewerGroups(
  List<DetailedLineRangeMapping> changes, {
  required int originalLineCount,
  required int modifiedLineCount,
  int margin = accessibleDiffViewerLineMargin,
}) {
  final List<DiffAccessibleGroup> result = <DiffAccessibleGroup>[];
  if (changes.isEmpty) return result;

  int groupStart = 0;
  while (groupStart < changes.length) {
    int groupEnd = groupStart + 1;
    while (groupEnd < changes.length &&
        changes[groupEnd].modified.startLineNumber -
                changes[groupEnd - 1].modified.endLineNumberExclusive <
            2 * margin) {
      groupEnd++;
    }
    final List<DetailedLineRangeMapping> group = changes.sublist(
      groupStart,
      groupEnd,
    );
    final LineRange originalFullRange = LineRange(
      math.max(1, group.first.original.startLineNumber - margin),
      math.min(
        group.last.original.endLineNumberExclusive + margin,
        originalLineCount + 1,
      ),
    );
    final LineRange modifiedFullRange = LineRange(
      math.max(1, group.first.modified.startLineNumber - margin),
      math.min(
        group.last.modified.endLineNumberExclusive + margin,
        modifiedLineCount + 1,
      ),
    );

    final List<DiffAccessibleElement> lines = <DiffAccessibleElement>[
      const DiffAccessibleElement.header(),
    ];
    for (int i = 0; i <= group.length; i++) {
      final DetailedLineRangeMapping? a = i > 0 ? group[i - 1] : null;
      final DetailedLineRangeMapping? b = i < group.length ? group[i] : null;
      final LineRange originalRange = LineRange(
        a != null
            ? a.original.endLineNumberExclusive
            : originalFullRange.startLineNumber,
        b != null
            ? b.original.startLineNumber
            : originalFullRange.endLineNumberExclusive,
      );
      final LineRange modifiedRange = LineRange(
        a != null
            ? a.modified.endLineNumberExclusive
            : modifiedFullRange.startLineNumber,
        b != null
            ? b.modified.startLineNumber
            : modifiedFullRange.endLineNumberExclusive,
      );
      for (
        int originalLine = originalRange.startLineNumber;
        originalLine < originalRange.endLineNumberExclusive;
        originalLine++
      ) {
        lines.add(
          DiffAccessibleElement.unchanged(
            originalLineNumber: originalLine,
            modifiedLineNumber:
                modifiedRange.startLineNumber +
                (originalLine - originalRange.startLineNumber),
          ),
        );
      }
      if (b != null) {
        final int changeIndex = groupStart + i;
        for (
          int originalLine = b.original.startLineNumber;
          originalLine < b.original.endLineNumberExclusive;
          originalLine++
        ) {
          lines.add(
            DiffAccessibleElement.deleted(
              originalLineNumber: originalLine,
              changeIndex: changeIndex,
            ),
          );
        }
        for (
          int modifiedLine = b.modified.startLineNumber;
          modifiedLine < b.modified.endLineNumberExclusive;
          modifiedLine++
        ) {
          lines.add(
            DiffAccessibleElement.added(
              modifiedLineNumber: modifiedLine,
              changeIndex: changeIndex,
            ),
          );
        }
      }
    }

    result.add(
      DiffAccessibleGroup(
        range: LineRangeMapping(
          group.first.original.join(group.last.original),
          group.first.modified.join(group.last.modified),
        ),
        lines: lines,
        changeIndexes: <int>[for (int i = groupStart; i < groupEnd; i++) i],
      ),
    );
    groupStart = groupEnd;
  }
  return result;
}

/// The accessible diff viewer panel: Previous / Next / Close actions plus the
/// current group's rows.
class DiffAccessibleViewer extends StatefulWidget {
  const DiffAccessibleViewer({
    super.key,
    required this.groups,
    required this.groupIndex,
    required this.originalLines,
    required this.modifiedLines,
    required this.theme,
    required this.diffTheme,
    required this.selectedElementIndex,
    required this.onPreviousGroup,
    required this.onNextGroup,
    required this.onClose,
    required this.onRevealElement,
  });

  final List<DiffAccessibleGroup> groups;
  final int groupIndex;
  final List<String> originalLines;
  final List<String> modifiedLines;
  final SemiCodeTheme theme;
  final SemiDiffTheme diffTheme;

  /// Index into the current group's `lines`; `0` is the header.
  final int selectedElementIndex;

  final VoidCallback onPreviousGroup;
  final VoidCallback onNextGroup;
  final VoidCallback onClose;

  /// Enter/Space (or a tap) activates a row: the editor reveals it and the
  /// viewer closes.
  final void Function(DiffAccessibleElement element) onRevealElement;

  @override
  State<DiffAccessibleViewer> createState() => _DiffAccessibleViewerState();
}

class _DiffAccessibleViewerState extends State<DiffAccessibleViewer> {
  static const double _rowHeight = 22;
  static const double _actionBarHeight = 28;

  final ScrollController _scrollController = ScrollController();

  @override
  void didUpdateWidget(DiffAccessibleViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedElementIndex != widget.selectedElementIndex ||
        oldWidget.groupIndex != widget.groupIndex) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scrollController.hasClients) return;
        final double target = widget.selectedElementIndex * _rowHeight;
        final double max = _scrollController.position.maxScrollExtent;
        _scrollController.jumpTo(target.clamp(0.0, max).toDouble());
      });
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  String _ariaLines(int count) {
    if (count == 0) return 'no lines changed';
    if (count == 1) return '1 line changed';
    return '$count lines changed';
  }

  Widget _action(
    String key,
    String label,
    String semanticLabel,
    VoidCallback onTap,
  ) {
    final TextStyle style = TextStyle(
      color: widget.theme.colors.foreground,
      fontSize: 12,
    );
    return Semantics(
      button: true,
      label: semanticLabel,
      excludeSemantics: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          key: ValueKey<String>(key),
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Text(label, style: style),
          ),
        ),
      ),
    );
  }

  Widget _buildRow(
    DiffAccessibleElement element,
    int index,
    DiffAccessibleGroup group,
  ) {
    final SemiDiffTheme diffTheme = widget.diffTheme;
    final bool selected = index == widget.selectedElementIndex;
    final Color fg = widget.theme.colors.foreground;
    final TextStyle baseStyle = TextStyle(
      color: fg,
      fontSize: 12,
      fontFamily: 'monospace',
      fontFamilyFallback: const <String>['Menlo', 'Consolas', 'monospace'],
    );

    if (element.kind == DiffAccessibleElementKind.header) {
      final LineRange original = group.range.original;
      final LineRange modified = group.range.modified;
      final int diffIndex = widget.groupIndex;
      final int diffsLength = widget.groups.length;
      final String label =
          'Difference ${diffIndex + 1} of $diffsLength: '
          'original line ${original.startLineNumber}, '
          '${_ariaLines(original.length)}, '
          'modified line ${modified.startLineNumber}, '
          '${_ariaLines(modified.length)}';
      return Semantics(
        label: label,
        excludeSemantics: true,
        selected: selected,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            key: ValueKey<String>('diff-review-row-$index'),
            behavior: HitTestBehavior.opaque,
            // Header rows close the viewer without scrolling (upstream
            // `modifiedReveal(undefined)`).
            onTap: () => widget.onRevealElement(element),
            child: Container(
              height: _rowHeight,
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              color: selected
                  ? widget.theme.colors.selection.withValues(alpha: 0.25)
                  : null,
              child: Text(
                '${diffIndex + 1}/$diffsLength: '
                '@@ -${original.startLineNumber},${original.length} '
                '+${modified.startLineNumber},${modified.length} @@',
                style: baseStyle.copyWith(fontWeight: FontWeight.bold),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ),
      );
    }

    final Color? rowColor = switch (element.kind) {
      DiffAccessibleElementKind.added => diffTheme.insertedLine,
      DiffAccessibleElementKind.deleted => diffTheme.removedLine,
      _ => null,
    };
    final String text = element.textFor(
      widget.originalLines,
      widget.modifiedLines,
    );
    final String aria = element.ariaLabelFor(
      widget.originalLines,
      widget.modifiedLines,
    );
    final String originalNumber = element.originalLineNumber?.toString() ?? '';
    final String modifiedNumber = element.modifiedLineNumber?.toString() ?? '';

    return Semantics(
      button: true,
      label: aria,
      excludeSemantics: true,
      selected: selected,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          key: ValueKey<String>('diff-review-row-$index'),
          behavior: HitTestBehavior.opaque,
          onTap: () => widget.onRevealElement(element),
          child: Container(
            height: _rowHeight,
            decoration: BoxDecoration(
              color: rowColor,
              border: selected
                  ? Border.all(color: widget.theme.colors.selection, width: 1)
                  : null,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: <Widget>[
                SizedBox(
                  width: 36,
                  child: Text(
                    originalNumber,
                    style: baseStyle,
                    textAlign: TextAlign.right,
                  ),
                ),
                SizedBox(
                  width: 36,
                  child: Text(
                    modifiedNumber,
                    style: baseStyle,
                    textAlign: TextAlign.right,
                  ),
                ),
                SizedBox(
                  width: 16,
                  child: Text(
                    element.kind == DiffAccessibleElementKind.unchanged
                        ? ''
                        : element.marker,
                    style: baseStyle,
                    textAlign: TextAlign.center,
                  ),
                ),
                Expanded(
                  child: Text(
                    text,
                    style: baseStyle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final DiffAccessibleGroup? group =
        widget.groupIndex >= 0 && widget.groupIndex < widget.groups.length
        ? widget.groups[widget.groupIndex]
        : null;
    return Semantics(
      label: 'Accessible Diff Viewer. Use arrow up and down to navigate.',
      explicitChildNodes: true,
      child: ColoredBox(
        color: widget.theme.colors.background,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Container(
              height: _actionBarHeight,
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: widget.diffTheme.border),
                ),
              ),
              child: Row(
                children: <Widget>[
                  _action(
                    'diff-review-prev',
                    'Previous',
                    'Go to Previous Difference',
                    widget.onPreviousGroup,
                  ),
                  _action(
                    'diff-review-next',
                    'Next',
                    'Go to Next Difference',
                    widget.onNextGroup,
                  ),
                  const Spacer(),
                  _action(
                    'diff-review-close',
                    'Close',
                    'Close',
                    widget.onClose,
                  ),
                ],
              ),
            ),
            Expanded(
              child: group == null
                  ? const SizedBox.shrink()
                  : ListView.builder(
                      key: const ValueKey<String>('diff-review-list'),
                      controller: _scrollController,
                      itemExtent: _rowHeight,
                      itemCount: group.lines.length,
                      itemBuilder: (BuildContext context, int index) =>
                          _buildRow(group.lines[index], index, group),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
