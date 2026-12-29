// Upstream-derived tests for `editor.lineNumbers` Custom (render function) and
// decoration `lineNumberClassName` on the line-number gutter.
//
// Evidence (VS Code `bfbf12b35b9`):
// - `common/config/editorOptions.ts:4010-4075`:
//   `type LineNumbersType = 'on' | 'off' | 'relative' | 'interval' |
//   ((lineNumber: number) => string)`; `RenderLineNumbersType.Custom = 4`;
//   `InternalEditorRenderLineNumbersOptions { renderType, renderFn }`;
//   `EditorRenderLineNumbersOption.validate` sets `Custom` + `renderFn` only for
//   a function value, string values map to On/Relative/Interval, anything else
//   to Off, and the default is `{ renderType: On, renderFn: null }`.
// - `browser/viewParts/lineNumbers/lineNumbers.ts:107-145`:
//   `_getLineRenderLineNumber` calls `_renderCustomLineNumbers(modelLineNumber)`
//   and returns its string verbatim (no formatting, empty string hides the
//   number); with no function it falls through to `String(modelLineNumber)`.
// - `lineNumbers.ts:155-197` `prepareRender`:
//   `lineNoDecorations = getDecorationsInViewport(...).filter(d =>
//   !!d.options.lineNumberClassName)`, sorted by `Range.compareRangesUsingEnds`;
//   for each visible line, after skipping decorations whose `endLineNumber <
//   lineNumber`, every decoration with `range.startLineNumber <= lineNumber`
//   appends `' ' + options.lineNumberClassName` to `extraClassNames`; then the
//   final empty line may be cleared by `renderFinalNewline === 'off'` or get
//   `dimmed-line-number`, and the active model line gets `active-line-number`.
// - `common/model.ts:258-261`: `IModelDecorationOptions.lineNumberClassName`
//   "If set, the decoration will be rendered on the line number."
// - `common/model/textModel.ts:2555,2664`: class string is cleaned and
//   `_affectsLineNumber` becomes true (the port already tracks this).
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_gutter.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/decorations.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/folding_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/interval_tree.dart'
    show DecorationOptionsLike;
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

Widget _host(Widget child, {double width = 500, double height = 300}) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(),
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: width, height: height, child: child),
        ),
      ),
    );

Future<MonacoEditorController> _pump(
  WidgetTester tester, {
  required String text,
  required MonacoEditorOptions options,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options: options,
  );
  addTearDown(controller.dispose);
  await tester.pumpWidget(_host(SemiCodeEditor(controller: controller)));
  await tester.pump();
  return controller;
}

EditorGutterPainter _gutterPainter(WidgetTester tester) {
  final CustomPaint paint = tester.widget<CustomPaint>(
    find.byKey(const ValueKey<String>('editor-line-number-gutter')),
  );
  return paint.painter! as EditorGutterPainter;
}

String _text(int lines) =>
    <String>[for (int i = 1; i <= lines; i++) 'line $i'].join('\n');

void main() {
  group('editor.lineNumbers option: Custom render function', () {
    test('a function value selects Custom (4) and is stored as renderFn', () {
      String fn(int n) => 'L$n';
      final MonacoEditorOptions options = MonacoEditorOptions(lineNumbers: fn);
      expect(options.lineNumbers, MonacoLineNumbers.custom);
      expect(options.lineNumbers.renderType, 4);
      expect(options.lineNumbers.key, 'custom');
      expect(options.lineNumbers.isRendered, isTrue);
      expect(identical(options.lineNumbersRenderFn, fn), isTrue);
      expect(options.lineNumbersEnabled, isTrue);
      expect(
        options.optionValue('lineNumbers'),
        <String, Object?>{'renderType': 4, 'renderFn': fn},
        reason:
            'upstream InternalEditorRenderLineNumbersOptions carries the fn',
      );
    });

    test('fromValue maps a function to custom; the string "custom" is Off', () {
      String fn(int n) => '$n';
      expect(MonacoLineNumbers.fromValue(fn), MonacoLineNumbers.custom);
      expect(
        MonacoLineNumbers.fromValue('custom'),
        MonacoLineNumbers.off,
        reason: "upstream schema enum is only off/on/relative/interval",
      );
      expect(MonacoLineNumbers.fromValue('on'), MonacoLineNumbers.on);
      expect(MonacoLineNumbers.fromValue(null), MonacoLineNumbers.on);
    });

    test('defaults stay {renderType: 1, renderFn: null}', () {
      expect(
        MonacoEditorOptions().optionValue('lineNumbers'),
        <String, Object?>{'renderType': 1, 'renderFn': null},
      );
      expect(MonacoEditorOptions().lineNumbersRenderFn, isNull);
      for (final MonacoLineNumbers mode in <MonacoLineNumbers>[
        MonacoLineNumbers.off,
        MonacoLineNumbers.on,
        MonacoLineNumbers.relative,
        MonacoLineNumbers.interval,
      ]) {
        final MonacoEditorOptions o = MonacoEditorOptions(lineNumbers: mode);
        expect(o.lineNumbersRenderFn, isNull);
        expect(o.optionValue('lineNumbers'), <String, Object?>{
          'renderType': mode.renderType,
          'renderFn': null,
        });
      }
    });

    test('copyWith keeps renderFn unless lineNumbers is re-validated', () {
      String fnA(int n) => 'A$n';
      String fnB(int n) => 'B$n';
      final MonacoEditorOptions custom = MonacoEditorOptions(lineNumbers: fnA);
      // Unrelated fields preserve the custom mode and its function.
      final MonacoEditorOptions kept = custom.copyWith(fontSize: 13);
      expect(kept.lineNumbers, MonacoLineNumbers.custom);
      expect(identical(kept.lineNumbersRenderFn, fnA), isTrue);
      // Explicit enum custom keeps custom render type but validate has no fn.
      final MonacoEditorOptions enumOnly = custom.copyWith(
        lineNumbers: MonacoLineNumbers.custom,
      );
      expect(enumOnly.lineNumbers, MonacoLineNumbers.custom);
      expect(enumOnly.lineNumbersRenderFn, isNull);
      // Another function replaces the stored function.
      final MonacoEditorOptions swapped = custom.copyWith(lineNumbers: fnB);
      expect(swapped.lineNumbers, MonacoLineNumbers.custom);
      expect(identical(swapped.lineNumbersRenderFn, fnB), isTrue);
      // A non-function value clears the function (validate starts from the
      // default's renderFn = null).
      for (final Object next in <Object>[
        'on',
        'off',
        'relative',
        'interval',
        true,
        false,
        MonacoLineNumbers.on,
      ]) {
        final MonacoEditorOptions cleared = custom.copyWith(lineNumbers: next);
        expect(cleared.lineNumbers, isNot(MonacoLineNumbers.custom));
        expect(cleared.lineNumbersRenderFn, isNull, reason: '$next');
      }
    });

    test('equality compares the render function identity', () {
      String fn(int n) => 'L$n';
      String other(int n) => 'L$n';
      final MonacoEditorOptions a = MonacoEditorOptions(lineNumbers: fn);
      final MonacoEditorOptions b = MonacoEditorOptions(lineNumbers: fn);
      final MonacoEditorOptions c = MonacoEditorOptions(lineNumbers: other);
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a == c, isFalse);
      expect(
        a == MonacoEditorOptions(lineNumbers: MonacoLineNumbers.on),
        isFalse,
      );
      expect(
        MonacoEditorOptions(lineNumbers: MonacoLineNumbers.on),
        MonacoEditorOptions(lineNumbers: 'on'),
      );
    });
  });

  group('lineNumberLabel: Custom mode', () {
    test('returns the render function string verbatim', () {
      expect(
        lineNumberLabel(
          mode: MonacoLineNumbers.custom,
          modelLineNumber: 3,
          cursorModelLineNumber: 1,
          finalModelLineNumber: 10,
          renderFn: (int n) => 'L$n',
        ),
        'L3',
      );
      expect(
        lineNumberLabel(
          mode: MonacoLineNumbers.custom,
          modelLineNumber: 12,
          cursorModelLineNumber: 1,
          finalModelLineNumber: 20,
          renderFn: (int n) => '  #$n  ',
        ),
        '  #12  ',
        reason: 'upstream returns the string verbatim, no trimming/padding',
      );
    });

    test('an empty string renders no number; null renderFn falls through', () {
      expect(
        lineNumberLabel(
          mode: MonacoLineNumbers.custom,
          modelLineNumber: 2,
          cursorModelLineNumber: 1,
          finalModelLineNumber: 5,
          renderFn: (int n) => '',
        ),
        '',
      );
      expect(
        lineNumberLabel(
          mode: MonacoLineNumbers.custom,
          modelLineNumber: 4,
          cursorModelLineNumber: 1,
          finalModelLineNumber: 5,
          renderFn: null,
        ),
        '4',
        reason: 'upstream falls through to String(modelLineNumber)',
      );
    });

    test('renderFn is called with the model line, even on the cursor line', () {
      final List<int> calls = <int>[];
      String fn(int n) {
        calls.add(n);
        return n == 3 ? 'current' : '$n';
      }

      expect(
        lineNumberLabel(
          mode: MonacoLineNumbers.custom,
          modelLineNumber: 3,
          cursorModelLineNumber: 3,
          finalModelLineNumber: 10,
          renderFn: fn,
        ),
        'current',
        reason: 'Custom has no relative-current-line-number special case',
      );
      expect(calls, <int>[3]);
    });

    test('renderFinalNewline off hides the final empty line after custom', () {
      expect(
        lineNumberLabel(
          mode: MonacoLineNumbers.custom,
          modelLineNumber: 6,
          cursorModelLineNumber: 1,
          finalModelLineNumber: 6,
          renderFinalNewline: MonacoRenderFinalNewline.off,
          finalLineIsEmpty: true,
          renderFn: (int n) => 'L$n',
        ),
        '',
      );
      expect(
        lineNumberLabel(
          mode: MonacoLineNumbers.custom,
          modelLineNumber: 6,
          cursorModelLineNumber: 1,
          finalModelLineNumber: 6,
          renderFinalNewline: MonacoRenderFinalNewline.off,
          finalLineIsEmpty: false,
          renderFn: (int n) => 'L$n',
        ),
        'L6',
        reason: 'only an empty final line is hidden',
      );
      expect(
        lineNumberLabel(
          mode: MonacoLineNumbers.custom,
          modelLineNumber: 6,
          cursorModelLineNumber: 1,
          finalModelLineNumber: 6,
          renderFinalNewline: MonacoRenderFinalNewline.dimmed,
          finalLineIsEmpty: true,
          renderFn: (int n) => 'L$n',
        ),
        'L6',
        reason: 'dimmed keeps the label; the class is a colour rule',
      );
    });
  });

  group('lineNumberClassName decorations', () {
    ModelDecoration deco(
      String id,
      int startLine,
      int endLine,
      String? className, {
      int endColumn = 1,
    }) => ModelDecoration(
      id: id,
      ownerId: 0,
      range: Range(startLine, 1, endLine, endColumn),
      options: DecorationOptionsLike(lineNumberClassName: className),
    );

    test('keeps truthy class names, sorts by range ends (then stable)', () {
      final List<ModelDecoration> decorations = <ModelDecoration>[
        deco('a', 2, 5, 'a'),
        deco('nodeco', 1, 9, null),
        deco('empty', 1, 9, ''),
        deco('b', 2, 3, 'b'),
        deco('c', 2, 4, 'c'),
      ];
      final List<ModelDecoration> sorted = sortedLineNumberDecorations(
        decorations,
      );
      expect(sorted.map((ModelDecoration d) => d.id).toList(), <String>[
        'b',
        'c',
        'a',
      ]);
      // Equal ranges keep input order (JS Array.sort is stable).
      final List<ModelDecoration> ties = <ModelDecoration>[
        deco('first', 1, 3, 'first'),
        deco('second', 1, 3, 'second'),
      ];
      expect(
        sortedLineNumberDecorations(ties)
            .map((ModelDecoration d) => d.id)
            .toList(),
        <String>['first', 'second'],
      );
    });

    test('ended-first ordering uses range ends, not start lines', () {
      // `Range.compareRangesUsingEnds`: `[1,1 -> 9,1]` ends after `[3,1 -> 4,1]`.
      final List<ModelDecoration> sorted = sortedLineNumberDecorations(
        <ModelDecoration>[
          deco('long', 1, 9, 'long'),
          deco('short', 3, 4, 'short'),
        ],
      );
      expect(sorted.map((ModelDecoration d) => d.id).toList(), <String>[
        'short',
        'long',
      ]);
    });

    test(
      'per-line extraClassNames: startLine <= line <= endLine, in order',
      () {
        final List<ModelDecoration> sorted = sortedLineNumberDecorations(
          <ModelDecoration>[
            deco('a', 2, 5, 'alpha'),
            deco('b', 2, 3, 'beta'),
            deco('c', 3, 4, 'gamma'),
            deco('d', 1, 1, 'delta'),
          ],
        );
        // Upstream appends `' ' + options.lineNumberClassName` per decoration,
        // after skipping decorations whose end line is before the line.
        expect(lineNumberClassNamesForLine(sorted, 1), <String>['delta']);
        expect(lineNumberClassNamesForLine(sorted, 2), <String>[
          'beta',
          'alpha',
        ], reason: 'end-sorted: b (end 3) before a (end 5)');
        expect(lineNumberClassNamesForLine(sorted, 3), <String>[
          'beta',
          'gamma',
          'alpha',
        ]);
        expect(lineNumberClassNamesForLine(sorted, 4), <String>[
          'gamma',
          'alpha',
        ]);
        expect(lineNumberClassNamesForLine(sorted, 5), <String>['alpha']);
        expect(lineNumberClassNamesForLine(sorted, 6), <String>[]);
      },
    );

    test('a decoration class string may hold several CSS class tokens', () {
      final DecorationOptionsLike options = const DecorationOptionsLike(
        lineNumberClassName: 'coverage-deco-gutter coverage-deco-miss',
      );
      final ModelDecoration decoration = ModelDecoration(
        id: 'coverage',
        ownerId: 0,
        range: Range(2, 1, 2, 1),
        options: options,
      );
      final List<ModelDecoration> sorted = sortedLineNumberDecorations(
        <ModelDecoration>[decoration],
      );
      expect(lineNumberClassNamesForLine(sorted, 2), <String>[
        'coverage-deco-gutter coverage-deco-miss',
      ], reason: 'upstream concatenates the raw option string');
    });

    test('deltaDecorations drives lineNumberClassName through the model', () {
      final Document doc = Document.create(_text(5));
      addTearDown(doc.dispose);
      final List<String> ids = doc.deltaDecorations(
        const <String>[],
        <DecorationSpec>[
          DecorationSpec(
            range: Range(2, 1, 4, 1),
            options: const DecorationOptionsLike(lineNumberClassName: 'foo'),
          ),
          DecorationSpec(
            range: Range(2, 1, 3, 1),
            options: const DecorationOptionsLike(lineNumberClassName: 'bar'),
          ),
        ],
      );
      final List<ModelDecoration> sorted = sortedLineNumberDecorations(
        doc.getAllDecorations().where(
          (ModelDecoration d) => ids.contains(d.id),
        ),
      );
      expect(sorted.map((ModelDecoration d) => d.id).toList(), <String>[
        ids[1],
        ids[0],
      ], reason: 'bar ends at line 3, foo at line 4');
      expect(lineNumberClassNamesForLine(sorted, 1), <String>[]);
      expect(lineNumberClassNamesForLine(sorted, 2), <String>['bar', 'foo']);
      expect(lineNumberClassNamesForLine(sorted, 3), <String>['bar', 'foo']);
      expect(lineNumberClassNamesForLine(sorted, 4), <String>['foo']);
      expect(lineNumberClassNamesForLine(sorted, 5), <String>[]);
    });
  });

  group('gutter painter: custom labels + classes', () {
    EditorGutterPainter painterFor(
      Document doc,
      List<ModelDecoration> decorations, {
      int? activeLine,
      LineNumberRenderFn? renderFn,
      MonacoRenderFinalNewline renderFinalNewline = MonacoRenderFinalNewline.on,
      Color? dimmedColor,
    }) {
      final EditorLineMetrics metrics = EditorLineMetrics(
        fontSize: 14,
        lineHeight: 20,
        charWidth: 8,
        letterSpacing: 0,
      );
      return EditorGutterPainter(
        document: doc,
        metrics: metrics,
        scrollTop: 0,
        padding: 8,
        color: const Color(0xFF000000),
        textStyle: const TextStyle(fontSize: 14, color: Color(0xFF000000)),
        activeLineNumber: activeLine,
        activeColor: const Color(0xFFFF0000),
        lineNumbersMode: MonacoLineNumbers.custom,
        lineNumberRenderFn: renderFn,
        lineNumberDecorations: decorations,
        renderFinalNewline: renderFinalNewline,
        dimmedLineNumberColor: dimmedColor,
        cursorLine: activeLine,
        highlightColor: const Color(0x00000000),
      );
    }

    test('labelForModelLine calls the renderFn', () {
      final Document doc = Document.create(_text(4));
      addTearDown(doc.dispose);
      final EditorGutterPainter painter = painterFor(
        doc,
        const <ModelDecoration>[],
        renderFn: (int n) => 'L$n',
      );
      expect(painter.labelForModelLine(1), 'L1');
      expect(painter.labelForModelLine(4), 'L4');
    });

    test('active/dimmed classes are independent of the custom label text', () {
      final Document doc = Document.create('a\nb\nc\n');
      addTearDown(doc.dispose);
      final EditorGutterPainter painter = painterFor(
        doc,
        const <ModelDecoration>[],
        activeLine: 2,
        renderFn: (int n) => n == 2 ? 'current' : 'row$n',
        renderFinalNewline: MonacoRenderFinalNewline.dimmed,
        // The caller resolves `dimmedLineNumberColor(editorLineNumber.*)`;
        // here the registry fallback is foreground at 40% alpha.
        dimmedColor: const Color(0xFF000000).withValues(alpha: 0.4),
      );
      expect(painter.labelForModelLine(2), 'current');
      expect(
        painter.colorForModelLine(2),
        const Color(0xFFFF0000),
        reason: '.line-numbers.active-line-number uses the active colour',
      );
      expect(painter.colorForModelLine(1), const Color(0xFF000000));
      // Final model line 4 is empty -> dimmed colour
      // (editorLineNumber.dimmedForeground absent -> foreground 40% alpha).
      expect(painter.isDimmedFinalLine(4), isTrue);
      expect(painter.labelForModelLine(4), 'row4');
      expect(
        painter.colorForModelLine(4),
        const Color(0xFF000000).withValues(alpha: 0.4),
      );
    });

    test('gutter decorations expose upstream extraClassNames per line', () {
      final Document doc = Document.create(_text(5));
      addTearDown(doc.dispose);
      final List<String> ids = doc.deltaDecorations(
        const <String>[],
        <DecorationSpec>[
          DecorationSpec(
            range: Range(2, 1, 4, 1),
            options: const DecorationOptionsLike(lineNumberClassName: 'foo'),
          ),
          DecorationSpec(
            range: Range(2, 1, 3, 1),
            options: const DecorationOptionsLike(lineNumberClassName: 'bar'),
          ),
        ],
      );
      final List<ModelDecoration> decorations = doc
          .getAllDecorations()
          .where((ModelDecoration d) => ids.contains(d.id))
          .toList();
      final EditorGutterPainter painter = painterFor(
        doc,
        decorations,
        renderFn: (int n) => 'L$n',
      );
      expect(painter.lineNumberClassNamesForModelLine(1), <String>[]);
      expect(painter.lineNumberClassNamesForModelLine(2), <String>[
        'bar',
        'foo',
      ]);
      expect(painter.lineNumberClassNamesForModelLine(3), <String>[
        'bar',
        'foo',
      ]);
      expect(painter.lineNumberClassNamesForModelLine(4), <String>['foo']);
      expect(painter.lineNumberClassNamesForModelLine(5), <String>[]);
      expect(
        painter.lineNumberClassNameSuffixForModelLine(2),
        ' bar foo',
        reason: "upstream extraClassNames += ' ' + className",
      );
    });

    test('shouldRepaint reacts to renderFn and class decorations', () {
      final Document doc = Document.create(_text(3));
      addTearDown(doc.dispose);
      String fnA(int n) => 'A$n';
      String fnB(int n) => 'B$n';
      final EditorGutterPainter a = painterFor(
        doc,
        const <ModelDecoration>[],
        renderFn: fnA,
      );
      final EditorGutterPainter same = painterFor(
        doc,
        const <ModelDecoration>[],
        renderFn: fnA,
      );
      final EditorGutterPainter otherFn = painterFor(
        doc,
        const <ModelDecoration>[],
        renderFn: fnB,
      );
      final ModelDecoration foo = ModelDecoration(
        id: 'foo',
        ownerId: 0,
        range: Range(1, 1, 1, 1),
        options: const DecorationOptionsLike(lineNumberClassName: 'foo'),
      );
      final EditorGutterPainter withClass = painterFor(doc, <ModelDecoration>[
        foo,
      ], renderFn: fnA);
      final EditorGutterPainter sameClass = painterFor(doc, <ModelDecoration>[
        ModelDecoration(
          id: 'foo',
          ownerId: 0,
          range: Range(1, 1, 1, 1),
          options: const DecorationOptionsLike(lineNumberClassName: 'foo'),
        ),
      ], renderFn: fnA);
      expect(a.shouldRepaint(same), isFalse);
      expect(a.shouldRepaint(otherFn), isTrue);
      expect(a.shouldRepaint(withClass), isTrue);
      expect(withClass.shouldRepaint(sameClass), isFalse);
    });
  });

  group('SemiCodeEditor wiring (needs temporary semi_code_editor hunk)', () {
    testWidgets('custom renderFn labels the gutter and keeps gutter visible', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = await _pump(
        tester,
        text: _text(4),
        options: MonacoEditorOptions(lineNumbers: (int n) => 'L$n'),
      );
      final EditorGutterPainter painter = _gutterPainter(tester);
      expect(painter.lineNumbersMode, MonacoLineNumbers.custom);
      expect(painter.lineNumberRenderFn, isNotNull);
      expect(painter.labelForModelLine(1), 'L1');
      expect(painter.labelForModelLine(4), 'L4');
      expect(
        find.byKey(const ValueKey<String>('monaco-line-decorations-margin')),
        findsNothing,
        reason: 'custom is rendered, not off',
      );
      // Cursor moves must not turn the custom label back into the number.
      await tester.pump();
      expect(_gutterPainter(tester).labelForModelLine(2), 'L2');
      expect(controller.options.lineNumbers, MonacoLineNumbers.custom);
    });

    testWidgets('custom renderFn empty string hides that line number', (
      WidgetTester tester,
    ) async {
      await _pump(
        tester,
        text: _text(3),
        options: MonacoEditorOptions(
          lineNumbers: (int n) => n == 2 ? '' : 'L$n',
        ),
      );
      final EditorGutterPainter painter = _gutterPainter(tester);
      expect(painter.labelForModelLine(1), 'L1');
      expect(painter.labelForModelLine(2), '');
      expect(painter.labelForModelLine(3), 'L3');
    });

    testWidgets('custom renderFn respects renderFinalNewline off at EOF', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = await _pump(
        tester,
        text: 'a\nb\n',
        options: MonacoEditorOptions(
          lineNumbers: (int n) => 'L$n',
          renderFinalNewline: MonacoRenderFinalNewline.off,
        ),
      );
      final EditorGutterPainter painter = _gutterPainter(tester);
      expect(controller.model.getLineCount(), 3);
      expect(painter.labelForModelLine(2), 'L2');
      expect(painter.labelForModelLine(3), '');
    });

    testWidgets(
      'lineNumberClassName decorations reach the gutter painter sorted',
      (WidgetTester tester) async {
        final MonacoEditorController controller = await _pump(
          tester,
          text: _text(5),
          options: MonacoEditorOptions(),
        );
        final List<String> ids = controller.model.deltaDecorations(
          const <String>[],
          <DecorationSpec>[
            DecorationSpec(
              range: Range(2, 1, 4, 1),
              options: const DecorationOptionsLike(lineNumberClassName: 'foo'),
            ),
            DecorationSpec(
              range: Range(2, 1, 3, 1),
              options: const DecorationOptionsLike(lineNumberClassName: 'bar'),
            ),
          ],
        );
        addTearDown(() {
          controller.model.deltaDecorations(ids, const <DecorationSpec>[]);
        });
        await tester.pump();
        final EditorGutterPainter painter = _gutterPainter(tester);
        expect(painter.lineNumberClassNamesForModelLine(1), <String>[]);
        expect(painter.lineNumberClassNamesForModelLine(2), <String>[
          'bar',
          'foo',
        ]);
        expect(painter.lineNumberClassNamesForModelLine(3), <String>[
          'bar',
          'foo',
        ]);
        expect(painter.lineNumberClassNamesForModelLine(4), <String>['foo']);
        expect(painter.lineNumberClassNamesForModelLine(5), <String>[]);

        // Removing the decorations clears the classes on the next frame.
        controller.model.deltaDecorations(ids, const <DecorationSpec>[]);
        await tester.pump();
        expect(
          _gutterPainter(tester).lineNumberClassNamesForModelLine(2),
          <String>[],
        );
      },
    );

    testWidgets('sticky preview rows render no number under Custom', (
      WidgetTester tester,
    ) async {
      // Upstream `RenderedStickyLine` (`stickyScrollWidget.ts:506-511`) writes
      // inner text only for On/Interval/Relative; Custom leaves it empty.
      final String text = List<String>.generate(
        25,
        (int i) => String.fromCharCode(0x61 + i),
      ).join('\n');
      final MonacoEditorController controller = MonacoEditorController(
        text: text,
        options: MonacoEditorOptions(
          stickyScroll: true,
          lineNumbers: (int n) => 'L$n',
        ),
      );
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(controller.dispose);
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            scrollState: scroll,
            foldingRegions: const <FoldingRegion>[
              FoldingRegion(startLine: 11, endLine: 24),
              FoldingRegion(startLine: 20, endLine: 24),
            ],
          ),
        ),
      );
      await tester.pump();
      scroll.setScrollPosition(top: 4 + 20 * 19.0 + 5);
      await tester.pump();
      // Sticky rows exist, but no line-number text is shown for them.
      final Finder sticky = find.byKey(
        const ValueKey<String>('monaco-sticky-scroll'),
      );
      expect(sticky, findsOneWidget);
      expect(
        find.descendant(of: sticky, matching: find.text('L11')),
        findsNothing,
      );
      expect(
        find.descendant(of: sticky, matching: find.text('L20')),
        findsNothing,
      );
      expect(
        find.descendant(of: sticky, matching: find.text('k')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  });
}
