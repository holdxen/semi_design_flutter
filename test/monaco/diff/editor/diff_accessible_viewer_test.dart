// Port of `computeViewElementGroups` / row ARIA labels from upstream
// `src/vs/editor/browser/widget/diffEditor/components/accessibleDiffViewer.ts`.
//
// Upstream asserts the viewer through its widget tests; this port keeps the
// grouping logic pure so the group boundaries, context margins, removed/added
// ordering and ARIA labels can be checked directly, next to the widget tests in
// `semi_diff_editor_navigation_test.dart`.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_accessible_viewer.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_view_model.dart';
import 'package:semi_design_flutter/src/monaco/diff/line_range.dart';
import 'package:semi_design_flutter/src/monaco/diff/range_mapping.dart';

List<String> _lines(int count, {String prefix = 'line'}) => <String>[
  for (int i = 1; i <= count; i++) '$prefix $i',
];

/// Replaces 1-based lines `start..start+count-1` with `[prefix][line]`.
List<String> _changed(
  List<String> lines, {
  required int start,
  required int count,
  required String prefix,
}) {
  final List<String> result = List<String>.of(lines);
  for (int line = start; line < start + count; line++) {
    result[line - 1] = '$prefix$line';
  }
  return result;
}

List<DetailedLineRangeMapping> _changes(
  List<String> original,
  List<String> modified,
) => DiffModel.compute(originalLines: original, modifiedLines: modified).changes;

String _summary(DiffAccessibleGroup group) => group.lines
    .map((DiffAccessibleElement e) {
      switch (e.kind) {
        case DiffAccessibleElementKind.header:
          return 'H';
        case DiffAccessibleElementKind.unchanged:
          return '=${e.originalLineNumber}/${e.modifiedLineNumber}';
        case DiffAccessibleElementKind.deleted:
          return '-${e.originalLineNumber}';
        case DiffAccessibleElementKind.added:
          return '+${e.modifiedLineNumber}';
      }
    })
    .join(' ');

void main() {
  test('groups adjacent changes within 2 * margin and keeps 3 context lines', () {
    final List<String> original = _lines(10);
    final List<String> modified = _changed(
      _changed(original, start: 3, count: 1, prefix: 'm'),
      start: 7,
      count: 1,
      prefix: 'n',
    );
    final List<DiffAccessibleGroup> groups = computeAccessibleDiffViewerGroups(
      _changes(original, modified),
      originalLineCount: 10,
      modifiedLineCount: 10,
    );

    // Gap between the changes is 7 - 4 = 3 < 2 * 3: one group covers both.
    expect(groups, hasLength(1));
    expect(groups.single.range.original, LineRange(3, 8));
    expect(groups.single.range.modified, LineRange(3, 8));
    expect(groups.single.changeIndexes, <int>[0, 1]);
    // 3 context lines before / after, removed before added for each change.
    expect(
      _summary(groups.single),
      'H =1/1 =2/2 -3 +3 =4/4 =5/5 =6/6 -7 +7 =8/8 =9/9 =10/10',
    );
  });

  test('changes farther apart than 2 * margin form separate groups', () {
    final List<String> original = _lines(20);
    final List<String> modified = _changed(
      _changed(original, start: 2, count: 1, prefix: 'm'),
      start: 15,
      count: 1,
      prefix: 'n',
    );
    final List<DiffAccessibleGroup> groups = computeAccessibleDiffViewerGroups(
      _changes(original, modified),
      originalLineCount: 20,
      modifiedLineCount: 20,
    );

    expect(groups, hasLength(2));
    expect(groups[0].changeIndexes, <int>[0]);
    expect(groups[1].changeIndexes, <int>[1]);
    expect(
      _summary(groups[0]),
      'H =1/1 -2 +2 =3/3 =4/4 =5/5',
    );
    expect(
      _summary(groups[1]),
      'H =12/12 =13/13 =14/14 -15 +15 =16/16 =17/17 =18/18',
    );
  });

  test('a pure insertion emits removed-none, added lines and no deleted rows', () {
    final List<String> original = _lines(3);
    final List<String> modified = <String>[
      'line 1',
      'inserted a',
      'inserted b',
      'line 2',
      'line 3',
    ];
    final List<DiffAccessibleGroup> groups = computeAccessibleDiffViewerGroups(
      _changes(original, modified),
      originalLineCount: 3,
      modifiedLineCount: 5,
    );

    expect(groups, hasLength(1));
    expect(
      _summary(groups.single),
      'H =1/1 +2 +3 =2/4 =3/5',
    );
    // The group range keeps original and modified in their named order.
    expect(groups.single.range.original, LineRange(2, 2));
    expect(groups.single.range.modified, LineRange(2, 4));
  });

  test('a pure deletion emits deleted lines and no added rows', () {
    final List<String> original = <String>[
      'line 1',
      'gone a',
      'gone b',
      'line 4',
      'line 5',
    ];
    final List<String> modified = <String>['line 1', 'line 4', 'line 5'];
    final List<DiffAccessibleGroup> groups = computeAccessibleDiffViewerGroups(
      _changes(original, modified),
      originalLineCount: 5,
      modifiedLineCount: 3,
    );

    expect(groups, hasLength(1));
    expect(_summary(groups.single), 'H =1/1 -2 -3 =4/2 =5/3');
    expect(groups.single.range.original, LineRange(2, 4));
    expect(groups.single.range.modified, LineRange(2, 2));
  });

  test('the group range joins the first and last change of the group', () {
    final List<String> original = _lines(12);
    final List<String> modified = _changed(
      _changed(original, start: 3, count: 2, prefix: 'm'),
      start: 7,
      count: 1,
      prefix: 'n',
    );
    final List<DiffAccessibleGroup> groups = computeAccessibleDiffViewerGroups(
      _changes(original, modified),
      originalLineCount: 12,
      modifiedLineCount: 12,
    );

    expect(groups, hasLength(1));
    // First change [3,5), last change [7,8).
    expect(groups.single.range.original, LineRange(3, 8));
    expect(groups.single.range.modified, LineRange(3, 8));
  });

  test('no changes produce no groups', () {
    expect(
      computeAccessibleDiffViewerGroups(
        const <DetailedLineRangeMapping>[],
        originalLineCount: 3,
        modifiedLineCount: 3,
      ),
      isEmpty,
    );
  });

  test('row ARIA labels follow upstream', () {
    const List<String> original = <String>['old', '', 'same'];
    const List<String> modified = <String>['new', '', 'same'];

    const DiffAccessibleElement deleted = DiffAccessibleElement.deleted(
      originalLineNumber: 1,
      changeIndex: 0,
    );
    const DiffAccessibleElement added = DiffAccessibleElement.added(
      modifiedLineNumber: 1,
      changeIndex: 0,
    );
    const DiffAccessibleElement unchanged = DiffAccessibleElement.unchanged(
      originalLineNumber: 3,
      modifiedLineNumber: 3,
    );
    const DiffAccessibleElement shifted = DiffAccessibleElement.unchanged(
      originalLineNumber: 2,
      modifiedLineNumber: 3,
    );
    const DiffAccessibleElement blank = DiffAccessibleElement.added(
      modifiedLineNumber: 2,
      changeIndex: 0,
    );

    expect(deleted.ariaLabelFor(original, modified), '- old original line 1');
    expect(added.ariaLabelFor(original, modified), '+ new modified line 1');
    expect(
      unchanged.ariaLabelFor(original, modified),
      'same unchanged line 3',
    );
    expect(
      shifted.ariaLabelFor(original, modified),
      'same original line 2 modified line 3',
    );
    // Upstream renders an empty line as the word "blank".
    expect(blank.ariaLabelFor(original, modified), '+ blank modified line 2');
  });
}
