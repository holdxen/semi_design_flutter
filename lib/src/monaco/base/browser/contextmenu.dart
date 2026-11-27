// ---------------------------------------------------------------------------
// Port of vscode/src/vs/base/browser/contextmenu.ts
// (82 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

/// 1:1: `IContextMenuEvent`.
class IContextMenuEvent {
  IContextMenuEvent({
    this.shiftKey,
    this.ctrlKey,
    this.altKey,
    this.metaKey,
  });
  final bool? shiftKey;
  final bool? ctrlKey;
  final bool? altKey;
  final bool? metaKey;
}

/// 1:1: `IContextMenuDelegate` subset used here.
abstract class IContextMenuDelegate {
  Object? get autoSelectItem;
}

/// 1:1: `IContextMenuProvider`.
abstract class IContextMenuProvider {
  void showContextMenu(IContextMenuDelegate delegate);
}

/// Normalizes initial selection consistently for HTML and native context menus.
Object getContextMenuAutoSelectItem(
  IContextMenuDelegate delegate,
  List<Object> actions,
) {
  final Object? selection = delegate.autoSelectItem;
  if (selection is num) {
    final bool isInteger = selection is int ||
        (selection.isFinite && selection == selection.truncateToDouble());
    return isInteger && selection >= 0 && selection < actions.length
        ? selection.toInt()
        : false;
  }
  return selection == true;
}
