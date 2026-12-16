// Command/keybinding metadata for `editor.action.insertFinalNewLine`.
//
// Upstream (`contrib/insertFinalNewLine/browser/insertFinalNewLine.ts`):
//   * action id `editor.action.insertFinalNewLine`,
//     label "Insert Final New Line", precondition `EditorContextKeys.writable`;
//   * no default keybinding (`EditorAction` constructor has no `kbOpts`), so
//     the Dart default keymap must not invent one either.
//
// Behaviour is covered by `test/monaco/controller/insert_final_new_line_test.dart`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';
import 'package:semi_design_flutter/src/monaco/commands/default_keybindings.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding_label.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';

const String _id = 'editor.action.insertFinalNewLine';

ContextKeyService _context({bool readOnly = false}) =>
    ContextKeyService(<String, Object?>{
      'editorTextFocus': true,
      'textInputFocus': true,
      'editorFocus': true,
      'editorReadonly': readOnly,
      'editorReadOnly': readOnly,
      'writable': !readOnly,
    });

void main() {
  test('the controller registers the upstream command id', () {
    final MonacoEditorController controller = MonacoEditorController(text: 'a');
    addTearDown(controller.dispose);
    expect(controller.isCommandRegistered(_id), isTrue);
    expect(controller.registeredCommandIds, contains(_id));
  });

  test('catalog metadata mirrors the upstream label and writable '
      'precondition', () {
    final MonacoCommandMetadata? metadata = MonacoCommandCatalog.builtIn
        .metadataFor(_id);
    expect(metadata, isNotNull);
    expect(metadata!.id, _id);
    expect(metadata.title, isNotEmpty);
    expect(metadata.when, '!editorReadonly');
    expect(metadata.showInQuickAccess, isTrue);
    expect(metadata.aliases, contains('Insert Final New Line'));
    expect(metadata.isAvailable(_context()), isTrue);
    expect(metadata.isAvailable(_context(readOnly: true)), isFalse);
  });

  test('quick command offers it only on a writable model', () {
    final MonacoEditorController writable = MonacoEditorController(text: 'a');
    addTearDown(writable.dispose);
    final Set<String> ids = writable.registeredCommandIds;
    final List<MonacoCommandMetadata> visible =
        MonacoCommandCatalog.availableCommands(
          writable.commandMetadata,
          availableIds: ids,
          context: _context(),
        );
    expect(visible.map((MonacoCommandMetadata m) => m.id), contains(_id));
    final List<MonacoCommandMetadata> readOnlyVisible =
        MonacoCommandCatalog.availableCommands(
          writable.commandMetadata,
          availableIds: ids,
          context: _context(readOnly: true),
        );
    expect(
      readOnlyVisible.map((MonacoCommandMetadata m) => m.id),
      isNot(contains(_id)),
    );

    final MonacoEditorController readOnly = MonacoEditorController(
      text: 'a',
      options: MonacoEditorOptions(readOnly: true),
    );
    addTearDown(readOnly.dispose);
    expect(readOnly.isCommandRegistered(_id), isTrue);
    expect(readOnly.executeCommand(_id), isFalse);
  });

  test('upstream has no default keybinding and the port adds none', () {
    for (final MonacoOperatingSystem os in MonacoOperatingSystem.values) {
      expect(
        defaultMonacoKeybindings(os: os)
            .any((KeybindingRule r) => r.commandId == _id),
        isFalse,
        reason: 'insertFinalNewLine has no default keybinding on $os',
      );
    }
    expect(
      monacoCommandKeybindingLabel(_id, os: MonacoOperatingSystem.linux),
      isNull,
    );
  });
}
