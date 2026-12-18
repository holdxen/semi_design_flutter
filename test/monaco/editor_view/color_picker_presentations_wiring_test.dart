// Provider color-presentation wiring and picker trigger paths, MON-F-09.
//
// Expectations are taken from upstream `src/vs/editor/contrib/colorPicker/`:
//  * `colorPickerParticipantUtils.ts` — `createColorHover` asks the provider
//    that reported the color (`getColorPresentations(model, colorInfo,
//    provider, ...)`); `updateColorPresentations` re-requests presentations
//    for the current color and the *tracked* range (`range` is the value
//    `updateEditorModel` returned); `updateEditorModel` applies
//    `model.presentation.textEdit ?? { range, text: model.presentation.label }`
//    plus `additionalTextEdits` over the presentation's own edit range;
//  * `colorPickerModel.ts` — `presentation` is
//    `colorPresentations[presentationIndex]`;
//  * `colorPickerHeader.ts` — the header renders `model.presentation.label`;
//  * `standaloneColorPickerParticipant.ts` — `createColorHover` re-runs
//    `getColors(colorProviderRegistry, model, CancellationToken.None)`
//    (no enablement argument, i.e. upstream's `'auto'` default) instead of
//    reusing the detector's decorations.
//
// The port's own additions are stated where an assertion depends on them:
// the picker's hex/rgb/hsl presentation rows.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/codicon/codicon_widget.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/color_picker_session.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/color.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const ValueKey<String> _pickerKey = ValueKey<String>('monaco-color-picker');
const ValueKey<String> _inputKey = ValueKey<String>('monaco-color-input');
const ValueKey<String> _labelKey = ValueKey<String>(
  'monaco-color-picker-label',
);
const ValueKey<String> _codiconKey = ValueKey<String>(
  'monaco-color-picker-codicon',
);

ValueKey<String> _swatchKey(int index) =>
    ValueKey<String>('monaco-color-swatch-$index');

ValueKey<String> _formatKey(ColorPickerFormat format) =>
    ValueKey<String>('monaco-color-format-${format.name}');

typedef _PresentationsBuilder =
    List<MonacoColorPresentation>? Function(MonacoColorInformation colorInfo);

/// Provider that reports fixed colors and records every
/// `provideColorPresentations` request, so tests can assert both the
/// presentations applied to the model and the `colorInfo` (range/color)
/// upstream `updateColorPresentations` passes.
class _RecordingProvider
    implements DocumentColorProvider, ColorPresentationProvider {
  _RecordingProvider({required this.colors, this.presentations});

  final List<MonacoColorInformation> colors;
  final _PresentationsBuilder? presentations;

  /// Ranges of every `provideColorPresentations` call, in request order.
  final List<Range> requestedRanges = <Range>[];

  /// Colors of every `provideColorPresentations` call, in request order.
  final List<MonacoColor> requestedColors = <MonacoColor>[];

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
    requestedRanges.add(colorInfo.range);
    requestedColors.add(colorInfo.color);
    return presentations?.call(colorInfo);
  }
}

/// Provider that only reports colors (no presentation half); the picker must
/// fall back to `DefaultDocumentColorProvider` like upstream's
/// `colorProvider ?? defaultColorProvider`.
class _ColorsOnlyProvider implements DocumentColorProvider {
  _ColorsOnlyProvider(this.colors);

  final List<MonacoColorInformation> colors;

  @override
  Future<List<MonacoColorInformation>?> provideDocumentColors(
    Document model,
    CancellationToken token,
  ) async => colors;
}

MonacoEditorController _controller(String text, {MonacoEditorOptions? options}) {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: 'css',
    options: options ?? MonacoEditorOptions(),
  );
  addTearDown(controller.dispose);
  return controller;
}

DocumentColorService _serviceWith(DocumentColorProvider provider) =>
    DocumentColorService()
      ..registry.register(
        selector: const LanguageSelector.language('css'),
        provider: provider,
      );

ColorPickerSession _sessionFor(
  MonacoEditorController controller,
  Range range, {
  required MonacoColor color,
  DocumentColorProvider? provider,
  DocumentColorService? service,
  bool live = true,
}) => ColorPickerSession(
  controller: controller,
  range: range,
  originalColor: color,
  originalText: controller.model.getValueInRange(range),
  provider: provider,
  documentColorService: service,
  live: live,
);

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

Future<MonacoEditorController> _pumpEditor(
  WidgetTester tester, {
  required String text,
  required DocumentColorService service,
  MonacoEditorOptions? options,
}) async {
  final MonacoEditorController controller = _controller(text, options: options);
  final FocusNode focus = FocusNode();
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        documentColorService: service,
        focusNode: focus,
      ),
    ),
  );
  await _pumpColors(tester);
  focus.requestFocus();
  await tester.pump();
  return controller;
}

Future<void> _openSwatch(WidgetTester tester, int index) async {
  await tester.tap(find.byKey(_swatchKey(index)));
  await tester.pump();
  await tester.pump();
  await tester.pump();
}

void main() {
  // Upstream: `getColorPresentations(model, colorInfo, provider, token)` is
  // the provider's own list, and `updateEditorModel` applies the selected
  // presentation (`model.presentation.textEdit` / its label).
  group('provider presentations drive the edit', () {
    test('flush applies the textEdit the provider returned', () async {
      final MonacoEditorController controller = _controller(
        'color: #ff0000;',
      );
      final Range colorRange = Range(1, 8, 1, 15);
      final _RecordingProvider provider = _RecordingProvider(
        colors: <MonacoColorInformation>[
          MonacoColorInformation(
            range: colorRange,
            color: const MonacoColor(0xFFFF0000),
          ),
        ],
        presentations: (MonacoColorInformation colorInfo) =>
            <MonacoColorPresentation>[
              MonacoColorPresentation(
                label: 'var(--brand)',
                textEdit: MonacoTextEdit(
                  range: colorInfo.range,
                  newText: 'var(--brand)',
                ),
              ),
            ],
      );
      final DocumentColorService service = _serviceWith(provider);
      final ColorPickerSession session = _sessionFor(
        controller,
        colorRange,
        color: const MonacoColor(0xFFFF0000),
        provider: provider,
        service: service,
      );
      await session.open();
      expect(controller.model.getValue(), 'color: #ff0000;');
      expect(session.presentation!.label, 'var(--brand)');
      expect(await session.flushColor(), isTrue);
      expect(controller.model.getValue(), 'color: var(--brand);');
      expect(session.range, Range(1, 8, 1, 20));
    });

    test('a presentation without a textEdit replaces its label', () async {
      final MonacoEditorController controller = _controller(
        'color: #ff0000;',
      );
      final Range colorRange = Range(1, 8, 1, 15);
      final _RecordingProvider provider = _RecordingProvider(
        colors: <MonacoColorInformation>[
          MonacoColorInformation(
            range: colorRange,
            color: const MonacoColor(0xFFFF0000),
          ),
        ],
        // Upstream `updateEditorModel`:
        // `model.presentation.textEdit ?? { range, text: label }`.
        presentations: (_) => const <MonacoColorPresentation>[
          MonacoColorPresentation(label: 'var(--brand)'),
        ],
      );
      final ColorPickerSession session = _sessionFor(
        controller,
        colorRange,
        color: const MonacoColor(0xFFFF0000),
        provider: provider,
        service: _serviceWith(provider),
      );
      await session.open();
      expect(await session.flushColor(), isTrue);
      expect(controller.model.getValue(), 'color: var(--brand);');
      expect(session.range, Range(1, 8, 1, 20));
    });

    test("the presentation's textEdit range is used as-is", () async {
      final MonacoEditorController controller = _controller(
        'color: #ff0000;',
      );
      final Range colorRange = Range(1, 8, 1, 15);
      final _RecordingProvider provider = _RecordingProvider(
        colors: <MonacoColorInformation>[
          MonacoColorInformation(
            range: colorRange,
            color: const MonacoColor(0xFFFF0000),
          ),
        ],
        // Upstream lifts the presentation's own `edit.range` into the tracked
        // range (`const replaceRange = Range.lift(edit.range)`); the reported
        // color range is not re-imposed.
        presentations: (_) => <MonacoColorPresentation>[
          MonacoColorPresentation(
            label: '#0f0',
            textEdit: MonacoTextEdit(
              range: Range(1, 1, 1, 7),
              newText: '#0f0',
            ),
          ),
        ],
      );
      final ColorPickerSession session = _sessionFor(
        controller,
        colorRange,
        color: const MonacoColor(0xFFFF0000),
        provider: provider,
        service: _serviceWith(provider),
      );
      await session.open();
      expect(await session.flushColor(), isTrue);
      // `Range(1, 1, 1, 7)` covers the six characters `color:` and the
      // presentation replaces them (the trailing space stays).
      expect(controller.model.getValue(), '#0f0 #ff0000;');
      expect(session.range, Range(1, 1, 1, 5));
    });

    test('a colors-only provider falls back to the default presenter', () async {
      final MonacoEditorController controller = _controller('#ff0000');
      final Range colorRange = Range(1, 1, 1, 8);
      final _ColorsOnlyProvider provider = _ColorsOnlyProvider(
        <MonacoColorInformation>[
          MonacoColorInformation(
            range: colorRange,
            color: const MonacoColor(0xFFFF0000),
          ),
        ],
      );
      final ColorPickerSession session = _sessionFor(
        controller,
        colorRange,
        color: const MonacoColor(0xFFFF0000),
        provider: provider,
        service: _serviceWith(provider),
      );
      await session.open();
      // `DefaultDocumentColorProvider.provideColorPresentations`: rgb, hsl,
      // then compact hex; `guessColorPresentation` selects the exact match.
      expect(session.presentations.map((p) => p.label), <String>[
        'rgb(255, 0, 0)',
        'hsl(0, 100%, 50%)',
        '#ff0000',
      ]);
      expect(session.presentation!.label, '#ff0000');
      expect(await session.flushColor(), isTrue);
      expect(controller.model.getValue(), '#ff0000');
    });

    // Upstream `updateEditorModel` pushes only the presentation edit (the
    // color range, plus `additionalTextEdits`) through
    // `editor.executeEdits`; the rest of the line is untouched.
    test('flush replaces only the color range', () async {
      final MonacoEditorController controller = _controller('a #ff0000 b');
      final Range colorRange = Range(1, 3, 1, 10);
      final ColorPickerSession session = _sessionFor(
        controller,
        colorRange,
        color: const MonacoColor(0xFFFF0000),
      );
      await session.open();
      expect(controller.model.getValue(), 'a #ff0000 b');
      await session.setColor(const MonacoColor(0xFF00FF00));
      expect(await session.flushColor(), isTrue);
      expect(controller.model.getValue(), 'a #00ff00 b');
      expect(session.range, colorRange);
    });

    // Upstream `updateColorPresentations(editorModel, model, color, range, ...)`
    // passes the *tracked* range, which `updateEditorModel` returned after the
    // previous live edit; the provider must see the range as it currently is.
    test('presentations are refreshed with the tracked range', () async {
      final MonacoEditorController controller = _controller('#ff0000');
      final Range colorRange = Range(1, 1, 1, 8);
      final _RecordingProvider provider = _RecordingProvider(
        colors: <MonacoColorInformation>[
          MonacoColorInformation(
            range: colorRange,
            color: const MonacoColor(0xFFFF0000),
          ),
        ],
        // Every presentation replaces exactly the range the request carried.
        presentations: (MonacoColorInformation colorInfo) =>
            <MonacoColorPresentation>[
              MonacoColorPresentation(
                label: 'ab',
                textEdit: MonacoTextEdit(
                  range: colorInfo.range,
                  newText: 'ab',
                ),
              ),
            ],
      );
      final ColorPickerSession session = _sessionFor(
        controller,
        colorRange,
        color: const MonacoColor(0xFFFF0000),
        provider: provider,
        service: _serviceWith(provider),
      );
      await session.open();
      expect(await session.flushColor(), isTrue);
      expect(controller.model.getValue(), 'ab');
      expect(session.range, Range(1, 1, 1, 3));
      await session.setColor(const MonacoColor(0xFF00FF00));
      expect(await session.flushColor(), isTrue);
      expect(controller.model.getValue(), 'ab');
      expect(provider.requestedRanges, <Range>[
        Range(1, 1, 1, 8), // createColorHover
        Range(1, 1, 1, 8), // onColorFlushed
        Range(1, 1, 1, 3), // onDidChangeColor, after the first live edit
        Range(1, 1, 1, 3), // second flush
      ]);
      expect(provider.requestedColors, <MonacoColor>[
        const MonacoColor(0xFFFF0000),
        const MonacoColor(0xFFFF0000),
        const MonacoColor(0xFF00FF00),
        const MonacoColor(0xFF00FF00),
      ]);
    });
  });

  // `colorPickerHeader.ts` renders `model.presentation.label` (the picked-color
  // presentation) next to the codicon; the port's picker header is the same
  // surface (`ColorPickerModel.headerLabel`).
  group('picker header', () {
    testWidgets("shows the provider's selected presentation label", (
      WidgetTester tester,
    ) async {
      final Range colorRange = Range(1, 1, 1, 8);
      final _RecordingProvider provider = _RecordingProvider(
        colors: <MonacoColorInformation>[
          MonacoColorInformation(
            range: colorRange,
            color: const MonacoColor(0xFFFF0000),
          ),
        ],
        presentations: (MonacoColorInformation colorInfo) =>
            <MonacoColorPresentation>[
              MonacoColorPresentation(
                label: 'var(--brand)',
                textEdit: MonacoTextEdit(
                  range: colorInfo.range,
                  newText: 'var(--brand)',
                ),
              ),
            ],
      );
      await _pumpEditor(
        tester,
        text: '#ff0000',
        service: _serviceWith(provider),
      );
      await _openSwatch(tester, 0);
      expect(find.byKey(_pickerKey), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(_labelKey)).data, 'var(--brand)');
      // The port's own hex/rgb/hsl rows stay available (upstream's picker has
      // no rows; the provider's label is what the header shows).
      expect(
        find.descendant(
          of: find.byKey(_formatKey(ColorPickerFormat.hex)),
          matching: find.text('#ff0000'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('falls back to the local format label without a provider', (
      WidgetTester tester,
    ) async {
      final Range colorRange = Range(1, 1, 1, 8);
      final DocumentColorService service = DocumentColorService()
        ..registry.register(
          selector: const LanguageSelector.language('css'),
          provider: _ColorsOnlyProvider(<MonacoColorInformation>[
            MonacoColorInformation(
              range: colorRange,
              color: const MonacoColor(0xFFFF0000),
            ),
          ]),
        );
      await _pumpEditor(tester, text: '#ff0000', service: service);
      await _openSwatch(tester, 0);
      // The default presenter's guess for `#ff0000` is the compact hex label.
      expect(tester.widget<Text>(find.byKey(_labelKey)).data, '#ff0000');
    });
  });

  // `colorPickerHeader.ts`: `span.codicon.codicon-color-mode` inside the
  // picked-color node (`codiconsLibrary.ts`: `colorMode: register('color-mode',
  // 0xeac6)`), black on light picked colors (`.picked-color.light`). The
  // color decorator itself carries no codicon (`colorDetector.ts` decorations
  // are CSS-styled swatches) and `hoverColorPickerParticipant.ts` only reports
  // accessible text.
  group('picked-color codicon', () {
    testWidgets('the header draws the upstream color-mode codicon', (
      WidgetTester tester,
    ) async {
      final DocumentColorService service = _serviceWith(
        _ColorsOnlyProvider(<MonacoColorInformation>[
          MonacoColorInformation(
            range: Range(1, 1, 1, 8),
            color: const MonacoColor(0xFFFF0000),
          ),
        ]),
      );
      await _pumpEditor(tester, text: '#ff0000', service: service);
      // The decorator swatch has no icon of its own.
      expect(
        find.descendant(
          of: find.byKey(_swatchKey(0)),
          matching: find.byType(CodiconIcon),
        ),
        findsNothing,
      );
      await _openSwatch(tester, 0);
      final CodiconIcon icon = tester.widget<CodiconIcon>(
        find.byKey(_codiconKey),
      );
      expect(icon.icon!.codePoint, 0xeac6, reason: 'Codicon.colorMode');
      // #ff0000 is not a light color (YIQ < 128), so the codicon is white.
      expect(icon.color, const Color(0xFFFFFFFF));
    });

    testWidgets('a light picked color renders the codicon in black', (
      WidgetTester tester,
    ) async {
      final DocumentColorService service = _serviceWith(
        _ColorsOnlyProvider(<MonacoColorInformation>[
          MonacoColorInformation(
            range: Range(1, 1, 1, 8),
            color: const MonacoColor(0xFFFFFFFF),
          ),
        ]),
      );
      await _pumpEditor(tester, text: '#ffffff', service: service);
      await _openSwatch(tester, 0);
      final CodiconIcon icon = tester.widget<CodiconIcon>(
        find.byKey(_codiconKey),
      );
      expect(icon.color, const Color(0xFF000000));
    });
  });

  // `StandaloneColorPickerParticipant.createColorHover` re-runs
  // `getColors(registry, model, token)` without a
  // `defaultColorDecoratorsEnablement` argument (upstream default `'auto'`),
  // so the standalone picker does not depend on the decorations being on.
  group('standalone picker color lookup', () {
    testWidgets('finds the color with editor.colorDecorators off', (
      WidgetTester tester,
    ) async {
      final DocumentColorService service = _serviceWith(
        _ColorsOnlyProvider(<MonacoColorInformation>[
          MonacoColorInformation(
            range: Range(1, 1, 1, 8),
            color: const MonacoColor(0xFFFF0000),
          ),
        ]),
      );
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        text: '#ff0000',
        service: service,
        options: MonacoEditorOptions(colorDecorators: false),
      );
      expect(
        find.byKey(_swatchKey(0)),
        findsNothing,
        reason: 'editor.colorDecorators off removes the swatch',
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
      await tester.pump();
      expect(find.byKey(_pickerKey), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byKey(_inputKey)).controller!.text,
        '#ff0000',
        reason: 'the provider-reported color, not the black default',
      );
    });

    testWidgets('editor.defaultColorDecorators never keeps the auto lookup', (
      WidgetTester tester,
    ) async {
      final DocumentColorService service = DocumentColorService()
        ..registerDefaultDocumentColorProvider();
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        text: '#ff0000',
        service: service,
        options: MonacoEditorOptions(
          defaultColorDecorators: MonacoDefaultColorDecorators.never,
        ),
      );
      expect(
        find.byKey(_swatchKey(0)),
        findsNothing,
        reason: 'never suppresses the default provider decorations',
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
      await tester.pump();
      expect(find.byKey(_pickerKey), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byKey(_inputKey)).controller!.text,
        '#ff0000',
        reason: 'the standalone lookup uses auto, like upstream getColors',
      );
    });
  });
}
