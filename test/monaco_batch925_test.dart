// batch925 — replay of tool/ts2dart/_batch925_truth.json, recorded from the
// real `inputBox.ts` methods (stylesForType / classForType / validate /
// isInputValid / getSelection / isSelectionAtEnd / insertAtCursor) and
// `HistoryInputBox` navigation driven by the real `HistoryNavigator`.
//
// The Dart side drives the **real port** and compares every field.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/browser/ui/inputbox/input_box.dart';

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch925_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

InputBox _newInput([IInputOptions? options]) => InputBox(
      null,
      null,
      options: options ?? const IInputOptions(),
      inputElement: InMemoryInputBoxElement(),
    );

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
  });

  group('batch925 inputBox (truth replay)', () {
    test('stylesForType matches truth', () {
      const IInputBoxStyles styles = IInputBoxStyles(
        inputValidationInfoBorder: 'info-border',
        inputValidationInfoBackground: 'info-bg',
        inputValidationInfoForeground: 'info-fg',
        inputValidationWarningBorder: 'warn-border',
        inputValidationWarningBackground: 'warn-bg',
        inputValidationWarningForeground: 'warn-fg',
        inputValidationErrorBorder: 'err-border',
        inputValidationErrorBackground: 'err-bg',
        inputValidationErrorForeground: 'err-fg',
      );
      final InputBox box =
          _newInput(const IInputOptions(inputBoxStyles: styles));
      final Map<String, Object?> expected =
          truth['styles']! as Map<String, Object?>;
      for (final MapEntry<String, Object?> entry in expected.entries) {
        final int type = entry.key == 'info'
            ? MessageType.info
            : entry.key == 'warning'
                ? MessageType.warning
                : MessageType.error;
        final Map<String, Object?> exp = entry.value! as Map<String, Object?>;
        final Map<String, String?> actual = box.stylesForType(type);
        expect(actual['border'], exp['border'], reason: '${entry.key}.border');
        expect(actual['background'], exp['background'],
            reason: '${entry.key}.background');
        expect(actual['foreground'], exp['foreground'],
            reason: '${entry.key}.foreground');
      }
    });

    test('classForType matches truth', () {
      final InputBox box = _newInput();
      final Map<String, Object?> expected =
          truth['classes']! as Map<String, Object?>;
      expect(box.classForType(MessageType.info), expected['info']);
      expect(box.classForType(MessageType.warning), expected['warning']);
      expect(box.classForType(MessageType.error), expected['error']);
    });

    test('validate / isInputValid match truth', () {
      final List<Object?> cases = truth['validationCases']! as List<Object?>;
      final List<String> steps = <String>['', 'ab', 'abc'];
      for (int i = 0; i < cases.length; i++) {
        final Map<String, Object?> c = cases[i]! as Map<String, Object?>;
        final InputBox box = _newInput(IInputOptions(
          validationOptions: IInputValidationOptions(
            validation: (String value) => value.length < 3
                ? const InputBoxMessage('too short', MessageType.error)
                : null,
          ),
        ));
        box.value = steps[i];
        expect(box.validate(), c['validate'], reason: '${c['step']}.validate');
        expect(box.isInputValid(), c['valid'], reason: '${c['step']}.valid');
        expect(box.inputElement.hasAttribute('aria-invalid'), c['aria'],
            reason: '${c['step']}.aria');
      }
    });

    test('selection helpers match truth', () {
      final Map<String, Object?> expected =
          truth['selection']! as Map<String, Object?>;
      final InputBox box = _newInput();
      box.value = 'hello';
      box.inputElement.setSelectionRange(2, 5);
      final InputSelectionRange? selection = box.getSelection();
      expect(selection?.start, expected['start']);
      expect(selection?.end, expected['end']);
      expect(box.isSelectionAtEnd(), expected['atEnd']);
      box.inputElement.setSelectionRange(5, 5);
      expect(box.isSelectionAtEnd(), expected['atEndTrue']);
    });

    test('insertAtCursor matches truth', () {
      final Map<String, Object?> expected =
          truth['inserted']! as Map<String, Object?>;
      final InputBox box = _newInput();
      box.value = 'abcd';
      box.inputElement.setSelectionRange(2, 2);
      box.insertAtCursor('XY');
      expect(box.value, expected['value']);
      expect(box.inputElement.selectionStart, expected['selStart']);
    });

    test('HistoryInputBox navigation matches truth', () {
      final Map<String, Object?> expected =
          truth['historyNav']! as Map<String, Object?>;
      final HistoryInputBox box = HistoryInputBox(
        null,
        null,
        options: const IHistoryInputOptions(),
        inputElement: InMemoryInputBoxElement(),
      );
      // The truth harness seeded the navigator with `add('one'|'two'|'three')`
      // (it did not go through `addToHistory`, whose `getCurrentValue()` has
      // navigation side effects). `prependHistory` below then exercises the
      // public surface.
      box.seedHistoryForTest(const <String>['one', 'two', 'three']);
      expect(box.getHistory(), expected['list']);

      final List<String> nav = <String>[];
      box.value = '';
      box.showPreviousValue();
      nav.add(box.value);
      box.showPreviousValue();
      nav.add(box.value);
      box.showNextValue();
      nav.add(box.value);
      expect(nav, expected['nav']);

      box.prependHistory(<String>['zero']);
      expect(box.getHistory(), truth['afterPrepend']);
      box.dispose();
    });
  });
}
