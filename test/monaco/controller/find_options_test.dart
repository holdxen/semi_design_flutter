// `editor.find` option object semantics.
//
// Upstream reference (VS Code `bfbf12b35b9`),
// `src/vs/editor/common/config/editorOptions.ts` (`EditorFind`):
//   * defaults: `seedSearchStringFromSelection: 'always'`,
//     `autoFindInSelection: 'never'`, `cursorMoveOnType: true`, `loop: true`;
//     `closeOnResult: false`;
//   * values are `seedSearchStringFromSelection: 'never' | 'always' |
//     'selection'` and `autoFindInSelection: 'never' | 'always' | 'multiline'`
//     (`EditorFind.from` also accepts booleans: `true` maps to `'always'` and
//     `false` to `'never'`).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';

Map<String, Object?> findValue(MonacoFindOptions find) =>
    MonacoEditorOptions(find: find).optionValue('find')! as Map<String, Object?>;

void main() {
  test('find option defaults match EditorFind.defaults', () {
    final MonacoEditorOptions defaults = MonacoEditorOptions();
    final MonacoFindOptions find = defaults.find;
    expect(
      find.seedSearchStringFromSelection,
      MonacoSeedSearchStringFromSelection.always,
    );
    expect(find.autoFindInSelection, MonacoAutoFindInSelection.never);
    expect(find.findOnType, isTrue);
    expect(find.loop, isTrue);
    // `EditorFind.defaults.closeOnResult: false`.
    expect(find.closeOnResult, isFalse);
  });

  test('closeOnResult is modeled, copied and reported', () {
    const MonacoFindOptions find = MonacoFindOptions();
    expect(find.closeOnResult, isFalse);
    expect(find.copyWith(closeOnResult: true).closeOnResult, isTrue);
    // Other fields are preserved.
    expect(find.copyWith(closeOnResult: true).loop, isTrue);
    expect(
      findValue(const MonacoFindOptions(closeOnResult: true))['closeOnResult'],
      isTrue,
    );
    expect(
      const MonacoFindOptions(closeOnResult: true),
      isNot(find),
    );
  });

  test('copyWith keeps and replaces autoFindInSelection', () {
    const MonacoFindOptions find = MonacoFindOptions();
    expect(
      find.copyWith().autoFindInSelection,
      MonacoAutoFindInSelection.never,
    );
    expect(
      find.copyWith(autoFindInSelection: MonacoAutoFindInSelection.multiline)
          .autoFindInSelection,
      MonacoAutoFindInSelection.multiline,
    );
    // Other fields are preserved.
    expect(
      find
          .copyWith(autoFindInSelection: MonacoAutoFindInSelection.always)
          .findOnType,
      isTrue,
    );
  });

  test('optionValue("find") reports the upstream value strings', () {
    final Map<String, Object?> defaults = findValue(const MonacoFindOptions());
    expect(defaults['seedSearchStringFromSelection'], 'always');
    // `EditorFind.defaults.autoFindInSelection`.
    expect(defaults['autoFindInSelection'], 'never');

    final Map<String, Object?> custom = findValue(
      const MonacoFindOptions(
        seedSearchStringFromSelection:
            MonacoSeedSearchStringFromSelection.singleSelection,
        autoFindInSelection: MonacoAutoFindInSelection.multiline,
      ),
    );
    // `'selection'` is the upstream string; the Dart enum member is
    // `singleSelection`.
    expect(custom['seedSearchStringFromSelection'], 'selection');
    expect(custom['autoFindInSelection'], 'multiline');
  });

  test('equality covers autoFindInSelection', () {
    const MonacoFindOptions base = MonacoFindOptions();
    expect(
      base,
      const MonacoFindOptions(autoFindInSelection: MonacoAutoFindInSelection.never),
    );
    expect(
      base ==
          const MonacoFindOptions(
            autoFindInSelection: MonacoAutoFindInSelection.always,
          ),
      isFalse,
    );
  });
}
