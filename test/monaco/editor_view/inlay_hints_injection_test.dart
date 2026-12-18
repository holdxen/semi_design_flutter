// Upstream-derived tests for inlay hints as **real** injected text.
//
// Reference: `src/vs/editor/contrib/inlayHints/browser/inlayHintsController.ts`
// (`_updateHintsDecorators`: one `before`/`after` decoration per label part plus
// padding whitespace, `cursorStops`, `widthInEm`, `maximumLength`, `fixSpace`)
// and `src/vs/editor/common/modelLineProjectionData.ts`
// (`translateToOutputPosition` / `translateToInputOffset` /
// `normalizeOutputPosition` with `InjectedTextCursorStops`).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/inlay_hints_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/language/inlay_hint.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart'
    show CancellationToken;
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/line_injected_text.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const InlayHintLayoutInfo _layout = InlayHintLayoutInfo(
  fontSize: 14,
  fontFamily: 'monospace',
  padding: false,
  isUniform: true,
  editorFontSize: 14,
  editorFontFamily: 'monospace',
);

class _NullProvider implements InlayHintProvider {
  @override
  Future<List<MonacoInlayHint>?> provideInlayHints(
    Document model,
    Range range,
    CancellationToken token,
  ) async => const <MonacoInlayHint>[];
}

InlayHintItem _after(
  Position position, {
  String label = ': int',
  bool paddingLeft = true,
  bool paddingRight = true,
}) =>
    InlayHintItem(
      MonacoInlayHint(
        position: position,
        label: label,
        paddingLeft: paddingLeft,
        paddingRight: paddingRight,
      ),
      InlayHintAnchor(Range(1, 1, 1, 4), InlayHintAnchorDirection.after),
      _NullProvider(),
    );

InlayHintItem _before(Position position, {String label = ': int'}) =>
    InlayHintItem(
      MonacoInlayHint(
        position: position,
        label: label,
        paddingLeft: false,
        paddingRight: false,
      ),
      InlayHintAnchor(Range(1, 1, 1, 4), InlayHintAnchorDirection.before),
      _NullProvider(),
    );

void main() {
  group('InlayHintLayoutInfo', () {
    test('resolves font size / family and isUniform like upstream', () {
      expect(
        InlayHintLayoutInfo.resolve(
          editorFontSize: 14,
          editorFontFamily: 'mono',
        ).fontSize,
        14,
      );
      // 0 (unset), < 5, or > editor font size fall back to the editor font.
      expect(
        InlayHintLayoutInfo.resolve(
                fontSize: 3, editorFontSize: 14, editorFontFamily: 'mono')
            .fontSize,
        14,
      );
      expect(
        InlayHintLayoutInfo.resolve(
                fontSize: 20, editorFontSize: 14, editorFontFamily: 'mono')
            .fontSize,
        14,
      );
      final InlayHintLayoutInfo small = InlayHintLayoutInfo.resolve(
        fontSize: 10,
        fontFamily: 'other',
        padding: true,
        editorFontSize: 14,
        editorFontFamily: 'mono',
      );
      expect(small.fontSize, 10);
      expect(small.fontFamily, 'other');
      expect(small.isUniform, isFalse);
      // `(fontSize / 3) | 0` pixels over the editor font size, in em.
      expect(small.whitespaceWidthInEm, closeTo((10 / 3).floor() / 14, 1e-9));
    });
  });

  group('injected text', () {
    test('a hint becomes before/after decorations and real injected runs', () {
      final TextModel model = TextModel.createFromString('var x');
      addTearDown(model.dispose);
      final InlayHintsInjectionLayer layer =
          InlayHintsInjectionLayer(document: model.document);
      final InlayHintItem item = _after(const Position(1, 4));
      final List<String> ids = layer.update(
        <InlayHintItem>[item],
        layout: _layout,
      );
      expect(ids, hasLength(3)); // paddingLeft, label, paddingRight

      // The model's text is untouched: the hint only lives in the
      // injected-text tree, which is the difference to an overlay list.
      expect(model.getLineContent(1), 'var x');

      final List<LineInjectedText> runs = model.getLineInjectedText(1);
      expect(runs, hasLength(3));
      expect(runs.every((LineInjectedText r) => r.column == 4), isTrue);
      final LineInjectedText label = runs.firstWhere(
        (LineInjectedText r) => r.options.content.isNotEmpty,
      );
      // `fixSpace` turns the label's space into a no-break space.
      expect(label.options.content, ':\u00a0int');
      expect(label.options.cursorStops, InjectedTextCursorStops.none);
      expect(label.options.attachedData,
          isA<RenderedInlayHintLabelPart>());
      final Iterable<LineInjectedText> whitespace = runs.where(
        (LineInjectedText r) => r.options.content.isEmpty,
      );
      expect(whitespace, hasLength(2));
      expect(
        whitespace.every(
            (LineInjectedText r) => r.options.widthInEm == _layout.whitespaceWidthInEm),
        isTrue,
      );
      // The trailing padding asks for a right cursor stop, the leading one does
      // not (upstream `isLast ? Right : None`).
      expect(
        whitespace.map((LineInjectedText r) => r.options.cursorStops).toSet(),
        <int>{
          InjectedTextCursorStops.right,
          InjectedTextCursorStops.none,
        },
      );

      // 1:1 `LineInjectedText.applyInjectedText` — the rendered line.
      expect(layer.displayTextForLine(1), 'var:\u00a0int x');
      // The width-only runs are reported as fixed-width ranges.
      final List<FixedWidthInjectedTextRange> fixed =
          LineInjectedText.getFixedWidthInjectedTextRanges(runs);
      expect(fixed, hasLength(2));
      expect(
        fixed.every(
            (FixedWidthInjectedTextRange r) => r.widthInEm == _layout.whitespaceWidthInEm),
        isTrue,
      );

      // Hover / link gesture payload: the run carries the rendered label part.
      final InlayHintInjectedTextHit? hit = layer.hitTest(
        lineNumber: 1,
        outputOffset: 4,
      );
      expect(hit, isNotNull);
      expect(hit!.isWhitespace, isFalse);
      expect(hit.part!.part.label, ': int'); // the model label, not fixSpace'd
      expect(hit.item, same(item));
      final InlayHintInjectedTextHit? paddingHit = layer.hitTest(
        lineNumber: 1,
        outputOffset: 3,
      );
      expect(paddingHit, isNotNull);
      expect(paddingHit!.isWhitespace, isTrue);
    });

    test('a before-anchored hint injects at the anchor start column', () {
      final TextModel model = TextModel.createFromString('var x');
      addTearDown(model.dispose);
      final InlayHintsInjectionLayer layer =
          InlayHintsInjectionLayer(document: model.document);
      layer.update(<InlayHintItem>[_before(const Position(1, 1))],
          layout: _layout);
      final List<LineInjectedText> runs = model.getLineInjectedText(1);
      expect(runs.single.column, 1);
      // No padding runs: the label sits directly before the model text.
      expect(layer.displayTextForLine(1), ':\u00a0intvar x');
    });

    test('injects on an empty line through showIfCollapsed', () {
      final TextModel model = TextModel.createFromString('');
      addTearDown(model.dispose);
      final InlayHintsInjectionLayer layer =
          InlayHintsInjectionLayer(document: model.document);
      final InlayHintItem item = InlayHintItem(
        const MonacoInlayHint(position: Position(1, 1), label: 'empty'),
        InlayHintAnchor(Range(1, 1, 1, 1), InlayHintAnchorDirection.before),
        _NullProvider(),
      );
      final List<String> ids = layer.update(<InlayHintItem>[item],
          layout: _layout);
      expect(ids, hasLength(3));
      expect(model.getLineInjectedText(1), hasLength(3));
      expect(layer.displayTextForLine(1), 'empty');
    });

    test('the last part without paddingRight is a right cursor stop', () {
      final TextModel model = TextModel.createFromString('var x');
      addTearDown(model.dispose);
      final InlayHintsInjectionLayer layer =
          InlayHintsInjectionLayer(document: model.document);
      layer.update(
        <InlayHintItem>[
          _after(const Position(1, 4), paddingLeft: false, paddingRight: false)
        ],
        layout: _layout,
      );
      final List<LineInjectedText> runs = model.getLineInjectedText(1);
      expect(runs.single.options.content, ':\u00a0int');
      expect(runs.single.options.cursorStops, InjectedTextCursorStops.right);
    });

    test('multi-part labels become one injection per part', () {
      final TextModel model = TextModel.createFromString('var x');
      addTearDown(model.dispose);
      final InlayHintsInjectionLayer layer =
          InlayHintsInjectionLayer(document: model.document);
      final InlayHintItem item = InlayHintItem(
        MonacoInlayHint(
          position: const Position(1, 4),
          label: 'a: int',
          labelParts: <InlayHintLabelPart>[
            const InlayHintLabelPart(label: 'a'),
            const InlayHintLabelPart(label: ': int'),
          ],
          paddingLeft: false,
          paddingRight: false,
        ),
        InlayHintAnchor(Range(1, 1, 1, 4), InlayHintAnchorDirection.after),
        _NullProvider(),
      );
      layer.update(<InlayHintItem>[item], layout: _layout);
      final List<LineInjectedText> runs = model.getLineInjectedText(1);
      expect(runs, hasLength(2));
      // Only the last part may stop the cursor on its right edge.
      expect(
        runs.map((LineInjectedText r) => r.options.cursorStops),
        containsAll(<int>[
          InjectedTextCursorStops.none,
          InjectedTextCursorStops.right,
        ]),
      );
      expect(layer.displayTextForLine(1), 'vara:\u00a0int x');
      final InlayHintInjectedTextHit? firstHit =
          layer.hitTest(lineNumber: 1, outputOffset: 3);
      // Offset 4 is the right edge of the `a` run, so the second part is
      // reached one offset later (`offset <= end` belongs to the run).
      final InlayHintInjectedTextHit? secondHit =
          layer.hitTest(lineNumber: 1, outputOffset: 5);
      expect(firstHit!.part!.part.label, 'a');
      expect(secondHit!.part!.part.label, ': int');
    });

    test('trims a line to maximumLength with an ellipsis', () {
      final TextModel model = TextModel.createFromString('var x');
      addTearDown(model.dispose);
      final InlayHintsInjectionLayer layer =
          InlayHintsInjectionLayer(document: model.document);
      layer.update(
        <InlayHintItem>[
          _after(const Position(1, 4), label: 'abcdefghij', paddingLeft: false)
        ],
        layout: _layout,
        maximumLength: 5,
      );
      final List<LineInjectedText> runs = model.getLineInjectedText(1);
      final String label = runs
          .map((LineInjectedText r) => r.options.content)
          .firstWhere((String c) => c.isNotEmpty);
      expect(label, 'abcde\u2026');
    });

    test('drops whole hints once the line exceeded maximumLength', () {
      final TextModel model = TextModel.createFromString('var x');
      addTearDown(model.dispose);
      final InlayHintsInjectionLayer layer =
          InlayHintsInjectionLayer(document: model.document);
      final InlayHintItem first =
          _after(const Position(1, 4), label: 'abcdef', paddingLeft: false);
      final InlayHintItem second = InlayHintItem(
        const MonacoInlayHint(
            position: Position(1, 4),
            label: 'second',
            paddingLeft: false,
            paddingRight: false),
        InlayHintAnchor(Range(1, 1, 1, 4), InlayHintAnchorDirection.after),
        _NullProvider(),
      );
      layer.update(<InlayHintItem>[first, second],
          layout: _layout, maximumLength: 5);
      // The first label already passed the limit, so the second hint is
      // skipped entirely (`if (maximumLength && currentLineInfo.totalLen >
      // maxLength) continue;`).
      expect(
        model
            .getLineInjectedText(1)
            .map((LineInjectedText r) => r.options.content)
            .where((String c) => c.isNotEmpty),
        isNot(contains('second')),
      );
    });

    test('update replaces its own decorations and removeAllDecorations clears', () {
      final TextModel model = TextModel.createFromString('var x');
      addTearDown(model.dispose);
      final InlayHintsInjectionLayer layer =
          InlayHintsInjectionLayer(document: model.document);
      layer.update(<InlayHintItem>[_after(const Position(1, 4))],
          layout: _layout);
      expect(layer.displayTextForLine(1), contains(':\u00a0int'));
      layer.update(<InlayHintItem>[], layout: _layout);
      expect(layer.decorationIds, isEmpty);
      expect(layer.displayTextForLine(1), 'var x');
      layer.update(<InlayHintItem>[_after(const Position(1, 4))],
          layout: _layout);
      layer.removeAllDecorations();
      expect(layer.decorationIds, isEmpty);
      expect(model.getLineInjectedText(1), isEmpty);
    });
  });

  group('InjectedTextProjection', () {
    late InjectedTextProjection projection;
    final List<LineInjectedText> runs = <LineInjectedText>[
      LineInjectedText(
          0,
          1,
          4,
          const ModelDecorationInjectedTextOptions(
            content: 'XX',
            cursorStops: InjectedTextCursorStops.none,
          ),
          1),
    ];

    setUp(() => projection = InjectedTextProjection(runs));

    test('model offset -> rendered offset respects the affinity', () {
      // 'abc def' with 'XX' injected before column 4 (offset 3).
      expect(projection.translateToOutputOffset(0), 0);
      expect(projection.translateToOutputOffset(2), 2);
      // Exactly on the injection: stays before it with the default affinity…
      expect(projection.translateToOutputOffset(3), 3);
      // …and moves past it with a right affinity (upstream `affinity ===
      // PositionAffinity.Right`).
      expect(
        projection.translateToOutputOffset(
          3,
          affinity: InjectedTextPositionAffinity.right,
        ),
        5,
      );
      expect(projection.translateToOutputOffset(4), 6);
    });

    test('rendered offset -> model offset collapses into the injection', () {
      expect(projection.translateToInputOffset(4), 3); // inside the injected run
      expect(projection.translateToInputOffset(5), 3);
      expect(projection.translateToInputOffset(6), 4);
    });

    test('normalizeOutputOffset collapses to the left edge without a right stop', () {
      // The run is `cursorStops: none`, so both edges reject the caret: an
      // offset on its right edge moves to its left edge.
      expect(projection.getInjectedTextAtOffset(5), isNotNull);
      expect(projection.normalizeOutputOffset(5), 3);
      expect(projection.normalizeOutputOffset(4), 3);
      // Outside the injected text nothing moves.
      expect(projection.normalizeOutputOffset(2), 2);
      expect(projection.normalizeOutputOffset(6), 6);
    });

    test('a right cursor stop keeps the caret on the right edge', () {
      final InjectedTextProjection rightStop = InjectedTextProjection(
        <LineInjectedText>[
          LineInjectedText(
              0,
              1,
              4,
              const ModelDecorationInjectedTextOptions(
                content: 'XX',
                cursorStops: InjectedTextCursorStops.right,
              ),
              1),
        ],
      );
      expect(rightStop.normalizeOutputOffset(5), 5);
    });

    test('unset cursorStops behave like both edges', () {
      final InjectedTextProjection unset = InjectedTextProjection(
        <LineInjectedText>[
          LineInjectedText(0, 1, 4,
              const ModelDecorationInjectedTextOptions(content: 'XX'), 1),
        ],
      );
      expect(hasRightCursorStop(null), isTrue);
      expect(hasLeftCursorStop(null), isTrue);
      // Right edge stays (hasRightCursorStop); an offset strictly inside the
      // run still collapses to its left edge.
      expect(unset.normalizeOutputOffset(5), 5);
      expect(unset.normalizeOutputOffset(4), 3);
    });

    test('rendered length includes the injected content', () {
      expect(projection.injectedLength, 2);
      expect(projection.renderedLength(5), 7);
    });
  });
}
