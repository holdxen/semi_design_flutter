// `editor.selectedTextMatchMode` (`editorOptions.ts:658`,
// `'findOptions' | 'caseSensitive' | 'caseInsensitive'`) drives
// `getSelectionSearchOptions` in `contrib/multicursor/browser/multicursor.ts`
// (:283-291): occurrence selection (Add Selection to Next Find Match, Select
// All Occurrences, Move Selection to Next/Previous Find Match) matches case
// independently of the Find widget unless the mode is `'findOptions'`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

MonacoEditorController _controller({
  required String text,
  required MonacoSelectedTextMatchMode mode,
  String languageId = 'plaintext',
}) {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: languageId,
    options: MonacoEditorOptions(selectedTextMatchMode: mode),
  );
  addTearDown(controller.dispose);
  return controller;
}

List<String> _selectedTexts(MonacoEditorController controller) => <String>[
  for (final Selection selection in controller.selections)
    selection.getRange().isEmptyRange()
        ? ''
        : controller.model.getValueInRange(selection.getRange()),
];

void main() {
  group('option modelling', () {
    test('accepts the upstream strings and defaults to findOptions', () {
      expect(
        MonacoEditorOptions().selectedTextMatchMode,
        MonacoSelectedTextMatchMode.findOptions,
      );
      expect(
        MonacoEditorOptions(selectedTextMatchMode: 'caseSensitive')
            .selectedTextMatchMode,
        MonacoSelectedTextMatchMode.caseSensitive,
      );
      expect(
        MonacoEditorOptions(selectedTextMatchMode: 'caseInsensitive')
            .selectedTextMatchMode,
        MonacoSelectedTextMatchMode.caseInsensitive,
      );
      // Unknown values fall back to the upstream default
      // (`EditorStringEnumOption` validates against the enum).
      expect(
        MonacoEditorOptions(selectedTextMatchMode: 'nonsense')
            .selectedTextMatchMode,
        MonacoSelectedTextMatchMode.findOptions,
      );
    });

    test('round-trips through optionValue, copyWith, == and hashCode', () {
      const MonacoSelectedTextMatchMode mode =
          MonacoSelectedTextMatchMode.caseSensitive;
      final MonacoEditorOptions options = MonacoEditorOptions(
        selectedTextMatchMode: mode,
      );
      expect(options.optionValue('selectedTextMatchMode'), 'caseSensitive');
      expect(
        options.copyWith(selectedTextMatchMode: 'caseInsensitive')
            .selectedTextMatchMode,
        MonacoSelectedTextMatchMode.caseInsensitive,
      );
      final MonacoEditorOptions same = MonacoEditorOptions(
        selectedTextMatchMode: mode,
      );
      expect(same, options);
      expect(same.hashCode, options.hashCode);
    });
  });

  group('occurrence selection', () {
    test('findOptions (default) is case-insensitive by default', () {
      // Upstream `getSelectionSearchOptions` returns the Find widget's
      // `matchCase`/`wholeWord` for `'findOptions'`; `FindReplaceState` starts
      // with both `false`, so the default selection matches every case
      // variant — the behaviour the port had before the option existed.
      final MonacoEditorController controller = _controller(
        text: 'foo Foo FOO bar',
        mode: MonacoSelectedTextMatchMode.findOptions,
      );
      controller.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
      controller.executeCommand('editor.action.selectHighlights');
      expect(_selectedTexts(controller), <String>['foo', 'Foo', 'FOO']);
    });

    test('caseSensitive matches only the same case', () {
      final MonacoEditorController controller = _controller(
        text: 'foo Foo FOO bar',
        mode: MonacoSelectedTextMatchMode.caseSensitive,
      );
      controller.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
      controller.executeCommand('editor.action.selectHighlights');
      expect(_selectedTexts(controller), <String>['foo']);
    });

    test('caseInsensitive matches every case variant', () {
      final MonacoEditorController controller = _controller(
        text: 'foo Foo FOO bar',
        mode: MonacoSelectedTextMatchMode.caseInsensitive,
      );
      controller.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
      controller.executeCommand('editor.action.selectHighlights');
      expect(_selectedTexts(controller), <String>['foo', 'Foo', 'FOO']);
    });

    test('addSelectionToNextFindMatch honours caseSensitive', () {
      final MonacoEditorController controller = _controller(
        text: 'foo Foo foo',
        mode: MonacoSelectedTextMatchMode.caseSensitive,
      );
      controller.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
      controller.executeCommand('editor.action.addSelectionToNextFindMatch');
      // The second occurrence in the document is `Foo`; a case-sensitive
      // session skips it and lands on the third `foo`.
      expect(_selectedTexts(controller), <String>['foo', 'foo']);
      expect(controller.selections.last.startColumn, 9);
    });

    test('moveSelectionToNextFindMatch honours caseInsensitive', () {
      final MonacoEditorController controller = _controller(
        text: 'foo FOO',
        mode: MonacoSelectedTextMatchMode.caseInsensitive,
      );
      controller.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
      controller.executeCommand(
        'editor.action.moveSelectionToNextFindMatch',
      );
      expect(_selectedTexts(controller), <String>['FOO']);
    });
  });
}
