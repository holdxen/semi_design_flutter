// ---------------------------------------------------------------------------
// Port of vscode/src/vs/platform/quickinput/browser/tree/quickInputTreeFilter.ts
// (46 lines). Translated 1:1. Do not refactor.
//
// Adaptations: tree filter interfaces are file-local carriers; TreeVisibility
// is a const-enum carrier because tree.dart is not ported yet.
// ---------------------------------------------------------------------------

import '../../../../base/common/filters.dart' show IMatch;
import '../../../../base/common/icon_labels.dart'
    show matchesFuzzyIconAware, parseLabelWithIcons;

/// 1:1: `TreeVisibility` (erased enum).
class TreeVisibility {
  const TreeVisibility._();
  static const int Hidden = 0;
  static const int Visible = 1;
  static const int Recurse = 2;
}

/// 1:1: `IQuickTreeItem` subset used here.
abstract class IQuickTreeItem {
  String get label;
  String? get description;
  Object? get children;
}

/// 1:1: `IQuickTreeFilterData`.
class IQuickTreeFilterData {
  IQuickTreeFilterData({this.labelHighlights, this.descriptionHighlights});
  List<IMatch>? labelHighlights;
  List<IMatch>? descriptionHighlights;
}

/// 1:1: `ITreeFilterDataResult<IQuickTreeFilterData>`.
class TreeFilterDataResult {
  TreeFilterDataResult(this.visibility, this.data);
  final int visibility;
  final IQuickTreeFilterData data;
}

/// 1:1: `export class QuickInputTreeFilter`.
class QuickInputTreeFilter {
  String filterValue = '';
  bool matchOnLabel = true;
  bool matchOnDescription = false;

  TreeFilterDataResult filter(IQuickTreeItem element, int parentVisibility) {
    if (filterValue.isEmpty || !(matchOnLabel || matchOnDescription)) {
      return TreeFilterDataResult(
        element.children != null
            ? TreeVisibility.Recurse
            : TreeVisibility.Visible,
        IQuickTreeFilterData(),
      );
    }

    final List<IMatch>? labelHighlights = matchOnLabel
        ? matchesFuzzyIconAware(filterValue, parseLabelWithIcons(element.label))
        : null;
    final List<IMatch>? descriptionHighlights = matchOnDescription
        ? matchesFuzzyIconAware(
            filterValue, parseLabelWithIcons(element.description ?? ''))
        : null;

    final int visibility;
    if (parentVisibility == TreeVisibility.Visible) {
      // Parent is visible because it had matches, so we show all children
      visibility = TreeVisibility.Visible;
    } else if (labelHighlights != null || descriptionHighlights != null) {
      // If we have any highlights, we are visible
      visibility = TreeVisibility.Visible;
    } else {
      // Otherwise, we defer to the children or if no children, we are hidden
      visibility = element.children != null
          ? TreeVisibility.Recurse
          : TreeVisibility.Hidden;
    }

    return TreeFilterDataResult(
      visibility,
      IQuickTreeFilterData(
        labelHighlights: labelHighlights,
        descriptionHighlights: descriptionHighlights,
      ),
    );
  }
}
