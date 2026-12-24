// Upstream-derived tests for the inline completion visibility filter
// (VS Code `bfbf12b35b9`, 1.148.0,
// `src/vs/editor/contrib/inlineCompletions/browser/model/`):
//
//   * `inlineCompletionIsVisible.ts:13-56`:
//
//     ```ts
//     const minimizedReplacement = singleTextRemoveCommonPrefix(singleTextEdit, model);
//     ...
//     if (!editRange
//         || (originalRange && !originalRange.getStartPosition().equals(editRange.getStartPosition()))
//         || cursorPosition.lineNumber !== minimizedReplacement.range.startLineNumber
//         || minimizedReplacement.isEmpty
//     ) { return false; }
//     ...
//     return filterTextBefore.startsWith(originalValueBefore)
//         && !!matchesSubString(originalValueAfter, filterTextAfter);
//     ```
//
//   * `inlineSuggestionItem.ts:380-383`: `InlineCompletionItem.isVisible` calls
//     it with `getSingleTextEdit()` and `_originalRange`.
//   * `inlineCompletionsModel.ts:528-546`: `_inlineSuggestionItems` keeps only
//     completions for which `isVisible(this.textModel, cursorPosition)` holds.
//   * `base/common/filters.ts:110-134`: `matchesSubString` is a
//     case-insensitive subsequence matcher (it skips target characters, not a
//     contiguous substring check).
//   * `editor/common/model/textModel.ts:2125-2128,2166-2176`:
//     `getLineIndentColumn` = leading spaces/tabs + 1.
//
// Port adaptations covered here:
//   * `inlineCompletionTextReplacement` follows the port's edit conversion:
//     a provider range is clamped with `Document.validateRangeRelaxed`
//     (`TextModel.validateRange` semantics) and a range-less item defaults to
//     the collapsed caret (`semi_code_editor.dart` `_validatedInlineRange`),
//     not upstream `getDefaultRange`'s word-start..line-end range;
//   * `originalRange` mirrors `InlineCompletionItem._originalRange`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/diff/string_edit.dart'
    show TextReplacement;
import 'package:semi_design_flutter/src/monaco/language/inline_completion.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

void main() {
  group('inlineCompletionMatchesSubString (base/common/filters.ts)', () {
    test('empty word matches, longer word than target does not', () {
      expect(inlineCompletionMatchesSubString('', 'abc'), isTrue);
      expect(inlineCompletionMatchesSubString('', ''), isTrue);
      expect(inlineCompletionMatchesSubString('abcd', 'abc'), isFalse);
    });

    test('matches as a subsequence, not only as a contiguous substring', () {
      // "abc" is a subsequence of "aXbYc" (the upstream matcher skips the
      // target characters X and Y).
      expect(inlineCompletionMatchesSubString('abc', 'aXbYc'), isTrue);
      // "abc" is not a subsequence of "acb" (c comes before b).
      expect(inlineCompletionMatchesSubString('abc', 'acb'), isFalse);
    });

    test('is case-insensitive', () {
      expect(inlineCompletionMatchesSubString('FOO', 'xxfoox'), isTrue);
      expect(inlineCompletionMatchesSubString('xY', 'bXaYr'), isTrue);
      expect(inlineCompletionMatchesSubString('XY', 'bYaXr'), isFalse);
    });
  });

  group('inlineCompletionIsVisible (inlineCompletionIsVisible.ts)', () {
    test('visible when the completion extends the typed prefix after '
        'removing the common prefix', () {
      final Document model = Document.create('foo');
      const Position cursor = Position(1, 4);
      // Model value in the edit range "foo" vs text "foobar": the common
      // prefix "foo" is removed, leaving the collapsed insertion "bar" at the
      // cursor.
      final TextReplacement edit = TextReplacement(Range(1, 1, 1, 4), 'foobar');
      expect(
        inlineCompletionIsVisible(edit, edit.range, model, cursor),
        isTrue,
      );
    });

    test('invisible when nothing remains after removing the common prefix', () {
      final Document model = Document.create('foo');
      const Position cursor = Position(1, 4);
      // insertText equals the model text: `minimizedReplacement.isEmpty`.
      final TextReplacement equal = TextReplacement(Range(1, 1, 1, 4), 'foo');
      expect(
        inlineCompletionIsVisible(equal, equal.range, model, cursor),
        isFalse,
      );
      // An empty collapsed insertion at the cursor is empty too.
      final TextReplacement empty = TextReplacement(Range(1, 4, 1, 4), '');
      expect(
        inlineCompletionIsVisible(empty, empty.range, model, cursor),
        isFalse,
      );
    });

    test('invisible when the completion shortens the typed text', () {
      final Document model = Document.create('foo');
      const Position cursor = Position(1, 4);
      // "foo" -> "fo": minimized range (1,3)-(1,4) has no text; the text
      // before the cursor ("") cannot extend the model's "o".
      final TextReplacement shorter = TextReplacement(Range(1, 1, 1, 4), 'fo');
      expect(
        inlineCompletionIsVisible(shorter, shorter.range, model, cursor),
        isFalse,
      );
    });

    test('visible from the middle of a word when the completion augments '
        'and preserves the remaining text as a subsequence', () {
      final Document model = Document.create('abc');
      const Position cursor = Position(1, 3);
      // Model "abc" -> "abXc": common prefix "ab", minimized replacement
      // (1,3)-(1,4) "Xc". Candidate text after the cursor is "Xc"; the model
      // text after the cursor "c" is a subsequence of it.
      final TextReplacement edit = TextReplacement(Range(1, 1, 1, 4), 'abXc');
      expect(
        inlineCompletionIsVisible(edit, edit.range, model, cursor),
        isTrue,
      );
      // Non-contiguous subsequence "XYc" for the remaining "c".
      final TextReplacement nonContiguous = TextReplacement(
        Range(1, 1, 1, 4),
        'abXYc',
      );
      expect(
        inlineCompletionIsVisible(
          nonContiguous,
          nonContiguous.range,
          model,
          cursor,
        ),
        isTrue,
      );
    });

    test('invisible when the completion drops document text after the '
        'cursor', () {
      final Document model = Document.create('abc');
      const Position cursor = Position(1, 3);
      // "abc" -> "abX": minimized (1,3)-(1,4) "X"; the remaining model text
      // "c" is not found in "X".
      final TextReplacement drops = TextReplacement(Range(1, 1, 1, 4), 'abX');
      expect(
        inlineCompletionIsVisible(drops, drops.range, model, cursor),
        isFalse,
      );
    });

    test('visible when the completion reorders characters into a subsequence '
        'and invisible when the order cannot be matched', () {
      final Document model = Document.create('fooXY');
      const Position cursor = Position(1, 4);
      // "fooXY" -> "foobXaYr": common prefix "foo", minimized
      // (1,4)-(1,6) "bXaYr", original "XY". X then Y both occur in order.
      final TextReplacement ordered = TextReplacement(
        Range(1, 1, 1, 6),
        'foobXaYr',
      );
      expect(
        inlineCompletionIsVisible(ordered, ordered.range, model, cursor),
        isTrue,
      );
      // "XY" is not a subsequence of "bYaXr" (X occurs after Y).
      final TextReplacement reordered = TextReplacement(
        Range(1, 1, 1, 6),
        'foobYaXr',
      );
      expect(
        inlineCompletionIsVisible(reordered, reordered.range, model, cursor),
        isFalse,
      );
    });

    test('the after-cursor subsequence comparison is case-insensitive', () {
      final Document model = Document.create('fooX');
      const Position cursor = Position(1, 4);
      // Model after cursor "X" vs completion "barx": matchesSubString lowercases
      // both sides.
      final TextReplacement lower = TextReplacement(
        Range(1, 1, 1, 5),
        'foobarx',
      );
      expect(
        inlineCompletionIsVisible(lower, lower.range, model, cursor),
        isTrue,
      );
      // "bar" drops the X -> invisible.
      final TextReplacement dropped = TextReplacement(
        Range(1, 1, 1, 5),
        'foobar',
      );
      expect(
        inlineCompletionIsVisible(dropped, dropped.range, model, cursor),
        isFalse,
      );
    });

    test('invisible when the minimized edit starts on a different line than '
        'the cursor', () {
      final Document model = Document.create('foo\nbar');
      const Position cursor = Position(2, 1);
      final TextReplacement edit = TextReplacement(Range(1, 1, 1, 4), 'foobar');
      expect(
        inlineCompletionIsVisible(edit, edit.range, model, cursor),
        isFalse,
      );
    });

    test('originalRange start mismatch hides an item whose edit shifted', () {
      final Document model = Document.create('foo');
      const Position cursor = Position(1, 4);
      final TextReplacement edit = TextReplacement(Range(1, 1, 1, 4), 'foobar');
      // Upstream compares only the start positions of originalRange and the
      // current edit range.
      expect(
        inlineCompletionIsVisible(edit, Range(1, 2, 1, 2), model, cursor),
        isFalse,
      );
      expect(
        inlineCompletionIsVisible(edit, Range(1, 1, 1, 1), model, cursor),
        isTrue,
      );
    });

    test('text before the cursor must extend the model text before the '
        'cursor', () {
      final Document model = Document.create('abc');
      const Position cursor = Position(1, 4);
      // "abc" -> "abXc": minimized (1,3)-(1,4) "Xc"; cursor is one character
      // into the minimized range, so filterTextBefore "X" must start with the
      // model text before the cursor "c" — it does not.
      final TextReplacement edit = TextReplacement(Range(1, 1, 1, 4), 'abXc');
      expect(
        inlineCompletionIsVisible(edit, edit.range, model, cursor),
        isFalse,
      );
    });

    test('leading indentation is stripped when the minimized edit starts '
        'inside the line indentation (getLineIndentColumn)', () {
      final Document model = Document.create('    foo');
      const Position cursor = Position(1, 5);
      // Model range "    " vs text "   X " shares the prefix "   ", leaving
      // minimized (1,4)-(1,5) "X " and original " ". Because the minimized
      // start column (4) is <= the indentation column (5), both sides are
      // trimmed: originalBefore " " becomes "" and the empty originalBefore
      // trims originalAfter; filterBefore "X" starts with "". Visible.
      final TextReplacement edit = TextReplacement(Range(1, 1, 1, 5), '   X ');
      expect(
        inlineCompletionIsVisible(edit, edit.range, model, cursor),
        isTrue,
      );
    });

    test('upstream fixture "No unindent after indentation": replacing the '
        'trailing space with "foo" is not visible', () {
      // inlineCompletions.test.ts:218-244: document "buzz  ", trigger at
      // (1,7), provider range (1,6)-(1,7) insertText "foo" -> view state ''.
      final Document model = Document.create('buzz  ');
      const Position cursor = Position(1, 7);
      final TextReplacement edit = TextReplacement(Range(1, 6, 1, 7), 'foo');
      expect(
        inlineCompletionIsVisible(edit, edit.range, model, cursor),
        isFalse,
      );
    });

    test('upstream fixture "Next/previous": foobar1 / foobizz2 / foobuzz3 '
        'over "foo" are all visible', () {
      // inlineCompletions.test.ts:246-278 cycles through these three
      // completions with range (1,1)-(1,4) at cursor (1,4).
      final Document model = Document.create('foo');
      const Position cursor = Position(1, 4);
      for (final String text in <String>['foobar1', 'foobizz2', 'foobuzz3']) {
        final TextReplacement edit = TextReplacement(Range(1, 1, 1, 4), text);
        expect(
          inlineCompletionIsVisible(edit, edit.range, model, cursor),
          isTrue,
          reason: text,
        );
      }
    });
  });

  group('inlineCompletionTextReplacement / inlineCompletionItemIsVisible', () {
    test('a range-less item defaults to the collapsed caret and is visible '
        'when it appends a non-empty suffix', () {
      final Document model = Document.create('foo');
      const Position cursor = Position(1, 4);
      const MonacoInlineCompletion item = MonacoInlineCompletion(
        insertText: ' bar',
      );
      final TextReplacement replacement = inlineCompletionTextReplacement(
        item,
        model,
        cursor,
      );
      expect(Range.equalsRange(replacement.range, Range(1, 4, 1, 4)), isTrue);
      expect(replacement.text, ' bar');
      expect(inlineCompletionItemIsVisible(item, model, cursor), isTrue);
    });

    test('provider ranges are clamped to the document (validateRangeRelaxed) '
        'before the visibility check', () {
      final Document model = Document.create('abc');
      const Position cursor = Position(1, 4);
      final MonacoInlineCompletion item = MonacoInlineCompletion(
        insertText: 'abcd',
        range: Range(1, 1, 1, 1000),
      );
      final TextReplacement replacement = inlineCompletionTextReplacement(
        item,
        model,
        cursor,
      );
      expect(Range.equalsRange(replacement.range, Range(1, 1, 1, 4)), isTrue);
      // Clamped model value "abc" vs "abcd": common prefix "abc", minimized
      // collapsed insertion "d" at (1,4).
      expect(inlineCompletionItemIsVisible(item, model, cursor), isTrue);
    });

    test(
      'originalRange override mirrors InlineCompletionItem._originalRange',
      () {
        final Document model = Document.create('foo');
        const Position cursor = Position(1, 4);
        final MonacoInlineCompletion item = MonacoInlineCompletion(
          insertText: 'foobar',
          range: Range(1, 1, 1, 4),
        );
        expect(inlineCompletionItemIsVisible(item, model, cursor), isTrue);
        expect(
          inlineCompletionItemIsVisible(
            item,
            model,
            cursor,
            originalRange: Range(1, 2, 1, 2),
          ),
          isFalse,
        );
      },
    );
  });

  group('inlineCompletionVisibleItems (_inlineSuggestionItems filter)', () {
    test('keeps only visible candidates and preserves provider order', () {
      final Document model = Document.create('foo bar');
      const Position cursor = Position(1, 4);
      final MonacoInlineCompletion extendsTyped = MonacoInlineCompletion(
        insertText: 'foobaz',
        range: Range(1, 1, 1, 4),
      );
      final MonacoInlineCompletion equalsModel = MonacoInlineCompletion(
        insertText: 'foo',
        range: Range(1, 1, 1, 4),
      );
      final MonacoInlineCompletion augmentsWithSpace = MonacoInlineCompletion(
        insertText: 'foobar bar',
        range: Range(1, 1, 1, 8),
      );
      final MonacoInlineCompletion dropsTrailing = MonacoInlineCompletion(
        insertText: 'foobaz',
        range: Range(1, 1, 1, 8),
      );
      final List<MonacoInlineCompletion> visible = inlineCompletionVisibleItems(
        <MonacoInlineCompletion>[
          extendsTyped,
          equalsModel,
          augmentsWithSpace,
          dropsTrailing,
        ],
        model,
        cursor,
      );
      expect(visible, <MonacoInlineCompletion>[
        extendsTyped,
        augmentsWithSpace,
      ]);
    });

    test('an empty provider list stays empty', () {
      final Document model = Document.create('foo');
      expect(
        inlineCompletionVisibleItems(
          const <MonacoInlineCompletion>[],
          model,
          const Position(1, 4),
        ),
        isEmpty,
      );
    });
  });
}
