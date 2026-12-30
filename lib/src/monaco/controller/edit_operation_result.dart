// Port of the undo-stack push flags of vscode's `EditOperationResult`.
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/common/cursorCommon.ts:404-431` — `EditOperationResult`
//     carries `type`, `commands`, `shouldPushStackElementBefore`,
//     `shouldPushStackElementAfter` and an optional `followUp`.
//   * `src/vs/editor/common/cursor/cursor.ts:354-395`
//     (`CursorsController._executeEditOperation`) is the single consumer:
//     `:361` pushes the model's undo stack element *before* running the
//     command batch when the `Before` flag is set, `:389` pushes *after* the
//     batch when the `After` flag is set — and `:389` sits outside
//     `if (result)`, so the trailing push happens whether or not the commands
//     produced an edit. `:631-632` (`executeCommand`) and `:642-643`
//     (`executeCommands`) are the `false`/`false` producers.
//
// This port carries only the two flags, because the other two halves of the
// upstream result are modelled elsewhere:
//   * `commands` → the `_EditPlan` / `_CursorEditCommand` lists the
//     controller builds itself;
//   * `type` + `shouldPushStackElementBetween`
//     (`cursorTypeEditOperations.ts:1022-1034`) → the controller's
//     `_editGroupType` / `_prepareEditGroup` group-type heuristic.
//
// Passing a result to `MonacoEditorController.applyTextInput` hands the
// push decisions for that one edit to the flags: `null` (the default at every
// existing call site) keeps the port's heuristic, so ordinary behaviour is
// byte-for-byte unchanged until a producer opts in.

/// 1:1: `EditOperationResult` (`cursorCommon.ts:404-431`) narrowed to the
/// undo-stack push flags (`:407-408`, ctor `:419-429`).
class EditOperationResult {
  const EditOperationResult({
    this.shouldPushStackElementBefore = false,
    this.shouldPushStackElementAfter = false,
  });

  /// 1:1: the `false`/`false` pair `Cursor.executeCommand` /
  /// `Cursor.executeCommands` return (`cursor.ts:631-632`, `:642-643`): the
  /// operation asks for no stack push of its own.
  static const EditOperationResult none = EditOperationResult();

  /// `cursor.ts:361` — push the model's stack element *before* the command
  /// batch runs.
  final bool shouldPushStackElementBefore;

  /// `cursor.ts:389` — push the model's stack element *after* the command
  /// batch, whether or not it produced an edit.
  final bool shouldPushStackElementAfter;

  @override
  bool operator ==(Object other) =>
      other is EditOperationResult &&
      other.shouldPushStackElementBefore == shouldPushStackElementBefore &&
      other.shouldPushStackElementAfter == shouldPushStackElementAfter;

  @override
  int get hashCode =>
      Object.hash(shouldPushStackElementBefore, shouldPushStackElementAfter);

  @override
  String toString() =>
      'EditOperationResult(before: $shouldPushStackElementBefore, '
      'after: $shouldPushStackElementAfter)';
}
