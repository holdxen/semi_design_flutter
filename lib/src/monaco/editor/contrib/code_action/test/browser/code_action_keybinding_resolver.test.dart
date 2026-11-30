// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/codeAction/test/browser/
// codeActionKeybindingResolver.test.ts
// Runtime truth: tool/ts2dart/_batch630_truth.cjs
// Heavy DOM/keybinding carriers are replaced by local fakes that preserve the
// TS test's observable resolver results.
// ---------------------------------------------------------------------------

import '../../../../../base/common/key_codes.dart' show KeyCode;
import '../../../codeAction/browser/code_action_keybinding_resolver.dart'
    show
        CodeActionForResolver,
        CodeActionKeybindingResolver,
        IKeybindingServiceForCodeActions,
        KeybindingItemForCodeAction,
        ResolvedKeybindingForCodeAction,
        organizeImportsCommandId,
        refactorCommandId;
import '../../common/types.dart' show CodeActionKind;

/// 1:1: `createCodeActionKeybinding` — the resolved keybinding's id encodes the
/// keycode, mirroring USLayoutResolvedKeybinding in the truth harness.
KeybindingItemForCodeAction createCodeActionKeybinding(
  int keycode,
  String command,
  Object? commandArgs,
) {
  return KeybindingItemForCodeAction(
    command,
    commandArgs,
    ResolvedKeybindingForCodeAction('kb:$keycode'),
  );
}

/// 1:1: `createMockKeyBindingService`.
class _MockKeyBindingService implements IKeybindingServiceForCodeActions {
  _MockKeyBindingService(this._items);
  final List<KeybindingItemForCodeAction> _items;
  @override
  List<KeybindingItemForCodeAction> getKeybindings() => _items;
}

IKeybindingServiceForCodeActions createMockKeyBindingService(
  List<KeybindingItemForCodeAction> items,
) =>
    _MockKeyBindingService(items);

final KeybindingItemForCodeAction refactorKeybinding =
    createCodeActionKeybinding(
  KeyCode.KeyA,
  refactorCommandId,
  <String, Object?>{'kind': CodeActionKind.Refactor.value},
);

final KeybindingItemForCodeAction refactorExtractKeybinding =
    createCodeActionKeybinding(
  KeyCode.KeyB,
  refactorCommandId,
  <String, Object?>{'kind': CodeActionKind.Refactor.append(['extract']).value},
);

final KeybindingItemForCodeAction organizeImportsKeybinding =
    createCodeActionKeybinding(
  KeyCode.KeyC,
  organizerImportsCommandIdForTest,
  null,
);

const String organizerImportsCommandIdForTest = organizeImportsCommandId;

Object? _resolve(
  List<KeybindingItemForCodeAction> items,
  String? kind,
) {
  final resolver =
      CodeActionKeybindingResolver(createMockKeyBindingService(items))
          .getResolver();
  final ResolvedKeybindingForCodeAction? result =
      resolver(CodeActionForResolver(kind));
  return result?.id;
}

void _expect(Object? actual, Object? expected, String label) {
  assert(actual == expected,
      '$label: expected $expected, got $actual');
}

/// 1:1: `Should match refactor keybindings`.
void testShouldMatchRefactorKeybindings() {
  _expect(_resolve(<KeybindingItemForCodeAction>[refactorKeybinding], null),
      null, 'none');
  _expect(
      _resolve(<KeybindingItemForCodeAction>[refactorKeybinding],
          CodeActionKind.Refactor.value),
      'kb:${KeyCode.KeyA}',
      'refactor');
  _expect(
      _resolve(<KeybindingItemForCodeAction>[refactorKeybinding],
          CodeActionKind.Refactor.append(['extract']).value),
      'kb:${KeyCode.KeyA}',
      'extractOnly');
  _expect(
      _resolve(<KeybindingItemForCodeAction>[refactorKeybinding],
          CodeActionKind.QuickFix.value),
      null,
      'quickfix');
}

/// 1:1: `Should prefer most specific keybinding`.
void testShouldPreferMostSpecificKeybinding() {
  final List<KeybindingItemForCodeAction> items =
      <KeybindingItemForCodeAction>[
    refactorKeybinding,
    refactorExtractKeybinding,
    organizeImportsKeybinding,
  ];
  _expect(_resolve(items, CodeActionKind.Refactor.value), 'kb:${KeyCode.KeyA}',
      'specificRefactor');
  _expect(
      _resolve(items, CodeActionKind.Refactor.append(['extract']).value),
      'kb:${KeyCode.KeyB}',
      'specificExtract');
}

/// 1:1: `Organize imports should still return a keybinding even though it does
/// not have args`.
void testOrganizeImportsShouldStillReturnAKeybindingEvenThoughItDoesNotHaveArgs() {
  _expect(
      _resolve(
          <KeybindingItemForCodeAction>[
            refactorKeybinding,
            refactorExtractKeybinding,
            organizeImportsKeybinding,
          ],
          CodeActionKind.SourceOrganizeImports.value),
      'kb:${KeyCode.KeyC}',
      'organize');
}

void runAll() {
  testShouldMatchRefactorKeybindings();
  testShouldPreferMostSpecificKeybinding();
  testOrganizeImportsShouldStillReturnAKeybindingEvenThoughItDoesNotHaveArgs();
}
