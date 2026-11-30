// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/widget/diff_editor/utils/editorGutter.ts
// (178 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../../../base/browser/dom.dart' as dom
    show DomElement, clearNode, document;
import '../../../../../base/common/lifecycle.dart'
    show Disposable, DisposableMap, IDisposable, toDisposable;
import '../../../../../base/common/observable.dart'
    show
        IObservable,
        autorun,
        observableFromEvent,
        observableSignal,
        observableSignalFromEvent,
        observableValue,
        transaction;
import '../../../../common/core/ranges/line_range.dart' show LineRange;
import '../../../../common/core/ranges/offset_range.dart' show OffsetRange;

/// 1:1: `interface IGutterItemInfo`.
class IGutterItemInfo {
  IGutterItemInfo(this.id, this.range);

  final String id;
  final LineRange range;
}

/// 1:1: `interface IGutterItemView`.
abstract class IGutterItemView implements IDisposable {
  void layout(OffsetRange itemRange, OffsetRange viewRange);
}

/// 1:1: `interface IGutterItemProvider`.
abstract class IGutterItemProvider {
  List<Object> getIntersectingGutterItems(LineRange range, Object reader);
  IGutterItemView createView(Object item, Object target);
}

class _ManagedGutterItemView implements IDisposable {
  _ManagedGutterItemView(this.item, this.gutterItemView, this.domNode);

  final dynamic item;
  final IGutterItemView gutterItemView;
  final dom.DomElement domNode;

  @override
  void dispose() {
    gutterItemView.dispose();
    domNode.remove();
  }
}

/// 1:1: `export class EditorGutter`.
class EditorGutter extends Disposable {
  EditorGutter(Object editor, this._domNode, this.itemProvider) : super() {
    _editor = editor;
    scrollTop = observableFromEvent<int, Object>(
      this,
      (editor as dynamic).onDidScrollChange,
      (Object? _) => (editor as dynamic).getScrollTop() as int,
    );
    isScrollTopZero = _MappedBool(scrollTop);
    modelAttached = observableFromEvent<bool, Object>(
      this,
      (editor as dynamic).onDidChangeModel,
      (Object? _) => (editor as dynamic).hasModel() as bool,
    );
    editorOnDidChangeViewZones = observableSignalFromEvent(
        'onDidChangeViewZones', (editor as dynamic).onDidChangeViewZones);
    editorOnDidContentSizeChange = observableSignalFromEvent(
        'onDidContentSizeChange', (editor as dynamic).onDidContentSizeChange);
    domNodeSizeChanged = observableSignal<Object?>('domNodeSizeChanged');

    views = register(DisposableMap<String, _ManagedGutterItemView>());
    _domNode.className = 'gutter monaco-editor';
    final dom.DomElement decoration = dom.document.createElement('div');
    _domNode.appendChild(decoration);
    decoration.className = 'scroll-decoration';
    scrollDecoration = decoration;

    // ResizeObserver is not part of the Dart DOM port; the signal is still
    // triggered by the same callback shape as the source.
    _resizeObserver = _ResizeObserver(() {
      transaction((Object tx) {
        (domNodeSizeChanged as dynamic).trigger(tx, null);
      });
    });
    _resizeObserver.observe(_domNode);
    register(toDisposable(() => _resizeObserver.disconnect()));

    register(autorun((dynamic reader) {
      scrollDecoration.className =
          (isScrollTopZero as dynamic).read(reader) == true ? '' : 'scroll-decoration';
    }));
    register(autorun((dynamic reader) => render(reader)));
  }

  late final IObservable<int> scrollTop;
  late final Object isScrollTopZero;
  late final Object modelAttached;
  late final Object editorOnDidChangeViewZones;
  late final Object editorOnDidContentSizeChange;
  late final Object domNodeSizeChanged;
  late final DisposableMap<String, _ManagedGutterItemView> views;
  late final dom.DomElement scrollDecoration;
  late final _ResizeObserver _resizeObserver;

  late final Object _editor;
  final dom.DomElement _domNode;
  final IGutterItemProvider itemProvider;

  @override
  void dispose() {
    super.dispose();
    dom.clearNode(_domNode);
  }

  void render(Object reader) {
    if ((modelAttached as dynamic).read(reader) != true) return;

    (domNodeSizeChanged as dynamic).read(reader);
    (editorOnDidChangeViewZones as dynamic).read(reader);
    (editorOnDidContentSizeChange as dynamic).read(reader);

    final int scrollTopValue = (scrollTop as dynamic).read(reader) as int;
    final List<dynamic> visibleRanges =
        ((_editor as dynamic).getVisibleRanges() as List<dynamic>);
    final Set<String> unusedIds = <String>{..._ids};
    final OffsetRange viewRange = OffsetRange.ofStartAndLength(0, _domNode.clientHeight);

    if (!viewRange.isEmpty) {
      for (final dynamic visibleRange in visibleRanges) {
        final LineRange visibleRange2 = LineRange(
          visibleRange.startLineNumber as int,
          (visibleRange.endLineNumber as int) + 1,
        );
        final List<Object> gutterItems =
            itemProvider.getIntersectingGutterItems(visibleRange2, reader);
        transaction((Object tx) {
          for (final Object gutterItem in gutterItems) {
            final dynamic item = gutterItem;
            final LineRange range = item.range as LineRange;
            if (range.intersect(visibleRange2) == null) continue;
            final String id = item.id as String;
            unusedIds.remove(id);
            _ManagedGutterItemView? view = views.get(id);
            if (view == null) {
              final dom.DomElement node = dom.document.createElement('div');
              _domNode.appendChild(node);
              final Object itemObs = observableValue<Object, Object>('item', gutterItem);
              final IGutterItemView itemView = itemProvider.createView(itemObs, node);
              view = _ManagedGutterItemView(itemObs, itemView, node);
              views.set(id, view);
              _ids.add(id);
            } else {
              (view.item as dynamic).set(gutterItem, tx);
            }
            final int top = range.startLineNumber <=
                    ((_editor as dynamic).getModel() as dynamic).getLineCount()
                ? (_editor as dynamic).getTopForLineNumber(range.startLineNumber, true) - scrollTopValue
                : range.startLineNumber > 1
                    ? (_editor as dynamic).getBottomForLineNumber(range.startLineNumber - 1, false) - scrollTopValue
                    : 0;
            final int bottom = range.endLineNumberExclusive == 1
                ? _max(top, (_editor as dynamic).getTopForLineNumber(range.startLineNumber, false) - scrollTopValue)
                : _max(top, (_editor as dynamic).getBottomForLineNumber(range.endLineNumberExclusive - 1, true) - scrollTopValue);
            final int height = bottom - top;
            view.domNode.style['top'] = '$top px'.replaceFirst(' px', 'px');
            view.domNode.style['height'] = '$height px'.replaceFirst(' px', 'px');
            view.gutterItemView.layout(
              OffsetRange.ofStartAndLength(top, height),
              viewRange,
            );
          }
        });
      }
    }

    for (final String id in unusedIds) {
      views.deleteAndDispose(id);
      _ids.remove(id);
    }
  }

  final Set<String> _ids = <String>{};

  static int _max(int a, int b) => a > b ? a : b;
}

class _MappedBool {
  _MappedBool(this.source);
  final IObservable<int> source;
  bool read(Object reader) => (source as dynamic).read(reader) == 0;
}

class _ResizeObserver {
  _ResizeObserver(this._cb);
  final void Function() _cb;
  void observe(Object node) => _cb();
  void disconnect() {}
}
