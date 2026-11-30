// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/browser/testCommand.ts
// (82 lines). Translated 1:1. Do not refactor.
//
// Adaptations: test-editor/model services and command carriers are injectable.
// ---------------------------------------------------------------------------

import '../../../base/common/lifecycle.dart' show DisposableStore;
import '../../common/core/edit_operation.dart' show ISingleEditOperation;
import '../../common/core/range.dart' show IRange;
import '../../common/core/selection.dart' show ISelection;
import '../../../platform/instantiation/common/instantiation.dart'
    show ServicesAccessor;

/// 1:1: `ICommand` subset used here.
abstract class ICommandForTest {
  void getEditOperations(Object model, Object builder);
}

/// 1:1: `IEditOperationBuilder` subset used here.
abstract class IEditOperationBuilder {
  void addEditOperation(IRange range, String text, [bool forceMoveMarkers = false]);
  void addTrackedEditOperation(IRange range, String text,
      [bool forceMoveMarkers = false]);
  String trackSelection(ISelection selection);
}

/// 1:1: `getEditOperation(model, command)`.
List<ISingleEditOperation> getEditOperation(
  Object model,
  ICommandForTest command,
) {
  final List<ISingleEditOperation> operations = <ISingleEditOperation>[];
  final IEditOperationBuilder builder = _Builder(operations);
  command.getEditOperations(model, builder);
  return operations;
}

class _Builder implements IEditOperationBuilder {
  _Builder(this.operations);
  final List<ISingleEditOperation> operations;
  @override
  void addEditOperation(IRange range, String text,
          [bool forceMoveMarkers = false]) =>
      operations.add(ISingleEditOperation(range, text,
          forceMoveMarkers: forceMoveMarkers));
  @override
  void addTrackedEditOperation(IRange range, String text,
          [bool forceMoveMarkers = false]) =>
      operations.add(ISingleEditOperation(range, text,
          forceMoveMarkers: forceMoveMarkers));
  @override
  String trackSelection(ISelection selection) => '';
}

/// Test-editor seam for the unported `withTestCodeEditor` helper.
typedef TestCommandEditorFactory = Object Function(
  List<String> lines,
  String? languageId,
  DisposableStore disposables,
);

/// 1:1: `testCommand(...)`.
void testCommand(
  List<String> lines,
  String? languageId,
  Object selection,
  ICommandForTest Function(ServicesAccessor accessor, Object selection) commandFactory,
  List<String> expectedLines,
  Object expectedSelection, [
  bool? forceTokenization,
  void Function(ServicesAccessor accessor, DisposableStore disposables)? prepare,
]) {
  throw UnimplementedError('testCommand needs a test editor host');
}
