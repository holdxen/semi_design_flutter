// F-31 residual (wave153): every `SyntaxSpan` reconstruction site that only
// rewrites offsets or token colours must preserve the CSS-facing fields the
// viewport renderer consumes (wave152 `SyntaxSpan` extras).
//
// Reconstruction sites covered:
//  * `display_text.dart` `shiftSpansForTabs` — tab expansion rewrites offsets;
//  * `bracket_pair_colorizer.dart` `applyBracketColors` — bracket foregrounds
//    replace the foreground and split runs;
//  * `editor_row_source.dart` `ViewModelRowSource.spansOf` — wrapping clips
//    model spans to a view row and shifts them to row-local offsets;
//  * `semantic_token_merge.dart` `mergeSemanticTokens` — semantic tokens
//    override foreground/background/font-style only (upstream
//    `SparseTokensStore.addSparseTokens`), so a decoration's font/padding box
//    metadata (not part of encoded token metadata) must pass through untouched.
//
// Without these, an inlay hint's `fontSize` / `fontFamily` / `padding` /
// `borderRadius` / `textDecoration` / `cursor` is silently dropped the moment
// braces are colourised, tabs expanded, wrapping clips a row, or semantic
// tokens merge — the CSS-via-transform path.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/bracket_pair_colorizer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/display_text.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_row_source.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_viewport.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/syntax_highlighter.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_model.dart';
import 'package:semi_design_flutter/src/monaco/language/semantic_token_merge.dart';
import 'package:semi_design_flutter/src/monaco/language/semantic_token_styling.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

const EditorLineMetrics _metrics = EditorLineMetrics(
  fontSize: 14,
  lineHeight: 20,
  charWidth: 8,
  letterSpacing: 0,
);

const TextStyle _textStyle = TextStyle(fontSize: 14, fontFamily: 'monospace');

/// A syntax span carrying every wave152 CSS-facing field.
SyntaxSpan _styledSpan({required int start, required int end}) => SyntaxSpan(
  start: start,
  end: end,
  foreground: 0xFF112233,
  background: 0x44AABBCC,
  fontStyle: 1 | 4,
  fontSize: 18,
  fontFamily: 'Fira Code',
  fontFamilyFallback: const <String>['Droid Sans Mono', 'monospace'],
  fontWeight: 600,
  textDecoration: 'underline',
  cursor: 'pointer',
  paddingTop: 1,
  paddingRight: 3,
  paddingBottom: 1,
  paddingLeft: 3,
  borderRadiusTopLeft: 3,
  borderRadiusTopRight: 0,
  borderRadiusBottomRight: 0,
  borderRadiusBottomLeft: 3,
);

void _expectCssFields(SyntaxSpan span) {
  expect(span.fontSize, 18);
  expect(span.fontFamily, 'Fira Code');
  expect(span.fontFamilyFallback, const <String>[
    'Droid Sans Mono',
    'monospace',
  ]);
  expect(span.fontWeight, 600);
  expect(span.textDecoration, 'underline');
  expect(span.cursor, 'pointer');
  expect(span.paddingTop, 1);
  expect(span.paddingRight, 3);
  expect(span.paddingBottom, 1);
  expect(span.paddingLeft, 3);
  expect(span.borderRadiusTopLeft, 3);
  expect(span.borderRadiusTopRight, 0);
  expect(span.borderRadiusBottomRight, 0);
  expect(span.borderRadiusBottomLeft, 3);
  expect(span.hasPaddingBox, isTrue);
}

/// The paragraph a test needs from `semantic_token_merge.dart`.
SemanticTokenLineSpan _semantic(
  int start,
  int end, {
  int? foreground,
  int? background,
  bool? bold,
  bool? italic,
}) {
  final SemanticTokenStyle style = SemanticTokenStyle(
    foreground: foreground,
    background: background,
    bold: bold,
    italic: italic,
  );
  return SemanticTokenLineSpan(
    startCharacter: start,
    endCharacter: end,
    metadata: SemanticTokenMetadata.encode(style),
    style: style,
  );
}

/// Minimal `SyntaxHighlighter` stand-in: `ViewModelRowSource.spansOf` only
/// calls `spansFor`, so the row-source clip can be fed an arbitrary model span
/// list (one carrying CSS fields, which a TextMate tokenizer never emits).
class _FixedSpansHighlighter implements SyntaxHighlighter {
  _FixedSpansHighlighter(this.spans);

  final List<SyntaxSpan> spans;

  @override
  List<SyntaxSpan> spansFor(
    int lineNumber,
    String Function(int line) lineText, {
    required int totalLines,
  }) => spans;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 400, height: 160, child: child),
    ),
  ),
);

void main() {
  group('shiftSpansForTabs', () {
    test('rewrites offsets only and keeps every CSS field', () {
      final SyntaxSpan span = _styledSpan(start: 0, end: 10);
      // 'a\tbcdefghi' → 'a   bcdefghi' (tab at visual column 1 expands to 3).
      final List<SyntaxSpan> shifted = shiftSpansForTabs(
        <SyntaxSpan>[span],
        'a\tbcdefghi',
        4,
      );

      expect(shifted, hasLength(1));
      expect(shifted.single.start, 0);
      expect(shifted.single.end, 12);
      expect(shifted.single.foreground, span.foreground);
      expect(shifted.single.background, span.background);
      expect(shifted.single.fontStyle, span.fontStyle);
      _expectCssFields(shifted.single);
      expect(
        shifted.single.sameStyle(span),
        isTrue,
        reason: 'only the offsets may change',
      );
    });
  });

  group('applyBracketColors', () {
    test('preserves CSS fields on recoloured bracket runs', () {
      final SyntaxSpan span = _styledSpan(start: 0, end: 5);
      final List<SyntaxSpan> out = applyBracketColors(
        <SyntaxSpan>[span],
        5,
        <int, int>{0: 0, 4: 1},
        <int>[0xFFFF0000, 0xFF00FF00],
        0xFF000000,
      );

      // '(' recoloured, 'abc' keeps the syntax colour, ')' recoloured.
      expect(out, hasLength(3));
      expect(<int>[out[0].start, out[0].end], <int>[0, 1]);
      expect(<int>[out[1].start, out[1].end], <int>[1, 4]);
      expect(<int>[out[2].start, out[2].end], <int>[4, 5]);
      expect(out[0].foreground, 0xFFFF0000);
      expect(out[1].foreground, 0xFF112233);
      expect(out[2].foreground, 0xFF00FF00);
      for (final SyntaxSpan run in out) {
        _expectCssFields(run);
        expect(run.background, 0x44AABBCC);
        expect(run.fontStyle, 1 | 4);
      }
    });

    test('keeps CSS style runs apart even when their token styles match', () {
      final SyntaxSpan padded = _styledSpan(start: 0, end: 1);
      const SyntaxSpan plain = SyntaxSpan(
        start: 1,
        end: 2,
        foreground: 0xFF112233,
        background: 0x44AABBCC,
        fontStyle: 1 | 4,
      );
      final List<SyntaxSpan> out = applyBracketColors(
        <SyntaxSpan>[padded, plain],
        2,
        <int, int>{0: 0},
        <int>[0xFFFF0000],
        0xFF000000,
      );

      // Both cells share foreground/background/font-style, but only the first
      // carries a CSS padding box: the runs must not merge the styling away.
      expect(out, hasLength(2));
      expect(out[0].foreground, 0xFFFF0000);
      expect(out[0].start, 0);
      expect(out[0].end, 1);
      _expectCssFields(out[0]);
      expect(out[1].foreground, 0xFF112233);
      expect(out[1].start, 1);
      expect(out[1].end, 2);
      expect(out[1].fontSize, isNull);
      expect(out[1].paddingLeft, 0);
      expect(out[1].hasPaddingBox, isFalse);
    });
  });

  group('ViewModelRowSource.spansOf', () {
    test('clipped wrapped-row spans keep every CSS field', () {
      final TextModel model = TextModel.createFromString('abcdefghij');
      addTearDown(model.dispose);
      final ViewModel viewModel = ViewModel(model);
      addTearDown(viewModel.dispose);
      viewModel.setWrapColumn(4);

      final SyntaxSpan styled = _styledSpan(start: 0, end: 10);
      final ViewModelRowSource source = ViewModelRowSource(
        viewModel: viewModel,
        highlighter: _FixedSpansHighlighter(<SyntaxSpan>[styled]),
      );
      expect(source.rowCount, 3);

      for (int row = 1; row <= 3; row++) {
        final List<SyntaxSpan> spans = source.spansOf(row);
        expect(spans, hasLength(1), reason: 'row $row');
        expect(spans.single.start, 0, reason: 'row $row is row-local');
        expect(
          spans.single.end,
          viewModel.getLine(row).content.length,
          reason: 'row $row covers its own wrap segment',
        );
        expect(
          spans.single.sameStyle(styled),
          isTrue,
          reason: 'row $row must keep the span style',
        );
        _expectCssFields(spans.single);
      }
    });
  });

  group('mergeSemanticTokens', () {
    test('a colour override keeps the grammar span CSS fields', () {
      final SyntaxSpan grammar = _styledSpan(start: 0, end: 10);
      final List<SyntaxSpan> merged = mergeSemanticTokens(
        <SyntaxSpan>[grammar],
        <SemanticTokenLineSpan>[_semantic(2, 5, foreground: 0xFFAA0000)],
        'abcdefghij',
      );

      expect(
        merged.map((SyntaxSpan span) => '${span.start}-${span.end}'),
        <String>['0-2', '2-5', '5-10'],
      );
      for (final SyntaxSpan span in merged) {
        _expectCssFields(span);
        expect(span.background, 0x44AABBCC);
        expect(span.fontStyle, 1 | 4, reason: 'no semantic font-style set');
      }
      expect(merged[0].foreground, 0xFF112233);
      expect(merged[1].foreground, 0xFFAA0000);
      expect(merged[2].foreground, 0xFF112233);
    });

    test('a token spanning two grammar spans keeps each CSS style', () {
      final SyntaxSpan first = _styledSpan(start: 0, end: 5);
      const SyntaxSpan second = SyntaxSpan(
        start: 5,
        end: 10,
        foreground: 0xFF445566,
        background: 0x55223344,
        fontStyle: 2,
        fontSize: 12,
        fontFamily: 'monospace',
        fontWeight: 700,
        paddingLeft: 4,
        paddingRight: 4,
        borderRadiusTopLeft: 2,
        borderRadiusTopRight: 2,
        borderRadiusBottomRight: 2,
        borderRadiusBottomLeft: 2,
      );
      final List<SyntaxSpan> merged = mergeSemanticTokens(
        <SyntaxSpan>[first, second],
        <SemanticTokenLineSpan>[
          _semantic(2, 8, foreground: 0xFFAA0000, bold: true),
        ],
        'abcdefghij',
      );

      expect(
        merged.map((SyntaxSpan span) => '${span.start}-${span.end}'),
        <String>['0-2', '2-5', '5-8', '8-10'],
      );
      // The part before the token is pure grammar style.
      expect(merged[0].foreground, 0xFF112233);
      expect(merged[0].fontSize, 18);
      // The 2-5 segment derives from `first` (with the semantic foreground and
      // the semantic bold bit added to the grammar italic/underline bits).
      _expectCssFields(merged[1]);
      expect(merged[1].foreground, 0xFFAA0000);
      expect(merged[1].fontStyle, 1 | 4 | 2);
      // The 5-8 segment derives from `second`.
      expect(merged[2].foreground, 0xFFAA0000);
      expect(merged[2].background, 0x55223344);
      expect(merged[2].fontSize, 12);
      expect(merged[2].fontFamily, 'monospace');
      expect(merged[2].fontWeight, 700);
      expect(merged[2].paddingLeft, 4);
      expect(merged[2].paddingRight, 4);
      expect(merged[2].hasPaddingBox, isTrue);
      expect(merged[2].fontStyle, 2);
      // The tail after the token resumes `second` with its original colour.
      expect(merged[3].foreground, 0xFF445566);
      expect(merged[3].fontSize, 12);
      expect(merged[3].paddingLeft, 4);
    });
  });

  group('EditorViewport transform + content width', () {
    testWidgets(
      'a transform adding CSS padding reaches the row and the measured width',
      (WidgetTester tester) async {
        final Document doc = Document.create('abc');
        addTearDown(doc.dispose);
        double? measured;

        await tester.pumpWidget(
          _host(
            EditorViewport(
              document: doc,
              metrics: _metrics,
              textStyle: _textStyle,
              transformSpans: (
                int modelLine,
                String text,
                List<SyntaxSpan> spans,
              ) => <SyntaxSpan>[_styledSpan(start: 0, end: text.length)],
              onContentWidthMeasured: (double width) => measured = width,
            ),
          ),
        );
        await tester.pump();

        final EditorLineWidget row = tester
            .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
            .firstWhere((EditorLineWidget row) => row.line.lineNumber == 1);
        expect(row.line.text, 'abc');
        expect(row.line.spans, hasLength(1));
        _expectCssFields(row.line.spans.single);

        final RenderEditorLine render = tester.renderObject<RenderEditorLine>(
          find.byWidget(row),
        );
        expect(
          render.debugTextSpan.children!.whereType<WidgetSpan>(),
          hasLength(2),
          reason: 'the transform span padding is laid out as placeholders',
        );

        // 3 grid columns * 8px + the span's 3px left + 3px right padding.
        expect(measured, closeTo(3 * _metrics.charWidth + 6, 0.001));
        expect(measured, greaterThan(3 * _metrics.charWidth));
      },
    );
  });
}
