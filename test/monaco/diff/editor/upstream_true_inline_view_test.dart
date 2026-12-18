// `diffEditor.experimental.useTrueInlineView`, derived from upstream
// `bfbf12b35b9`:
//
//   * `diffEditorOptions.ts`:
//     `trueInlineDiffRenderingEnabled = experimental.useTrueInlineView` and
//     `useTrueInlineDiffRendering = !renderSideBySide && trueInlineDiffRenderingEnabled`;
//   * `components/diffEditorViewZones/diffEditorViewZones.ts`:
//     `allowsTrueInlineDiffRendering(mapping)` (`innerChanges` present and every
//     inner change single-line on both sides, or the original range is the empty
//     range at (1,1)); the inline deleted-code view zone is skipped when
//     `useTrueInlineDiffRendering && allowsTrueInlineDiffRendering(a.diff)`;
//   * `components/diffEditorDecorations.ts`: for such a mapping the deleted text
//     `original.getValueInRange(i.originalRange)` is attached as `before` content
//     in front of `i.modifiedRange` (`inlineClassName: 'inline-deleted-text'`),
//     and the empty modified-range marker is suppressed while `useInlineDiff`;
//   * `diffEditorOptions.ts` `isSimpleDiff` accepts those mappings as "simple"
//     when `supportsTrueDiffRendering` is on.
//
// The port's inline layout is a synthetic display document, so the `before`
// content is an injected deleted-text chunk in the modified display row. Two
// upstream decoration details are not representable with the port's
// `EditorDecoration` primitives and are documented deviations on
// `DiffExperimentalOptions.useTrueInlineView`: `text-decoration: line-through`
// and a real `before` content slot.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_pane.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_true_inline.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

DetailedLineRangeMapping _mapping({
  required LineRange original,
  required LineRange modified,
  required List<RangeMapping>? innerChanges,
}) => DetailedLineRangeMapping(original, modified, innerChanges);

void main() {
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

  group('DiffEditorOptions (diffEditorOptions.ts)', () {
    test(
      'trueInlineDiffRenderingEnabled reads experimental.useTrueInlineView',
      () {
        expect(DiffEditorOptions().trueInlineDiffRenderingEnabled, isFalse);
        expect(
          DiffEditorOptions(
            experimental: DiffExperimentalOptions(useTrueInlineView: true),
          ).trueInlineDiffRenderingEnabled,
          isTrue,
        );
      },
    );

    test('useTrueInlineDiffRendering = !renderSideBySide && enabled', () {
      final DiffEditorOptions off = DiffEditorOptions();
      expect(off.useTrueInlineDiffRendering(renderSideBySide: false), isFalse);
      expect(off.useTrueInlineDiffRendering(renderSideBySide: true), isFalse);

      final DiffEditorOptions on = DiffEditorOptions(
        experimental: DiffExperimentalOptions(useTrueInlineView: true),
      );
      expect(on.useTrueInlineDiffRendering(renderSideBySide: false), isTrue);
      // Only applies when renderSideBySide is false.
      expect(on.useTrueInlineDiffRendering(renderSideBySide: true), isFalse);
    });
  });

  group('allowsTrueInlineDiffRendering (diffEditorViewZones.ts)', () {
    test('no inner changes: false', () {
      expect(
        allowsTrueInlineDiffRendering(
          _mapping(
            original: LineRange(2, 3),
            modified: LineRange(2, 3),
            innerChanges: null,
          ),
        ),
        isFalse,
      );
    });

    test('all inner changes single-line on both sides: true', () {
      expect(
        allowsTrueInlineDiffRendering(
          _mapping(
            original: LineRange(2, 3),
            modified: LineRange(2, 3),
            innerChanges: <RangeMapping>[
              RangeMapping(Range(2, 1, 2, 2), Range(2, 1, 2, 2)),
              RangeMapping(Range(2, 5, 2, 6), Range(2, 4, 2, 5)),
            ],
          ),
        ),
        isTrue,
      );
    });

    test('a multi-line inner change: false', () {
      expect(
        allowsTrueInlineDiffRendering(
          _mapping(
            original: LineRange(2, 4),
            modified: LineRange(2, 3),
            innerChanges: <RangeMapping>[
              RangeMapping(Range(2, 1, 3, 2), Range(2, 1, 2, 2)),
            ],
          ),
        ),
        isFalse,
      );
    });

    test(
      'empty original range at (1,1) allows a multi-line modified change',
      () {
        expect(
          allowsTrueInlineDiffRendering(
            _mapping(
              original: LineRange(1, 3),
              modified: LineRange(1, 4),
              innerChanges: <RangeMapping>[
                RangeMapping(Range(1, 1, 1, 1), Range(1, 1, 3, 2)),
              ],
            ),
          ),
          isTrue,
        );
      },
    );

    test(
      'empty original range not at (1,1) with a multi-line modified change',
      () {
        expect(
          allowsTrueInlineDiffRendering(
            _mapping(
              original: LineRange(2, 4),
              modified: LineRange(2, 4),
              innerChanges: <RangeMapping>[
                RangeMapping(Range(2, 1, 2, 1), Range(2, 1, 4, 2)),
              ],
            ),
          ),
          isFalse,
        );
      },
    );

    test('an empty inner-change list is allowed (every on [])', () {
      expect(
        allowsTrueInlineDiffRendering(
          _mapping(
            original: LineRange(2, 3),
            modified: LineRange(2, 3),
            innerChanges: <RangeMapping>[],
          ),
        ),
        isTrue,
      );
    });

    test('rangeIsSingleLine', () {
      expect(rangeIsSingleLine(Range(3, 1, 3, 9)), isTrue);
      expect(rangeIsSingleLine(Range(3, 1, 4, 1)), isFalse);
    });
  });

  group('isSimpleDiff third arm (diffEditorOptions.ts)', () {
    final DetailedLineRangeMapping replacement = _mapping(
      original: LineRange(2, 3),
      modified: LineRange(2, 3),
      innerChanges: <RangeMapping>[
        RangeMapping(Range(2, 1, 2, 2), Range(2, 1, 2, 2)),
      ],
    );

    test('a single-line replacement is only simple with support', () {
      expect(isSimpleDiffMapping(replacement), isFalse);
      expect(
        isSimpleDiffMapping(replacement, supportsTrueDiffRendering: true),
        isTrue,
      );
      expect(
        isSimpleLineDiff(<DetailedLineRangeMapping>[replacement]),
        isFalse,
      );
      expect(
        isSimpleLineDiff(<DetailedLineRangeMapping>[
          replacement,
        ], supportsTrueDiffRendering: true),
        isTrue,
      );
    });

    test('insertions / deletions stay simple regardless of support', () {
      final DetailedLineRangeMapping insertion = _mapping(
        original: LineRange(2, 2),
        modified: LineRange(2, 3),
        innerChanges: <RangeMapping>[
          RangeMapping(Range(1, 1, 1, 1), Range(2, 1, 2, 2)),
        ],
      );
      expect(isSimpleDiffMapping(insertion), isTrue);
      expect(
        isSimpleDiffMapping(insertion, supportsTrueDiffRendering: true),
        isTrue,
      );
    });
  });

  group('renderUnified(true inline)', () {
    const SemiDiffTheme theme = SemiDiffTheme.light;

    test('injects the deleted text into the modified row and drops the row', () {
      final DiffModel model = DiffModel.compute(
        originalLines: <String>['a', 'b', 'c'],
        modifiedLines: <String>['a', 'B', 'c'],
      );
      expect(model.changes, hasLength(1));

      final UnifiedDiffRender off = model.renderUnified(theme: theme);
      expect(off.rows, hasLength(4));
      expect(off.text, <String>['a', 'b', 'B', 'c']);
      expect(off.lineNumbers, <int>[1, 2, 2, 3]);

      final UnifiedDiffRender on = model.renderUnified(
        theme: theme,
        useTrueInlineView: true,
      );
      // The deleted-code row is skipped (the inline view zone is not rendered).
      expect(on.rows, hasLength(3));
      expect(on.text, <String>['a', 'bB', 'c']);
      expect(on.lineNumbers, <int>[1, 2, 3]);

      // `inline-deleted-text` background on the injected chunk (display
      // columns 1..2 of the modified row) and the ordinary inserted-text
      // highlight shifted by the chunk length (2..3).
      final List<EditorDecoration> fills = <EditorDecoration>[
        for (final EditorDecoration d in on.decorations)
          if (d.kind == EditorDecorationKind.inline) d,
      ];
      expect(
        fills.any(
          (EditorDecoration d) =>
              d.range.startLineNumber == 2 &&
              d.range.startColumn == 1 &&
              d.range.endColumn == 2 &&
              d.color == theme.removedText,
        ),
        isTrue,
      );
      expect(
        fills.any(
          (EditorDecoration d) =>
              d.range.startLineNumber == 2 &&
              d.range.startColumn == 2 &&
              d.range.endColumn == 3 &&
              d.color == theme.insertedText,
        ),
        isTrue,
      );
    });

    test(
      'a mapping that does not allow true inline keeps its deleted rows',
      () {
        final DiffModel model = DiffModel.compute(
          originalLines: <String>['a', 'one', 'two', 'z'],
          modifiedLines: <String>['a', 'X', 'z'],
        );
        // The advanced diff computer emits one inner change spanning both
        // deleted original lines (`RangeMapping(Range(2,1,3,4),
        // Range(2,1,2,2))`), so `allowsTrueInlineDiffRendering` is false
        // (multi-line original range).
        expect(model.changes, hasLength(1));
        expect(allowsTrueInlineDiffRendering(model.changes.single), isFalse);

        final UnifiedDiffRender plain = model.renderUnified(theme: theme);
        expect(plain.text, <String>['a', 'one', 'X', 'two', 'z']);

        // The option changes nothing for a mapping the predicate rejects: the
        // deleted-code rows (the inline view zone) stay.
        final UnifiedDiffRender render = model.renderUnified(
          theme: theme,
          useTrueInlineView: true,
        );
        expect(render.text, <String>['a', 'one', 'X', 'two', 'z']);
        expect(render.rows, hasLength(5));
      },
    );

    test(
      'injects a mid-line deleted chunk at its column and shifts the range',
      () {
        // `abcdef` -> `abXef`: the inner change is
        // `RangeMapping(Range(1,3,1,5), Range(1,3,1,4))`, both single-line, so
        // the deleted `cd` is injected before the modified `X`.
        final DiffModel model = DiffModel.compute(
          originalLines: <String>['abcdef'],
          modifiedLines: <String>['abXef'],
        );
        expect(model.changes, hasLength(1));
        expect(allowsTrueInlineDiffRendering(model.changes.single), isTrue);

        final UnifiedDiffRender render = model.renderUnified(
          theme: theme,
          useTrueInlineView: true,
        );
        expect(render.rows, hasLength(1));
        expect(render.text, <String>['abcdXef']);
        expect(render.lineNumbers, <int>[1]);

        final List<EditorDecoration> fills = <EditorDecoration>[
          for (final EditorDecoration d in render.decorations)
            if (d.kind == EditorDecorationKind.inline) d,
        ];
        // The injected `cd` occupies display columns 3..5.
        expect(
          fills.any(
            (EditorDecoration d) =>
                d.range.startColumn == 3 &&
                d.range.endColumn == 5 &&
                d.color == theme.removedText,
          ),
          isTrue,
        );
        // The modified range `(1,3)-(1,4)` moved right by the chunk length: its
        // display highlight covers columns 5..6.
        expect(
          fills.any(
            (EditorDecoration d) =>
                d.range.startColumn == 5 &&
                d.range.endColumn == 6 &&
                d.color == theme.insertedText,
          ),
          isTrue,
        );

        final DiffModel second = DiffModel.compute(
          originalLines: <String>['abc', 'def'],
          modifiedLines: <String>['abc', 'dXf'],
        );
        final UnifiedDiffRender secondRender = second.renderUnified(
          theme: theme,
          useTrueInlineView: true,
        );
        expect(secondRender.rows, hasLength(2));
        expect(secondRender.text, <String>['abc', 'deXf']);
      },
    );
  });

  group('inline deleted-code margin / copySelection', () {
    test('deleted display rows carry the original text and line numbers', () {
      // `inlineDiffDeletedCodeMargin.ts` shows the deleted lines' original line
      // numbers and content in the inline view zone's margin; the port's inline
      // display document renders the same deleted lines as ordinary rows whose
      // text is the original line — so a copy handler would not have to remap
      // DOM positions (upstream needs `copySelection.ts` only because its
      // deleted code lives in a view-zone DOM node instead of the text model).
      // The real inner-editor inline pane (`DiffEditorPane`) wires the margin's
      // lightbulb + copy actions (`inlineDiffDeletedCodeMargin.ts`); this
      // display-document fallback (`DiffPane`) has no clipboard wired while it
      // renders through `MonacoEditorView` without a controller, which is the
      // remaining gap recorded in `diff_pane.dart`.
      final DiffModel model = DiffModel.compute(
        originalLines: <String>['a', 'b', 'c'],
        modifiedLines: <String>['a', 'B', 'c'],
      );
      final UnifiedDiffRender render = model.renderUnified(
        theme: SemiDiffTheme.light,
      );
      final int deletedRow = render.text.indexOf('b');
      expect(deletedRow, 1);
      // The deleted row's text is the original line and its gutter number is
      // the original line number (2), like the inline deleted-code margin.
      expect(render.text[deletedRow], 'b');
      expect(render.lineNumbers[deletedRow], 2);
      // `inlineViewHideOriginalLineNumbers` hides those numbers
      // (`inlineViewHideOriginalLineNumbers = hideOriginalLineNumbers ||
      // compactMode`).
      final UnifiedDiffRender hidden = model.renderUnified(
        theme: SemiDiffTheme.light,
        hideOriginalLineNumbers: true,
      );
      expect(hidden.lineNumbers[deletedRow], 0);
    });
  });

  group('SemiDiffEditor(useTrueInlineView)', () {
    Widget host(SemiDiffEditor editor) => Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(),
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: 500, height: 300, child: editor),
        ),
      ),
    );

    testWidgets('the inline pane document carries the injected deleted text', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        host(
          const SemiDiffEditor(
            originalText: 'a\nb\nc',
            modifiedText: 'a\nB\nc',
            renderSideBySide: false,
            useTrueInlineView: true,
          ),
        ),
      );
      await tester.pump();
      final DiffPane pane = tester.widget<DiffPane>(find.byType(DiffPane));
      expect(pane.document.getLineCount(), 3);
      expect(pane.document.getLineContent(2), 'bB');

      // Without the option the inline view keeps the deleted line as a
      // deleted-code **view zone** of the real modified editor
      // (`diffEditorViewZones.ts`), so the document is the modified model.
      await tester.pumpWidget(
        host(
          const SemiDiffEditor(
            originalText: 'a\nb\nc',
            modifiedText: 'a\nB\nc',
            renderSideBySide: false,
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(DiffPane), findsNothing);
      final DiffEditorPane plain = tester.widget<DiffEditorPane>(
        find.byType(DiffEditorPane),
      );
      expect(plain.document.getLineCount(), 3);
      expect(plain.document.getLineContent(2), 'B');
      expect(plain.projection.deletedCodeZones, hasLength(1));
      expect(plain.projection.deletedCodeZones.single.zone.lines, <String>[
        'b',
      ]);
    });

    testWidgets('turning useTrueInlineView off restores the deleted rows', (
      WidgetTester tester,
    ) async {
      Widget editor({required bool trueInline}) => host(
        SemiDiffEditor(
          originalText: 'a\nb\nc',
          modifiedText: 'a\nB\nc',
          renderSideBySide: false,
          useTrueInlineView: trueInline,
        ),
      );
      await tester.pumpWidget(editor(trueInline: true));
      await tester.pump();
      expect(
        tester.widget<DiffPane>(find.byType(DiffPane)).document.getLineCount(),
        3,
      );
      await tester.pumpWidget(editor(trueInline: false));
      await tester.pump();
      // Turning the option off switches to the real modified editor: the
      // document is the modified model (3 lines) and the deleted line is a
      // deleted-code view zone.
      expect(
        tester
            .widget<DiffEditorPane>(find.byType(DiffEditorPane))
            .document
            .getLineCount(),
        3,
      );
      expect(
        tester
            .widget<DiffEditorPane>(find.byType(DiffEditorPane))
            .projection
            .deletedCodeZones,
        hasLength(1),
      );
    });
  });
}
