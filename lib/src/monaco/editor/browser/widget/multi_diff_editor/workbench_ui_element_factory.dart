// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/widget/multi_diff_editor/workbenchUIElementFactory.ts
// (51 lines). Translated 1:1. Do not refactor.
//
// Adaptations: erased interfaces are file-local carriers.
// ---------------------------------------------------------------------------

import '../../../../base/common/lifecycle.dart' show IDisposable;
import '../../../../base/common/uri.dart' show URI;

/// Which of a multi-diff entry's two file-path labels is being created.
class MultiDiffEditorItemLabelKind {
  const MultiDiffEditorItemLabelKind._();
  static const String Primary = 'primary';
  static const String Secondary = 'secondary';
}

/// 1:1: `IResourceLabelOptions`.
class IResourceLabelOptions {
  IResourceLabelOptions({this.strikethrough});
  final bool? strikethrough;
}

/// 1:1: `IResourceLabel`.
abstract class IResourceLabel implements IDisposable {
  void setUri(URI? uri, [IResourceLabelOptions? options]);
}

/// 1:1: `IWorkbenchUIElementFactory`.
/// Optional methods use no-op defaults, mirroring TS optional members.
class IWorkbenchUIElementFactory {
  IResourceLabel? createResourceLabel(
      Object element, String kind, Object accessoryContainer) => null;
  bool handleHeaderMiddleClick(URI resource) => false;
  void openDiffEditor(URI original, URI modified) {}
  Object? createToolbarActionViewItem(Object action, Object options) => null;
}
