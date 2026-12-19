// `SortLinesCommand._COLLATOR = safeIntl.Collator()` (`sortLinesCommand.ts:16`)
// is `new Intl.Collator(undefined, undefined)`: the **host** locale decides the
// collation repertoire (`base/common/date.ts:306-314` catches an invalid
// locale and retries with `undefined`). The port exposes the host locale
// through `sortLinesLocale`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

/// Sorts the whole document ascending with [locale] as the host locale.
List<String> _sorted(String text, {String? locale}) {
  final MonacoEditorController controller = MonacoEditorController(text: text);
  addTearDown(controller.dispose);
  if (locale != null) controller.sortLinesLocale = locale;
  final Selection all = Selection(
    1,
    1,
    controller.model.getLineCount(),
    controller.model.getLineMaxColumn(controller.model.getLineCount()),
  );
  controller.setSelections(<Selection>[all]);
  controller.executeCommand('editor.action.sortLinesAscending');
  return controller.value.split('\n');
}

void main() {
  test('en-US (default) keeps ä next to a', () {
    expect(_sorted('z\nä\na'), <String>['a', 'ä', 'z']);
  });

  test('Swedish host sorts ä after z', () {
    expect(_sorted('z\nä\na', locale: 'sv-SE'), <String>['a', 'z', 'ä']);
  });

  test('unknown locales fall back to the captured en-US tables', () {
    expect(_sorted('z\nä\na', locale: 'zh-CN'), <String>['a', 'ä', 'z']);
  });

  test('descending reverses the locale ordering', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'z\nä\na',
    );
    addTearDown(controller.dispose);
    controller.sortLinesLocale = 'sv-SE';
    controller.setSelections(<Selection>[Selection(1, 1, 3, 2)]);
    controller.executeCommand('editor.action.sortLinesDescending');
    expect(controller.value.split('\n'), <String>['ä', 'z', 'a']);
  });
}
