// Color picker UI wiring: `editor.defaultColorDecorators`, the built-in default
// provider registration and the `ColorPickerSession` integration inside
// `SemiCodeEditor`.
//
// Derived from `src/vs/editor/contrib/colorPicker/browser/` (commit
// bfbf12b35b9):
//  * `color.ts` `getColors` / `_findColorData` + `colorDetector.ts`: the
//    detector passes `editor.defaultColorDecorators` to `getColors` and
//    re-computes when that option (or `colorDecorators` /
//    `colorDecoratorsLimit`) changes;
//  * `defaultDocumentColorProvider.ts` `DefaultDocumentColorProviderFeature`:
//    the built-in provider is registered on the wildcard selector `'*'`, so it
//    is always a candidate and only used as the `auto`/`always` fallback;
//  * `colorPickerParticipantUtils.ts` `createColorHover`: the presentations
//    come from the provider that reported the color (`IColorData.provider`);
//  * `hoverColorPickerParticipant.ts` `renderHoverParts`: `onColorFlushed` ->
//    `updateEditorModel` (live edits) while `onDidChangeModelContent` hides the
//    hover unless the picker itself made the change
//    (`editorUpdatedByColorPicker`);
//  * `standaloneColorPickerParticipant.ts` `updateEditorModel`: the standalone
//    picker edits once through `insertColor`, its flushes only record the
//    color.
//
// Expectations are taken from those sources, not from this port's code.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/color.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const ValueKey<String> _pickerKey = ValueKey<String>('monaco-color-picker');
const ValueKey<String> _inputKey = ValueKey<String>('monaco-color-input');
const ValueKey<String> _cancelKey = ValueKey<String>('monaco-color-cancel');
const ValueKey<String> _saturationKey = ValueKey<String>(
  'monaco-color-saturation-box',
);
const ValueKey<String> _hueStripKey = ValueKey<String>('monaco-color-hue-strip');

ValueKey<String> _swatchKey(int index) =>
    ValueKey<String>('monaco-color-swatch-$index');

/// A provider that reports colors but cannot spell them back, so
/// `createColorHover` must fall back to the default presenter
/// (`colorProvider ?? defaultColorProvider`).
class _PlainProvider implements DocumentColorProvider {
  _PlainProvider(this.colors);

  final List<MonacoColorInformation> colors;

  @override
  Future<List<MonacoColorInformation>?> provideDocumentColors(
    Document model,
    CancellationToken token,
  ) async => colors;
}

/// A provider that also spells colors, with a presentation label that the
/// default presenter never produces (`rgba(...)` uppercase marker) so a test
/// can tell which provider answered `getColorPresentations`.
class _SpellingProvider
    implements DocumentColorProvider, ColorPresentationProvider {
  _SpellingProvider(this.colors);

  final List<MonacoColorInformation> colors;

  /// Set by the test to observe the range `provideColorPresentations` saw.
  Range? lastRange;
  int calls = 0;

  @override
  Future<List<MonacoColorInformation>?> provideDocumentColors(
    Document model,
    CancellationToken token,
  ) async => colors;

  @override
  Future<List<MonacoColorPresentation>?> provideColorPresentations(
    Document model,
    MonacoColorInformation colorInfo,
    CancellationToken token,
  ) async {
    calls++;
    lastRange = colorInfo.range;
    final String text = 'spelled(${colorInfo.color.argb.toRadixString(16)})';
    return <MonacoColorPresentation>[
      MonacoColorPresentation(
        label: text,
        textEdit: MonacoTextEdit(range: colorInfo.range, newText: text),
      ),
    ];
  }
}

Widget _host(Widget child) => MaterialApp(
  home: Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: const MediaQueryData(),
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: 540, height: 460, child: child),
      ),
    ),
  ),
);

Future<void> _pumpColors(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 150));
  await tester.pump();
}

Future<void> _openSwatch(WidgetTester tester, int index) async {
  await tester.tap(find.byKey(_swatchKey(index)));
  await tester.pump();
  await tester.pump();
}

String _inputText(WidgetTester tester) =>
    tester.widget<TextField>(find.byKey(_inputKey)).controller!.text;

/// Boots one editor with [service] and (optionally) registers [provider] for
/// `css`.
Future<MonacoEditorController> _pumpEditor(
  WidgetTester tester, {
  required String text,
  required DocumentColorService service,
  DocumentColorProvider? provider,
  MonacoEditorOptions? options,
  bool registerDefaultProvider = false,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: 'css',
    options: options ?? MonacoEditorOptions(),
  );
  addTearDown(controller.dispose);
  if (registerDefaultProvider) {
    final MonacoDisposable registration = service
        .registerDefaultDocumentColorProvider();
    addTearDown(registration);
  }
  if (provider != null) {
    final MonacoDisposable registration = service.registry.register(
      selector: const LanguageSelector.language('css'),
      provider: provider,
    );
    addTearDown(registration);
  }
  await tester.pumpWidget(
    _host(SemiCodeEditor(controller: controller, documentColorService: service)),
  );
  await _pumpColors(tester);
  return controller;
}

void main() {
  group('editor.defaultColorDecorators', () {
    test('the typed option exposes the upstream default and strings', () {
      // `editorOptions.ts`: `defaultColorDecorators` defaults to `'auto'` and
      // accepts `'auto' | 'always' | 'never'`.
      expect(
        MonacoEditorOptions().defaultColorDecorators,
        MonacoDefaultColorDecorators.auto,
      );
      expect(
        MonacoEditorOptions().optionValue('defaultColorDecorators'),
        'auto',
      );
      expect(
        MonacoEditorOptions(
          defaultColorDecorators: MonacoDefaultColorDecorators.never,
        ).optionValue('defaultColorDecorators'),
        'never',
      );
      // copyWith keeps the field and the equality/hash pair follows it.
      final MonacoEditorOptions base = MonacoEditorOptions();
      final MonacoEditorOptions always = base.copyWith(
        defaultColorDecorators: MonacoDefaultColorDecorators.always,
      );
      expect(always.defaultColorDecorators, MonacoDefaultColorDecorators.always);
      expect(always, isNot(base));
      expect(always.hashCode, isNot(base.hashCode));
      expect(
        base.copyWith().defaultColorDecorators,
        MonacoDefaultColorDecorators.auto,
        reason: 'copyWith without the argument keeps the current value',
      );
    });

    testWidgets('auto: the default provider decorates when nothing else does', (
      WidgetTester tester,
    ) async {
      // `_findColorData`: no language provider reports colors, so the captured
      // default provider is asked and its colors become decorations.
      final DocumentColorService service = DocumentColorService();
      await _pumpEditor(
        tester,
        text: '#ff0000',
        service: service,
        registerDefaultProvider: true,
      );
      expect(find.byKey(_swatchKey(0)), findsOneWidget);
      await _openSwatch(tester, 0);
      expect(find.byKey(_pickerKey), findsOneWidget);
      expect(_inputText(tester), '#ff0000');
    });

    testWidgets('never: the default provider is not used for decorations', (
      WidgetTester tester,
    ) async {
      // `_findColorData` only asks the captured default provider when the
      // enablement is not `'never'`.
      final DocumentColorService service = DocumentColorService();
      await _pumpEditor(
        tester,
        text: '#ff0000',
        service: service,
        registerDefaultProvider: true,
        options: MonacoEditorOptions(
          defaultColorDecorators: MonacoDefaultColorDecorators.never,
        ),
      );
      expect(find.byKey(_swatchKey(0)), findsNothing);
    });

    testWidgets('always: default and language colors are merged', (
      WidgetTester tester,
    ) async {
      // `_findColorData` with `'always'`: the default provider is asked like
      // any other provider, so both reported colors are decorated. Upstream
      // loops the ordered providers from last to first, so the lowest-priority
      // (wildcard) provider's colors come first.
      final DocumentColorService service = DocumentColorService();
      await _pumpEditor(
        tester,
        text: '#ff0000\n#00ff00',
        service: service,
        registerDefaultProvider: true,
        provider: _PlainProvider(<MonacoColorInformation>[
          MonacoColorInformation(
            range: Range(2, 1, 2, 8),
            color: const MonacoColor(0xFF00FF00),
          ),
        ]),
        options: MonacoEditorOptions(
          defaultColorDecorators: MonacoDefaultColorDecorators.always,
        ),
      );
      // Upstream asks the ordered providers from last to first, so the wildcard
      // default provider (lowest priority) reports first and contributes the
      // document's two literals; the css provider's single color follows.
      expect(find.byKey(_swatchKey(0)), findsOneWidget);
      expect(find.byKey(_swatchKey(1)), findsOneWidget);
      expect(find.byKey(_swatchKey(2)), findsOneWidget);
      expect(find.byKey(_swatchKey(3)), findsNothing);
      await _openSwatch(tester, 0);
      expect(_inputText(tester), '#ff0000');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump();
      await _openSwatch(tester, 2);
      expect(
        _inputText(tester),
        '#00ff00',
        reason: 'the css provider color is merged after the default ones',
      );
    });

    testWidgets(
      'auto: a language provider with colors hides the default decorations',
      (WidgetTester tester) async {
        // `_findColorData`: `validDocumentColorProviderFound` short-circuits the
        // default provider, so only the language provider's color is decorated.
        final DocumentColorService service = DocumentColorService();
        await _pumpEditor(
          tester,
          text: '#ff0000\n#00ff00',
          service: service,
          registerDefaultProvider: true,
          provider: _PlainProvider(<MonacoColorInformation>[
            MonacoColorInformation(
              range: Range(2, 1, 2, 8),
              color: const MonacoColor(0xFF00FF00),
            ),
          ]),
        );
        expect(find.byKey(_swatchKey(0)), findsOneWidget);
        expect(find.byKey(_swatchKey(1)), findsNothing);
      },
    );

    testWidgets('changing the option re-runs the detector', (
      WidgetTester tester,
    ) async {
      // `ColorDetector.onDidChangeConfiguration`: `hasChanged(defaultColorDecorators)`
      // re-runs `updateColors` (or removes every decoration when the feature is
      // disabled).
      final DocumentColorService service = DocumentColorService();
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        text: '#ff0000',
        service: service,
        registerDefaultProvider: true,
      );
      expect(find.byKey(_swatchKey(0)), findsOneWidget);

      controller.options = controller.options.copyWith(
        defaultColorDecorators: MonacoDefaultColorDecorators.never,
      );
      await _pumpColors(tester);
      expect(
        find.byKey(_swatchKey(0)),
        findsNothing,
        reason: 'never removes the default provider decorations',
      );

      controller.options = controller.options.copyWith(
        defaultColorDecorators: MonacoDefaultColorDecorators.auto,
      );
      await _pumpColors(tester);
      expect(find.byKey(_swatchKey(0)), findsOneWidget);
    });
  });

  group('ColorPickerSession wiring', () {
    testWidgets('presentations come from the provider that reported the color', (
      WidgetTester tester,
    ) async {
      // `createColorHover(model, colorInfo, provider)`: the reporting provider
      // answers `provideColorPresentations`.
      final DocumentColorService service = DocumentColorService();
      final _SpellingProvider provider = _SpellingProvider(
        <MonacoColorInformation>[
          MonacoColorInformation(
            range: Range(1, 1, 1, 8),
            color: const MonacoColor(0xFFFF0000),
          ),
        ],
      );
      await _pumpEditor(
        tester,
        text: '#ff0000',
        service: service,
        provider: provider,
      );
      await _openSwatch(tester, 0);
      expect(provider.calls, greaterThan(0));
      expect(provider.lastRange, Range(1, 1, 1, 8));
    });

    testWidgets(
      'a provider without presentations falls back to the default presenter',
      (WidgetTester tester) async {
        // `StandaloneColorPickerParticipant.createColorHover`:
        // `colorProvider ?? defaultColorProvider`; the hover participant does
        // the same through `createColorHover`.
        final DocumentColorService service = DocumentColorService();
        await _pumpEditor(
          tester,
          text: '#ff0000',
          service: service,
          provider: _PlainProvider(<MonacoColorInformation>[
            MonacoColorInformation(
              range: Range(1, 1, 1, 8),
              color: const MonacoColor(0xFFFF0000),
            ),
          ]),
        );
        await _openSwatch(tester, 0);
        // The picker shows the picked color and lets the user apply it; the
        // default presenter is what supplies the labels.
        expect(find.byKey(_pickerKey), findsOneWidget);
        expect(_inputText(tester), '#ff0000');
      },
    );

    testWidgets('a live flush writes the document and keeps the picker open', (
      WidgetTester tester,
    ) async {
      // `hoverColorPickerParticipant.ts`: `onColorFlushed` ->
      // `updateEditorModel`; the resulting model change is flagged by
      // `editorUpdatedByColorPicker`, so the hover is not hidden.
      final DocumentColorService service = DocumentColorService();
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        text: '#ff0000',
        service: service,
        provider: _PlainProvider(<MonacoColorInformation>[
          MonacoColorInformation(
            range: Range(1, 1, 1, 8),
            color: const MonacoColor(0xFFFF0000),
          ),
        ]),
      );
      await _openSwatch(tester, 0);

      // Drag the hue strip to cyan and release: pointer up flushes.
      final Rect strip = tester.getRect(find.byKey(_hueStripKey));
      await tester.tapAt(
        strip.topLeft + Offset(strip.width / 2, strip.height / 2),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();

      expect(
        find.byKey(_pickerKey),
        findsOneWidget,
        reason: 'the picker own edit must not close it',
      );
      // `guessColorPresentation` picked the hex presentation for the original
      // `#ff0000` text, and `updateColorPresentations` keeps that index, so the
      // flush writes the hex label of the new (cyan) color.
      expect(controller.value, '#00ffff');
      expect(
        _inputText(tester),
        '#00ffff',
        reason: 'the picker stays open and keeps showing the picked color',
      );
    });

    testWidgets('Escape after a live edit restores the original text', (
      WidgetTester tester,
    ) async {
      // The overlay contract in `color_picker.dart` (Cancel/Escape close
      // without editing) plus `ColorPickerSession.cancel`: the live edit is
      // written back as the original text.
      final DocumentColorService service = DocumentColorService();
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        text: '#ff0000',
        service: service,
        provider: _PlainProvider(<MonacoColorInformation>[
          MonacoColorInformation(
            range: Range(1, 1, 1, 8),
            color: const MonacoColor(0xFFFF0000),
          ),
        ]),
      );
      await _openSwatch(tester, 0);
      final Rect box = tester.getRect(find.byKey(_saturationKey));
      await tester.tapAt(
        box.topLeft + Offset(box.width * 0.5, box.height * 0.5),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      expect(controller.value, isNot('#ff0000'));

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      expect(find.byKey(_pickerKey), findsNothing);
      expect(controller.value, '#ff0000');
    });

    testWidgets('Cancel after a live edit restores the original text', (
      WidgetTester tester,
    ) async {
      final DocumentColorService service = DocumentColorService();
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        text: '#ff0000',
        service: service,
        provider: _PlainProvider(<MonacoColorInformation>[
          MonacoColorInformation(
            range: Range(1, 1, 1, 8),
            color: const MonacoColor(0xFFFF0000),
          ),
        ]),
      );
      await _openSwatch(tester, 0);
      final Rect strip = tester.getRect(find.byKey(_hueStripKey));
      await tester.tapAt(strip.topLeft + Offset(strip.width / 2, 10));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      expect(controller.value, isNot('#ff0000'));

      await tester.tap(find.byKey(_cancelKey));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      expect(find.byKey(_pickerKey), findsNothing);
      expect(controller.value, '#ff0000');
    });

    testWidgets('the standalone picker only edits on insert', (
      WidgetTester tester,
    ) async {
      // `StandaloneColorPickerRenderedParts`: `onColorFlushed` only records the
      // color; `StandaloneColorPickerParticipant.updateEditorModel` performs
      // the single edit through `editor.action.insertColorWithStandaloneColorPicker`.
      final DocumentColorService service = DocumentColorService();
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        text: '#ff0000',
        service: service,
        provider: _PlainProvider(<MonacoColorInformation>[
          MonacoColorInformation(
            range: Range(1, 1, 1, 8),
            color: const MonacoColor(0xFFFF0000),
          ),
        ]),
      );
      controller.setSelections(<Selection>[Selection(1, 4, 1, 4)]);
      await tester.pump();
      expect(
        controller.executeCommand(
          MonacoViewCommands.showOrFocusStandaloneColorPicker,
        ),
        isTrue,
      );
      await tester.pump();
      await tester.pump();
      expect(find.byKey(_pickerKey), findsOneWidget);

      // A flush (hue strip release) must NOT edit the document.
      final Rect strip = tester.getRect(find.byKey(_hueStripKey));
      await tester.tapAt(
        strip.topLeft + Offset(strip.width / 2, strip.height / 2),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      expect(
        controller.value,
        '#ff0000',
        reason: 'the standalone picker edits only through insertColor',
      );
      expect(find.byKey(_pickerKey), findsOneWidget);

      // Insert applies the current color once and closes.
      expect(
        controller.executeCommand(
          MonacoViewCommands.insertColorWithStandaloneColorPicker,
        ),
        isTrue,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      expect(find.byKey(_pickerKey), findsNothing);
      expect(controller.value, isNot('#ff0000'));
    });
  });
}
