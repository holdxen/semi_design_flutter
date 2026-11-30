// ---------------------------------------------------------------------------
// Port of vscode/src/vs/platform/quickinput/browser/tree/quickInputDelegate.ts
// (21 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import './quick_input_tree_filter.dart' show IQuickTreeItem;

/// 1:1: `QuickInputTreeRenderer.ID` (renderer not ported yet).
class QuickInputTreeRenderer {
  const QuickInputTreeRenderer._();
  static const String ID = 'quickTreeItem';
}

/// Delegate for QuickInputTree that provides height and template information.
class QuickInputTreeDelegate<T extends IQuickTreeItem> {
  int getHeight(T element) => 22;

  String getTemplateId(T element) => QuickInputTreeRenderer.ID;
}
