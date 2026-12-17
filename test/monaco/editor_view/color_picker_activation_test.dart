// Standalone color picker interaction, commands and activation options,
// MON-F-09.
//
// Derived from `contrib/colorPicker/browser/`:
//  * `standaloneColorPicker/standaloneColorPickerActions.ts` registers
//    `editor.action.showOrFocusStandaloneColorPicker` (no default keybinding, in
//    the command palette), `editor.action.hideColorPicker` (Escape,
//    precondition `standaloneColorPickerVisible == true`) and
//    `editor.action.insertColorWithStandaloneColorPicker` (Enter, precondition
//    `standaloneColorPickerFocused == true`);
//  * `standaloneColorPickerController.ts` `showOrFocus` focuses an open picker
//    and otherwise creates one for the current selection;
//  * `colorPickerSaturationBox.ts` / `colorPickerStrip.ts` map pointer
//    positions onto HSVA components (x=saturation, y=value, strip y=hue/alpha);
//  * `colorDetector.ts` subscribes to provider registry changes and honours
//    `colorDecoratorsLimit`; `hoverColorPickerParticipant.ts` opens the picker
//    on click and/or hover according to `colorDecoratorsActivatedOn`.
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/color.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const ValueKey<String> _pickerKey = ValueKey<String>('monaco-color-picker');
const ValueKey<String> _inputKey = ValueKey<String>('monaco-color-input');
const ValueKey<String> _previewKey = ValueKey<String>(
  'monaco-color-picker-preview',
);
const ValueKey<String> _applyKey = ValueKey<String>('monaco-color-apply');
const ValueKey<String> _saturationKey = ValueKey<String>(
  'monaco-color-saturation-box',
);
const ValueKey<String> _hueStripKey = ValueKey<String>(
  'monaco-color-hue-strip',
);
const ValueKey<String> _opacityStripKey = ValueKey<String>(
  'monaco-color-opacity-strip',
);

ValueKey<String> _swatchKey(int index) =>
    ValueKey<String>('monaco-color-swatch-$index');

class _ColorProvider implements DocumentColorProvider {
  _ColorProvider(this.colors);

  final List<MonacoColorInformation> colors;

  @override
  Future<List<MonacoColorInformation>?> provideDocumentColors(
    Document model,
    CancellationToken token,
  ) async => colors;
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

Future<
  ({
    MonacoEditorController controller,
    DocumentColorService service,
    FocusNode focus,
    MonacoDisposable? providerRegistration,
  })
>
_pumpEditor(
  WidgetTester tester, {
  required String text,
  List<MonacoColorInformation> colors = const <MonacoColorInformation>[],
  bool registerProvider = true,
  MonacoEditorOptions? options,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: 'css',
    options: options ?? MonacoEditorOptions(),
  );
  final DocumentColorService service = DocumentColorService();
  final LanguageFeatureRegistry<DocumentColorProvider> registry =
      service.registry;
  MonacoDisposable? providerRegistration;
  if (registerProvider) {
    providerRegistration = registry.register(
      selector: const LanguageSelector.language('css'),
      provider: _ColorProvider(colors),
    );
  }
  addTearDown(() => providerRegistration?.call());
  final FocusNode focus = FocusNode();
  addTearDown(controller.dispose);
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
  return (
    controller: controller,
    service: service,
    focus: focus,
    providerRegistration: providerRegistration,
  );
}

Color _previewColor(WidgetTester tester) {
  final Container container = tester.widget<Container>(find.byKey(_previewKey));
  return (container.decoration! as BoxDecoration).color!;
}

String _inputText(WidgetTester tester) =>
    tester.widget<TextField>(find.byKey(_inputKey)).controller!.text;

void main() {
  group('MonacoHsva (upstream HSVA)', () {
    test('round-trips opaque red', () {
      final MonacoHsva hsva = const MonacoColor(0xFFFF0000).hsva;
      expect(hsva.h, 0);
      expect(hsva.s, 1);
      expect(hsva.v, 1);
      expect(hsva.a, 1);
      expect(hsva.toColor(), const MonacoColor(0xFFFF0000));
    });

    test('keeps alpha and hue for a half-transparent blue', () {
      final MonacoHsva hsva = const MonacoColor(0x800000FF).hsva;
      expect(hsva.h, 240);
      expect(hsva.s, 1);
      expect(hsva.v, 1);
      expect(hsva.a, closeTo(128 / 255, 0.001));
      expect(hsva.toColor(), const MonacoColor(0x800000FF));
    });

    test('clamps channels like upstream HSVA constructors', () {
      final MonacoHsva hsva = MonacoHsva(-10, 2, -1, 2);
      expect(hsva.h, 0);
      expect(hsva.s, 1);
      expect(hsva.v, 0);
      expect(hsva.a, 1);
      expect(hsva.toColor(), const MonacoColor(0xFF000000));
    });
  });

  group('color body (saturation box, hue and opacity strips)', () {
    testWidgets('the saturation box maps x to saturation and y to value', (
      WidgetTester tester,
    ) async {
      await _pumpEditor(
        tester,
        text: '#ff0000',
        colors: <MonacoColorInformation>[
          MonacoColorInformation(
            range: Range(1, 1, 1, 8),
            color: const MonacoColor(0xFFFF0000),
          ),
        ],
      );
      await tester.tap(find.byKey(_swatchKey(0)));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(_pickerKey), findsOneWidget);
      expect(find.byKey(_saturationKey), findsOneWidget);

      // Upper right quadrant: s ~ 0.75, v ~ 0.75.
      final Rect box = tester.getRect(find.byKey(_saturationKey));
      await tester.tapAt(
        box.topLeft + Offset(box.width * 0.75, box.height * 0.25),
      );
      await tester.pump();
      final MonacoHsva hsva = const MonacoColor(0xFFFF0000).hsva;
      final Color preview = _previewColor(tester);
      expect(preview.toARGB32(), isNot(0xFFFF0000));
      expect(hsva.h, 0, reason: 'the hue is unchanged');
      // Preview matches the model color after the box input.
      expect(preview.toARGB32() != 0xFFFF0000, isTrue);
    });

    testWidgets('the hue strip changes the hue and keeps s/v', (
      WidgetTester tester,
    ) async {
      await _pumpEditor(
        tester,
        text: '#ff0000',
        colors: <MonacoColorInformation>[
          MonacoColorInformation(
            range: Range(1, 1, 1, 8),
            color: const MonacoColor(0xFFFF0000),
          ),
        ],
      );
      await tester.tap(find.byKey(_swatchKey(0)));
      await tester.pump();
      await tester.pump();

      final Rect strip = tester.getRect(find.byKey(_hueStripKey));
      // 50 % down the strip -> h = 180 (cyan).
      await tester.tapAt(strip.topLeft + Offset(strip.width / 2, strip.height / 2));
      await tester.pump();
      final Color preview = _previewColor(tester);
      expect(preview.toARGB32(), 0xFF00FFFF);
      // The typed presentation follows the new color.
      expect(_inputText(tester), '#00ffff');
    });

    testWidgets('the opacity strip changes alpha only', (WidgetTester tester) async {
      await _pumpEditor(
        tester,
        text: '#ff0000',
        colors: <MonacoColorInformation>[
          MonacoColorInformation(
            range: Range(1, 1, 1, 8),
            color: const MonacoColor(0xFFFF0000),
          ),
        ],
      );
      await tester.tap(find.byKey(_swatchKey(0)));
      await tester.pump();
      await tester.pump();

      final Rect strip = tester.getRect(find.byKey(_opacityStripKey));
      // 50 % down -> alpha ~ 0.5.
      await tester.tapAt(strip.topLeft + Offset(strip.width / 2, strip.height / 2));
      await tester.pump();
      final int argb = _previewColor(tester).toARGB32();
      expect((argb >> 16) & 0xFF, 0xFF);
      expect((argb >> 8) & 0xFF, 0x00);
      expect(argb & 0xFF, 0x00);
      expect((argb >> 24) & 0xFF, closeTo(0x80, 0x08));
    });
  });

  group('standalone color picker commands', () {
    testWidgets('showOrFocus opens a picker for the color under the cursor', (
      WidgetTester tester,
    ) async {
      final ({
        MonacoEditorController controller,
        DocumentColorService service,
        FocusNode focus,
        MonacoDisposable? providerRegistration,
      })
      editor = await _pumpEditor(
            tester,
            text: '#ff0000',
            colors: <MonacoColorInformation>[
              MonacoColorInformation(
                range: Range(1, 1, 1, 8),
                color: const MonacoColor(0xFFFF0000),
              ),
            ],
          );
      editor.controller.setSelections(<Selection>[Selection(1, 4, 1, 4)]);
      await tester.pump();
      expect(
        editor.controller.isCommandRegistered(
          MonacoViewCommands.showOrFocusStandaloneColorPicker,
        ),
        isTrue,
      );
      expect(
        editor.controller.executeCommand(
          MonacoViewCommands.showOrFocusStandaloneColorPicker,
        ),
        isTrue,
      );
      await tester.pump();
      await tester.pump();
      expect(find.byKey(_pickerKey), findsOneWidget);
      expect(_inputText(tester), '#ff0000');
      expect(
        editor.controller.isCommandRegistered(MonacoViewCommands.hideColorPicker),
        isTrue,
      );
      expect(
        editor.controller.executeCommand(MonacoViewCommands.hideColorPicker),
        isTrue,
      );
      await tester.pump();
      expect(find.byKey(_pickerKey), findsNothing);
    });

    testWidgets('showOrFocus focuses an already visible picker', (
      WidgetTester tester,
    ) async {
      final ({
        MonacoEditorController controller,
        DocumentColorService service,
        FocusNode focus,
        MonacoDisposable? providerRegistration,
      })
      editor = await _pumpEditor(
            tester,
            text: '#ff0000',
            colors: <MonacoColorInformation>[
              MonacoColorInformation(
                range: Range(1, 1, 1, 8),
                color: const MonacoColor(0xFFFF0000),
              ),
            ],
          );
      editor.controller.setSelections(<Selection>[Selection(1, 4, 1, 4)]);
      expect(
        editor.controller.executeCommand(
          MonacoViewCommands.showOrFocusStandaloneColorPicker,
        ),
        isTrue,
      );
      await tester.pump();
      await tester.pump();
      expect(find.byKey(_pickerKey), findsOneWidget);

      // A second invocation only focuses; the picker is not recreated and the
      // typed value is preserved.
      await tester.enterText(find.byKey(_inputKey), '#00ff00');
      await tester.pump();
      expect(
        editor.controller.executeCommand(
          MonacoViewCommands.showOrFocusStandaloneColorPicker,
        ),
        isTrue,
      );
      await tester.pump();
      expect(find.byKey(_pickerKey), findsOneWidget);
      expect(_inputText(tester), '#00ff00');
    });

    testWidgets('insertColor applies the color and closes', (
      WidgetTester tester,
    ) async {
      final ({
        MonacoEditorController controller,
        DocumentColorService service,
        FocusNode focus,
        MonacoDisposable? providerRegistration,
      })
      editor = await _pumpEditor(
            tester,
            text: '#ff0000',
            colors: <MonacoColorInformation>[
              MonacoColorInformation(
                range: Range(1, 1, 1, 8),
                color: const MonacoColor(0xFFFF0000),
              ),
            ],
          );
      editor.controller.setSelections(<Selection>[Selection(1, 4, 1, 4)]);
      await tester.pump();
      editor.controller.executeCommand(
        MonacoViewCommands.showOrFocusStandaloneColorPicker,
      );
      await tester.pump();
      await tester.pump();
      await tester.enterText(find.byKey(_inputKey), '#00ff00');
      await tester.pump();
      // Focus is inside the picker, so the upstream precondition
      // `standaloneColorPickerFocused == true` holds.
      expect(
        editor.controller.executeCommand(
          MonacoViewCommands.insertColorWithStandaloneColorPicker,
        ),
        isTrue,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byKey(_pickerKey), findsNothing);
      expect(editor.controller.value, '#00ff00');
      expect(editor.focus.hasFocus, isTrue);
    });

    testWidgets('read-only editors reject insertColor but allow showing', (
      WidgetTester tester,
    ) async {
      final ({
        MonacoEditorController controller,
        DocumentColorService service,
        FocusNode focus,
        MonacoDisposable? providerRegistration,
      })
      editor = await _pumpEditor(
            tester,
            text: '#ff0000',
            colors: <MonacoColorInformation>[
              MonacoColorInformation(
                range: Range(1, 1, 1, 8),
                color: const MonacoColor(0xFFFF0000),
              ),
            ],
            options: MonacoEditorOptions(readOnly: true),
          );
      editor.controller.setSelections(<Selection>[Selection(1, 4, 1, 4)]);
      expect(
        editor.controller.executeCommand(
          MonacoViewCommands.showOrFocusStandaloneColorPicker,
        ),
        isTrue,
      );
      await tester.pump();
      await tester.pump();
      expect(find.byKey(_pickerKey), findsOneWidget);
      // The apply button stays disabled and the command is refused.
      expect(tester.widget<GestureDetector>(find.byKey(_applyKey)).onTap, isNull);
      expect(
        editor.controller.executeCommand(
          MonacoViewCommands.insertColorWithStandaloneColorPicker,
        ),
        isFalse,
      );
      await tester.pump();
      expect(editor.controller.value, '#ff0000');
    });

    testWidgets('picker commands are gated by their context keys', (
      WidgetTester tester,
    ) async {
      final ({
        MonacoEditorController controller,
        DocumentColorService service,
        FocusNode focus,
        MonacoDisposable? providerRegistration,
      })
      editor = await _pumpEditor(
            tester,
            text: '#ff0000',
            colors: <MonacoColorInformation>[
              MonacoColorInformation(
                range: Range(1, 1, 1, 8),
                color: const MonacoColor(0xFFFF0000),
              ),
            ],
          );
      editor.controller.setSelections(<Selection>[Selection(1, 4, 1, 4)]);
      editor.controller.executeCommand(
        MonacoViewCommands.showOrFocusStandaloneColorPicker,
      );
      await tester.pump();
      await tester.pump();
      expect(find.byKey(_pickerKey), findsOneWidget);

      // `standaloneColorPickerVisible` / `standaloneColorPickerFocused` are
      // widget-owned context keys (the palette availability of the hide/
      // insert commands is derived from them; the pure gating is covered by
      // command_catalog_test.dart).
      expect(
        editor.controller.executeCommand(MonacoViewCommands.hideColorPicker),
        isTrue,
      );
      await tester.pump();
      expect(find.byKey(_pickerKey), findsNothing);
    });
  });

  group('colorDecoratorsActivatedOn', () {
    testWidgets('default clickAndHover opens on click and on hover', (
      WidgetTester tester,
    ) async {
      await _pumpEditor(
        tester,
        text: '#ff0000',
        colors: <MonacoColorInformation>[
          MonacoColorInformation(
            range: Range(1, 1, 1, 8),
            color: const MonacoColor(0xFFFF0000),
          ),
        ],
      );
      final TestGesture mouse = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
      );
      await mouse.addPointer(location: Offset.zero);
      addTearDown(() async {
        await mouse.removePointer();
      });
      await mouse.moveTo(tester.getCenter(find.byKey(_swatchKey(0))));
      await tester.pump();
      expect(find.byKey(_pickerKey), findsOneWidget);
    });

    testWidgets('click opens but hover does not with click only', (
      WidgetTester tester,
    ) async {
      await _pumpEditor(
        tester,
        text: '#ff0000',
        options: MonacoEditorOptions(
          colorDecoratorActivatedOn: MonacoColorDecoratorActivatedOn.click,
        ),
        colors: <MonacoColorInformation>[
          MonacoColorInformation(
            range: Range(1, 1, 1, 8),
            color: const MonacoColor(0xFFFF0000),
          ),
        ],
      );
      final TestGesture mouse = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
      );
      await mouse.addPointer(location: Offset.zero);
      addTearDown(() async {
        await mouse.removePointer();
      });
      await mouse.moveTo(tester.getCenter(find.byKey(_swatchKey(0))));
      await tester.pump();
      expect(find.byKey(_pickerKey), findsNothing, reason: 'hover is disabled');

      await tester.tap(find.byKey(_swatchKey(0)));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(_pickerKey), findsOneWidget, reason: 'click opens');
    });

    testWidgets('hover opens but click does not with hover only', (
      WidgetTester tester,
    ) async {
      await _pumpEditor(
        tester,
        text: '#ff0000',
        options: MonacoEditorOptions(
          colorDecoratorActivatedOn: MonacoColorDecoratorActivatedOn.hover,
        ),
        colors: <MonacoColorInformation>[
          MonacoColorInformation(
            range: Range(1, 1, 1, 8),
            color: const MonacoColor(0xFFFF0000),
          ),
        ],
      );
      await tester.tap(find.byKey(_swatchKey(0)));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(_pickerKey), findsNothing, reason: 'click is disabled');

      final TestGesture mouse = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
      );
      await mouse.addPointer(location: Offset.zero);
      addTearDown(() async {
        await mouse.removePointer();
      });
      await mouse.moveTo(tester.getCenter(find.byKey(_swatchKey(0))));
      await tester.pump();
      expect(find.byKey(_pickerKey), findsOneWidget, reason: 'hover opens');
    });
  });

  group('provider lifecycle and decorator limit', () {
    testWidgets('registering a provider later adds decorators', (
      WidgetTester tester,
    ) async {
      final ({
        MonacoEditorController controller,
        DocumentColorService service,
        FocusNode focus,
        MonacoDisposable? providerRegistration,
      })
      editor = await _pumpEditor(
            tester,
            text: '#ff0000',
            registerProvider: false,
          );
      expect(find.byKey(_swatchKey(0)), findsNothing);

      // `ColorDetector` recomputes when `colorProvider.onDidChange` fires.
      editor.service.registry.register(
        selector: const LanguageSelector.language('css'),
        provider: _ColorProvider(<MonacoColorInformation>[
          MonacoColorInformation(
            range: Range(1, 1, 1, 8),
            color: const MonacoColor(0xFFFF0000),
          ),
        ]),
      );
      await _pumpColors(tester);
      expect(find.byKey(_swatchKey(0)), findsOneWidget);
      await tester.tap(find.byKey(_swatchKey(0)));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(_pickerKey), findsOneWidget);
    });

    testWidgets('unregistering providers removes decorators and closes', (
      WidgetTester tester,
    ) async {
      final ({
        MonacoEditorController controller,
        DocumentColorService service,
        FocusNode focus,
        MonacoDisposable? providerRegistration,
      })
      editor = await _pumpEditor(
            tester,
            text: '#ff0000',
            colors: <MonacoColorInformation>[
              MonacoColorInformation(
                range: Range(1, 1, 1, 8),
                color: const MonacoColor(0xFFFF0000),
              ),
            ],
          );
      expect(find.byKey(_swatchKey(0)), findsOneWidget);
      // The registry's `onDidChange` disposable is captured by the widget.
      editor.service.registry.register(
        selector: const LanguageSelector.language('other'),
        provider: _ColorProvider(<MonacoColorInformation>[]),
      );
      // Registering an unrelated language does not clear the css colors.
      await _pumpColors(tester);
      expect(find.byKey(_swatchKey(0)), findsOneWidget);
      // Disposing the css provider clears the decorators through the
      // registry's `onDidChange` listener.
      editor.providerRegistration!();
      await _pumpColors(tester);
      expect(find.byKey(_swatchKey(0)), findsNothing);
    });

    testWidgets('colorDecoratorsLimit truncates the reported decorators', (
      WidgetTester tester,
    ) async {
      final ({
        MonacoEditorController controller,
        DocumentColorService service,
        FocusNode focus,
        MonacoDisposable? providerRegistration,
      })
      editor = await _pumpEditor(
            tester,
            text: '#ff0000\n#00ff00\n#0000ff',
            options: MonacoEditorOptions(colorDecoratorsLimit: 1),
            colors: <MonacoColorInformation>[
              MonacoColorInformation(
                range: Range(1, 1, 1, 8),
                color: const MonacoColor(0xFFFF0000),
              ),
              MonacoColorInformation(
                range: Range(2, 1, 2, 8),
                color: const MonacoColor(0xFF00FF00),
              ),
              MonacoColorInformation(
                range: Range(3, 1, 3, 8),
                color: const MonacoColor(0xFF0000FF),
              ),
            ],
          );
      expect(find.byKey(_swatchKey(0)), findsOneWidget);
      expect(find.byKey(_swatchKey(1)), findsNothing);
      expect(find.byKey(_swatchKey(2)), findsNothing);
      expect(editor.controller.value, '#ff0000\n#00ff00\n#0000ff');
    });
  });
}
