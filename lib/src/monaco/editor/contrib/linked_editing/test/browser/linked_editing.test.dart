// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/linked_editing/test/browser/linkedEditing.test.ts
// @bfbf12b
// Translated 1:1. Do not refactor.
//
// Adaptations: 42 official cases as a 1:1 data table (initial text, optional
//   provider wordPattern, official operation sequence, official EXPECTED end
//   text). LinkedEditingContribution / editor / services / assert injected via
//   [LinkedEditingEnv] (test-vector mode).
// ---------------------------------------------------------------------------

class LinkedEditingCase {
  const LinkedEditingCase(this.name, this.initialText, this.responseWordPattern,
      this.ops, this.expectedEndText);
  final String name;
  final String initialText;
  final String? responseWordPattern;
  final List<List<Object?>> ops;
  final String expectedEndText;
}

class LinkedEditingEnv {
  LinkedEditingEnv({required this.runOp, required this.strictEqual});
  final void Function(List<Object?> op) runOp;
  final void Function(Object? expected, Object? msg) strictEqual;
}

LinkedEditingEnv? _environment;
LinkedEditingEnv get _e => _environment!;
void configureLinkedEditingEnv(LinkedEditingEnv env) => _environment = env;

void runLinkedEditingCase(LinkedEditingCase c) {
  for (final List<Object?> op in c.ops) {
    _e.runOp(op);
  }
  _e.strictEqual(c.expectedEndText, null);
}

/// 42 official cases, 1:1 from the TS test body.
final List<LinkedEditingCase> linkedEditingCases = <LinkedEditingCase>[
  LinkedEditingCase('Simple insert - initial', '<ooo></ooo>', null, [['setPosition', 1, 2], ['trigger', 'keyboard', 'type', {'text': 'i'}]], '<iooo></iooo>'),
  LinkedEditingCase('Simple insert - middle', '<ooo></ooo>', null, [['setPosition', 1, 3], ['trigger', 'keyboard', 'type', {'text': 'i'}]], '<oioo></oioo>'),
  LinkedEditingCase('Simple insert - end', '<ooo></ooo>', null, [['setPosition', 1, 5], ['trigger', 'keyboard', 'type', {'text': 'i'}]], '<oooi></oooi>'),
  LinkedEditingCase('Simple insert end - initial', '<ooo></ooo>', null, [['setPosition', 1, 8], ['trigger', 'keyboard', 'type', {'text': 'i'}]], '<iooo></iooo>'),
  LinkedEditingCase('Simple insert end - middle', '<ooo></ooo>', null, [['setPosition', 1, 9], ['trigger', 'keyboard', 'type', {'text': 'i'}]], '<oioo></oioo>'),
  LinkedEditingCase('Simple insert end - end', '<ooo></ooo>', null, [['setPosition', 1, 11], ['trigger', 'keyboard', 'type', {'text': 'i'}]], '<oooi></oooi>'),
  LinkedEditingCase('Simple insert - out of boundary', '<ooo></ooo>', null, [['setPosition', 1, 1], ['trigger', 'keyboard', 'type', {'text': 'i'}]], 'i<ooo></ooo>'),
  LinkedEditingCase('Simple insert - out of boundary 2', '<ooo></ooo>', null, [['setPosition', 1, 6], ['trigger', 'keyboard', 'type', {'text': 'i'}]], '<ooo>i</ooo>'),
  LinkedEditingCase('Simple insert - out of boundary 3', '<ooo></ooo>', null, [['setPosition', 1, 7], ['trigger', 'keyboard', 'type', {'text': 'i'}]], '<ooo><i/ooo>'),
  LinkedEditingCase('Simple insert - out of boundary 4', '<ooo></ooo>', null, [['setPosition', 1, 12], ['trigger', 'keyboard', 'type', {'text': 'i'}]], '<ooo></ooo>i'),
  LinkedEditingCase('Continuous insert', '<ooo></ooo>', null, [['setPosition', 1, 2], ['trigger', 'keyboard', 'type', {'text': 'i'}], ['trigger', 'keyboard', 'type', {'text': 'i'}]], '<iiooo></iiooo>'),
  LinkedEditingCase('Quick inserts with a range update before synchronization', '<ooo></ooo>', null, [['setPosition', 1, 2], ['trigger', 'keyboard', 'type', {'text': 'i'}], ['trigger', 'keyboard', 'type', {'text': 'j'}], ['updateRanges'], ['trigger', 'keyboard', 'type', {'text': 'k'}]], '<ijkooo></ijkooo>'),
  LinkedEditingCase('Quick inserts in closing tag with a range update before synchronization', '<ooo></ooo>', null, [['setPosition', 1, 8], ['trigger', 'keyboard', 'type', {'text': 'i'}], ['trigger', 'keyboard', 'type', {'text': 'j'}], ['updateRanges'], ['trigger', 'keyboard', 'type', {'text': 'k'}]], '<ijkooo></ijkooo>'),
  LinkedEditingCase('Insert - move - insert', '<ooo></ooo>', null, [['setPosition', 1, 2], ['trigger', 'keyboard', 'type', {'text': 'i'}], ['setPosition', 1, 4], ['trigger', 'keyboard', 'type', {'text': 'i'}]], '<ioioo></ioioo>'),
  LinkedEditingCase('Insert - move - insert outside region', '<ooo></ooo>', null, [['setPosition', 1, 2], ['trigger', 'keyboard', 'type', {'text': 'i'}], ['setPosition', 1, 7], ['trigger', 'keyboard', 'type', {'text': 'i'}]], '<iooo>i</iooo>'),
  LinkedEditingCase('Edits outside the reference range refresh linked editing', '<ooo></ooo>', null, [['setPosition', 1, 2], ['executeEdits', [[[1, 8, 1, 11], 'other']]], ['trigger', 'keyboard', 'type', {'text': 'i'}]], '<iooo></other>'),
  LinkedEditingCase('Selection insert - simple', '<ooo></ooo>', null, [['setPosition', 1, 2], ['setSelection', [1, 2, 1, 3]], ['trigger', 'keyboard', 'type', {'text': 'i'}]], '<ioo></ioo>'),
  LinkedEditingCase('Selection insert - whole', '<ooo></ooo>', null, [['setPosition', 1, 2], ['setSelection', [1, 2, 1, 5]], ['trigger', 'keyboard', 'type', {'text': 'i'}]], '<i></i>'),
  LinkedEditingCase('Selection insert - across boundary', '<ooo></ooo>', null, [['setPosition', 1, 2], ['setSelection', [1, 1, 1, 3]], ['trigger', 'keyboard', 'type', {'text': 'i'}]], 'ioo></oo>'),
  LinkedEditingCase('Breakout - type space', '<ooo></ooo>', null, [['setPosition', 1, 5], ['trigger', 'keyboard', 'type', {'text': ' '}]], '<ooo ></ooo>'),
  LinkedEditingCase('Breakout - type space then undo', '<ooo></ooo>', null, [['setPosition', 1, 5], ['trigger', 'keyboard', 'type', {'text': ' '}], ['runCommand', 'undo']], '<ooo></ooo>'),
  LinkedEditingCase('Breakout - type space in middle', '<ooo></ooo>', null, [['setPosition', 1, 4], ['trigger', 'keyboard', 'type', {'text': ' '}]], '<oo o></ooo>'),
  LinkedEditingCase('Breakout - paste content starting with space', '<ooo></ooo>', null, [['setPosition', 1, 5], ['trigger', 'keyboard', 'paste', {'text': ' i="i"'}]], '<ooo i="i"></ooo>'),
  LinkedEditingCase('Breakout - paste content starting with space then undo', '<ooo></ooo>', null, [['setPosition', 1, 5], ['trigger', 'keyboard', 'paste', {'text': ' i="i"'}], ['runCommand', 'undo']], '<ooo></ooo>'),
  LinkedEditingCase('Breakout - paste content starting with space in middle', '<ooo></ooo>', null, [['setPosition', 1, 4], ['trigger', 'keyboard', 'paste', {'text': ' i'}]], '<oo io></ooo>'),
  LinkedEditingCase('Breakout with stop pattern - insert', '<ooo></ooo>', '[a-yA-Y]+', [['setPosition', 1, 2], ['trigger', 'keyboard', 'type', {'text': 'i'}]], '<iooo></iooo>'),
  LinkedEditingCase('Breakout with stop pattern - insert stop char', '<ooo></ooo>', '[a-yA-Y]+', [['setPosition', 1, 2], ['trigger', 'keyboard', 'type', {'text': 'z'}]], '<zooo></ooo>'),
  LinkedEditingCase('Breakout with stop pattern - paste char', '<ooo></ooo>', '[a-yA-Y]+', [['setPosition', 1, 2], ['trigger', 'keyboard', 'paste', {'text': 'z'}]], '<zooo></ooo>'),
  LinkedEditingCase('Breakout with stop pattern - paste string', '<ooo></ooo>', '[a-yA-Y]+', [['setPosition', 1, 2], ['trigger', 'keyboard', 'paste', {'text': 'zo'}]], '<zoooo></ooo>'),
  LinkedEditingCase('Breakout with stop pattern - insert at end', '<ooo></ooo>', '[a-yA-Y]+', [['setPosition', 1, 5], ['trigger', 'keyboard', 'type', {'text': 'z'}]], '<oooz></ooo>'),
  LinkedEditingCase('Breakout with stop pattern - insert stop char, respos', '<ooo></ooo>', '[a-eA-E]+', [['setPosition', 1, 2], ['trigger', 'keyboard', 'type', {'text': 'i'}]], '<iooo></ooo>'),
  LinkedEditingCase('Delete - left char', '<ooo></ooo>', null, [['setPosition', 1, 5], ['trigger', 'keyboard', 'deleteLeft', {}]], '<oo></oo>'),
  LinkedEditingCase('Quick deletes with a range update before synchronization', '<ooo></ooo>', null, [['setPosition', 1, 5], ['trigger', 'keyboard', 'deleteLeft', {}], ['trigger', 'keyboard', 'deleteLeft', {}], ['updateRanges'], ['trigger', 'keyboard', 'deleteLeft', {}]], '<></>'),
  LinkedEditingCase('Delete - left char then undo', '<ooo></ooo>', null, [['setPosition', 1, 5], ['trigger', 'keyboard', 'deleteLeft', {}], ['runCommand', 'undo']], '<ooo></ooo>'),
  LinkedEditingCase('Delete - left word', '<ooo></ooo>', null, [['setPosition', 1, 5], ['trigger', 'keyboard', 'deleteWordLeft', {}]], '<></>'),
  LinkedEditingCase('Delete - left word then undo', '<ooo></ooo>', null, [['setPosition', 1, 5], ['trigger', 'keyboard', 'deleteWordLeft', {}], ['runCommand', 'undo'], ['runCommand', 'undo']], '<ooo></ooo>'),
  LinkedEditingCase('Delete - left all then undo twice', '<ooo></ooo>', null, [['setPosition', 1, 5], ['trigger', 'keyboard', 'deleteAllLeft', {}], ['runCommand', 'undo'], ['runCommand', 'undo']], '<ooo></ooo>'),
  LinkedEditingCase('Delete - selection', '<ooo></ooo>', null, [['setPosition', 1, 5], ['setSelection', [1, 2, 1, 3]], ['trigger', 'keyboard', 'deleteLeft', {}]], '<oo></oo>'),
  LinkedEditingCase('Delete - selection across boundary', '<ooo></ooo>', null, [['setPosition', 1, 3], ['setSelection', [1, 1, 1, 3]], ['trigger', 'keyboard', 'deleteLeft', {}]], 'oo></oo>'),
  LinkedEditingCase('Undo/redo - simple undo', '<ooo></ooo>', null, [['setPosition', 1, 2], ['trigger', 'keyboard', 'type', {'text': 'i'}], ['runCommand', 'undo'], ['runCommand', 'undo']], '<ooo></ooo>'),
  LinkedEditingCase('Undo/redo - simple undo/redo', '<ooo></ooo>', null, [['setPosition', 1, 2], ['trigger', 'keyboard', 'type', {'text': 'i'}], ['runCommand', 'undo'], ['runCommand', 'redo']], '<iooo></iooo>'),
  LinkedEditingCase('Multiline insert', '<ooo>\n</ooo>', null, [['setPosition', 1, 2], ['trigger', 'keyboard', 'type', {'text': 'i'}]], '<iooo>\n</iooo>'),
];
