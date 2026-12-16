// Color picker slice tests: model presentation/validation logic and the
// SemiCodeEditor integration (clickable color decorations, picker overlay,
// apply/cancel/Escape/blur, presentation switching and the public host API).
//
// Expected behavior follows upstream `contrib/colorPicker`:
//  * hex/rgb/hsl labels come from the default color presentations;
//  * cycling the picked color switches presentations;
//  * clicking the original color restores it;
//  * applying replaces the decorated range (`updateEditorModel`);
//  * the picker hides when the model changes outside the picker.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/color.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const ValueKey<String> _pickerKey = ValueKey<String>('monaco-color-picker');
const ValueKey<String> _inputKey = ValueKey<String>('monaco-color-input');
const ValueKey<String> _errorKey = ValueKey<String>('monaco-color-error');
const ValueKey<String> _applyKey = ValueKey<String>('monaco-color-apply');
const ValueKey<String> _cancelKey = ValueKey<String>('monaco-color-cancel');
const ValueKey<String> _previewKey = ValueKey<String>(
  'monaco-color-picker-preview',
);
const ValueKey<String> _originalKey = ValueKey<String>('monaco-color-original');
const ValueKey<String> _labelKey = ValueKey<String>(
  'monaco-color-picker-label',
);

ValueKey<String> _swatchKey(int index) =>
    ValueKey<String>('monaco-color-swatch-$index');

ValueKey<String> _formatKey(ColorPickerFormat format) =>
    ValueKey<String>('monaco-color-format-${format.name}');

class _ColorProvider implements DocumentColorProvider {
  _ColorProvider(this.colors);

  final List<MonacoColorInformation> colors;

  @override
  Future<List<MonacoColorInformation>?> provideDocumentColors(
    Document model,
    CancellationToken token,
  ) async => colors;
}

DocumentColorService _serviceFor(List<MonacoColorInformation> colors) {
  final DocumentColorService service = DocumentColorService();
  service.registry.register(
    selector: const LanguageSelector.language('css'),
    provider: _ColorProvider(colors),
  );
  return service;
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

Future<MonacoEditorController> _pumpEditor(
  WidgetTester tester, {
  required String text,
  required List<MonacoColorInformation> colors,
  FocusNode? focusNode,
  ColorPickerHost? colorPickerHost,
  MonacoEditorOptions? options,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: 'css',
    options: options ?? MonacoEditorOptions(),
  );
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        documentColorService: _serviceFor(colors),
        focusNode: focusNode,
        colorPickerHost: colorPickerHost,
      ),
    ),
  );
  await _pumpColors(tester);
  return controller;
}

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

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(find.byKey(_inputKey), text);
  await tester.pump();
}

Future<void> _tapApply(WidgetTester tester) async {
  await tester.tap(find.byKey(_applyKey));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pump();
}

TextField _inputField(WidgetTester tester) =>
    tester.widget<TextField>(find.byKey(_inputKey));

String _inputText(WidgetTester tester) => _inputField(tester).controller!.text;

Color _previewColor(WidgetTester tester) {
  final Container container = tester.widget<Container>(find.byKey(_previewKey));
  return (container.decoration! as BoxDecoration).color!;
}

GestureDetector _applyButton(WidgetTester tester) =>
    tester.widget<GestureDetector>(find.byKey(_applyKey));

void _expectPresentation(
  WidgetTester tester,
  ColorPickerFormat format,
  String label,
) {
  expect(
    find.descendant(
      of: find.byKey(_formatKey(format)),
      matching: find.text(label),
    ),
    findsOneWidget,
    reason: '${format.name} presentation should read "$label"',
  );
}

void main() {
  group('ColorPickerModel', () {
    test(
      'guesses the presentation from original text and formats all three',
      () {
        final ColorPickerModel hexModel = ColorPickerModel(
          color: const MonacoColor(0xFFFF0000),
          range: Range(1, 1, 1, 8),
          originalText: '#ff0000',
        );
        addTearDown(hexModel.dispose);
        expect(hexModel.format, ColorPickerFormat.hex);
        expect(hexModel.inputText, '#ff0000');
        expect(
          hexModel.presentations.map((p) => p.format).toList(),
          <ColorPickerFormat>[
            ColorPickerFormat.hex,
            ColorPickerFormat.rgb,
            ColorPickerFormat.hsl,
          ],
        );
        expect(hexModel.presentationLabel(ColorPickerFormat.hex), '#ff0000');
        expect(
          hexModel.presentationLabel(ColorPickerFormat.rgb),
          'rgb(255, 0, 0)',
        );
        expect(
          hexModel.presentationLabel(ColorPickerFormat.hsl),
          'hsl(0, 100%, 50%)',
        );

        // Upstream's picked-color click cycles through the presentations.
        hexModel.selectNextFormat();
        expect(hexModel.format, ColorPickerFormat.rgb);
        expect(hexModel.inputText, 'rgb(255, 0, 0)');
        hexModel.selectNextFormat();
        expect(hexModel.format, ColorPickerFormat.hsl);
        expect(hexModel.inputText, 'hsl(0, 100%, 50%)');
        hexModel.selectNextFormat();
        expect(hexModel.format, ColorPickerFormat.hex);
        expect(hexModel.inputText, '#ff0000');

        final ColorPickerModel rgbModel = ColorPickerModel(
          color: const MonacoColor(0x800000FF),
          range: Range(2, 1, 2, 21),
          originalText: 'rgba(0, 0, 255, 0.5)',
        );
        addTearDown(rgbModel.dispose);
        expect(rgbModel.format, ColorPickerFormat.rgb);
        expect(rgbModel.inputText, 'rgba(0, 0, 255, 0.5)');
        expect(rgbModel.presentationLabel(ColorPickerFormat.hex), '#0000ff80');
        expect(
          rgbModel.presentationLabel(ColorPickerFormat.hsl),
          'hsla(240, 100%, 50%, 0.50)',
        );

        final ColorPickerModel hslModel = ColorPickerModel(
          color: const MonacoColor(0xFF00FF00),
          range: Range(3, 1, 3, 20),
          originalText: 'hsl(120, 100%, 50%)',
        );
        addTearDown(hslModel.dispose);
        expect(hslModel.format, ColorPickerFormat.hsl);
        expect(hslModel.inputText, 'hsl(120, 100%, 50%)');
        expect(hslModel.presentationLabel(ColorPickerFormat.hex), '#00ff00');
        expect(
          hslModel.presentationLabel(ColorPickerFormat.rgb),
          'rgb(0, 255, 0)',
        );
      },
    );

    test('validates text input and exposes the value Apply would write', () {
      final ColorPickerModel model = ColorPickerModel(
        color: const MonacoColor(0xFFFF0000),
        range: Range(1, 1, 1, 8),
        originalText: '#ff0000',
      );
      addTearDown(model.dispose);
      expect(model.errorText, isNull);
      expect(model.applyValue, (
        color: const MonacoColor(0xFFFF0000),
        text: '#ff0000',
      ));

      model.inputController.text = 'rgb(1, 2)';
      expect(model.errorText, '无效的颜色值');
      expect(model.applyValue, isNull);
      expect(
        model.color,
        const MonacoColor(0xFFFF0000),
        reason: 'invalid input must not change the preview',
      );

      model.inputController.text = '   ';
      expect(model.errorText, '请输入颜色值');
      expect(model.applyValue, isNull);

      model.inputController.text = ' #0f0 ';
      expect(model.errorText, isNull);
      expect(model.color, const MonacoColor(0xFF00FF00));
      expect(model.applyValue, (
        color: const MonacoColor(0xFF00FF00),
        text: '#0f0',
      ), reason: 'typed text is written verbatim, not canonicalized');

      // Selecting a presentation discards invalid text and uses its label.
      model.inputController.text = '#gggggg';
      expect(model.errorText, '无效的颜色值');
      model.selectFormat(ColorPickerFormat.rgb);
      expect(model.errorText, isNull);
      expect(model.format, ColorPickerFormat.rgb);
      expect(model.inputText, 'rgb(0, 255, 0)');
      expect(model.applyValue, (
        color: const MonacoColor(0xFF00FF00),
        text: 'rgb(0, 255, 0)',
      ));

      // Restoring the original color refreshes the label but keeps the format.
      model.inputController.text = 'nope';
      expect(model.errorText, '无效的颜色值');
      model.resetToOriginal();
      expect(model.errorText, isNull);
      expect(model.color, const MonacoColor(0xFFFF0000));
      expect(model.inputText, 'rgb(255, 0, 0)');
      expect(model.applyValue, isNotNull);
    });
  });

  group('SemiCodeEditor color picker', () {
    testWidgets('clicking a color decoration swatch opens the picker', (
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
      expect(find.byKey(_pickerKey), findsNothing);

      await _openSwatch(tester, 0);

      expect(find.byKey(_pickerKey), findsOneWidget);
      expect(_inputText(tester), '#ff0000');
      expect(_previewColor(tester).toARGB32(), 0xFFFF0000);
      expect(tester.widget<Text>(find.byKey(_labelKey)).data, '#ff0000');
      _expectPresentation(tester, ColorPickerFormat.hex, '#ff0000');
      _expectPresentation(tester, ColorPickerFormat.rgb, 'rgb(255, 0, 0)');
      _expectPresentation(tester, ColorPickerFormat.hsl, 'hsl(0, 100%, 50%)');
      expect(find.text('原始 #ff0000'), findsOneWidget);
      expect(_applyButton(tester).onTap, isNotNull);
    });

    testWidgets(
      'typing a hex color and applying replaces the decorated range',
      (WidgetTester tester) async {
        final MonacoEditorController controller = await _pumpEditor(
          tester,
          text: '#ff0000',
          colors: <MonacoColorInformation>[
            MonacoColorInformation(
              range: Range(1, 1, 1, 8),
              color: const MonacoColor(0xFFFF0000),
            ),
          ],
        );
        await _openSwatch(tester, 0);
        await _type(tester, '#00ff00');

        expect(_previewColor(tester).toARGB32(), 0xFF00FF00);
        expect(find.byKey(_errorKey), findsNothing);
        expect(_applyButton(tester).onTap, isNotNull);

        await _tapApply(tester);

        expect(controller.value, '#00ff00');
        expect(find.byKey(_pickerKey), findsNothing);

        // The edit is user-initiated and undoable.
        expect(controller.canUndo, isTrue);
        controller.undo();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump();
        expect(controller.value, '#ff0000');
      },
    );

    testWidgets(
      'selecting the rgb presentation and pressing Enter applies it',
      (WidgetTester tester) async {
        final MonacoEditorController controller = await _pumpEditor(
          tester,
          text: '#ff0000',
          colors: <MonacoColorInformation>[
            MonacoColorInformation(
              range: Range(1, 1, 1, 8),
              color: const MonacoColor(0xFFFF0000),
            ),
          ],
        );
        await _openSwatch(tester, 0);
        await tester.tap(find.byKey(_formatKey(ColorPickerFormat.rgb)));
        await tester.pump();
        expect(_inputText(tester), 'rgb(255, 0, 0)');
        expect(
          tester.widget<Text>(find.byKey(_labelKey)).data,
          'rgb(255, 0, 0)',
        );

        await tester.showKeyboard(find.byKey(_inputKey));
        await tester.pump();
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump();

        expect(controller.value, 'rgb(255, 0, 0)');
        expect(find.byKey(_pickerKey), findsNothing);
      },
    );

    testWidgets('handles alpha, hsl and multiple color decorations', (
      WidgetTester tester,
    ) async {
      const String text = '#ff0000\nrgba(0, 0, 255, 0.5)\nhsl(120, 100%, 50%)';
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        text: text,
        colors: <MonacoColorInformation>[
          MonacoColorInformation(
            range: Range(1, 1, 1, 8),
            color: const MonacoColor(0xFFFF0000),
          ),
          MonacoColorInformation(
            range: Range(2, 1, 2, 21),
            color: const MonacoColor(0x800000FF),
          ),
          MonacoColorInformation(
            range: Range(3, 1, 3, 20),
            color: const MonacoColor(0xFF00FF00),
          ),
        ],
      );

      // Second decoration: alpha color guessed as rgba.
      await _openSwatch(tester, 1);
      expect(_inputText(tester), 'rgba(0, 0, 255, 0.5)');
      expect(_previewColor(tester).toARGB32(), 0x800000FF);
      _expectPresentation(tester, ColorPickerFormat.hex, '#0000ff80');
      _expectPresentation(
        tester,
        ColorPickerFormat.rgb,
        'rgba(0, 0, 255, 0.5)',
      );
      _expectPresentation(
        tester,
        ColorPickerFormat.hsl,
        'hsla(240, 100%, 50%, 0.50)',
      );

      // Switch to hsl and apply: the canonical hsla label replaces the range.
      await tester.tap(find.byKey(_formatKey(ColorPickerFormat.hsl)));
      await tester.pump();
      expect(_inputText(tester), 'hsla(240, 100%, 50%, 0.50)');
      await _tapApply(tester);
      expect(
        controller.value,
        '#ff0000\nhsla(240, 100%, 50%, 0.50)\n'
        'hsl(120, 100%, 50%)',
      );
      expect(find.byKey(_pickerKey), findsNothing);

      // Third decoration: hsl text guessed as hsl; type a different hex color.
      await _openSwatch(tester, 2);
      expect(_inputText(tester), 'hsl(120, 100%, 50%)');
      expect(_previewColor(tester).toARGB32(), 0xFF00FF00);
      _expectPresentation(tester, ColorPickerFormat.hex, '#00ff00');
      _expectPresentation(tester, ColorPickerFormat.rgb, 'rgb(0, 255, 0)');

      await _type(tester, '#0000ff');
      expect(_previewColor(tester).toARGB32(), 0xFF0000FF);
      await _tapApply(tester);
      expect(
        controller.value,
        '#ff0000\nhsla(240, 100%, 50%, 0.50)\n'
        '#0000ff',
      );
    });

    testWidgets('invalid and empty input shows an error and blocks Apply', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        text: '#ff0000',
        colors: <MonacoColorInformation>[
          MonacoColorInformation(
            range: Range(1, 1, 1, 8),
            color: const MonacoColor(0xFFFF0000),
          ),
        ],
      );
      await _openSwatch(tester, 0);

      await _type(tester, '#12');
      expect(find.byKey(_errorKey), findsOneWidget);
      expect(find.text('无效的颜色值'), findsOneWidget);
      expect(_applyButton(tester).onTap, isNull);
      expect(_previewColor(tester).toARGB32(), 0xFFFF0000);

      // A disabled Apply does not edit the document or close the picker.
      await tester.tap(find.byKey(_applyKey));
      await tester.pump();
      expect(controller.value, '#ff0000');
      expect(find.byKey(_pickerKey), findsOneWidget);

      await _type(tester, '');
      expect(find.text('请输入颜色值'), findsOneWidget);
      expect(_applyButton(tester).onTap, isNull);

      // Valid input clears the error and re-enables Apply.
      await _type(tester, '#00ff00');
      expect(find.byKey(_errorKey), findsNothing);
      expect(_applyButton(tester).onTap, isNotNull);
      await _tapApply(tester);
      expect(controller.value, '#00ff00');
    });

    testWidgets(
      'tapping the original color swatch restores it without editing',
      (WidgetTester tester) async {
        final MonacoEditorController controller = await _pumpEditor(
          tester,
          text: '#ff0000',
          colors: <MonacoColorInformation>[
            MonacoColorInformation(
              range: Range(1, 1, 1, 8),
              color: const MonacoColor(0xFFFF0000),
            ),
          ],
        );
        await _openSwatch(tester, 0);
        await tester.tap(find.byKey(_formatKey(ColorPickerFormat.rgb)));
        await tester.pump();
        await _type(tester, '#00ff00');
        expect(_previewColor(tester).toARGB32(), 0xFF00FF00);

        await tester.tap(find.byKey(_originalKey));
        await tester.pump();

        expect(_previewColor(tester).toARGB32(), 0xFFFF0000);
        expect(_inputText(tester), 'rgb(255, 0, 0)');
        expect(find.byKey(_errorKey), findsNothing);
        expect(controller.value, '#ff0000');
        expect(find.byKey(_pickerKey), findsOneWidget);
      },
    );

    testWidgets('cancel and Escape close without editing and restore focus', (
      WidgetTester tester,
    ) async {
      final FocusNode focusNode = FocusNode();
      addTearDown(focusNode.dispose);
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        text: '#ff0000',
        colors: <MonacoColorInformation>[
          MonacoColorInformation(
            range: Range(1, 1, 1, 8),
            color: const MonacoColor(0xFFFF0000),
          ),
        ],
        focusNode: focusNode,
      );

      await _openSwatch(tester, 0);
      await _type(tester, '#00ff00');
      await tester.tap(find.byKey(_cancelKey));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(_pickerKey), findsNothing);
      expect(controller.value, '#ff0000');
      expect(focusNode.hasFocus, isTrue);

      await _openSwatch(tester, 0);
      await _type(tester, '#00ff00');
      expect(_previewColor(tester).toARGB32(), 0xFF00FF00);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump();
      expect(find.byKey(_pickerKey), findsNothing);
      expect(controller.value, '#ff0000');
      expect(focusNode.hasFocus, isTrue);
    });

    testWidgets('tapping outside or losing focus closes without editing', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        text: '#ff0000',
        colors: <MonacoColorInformation>[
          MonacoColorInformation(
            range: Range(1, 1, 1, 8),
            color: const MonacoColor(0xFFFF0000),
          ),
        ],
      );

      // Tap outside the panel: the barrier closes the picker.
      await _openSwatch(tester, 0);
      await _type(tester, '#00ff00');
      final Offset outside =
          tester.getBottomRight(find.byType(MonacoEditorView)) -
          const Offset(12, 12);
      await tester.tapAt(outside);
      await tester.pump();
      await tester.pump();
      expect(find.byKey(_pickerKey), findsNothing);
      expect(controller.value, '#ff0000');

      // Losing focus (for example to another field or the platform) closes it.
      await _openSwatch(tester, 0);
      await _type(tester, '#00ff00');
      expect(find.byKey(_pickerKey), findsOneWidget);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await tester.pump();
      expect(find.byKey(_pickerKey), findsNothing);
      expect(controller.value, '#ff0000');
    });

    testWidgets('external document edits close the open picker', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        text: '#ff0000',
        colors: <MonacoColorInformation>[
          MonacoColorInformation(
            range: Range(1, 1, 1, 8),
            color: const MonacoColor(0xFFFF0000),
          ),
        ],
      );
      await _openSwatch(tester, 0);
      await _type(tester, '#00ff00');
      expect(find.byKey(_pickerKey), findsOneWidget);

      controller.value = '#abcdef';
      await tester.pump();
      await tester.pump();
      expect(find.byKey(_pickerKey), findsNothing);
      expect(controller.value, '#abcdef');
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
    });

    testWidgets('read-only editor disables Apply and keeps the picker open', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = await _pumpEditor(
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
      await _openSwatch(tester, 0);
      expect(find.text('只读编辑器无法修改颜色'), findsOneWidget);
      expect(_applyButton(tester).onTap, isNull);

      await _type(tester, '#00ff00');
      expect(find.text('只读编辑器无法修改颜色'), findsOneWidget);
      expect(_applyButton(tester).onTap, isNull);
      await tester.tap(find.byKey(_applyKey));
      await tester.pump();
      expect(controller.value, '#ff0000');
      expect(find.byKey(_pickerKey), findsOneWidget);
    });

    testWidgets(
      'ColorPickerHost opens at a decoration position or explicit range',
      (WidgetTester tester) async {
        final ColorPickerHost host = ColorPickerHost();
        final MonacoEditorController controller = await _pumpEditor(
          tester,
          text: '#ff0000\nplain',
          colors: <MonacoColorInformation>[
            MonacoColorInformation(
              range: Range(1, 1, 1, 8),
              color: const MonacoColor(0xFFFF0000),
            ),
          ],
          colorPickerHost: host,
        );
        expect(host.isAttached, isTrue);

        // The public entry point resolves the decoration under the position.
        expect(host.openAt(const Position(1, 4)), isTrue);
        await tester.pump();
        await tester.pump();
        expect(find.byKey(_pickerKey), findsOneWidget);
        expect(_inputText(tester), '#ff0000');

        await tester.tap(find.byKey(_cancelKey));
        await tester.pump();
        await tester.pump();
        expect(find.byKey(_pickerKey), findsNothing);

        // Positions outside any color decoration do not open the picker.
        expect(host.openAt(const Position(2, 1)), isFalse);
        expect(find.byKey(_pickerKey), findsNothing);

        // An explicit range/color (for example a future showColorPicker command)
        // opens with that color even when no provider reported it.
        expect(
          host.openRange(Range(2, 1, 2, 6), const MonacoColor(0xFF0000FF)),
          isTrue,
        );
        await tester.pump();
        await tester.pump();
        expect(find.byKey(_pickerKey), findsOneWidget);
        expect(_inputText(tester), '#0000ff');
        expect(_previewColor(tester).toARGB32(), 0xFF0000FF);
        expect(find.text('原始 plain'), findsOneWidget);
        expect(controller.value, '#ff0000\nplain');

        // Out-of-document ranges are rejected.
        expect(
          host.openRange(Range(9, 1, 9, 2), const MonacoColor(0xFF0000FF)),
          isFalse,
        );

        // Disposing the editor detaches the host.
        await tester.pumpWidget(const SizedBox.shrink());
        expect(host.isAttached, isFalse);
        expect(host.openAt(const Position(1, 1)), isFalse);
      },
    );
  });
}
