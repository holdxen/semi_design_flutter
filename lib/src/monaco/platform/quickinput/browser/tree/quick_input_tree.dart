// ---------------------------------------------------------------------------
// Port of vscode/src/vs/platform/quickinput/browser/tree/quickInputTree.ts
// (46 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../../base/common/filters.dart' show IMatch;

/// 1:1: `IQuickTreeFilterData`.
class IQuickTreeFilterData {
  IQuickTreeFilterData({this.labelHighlights, this.descriptionHighlights});
  final List<IMatch>? labelHighlights;
  final List<IMatch>? descriptionHighlights;
}

/// 1:1: `getParentNodeState(parentChildren)`.
Object getParentNodeState(List<Object?> parentChildren) {
  bool containsChecks = false;
  bool containsUnchecks = false;
  bool containsMixed = false;

  for (final Object? element in parentChildren) {
    final dynamic item = element == null ? null : (element as dynamic).element;
    switch (item == null ? null : (item as dynamic).checked) {
      case 'mixed':
        containsMixed = true;
        break;
      case true:
        containsChecks = true;
        break;
      default:
        containsUnchecks = true;
        break;
    }
    if (containsChecks && containsUnchecks && containsMixed) {
      break;
    }
  }
  if (containsUnchecks) {
    if (containsMixed) return 'mixed';
    return containsChecks ? 'mixed' : false;
  }
  if (containsMixed) return 'mixed';
  return containsChecks;
}
