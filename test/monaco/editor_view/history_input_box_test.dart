// Widget tests for the standalone find/replace history input box.
//
// Upstream-derived expectations come from VS Code `bfbf12b35b9`:
//   * `HistoryInputBox` (`base/browser/ui/inputbox/inputBox.ts:688-868`):
//     placeholder ` or ⇅ for history` / ` (⇅ for history)` hint on focus with
//     a non-empty history and removal on blur, `showPreviousValue` /
//     `showNextValue` including saving typed text first, skipping a duplicate
//     and clearing past the newest entry, and `addToHistory` on submit
//     (`findWidget.ts:444-455,1020-1026`);
//   * find regex validation (`findWidget.ts:1004-1013`) shown as a message;
//   * the dropdown list / history button / keyboard highlight are the
//     port-only presentation described in `history_input_box.dart`.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/history_input_box.dart';
import 'package:semi_design_flutter/src/monaco/find/history_input_box_model.dart';

HistoryInputBoxModel _model(
  List<String> history, {
  String initialValue = '',
  int maxEntries = historyInputDefaultMaxEntries,
  String? Function(String value)? validator,
}) {
  final HistoryInputBoxModel model = HistoryInputBoxModel(
    history: SetStringHistory(history),
    maxHistoryEntries: maxEntries,
    initialValue: initialValue,
    validator: validator,
  );
  addTearDown(model.dispose);
  return model;
}

Widget _host(Widget child) {
  return MaterialApp(
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: 360, child: child),
      ),
    ),
  );
}

Future<HistoryInputBoxState> _pump(WidgetTester tester, Widget box) async {
  await tester.pumpWidget(_host(box));
  return tester.state<HistoryInputBoxState>(find.byType(HistoryInputBox));
}

String? _hintText(WidgetTester tester) {
  final TextField field = tester.widget<TextField>(
    find.byKey(HistoryInputBox.fieldKey),
  );
  return field.decoration?.hintText;
}

List<String?> _dropdownTexts(WidgetTester tester) {
  return tester
      .widgetList<Text>(
        find.descendant(
          of: find.byKey(HistoryInputBox.dropdownKey),
          matching: find.byType(Text),
        ),
      )
      .map((Text text) => text.data)
      .toList();
}

Color? _rowColor(WidgetTester tester, int index) {
  final Container container = tester.widget<Container>(
    find.descendant(
      of: find.byKey(HistoryInputBox.entryKey(index)),
      matching: find.byType(Container),
    ),
  );
  return container.color;
}

void main() {
  group('HistoryInputBox display', () {
    testWidgets(
      'renders input, history button and base placeholder; dropdown closed',
      (WidgetTester tester) async {
        final HistoryInputBoxModel model = _model(<String>['alpha', 'beta']);
        final FocusNode focusNode = FocusNode();
        addTearDown(focusNode.dispose);

        await _pump(
          tester,
          HistoryInputBox(
            model: model,
            placeholder: 'Find',
            focusNode: focusNode,
          ),
        );

        expect(find.byKey(HistoryInputBox.fieldKey), findsOneWidget);
        expect(find.byKey(HistoryInputBox.historyButtonKey), findsOneWidget);
        expect(find.byKey(HistoryInputBox.dropdownKey), findsNothing);
        expect(find.text('历史'), findsOneWidget);
        expect(_hintText(tester), 'Find');
      },
    );

    testWidgets(
      'placeholder gains the upstream suffix on focus and loses it on blur',
      (WidgetTester tester) async {
        final HistoryInputBoxModel model = _model(<String>['alpha']);
        final FocusNode focusNode = FocusNode();
        addTearDown(focusNode.dispose);

        await _pump(
          tester,
          HistoryInputBox(
            model: model,
            placeholder: 'Find',
            focusNode: focusNode,
          ),
        );
        expect(_hintText(tester), 'Find');

        await tester.tap(find.byKey(HistoryInputBox.fieldKey));
        await tester.pump();
        expect(focusNode.hasFocus, isTrue);
        expect(_hintText(tester), 'Find$historyHintSuffixInParens');

        focusNode.unfocus();
        await tester.pump();
        expect(focusNode.hasFocus, isFalse);
        expect(_hintText(tester), 'Find');
      },
    );

    testWidgets('placeholder ending in ")" uses " or ⇅ for history"', (
      WidgetTester tester,
    ) async {
      final HistoryInputBoxModel model = _model(<String>['alpha']);
      final FocusNode focusNode = FocusNode();
      addTearDown(focusNode.dispose);

      await _pump(
        tester,
        HistoryInputBox(
          model: model,
          placeholder: 'Find (e.g. text)',
          focusNode: focusNode,
        ),
      );
      await tester.tap(find.byKey(HistoryInputBox.fieldKey));
      await tester.pump();
      expect(_hintText(tester), 'Find (e.g. text)$historyHintSuffixNoParens');
    });

    testWidgets(
      'no hint suffix when history is empty or showHistoryHint is false',
      (WidgetTester tester) async {
        final HistoryInputBoxModel empty = _model(<String>[]);
        final FocusNode focusA = FocusNode();
        addTearDown(focusA.dispose);
        await _pump(
          tester,
          HistoryInputBox(model: empty, placeholder: 'Find', focusNode: focusA),
        );
        await tester.tap(find.byKey(HistoryInputBox.fieldKey));
        await tester.pump();
        expect(_hintText(tester), 'Find');

        final HistoryInputBoxModel withHistory = _model(<String>['alpha']);
        final FocusNode focusB = FocusNode();
        addTearDown(focusB.dispose);
        await _pump(
          tester,
          HistoryInputBox(
            model: withHistory,
            placeholder: 'Find',
            focusNode: focusB,
            showHistoryHint: false,
          ),
        );
        await tester.tap(find.byKey(HistoryInputBox.fieldKey));
        await tester.pump();
        expect(_hintText(tester), 'Find');
      },
    );

    testWidgets('input and dropdown use Monaco theme colors', (
      WidgetTester tester,
    ) async {
      final HistoryInputBoxPalette palette = HistoryInputBoxPalette.fromColors(
        background: const Color(0xFF1E1E1E),
        foreground: const Color(0xFFD4D4D4),
        selection: const Color(0xFF264F78),
        themeColors: <String, int>{
          'input.background': 0xFF112233,
          'input.foreground': 0xFFDDEEFF,
          'list.activeSelectionBackground': 0xFF445566,
          'list.foreground': 0xFFCCCCCC,
          'dropdown.background': 0xFF222222,
          'dropdown.border': 0xFF333333,
          'editorError.foreground': 0xFFAA0000,
          'focusBorder': 0xFF00AAFF,
        },
      );
      final HistoryInputBoxModel model = _model(<String>[
        'alpha',
      ], validator: (String value) => validateFindRegex(value, isRegex: true));

      await _pump(
        tester,
        HistoryInputBox(model: model, palette: palette, placeholder: 'Find'),
      );

      final Material inputMaterial = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(HistoryInputBox),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(inputMaterial.color, const Color(0xFF112233));
      expect(palette.inputBackground, const Color(0xFF112233));
      expect(palette.inputForeground, const Color(0xFFDDEEFF));
      expect(palette.entrySelectedBackground, const Color(0xFF445566));
      expect(palette.validationForeground, const Color(0xFFAA0000));
      expect(palette.focusBorder, const Color(0xFF00AAFF));

      await tester.tap(find.byKey(HistoryInputBox.historyButtonKey));
      await tester.pump();
      final Container dropdown = tester.widget<Container>(
        find.byKey(HistoryInputBox.dropdownKey),
      );
      final BoxDecoration decoration = dropdown.decoration! as BoxDecoration;
      expect(decoration.color, const Color(0xFF222222));
      expect(_rowColor(tester, 0), const Color(0xFF445566));
      final Text selectedText = tester.widget<Text>(
        find.descendant(
          of: find.byKey(HistoryInputBox.entryKey(0)),
          matching: find.byType(Text),
        ),
      );
      expect(selectedText.style?.color, palette.entrySelectedForeground);

      // Validation message colour (`editorError.foreground`).
      await tester.enterText(find.byKey(HistoryInputBox.fieldKey), '[');
      await tester.pump();
      final Text errorText = tester.widget<Text>(
        find.byKey(HistoryInputBox.validationMessageKey),
      );
      expect(errorText.style?.color, const Color(0xFFAA0000));
    });

    testWidgets('custom key set lets the host keep existing find field keys', (
      WidgetTester tester,
    ) async {
      final HistoryInputBoxModel model = _model(<String>['alpha']);
      await _pump(
        tester,
        HistoryInputBox(
          model: model,
          placeholder: '查找',
          keys: const HistoryInputBoxKeys(
            field: ValueKey<String>('monaco-find-search'),
            historyButton: ValueKey<String>('monaco-find-history'),
            dropdown: ValueKey<String>('monaco-find-history-dropdown'),
            entryKeyPrefix: 'monaco-find-history-entry-',
          ),
        ),
      );

      expect(
        find.byKey(const ValueKey<String>('monaco-find-search')),
        findsOneWidget,
      );
      expect(find.byKey(HistoryInputBox.fieldKey), findsNothing);

      await tester.tap(
        find.byKey(const ValueKey<String>('monaco-find-history')),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('monaco-find-history-dropdown')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('monaco-find-history-entry-0')),
        findsOneWidget,
      );
      expect(find.byKey(HistoryInputBox.entryKey(0)), findsNothing);
    });

    testWidgets('showHistoryButton: false hides the history button', (
      WidgetTester tester,
    ) async {
      final HistoryInputBoxModel model = _model(<String>['alpha']);
      await _pump(
        tester,
        HistoryInputBox(
          model: model,
          placeholder: 'Find',
          showHistoryButton: false,
        ),
      );
      expect(find.byKey(HistoryInputBox.historyButtonKey), findsNothing);
      expect(find.byKey(HistoryInputBox.fieldKey), findsOneWidget);
    });
  });

  group('HistoryInputBox dropdown open/close', () {
    testWidgets('history button opens newest-first list and closes again', (
      WidgetTester tester,
    ) async {
      final HistoryInputBoxModel model = _model(<String>[
        'alpha',
        'beta',
        'gamma',
      ]);
      final HistoryInputBoxState state = await _pump(
        tester,
        HistoryInputBox(model: model, placeholder: 'Find'),
      );

      await tester.tap(find.byKey(HistoryInputBox.historyButtonKey));
      await tester.pump();
      expect(find.byKey(HistoryInputBox.dropdownKey), findsOneWidget);
      expect(state.isDropdownOpen, isTrue);
      expect(state.highlightedIndex, 0);
      expect(find.byKey(HistoryInputBox.entryKey(0)), findsOneWidget);
      expect(find.byKey(HistoryInputBox.entryKey(1)), findsOneWidget);
      expect(find.byKey(HistoryInputBox.entryKey(2)), findsOneWidget);
      // Newest first.
      expect(_dropdownTexts(tester), <String>['gamma', 'beta', 'alpha']);
      // The newest entry is highlighted on open.
      expect(
        _rowColor(tester, 0),
        HistoryInputBoxPalette.vsDark.entrySelectedBackground,
      );
      expect(_rowColor(tester, 1), isNull);

      await tester.tap(find.byKey(HistoryInputBox.historyButtonKey));
      await tester.pump();
      expect(find.byKey(HistoryInputBox.dropdownKey), findsNothing);
      expect(state.isDropdownOpen, isFalse);
      expect(state.highlightedIndex, -1);
    });

    testWidgets('empty history and empty input: history button does not open', (
      WidgetTester tester,
    ) async {
      final HistoryInputBoxModel model = _model(<String>[]);
      final HistoryInputBoxState state = await _pump(
        tester,
        HistoryInputBox(model: model, placeholder: 'Find'),
      );

      await tester.tap(find.byKey(HistoryInputBox.historyButtonKey));
      await tester.pump();
      expect(find.byKey(HistoryInputBox.dropdownKey), findsNothing);
      expect(state.isDropdownOpen, isFalse);
      expect(model.getHistory(), isEmpty);
    });

    testWidgets('opening remembers the typed value (showPreviousValue rule)', (
      WidgetTester tester,
    ) async {
      final HistoryInputBoxModel model = _model(<String>[]);
      final TextEditingController controller = TextEditingController();
      addTearDown(controller.dispose);
      final HistoryInputBoxState state = await _pump(
        tester,
        HistoryInputBox(
          model: model,
          controller: controller,
          placeholder: 'Find',
        ),
      );

      await tester.enterText(find.byKey(HistoryInputBox.fieldKey), 'typed');
      await tester.pump();
      expect(model.value, 'typed');
      expect(model.getHistory(), isEmpty);

      await tester.tap(find.byKey(HistoryInputBox.historyButtonKey));
      await tester.pump();
      expect(state.isDropdownOpen, isTrue);
      expect(model.getHistory(), <String>['typed']);
      expect(_dropdownTexts(tester), <String>['typed']);
    });

    testWidgets('dropdown closes when the input loses focus', (
      WidgetTester tester,
    ) async {
      final HistoryInputBoxModel model = _model(<String>['alpha']);
      final FocusNode focusNode = FocusNode();
      addTearDown(focusNode.dispose);
      final HistoryInputBoxState state = await _pump(
        tester,
        HistoryInputBox(
          model: model,
          placeholder: 'Find',
          focusNode: focusNode,
        ),
      );

      await tester.tap(find.byKey(HistoryInputBox.fieldKey));
      await tester.pump();
      await tester.tap(find.byKey(HistoryInputBox.historyButtonKey));
      await tester.pump();
      expect(state.isDropdownOpen, isTrue);

      focusNode.unfocus();
      await tester.pump();
      expect(state.isDropdownOpen, isFalse);
      expect(find.byKey(HistoryInputBox.dropdownKey), findsNothing);
    });
  });

  group('HistoryInputBox selection and keyboard', () {
    testWidgets(
      'selecting a dropdown entry fills the input and triggers search',
      (WidgetTester tester) async {
        final HistoryInputBoxModel model = _model(<String>[
          'alpha',
          'beta',
          'gamma',
        ]);
        final TextEditingController controller = TextEditingController();
        addTearDown(controller.dispose);
        final List<String> selected = <String>[];
        final HistoryInputBoxState state = await _pump(
          tester,
          HistoryInputBox(
            model: model,
            controller: controller,
            placeholder: 'Find',
            onHistorySelected: selected.add,
          ),
        );

        await tester.enterText(find.byKey(HistoryInputBox.fieldKey), 'typing');
        await tester.pump();
        await tester.tap(find.byKey(HistoryInputBox.historyButtonKey));
        await tester.pump();
        // Newest-first: [typing, gamma, beta, alpha].
        expect(model.getHistory(), <String>[
          'alpha',
          'beta',
          'gamma',
          'typing',
        ]);
        expect(_dropdownTexts(tester), <String>[
          'typing',
          'gamma',
          'beta',
          'alpha',
        ]);

        await tester.tap(find.byKey(HistoryInputBox.entryKey(2))); // beta
        await tester.pump();

        expect(controller.text, 'beta');
        expect(controller.selection, const TextSelection.collapsed(offset: 4));
        expect(model.value, 'beta');
        expect(selected, <String>['beta']);
        expect(state.isDropdownOpen, isFalse);
        expect(find.byKey(HistoryInputBox.dropdownKey), findsNothing);
        // Selecting does not reorder the history (upstream only adds on new text).
        expect(model.getHistory(), <String>[
          'alpha',
          'beta',
          'gamma',
          'typing',
        ]);
      },
    );

    testWidgets(
      'closed-input Up/Down recall history and clear past the newest entry',
      (WidgetTester tester) async {
        final HistoryInputBoxModel model = _model(<String>['1', '2', '3', '4']);
        final TextEditingController controller = TextEditingController();
        addTearDown(controller.dispose);
        final List<String> selected = <String>[];
        await _pump(
          tester,
          HistoryInputBox(
            model: model,
            controller: controller,
            placeholder: 'Find',
            onHistorySelected: selected.add,
          ),
        );

        await tester.tap(find.byKey(HistoryInputBox.fieldKey));
        await tester.pump();

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pump();
        expect(controller.text, '4');
        expect(selected, <String>['4']);

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pump();
        expect(controller.text, '3');
        expect(selected, <String>['4', '3']);

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(controller.text, '4');
        expect(selected, <String>['4', '3', '4']);

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(controller.text, '');
        expect(selected, <String>['4', '3', '4', '']);
        expect(model.value, '');
        expect(model.getHistory(), <String>['1', '2', '3', '4']);
      },
    );

    testWidgets(
      'closed-input Up saves typed text before navigating and Down walks it',
      (WidgetTester tester) async {
        final HistoryInputBoxModel model = _model(<String>['alpha', 'beta']);
        final TextEditingController controller = TextEditingController();
        addTearDown(controller.dispose);
        await _pump(
          tester,
          HistoryInputBox(
            model: model,
            controller: controller,
            placeholder: 'Find',
          ),
        );

        await tester.enterText(find.byKey(HistoryInputBox.fieldKey), 'typed');
        await tester.pump();

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pump();
        expect(model.getHistory(), <String>['alpha', 'beta', 'typed']);
        expect(controller.text, 'beta');

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(controller.text, 'typed');

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(controller.text, '');
        expect(model.getHistory(), <String>['alpha', 'beta', 'typed']);
      },
    );

    testWidgets(
      'dropdown Up/Down moves the highlight, clamps, and Enter selects',
      (WidgetTester tester) async {
        final HistoryInputBoxModel model = _model(<String>[
          'alpha',
          'beta',
          'gamma',
        ]);
        final TextEditingController controller = TextEditingController();
        addTearDown(controller.dispose);
        final List<String> selected = <String>[];
        final List<String> submitted = <String>[];
        final HistoryInputBoxState state = await _pump(
          tester,
          HistoryInputBox(
            model: model,
            controller: controller,
            placeholder: 'Find',
            onHistorySelected: selected.add,
            onSubmitted: submitted.add,
          ),
        );

        await tester.tap(find.byKey(HistoryInputBox.fieldKey));
        await tester.pump();
        await tester.tap(find.byKey(HistoryInputBox.historyButtonKey));
        await tester.pump();
        expect(state.isDropdownOpen, isTrue);
        expect(state.highlightedIndex, 0); // gamma

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(state.highlightedIndex, 1); // beta
        expect(
          _rowColor(tester, 1),
          HistoryInputBoxPalette.vsDark.entrySelectedBackground,
        );
        expect(_rowColor(tester, 0), isNull);

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(state.highlightedIndex, 2); // alpha
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(state.highlightedIndex, 2); // clamped at the oldest entry

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pump();
        expect(state.highlightedIndex, 1);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pump();
        expect(state.highlightedIndex, 0);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pump();
        expect(state.highlightedIndex, 0); // clamped at the newest entry

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown); // -> beta
        await tester.pump();
        expect(state.highlightedIndex, 1);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();

        expect(controller.text, 'beta');
        expect(selected, <String>['beta']);
        // Enter in the open dropdown selects; it does not submit.
        expect(submitted, isEmpty);
        expect(state.isDropdownOpen, isFalse);
        expect(find.byKey(HistoryInputBox.dropdownKey), findsNothing);
        expect(model.getHistory(), <String>['alpha', 'beta', 'gamma']);
      },
    );

    testWidgets(
      'Escape closes the dropdown first, then calls onEscape when closed',
      (WidgetTester tester) async {
        final HistoryInputBoxModel model = _model(<String>['alpha', 'beta']);
        final TextEditingController controller = TextEditingController();
        addTearDown(controller.dispose);
        int escapes = 0;
        final HistoryInputBoxState state = await _pump(
          tester,
          HistoryInputBox(
            model: model,
            controller: controller,
            placeholder: 'Find',
            onEscape: () => escapes++,
          ),
        );

        await tester.enterText(find.byKey(HistoryInputBox.fieldKey), 'alpha');
        await tester.pump();
        await tester.tap(find.byKey(HistoryInputBox.historyButtonKey));
        await tester.pump();
        expect(state.isDropdownOpen, isTrue);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(state.isDropdownOpen, isFalse);
        expect(find.byKey(HistoryInputBox.dropdownKey), findsNothing);
        expect(controller.text, 'alpha');
        expect(escapes, 0);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(escapes, 1);
        expect(controller.text, 'alpha');
      },
    );

    testWidgets('Enter submits, calls onSubmitted and remembers the value', (
      WidgetTester tester,
    ) async {
      final HistoryInputBoxModel model = _model(<String>[]);
      final TextEditingController controller = TextEditingController();
      addTearDown(controller.dispose);
      final List<String> submitted = <String>[];
      await _pump(
        tester,
        HistoryInputBox(
          model: model,
          controller: controller,
          placeholder: 'Find',
          onSubmitted: submitted.add,
        ),
      );

      await tester.enterText(find.byKey(HistoryInputBox.fieldKey), 'needle');
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();

      expect(submitted, <String>['needle']);
      expect(model.getHistory(), <String>['needle']);
    });
  });

  group('HistoryInputBox validation + controller sync', () {
    testWidgets(
      'validation error appears under the input and clears when valid',
      (WidgetTester tester) async {
        final HistoryInputBoxModel model = _model(
          <String>[],
          validator: (String value) => validateFindRegex(value, isRegex: true),
        );
        await _pump(tester, HistoryInputBox(model: model, placeholder: 'Find'));

        await tester.enterText(find.byKey(HistoryInputBox.fieldKey), '[');
        await tester.pump();
        expect(
          find.byKey(HistoryInputBox.validationMessageKey),
          findsOneWidget,
        );
        expect(find.text(model.validationMessage!), findsOneWidget);
        expect(model.isInputValid, isFalse);
        expect(
          tester
              .widget<Text>(find.byKey(HistoryInputBox.validationMessageKey))
              .style
              ?.color,
          HistoryInputBoxPalette.vsDark.validationForeground,
        );

        await tester.enterText(find.byKey(HistoryInputBox.fieldKey), 'a(b)');
        await tester.pump();
        expect(find.byKey(HistoryInputBox.validationMessageKey), findsNothing);
        expect(model.isInputValid, isTrue);
      },
    );

    testWidgets(
      'onChanged updates the model and programmatic controller changes sync it',
      (WidgetTester tester) async {
        final HistoryInputBoxModel model = _model(<String>[]);
        final TextEditingController controller = TextEditingController();
        addTearDown(controller.dispose);
        final List<String> changes = <String>[];
        await _pump(
          tester,
          HistoryInputBox(
            model: model,
            controller: controller,
            placeholder: 'Find',
            onChanged: changes.add,
          ),
        );

        await tester.enterText(find.byKey(HistoryInputBox.fieldKey), 'abc');
        await tester.pump();
        expect(model.value, 'abc');
        expect(changes, <String>['abc']);

        controller.text = 'external';
        await tester.pump();
        expect(model.value, 'external');
      },
    );
  });
}
