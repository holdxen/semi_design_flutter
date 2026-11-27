// ---------------------------------------------------------------------------
// Port of vscode/src/vs/base/browser/ui/list/list.ts
// (166 lines). Translated 1:1. Type-only module.
// ---------------------------------------------------------------------------

/// 1:1: `NotSelectableGroupId`.
const String NotSelectableGroupId = 'notSelectable';

/// 1:1: `IListVirtualDelegate<T>`.
abstract class IListVirtualDelegate<T> {
  num getHeight(T element);
  String getTemplateId(T element);
  bool hasDynamicHeight(T element) => false;
  num? getDynamicHeight(T element) => null;
  void setDynamicHeight(T element, num height) {}
}

/// 1:1: `IListElementRenderDetails`.
class IListElementRenderDetails {
  IListElementRenderDetails({this.height, this.onScroll});
  final num? height;
  final bool? onScroll;
}

/// 1:1: `IListRenderer<T, TTemplateData>`.
abstract class IListRenderer<T, TTemplateData> {
  String get templateId;
  TTemplateData renderTemplate(Object container);
  void renderElement(T element, int index, TTemplateData templateData,
      [IListElementRenderDetails? details]);
  void disposeElement(T element, int index, TTemplateData templateData,
          [IListElementRenderDetails? details]) {}
  void disposeTemplate(TTemplateData templateData);
}

/// 1:1: `IListEvent<T>`.
class IListEvent<T> {
  IListEvent(this.elements, this.indexes, [this.browserEvent]);
  final List<T> elements;
  final List<int> indexes;
  final Object? browserEvent;
}

/// 1:1: `IListMouseEvent<T>`.
class IListMouseEvent<T> {
  IListMouseEvent(this.browserEvent, this.element, this.index);
  final Object browserEvent;
  final T? element;
  final int? index;
}

/// 1:1: `IIdentityProvider<T>`.
abstract class IIdentityProvider<T> {
  Object getId(T element);
  Object getGroupId(T element) => NotSelectableGroupId;
}

/// 1:1: `ListDragOverEffectType`.
class ListDragOverEffectType {
  const ListDragOverEffectType._();
  static const int Copy = 0;
  static const int Move = 1;
}

/// 1:1: `ListDragOverEffectPosition`.
class ListDragOverEffectPosition {
  const ListDragOverEffectPosition._();
  static const String Over = 'drop-target';
  static const String Before = 'drop-target-before';
  static const String After = 'drop-target-after';
}

/// 1:1: `IListDragOverReaction`.
class IListDragOverReaction {
  const IListDragOverReaction(this.accept, [this.effect, this.feedback]);
  final bool accept;
  final Object? effect;
  final List<int>? feedback;
}

/// 1:1: `ListDragOverReactions`.
class ListDragOverReactions {
  static const IListDragOverReaction reject =
      IListDragOverReaction(false);
  static const IListDragOverReaction accept =
      IListDragOverReaction(true);
}

/// 1:1: `ListError`.
class ListError implements Exception {
  ListError(String user, String message)
      : message = 'ListError [$user] $message';
  final String message;
  @override
  String toString() => message;
}

/// 1:1: `CachedListVirtualDelegate<T>`.
abstract class CachedListVirtualDelegate<T extends Object>
    implements IListVirtualDelegate<T> {
  final Map<T, num> _cache = <T, num>{};

  @override
  num getHeight(T element) => _cache[element] ?? estimateHeight(element);

  num? getCachedHeight(T element) => _cache[element];

  num estimateHeight(T element);

  @override
  void setDynamicHeight(T element, num height) {
    if (height > 0) _cache[element] = height;
  }
}
