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
// The third half, the optional `followUp` (`cursorCommon.ts:414`), *is*
// carried here (wave185, gap G4). Because the port's result has no
// `commands`, the carrier is the callback itself: the controller invokes it
// at `cursor.ts:393-394` — after the `After` push of `:389` and only when the
// edit produced a change — with the post-edit selections
// (`this.getSelections()`), and the callback runs the whole follow-up
// operation (its own pushes *and* its own commands) through the same edit
// seam. Upstream's `EditOperationResult | null` return is therefore spent
// inside the callback: it passes the follow-up's own flags to the nested
// `applyTextInput` call, which recurses into this same `followUp` slot —
// exactly `_executeEditOperation(opResult.followUp(...))` at `cursor.ts:394`.
//
// Passing a result to `MonacoEditorController.applyTextInput` hands the
// push decisions for that one edit to the flags: `null` (the default at every
// existing call site) keeps the port's heuristic, so ordinary behaviour is
// byte-for-byte unchanged until a producer opts in. A result without a
// `followUp` behaves exactly as it did before wave185.

import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

/// 1:1: the `followUp` half of `EditOperationResult`
/// (`cursorCommon.ts:414`, opts `:422`, assignment `:429`).
///
/// Upstream types it `(selections: Selection[]) => EditOperationResult | null`
/// because the follow-up's `commands` travel with the returned result. The
/// port's `EditOperationResult` carries no `commands` (see the file header),
/// so the callback performs the follow-up operation itself — the callback is
/// given the *post-edit* selections exactly like
/// `opResult.followUp(this.getSelections())` (`cursor.ts:394`) and is only
/// ever invoked from `cursor.ts:393`'s slot, i.e. after the edit applied and
/// after `cursor.ts:389`'s push.
typedef EditOperationFollowUp = void Function(
  List<Selection> postEditSelections,
);

/// 1:1: `EditOperationResult` (`cursorCommon.ts:404-431`) narrowed to the
/// undo-stack push flags (`:407-408`, ctor `:419-429`) plus the optional
/// `followUp` (`:414`).
class EditOperationResult {
  const EditOperationResult({
    this.shouldPushStackElementBefore = false,
    this.shouldPushStackElementAfter = false,
    this.followUp,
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

  /// `cursorCommon.ts:414` — the optional follow-up operation
  /// (`cursor.ts:393-394`), null at every producer but
  /// `AutoClosingOpenCharTypeOperation.typeAndAutoCloseWithUndoStop`
  /// (`cursorTypeEditOperations.ts:190-200`).
  final EditOperationFollowUp? followUp;

  @override
  bool operator ==(Object other) =>
      other is EditOperationResult &&
      other.shouldPushStackElementBefore == shouldPushStackElementBefore &&
      other.shouldPushStackElementAfter == shouldPushStackElementAfter &&
      other.followUp == followUp;

  @override
  int get hashCode => Object.hash(
        shouldPushStackElementBefore,
        shouldPushStackElementAfter,
        followUp,
      );

  @override
  String toString() =>
      'EditOperationResult(before: $shouldPushStackElementBefore, '
      'after: $shouldPushStackElementAfter)';
}
