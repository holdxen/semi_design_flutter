// Upstream-derived tests for the `autoIndent` consumers that migrate from
// `_options.autoIndent` to the cached `CursorConfiguration.autoIndent`
// (wave134, MON-F-51).
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/common/cursorCommon.ts:76,144` —
//     `CursorConfiguration.autoIndent = options.get(EditorOption.autoIndent)`
//     (a snapshot field, not a live option read).
//   * `src/vs/editor/common/cursor/cursorTypeOperations.ts:31,46,172-174` —
//     `AutoIndentOperation.getEdits(config, ...)` receives the cursor config
//     and `_isAutoIndentType` requires `config.autoIndent >= Full`.
//   * `src/vs/editor/common/cursor/cursorTypeEditOperations.ts:49,590-628,
//     877,887,905,727,766,792` — `AutoIndentOperation`, `EnterOperation._enter`
//     (`config.autoIndent === None` / `Keep` / `>= Full` / `getEnterAction`),
//     `TabOperation` and `PasteOperation` all read `config.autoIndent`.
//   * `src/vs/editor/contrib/indentation/browser/indentation.ts:391,415` —
//     `AutoIndentOnPaste.update` requires `autoIndent >= Full`; `trigger`
//     reads `editor.getOption(EditorOption.autoIndent)` through the editor
//     configuration and skips `getGoodIndentForLine` /
//     `getInheritIndentForLine` when it is not `Full`
//     (`common/languages/autoIndent.ts`).
//   * `src/vs/editor/contrib/linesOperations/browser/moveLinesCommand.ts` —
//     `shouldAutoIndent` is true only for `autoIndent === Full`.
//   * `src/vs/editor/common/viewModel/viewModelImpl.ts:313-316,528-558` —
//     the cursor configuration is recreated on option / language /
//     language-configuration changes.
//
// The "cached snapshot, not raw options" cases update the snapshot directly
// while leaving `controller.options` untouched. That divergence can only come
// from a test, but it pins the consumer read: a regression back to
// `_options.autoIndent` fails these tests.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/clipboard.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart'
    show MonacoDisposable;
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Future<void> _settle() => Future<void>.delayed(Duration.zero);

Selection _caret(int line, int column) =>
    Selection.collapsed(Position(line, column));

const LanguageConfiguration _decreaseConfig = LanguageConfiguration(
  indentationRules: IndentationRules(
    increaseIndentPattern: r'\{$',
    decreaseIndentPattern: r'^\s*\}',
  ),
);

const LanguageConfiguration _moveLinesConfig = LanguageConfiguration(
  indentationRules: IndentationRules(
    increaseIndentPattern: r'\{$',
    decreaseIndentPattern: r'^\}',
  ),
);

MonacoEditorOptions _options({
  MonacoAutoIndent autoIndent = MonacoAutoIndent.advanced,
  bool overtype = false,
  Map<String, Object?> extraOptions = const <String, Object?>{},
}) => MonacoEditorOptions(
  detectIndentation: false,
  tabSize: 4,
  insertSpaces: true,
  autoIndent: autoIndent,
  overtype: overtype,
  extraOptions: extraOptions,
);

/// Updates the already-read snapshot without touching `controller.options`,
/// simulating a cached snapshot (`config.autoIndent`) that differs from the
/// raw options (`controller.options.autoIndent`).
void _setSnapshotAutoIndent(
  MonacoEditorController controller,
  MonacoAutoIndent autoIndent,
) {
  controller.cursorConfiguration.update(
    options: controller.options.copyWith(autoIndent: autoIndent),
    tabSize: controller.tabSize,
    insertSpaces: controller.insertSpaces,
  );
}

void main() {
  group('CursorConfiguration.autoIndent option refresh', () {
    test('the cached snapshot follows controller.options changes for every '
        'strategy and Enter consumes the refreshed value', () {
      // `EnterOperation._enter`: entry text for `    if (x) {` + Enter.
      final Map<MonacoAutoIndent, String> expected = <MonacoAutoIndent, String>{
        MonacoAutoIndent.none: '    if (x) {\n',
        MonacoAutoIndent.keep: '    if (x) {\n    ',
        MonacoAutoIndent.brackets: '    if (x) {\n        ',
        MonacoAutoIndent.advanced: '    if (x) {\n        ',
        MonacoAutoIndent.full: '    if (x) {\n        ',
      };
      for (final MapEntry<MonacoAutoIndent, String> entry in expected.entries) {
        final MonacoEditorController controller = MonacoEditorController(
          text: '    if (x) {',
          languageId: 'dart',
          options: _options(autoIndent: MonacoAutoIndent.none),
        );
        addTearDown(controller.dispose);
        final CursorConfiguration configuration =
            controller.cursorConfiguration;
        expect(configuration.autoIndent, MonacoAutoIndent.none);

        // `CursorConfiguration.shouldRecreate` rebuilds the snapshot for the
        // autoIndent option change; the same cached object is updated.
        controller.options = controller.options.copyWith(autoIndent: entry.key);
        expect(
          identical(controller.cursorConfiguration, configuration),
          isTrue,
        );
        expect(configuration.autoIndent, entry.key);

        controller.setSelections(<Selection>[_caret(1, 13)]);
        controller.executeCommand('editor.action.insertNewline');
        expect(controller.value, entry.value, reason: '${entry.key}');
      }
    });

    test('a language-configuration refresh preserves the cached autoIndent '
        'and typing uses the refreshed indentationRules', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry();
      final MonacoEditorController controller = MonacoEditorController(
        text: 'if (x) {\n        ',
        languageId: 'custom',
        languageConfigurations: registry,
        options: _options(autoIndent: MonacoAutoIndent.full),
      );
      addTearDown(controller.dispose);
      final CursorConfiguration configuration = controller.cursorConfiguration;
      expect(configuration.autoIndent, MonacoAutoIndent.full);
      expect(configuration.indentationRules, isNull);

      // A higher-priority registration fires the service event;
      // `_handleLanguageConfigurationServiceChanged` calls
      // `CursorConfiguration.refresh()`, which rebuilds the language data
      // from `_snapshot.optionValues` (autoIndent stays `full`).
      final MonacoDisposable registration = registry.register(
        'custom',
        _decreaseConfig,
        10,
      );
      addTearDown(registration);
      expect(configuration.autoIndent, MonacoAutoIndent.full);
      expect(
        configuration.indentationRules,
        same(_decreaseConfig.indentationRules),
      );

      // Typing the closing `}` now outdents through the refreshed rules and
      // the cached autoIndent.
      final String newText = 'if (x) {\n        }';
      controller.setSelections(<Selection>[_caret(2, 9)]);
      controller.applyTextInput(
        newText,
        selectionAnchorOffset: newText.length,
        selectionExtentOffset: newText.length,
      );
      expect(controller.value, 'if (x) {\n    }');
      expect(controller.primarySelection, _caret(2, 6));
    });

    test('a language switch keeps autoIndent in the rebuilt snapshot', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()
            ..register('first', _decreaseConfig)
            ..register('second', const LanguageConfiguration());
      final MonacoEditorController controller = MonacoEditorController(
        text: 'x',
        languageId: 'first',
        languageConfigurations: registry,
        options: _options(autoIndent: MonacoAutoIndent.full),
      );
      addTearDown(controller.dispose);
      final CursorConfiguration configuration = controller.cursorConfiguration;
      expect(configuration.autoIndent, MonacoAutoIndent.full);
      controller.languageId = 'second';
      expect(identical(controller.cursorConfiguration, configuration), isTrue);
      expect(configuration.languageId, 'second');
      expect(configuration.autoIndent, MonacoAutoIndent.full);
    });
  });

  group('typing/indent consumers read the cached snapshot, not raw options', () {
    test('Enter (editor.action.insertNewline)', () {
      // Raw options say `none`; the cached snapshot says `full`.
      final MonacoEditorController controller = MonacoEditorController(
        text: 'if (x) {',
        languageId: 'dart',
        options: _options(autoIndent: MonacoAutoIndent.none),
      );
      addTearDown(controller.dispose);
      _setSnapshotAutoIndent(controller, MonacoAutoIndent.full);
      expect(controller.options.autoIndent, MonacoAutoIndent.none);
      expect(controller.cursorConfiguration.autoIndent, MonacoAutoIndent.full);
      controller.setSelections(<Selection>[_caret(1, 9)]);
      controller.executeCommand('editor.action.insertNewline');
      expect(controller.value, 'if (x) {\n    ');

      // Inverse: raw options say `full`; the cached snapshot says `none`.
      final MonacoEditorController inverse = MonacoEditorController(
        text: 'if (x) {',
        languageId: 'dart',
        options: _options(autoIndent: MonacoAutoIndent.full),
      );
      addTearDown(inverse.dispose);
      _setSnapshotAutoIndent(inverse, MonacoAutoIndent.none);
      expect(inverse.options.autoIndent, MonacoAutoIndent.full);
      expect(inverse.cursorConfiguration.autoIndent, MonacoAutoIndent.none);
      inverse.setSelections(<Selection>[_caret(1, 9)]);
      inverse.executeCommand('editor.action.insertNewline');
      expect(inverse.value, 'if (x) {\n');
    });

    test('typing auto-indent (decreaseIndentPattern outdent)', () {
      // `AutoIndentOperation._isAutoIndentType`: `config.autoIndent < Full`
      // returns undefined. Raw options say `advanced`; snapshot says `full`.
      final MonacoEditorController controller = MonacoEditorController(
        text: 'if (x) {\n        ',
        languageId: 'dart',
        options: _options(autoIndent: MonacoAutoIndent.advanced),
      );
      addTearDown(controller.dispose);
      _setSnapshotAutoIndent(controller, MonacoAutoIndent.full);
      expect(controller.options.autoIndent, MonacoAutoIndent.advanced);
      final String newText = 'if (x) {\n        }';
      controller.setSelections(<Selection>[_caret(2, 9)]);
      controller.applyTextInput(
        newText,
        selectionAnchorOffset: newText.length,
        selectionExtentOffset: newText.length,
      );
      expect(controller.value, 'if (x) {\n    }');
      expect(controller.primarySelection, _caret(2, 6));

      // Inverse: raw options say `full`; snapshot says `advanced`.
      final MonacoEditorController inverse = MonacoEditorController(
        text: 'if (x) {\n        ',
        languageId: 'dart',
        options: _options(autoIndent: MonacoAutoIndent.full),
      );
      addTearDown(inverse.dispose);
      _setSnapshotAutoIndent(inverse, MonacoAutoIndent.advanced);
      expect(inverse.options.autoIndent, MonacoAutoIndent.full);
      inverse.setSelections(<Selection>[_caret(2, 9)]);
      inverse.applyTextInput(
        newText,
        selectionAnchorOffset: newText.length,
        selectionExtentOffset: newText.length,
      );
      // No auto-indent (the snapshot says `advanced`), but the
      // electric-character interceptor still runs
      // (`cursorTypeEditOperations.ts:487-545`, chained after
      // `AutoIndentOperation` in `cursorTypeOperations.ts:165-187`): the
      // typed `}` re-indents to the matching `{` line, which has no leading
      // whitespace, so the 8-space prefix is replaced by `}`. Before wave180
      // the interceptor was unmodeled and the plain insert kept the spaces.
      expect(inverse.value, 'if (x) {\n}');
    });

    test('AutoIndentOnPaste', () async {
      // `AutoIndentOnPaste.update` gate: raw options say `advanced`, so a
      // `_options.autoIndent` read would skip the contribution; the cached
      // snapshot says `full`.
      final MemoryMonacoClipboard clipboard = MemoryMonacoClipboard(
        'bar();\nbaz();',
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'function foo() {\n',
        languageId: 'javascript',
        options: _options(
          autoIndent: MonacoAutoIndent.advanced,
          extraOptions: <String, Object?>{'autoIndentOnPaste': true},
        ),
        clipboard: clipboard,
      );
      addTearDown(controller.dispose);
      _setSnapshotAutoIndent(controller, MonacoAutoIndent.full);
      expect(controller.options.autoIndent, MonacoAutoIndent.advanced);
      expect(controller.cursorConfiguration.autoIndent, MonacoAutoIndent.full);
      controller.setSelections(<Selection>[_caret(2, 1)]);
      expect(
        controller.executeCommand('editor.action.clipboardPasteAction'),
        isTrue,
      );
      await _settle();
      expect(controller.value, 'function foo() {\n    bar();\n    baz();');

      // Inverse: option raw `full` + autoIndentOnPaste on, snapshot `advanced`.
      final MemoryMonacoClipboard inverseClipboard = MemoryMonacoClipboard(
        'bar();\nbaz();',
      );
      final MonacoEditorController inverse = MonacoEditorController(
        text: 'function foo() {\n',
        languageId: 'javascript',
        options: _options(
          autoIndent: MonacoAutoIndent.full,
          extraOptions: <String, Object?>{'autoIndentOnPaste': true},
        ),
        clipboard: inverseClipboard,
      );
      addTearDown(inverse.dispose);
      _setSnapshotAutoIndent(inverse, MonacoAutoIndent.advanced);
      expect(inverse.options.autoIndent, MonacoAutoIndent.full);
      expect(inverse.cursorConfiguration.autoIndent, MonacoAutoIndent.advanced);
      inverse.setSelections(<Selection>[_caret(2, 1)]);
      expect(
        inverse.executeCommand('editor.action.clipboardPasteAction'),
        isTrue,
      );
      await _settle();
      expect(inverse.value, 'function foo() {\nbar();\nbaz();');
    });

    test('MoveLinesCommand auto-indent (moveLinesUpAction)', () {
      // `MoveLinesCommand.shouldAutoIndent`: raw options say `advanced` (no
      // move-lines indentation), snapshot says `full`.
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()..register('custom', _moveLinesConfig);
      final MonacoEditorController controller = MonacoEditorController(
        text: 'class X {\n\tz = 2\n}',
        languageId: 'custom',
        languageConfigurations: registry,
        options: _options(autoIndent: MonacoAutoIndent.advanced),
      );
      addTearDown(controller.dispose);
      _setSnapshotAutoIndent(controller, MonacoAutoIndent.full);
      expect(controller.options.autoIndent, MonacoAutoIndent.advanced);
      controller.setSelections(<Selection>[_caret(2, 1)]);
      controller.executeCommand('editor.action.moveLinesUpAction');
      expect(controller.value, 'z = 2\nclass X {\n}');

      // Inverse: raw options `full`, snapshot `advanced`. Move-lines
      // auto-indentation is off, so no block offset is computed; the port's
      // existing `adjustBlock(offset: 0)` still regenerates leading whitespace
      // for the model options (`\t` -> four spaces with `insertSpaces: true`),
      // but the moved line is not unindented to column 1.
      final LanguageConfigurationRegistry inverseRegistry =
          LanguageConfigurationRegistry()..register('custom', _moveLinesConfig);
      final MonacoEditorController inverse = MonacoEditorController(
        text: 'class X {\n\tz = 2\n}',
        languageId: 'custom',
        languageConfigurations: inverseRegistry,
        options: _options(autoIndent: MonacoAutoIndent.full),
      );
      addTearDown(inverse.dispose);
      _setSnapshotAutoIndent(inverse, MonacoAutoIndent.advanced);
      expect(inverse.options.autoIndent, MonacoAutoIndent.full);
      inverse.setSelections(<Selection>[_caret(2, 1)]);
      inverse.executeCommand('editor.action.moveLinesUpAction');
      expect(inverse.value, '    z = 2\nclass X {\n}');
    });
  });
}
