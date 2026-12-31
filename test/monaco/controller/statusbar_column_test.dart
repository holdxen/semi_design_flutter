// Port of the `toStatusbarColumn` oracle
// (`src/vs/editor/test/common/core/cursorColumns.test.ts:72-115`) and of its
// status bar consumer `ICodeEditor.getStatusbarColumn`
// (`browser/widget/codeEditor/codeEditorWidget.ts:655-661`).
//
// `CursorColumns.toStatusbarColumn` (`common/core/cursorColumns.ts:61-77`)
// walks the UTF-16 prefix `lineContent.substring(0, min(column - 1, length))`
// with a *code point* iterator (no grapheme clustering, unlike
// `visibleColumnFromColumn`'s `GraphemeIterator`): a tab advances to the next
// render tab stop (`nextRenderTabStop`), every other code point — CJK and
// emoji included — counts exactly one, and the trailing `result + 1` makes the
// status bar value 1-based.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/cursor_columns.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

void main() {
  group('toStatusbarColumn (cursorColumns.test.ts:72-115)', () {
    void t(String text, int tabSize, int column, int expected) {
      expect(
        toStatusbarColumn(text, column, tabSize),
        expected,
        reason: "toStatusbarColumn('$text', $tabSize, $column) == $expected",
      );
    }

    test('spaces are one status bar column each', () {
      t('    spaces', 4, 1, 1);
      t('    spaces', 4, 2, 2);
      t('    spaces', 4, 3, 3);
      t('    spaces', 4, 4, 4);
      t('    spaces', 4, 5, 5);
      t('    spaces', 4, 6, 6);
      t('    spaces', 4, 7, 7);
      t('    spaces', 4, 8, 8);
      t('    spaces', 4, 9, 9);
      t('    spaces', 4, 10, 10);
      t('    spaces', 4, 11, 11);
    });

    test('a tab advances to the next render tab stop', () {
      t('\ttab', 4, 1, 1);
      t('\ttab', 4, 2, 5);
      t('\ttab', 4, 3, 6);
      t('\ttab', 4, 4, 7);
      t('\ttab', 4, 5, 8);
    });

    test('astral code points count one per code point, half pairs one', () {
      // '𐌀𐌁𐌂𐌃𐌄𐌅𐌆' is 7 code points / 14 UTF-16 units: a column that splits a
      // surrogate pair still sees the lone surrogate as one column.
      t('𐌀𐌁𐌂𐌃𐌄𐌅𐌆', 4, 1, 1);
      t('𐌀𐌁𐌂𐌃𐌄𐌅𐌆', 4, 2, 2);
      t('𐌀𐌁𐌂𐌃𐌄𐌅𐌆', 4, 3, 2);
      t('𐌀𐌁𐌂𐌃𐌄𐌅𐌆', 4, 4, 3);
      t('𐌀𐌁𐌂𐌃𐌄𐌅𐌆', 4, 5, 3);
      t('𐌀𐌁𐌂𐌃𐌄𐌅𐌆', 4, 6, 4);
      t('𐌀𐌁𐌂𐌃𐌄𐌅𐌆', 4, 7, 4);
      t('𐌀𐌁𐌂𐌃𐌄𐌅𐌆', 4, 8, 5);
      t('𐌀𐌁𐌂𐌃𐌄𐌅𐌆', 4, 9, 5);
      t('𐌀𐌁𐌂𐌃𐌄𐌅𐌆', 4, 10, 6);
      t('𐌀𐌁𐌂𐌃𐌄𐌅𐌆', 4, 11, 6);
      t('𐌀𐌁𐌂𐌃𐌄𐌅𐌆', 4, 12, 7);
      t('𐌀𐌁𐌂𐌃𐌄𐌅𐌆', 4, 13, 7);
      t('𐌀𐌁𐌂𐌃𐌄𐌅𐌆', 4, 14, 8);
      t('𐌀𐌁𐌂𐌃𐌄𐌅𐌆', 4, 15, 8);
    });

    test('emoji count one (unlike their 2 visible columns)', () {
      t('🎈🎈🎈🎈', 4, 1, 1);
      t('🎈🎈🎈🎈', 4, 2, 2);
      t('🎈🎈🎈🎈', 4, 3, 2);
      t('🎈🎈🎈🎈', 4, 4, 3);
      t('🎈🎈🎈🎈', 4, 5, 3);
      t('🎈🎈🎈🎈', 4, 6, 4);
      t('🎈🎈🎈🎈', 4, 7, 4);
      t('🎈🎈🎈🎈', 4, 8, 5);
      t('🎈🎈🎈🎈', 4, 9, 5);
    });

    test('CJK counts one (unlike its 2 visible columns)', () {
      t('何何何何', 4, 1, 1);
      t('何何何何', 4, 2, 2);
      t('何何何何', 4, 3, 3);
      t('何何何何', 4, 4, 4);
    });
  });

  group('statusbarColumnOf (codeEditorWidget.ts:655-661)', () {
    test('validates the position like model.validatePosition', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '\ttab\nabc\n🎈x',
        options: MonacoEditorOptions(tabSize: 4),
      );
      addTearDown(controller.dispose);
      expect(controller.statusbarColumnOf(const Position(1, 1)), 1);
      // After the tab: next render tab stop (0 -> 4) + 1.
      expect(controller.statusbarColumnOf(const Position(1, 2)), 5);
      expect(controller.statusbarColumnOf(const Position(1, 3)), 6);
      // End of line.
      expect(controller.statusbarColumnOf(const Position(1, 5)), 8);
      // Out-of-range columns clamp to the line's max column first
      // (`codeEditorWidget.ts:657` `model.validatePosition`), so the value can
      // never exceed the line's status bar end.
      expect(controller.statusbarColumnOf(const Position(1, 99)), 8);
      // Out-of-range lines clamp to the last line ("🎈x" -> end = 3).
      expect(controller.statusbarColumnOf(const Position(99, 1)), 3);
      // A column splitting the surrogate pair moves before the pair
      // (`TextModel._validatePosition`), leaving status bar column 1.
      expect(controller.statusbarColumnOf(const Position(3, 2)), 1);
      expect(controller.statusbarColumnOf(const Position(3, 3)), 2);
    });

    test('reads tabSize from the options like model.getOptions()', () {
      final MonacoEditorController tab2 = MonacoEditorController(
        text: '\tx',
        options: MonacoEditorOptions(tabSize: 2),
      );
      addTearDown(tab2.dispose);
      // tabSize 2: the leading tab lands on render stop 2 -> status bar 3.
      expect(tab2.statusbarColumnOf(const Position(1, 2)), 3);

      final MonacoEditorController tab8 = MonacoEditorController(
        text: '\tx',
        options: MonacoEditorOptions(tabSize: 8),
      );
      addTearDown(tab8.dispose);
      // tabSize 8: the same position now lands on stop 8 -> status bar 9.
      expect(tab8.statusbarColumnOf(const Position(1, 2)), 9);
    });
  });
}
