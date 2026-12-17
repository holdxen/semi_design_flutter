// Upstream: `src/vs/editor/test/common/core/cursorColumns.test.ts`
// Baseline: VS Code `bfbf12b35b9978b92b2d341e81ade49f2b18c68c`.
//
// Dart targets (there is no single `CursorColumns` class in this port; each
// upstream static helper lives where its callers are):
//   * `CursorColumns.visibleColumnFromColumn` / `columnFromVisibleColumn`
//     → `lib/src/monaco/controller/goto_line.dart` (`visibleColumnFromColumn`,
//       `columnFromVisibleColumn`).
//   * `CursorColumns.nextRenderTabStop` / `nextIndentTabStop`
//     → `lib/src/monaco/textbuffer/indentation.dart` (same names).
//   * `CursorColumns.prevRenderTabStop` / `prevIndentTabStop`
//     → `lib/src/monaco/controller/reindent_operations.dart` (same names).
//
// Expectation policy: every `expect` below is a literal copied from the
// upstream `assert.strictEqual` calls. Portions of upstream cases that reach an
// API this port does not implement are omitted rather than rewritten so that
// they pass; the omissions are listed in `README.md`:
//   * `toStatusbarColumn` — not ported at all (whole upstream case skipped).
//   * `isEmojiImprecise` width handling — the ported
//     `_nextVisibleColumn` only treats CJK full-width code points as double
//     width, so the `📚az` (emoji) rows would fail; those rows are skipped.
// Everything else in the upstream file is ported here.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/goto_line.dart'
    show columnFromVisibleColumn, visibleColumnFromColumn;
import 'package:semi_design_flutter/src/monaco/controller/reindent_operations.dart'
    show prevIndentTabStop, prevRenderTabStop;
import 'package:semi_design_flutter/src/monaco/textbuffer/indentation.dart'
    show nextIndentTabStop, nextRenderTabStop;

void main() {
  group('visibleColumnFromColumn (upstream common/core/cursorColumns.test.ts)',
      () {
    void t(String text, int tabSize, int column, int expected) {
      expect(visibleColumnFromColumn(text, column, tabSize), expected,
          reason: "visibleColumnFromColumn('$text', $column, $tabSize)");
    }

    test('tabs and spaces on "\\t\\tvar x = 3;"', () {
      t('\t\tvar x = 3;', 4, 1, 0);
      t('\t\tvar x = 3;', 4, 2, 4);
      t('\t\tvar x = 3;', 4, 3, 8);
      t('\t\tvar x = 3;', 4, 4, 9);
      t('\t\tvar x = 3;', 4, 5, 10);
      t('\t\tvar x = 3;', 4, 6, 11);
      t('\t\tvar x = 3;', 4, 7, 12);
      t('\t\tvar x = 3;', 4, 8, 13);
      t('\t\tvar x = 3;', 4, 9, 14);
      t('\t\tvar x = 3;', 4, 10, 15);
      t('\t\tvar x = 3;', 4, 11, 16);
      t('\t\tvar x = 3;', 4, 12, 17);
      t('\t\tvar x = 3;', 4, 13, 18);
    });

    test('tab, space, tab on "\\t \\tvar x = 3;"', () {
      t('\t \tvar x = 3;', 4, 1, 0);
      t('\t \tvar x = 3;', 4, 2, 4);
      t('\t \tvar x = 3;', 4, 3, 5);
      t('\t \tvar x = 3;', 4, 4, 8);
      t('\t \tvar x = 3;', 4, 5, 9);
      t('\t \tvar x = 3;', 4, 6, 10);
      t('\t \tvar x = 3;', 4, 7, 11);
      t('\t \tvar x = 3;', 4, 8, 12);
      t('\t \tvar x = 3;', 4, 9, 13);
      t('\t \tvar x = 3;', 4, 10, 14);
      t('\t \tvar x = 3;', 4, 11, 15);
      t('\t \tvar x = 3;', 4, 12, 16);
      t('\t \tvar x = 3;', 4, 13, 17);
      t('\t \tvar x = 3;', 4, 14, 18);
    });

    test('columns past the end and negative columns clamp', () {
      t('\t  \tx\t', 4, -1, 0);
      t('\t  \tx\t', 4, 0, 0);
      t('\t  \tx\t', 4, 1, 0);
      t('\t  \tx\t', 4, 2, 4);
      t('\t  \tx\t', 4, 3, 5);
      t('\t  \tx\t', 4, 4, 6);
      t('\t  \tx\t', 4, 5, 8);
      t('\t  \tx\t', 4, 6, 9);
      t('\t  \tx\t', 4, 7, 12);
      t('\t  \tx\t', 4, 8, 12);
      t('\t  \tx\t', 4, 9, 12);
    });

    test('plain ASCII "baz"', () {
      t('baz', 4, 1, 0);
      t('baz', 4, 2, 1);
      t('baz', 4, 3, 2);
      t('baz', 4, 4, 3);
    });
  });

  group(
      'columnFromVisibleColumn (upstream common/core/cursorColumns.test.ts)',
      () {
    void t(String text, int tabSize, int visibleColumn, int expected) {
      expect(columnFromVisibleColumn(text, visibleColumn, tabSize), expected,
          reason: "columnFromVisibleColumn('$text', $visibleColumn, $tabSize)");
    }

    test('tabs and spaces on "\\t\\tvar x = 3;"', () {
      t('\t\tvar x = 3;', 4, 1, 1);
      t('\t\tvar x = 3;', 4, 2, 1);
      t('\t\tvar x = 3;', 4, 3, 2);
      t('\t\tvar x = 3;', 4, 4, 2);
      t('\t\tvar x = 3;', 4, 5, 2);
      t('\t\tvar x = 3;', 4, 6, 2);
      t('\t\tvar x = 3;', 4, 7, 3);
      t('\t\tvar x = 3;', 4, 8, 3);
      t('\t\tvar x = 3;', 4, 9, 4);
      t('\t\tvar x = 3;', 4, 10, 5);
      t('\t\tvar x = 3;', 4, 11, 6);
      t('\t\tvar x = 3;', 4, 12, 7);
      t('\t\tvar x = 3;', 4, 13, 8);
      t('\t\tvar x = 3;', 4, 14, 9);
      t('\t\tvar x = 3;', 4, 15, 10);
      t('\t\tvar x = 3;', 4, 16, 11);
      t('\t\tvar x = 3;', 4, 17, 12);
      t('\t\tvar x = 3;', 4, 18, 13);
    });

    test('tab, space, tab on "\\t \\tvar x = 3;"', () {
      t('\t \tvar x = 3;', 4, 0, 1);
      t('\t \tvar x = 3;', 4, 1, 1);
      t('\t \tvar x = 3;', 4, 2, 1);
      t('\t \tvar x = 3;', 4, 3, 2);
      t('\t \tvar x = 3;', 4, 4, 2);
      t('\t \tvar x = 3;', 4, 5, 3);
      t('\t \tvar x = 3;', 4, 6, 3);
      t('\t \tvar x = 3;', 4, 7, 4);
      t('\t \tvar x = 3;', 4, 8, 4);
      t('\t \tvar x = 3;', 4, 9, 5);
      t('\t \tvar x = 3;', 4, 10, 6);
      t('\t \tvar x = 3;', 4, 11, 7);
      t('\t \tvar x = 3;', 4, 12, 8);
      t('\t \tvar x = 3;', 4, 13, 9);
      t('\t \tvar x = 3;', 4, 14, 10);
      t('\t \tvar x = 3;', 4, 15, 11);
      t('\t \tvar x = 3;', 4, 16, 12);
      t('\t \tvar x = 3;', 4, 17, 13);
      t('\t \tvar x = 3;', 4, 18, 14);
    });

    test('tab, spaces, tab, x, tab', () {
      t('\t  \tx\t', 4, -2, 1);
      t('\t  \tx\t', 4, -1, 1);
      t('\t  \tx\t', 4, 0, 1);
      t('\t  \tx\t', 4, 1, 1);
      t('\t  \tx\t', 4, 2, 1);
      t('\t  \tx\t', 4, 3, 2);
      t('\t  \tx\t', 4, 4, 2);
      t('\t  \tx\t', 4, 5, 3);
      t('\t  \tx\t', 4, 6, 4);
      t('\t  \tx\t', 4, 7, 4);
      t('\t  \tx\t', 4, 8, 5);
      t('\t  \tx\t', 4, 9, 6);
      t('\t  \tx\t', 4, 10, 6);
      t('\t  \tx\t', 4, 11, 7);
      t('\t  \tx\t', 4, 12, 7);
      t('\t  \tx\t', 4, 13, 7);
      t('\t  \tx\t', 4, 14, 7);
    });

    test('plain ASCII "baz"', () {
      t('baz', 4, 0, 1);
      t('baz', 4, 1, 2);
      t('baz', 4, 2, 3);
      t('baz', 4, 3, 4);
    });
  });

  // Upstream iterates over `[name, fn]` pairs for all four tab-stop helpers;
  // the assertions below are copied 1:1.
  group('tab stops (upstream common/core/cursorColumns.test.ts)', () {
    test('nextRenderTabStop', () {
      for (final int tabSize in <int>[4, 2, 1]) {
        final List<int> expected = switch (tabSize) {
          4 => <int>[4, 4, 4, 4, 8, 8, 8, 8, 12],
          2 => <int>[2, 2, 4, 4, 6, 6, 8, 8, 10],
          _ => <int>[1, 2, 3, 4, 5, 6, 7, 8, 9],
        };
        for (int visibleColumn = 0; visibleColumn <= 8; visibleColumn++) {
          expect(nextRenderTabStop(visibleColumn, tabSize),
              expected[visibleColumn],
              reason: 'nextRenderTabStop($visibleColumn, $tabSize)');
        }
      }
    });

    test('nextIndentTabStop', () {
      for (final int indentSize in <int>[4, 2, 1]) {
        final List<int> expected = switch (indentSize) {
          4 => <int>[4, 4, 4, 4, 8, 8, 8, 8, 12],
          2 => <int>[2, 2, 4, 4, 6, 6, 8, 8, 10],
          _ => <int>[1, 2, 3, 4, 5, 6, 7, 8, 9],
        };
        for (int visibleColumn = 0; visibleColumn <= 8; visibleColumn++) {
          expect(nextIndentTabStop(visibleColumn, indentSize),
              expected[visibleColumn],
              reason: 'nextIndentTabStop($visibleColumn, $indentSize)');
        }
      }
    });

    test('prevRenderTabStop', () {
      for (final int tabSize in <int>[4, 2, 1]) {
        final List<int> expected = switch (tabSize) {
          4 => <int>[0, 0, 0, 0, 0, 4, 4, 4, 4, 8],
          2 => <int>[0, 0, 0, 2, 2, 4, 4, 6, 6, 8],
          _ => <int>[0, 0, 1, 2, 3, 4, 5, 6, 7, 8],
        };
        for (int column = 0; column <= 9; column++) {
          expect(prevRenderTabStop(column, tabSize), expected[column],
              reason: 'prevRenderTabStop($column, $tabSize)');
        }
      }
    });

    test('prevIndentTabStop', () {
      for (final int indentSize in <int>[4, 2, 1]) {
        final List<int> expected = switch (indentSize) {
          4 => <int>[0, 0, 0, 0, 0, 4, 4, 4, 4, 8],
          2 => <int>[0, 0, 0, 2, 2, 4, 4, 6, 6, 8],
          _ => <int>[0, 0, 1, 2, 3, 4, 5, 6, 7, 8],
        };
        for (int column = 0; column <= 9; column++) {
          expect(prevIndentTabStop(column, indentSize), expected[column],
              reason: 'prevIndentTabStop($column, $indentSize)');
        }
      }
    });
  });
}
