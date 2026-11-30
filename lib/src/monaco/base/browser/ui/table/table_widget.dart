// Port of vscode/src/vs/base/browser/ui/table/tableWidget.ts @bfbf12b (372 lines). Translated 1:1. Do not refactor.
//
// Adaptations (no algorithm/control-flow change):
//   - `HTMLElement`, `SplitView`, `List`, hover delegates, `createStyleSheet`
//     and the DOM helpers (`$`, `append`, `clearNode`, `getContentHeight`,
//     `getContentWidth`) are dynamic carriers / injectable hooks so the table
//     can be replayed headlessly against the TypeScript truth harness.
//   - `IListRenderer` / `IListVirtualDelegate` use the ported erased types;
//     `ITableRenderer` stays an opaque carrier (see table.dart).
//   - TS `private static InstanceCount` is exposed as `Table.instanceCount`
//     so the replay test can reset it between cases.
//   - TS private members are public where the replay test needs to observe
//     them (`cachedWidth`, `cachedHeight`, `splitview`, `list`, `disposables`).
// ---------------------------------------------------------------------------

import '../../../common/event.dart' as event show Emitter, Event, eventAny, eventNone;
import '../../../common/lifecycle.dart' show Disposable, DisposableStore, IDisposable;
import '../../../common/scrollable.dart' show ScrollEvent, ScrollbarVisibility;
import '../../../common/sequence.dart' show ISpliceable;
import '../list/list.dart'
    show IListElementRenderDetails, IListRenderer, IListVirtualDelegate;
import './table.dart'
    show
        ITableColumn,
        ITableContextMenuEvent,
        ITableEvent,
        ITableGestureEvent,
        ITableMouseEvent,
        ITableRenderer,
        ITableTouchEvent,
        ITableVirtualDelegate;

/// 1:1: `type TCell = any`.
typedef TCell = dynamic;

/// 1:1: `unthemedListStyles` (imported from listWidget.ts).
const Object tableWidgetUnthemedListStyles = <String, Object?>{
  'name': 'unthemedListStyles',
};

// ---------------------------------------------------------------------------
// DOM carriers and browser/service hooks.
// ---------------------------------------------------------------------------

/// 1:1: the erased `HTMLElement` surface used by this module.
class TableWidgetElement {
  TableWidgetElement(this.selector, [this.id = '']);

  String selector;
  String id;
  final Map<String, Object?> attributes = <String, Object?>{};
  final Map<String, String> style = <String, String>{};
  final List<TableWidgetElement> children = <TableWidgetElement>[];
  TableWidgetElement? parent;
  String textContent = '';

  void appendChild(TableWidgetElement child) {
    children.add(child);
    child.parent = this;
  }

  void clear() {
    for (final TableWidgetElement child in children) {
      child.parent = null;
    }
    children.clear();
    textContent = '';
  }
}

/// 1:1: `$` / `append` / `clearNode` / `getContent*` / `createStyleSheet`.
typedef TableWidgetCreateElement = TableWidgetElement Function(
  String selector, [
  Map<String, Object?>? attributes,
  Object? text,
]);
typedef TableWidgetAppend = Object Function(Object parent, Object child);
typedef TableWidgetClearNode = void Function(Object node);
typedef TableWidgetContentSize = num Function(Object node);
typedef TableWidgetCreateStyleSheet = Object Function(Object node);

TableWidgetCreateElement tableWidgetCreateElement = (
  String selector, [
  Map<String, Object?>? attributes,
  Object? text,
]) {
  final TableWidgetElement el = TableWidgetElement(selector);
  if (attributes != null) {
    attributes.forEach((String k, Object? v) => el.attributes[k] = v);
  }
  if (text != null) el.textContent = text.toString();
  return el;
};

TableWidgetAppend tableWidgetAppend = (Object parent, Object child) {
  (parent as TableWidgetElement).appendChild(child as TableWidgetElement);
  return child;
};

TableWidgetClearNode tableWidgetClearNode = (Object node) =>
    (node as TableWidgetElement).clear();

TableWidgetContentSize tableWidgetGetContentHeight = (Object node) => 0;
TableWidgetContentSize tableWidgetGetContentWidth = (Object node) => 0;

TableWidgetCreateStyleSheet tableWidgetCreateStyleSheet = (Object node) {
  final TableWidgetElement style = TableWidgetElement('style');
  tableWidgetAppend(node, style);
  return style;
};

/// 1:1: hover delegate hooks.
Object Function() tableWidgetGetBaseLayerHoverDelegate = () => Object();
Object Function(String placement) tableWidgetGetDefaultHoverDelegate =
    (String placement) => Object();
IDisposable Function(Object delegate, Object defaultDelegate, Object element, Object tooltip)
    tableWidgetSetupManagedHover = (
  Object delegate,
  Object defaultDelegate,
  Object element,
  Object tooltip,
) =>
    Disposable.none;

/// 1:1: `new Emitter<[number, number]>()`.
Object Function() tableWidgetCreateEmitter = () => event.Emitter<List<Object?>>();

/// 1:1: `new SplitView(...)` / `new List(...)`.
typedef TableWidgetCreateSplitView = Object Function(
  Object domNode,
  Map<String, Object?> options,
);
typedef TableWidgetCreateList = Object Function(
  String user,
  Object domNode,
  Object virtualDelegate,
  List<Object> renderers, [
  Object? options,
]);

TableWidgetCreateSplitView tableWidgetCreateSplitView = (
  Object domNode,
  Map<String, Object?> options,
) =>
    Object();
TableWidgetCreateList tableWidgetCreateList = (
  String user,
  Object domNode,
  Object virtualDelegate,
  List<Object> renderers, [
  Object? options,
]) =>
    Object();

/// 1:1: bookkeeping hooks used by the replay harness to observe
/// `DisposableStore.add` and `dispose`.
typedef TableWidgetDisposableHook = void Function(Object disposable);

TableWidgetDisposableHook tableWidgetRegisterHook = (Object disposable) {};
TableWidgetDisposableHook tableWidgetDisposeHook = (Object disposable) {};

/// 1:1: `DisposableStore.add` on the table's store; records registrations.
class _TableWidgetDisposableStore extends DisposableStore {
  @override
  T add<T extends IDisposable>(T o) {
    final T result = super.add(o);
    tableWidgetRegisterHook(o);
    return result;
  }
}

void _setStyle(Object node, String key, String value) {
  (node as TableWidgetElement).style[key] = value;
}

// ---------------------------------------------------------------------------
// 1:1: RowTemplateData and TableListRenderer<TRow>.
// ---------------------------------------------------------------------------

/// 1:1: `interface RowTemplateData`.
class RowTemplateData {
  RowTemplateData(this.container, this.cellContainers, this.cellTemplateData);

  final Object container;
  final List<TableWidgetElement> cellContainers;
  final List<Object?> cellTemplateData;
}

/// 1:1: `class TableListRenderer<TRow> implements IListRenderer<TRow, RowTemplateData>`.
class TableListRenderer<TRow> implements IListRenderer<TRow, RowTemplateData> {
  TableListRenderer(
    this.columns,
    List<ITableRenderer<TCell, Object?>> renderers,
    this.getColumnSize,
  ) {
    final Map<String, ITableRenderer<TCell, Object?>> rendererMap =
        <String, ITableRenderer<TCell, Object?>>{};
    for (final ITableRenderer<TCell, Object?> r in renderers) {
      rendererMap[(r as dynamic).templateId as String] = r;
    }
    this.renderers = <ITableRenderer<TCell, Object?>>[];

    for (final ITableColumn<TRow, TCell> column in columns) {
      final ITableRenderer<TCell, Object?>? renderer = rendererMap[column.templateId];
      if (renderer == null) {
        throw StateError(
          'Table cell renderer for template id ${column.templateId} not found.',
        );
      }
      this.renderers.add(renderer);
    }
  }

  /// 1:1: `static TemplateId = 'row'`.
  static const String templateIdValue = 'row';

  @override
  String get templateId => templateIdValue;

  final List<ITableColumn<TRow, TCell>> columns;
  late final List<ITableRenderer<TCell, Object?>> renderers;
  final num Function(int) getColumnSize;
  final Set<RowTemplateData> renderedTemplates = <RowTemplateData>{};

  @override
  RowTemplateData renderTemplate(Object container) {
    final Object rowContainer =
        tableWidgetAppend(container, tableWidgetCreateElement('.monaco-table-tr'));
    final List<TableWidgetElement> cellContainers = <TableWidgetElement>[];
    final List<Object?> cellTemplateData = <Object?>[];

    for (int i = 0; i < columns.length; i++) {
      final ITableRenderer<TCell, Object?> renderer = renderers[i];
      final Object cellContainer = tableWidgetAppend(
        rowContainer,
        tableWidgetCreateElement('.monaco-table-td', <String, Object?>{
          'data-col-index': i,
        }),
      );
      _setStyle(cellContainer, 'width', '${getColumnSize(i)}px');
      cellContainers.add(cellContainer as TableWidgetElement);
      cellTemplateData.add((renderer as dynamic).renderTemplate(cellContainer));
    }

    final RowTemplateData result =
        RowTemplateData(container, cellContainers, cellTemplateData);
    renderedTemplates.add(result);
    return result;
  }

  @override
  void renderElement(
    TRow element,
    int index,
    RowTemplateData templateData, [
    IListElementRenderDetails? renderDetails,
  ]) {
    for (int i = 0; i < columns.length; i++) {
      final ITableColumn<TRow, TCell> column = columns[i];
      final TCell cell = column.project(element);
      final ITableRenderer<TCell, Object?> renderer = renderers[i];
      (renderer as dynamic).renderElement(
        cell,
        index,
        templateData.cellTemplateData[i],
        renderDetails,
      );
    }
  }

  @override
  void disposeElement(
    TRow element,
    int index,
    RowTemplateData templateData, [
    IListElementRenderDetails? renderDetails,
  ]) {
    for (int i = 0; i < columns.length; i++) {
      final ITableRenderer<TCell, Object?> renderer = renderers[i];
      if ((renderer as dynamic).disposeElement != null) {
        final ITableColumn<TRow, TCell> column = columns[i];
        final TCell cell = column.project(element);
        (renderer as dynamic).disposeElement(
          cell,
          index,
          templateData.cellTemplateData[i],
          renderDetails,
        );
      }
    }
  }

  @override
  void disposeTemplate(RowTemplateData templateData) {
    for (int i = 0; i < columns.length; i++) {
      final ITableRenderer<TCell, Object?> renderer = renderers[i];
      (renderer as dynamic).disposeTemplate(templateData.cellTemplateData[i]);
    }
    tableWidgetClearNode(templateData.container);
    renderedTemplates.remove(templateData);
  }

  /// 1:1: `layoutColumn(index, size)`.
  void layoutColumn(int index, num size) {
    for (final RowTemplateData template in renderedTemplates) {
      _setStyle(template.cellContainers[index], 'width', '${size}px');
    }
  }
}

// ---------------------------------------------------------------------------
// 1:1: asListVirtualDelegate / ColumnHeader.
// ---------------------------------------------------------------------------

/// 1:1: `function asListVirtualDelegate<TRow>`.
class _TableListVirtualDelegate<TRow> implements IListVirtualDelegate<TRow> {
  _TableListVirtualDelegate(this.delegate);

  final ITableVirtualDelegate<TRow> delegate;

  @override
  num getHeight(TRow row) => delegate.getHeight(row);

  @override
  String getTemplateId(TRow row) => TableListRenderer.templateIdValue;

  @override
  bool hasDynamicHeight(TRow row) => false;

  @override
  num? getDynamicHeight(TRow row) => null;

  @override
  void setDynamicHeight(TRow row, num height) {}
}

IListVirtualDelegate<TRow> asListVirtualDelegate<TRow>(
  ITableVirtualDelegate<TRow> delegate,
) =>
    _TableListVirtualDelegate<TRow>(delegate);

/// 1:1: `class ColumnHeader<TRow, TCell> extends Disposable implements IView`.
class ColumnHeader<TRow, TCell> extends Disposable {
  ColumnHeader(this.column, this.index) {
    final Object emitter = tableWidgetCreateEmitter();
    _onDidLayout = _registerWithHook(emitter as IDisposable);
    element = tableWidgetCreateElement(
      '.monaco-table-th',
      <String, Object?>{'data-col-index': index},
      column.label,
    );
    if (column.tooltip != null) {
      _registerWithHook(tableWidgetSetupManagedHover(
        tableWidgetGetBaseLayerHoverDelegate(),
        tableWidgetGetDefaultHoverDelegate('mouse'),
        element,
        column.tooltip!,
      ));
    }
  }

  late final Object _onDidLayout;

  T _registerWithHook<T extends IDisposable>(T disposable) {
    tableWidgetRegisterHook(disposable);
    return register(disposable);
  }

  @override
  void dispose() {
    tableWidgetDisposeHook(this);
    super.dispose();
  }

  final ITableColumn<TRow, TCell> column;
  final int index;

  late final Object element;

  /// 1:1: `get minimumSize() { return this.column.minimumWidth ?? 120; }`.
  num get minimumSize => column.minimumWidth ?? 120;

  /// 1:1: `get maximumSize()`.
  num get maximumSize => column.maximumWidth ?? double.infinity;

  /// 1:1: `get onDidChange()`.
  event.Event<void> get onDidChange =>
      column.onDidChangeWidthConstraints ?? event.eventNone;

  /// 1:1: `private _onDidLayout = this._register(new Emitter<[number, number]>())`.
  event.Event<List<Object?>> get onDidLayout =>
      (dynamic listener, [dynamic thisArgs, dynamic disposables]) =>
          (_onDidLayout as dynamic).event(listener, thisArgs, disposables);

  /// 1:1: `layout(size: number)`.
  void layout(num size) {
    (_onDidLayout as dynamic).fire(<Object?>[index, size]);
  }
}

// ---------------------------------------------------------------------------
// 1:1: ITableOptions / ITableOptionsUpdate / ITableStyles and Table<TRow>.
// ---------------------------------------------------------------------------

/// 1:1: `export interface ITableOptions<TRow> extends IListOptions<TRow> { }`.
typedef ITableOptions<TRow> = Object;

/// 1:1: `export interface ITableOptionsUpdate extends IListOptionsUpdate { }`.
typedef ITableOptionsUpdate = Object;

/// 1:1: `export interface ITableStyles extends IListStyles { }`.
typedef ITableStyles = Object;

/// 1:1: `export class Table<TRow> implements ISpliceable<TRow>, IDisposable`.
class Table<TRow> implements ISpliceable<TRow>, IDisposable {
  Table(
    String user,
    Object container,
    this.virtualDelegate,
    this.columns,
    List<ITableRenderer<TCell, Object?>> renderers, [
    Object? options,
  ]) : domId = 'table_id_${++instanceCount}' {
    domNode = tableWidgetAppend(
      container,
      tableWidgetCreateElement('.monaco-table.$domId'),
    );

    final List<ColumnHeader<TRow, TCell>> headers = <ColumnHeader<TRow, TCell>>[];
    for (int i = 0; i < columns.length; i++) {
      headers.add(disposables.add(ColumnHeader<TRow, TCell>(columns[i], i)));
    }
    final Map<String, Object?> descriptor = <String, Object?>{
      'size': columns.fold<num>(0, (num a, ITableColumn<TRow, TCell> b) => a + b.weight),
      'views': headers
          .map((ColumnHeader<TRow, TCell> view) => <String, Object?>{
                'size': view.column.weight,
                'view': view,
              })
          .toList(),
    };

    splitview = disposables.add(
      tableWidgetCreateSplitView(domNode, <String, Object?>{
        'orientation': 1,
        'scrollbarVisibility': ScrollbarVisibility.Hidden,
        'getSashOrthogonalSize': () => cachedHeight,
        'descriptor': descriptor,
      }) as IDisposable,
    );

    final Object splitElement = (splitview as dynamic).el;
    _setStyle(splitElement, 'height', '${virtualDelegate.headerRowHeight}px');
    _setStyle(splitElement, 'lineHeight', '${virtualDelegate.headerRowHeight}px');

    final TableListRenderer<TRow> renderer = TableListRenderer<TRow>(
      columns,
      renderers,
      (int i) => (splitview as dynamic).getViewSize(i) as num,
    );
    list = disposables.add(tableWidgetCreateList(
      user,
      domNode,
      asListVirtualDelegate(virtualDelegate),
      <Object>[renderer],
      options,
    ) as IDisposable);

    event.eventAny<List<Object?>>(
      headers.map((ColumnHeader<TRow, TCell> h) => h.onDidLayout).toList(),
    )((dynamic pair) {
      final List<Object?> values = pair as List<Object?>;
      renderer.layoutColumn(values[0] as int, values[1] as num);
    }, null, disposables);

    (splitview as dynamic).onDidSashReset((int index) {
      final num totalWeight =
          columns.fold<num>(0, (num r, ITableColumn<TRow, TCell> c) => r + c.weight);
      final num size = columns[index].weight / totalWeight * cachedWidth;
      (splitview as dynamic).resizeView(index, size);
    }, null, disposables);

    styleElement = tableWidgetCreateStyleSheet(domNode);
    style(tableWidgetUnthemedListStyles);
  }

  /// 1:1: `private static InstanceCount = 0`.
  static int instanceCount = 0;

  final String domId;

  late final Object domNode;
  dynamic splitview;
  dynamic list;
  Object? styleElement;
  final DisposableStore disposables = _TableWidgetDisposableStore();

  num cachedWidth = 0;
  num cachedHeight = 0;

  final ITableVirtualDelegate<TRow> virtualDelegate;
  final List<ITableColumn<TRow, TCell>> columns;

  event.Event<ITableEvent<TRow>> get onDidChangeFocus =>
      (list as dynamic).onDidChangeFocus as event.Event<ITableEvent<TRow>>;

  event.Event<ITableEvent<TRow>> get onDidChangeSelection =>
      (list as dynamic).onDidChangeSelection as event.Event<ITableEvent<TRow>>;

  event.Event<ScrollEvent> get onDidScroll =>
      (list as dynamic).onDidScroll as event.Event<ScrollEvent>;

  event.Event<ITableMouseEvent<TRow>> get onMouseClick =>
      (list as dynamic).onMouseClick as event.Event<ITableMouseEvent<TRow>>;

  event.Event<ITableMouseEvent<TRow>> get onMouseDblClick =>
      (list as dynamic).onMouseDblClick as event.Event<ITableMouseEvent<TRow>>;

  event.Event<ITableMouseEvent<TRow>> get onMouseMiddleClick =>
      (list as dynamic).onMouseMiddleClick as event.Event<ITableMouseEvent<TRow>>;

  event.Event<ITableMouseEvent<TRow>> get onPointer =>
      (list as dynamic).onPointer as event.Event<ITableMouseEvent<TRow>>;

  event.Event<ITableMouseEvent<TRow>> get onMouseUp =>
      (list as dynamic).onMouseUp as event.Event<ITableMouseEvent<TRow>>;

  event.Event<ITableMouseEvent<TRow>> get onMouseDown =>
      (list as dynamic).onMouseDown as event.Event<ITableMouseEvent<TRow>>;

  event.Event<ITableMouseEvent<TRow>> get onMouseOver =>
      (list as dynamic).onMouseOver as event.Event<ITableMouseEvent<TRow>>;

  event.Event<ITableMouseEvent<TRow>> get onMouseMove =>
      (list as dynamic).onMouseMove as event.Event<ITableMouseEvent<TRow>>;

  event.Event<ITableMouseEvent<TRow>> get onMouseOut =>
      (list as dynamic).onMouseOut as event.Event<ITableMouseEvent<TRow>>;

  event.Event<ITableTouchEvent<TRow>> get onTouchStart =>
      (list as dynamic).onTouchStart as event.Event<ITableTouchEvent<TRow>>;

  event.Event<ITableGestureEvent<TRow>> get onTap =>
      (list as dynamic).onTap as event.Event<ITableGestureEvent<TRow>>;

  event.Event<ITableContextMenuEvent<TRow>> get onContextMenu =>
      (list as dynamic).onContextMenu as event.Event<ITableContextMenuEvent<TRow>>;

  event.Event<void> get onDidFocus =>
      (list as dynamic).onDidFocus as event.Event<void>;
  event.Event<void> get onDidBlur =>
      (list as dynamic).onDidBlur as event.Event<void>;

  num get scrollTop => (list as dynamic).scrollTop as num;
  set scrollTop(num value) {
    (list as dynamic).scrollTop = value;
  }

  num get scrollLeft => (list as dynamic).scrollLeft as num;
  set scrollLeft(num value) {
    (list as dynamic).scrollLeft = value;
  }

  num get scrollHeight => (list as dynamic).scrollHeight as num;
  num get renderHeight => (list as dynamic).renderHeight as num;
  event.Event<void> get onDidDispose =>
      (list as dynamic).onDidDispose as event.Event<void>;

  /// 1:1: `getColumnLabels(): string[]`.
  List<String> getColumnLabels() =>
      columns.map((ITableColumn<TRow, TCell> c) => c.label).toList();

  /// 1:1: `resizeColumn(index, percentage)`.
  void resizeColumn(int index, num percentage) {
    final num size = (percentage / 100.0 * cachedWidth).round();
    (splitview as dynamic).resizeView(index, size);
  }

  /// 1:1: `updateOptions(options)`.
  void updateOptions(ITableOptionsUpdate options) {
    (list as dynamic).updateOptions(options);
  }

  @override
  void splice(int start, int deleteCount, [List<TRow>? elements]) {
    (list as dynamic).splice(start, deleteCount, elements ?? <TRow>[]);
  }

  /// 1:1: `rerender()`.
  void rerender() {
    (list as dynamic).rerender();
  }

  /// 1:1: `row(index)`.
  TRow row(int index) => (list as dynamic).element(index) as TRow;

  /// 1:1: `indexOf(element)`.
  int indexOf(TRow element) => (list as dynamic).indexOf(element) as int;

  /// 1:1: `get length()`.
  int get length => (list as dynamic).length as int;

  /// 1:1: `getHTMLElement()`.
  TableWidgetElement getHTMLElement() => domNode as TableWidgetElement;

  /// 1:1: `layout(height?, width?)`.
  void layout([num? height, num? width]) {
    height = height ?? tableWidgetGetContentHeight(domNode);
    width = width ?? tableWidgetGetContentWidth(domNode);

    cachedWidth = width;
    cachedHeight = height;
    (splitview as dynamic).layout(width);

    final num listHeight = height - virtualDelegate.headerRowHeight;
    _setStyle((list as dynamic).getHTMLElement() as TableWidgetElement,
        'height', '${listHeight}px');
    (list as dynamic).layout(listHeight, width);
  }

  /// 1:1: `triggerTypeNavigation()`.
  void triggerTypeNavigation() {
    (list as dynamic).triggerTypeNavigation();
  }

  /// 1:1: `style(styles)`.
  void style(ITableStyles styles) {
    final String css =
        '.monaco-table.$domId > .monaco-split-view2 .monaco-sash.vertical::before {\n'
        '\t\t\ttop: ${virtualDelegate.headerRowHeight + 1}px;\n'
        '\t\t\theight: calc(100% - ${virtualDelegate.headerRowHeight}px);\n'
        '\t\t}';
    (styleElement as dynamic).textContent = css;
    (list as dynamic).style(styles);
  }

  /// 1:1: `domFocus()`.
  void domFocus() {
    (list as dynamic).domFocus();
  }

  /// 1:1: `setAnchor(index)`.
  void setAnchor(int? index) {
    (list as dynamic).setAnchor(index);
  }

  /// 1:1: `getAnchor()`.
  int? getAnchor() => (list as dynamic).getAnchor() as int?;

  /// 1:1: `getSelectedElements()`.
  List<TRow> getSelectedElements() =>
      ((list as dynamic).getSelectedElements() as List<Object?>).cast<TRow>();

  /// 1:1: `setSelection(indexes, browserEvent?)`.
  void setSelection(List<int> indexes, [Object? browserEvent]) {
    (list as dynamic).setSelection(indexes, browserEvent);
  }

  /// 1:1: `getSelection()`.
  List<int> getSelection() =>
      ((list as dynamic).getSelection() as List<Object?>).cast<int>();

  /// 1:1: `setFocus(indexes, browserEvent?)`.
  void setFocus(List<int> indexes, [Object? browserEvent]) {
    (list as dynamic).setFocus(indexes, browserEvent);
  }

  /// 1:1: `focusNext(n = 1, loop = false, browserEvent?)`.
  void focusNext([int n = 1, bool loop = false, Object? browserEvent]) {
    (list as dynamic).focusNext(n, loop, browserEvent);
  }

  /// 1:1: `focusPrevious(n = 1, loop = false, browserEvent?)`.
  void focusPrevious([int n = 1, bool loop = false, Object? browserEvent]) {
    (list as dynamic).focusPrevious(n, loop, browserEvent);
  }

  /// 1:1: `focusNextPage(browserEvent?)`.
  Future<void> focusNextPage([Object? browserEvent]) =>
      (list as dynamic).focusNextPage(browserEvent) as Future<void>;

  /// 1:1: `focusPreviousPage(browserEvent?)`.
  Future<void> focusPreviousPage([Object? browserEvent]) =>
      (list as dynamic).focusPreviousPage(browserEvent) as Future<void>;

  /// 1:1: `focusFirst(browserEvent?)`.
  void focusFirst([Object? browserEvent]) {
    (list as dynamic).focusFirst(browserEvent);
  }

  /// 1:1: `focusLast(browserEvent?)`.
  void focusLast([Object? browserEvent]) {
    (list as dynamic).focusLast(browserEvent);
  }

  /// 1:1: `getFocus()`.
  List<int> getFocus() =>
      ((list as dynamic).getFocus() as List<Object?>).cast<int>();

  /// 1:1: `getFocusedElements()`.
  List<TRow> getFocusedElements() =>
      ((list as dynamic).getFocusedElements() as List<Object?>).cast<TRow>();

  /// 1:1: `getRelativeTop(index)`.
  num? getRelativeTop(int index) => (list as dynamic).getRelativeTop(index) as num?;

  /// 1:1: `reveal(index, relativeTop?)`.
  void reveal(int index, [num? relativeTop]) {
    (list as dynamic).reveal(index, relativeTop);
  }

  @override
  void dispose() {
    disposables.dispose();
  }
}
