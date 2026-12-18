// `editor.dragAndDrop` (`EditorOption.dragAndDrop`) plumbing.
//
// Upstream registers it as an `EditorBooleanOption` with default `true`
// (`src/vs/editor/common/config/editorOptions.ts:6438`):
//
// ```ts
// dragAndDrop: register(new EditorBooleanOption(
//     EditorOption.dragAndDrop, 'dragAndDrop', true,
//     { description: nls.localize('dragAndDrop', "Controls whether the editor should allow moving selections via drag and drop.") }
// )),
// ```
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/options_registry.dart';

void main() {
  test('defaults to true, like EditorBooleanOption(dragAndDrop, true)', () {
    expect(MonacoEditorOptions.defaults.dragAndDrop, isTrue);
    expect(MonacoEditorOptions().dragAndDrop, isTrue);
  });

  test('optionValue exposes dragAndDrop for the option map', () {
    expect(MonacoEditorOptions.defaults.optionValue('dragAndDrop'), isTrue);
    expect(
      MonacoEditorOptions.defaults
          .copyWith(dragAndDrop: false)
          .optionValue('dragAndDrop'),
      isFalse,
    );
  });

  test('copyWith replaces dragAndDrop and keeps the other options', () {
    final MonacoEditorOptions options = MonacoEditorOptions.defaults.copyWith(
      dragAndDrop: false,
    );
    expect(options.dragAndDrop, isFalse);
    expect(options.copyWith().dragAndDrop, isFalse);
    expect(options.copyWith(dragAndDrop: true).dragAndDrop, isTrue);
    // The copy differs from the source only through this key.
    expect(
      options.copyWith(dragAndDrop: true),
      MonacoEditorOptions.defaults,
    );
  });

  test('== and hashCode include dragAndDrop', () {
    final MonacoEditorOptions standard = MonacoEditorOptions.defaults;
    final MonacoEditorOptions disabled = standard.copyWith(
      dragAndDrop: false,
    );
    final MonacoEditorOptions disabledAgain = MonacoEditorOptions.defaults
        .copyWith(dragAndDrop: false);
    expect(disabled == standard, isFalse);
    expect(disabled, equals(disabledAgain));
    expect(disabled.hashCode, equals(disabledAgain.hashCode));
    expect(disabled.hashCode == standard.hashCode, isFalse);
  });

  test('the option registry records dragAndDrop as implemented', () {
    final MonacoOptionSpec spec = monacoOptionSpecs.singleWhere(
      (MonacoOptionSpec s) => s.key == 'dragAndDrop',
    );
    expect(spec.type, 'boolean');
    expect(spec.defaultValue, isTrue);
    expect(spec.status, MonacoOptionStatus.implemented);
  });
}
