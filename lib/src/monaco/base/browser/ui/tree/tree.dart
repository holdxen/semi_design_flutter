// ---------------------------------------------------------------------------
// Port of vscode/src/vs/base/browser/ui/tree/tree.ts (263 lines).
// Translated 1:1. Do not refactor.
// Erased interfaces are carried as local abstract declarations.
// ---------------------------------------------------------------------------

import 'dart:collection' show HashMap;

import '../list/list.dart'
    show ListDragOverEffectPosition, ListDragOverEffectType;

/// 1:1: `TreeVisibility`.
class TreeVisibility {
  const TreeVisibility._();
  static const int Hidden = 0;
  static const int Visible = 1;
  static const int Recurse = 2;
}

/// 1:1: `TreeDragOverBubble`.
class TreeDragOverBubble {
  const TreeDragOverBubble._();
  static const int Down = 0;
  static const int Up = 1;
}

/// 1:1: `ObjectTreeElementCollapseState`.
class ObjectTreeElementCollapseState {
  const ObjectTreeElementCollapseState._();
  static const int Expanded = 0;
  static const int Collapsed = 1;
  static const int PreserveOrExpanded = 2;
  static const int PreserveOrCollapsed = 3;
}

/// 1:1: `TreeMouseEventTarget`.
class TreeMouseEventTarget {
  const TreeMouseEventTarget._();
  static const int Unknown = 0;
  static const int Twistie = 1;
  static const int Element = 2;
  static const int Filter = 3;
}

/// 1:1: `ITreeSorter<T>`.
abstract class ITreeSorter<T> {
  int compare(T a, T other);
}

/// 1:1: `ITreeElement<T>`.
abstract class ITreeElement<T> {
  T get element;
  Iterable<ITreeElement<T>>? get children;
  bool? get collapsible;
  bool? get collapsed;
}

/// 1:1: `IObjectTreeElement<T>`.
abstract class IObjectTreeElement<T> {
  T get element;
  Iterable<IObjectTreeElement<T>>? get children;
  bool? get collapsible;
  Object? get collapsed;
}

/// 1:1: `ITreeNode<T, TFilterData>`.
abstract class ITreeNode<T, TFilterData> {
  T get element;
  List<ITreeNode<T, TFilterData>> get children;
  int get depth;
  int get visibleChildrenCount;
  int get visibleChildIndex;
  int get collapsible;
  bool get collapsed;
}

/// 1:1: `ITreeDragOverReaction` (erased carrier).
class TreeDragOverReaction {
  const TreeDragOverReaction({
    this.accept,
    this.bubble,
    this.autoExpand,
    this.effect,
  });

  final bool? accept;
  final int? bubble;
  final bool? autoExpand;
  final Map<String, Object?>? effect;

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    if (accept != null) out['accept'] = accept;
    if (bubble != null) out['bubble'] = bubble;
    if (effect != null) out['effect'] = effect;
    if (autoExpand != null) out['autoExpand'] = autoExpand;
    return out;
  }
}

/// 1:1: `TreeDragOverReactions`.
class TreeDragOverReactions {
  const TreeDragOverReactions._();

  static TreeDragOverReaction acceptBubbleUp() => TreeDragOverReaction(
        accept: true,
        bubble: TreeDragOverBubble.Up,
      );

  static TreeDragOverReaction acceptBubbleDown([bool autoExpand = false]) =>
      TreeDragOverReaction(
        accept: true,
        bubble: TreeDragOverBubble.Down,
        autoExpand: autoExpand,
      );

  static TreeDragOverReaction acceptCopyBubbleUp() => TreeDragOverReaction(
        accept: true,
        bubble: TreeDragOverBubble.Up,
        effect: <String, Object?>{
          'type': ListDragOverEffectType.Copy,
          'position': ListDragOverEffectPosition.Over,
        },
      );

  static TreeDragOverReaction acceptCopyBubbleDown(
          [bool autoExpand = false]) =>
      TreeDragOverReaction(
        accept: true,
        bubble: TreeDragOverBubble.Down,
        effect: <String, Object?>{
          'type': ListDragOverEffectType.Copy,
          'position': ListDragOverEffectPosition.Over,
        },
        autoExpand: autoExpand,
      );
}

/// 1:1: `TreeError`.
class TreeError implements Exception {
  TreeError(this.user, String message)
      : message = 'TreeError [$user] $message';
  final String user;
  final String message;
  @override
  String toString() => message;
}

/// 1:1: `WeakMapper<K, V>`.
class WeakMapper<K extends Object, V> {
  WeakMapper(this._fn);

  final V Function(K key) _fn;
  final HashMap<K, V> _map = HashMap<K, V>.identity();

  /// 1:1: `map(key)`.
  V map(K key) {
    final V? cached = _map[key];
    if (cached != null) return cached;
    final V created = _fn(key);
    _map[key] = created;
    return created;
  }
}
