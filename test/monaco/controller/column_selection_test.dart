// Port of upstream `ColumnSelection` (`src/vs/editor/common/cursor/
// cursorColumnSelection.ts:12-117`) + `IColumnSelectData`
// (`common/cursorCommon.ts:22-28`) and the `cursorColumnSelect*` core command
// handlers (`browser/coreCommands.ts:413-580`).
//
// The placeholder `ColumnSelectModel` below plays the role of upstream's
// `ICursorSimpleModel`: only `getLineContent`, `getLineMaxColumn` and
// `getLineCount` are read by `ColumnSelection`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/column_selection.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/goto_line.dart'
    show columnFromVisibleColumn, visibleColumnFromColumn;
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

class _LinesModel implements ColumnSelectModel {
  _LinesModel(this.lines);

  final List<String> lines;

  @override
  int get lineCount => lines.length;

  @override
  String getLineContent(int lineNumber) => lines[lineNumber - 1];

  @override
  int getLineMaxColumn(int lineNumber) => lines[lineNumber - 1].length + 1;
}

Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));
Selection sel(int sl, int sc, int pl, int pc) => Selection(sl, sc, pl, pc);

void main() {
  group('ColumnSelection.columnSelect (cursorColumnSelection.ts:12-77)', () {
    test('ASCII rectangle matches upstream SingleCursorState orientation', () {
      // Each line: anchor at the start (fromVisibleColumn), active end at
      // toVisibleColumn. `SingleCursorState._computeSelection` creates a
      // forward selection from selectionStart to position.
      final ColumnSelectResult result = columnSelect(
        model: _LinesModel(<String>['abcdef', 'abcdef', 'abcdef']),
        fromLineNumber: 1,
        fromVisibleColumn: 1,
        toLineNumber: 3,
        toVisibleColumn: 3,
        tabSize: 4,
      );
      expect(result.viewStates, <Selection>[
        sel(1, 2, 1, 4),
        sel(2, 2, 2, 4),
        sel(3, 2, 3, 4),
      ]);
      expect(result.reversed, isFalse);
      expect(result.fromLineNumber, 1);
      expect(result.fromVisualColumn, 1);
      expect(result.toLineNumber, 3);
      expect(result.toVisualColumn, 3);
    });

    test('tabs expand to visible columns, not model columns', () {
      // Line 1 starts with a tab (visible columns 0..4), line 2 is "abcdef".
      // In *model* columns columns 1..3 would land on "ab"/"cd"/"ef" on line 2;
      // in visible columns 1..3 map to model columns 2..4 on the tabbed line
      // and 2..4 on the ASCII line.
      final ColumnSelectResult result = columnSelect(
        model: _LinesModel(<String>['\tabcde', 'abcdef']),
        fromLineNumber: 1,
        fromVisibleColumn: 1,
        toLineNumber: 2,
        toVisibleColumn: 3,
        tabSize: 4,
      );
      // Upstream `columnFromVisibleColumn`: visible 1 is inside the tab
      // (0..4), beforeDelta=1 < afterDelta=3, so it picks the tab start
      // (model column 1); visible 3 picks the tab end (model column 2).
      expect(result.viewStates, <Selection>[sel(1, 1, 1, 2), sel(2, 2, 2, 4)]);
    });

    test('full-width CJK chars count as two visible columns', () {
      // "中中a": visible columns are 中=0..2, 中=2..4, a=4..5.
      // visible 2..3 => start column 3 (after first 中), end column 3.
      final ColumnSelectResult result = columnSelect(
        model: _LinesModel(<String>['中中a', 'xxxx']),
        fromLineNumber: 1,
        fromVisibleColumn: 2,
        toLineNumber: 2,
        toVisibleColumn: 3,
        tabSize: 4,
      );
      // Visible 2 is the boundary after the first 中 (column 2: beforeDelta=2,
      // afterDelta=0 picks the after boundary); visible 3 ties inside the
      // second 中 (1 vs 1 -> beforeColumn=2).
      expect(result.viewStates, <Selection>[sel(1, 2, 1, 2), sel(2, 3, 2, 4)]);
    });

    test('emoji count as two visible columns (isEmojiImprecise)', () {
      // "📚az": visible columns are 📚=0..2, a=2..3, z=3..4.
      final ColumnSelectResult result = columnSelect(
        model: _LinesModel(<String>['📚az', 'xxxx']),
        fromLineNumber: 1,
        fromVisibleColumn: 2,
        toLineNumber: 2,
        toVisibleColumn: 3,
        tabSize: 4,
      );
      expect(result.viewStates, <Selection>[sel(1, 3, 1, 4), sel(2, 3, 2, 4)]);
    });

    test('lines shorter than the visible range are skipped (LTR)', () {
      // Upstream skips a line if visibleEndColumn < fromVisibleColumn
      // (`cursorColumnSelection.ts:43-45`) or visibleStartColumn >
      // toVisibleColumn (`:40-42`).
      final ColumnSelectResult result = columnSelect(
        model: _LinesModel(<String>['abcdef', 'x', 'abcdef']),
        fromLineNumber: 1,
        fromVisibleColumn: 2,
        toLineNumber: 3,
        toVisibleColumn: 4,
        tabSize: 4,
      );
      // Line 2 ("x") is 1 visible column long; visually 1 < 2 so it is skipped.
      expect(result.viewStates, <Selection>[sel(1, 3, 1, 5), sel(3, 3, 3, 5)]);
    });

    test('lines after the visible range are skipped on the right (RTL)', () {
      // RTL: fromVisibleColumn > toVisibleColumn. A line whose start visible
      // column is below toVisibleColumn is skipped (`:48-51`).
      final ColumnSelectResult result = columnSelect(
        model: _LinesModel(<String>['abcdef', 'abcdef']),
        fromLineNumber: 1,
        fromVisibleColumn: 4,
        toLineNumber: 2,
        toVisibleColumn: 2,
        tabSize: 4,
      );
      // visible 4 -> model column 5, visible 2 -> model column 3.
      expect(result.viewStates, <Selection>[sel(1, 5, 1, 3), sel(2, 5, 2, 3)]);
    });

    test('RTL skips lines shorter than toVisibleColumn', () {
      final ColumnSelectResult result = columnSelect(
        model: _LinesModel(<String>['abcdef', 'xy', 'abcdef']),
        fromLineNumber: 1,
        fromVisibleColumn: 4,
        toLineNumber: 3,
        toVisibleColumn: 0,
        tabSize: 4,
      );
      // Line 2 ("xy") has max visible column 2; start visible 1 is > 0 so it
      // qualifies under the RTL rules (visibleEnd > fromVisibleColumn skip is
      // false because 2 <= 4, visibleStart < toVisibleColumn (0) is false).
      expect(result.viewStates.length, 3);
    });

    test('fallback to lineMaxColumn when no line qualifies', () {
      // fromVisibleColumn 10..12 is past every line's visible extent.
      final ColumnSelectResult result = columnSelect(
        model: _LinesModel(<String>['ab', 'cde']),
        fromLineNumber: 1,
        fromVisibleColumn: 10,
        toLineNumber: 2,
        toVisibleColumn: 12,
        tabSize: 4,
      );
      // `cursorColumnSelection.ts:55-66`: all lines get caret at max column.
      expect(result.viewStates, <Selection>[
        Selection(1, 3, 1, 3),
        Selection(2, 4, 2, 4),
      ]);
    });

    test('fallback on a single line past the end', () {
      final ColumnSelectResult result = columnSelect(
        model: _LinesModel(<String>['ab', 'abcdef', 'x']),
        fromLineNumber: 1,
        fromVisibleColumn: 8,
        toLineNumber: 1,
        toVisibleColumn: 10,
        tabSize: 4,
      );
      // The skip rules would reject all three, but the fallback in upstream
      // only covers the from..to line range (line 1).
      expect(result.viewStates, <Selection>[Selection(1, 3, 1, 3)]);
    });

    test('reversed anchor emits states in reverse line order', () {
      // fromLineNumber > toLineNumber: the loop walks lines 3,2,1 and the
      // result carries reversed: true.
      final ColumnSelectResult result = columnSelect(
        model: _LinesModel(<String>['abcdef', 'abcdef', 'abcdef']),
        fromLineNumber: 3,
        fromVisibleColumn: 1,
        toLineNumber: 1,
        toVisibleColumn: 3,
        tabSize: 4,
      );
      expect(result.reversed, isTrue);
      expect(result.viewStates, <Selection>[
        sel(3, 2, 3, 4),
        sel(2, 2, 2, 4),
        sel(1, 2, 1, 4),
      ]);
    });

    test('empty visible range (from == to) produces carets', () {
      final ColumnSelectResult result = columnSelect(
        model: _LinesModel(<String>['abcdef', 'abcdef']),
        fromLineNumber: 2,
        fromVisibleColumn: 2,
        toLineNumber: 1,
        toVisibleColumn: 2,
        tabSize: 4,
      );
      expect(result.viewStates, <Selection>[sel(2, 3, 2, 3), sel(1, 3, 1, 3)]);
    });

    test('visible column mid-tab selects the closest tab boundary', () {
      // On "\tabc": visible column 2 is inside the tab (0..4). Upstream's
      // `columnFromVisibleColumn` picks the closest boundary: beforeDelta=2,
      // afterDelta=2, afterDelta < beforeDelta is false -> beforeColumn (1).
      // So visible 2..6 over "\tabcdef" -> model columns 1..6.
      final ColumnSelectResult result = columnSelect(
        model: _LinesModel(<String>['\tabcdef']),
        fromLineNumber: 1,
        fromVisibleColumn: 2,
        toLineNumber: 1,
        toVisibleColumn: 6,
        tabSize: 4,
      );
      // visible 2 ties inside the tab (2 vs 2) -> beforeColumn=1; visible 6
      // lands after "ab" -> model column 4.
      expect(result.viewStates, <Selection>[Selection(1, 1, 1, 4)]);
    });
  });

  group('CursorColumns emoji rows (cursorColumns.test.ts:70-76,196-203)', () {
    // Previously skipped by `cursor_columns_upstream_test.dart` because the
    // port lacked `strings.isEmojiImprecise`; the column-selection port adds
    // it to `goto_line.dart`'s visible-column helpers.
    test('visibleColumnFromColumn on emoji line', () {
      expect(visibleColumnFromColumn('📚az', 1, 4), 0);
      expect(visibleColumnFromColumn('📚az', 2, 4), 1);
      expect(visibleColumnFromColumn('📚az', 3, 4), 2);
      expect(visibleColumnFromColumn('📚az', 4, 4), 3);
      expect(visibleColumnFromColumn('📚az', 5, 4), 4);
    });

    test('columnFromVisibleColumn on emoji line', () {
      expect(columnFromVisibleColumn('📚az', 0, 4), 1);
      expect(columnFromVisibleColumn('📚az', 1, 4), 1);
      expect(columnFromVisibleColumn('📚az', 2, 4), 3);
      expect(columnFromVisibleColumn('📚az', 3, 4), 4);
      expect(columnFromVisibleColumn('📚az', 4, 4), 5);
    });
  });

  group('ColumnSelection.columnSelectLeft/Right/Up/Down', () {
    ColumnSelectData initial({int from = 1, int to = 2}) => ColumnSelectData(
      fromViewLineNumber: from,
      fromViewVisualColumn: 2,
      toViewLineNumber: to,
      toViewVisualColumn: 4,
    );

    test('columnSelectLeft decrements toViewVisualColumn only', () {
      final ColumnSelectResult result = columnSelectLeft(
        model: _LinesModel(<String>['abcdef', 'abcdef', 'abcdef']),
        prevColumnSelectData: initial(),
        tabSize: 4,
      );
      expect(result.toVisualColumn, 3);
      expect(result.fromVisualColumn, 2);
      expect(result.toLineNumber, 2);
      expect(result.fromLineNumber, 1);
    });

    test('columnSelectLeft stops at 0', () {
      final ColumnSelectResult result = columnSelectLeft(
        model: _LinesModel(<String>['abcdef', 'abcdef']),
        prevColumnSelectData: const ColumnSelectData(
          fromViewLineNumber: 1,
          fromViewVisualColumn: 2,
          toViewLineNumber: 2,
          toViewVisualColumn: 0,
        ),
        tabSize: 4,
      );
      expect(result.toVisualColumn, 0);
    });

    test('columnSelectRight increments toViewVisualColumn to the max line', () {
      final _LinesModel model = _LinesModel(<String>['ab', 'abcdefgh']);
      final ColumnSelectResult result = columnSelectRight(
        model: model,
        prevColumnSelectData: const ColumnSelectData(
          fromViewLineNumber: 1,
          fromViewVisualColumn: 1,
          toViewLineNumber: 2,
          toViewVisualColumn: 2,
        ),
        tabSize: 4,
      );
      expect(result.toVisualColumn, 3);
    });

    test('columnSelectRight stops at the max visible line end', () {
      final _LinesModel model = _LinesModel(<String>['ab', 'abcdefgh']);
      final ColumnSelectResult result = columnSelectRight(
        model: model,
        prevColumnSelectData: const ColumnSelectData(
          fromViewLineNumber: 1,
          fromViewVisualColumn: 1,
          toViewLineNumber: 2,
          toViewVisualColumn: 8,
        ),
        tabSize: 4,
      );
      expect(result.toVisualColumn, 8);
    });

    test('columnSelectRight uses visible columns for tabbed line ends', () {
      // "\t" line max visible column is 4; "ab" is 2. The maximum is 4.
      final _LinesModel model = _LinesModel(<String>['\t', 'ab']);
      final ColumnSelectResult result = columnSelectRight(
        model: model,
        prevColumnSelectData: const ColumnSelectData(
          fromViewLineNumber: 1,
          fromViewVisualColumn: 1,
          toViewLineNumber: 2,
          toViewVisualColumn: 3,
        ),
        tabSize: 4,
      );
      expect(result.toVisualColumn, 4);
    });

    test('columnSelectUp moves toViewLineNumber up by 1 or pageSize', () {
      final _LinesModel model = _LinesModel(<String>[
        'abcdef',
        'abcdef',
        'abcdef',
        'abcdef',
        'abcdef',
      ]);
      final ColumnSelectData prev = const ColumnSelectData(
        fromViewLineNumber: 2,
        fromViewVisualColumn: 1,
        toViewLineNumber: 5,
        toViewVisualColumn: 3,
      );
      final ColumnSelectResult single = columnSelectUp(
        model: model,
        prevColumnSelectData: prev,
        pageSize: 2,
        tabSize: 4,
      );
      expect(single.toLineNumber, 4);
      expect(single.fromLineNumber, 2);

      final ColumnSelectResult paged = columnSelectUp(
        model: model,
        prevColumnSelectData: prev,
        pageSize: 2,
        tabSize: 4,
        isPaged: true,
      );
      expect(paged.toLineNumber, 3);
    });

    test('columnSelectUp clamps at line 1', () {
      final _LinesModel model = _LinesModel(<String>['abcdef', 'abcdef']);
      final ColumnSelectResult result = columnSelectUp(
        model: model,
        prevColumnSelectData: const ColumnSelectData(
          fromViewLineNumber: 1,
          fromViewVisualColumn: 1,
          toViewLineNumber: 2,
          toViewVisualColumn: 3,
        ),
        pageSize: 10,
        tabSize: 4,
        isPaged: true,
      );
      expect(result.toLineNumber, 1);
    });

    test('columnSelectDown moves toViewLineNumber down by 1 or pageSize', () {
      final _LinesModel model = _LinesModel(<String>[
        'abcdef',
        'abcdef',
        'abcdef',
        'abcdef',
        'abcdef',
      ]);
      final ColumnSelectData prev = const ColumnSelectData(
        fromViewLineNumber: 1,
        fromViewVisualColumn: 1,
        toViewLineNumber: 2,
        toViewVisualColumn: 3,
      );
      expect(
        columnSelectDown(
          model: model,
          prevColumnSelectData: prev,
          pageSize: 2,
          tabSize: 4,
        ).toLineNumber,
        3,
      );
      expect(
        columnSelectDown(
          model: model,
          prevColumnSelectData: prev,
          pageSize: 2,
          tabSize: 4,
          isPaged: true,
        ).toLineNumber,
        4,
      );
    });

    test('columnSelectDown clamps at the line count', () {
      final _LinesModel model = _LinesModel(<String>['abcdef', 'abcdef']);
      final ColumnSelectResult result = columnSelectDown(
        model: model,
        prevColumnSelectData: const ColumnSelectData(
          fromViewLineNumber: 1,
          fromViewVisualColumn: 1,
          toViewLineNumber: 2,
          toViewVisualColumn: 3,
        ),
        pageSize: 10,
        tabSize: 4,
        isPaged: true,
      );
      expect(result.toLineNumber, 2);
    });
  });

  group('columnSelectDataFromSelection', () {
    test('synthesizes visible columns from the anchor and active end', () {
      final ColumnSelectData data = columnSelectDataFromSelection(
        model: _LinesModel(<String>['\tabc', 'abcdef']),
        primarySelection: sel(1, 2, 2, 4),
        tabSize: 4,
      );
      expect(data.isReal, isFalse);
      // Anchor (1,2): line 1 "\tabc", after tab = visible 4.
      expect(data.fromViewLineNumber, 1);
      expect(data.fromViewVisualColumn, 4);
      expect(data.toViewLineNumber, 2);
      expect(data.toViewVisualColumn, 3);
    });
  });

  group(
    'controller cursorColumnSelect* commands (coreCommands.ts:413-580)',
    () {
      test('uses visible columns for tabbed lines (upstream tab case)', () {
        final MonacoEditorController controller = MonacoEditorController(
          text: '\tabcde\nabcdef',
          options: MonacoEditorOptions(tabSize: 4),
        );
        addTearDown(controller.dispose);
        // Cursor at line 2, visible column 1 => model column 2 on "abcdef".
        controller.setSelections(<Selection>[caret(2, 2)]);
        controller.executeCommand('cursorColumnSelectUp');
        // The anchor is the current position (line 2), the active end moves to
        // line 1 with the same *visible* column. On "\tabcde" visible column 1
        // maps to model column 2 (just after the tab).
        final List<Selection> selections = controller.selections;
        // Upstream order is from-line-first (line 2, the anchor) then line 1;
        // the port's `CursorCollection` keeps cursors ascending with index 0 as
        // the primary, so line 1 comes first (same order as the pre-existing
        // `multicursor_commands_test.dart` cases).
        expect(selections, <Selection>[sel(1, 1, 1, 1), sel(2, 2, 2, 2)]);
        // Column-select right increments the active visible column to 2; the
        // anchor line 2 ("abcdef") now covers visible 1..2 -> (2,2)-(2,3), but
        // line 1 "\tabcde" no longer covers visible column 1 (its tab boundary
        // at visible 1 maps to model column 1 with visible start/end 0), so
        // upstream's LTR skip drops it.
        controller.executeCommand('cursorColumnSelectRight');
        expect(controller.selections, <Selection>[sel(2, 2, 2, 3)]);
      });

      test('tabs versus model columns: a mid-tab visible column differs', () {
        final MonacoEditorController controller = MonacoEditorController(
          text: '\tabc\nabcdef',
          options: MonacoEditorOptions(tabSize: 4),
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[caret(1, 2)]);
        // On "\tabc", model column 2 is visible column 4. Moving down keeps
        // visible column 4 -> model column 5 on "abcdef".
        controller.executeCommand('cursorColumnSelectDown');
        expect(controller.selections, <Selection>[
          sel(1, 2, 1, 2),
          sel(2, 5, 2, 5),
        ]);
      });

      test('wide characters count as two visible columns', () {
        final MonacoEditorController controller = MonacoEditorController(
          text: '中中a\nxxxx',
          options: MonacoEditorOptions(tabSize: 4),
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[caret(1, 3)]);
        // On "中中a" model column 3 is visible column 4 (after two 中).
        controller.executeCommand('cursorColumnSelectDown');
        expect(controller.selections, <Selection>[
          sel(1, 3, 1, 3),
          sel(2, 5, 2, 5),
        ]);
      });

      test('shift-up keeps anchor on the original line (reversed order)', () {
        final MonacoEditorController controller = MonacoEditorController(
          text: 'abcdef\nabcdef\nabcdef',
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[caret(3, 3)]);
        controller.executeCommand('cursorColumnSelectUp');
        expect(controller.selections, <Selection>[
          sel(2, 3, 2, 3),
          sel(3, 3, 3, 3),
        ]);
        controller.executeCommand('cursorColumnSelectLeft');
        expect(controller.selections, <Selection>[
          sel(2, 3, 2, 2),
          sel(3, 3, 3, 2),
        ]);
      });

      test('columnSelectRight uses visible line-end width with tabs', () {
        final MonacoEditorController controller = MonacoEditorController(
          text: '\tab\nab',
          options: MonacoEditorOptions(tabSize: 4),
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[caret(1, 2)]);
        controller.executeCommand('cursorColumnSelectDown');
        // From visible 4 to line 2 visible 4 (max of "\tab" visible 6? no -
        // max visible line end across lines 1..2: "\tab" = 6, "ab" = 2 -> 6).
        controller.executeCommand('cursorColumnSelectRight');
        // Incrementing toViewVisualColumn from 4 to 5 yields model column 2..3
        // on line 1 ("\tab"), but line 2 "ab" only reaches visible column 2 and
        // is skipped by upstream's LTR rule (`visibleEndColumn <
        // fromVisibleColumn`).
        expect(controller.selections, <Selection>[sel(1, 2, 1, 3)]);
      });

      test('empty model produces no selections', () {
        final MonacoEditorController controller = MonacoEditorController(
          text: '',
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[caret(1, 1)]);
        controller.executeCommand('cursorColumnSelectDown');
        expect(controller.selections, <Selection>[caret(1, 1)]);
      });
    },
  );

  group(
    'cursorColumnSelectPageUp/Down pageSize (cursorCommon.ts:129)',
    () {
      // Upstream `CursorConfiguration.pageSize` is
      // `Math.max(1, Math.floor(layoutInfo.height / this.lineHeight) - 2)`
      // (`cursorCommon.ts:129`), and `ColumnSelection.columnSelectUp/Down`
      // step by `config.pageSize` when paged (`cursorColumnSelection.ts:107,
      // 113`). The hosting view passes `viewportLines = floor(height /
      // lineHeight)` (`view_layout.dart:903` `lineCountForViewportHeight`),
      // so the paged step is `viewportLines - 2` clamped to 1 — never the
      // raw viewport line count.
      MonacoEditorController lines(int count) => MonacoEditorController(
        text: List<String>.generate(
          count,
          (int i) => 'line${i + 1}',
        ).join('\n'),
      );

      test('page down steps by viewportLines - 2, not viewportLines', () {
        final MonacoEditorController controller = lines(20);
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[caret(1, 3)]);
        // viewportLines 10 -> upstream pageSize = max(1, 10 - 2) = 8.
        controller.executeCommand('cursorColumnSelectPageDown', 10);
        expect(controller.selections, hasLength(9));
        expect(controller.selections.first, sel(1, 3, 1, 3));
        expect(controller.selections.last, sel(9, 3, 9, 3));
      });

      test('page up steps by viewportLines - 2 from the active line', () {
        final MonacoEditorController controller = lines(20);
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[caret(10, 3)]);
        controller.executeCommand('cursorColumnSelectPageUp', 10);
        expect(controller.selections, hasLength(9));
        expect(controller.selections.first, sel(2, 3, 2, 3));
        expect(controller.selections.last, sel(10, 3, 10, 3));
      });

      test('a viewport of two lines still moves at least one line', () {
        final MonacoEditorController controller = lines(20);
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[caret(1, 3)]);
        // viewportLines 2 -> pageSize = max(1, 2 - 2) = 1.
        controller.executeCommand('cursorColumnSelectPageDown', 2);
        expect(controller.selections, <Selection>[
          sel(1, 3, 1, 3),
          sel(2, 3, 2, 3),
        ]);
      });

      test('without a viewport argument the page still moves one line', () {
        final MonacoEditorController controller = lines(20);
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[caret(1, 3)]);
        controller.executeCommand('cursorColumnSelectPageDown');
        expect(controller.selections, <Selection>[
          sel(1, 3, 1, 3),
          sel(2, 3, 2, 3),
        ]);
      });
    },
  );
}
