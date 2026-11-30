// batch812 replay: textAreaState.test.ts (real ported TextAreaState algorithm)
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/browser/controller/edit_context/text_area/text_area_edit_context_state.dart'
    show TextAreaState;
import 'package:semi_design_flutter/src/monaco/editor/test/browser/controller/text_area_state.test.dart'
    as sut;

void main() {
  final Map<String, Object?> truthData = jsonDecode(
      File('${Directory.current.path}/tool/ts2dart/batch812_truth.json')
          .readAsStringSync()) as Map<String, Object?>;
  final Map<String, Object?> truthByName = <String, Object?>{};
  for (final Object? entry in (truthData['cases'] as List<Object?>)) {
    final List<Object?> pair = entry as List<Object?>;
    final String name = (pair[0] as String).split(' :: ').last;
    truthByName[name] = jsonDecode(pair[1] as String) as Object?;
  }

  // 21 deduce cases: real algorithm output must equal official EXPECTED ITypeData.
  for (final sut.DeduceCase c in sut.deduceCases) {
    test('batch812: ${c.name}', () {
      final Map<String, Object?> truth = truthByName[c.name] as Map<String, Object?>;
      expect(truth['skipped'], isNot(true));
      final List<Object?> actual = sut.computeDeduceResult(c);
      expect(actual, equals(c.expected));
      // truth's deepStrictEqual EXPECTED must match the data-table expected too.
      final List<Object?> asserts = truth['asserts'] as List<Object?>;
      final List<Object?> ds = asserts.first as List<Object?>;
      final Map<String, Object?> official = (ds[2] as Map).cast<String, Object?>();
      expect(c.expected, equals(<Object?>[
            official['text'], official['replacePrevCharCnt'],
            official['replaceNextCharCnt'], official['positionDelta'],
          ]));
    });
  }

  // fromTextArea: real readFromTextArea + collapseSelection.
  test('batch812: fromTextArea', () {
    final Map<String, Object?> truth = truthByName['fromTextArea'] as Map<String, Object?>;
    final sut.MockTextAreaWrapper ta =
        sut.MockTextAreaWrapper('Hello world!', 1, 12);
    final TextAreaState actual = TextAreaState.readFromTextArea(ta, null);
    expect(actual.value, equals('Hello world!'));
    expect(actual.selectionStart, equals(1));
    expect(actual.selectionEnd, equals(12));
    final TextAreaState collapsed = actual.collapseSelection();
    expect(collapsed.value, equals('Hello world!'));
    expect(collapsed.selectionStart, equals(12));
    expect(collapsed.selectionEnd, equals(12));
    final List<Object?> asserts = truth['asserts'] as List<Object?>;
    expect(asserts.length, equals(4));
    // official expected values from the truth strictEqual assertions
    expect((asserts[1] as List<Object?>)[2], equals('Hello world!'));
    expect((asserts[2] as List<Object?>)[2], equals(1));
  });

  // applyToTextArea: real writeToTextArea into the mock wrapper.
  test('batch812: applyToTextArea', () {
    final Map<String, Object?> truth = truthByName['applyToTextArea'] as Map<String, Object?>;
    final sut.MockTextAreaWrapper ta =
        sut.MockTextAreaWrapper('Hello world!', 1, 12);
    TextAreaState('Hi world!', 2, 2, null, null).writeToTextArea('test', ta, false);
    expect(<Object?>[ta.getValue(), ta.getSelectionStart(), ta.getSelectionEnd()],
        equals(<Object?>['Hi world!', 9, 9]));
    TextAreaState('Hi world!', 3, 3, null, null).writeToTextArea('test', ta, false);
    expect(<Object?>[ta.getValue(), ta.getSelectionStart(), ta.getSelectionEnd()],
        equals(<Object?>['Hi world!', 9, 9]));
    TextAreaState('Hi world!', 0, 2, null, null).writeToTextArea('test', ta, true);
    expect(<Object?>[ta.getValue(), ta.getSelectionStart(), ta.getSelectionEnd()],
        equals(<Object?>['Hi world!', 0, 2]));
    expect((truth['asserts'] as List<Object?>).length, equals(9));
  });

  // 3 SimplePagedScreenReaderStrategy cases are skipped in the truth harness.
  for (final String name in <String>['simple', 'multiline', 'page']) {
    test('batch812: Paged/$name (skipped)', () {
      final Map<String, Object?> truth = truthByName[name] as Map<String, Object?>;
      expect(truth['skipped'], isTrue);
    });
  }
}
