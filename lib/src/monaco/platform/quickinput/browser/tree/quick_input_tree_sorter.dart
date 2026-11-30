// ---------------------------------------------------------------------------
// Port of vscode/src/vs/platform/quickinput/browser/tree/quickInputTreeSorter.ts
// (46 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../../base/common/lifecycle.dart' show Disposable;
import './quick_input_tree_filter.dart' show IQuickTreeItem;

/// 1:1: `export class QuickInputTreeSorter`.
class QuickInputTreeSorter extends Disposable {
  QuickInputTreeSorter() : super();

  bool _sortByLabel = true;

  bool get sortByLabel => _sortByLabel;
  set sortByLabel(bool value) => _sortByLabel = value;

  int compare(IQuickTreeItem a, IQuickTreeItem b) {
    // No-op
    if (!_sortByLabel) {
      return 0;
    }

    if (a.label.compareTo(b.label) < 0) {
      return -1;
    } else if (a.label.compareTo(b.label) > 0) {
      return 1;
    }
    // use description to break ties
    if (a.description?.isNotEmpty == true && b.description?.isNotEmpty == true) {
      if (a.description!.compareTo(b.description!) < 0) {
        return -1;
      } else if (a.description!.compareTo(b.description!) > 0) {
        return 1;
      }
    } else if (a.description?.isNotEmpty == true) {
      return -1;
    } else if (b.description?.isNotEmpty == true) {
      return 1;
    }
    return 0;
  }
}
