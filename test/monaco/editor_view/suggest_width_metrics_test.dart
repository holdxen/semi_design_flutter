// Upstream-derived tests for the suggest widget width measurement that closes
// the MON-F-56 "width estimate ignores suggestFontSize / real font metrics" gap.
//
// Upstream references (VS Code HEAD bfbf12b35b9 = 1.148.0):
//  * `contrib/suggest/browser/suggestWidget.ts` `_measureContentWidth` (`:947-988`):
//    measures the widest `label + inline detail` with
//    `fontSize = editor.suggestFontSize || fontInfo.fontSize` and adds
//    `chrome = 2 * itemHeight + 2 * horizontalPadding + 20`;
//  * `suggestWidget.ts` `_layout` (`:856-869`): with `editor.suggest.fitWidthToDetails`
//    the width expands to `max(width, min(cap, _measureContentWidth(info)))`,
//    `cap = min(maxWidth, editorLayout.width)`,
//    `maxWidth = bodyWidth - borderHeight - 2 * horizontalPadding`;
//  * `suggestWidget.ts` `getLayoutInfo` (`:992-1003`): `horizontalPadding = 14`,
//    `minSize.width = 220`, `defaultSize.width = 430`;
//  * `suggestWidget.ts` `:975-977`: canvas-unavailable fallback is
//    `pLabelLen * typicalHalfwidthCharacterWidth`;
//  * `common/config/editorOptions.ts` `:5139-5145` (`@internal`,
//    `fitWidthToDetails`), default `false` at `:5278`;
//  * `suggestWidgetRenderer.ts` `configureFont` (`:116-139`): row font family,
//    `suggestFontSize || fontInfo.fontSize`, and letter spacing;
//  * `completionModel.ts` `:238`: `pLabelLen = quickSelect(n - .85, labelLengths)`,
//    which truncates to the maximum label length.
//
// The port has no canvas 2D `measureText`: the measurement uses a one-line
// `TextPainter` with the same row style the `Text` widgets render with, and
// `monacoStandaloneOptionSpecs` carries the VS Code 1.148-only nested option
// (the captured Monaco 0.57 `suggest` default does not contain it, so the
// 180-key parity snapshot stays untouched).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/controller/options_registry.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/font_family.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Widget _host(Widget child, {double width = 760}) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: width, height: 240, child: child),
    ),
  ),
);

Finder get _panel => find.byKey(const ValueKey<String>('monaco-suggest'));

Finder _suggestItem(int index) =>
    find.byKey(ValueKey<String>('monaco-suggest-item-$index'));

double _panelWidth(WidgetTester tester) => tester.getSize(_panel).width;

class _ItemsProvider implements CompletionProvider {
  _ItemsProvider(this.items);
  final List<CompletionItem> items;

  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async => CompletionList(items: items);
}

Future<MonacoEditorController> _mount(
  WidgetTester tester, {
  required List<CompletionItem> items,
  required MonacoEditorOptions options,
  double width = 760,
}) async {
  final CompletionService service = CompletionService();
  service.registry.register(
    selector: const LanguageSelector.language('plaintext'),
    provider: _ItemsProvider(items),
  );
  final MonacoEditorController controller = MonacoEditorController(
    text: 'a',
    options: options,
  );
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(controller: controller, completionService: service),
      width: width,
    ),
  );
  await tester.pump();
  controller.setSelections(<Selection>[
    Selection.collapsed(const Position(1, 2)),
  ]);
  await tester.pump();
  expect(controller.executeCommand(MonacoViewCommands.triggerSuggest), isTrue);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 30));
  await tester.pump();
  expect(_suggestItem(0), findsOneWidget);
  return controller;
}

MonacoEditorOptions _options({bool fitWidthToDetails = false}) =>
    MonacoEditorOptions(
      fontFamily: MonacoEditorOptions.defaults.fontFamily,
      fontSize: 14,
      lineHeight: 20,
      wordBasedSuggestions: MonacoWordBasedSuggestions.off,
      suggest: MonacoSuggestOptions(fitWidthToDetails: fitWidthToDetails),
    );

/// The row font the widget resolves for [_options] (editor font family stack).
TextStyle _rowTextStyle(double fontSize, {double letterSpacing = 0}) {
  final ({String family, List<String> fallback}) resolved =
      resolveMonacoFontFamily(MonacoEditorOptions.defaults.fontFamily);
  return TextStyle(
    fontFamily: resolved.family,
    fontFamilyFallback: resolved.fallback,
    fontSize: fontSize,
    letterSpacing: letterSpacing,
  );
}

/// The width the widget is expected to compute from the same row style and the
/// `_layout` formula; font metrics depend on the host, so expectations are
/// derived from the real `TextPainter` measurement rather than hard-coded glyph
/// advances.
double _expectedPanelWidth({
  required List<CompletionItem> items,
  double fontSize = 14,
  bool fitWidthToDetails = false,
  double letterSpacing = 0,
  double viewportWidth = 760,
}) {
  final ({double label, double detail}) measured = measureSuggestContentText(
    items: items,
    style: _rowTextStyle(fontSize, letterSpacing: letterSpacing),
    fallbackAdvance: 0.0,
  );
  final double mainWidth = suggestPanelMainWidth(
    measured: measured,
    itemHeight: 20,
    viewportWidth: viewportWidth,
    fitWidthToDetails: fitWidthToDetails,
  );
  // `totalWidth = mainWidth + detailsWidth + 2` in `_buildSuggestOverlay`.
  return mainWidth + 2;
}

void main() {
  group('suggest width formula (SuggestWidget._measureContentWidth)', () {
    test('chrome is 2 * itemHeight + 2 * horizontalPadding + 20', () {
      // itemHeight 20, horizontalPadding 14 -> chrome 88
      // available = 500 - 2 * 1 - 2 * 14 = 470
      expect(
        suggestPanelMainWidth(
          measured: (label: 300.0, detail: 200.0),
          itemHeight: 20,
          viewportWidth: 500,
          fitWidthToDetails: false,
        ),
        388.0,
      );
    });

    test('fitWidthToDetails expands to the widest label + detail, capped', () {
      // detail longer than label: 500 + 88 = 588 > cap 470
      expect(
        suggestPanelMainWidth(
          measured: (label: 300.0, detail: 500.0),
          itemHeight: 20,
          viewportWidth: 500,
          fitWidthToDetails: true,
        ),
        470.0,
      );
      // detail shorter than label: width stays at the label width
      expect(
        suggestPanelMainWidth(
          measured: (label: 300.0, detail: 300.0),
          itemHeight: 20,
          viewportWidth: 500,
          fitWidthToDetails: true,
        ),
        388.0,
      );
      // option off: a long detail never widens the panel
      expect(
        suggestPanelMainWidth(
          measured: (label: 300.0, detail: 900.0),
          itemHeight: 20,
          viewportWidth: 500,
          fitWidthToDetails: false,
        ),
        388.0,
      );
    });

    test('minSize 220 and maxWidth cap clamp the result', () {
      expect(
        suggestPanelMainWidth(
          measured: (label: 5.0, detail: 5.0),
          itemHeight: 20,
          viewportWidth: 500,
          fitWidthToDetails: false,
        ),
        220.0,
      );
      // viewport 300 -> maxWidth 270
      expect(
        suggestPanelMainWidth(
          measured: (label: 300.0, detail: 900.0),
          itemHeight: 20,
          viewportWidth: 300,
          fitWidthToDetails: true,
        ),
        270.0,
      );
      // viewport narrower than minSize: maxWidth wins (210 < 220)
      expect(
        suggestPanelMainWidth(
          measured: (label: 300.0, detail: 900.0),
          itemHeight: 20,
          viewportWidth: 240,
          fitWidthToDetails: true,
        ),
        210.0,
      );
    });

    test('no layout context leaves the measured width unclamped', () {
      // `viewportWidth <= 0` (widget not laid out yet): no maxWidth cap.
      expect(
        suggestPanelMainWidth(
          measured: (label: 300.0, detail: 500.0),
          itemHeight: 20,
          viewportWidth: 0,
          fitWidthToDetails: true,
        ),
        588.0,
      );
      // the 220 minimum still applies
      expect(
        suggestPanelMainWidth(
          measured: (label: 5.0, detail: 5.0),
          itemHeight: 20,
          viewportWidth: 0,
          fitWidthToDetails: false,
        ),
        220.0,
      );
    });
  });

  group('suggest text measurement', () {
    test('picks the widest label and the widest label + detail', () {
      final ({double label, double detail}) measured =
          measureSuggestContentText(
            items: const <CompletionItem>[
              CompletionItem(label: 'abc', detail: 'xxxxx'),
              CompletionItem(label: 'abcdef', detail: 'y'),
            ],
            style: const TextStyle(fontSize: 10),
            fallbackAdvance: 7.0,
            measure: (String text, TextStyle style) => text.length * 10.0,
          );
      // labels: 3 and 6 -> 60; label+detail: 'abcxxxxx' (8) vs 'abcdefy' (7) -> 80
      expect(measured.label, 60.0);
      expect(measured.detail, 80.0);
    });

    test('label without detail measures the label only', () {
      final ({double label, double detail}) measured =
          measureSuggestContentText(
            items: const <CompletionItem>[CompletionItem(label: 'alpha')],
            style: const TextStyle(fontSize: 10),
            fallbackAdvance: 7.0,
            measure: (String text, TextStyle style) => text.length * 10.0,
          );
      expect(measured.label, 50.0);
      expect(measured.detail, 50.0);
    });

    test('real TextPainter measures glyph advances, not char counts', () {
      const TextStyle style = TextStyle(fontSize: 14);
      final double width = measureSuggestTextWidth(
        text: 'abcdefghij',
        style: style,
        fallbackAdvance: 1.0,
      );
      // FlutterTest font advance is fontSize per glyph -> ~140, far above the
      // 10px fallback.
      expect(width, greaterThan(100.0));
      final double larger = measureSuggestTextWidth(
        text: 'abcdefghij',
        style: const TextStyle(fontSize: 28),
        fallbackAdvance: 1.0,
      );
      expect(larger, greaterThan(width));
    });

    test('without a painter context falls back to advance * length', () {
      const TextStyle style = TextStyle(fontSize: 14);
      expect(
        measureSuggestTextWidth(
          text: 'hello',
          style: style,
          fallbackAdvance: 7.5,
          measure: (String text, TextStyle style) =>
              throw StateError('no painter'),
        ),
        37.5,
      );
      // A non-finite measurement is also treated as unavailable
      // (`suggestWidget.ts:975-977` canvas fallback).
      expect(
        measureSuggestTextWidth(
          text: 'hello',
          style: style,
          fallbackAdvance: 7.5,
          measure: (String text, TextStyle style) => double.nan,
        ),
        37.5,
      );
      // The real painter is used when no seam is given.
      expect(
        measureSuggestTextWidth(
          text: 'hello',
          style: style,
          fallbackAdvance: 0.0,
        ),
        greaterThan(0.0),
      );
    });

    test('a failed measure falls back for the whole content', () {
      final ({double label, double detail}) measured =
          measureSuggestContentText(
            items: const <CompletionItem>[
              CompletionItem(label: 'alpha', detail: 'beta'),
            ],
            style: const TextStyle(fontSize: 14),
            fallbackAdvance: 6.0,
            measure: (String text, TextStyle style) =>
                throw StateError('no painter'),
          );
      expect(measured.label, 30.0);
      expect(measured.detail, 54.0);
    });
  });

  group('editor.suggest.fitWidthToDetails option', () {
    test('typed field defaults to upstream false and round-trips', () {
      expect(const MonacoSuggestOptions().fitWidthToDetails, isFalse);
      expect(MonacoEditorOptions.defaults.suggest.fitWidthToDetails, isFalse);
      const MonacoSuggestOptions base = MonacoSuggestOptions();
      final MonacoSuggestOptions changed = base.copyWith(
        fitWidthToDetails: true,
      );
      expect(changed.fitWidthToDetails, isTrue);
      expect(changed == base, isFalse);
      expect(changed.copyWith(fitWidthToDetails: false) == base, isTrue);
      expect(changed.hashCode, isNot(base.hashCode));

      final MonacoEditorOptions options = MonacoEditorOptions(suggest: changed);
      expect(options.optionValue('suggest.fitWidthToDetails'), isTrue);
      expect(
        MonacoEditorOptions.defaults.optionValue('suggest.fitWidthToDetails'),
        isFalse,
      );
      final Map<String, Object?> map =
          options.optionValue('suggest')! as Map<String, Object?>;
      expect(map['fitWidthToDetails'], isTrue);
    });

    test('the default suggest snapshot stays at the 180-key reference', () {
      final Map<String, Object?> defaults =
          MonacoEditorOptions.defaults.optionValue('suggest')!
              as Map<String, Object?>;
      // VS Code 1.148-only nested key: absent from the captured Monaco 0.57
      // default, so it must not appear in the default map (the 180-key parity
      // check compares the map byte-for-byte).
      expect(defaults.containsKey('fitWidthToDetails'), isFalse);
      expect(defaults, hasLength(40));
      expect(monacoOptionSpecs, hasLength(180));
      expect(
        monacoOptionSpecs.where(
          (MonacoOptionSpec spec) => spec.key == 'suggest.fitWidthToDetails',
        ),
        isEmpty,
      );
    });

    test('standalone registry spec carries the upstream default', () {
      final MonacoOptionSpec? spec =
          monacoStandaloneOptionSpecByKey['suggest.fitWidthToDetails'];
      expect(spec, isNotNull);
      expect(spec!.key, 'suggest.fitWidthToDetails');
      expect(spec.type, 'boolean');
      expect(spec.defaultValue, isFalse);
      expect(spec.status, MonacoOptionStatus.implemented);
      expect(spec.note, isNotEmpty);
    });
  });

  group('suggest widget width', () {
    testWidgets('default width is the measured label width (min 220)', (
      WidgetTester tester,
    ) async {
      // label 'alpha' + chrome (2 * 20 + 2 * 14 + 20 = 88) is below minSize
      // 220 for any 14px font; totalWidth = mainWidth + 2 = 222. The old
      // char-count estimate clamped to 240 -> 242, so this also pins that the
      // fixed `* 7.0 + 46` formula is gone.
      await _mount(
        tester,
        items: const <CompletionItem>[
          CompletionItem(label: 'alpha', detail: 'a detail'),
        ],
        options: _options(),
      );
      expect(_panelWidth(tester), 222.0);
    });

    testWidgets(
      'fitWidthToDetails expands to long details and toggles back while open',
      (WidgetTester tester) async {
        final MonacoEditorController controller = await _mount(
          tester,
          items: const <CompletionItem>[
            CompletionItem(label: 'alpha', detail: _longDetail),
          ],
          options: _options(),
        );
        // fitWidthToDetails false: the long detail does not widen the panel.
        expect(_panelWidth(tester), 222.0);

        controller.options = controller.options.copyWith(
          suggest: controller.options.suggest.copyWith(fitWidthToDetails: true),
        );
        await tester.pump();
        // Measured label (5 chars) + detail (25 chars) + chrome 88; the detail
        // is longer than the label, so the panel widens. The width stays below
        // the viewport cap, which keeps the expectation independent of the
        // host font metrics (the cap itself is pinned by the formula unit test).
        final double expectedFit = _expectedPanelWidth(
          items: _longDetailItems,
          fitWidthToDetails: true,
        );
        expect(_panelWidth(tester), expectedFit);
        expect(expectedFit, greaterThan(222.0));

        controller.options = controller.options.copyWith(
          suggest: controller.options.suggest.copyWith(
            fitWidthToDetails: false,
          ),
        );
        await tester.pump();
        expect(_panelWidth(tester), 222.0);
      },
    );

    testWidgets(
      'a detail longer than the label widens the panel when enabled',
      (WidgetTester tester) async {
        const List<CompletionItem> items = <CompletionItem>[
          CompletionItem(label: 'alpha', detail: '01234567890123456789'),
        ];
        await _mount(
          tester,
          items: items,
          options: _options(fitWidthToDetails: true),
        );
        // 5-char label + 20-char detail; the long detail makes the panel wider
        // than the label-only 222px baseline.
        final double expected = _expectedPanelWidth(
          items: items,
          fitWidthToDetails: true,
        );
        expect(_panelWidth(tester), expected);
        expect(_panelWidth(tester), greaterThan(222.0));
      },
    );

    testWidgets(
      'suggestFontSize and the editor fontSize update the measured width',
      (WidgetTester tester) async {
        final MonacoEditorController controller = await _mount(
          tester,
          items: _sizeItems,
          options: _options(fitWidthToDetails: true),
        );
        final double at14 = _expectedPanelWidth(
          items: _sizeItems,
          fontSize: 14,
          fitWidthToDetails: true,
        );
        expect(_panelWidth(tester), at14);

        // suggestFontSize 24: the width is re-measured while the list is open.
        controller.options = controller.options.copyWith(
          extraOptions: <String, Object?>{
            ...controller.options.extraOptions,
            'suggestFontSize': 24,
          },
        );
        await tester.pump();
        final double at24 = _expectedPanelWidth(
          items: _sizeItems,
          fontSize: 24,
          fitWidthToDetails: true,
        );
        expect(_panelWidth(tester), at24);
        expect(at24, greaterThan(at14));

        // suggestFontSize 0 falls back to fontInfo.fontSize (28).
        controller.options = controller.options.copyWith(
          fontSize: 28,
          extraOptions: <String, Object?>{...controller.options.extraOptions}
            ..remove('suggestFontSize'),
        );
        await tester.pump();
        final double at28 = _expectedPanelWidth(
          items: _sizeItems,
          fontSize: 28,
          fitWidthToDetails: true,
        );
        expect(_panelWidth(tester), at28);
        expect(at28, greaterThan(at24));
        expect(_panelWidth(tester), greaterThan(at14));
      },
    );

    testWidgets(
      'the suggestion rows render with the same font style they measure with',
      (WidgetTester tester) async {
        await _mount(
          tester,
          items: const <CompletionItem>[
            CompletionItem(label: 'alpha', detail: 'a detail'),
          ],
          options: _options(fitWidthToDetails: true),
        );
        final Text label = tester.widget<Text>(find.text('alpha'));
        final Text detail = tester.widget<Text>(find.text('a detail'));
        // `suggestWidgetRenderer.configureFont` (`:116-139`): the row font is
        // `editor.suggestFontSize || fontInfo.fontSize` (14 here), and the inline
        // details label is 85% (`suggest.css:208`).
        expect(label.style?.fontSize, 14);
        expect(detail.style?.fontSize, closeTo(14 * 0.85, 0.001));
        // Same font family/letter spacing fields as the measurement style; this
        // pins that the row `Text`s go through the row style helper instead of
        // the Material default font. The family is the resolved editor font
        // stack (`resolveMonacoFontFamily`), which is platform dependent.
        final ({String family, List<String> fallback}) resolved =
            resolveMonacoFontFamily(MonacoEditorOptions.defaults.fontFamily);
        expect(label.style?.fontFamily, resolved.family);
        expect(detail.style?.fontFamily, resolved.family);
        expect(label.style?.fontFamilyFallback, resolved.fallback);
        expect(detail.style?.fontFamilyFallback, resolved.fallback);
        expect(label.style?.letterSpacing, 0);
        expect(detail.style?.letterSpacing, 0);
      },
    );

    testWidgets('letterSpacing (font metrics) changes the measured width', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = await _mount(
        tester,
        items: _sizeItems,
        options: _options(fitWidthToDetails: true),
      );
      final double before = _expectedPanelWidth(
        items: _sizeItems,
        fitWidthToDetails: true,
      );
      expect(_panelWidth(tester), before);

      controller.options = controller.options.copyWith(letterSpacing: 2);
      await tester.pump();
      final double after = _expectedPanelWidth(
        items: _sizeItems,
        fitWidthToDetails: true,
        letterSpacing: 2,
      );
      expect(_panelWidth(tester), after);
      expect(after, greaterThan(before));
    });
  });
}

// 25 characters: longer than the 5-character label, but the resulting width
// stays under the suggest widget's viewport cap on the 760px host.
const String _longDetail = '0123456789012345678901234';

final List<CompletionItem> _longDetailItems = <CompletionItem>[
  const CompletionItem(label: 'alpha', detail: _longDetail),
];

final List<CompletionItem> _sizeItems = <CompletionItem>[
  const CompletionItem(label: 'abcdefgh', detail: '0123'),
];
