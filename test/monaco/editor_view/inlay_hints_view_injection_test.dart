// Upstream-derived tests for inlay hints rendered as **real injected text** in
// the view.
//
// Reference: `src/vs/editor/contrib/inlayHints/browser/inlayHintsController.ts`
// (`_updateHintsDecorators`: one `before`/`after` decoration per label part plus
// padding whitespace, `cursorStops`, `widthInEm`, `maximumLength`, `fixSpace`)
// and `src/vs/editor/common/model/modelLineProjectionData.ts`
// (`translateToOutputPosition` / `translateToInputOffset` /
// `normalizeOutputPosition` with `InjectedTextCursorStops`).
//
// These pin down the view half of the port: `EditorViewport.injectedDisplayText`
// replaces the old overlay string splice, and `MonacoEditorView` maps mouse
// positions through `InjectedTextProjection` instead of counting overlay hints.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_viewport.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/inlay_hints_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/syntax_highlighter.dart'
    show SyntaxSpan;
import 'package:semi_design_flutter/src/monaco/language/inlay_hint.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart'
    show CancellationToken, LanguageSelector;
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/line_injected_text.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const EditorLineMetrics _metrics = EditorLineMetrics(
  fontSize: 14,
  lineHeight: 20,
  charWidth: 8,
  letterSpacing: 0,
);

const TextStyle _textStyle = TextStyle(fontSize: 14, fontFamily: 'monospace');

/// 1:1 `_getLayoutInfo` with a uniform (padding-off) editor font: the padding
/// whitespace of a hint is `widthInEm = floor(fontSize / 3) / editorFontSize`
/// (`= 4 / 14 ≈ 0.2857em`, i.e. one character cell on an 8px grid).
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

/// A provider whose single hint sits at `(1, 4)` of `var x` — the anchor
/// `InlayHintsFragments.create` derives is the `after` direction on `var`.
class _FixedHintProvider implements InlayHintProvider {
  @override
  Future<List<MonacoInlayHint>?> provideInlayHints(
    Document model,
    Range range,
    CancellationToken token,
  ) async => const <MonacoInlayHint>[
    MonacoInlayHint(position: Position(1, 4), label: ': int'),
  ];
}

InlayHintItem _afterHint(
  Position position, {
  String label = ': int',
  bool paddingLeft = true,
  bool paddingRight = true,
}) => InlayHintItem(
  MonacoInlayHint(
    position: position,
    label: label,
    paddingLeft: paddingLeft,
    paddingRight: paddingRight,
  ),
  InlayHintAnchor(
    Range(1, 1, position.lineNumber, position.column),
    InlayHintAnchorDirection.after,
  ),
  _NullProvider(),
);

Document _doc(String text) => Document.create(text);

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 500, height: 240, child: child),
    ),
  ),
);

EditorLineWidget _firstRow(WidgetTester tester) => tester
    .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
    .firstWhere((EditorLineWidget row) => row.line.lineNumber == 1);

/// A `SemiCodeEditor` whose injected hint is driven through the real service +
/// layer path, with the row geometry needed to click display columns.
class _HintEditor {
  _HintEditor(this.controller, this.renderedRow, this.lineHeight, this.origin);

  final MonacoEditorController controller;
  final RenderEditorLine renderedRow;
  final double lineHeight;
  final Offset origin;

  Future<Selection> tapColumn(WidgetTester tester, int column) async {
    await tester.tapAt(
      origin + Offset(renderedRow.localOffsetOfColumn(column), lineHeight / 2),
    );
    await tester.pump();
    return controller.primarySelection;
  }
}

Future<_HintEditor> _pumpHintEditor(WidgetTester tester) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: 'var x',
  );
  final InlayHintService service = InlayHintService();
  service.registry.register(
    selector: const LanguageSelector.language('plaintext'),
    provider: _FixedHintProvider(),
  );
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    _host(SemiCodeEditor(controller: controller, inlayHintService: service)),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pump();

  final EditorLineWidget row = _firstRow(tester);
  expect(row.line.text, 'var :\u00a0int  x');
  final MonacoEditorView view = tester.widget<MonacoEditorView>(
    find.byType(MonacoEditorView),
  );
  return _HintEditor(
    controller,
    tester.renderObject<RenderEditorLine>(find.byWidget(row)),
    view.metrics.lineHeight,
    tester.getTopLeft(find.byType(MonacoEditorView)),
  );
}

void main() {
  group('injected text in the rendered row', () {
    testWidgets('the model run replaces the overlay splice and widens the row', (
      WidgetTester tester,
    ) async {
      final Document doc = _doc('var x');
      addTearDown(doc.dispose);
      final InlayHintsInjectionLayer layer = InlayHintsInjectionLayer(
        document: doc,
      );
      layer.update(<InlayHintItem>[
        _afterHint(const Position(1, 4)),
      ], layout: _layout);

      double? measuredWidth;
      await tester.pumpWidget(
        _host(
          EditorViewport(
            document: doc,
            metrics: _metrics,
            textStyle: _textStyle,
            // `LineInjectedText.applyInjectedText` is exactly what the host
            // hands the viewport.
            injectedDisplayText: layer.displayTextForLine,
            injectedTextColors: (LineInjectedText run) =>
                (foreground: const Color(0xFFFF0000), background: null),
            onContentWidthMeasured: (double width) => measuredWidth = width,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      final EditorLineWidget row = _firstRow(tester);
      // `var` + padding cell + `: int` (its space fixed to U+00A0) + padding
      // cell + ` x`: the padding is width-only upstream and materialised as one
      // character cell here.
      expect(row.line.text, 'var :\u00a0int  x');
      expect(':\u00a0int'.allMatches(row.line.text), hasLength(1));
      // 5 model columns + 5 label columns + 2 padding cells.
      expect(measuredWidth, 12 * _metrics.charWidth);

      final SyntaxSpan labelSpan = row.line.spans.firstWhere(
        (SyntaxSpan span) => span.start == 4 && span.end == 9,
      );
      expect(labelSpan.foreground, 0xFFFF0000);
    });

    testWidgets(
      'paddingLeft/paddingRight reserve the cells of their widthInEm',
      (WidgetTester tester) async {
        final Document doc = _doc('var x');
        addTearDown(doc.dispose);
        final InlayHintsInjectionLayer layer = InlayHintsInjectionLayer(
          document: doc,
        );
        layer.update(<InlayHintItem>[
          _afterHint(
            const Position(1, 4),
            paddingLeft: false,
            paddingRight: false,
          ),
        ], layout: _layout);

        await tester.pumpWidget(
          _host(
            EditorViewport(
              document: doc,
              metrics: _metrics,
              textStyle: _textStyle,
              injectedDisplayText: layer.displayTextForLine,
            ),
          ),
        );
        await tester.pump();

        final EditorLineWidget row = _firstRow(tester);
        // No padding: the label attaches straight to `var` / ` x`.
        expect(row.line.text, 'var:\u00a0int x');

        // `widthInEm` is 4px on a 8px grid: one cell per half, the character-grid
        // materialisation of upstream's measured fixed width.
        final List<LineInjectedText> runs = layer.injectedTextForLine(1);
        expect(runs, hasLength(1));
        expect(
          injectedTextCellsForRun(runs.first, fontSize: 14, charWidth: 8),
          0,
          reason: 'a content run occupies its characters, not a width box',
        );
        layer.update(<InlayHintItem>[
          _afterHint(const Position(1, 4)),
        ], layout: _layout);
        final List<LineInjectedText> padded = layer.injectedTextForLine(1);
        expect(padded, hasLength(3));
        expect(
          injectedTextCellsForRun(padded.first, fontSize: 14, charWidth: 8),
          1,
          reason: 'floor(14 / 3) = 4px of whitespace is one 8px cell',
        );
        expect(
          injectedTextCellsForRun(padded.last, fontSize: 14, charWidth: 8),
          1,
        );
      },
    );

    testWidgets('maximumLength trims the line with a trailing ellipsis', (
      WidgetTester tester,
    ) async {
      final Document doc = _doc('var x');
      addTearDown(doc.dispose);
      final InlayHintsInjectionLayer layer = InlayHintsInjectionLayer(
        document: doc,
      );
      layer.update(
        <InlayHintItem>[_afterHint(const Position(1, 4), label: 'x' * 60)],
        layout: _layout,
        maximumLength: 43,
      );

      await tester.pumpWidget(
        _host(
          EditorViewport(
            document: doc,
            metrics: _metrics,
            textStyle: _textStyle,
            injectedDisplayText: layer.displayTextForLine,
          ),
        ),
      );
      await tester.pump();

      // `currentLineInfo.totalLen` trimming: the first 43 characters stay and
      // the label ends with U+2026.
      expect(_firstRow(tester).line.text, 'var ${'x' * 43}\u2026  x');
    });

    testWidgets('a host without injections renders exactly as before', (
      WidgetTester tester,
    ) async {
      final Document doc = _doc('var x');
      addTearDown(doc.dispose);
      final InlayHintsInjectionLayer layer = InlayHintsInjectionLayer(
        document: doc,
      );
      layer.update(const <InlayHintItem>[], layout: _layout);

      double? measuredWidth;
      await tester.pumpWidget(
        _host(
          EditorViewport(
            document: doc,
            metrics: _metrics,
            textStyle: _textStyle,
            // The hook is present but the model has nothing to inject: the row
            // must be byte-identical to the no-injection path.
            injectedDisplayText: layer.displayTextForLine,
            onContentWidthMeasured: (double width) => measuredWidth = width,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(_firstRow(tester).line.text, 'var x');
      expect(measuredWidth, 5 * _metrics.charWidth);
    });

    testWidgets('without the injection hook the model runs stay invisible', (
      WidgetTester tester,
    ) async {
      final Document doc = _doc('var x');
      addTearDown(doc.dispose);
      final InlayHintsInjectionLayer layer = InlayHintsInjectionLayer(
        document: doc,
      );
      layer.update(<InlayHintItem>[
        _afterHint(const Position(1, 4)),
      ], layout: _layout);

      await tester.pumpWidget(
        _host(
          EditorViewport(
            document: doc,
            metrics: _metrics,
            textStyle: _textStyle,
            // No hook: the legacy `EditorInlayHint` overlay path is the only
            // owner, and it has no hints here.
          ),
        ),
      );
      await tester.pump();

      expect(_firstRow(tester).line.text, 'var x');
    });
  });

  group('column mapping through InjectedTextProjection', () {
    // One tap per test: the view's click-count bookkeeping reads the real clock
    // (`DateTime.now()`), so two taps inside one test would be a double-click.
    testWidgets('a click inside the injected label collapses to its column', (
      WidgetTester tester,
    ) async {
      final _HintEditor editor = await _pumpHintEditor(tester);
      expect(
        await editor.tapColumn(tester, 5),
        Selection.collapsed(const Position(1, 4)),
        reason:
            'rendered offset 4 is inside the label: '
            'translateToInputOffset collapses it into the run',
      );
    });

    testWidgets('a click on the label stays on the anchor column', (
      WidgetTester tester,
    ) async {
      final _HintEditor editor = await _pumpHintEditor(tester);
      expect(
        await editor.tapColumn(tester, 7),
        Selection.collapsed(const Position(1, 4)),
      );
    });

    testWidgets('the padding cell after the label still maps to the anchor', (
      WidgetTester tester,
    ) async {
      final _HintEditor editor = await _pumpHintEditor(tester);
      // Materialised `widthInEm` cells are not model characters, so a click on
      // them cannot move past the injection.
      expect(
        await editor.tapColumn(tester, 11),
        Selection.collapsed(const Position(1, 4)),
      );
    });

    testWidgets('the first model column after the hint maps past it', (
      WidgetTester tester,
    ) async {
      final _HintEditor editor = await _pumpHintEditor(tester);
      expect(
        await editor.tapColumn(tester, 12),
        Selection.collapsed(const Position(1, 5)),
      );
    });

    testWidgets(
      'the row width and the projection agree on the injected columns',
      (WidgetTester tester) async {
        final Document doc = _doc('var x');
        addTearDown(doc.dispose);
        final InlayHintsInjectionLayer layer = InlayHintsInjectionLayer(
          document: doc,
        );
        layer.update(<InlayHintItem>[
          _afterHint(const Position(1, 4)),
        ], layout: _layout);

        await tester.pumpWidget(
          _host(
            EditorViewport(
              document: doc,
              metrics: _metrics,
              textStyle: _textStyle,
              injectedDisplayText: layer.displayTextForLine,
            ),
          ),
        );
        await tester.pump();

        final InjectedTextProjection projection = layer.projectionForLine(1);
        // `renderedLength` counts the content runs only; the padding boxes add
        // two character cells, which is exactly why the view asks the shared
        // `injectedTextCellsForRun` rule instead of the projection length.
        expect(projection.renderedLength('var x'.length), 10);
        expect(_firstRow(tester).line.text.length, 12);
      },
    );
  });
}
