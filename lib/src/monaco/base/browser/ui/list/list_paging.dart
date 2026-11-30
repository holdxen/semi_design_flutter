// ---------------------------------------------------------------------------
// Port of vscode/src/vs/base/browser/ui/list/listPaging.ts (304 lines).
// Translated 1:1. Do not refactor.
// Adaptations: pending `List` is an injectable carrier; events are forwarded.
// ---------------------------------------------------------------------------

import '../../../common/lifecycle.dart' show IDisposable;

List<int> _range(int start, [int? end]) {
  final int e = end ?? start;
  final int s = end == null ? 0 : start;
  return List<int>.generate(e - s, (int i) => s + i);
}

/// Erased `List<number>` surface used by `PagedList`.
abstract class PagedListView implements IDisposable {
  int get length;
  set length(int value);
  List<Object> get renderers;
  Map<String, Object?> get options;
  void splice(int start, int deleteCount, List<Object?> items);
  void updateOptions(Map<String, Object?> options);
  Object getHTMLElement();
  void domFocus();
  Object get onDidFocus;
  Object get onDidBlur;
  Object get onDidDispose;
  Object get onMouseClick;
  Object get onMouseDblClick;
  Object get onTap;
  Object get onPointer;
  Object get onDidChangeFocus;
  Object get onDidChangeSelection;
  Object get onContextMenu;
  void setAnchor(int? index);
  int? getAnchor();
  void setFocus(List<int> indexes);
  void focusNext([int? n, bool? loop]);
  void focusPrevious([int? n, bool? loop]);
  Future<void> focusNextPage();
  Future<void> focusPreviousPage();
  void focusLast();
  void focusFirst();
  List<int> getFocus();
  void setSelection(List<int> indexes, [Object? browserEvent]);
  List<int> getSelection();
  num get scrollTop;
  set scrollTop(num value);
  num get scrollLeft;
  set scrollLeft(num value);
  void layout([int? height, int? width]);
  void triggerTypeNavigation();
  void reveal(int index, [num? relativeTop]);
  void style(Object styles);
}

typedef PagedListViewFactory = PagedListView Function(
  String user,
  Object container,
  Object delegate,
  List<Object> renderers,
  Map<String, Object?> options,
);

PagedListViewFactory createPagedListView = (
  String user,
  Object container,
  Object delegate,
  List<Object> renderers,
  Map<String, Object?> options,
) {
  throw UnimplementedError('List implementation is not ported');
};

/// 1:1: `PagedList`.
class PagedList<T> implements IDisposable {
  PagedList(
    String user,
    Object container,
    Object virtualDelegate,
    List<Object> renderers, [
    Map<String, Object?> options = const <String, Object?>{},
  ]) {
    final Map<String, Object?> pagedOptions = <String, Object?>{
      ...options,
      if (options['accessibilityProvider'] != null)
        'accessibilityProvider': options['accessibilityProvider'],
    };
    _list = createPagedListView(
      user,
      container,
      virtualDelegate,
      renderers.map((Object r) => _PagedRenderer<T, Object>(r, () => model)).toList(),
      pagedOptions,
    );
  }

  late final PagedListView _list;
  late dynamic _model;
  final List<Object?> _modelDisposables = <Object?>[];

  dynamic get model => _model;
  set model(dynamic newModel) {
    for (final Object? d in _modelDisposables) {
      if (d is IDisposable) d.dispose();
    }
    _modelDisposables.clear();
    _model = newModel;
    _list.splice(0, _list.length, _range(newModel.length).cast<Object?>());
    final Object? d = newModel.onDidIncrementLength((int newLength) {
      _list.splice(_list.length, 0,
          _range(_list.length, newLength).cast<Object?>());
    });
    if (d != null) _modelDisposables.add(d);
  }

  int get length => _list.length;
  num get scrollTop => _list.scrollTop;
  set scrollTop(num value) => _list.scrollTop = value;
  num get scrollLeft => _list.scrollLeft;
  set scrollLeft(num value) => _list.scrollLeft = value;

  void updateOptions(Map<String, Object?> options) => _list.updateOptions(options);
  Object getHTMLElement() => _list.getHTMLElement();
  void domFocus() => _list.domFocus();
  Object get onDidFocus => _list.onDidFocus;
  Object get onDidBlur => _list.onDidBlur;
  Object get widget => _list;
  Object get onDidDispose => _list.onDidDispose;
  Object get onMouseClick => _list.onMouseClick;
  Object get onMouseDblClick => _list.onMouseDblClick;
  Object get onTap => _list.onTap;
  Object get onPointer => _list.onPointer;
  Object get onDidChangeFocus => _list.onDidChangeFocus;
  Object get onDidChangeSelection => _list.onDidChangeSelection;
  Object get onContextMenu => _list.onContextMenu;

  void setAnchor(int? index) => _list.setAnchor(index);
  int? getAnchor() => _list.getAnchor();
  void setFocus(List<int> indexes) => _list.setFocus(indexes);
  void focusNext([int? n, bool? loop]) => _list.focusNext(n, loop);
  void focusPrevious([int? n, bool? loop]) => _list.focusPrevious(n, loop);
  Future<void> focusNextPage() => _list.focusNextPage();
  Future<void> focusPreviousPage() => _list.focusPreviousPage();
  void focusLast() => _list.focusLast();
  void focusFirst() => _list.focusFirst();
  List<int> getFocus() => _list.getFocus();
  void setSelection(List<int> indexes, [Object? browserEvent]) =>
      _list.setSelection(indexes, browserEvent);
  List<int> getSelection() => _list.getSelection();
  List<T> getSelectedElements() =>
      getSelection().map((int i) => _model.get(i) as T).toList();
  void layout([int? height, int? width]) => _list.layout(height, width);
  void triggerTypeNavigation() => _list.triggerTypeNavigation();
  void reveal(int index, [num? relativeTop]) => _list.reveal(index, relativeTop);
  void style(Object styles) => _list.style(styles);

  @override
  void dispose() {
    _list.dispose();
    for (final Object? d in _modelDisposables) {
      if (d is IDisposable) d.dispose();
    }
    _modelDisposables.clear();
  }
}

class _PagedRenderer<T, TTemplateData> {
  _PagedRenderer(this.renderer, this.modelProvider);
  final Object renderer;
  final dynamic Function() modelProvider;

  String get templateId => (renderer as dynamic).templateId as String;

  Object renderTemplate(Object container) =>
      <String, Object?>{'data': (renderer as dynamic).renderTemplate(container)};

  void renderElement(int index, int _, Map<String, Object?> data,
      [Object? details]) {
    final Object? old = data['disposable'];
    if (old is IDisposable) old.dispose();
    final Object? templateData = data['data'];
    if (templateData == null) return;
    final dynamic model = modelProvider();
    if (model.isResolved(index) as bool) {
      (renderer as dynamic).renderElement(model.get(index), index, templateData, details);
      return;
    }
    final Object? resolved = model.resolve(index);
    data['disposable'] = IDisposable;
    (renderer as dynamic).renderPlaceholder(index, templateData);
    if (resolved is Future) {
      resolved.then((Object? entry) =>
          (renderer as dynamic).renderElement(entry, index, templateData, details));
    }
  }

  void disposeTemplate(Map<String, Object?> data) {
    final Object? d = data['disposable'];
    if (d is IDisposable) d.dispose();
    data['disposable'] = null;
    final Object? templateData = data['data'];
    if (templateData != null) {
      (renderer as dynamic).disposeTemplate(templateData);
      data['data'] = null;
    }
  }
}
