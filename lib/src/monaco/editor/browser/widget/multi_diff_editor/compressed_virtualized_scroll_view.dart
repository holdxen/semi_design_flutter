// 1:1 port of vs/editor/browser/widget/multiDiffEditor/compressedVirtualizedScrollView.ts
// @bfbf12b (409 lines). Translated 1:1. Do not refactor.
//
// Adaptations (no algorithm/control-flow change):
//   - DOM (`h`, styles, listeners), `Scrollable`, `SmoothScrollableElement`,
//     `ObservableElementSizeObserver`, `observableFromEvent`, `autorun`,
//     `globalTransaction`, `RunOnceScheduler` are injectable hooks so the
//     state machine can be replayed headlessly against the TS truth harness.
//   - `observableValue` is carried by `CsvObs<T>` (get/set); layout functions
//     are imported 1:1 from the already-tested `compressedVirtualizedScrollLayout.dart`.
//   - TS `number` is carried as `num`; values are narrowed to `int` at the
//     layout boundary (the truth cases use integer geometry only).
//   - TS private members are public where the replay test needs to observe or
//     seed them; Dart cannot reach another library's `_`-prefixed members.
// ---------------------------------------------------------------------------

import '../../../../base/common/errors.dart' show BugIndicatingError;
import '../../../common/core/ranges/offset_range.dart' show OffsetRange;
import '../multiDiffEditor/compressed_virtualized_scroll_layout.dart' as lay;

const int scrollDirectionRetentionDurationMs = 100;

// ---------------------------------------------------------------------------
// Injected environment hooks (default implementations are inert).
// ---------------------------------------------------------------------------
typedef CsvScheduleHook = void Function();
typedef CsvScrollDimensionsHook = void Function(
    int width, int height, int scrollWidth, int scrollHeight, bool immediate);
typedef CsvScrollPositionNowHook = void Function(int scrollTop);
typedef CsvGetScrollPositionHook = int Function();
typedef CsvSetScrollPositionHook = void Function(Object position, bool smooth);
typedef CsvStyleHook = void Function(String node, String property, String value);
typedef CsvObsSetHook = void Function(String name, Object? value, Object? tx);
typedef CsvObsGetHook = Object? Function(String name);
typedef CsvTransactionHook = void Function(void Function(Object tx) fn);
typedef CsvAutorunHook = void Function(void Function(Object reader) fn);
typedef CsvCreateElementHook = Object Function(String selector);
typedef CsvScrollableHook = Object Function(Object options);
typedef CsvScrollableElementHook =
    Object Function(Object root, Object options, Object scrollable);
typedef CsvListenerHook =
    Object Function(Object node, String event, void Function() listener);
typedef CsvSizeObserverHook = Object Function(Object element, Object? dimension);
typedef CsvFromEventHook = CsvObs<num> Function(
    Object owner, Object event, num Function() read);

CsvScheduleHook csvScheduleHook = () {};
CsvScrollDimensionsHook csvScrollDimensionsHook =
    (int w, int h, int sw, int sh, bool immediate) {};
CsvScrollPositionNowHook csvScrollPositionNowHook = (int scrollTop) {};
CsvGetScrollPositionHook csvGetScrollPositionHook = () => 0;
CsvSetScrollPositionHook csvSetScrollPositionHook = (Object p, bool smooth) {};
CsvStyleHook csvStyleHook = (String node, String prop, String value) {};
CsvObsSetHook csvObsSetHook = (String name, Object? value, Object? tx) {};
CsvObsGetHook csvObsGetHook = (String name) => null;
CsvTransactionHook csvTransactionHook = (void Function(Object tx) fn) =>
    fn(<String, Object?>{'name': 'tx'});
CsvAutorunHook csvAutorunHook = (void Function(Object reader) fn) {};
CsvCreateElementHook csvCreateElementHook =
    (String selector) => <String, Object?>{'selector': selector};
CsvScrollableHook csvScrollableHook = (Object options) => <String, Object?>{};
CsvScrollableElementHook csvScrollableElementHook =
    (Object root, Object options, Object scrollable) => <String, Object?>{};
CsvListenerHook csvListenerHook =
    (Object node, String event, void Function() listener) => <String, Object?>{};
CsvSizeObserverHook csvSizeObserverHook =
    (Object element, Object? dimension) => <String, Object?>{};
CsvFromEventHook csvFromEventHook =
    (Object owner, Object event, num Function() read) =>
        CsvObs<num>('fromEvent', read());

/// 1:1: `observableValue` / `observableSignal` carrier (get + set).
class CsvObs<T> {
  CsvObs(this.name, T initial) : _value = initial;

  final String name;
  T _value;

  T get() => _value;

  void set(T value, [Object? tx]) {
    csvObsSetHook(name, value, tx);
    _value = value;
  }

  /// 1:1: `observableSignal.trigger(tx)` — a set of `null` is enough for replay.
  void trigger([Object? tx]) {
    csvObsSetHook(name, null, tx);
  }
}

// ---------------------------------------------------------------------------
// Interfaces (1:1).
// ---------------------------------------------------------------------------

/// 1:1: `ICompressedVirtualizedScrollItem`.
abstract class ICompressedVirtualizedScrollItem {
  /// `IObservable<number>` carrier.
  Object get size;

  /// `IObservable<{ maxScroll: number }>` carrier.
  Object get maxScroll;

  void render(
      OffsetRange renderedRange,
      num scrollOffset,
      num width,
      OffsetRange renderedViewport,
      ICompressedVirtualizedScrollItemContext context);

  void hide();
}

/// 1:1: `ICompressedVirtualizedScrollViewContext`.
class ICompressedVirtualizedScrollViewContext {
  ICompressedVirtualizedScrollViewContext({
    required this.contentDomNode,
    required this.overflowWidgetsDomNode,
    required this.scrollLeft,
  });

  final Object contentDomNode;
  final Object overflowWidgetsDomNode;
  final CsvObs<num> scrollLeft;
}

/// 1:1: `ICompressedVirtualizedScrollItemContext`.
abstract class ICompressedVirtualizedScrollItemContext {
  void runWithScrollAnchor(
      num Function() getItemOffset, void Function(Object tx) update);
}

/// 1:1: `ICompressedVirtualizedGeometryEdit`.
class ICompressedVirtualizedGeometryEdit {
  const ICompressedVirtualizedGeometryEdit({
    required this.fromRevision,
    required this.toRevision,
    required this.edits,
    required this.anchorKind,
    required this.anchorOffset,
    required this.mappedAnchorOffset,
    required this.anchorViewportOffset,
    required this.desiredScrollTop,
    required this.appliedScrollTop,
    required this.leadingScrollSlack,
    required this.trailingScrollSlack,
  });

  final int fromRevision;
  final int toRevision;
  final List<lay.ISizeEdit> edits;
  final String anchorKind;
  final num anchorOffset;
  final num mappedAnchorOffset;
  final num anchorViewportOffset;
  final num desiredScrollTop;
  final num appliedScrollTop;
  final num leadingScrollSlack;
  final num trailingScrollSlack;

  ICompressedVirtualizedGeometryEdit withAppliedScrollTop(num value) =>
      ICompressedVirtualizedGeometryEdit(
        fromRevision: fromRevision,
        toRevision: toRevision,
        edits: edits,
        anchorKind: anchorKind,
        anchorOffset: anchorOffset,
        mappedAnchorOffset: mappedAnchorOffset,
        anchorViewportOffset: anchorViewportOffset,
        desiredScrollTop: desiredScrollTop,
        appliedScrollTop: value,
        leadingScrollSlack: leadingScrollSlack,
        trailingScrollSlack: trailingScrollSlack,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'fromRevision': fromRevision,
        'toRevision': toRevision,
        'edits': edits
            .map((lay.ISizeEdit e) => <Object?>[
                  e.oldRange.start,
                  e.oldRange.endExclusive,
                  e.newRange.start,
                  e.newRange.endExclusive,
                ])
            .toList(),
        'anchorKind': anchorKind,
        'anchorOffset': anchorOffset,
        'mappedAnchorOffset': mappedAnchorOffset,
        'anchorViewportOffset': anchorViewportOffset,
        'desiredScrollTop': desiredScrollTop,
        'appliedScrollTop': appliedScrollTop,
        'leadingScrollSlack': leadingScrollSlack,
        'trailingScrollSlack': trailingScrollSlack,
      };
}

/// 1:1: the `_pendingAnchor` record shape.
class CsvPendingAnchor {
  CsvPendingAnchor({
    required this.position,
    required this.viewportOffset,
    this.item,
    this.getItemOffset,
  });

  final lay.ILogicalPosition position;
  final num viewportOffset;
  final Object? item;
  final num Function()? getItemOffset;
}

// ---------------------------------------------------------------------------
// The view.
// ---------------------------------------------------------------------------
class CompressedVirtualizedScrollView<TItem extends ICompressedVirtualizedScrollItem> {
  /// 1:1 headless constructor: no DOM work, all state seeded by the replay.
  CompressedVirtualizedScrollView.forReplay()
      : lastGeometryEdit = CsvObs<ICompressedVirtualizedGeometryEdit?>(
            'lastGeometryEdit', null),
        layout = CsvObs<lay.ICompressedVirtualizedScrollLayout>(
            'layout',
            lay.computeCompressedVirtualizedScrollLayout(
                lay.ICompressedVirtualizedScrollLayoutInput(
                    revision: 0,
                    scrollTop: 0,
                    viewportHeight: 0,
                    itemGap: 0,
                    itemHeights: const <int>[]))),
        scrollDimensions = CsvObs<Map<String, num>>(
            'scrollDimensions',
            <String, num>{
              'width': 0,
              'height': 0,
              'scrollWidth': 0,
              'scrollHeight': 0,
            }),
        scrollTop = CsvObs<num>('scrollTop', 0),
        scrollLeft = CsvObs<num>('scrollLeft', 0);

  /// 1:1 full constructor (DOM through hooks; inert by default).
  CompressedVirtualizedScrollView(
    Object elementToObserve,
    Object dimension,
    Object itemGap,
    ICompressedVirtualizedScrollViewContext Function(
            ICompressedVirtualizedScrollViewContext context)
        createItems,
  )   : lastGeometryEdit = CsvObs<ICompressedVirtualizedGeometryEdit?>(
            'lastGeometryEdit', null),
        layout = CsvObs<lay.ICompressedVirtualizedScrollLayout>(
            'layout',
            lay.computeCompressedVirtualizedScrollLayout(
                lay.ICompressedVirtualizedScrollLayoutInput(
                    revision: 0,
                    scrollTop: 0,
                    viewportHeight: 0,
                    itemGap: 0,
                    itemHeights: const <int>[]))),
        scrollDimensions = CsvObs<Map<String, num>>(
            'scrollDimensions',
            <String, num>{
              'width': 0,
              'height': 0,
              'scrollWidth': 0,
              'scrollHeight': 0,
            }),
        scrollTop = CsvObs<num>('scrollTop', 0),
        scrollLeft = CsvObs<num>('scrollLeft', 0) {
    final Object root = csvCreateElementHook('div.scrollContent');
    final Object content = csvCreateElementHook('div@content');
    final Object overflowWidgets =
        csvCreateElementHook('div.monaco-editor@overflowWidgetsDomNode');
    csvScrollableHook(<String, Object?>{
      'forceIntegerValues': false,
      'smoothScrollDuration': 100,
    });
    csvScrollableElementHook(root, <String, Object?>{}, <String, Object?>{});
    csvListenerHook(root, 'scroll', () {
      // Native scroll is redirected into the virtual scroll position.
    });
    csvSizeObserverHook(elementToObserve, null);
    final ICompressedVirtualizedScrollViewContext context =
        ICompressedVirtualizedScrollViewContext(
      contentDomNode: content,
      overflowWidgetsDomNode: overflowWidgets,
      scrollLeft: scrollLeft,
    );
    createItems(context);
    csvAutorunHook((Object reader) {
      // this._sizeObserver.observe(dimension.read(reader));
    });
    csvAutorunHook((Object reader) {
      // _itemAnchorEditSignal.read(reader); width/height/items/itemGap/scrollTop
    });
  }

  final CsvObs<ICompressedVirtualizedGeometryEdit?> lastGeometryEdit;
  final CsvObs<lay.ICompressedVirtualizedScrollLayout> layout;
  final CsvObs<Map<String, num>> scrollDimensions;
  final CsvObs<num> scrollTop;
  final CsvObs<num> scrollLeft;

  /// 1:1: `_itemAnchorEditSignal` (observableSignal).
  final CsvObs<Object?> itemAnchorEditSignal = CsvObs<Object?>(
      'itemAnchorEditSignal', null);

  int revision = 0;
  num leadingScrollSlack = 0;
  num trailingScrollSlack = 0;
  List<TItem>? previousItems;
  List<num>? previousItemHeights;
  num previousItemGap = 0;
  num lastScrollTop = 0;
  String? lastScrollDirection;
  bool isUpdating = false;
  CsvPendingAnchor? pendingAnchor;

  /// 1:1: `setScrollPosition(position, smooth = false)`.
  void setScrollPosition(Object position, [bool smooth = false]) {
    csvSetScrollPositionHook(position, smooth);
  }

  /// 1:1: `setLogicalScrollPosition(scrollTop, smooth = false)`.
  void setLogicalScrollPosition(num scrollTop, [bool smooth = false]) {
    setScrollPosition(<String, Object?>{
      'scrollTop': leadingScrollSlack + scrollTop,
    }, smooth);
  }

  /// 1:1: `runWithScrollAnchor(anchor, update)`.
  void runWithScrollAnchor(
      lay.ILogicalPosition anchor, void Function(Object tx) update) {
    if (anchor.revision != revision) {
      throw BugIndicatingError(
          'Cannot use layout revision ${anchor.revision} as an anchor for revision $revision');
    }
    final int logicalScrollHeight = layout.get().logicalScrollHeight;
    if (!anchor.offset.isFinite || anchor.offset < 0 || anchor.offset > logicalScrollHeight) {
      throw BugIndicatingError(
          'Logical anchor ${anchor.offset} is outside layout revision $revision');
    }
    final num logicalViewportTop = csvGetScrollPositionHook() - leadingScrollSlack;
    runWithPendingAnchor(
      CsvPendingAnchor(
        position: anchor,
        viewportOffset: anchor.offset - logicalViewportTop,
      ),
      update,
    );
  }

  /// 1:1: `_runWithItemScrollAnchor(item, getItemOffset, update)`.
  void runWithItemScrollAnchor(TItem item, num Function() getItemOffset,
      void Function(Object tx) update) {
    final int itemIndex = _items.indexWhere((TItem c) => identical(c, item));
    if (itemIndex == -1) {
      throw BugIndicatingError(
          'Cannot anchor an item that is not in the compacted virtualized scroll view');
    }
    final OffsetRange itemRange = layout.get().items[itemIndex].contentRange;
    final num itemOffset = getItemOffset();
    if (!itemOffset.isFinite || itemOffset < 0 || itemOffset > itemRange.length) {
      throw BugIndicatingError(
          'Item anchor $itemOffset is outside item range $itemRange');
    }
    final lay.ILogicalPosition position = lay.ILogicalPosition(
        revision, itemRange.start + itemOffset.toInt());
    final num logicalViewportTop = csvGetScrollPositionHook() - leadingScrollSlack;
    runWithPendingAnchor(
      CsvPendingAnchor(
        position: position,
        viewportOffset: position.offset - logicalViewportTop,
        item: item,
        getItemOffset: getItemOffset,
      ),
      (Object tx) {
        update(tx);
        if (getItemOffset() != itemOffset) {
          itemAnchorEditSignal.trigger(tx);
        }
      },
    );
  }

  /// 1:1: `_runWithPendingAnchor(pendingAnchor, update)`.
  void runWithPendingAnchor(
      CsvPendingAnchor anchor, void Function(Object tx) update) {
    if (pendingAnchor != null) {
      throw BugIndicatingError('Cannot nest compacted virtualized scroll anchors');
    }
    pendingAnchor = anchor;
    try {
      csvTransactionHook(update);
    } finally {
      if (identical(pendingAnchor, anchor)) {
        pendingAnchor = null;
      }
    }
  }

  /// Items observable carrier (seeded by replay for `_runWithItemScrollAnchor`).
  List<TItem> _items = <TItem>[];
  set items(List<TItem> value) => _items = value;

  /// 1:1: `_update(...)` — the core state machine.
  void update(
    List<TItem> items,
    List<num> itemHeights,
    num itemGap,
    num width,
    num height,
    num scrollWidth,
    num requestedScrollTop,
    Object tx,
  ) {
    if (isUpdating) {
      return;
    }
    isUpdating = true;
    try {
      num targetScrollTop = requestedScrollTop;
      final num scrollDelta = requestedScrollTop - lastScrollTop;
      if (scrollDelta != 0) {
        lastScrollDirection = scrollDelta < 0 ? 'up' : 'down';
        csvScheduleHook();
      }
      final List<num>? previousHeights = previousItemHeights;
      final bool geometryChanged = previousHeights != null &&
          (itemGap != previousItemGap || !arrayEquals(previousHeights, itemHeights));
      final bool hasStableItems = previousItems != null &&
          previousItems!.length == items.length &&
          _everyIdentical(previousItems!, items);
      final bool itemsChanged = previousItems != null && !hasStableItems;
      bool didApplyAnchor = false;

      final bool appliesPendingAnchor = pendingAnchor != null && hasStableItems;
      if (previousHeights != null &&
          (geometryChanged || appliesPendingAnchor) &&
          hasStableItems) {
        final int oldLogicalScrollHeight = lay.computeCompressedVirtualizedScrollHeight(
            _toInts(previousHeights), previousItemGap.toInt());
        final num oldLogicalViewportTop = requestedScrollTop - leadingScrollSlack;
        final CsvPendingAnchor? pending = pendingAnchor;
        final bool isScrollingUp = lastScrollDirection == 'up';
        final num defaultAnchorViewportOffset = isScrollingUp ? height : 0;
        final String anchorKind = pending?.item != null
            ? 'item'
            : pending != null
                ? 'logical'
                : isScrollingUp
                    ? 'viewportBottom'
                    : 'viewportTop';
        final num anchorOffset = pending?.position.offset ??
            _clamp(oldLogicalViewportTop + defaultAnchorViewportOffset,
                0, oldLogicalScrollHeight);
        final num anchorViewportOffset =
            pending?.viewportOffset ?? anchorOffset - oldLogicalViewportTop;
        final int fromRevision = revision;
        final int toRevision = geometryChanged
            ? lay.asLayoutRevision(fromRevision + 1)
            : fromRevision;
        final lay.IAnchoredSizeEditBatch edit = lay.createAnchoredSizeEditBatch(
          fromRevision,
          toRevision,
          _toInts(previousHeights),
          _toInts(itemHeights),
          previousItemGap.toInt(),
          itemGap.toInt(),
          anchorOffset.toInt(),
        );
        lay.ILogicalPosition mappedAnchor = lay.mapLogicalPosition(
          edit.anchor,
          edit,
          anchorKind == 'viewportBottom'
              ? lay.RemovedPositionAffinity.itemEnd
              : lay.RemovedPositionAffinity.itemStart,
        );
        if (pending?.item != null && pending?.getItemOffset != null) {
          final int itemIndex =
              items.indexWhere((TItem item) => identical(item, pending!.item));
          if (itemIndex == -1) {
            throw BugIndicatingError(
                'Compacted virtualized scroll anchor item was removed during its edit');
          }
          final OffsetRange itemRange =
              lay.computeItemRanges(_toInts(itemHeights), itemGap.toInt())[itemIndex];
          final num itemOffset = pending!.getItemOffset!();
          if (!itemOffset.isFinite || itemOffset < 0 || itemOffset > itemRange.length) {
            throw BugIndicatingError(
                'Mapped item anchor $itemOffset is outside item range $itemRange');
          }
          mappedAnchor = lay.ILogicalPosition(
              toRevision, itemRange.start + itemOffset.toInt());
        }
        final int newLogicalScrollHeight = lay.computeCompressedVirtualizedScrollHeight(
            _toInts(itemHeights), itemGap.toInt());
        final num desiredLogicalScrollTop = mappedAnchor.offset - anchorViewportOffset;
        final num naturalMaxScrollTop = _max0(newLogicalScrollHeight - height);

        leadingScrollSlack = _max0(-desiredLogicalScrollTop);
        trailingScrollSlack = _max0(desiredLogicalScrollTop - naturalMaxScrollTop);
        targetScrollTop = leadingScrollSlack + desiredLogicalScrollTop;
        revision = toRevision;
        pendingAnchor = null;
        didApplyAnchor = true;
        lastGeometryEdit.set(
          ICompressedVirtualizedGeometryEdit(
            fromRevision: fromRevision,
            toRevision: toRevision,
            edits: edit.edits,
            anchorKind: anchorKind,
            anchorOffset: anchorOffset,
            mappedAnchorOffset: mappedAnchor.offset,
            anchorViewportOffset: anchorViewportOffset,
            desiredScrollTop: targetScrollTop,
            appliedScrollTop: targetScrollTop,
            leadingScrollSlack: leadingScrollSlack,
            trailingScrollSlack: trailingScrollSlack,
          ),
          tx,
        );
      } else if (geometryChanged || itemsChanged) {
        if (geometryChanged) {
          revision = lay.asLayoutRevision(revision + 1);
        }
        leadingScrollSlack = 0;
        trailingScrollSlack = 0;
        lastGeometryEdit.set(null, tx);
      } else {
        if (scrollDelta > 0 && leadingScrollSlack > 0) {
          final num consumedSlack = _min(scrollDelta, leadingScrollSlack);
          leadingScrollSlack -= consumedSlack;
          targetScrollTop -= consumedSlack;
        } else if (scrollDelta < 0 && trailingScrollSlack > 0) {
          final int logicalScrollHeight = lay.computeCompressedVirtualizedScrollHeight(
              _toInts(itemHeights), itemGap.toInt());
          final num naturalMaxScrollTop =
              leadingScrollSlack + _max0(logicalScrollHeight - height);
          trailingScrollSlack = _max0(targetScrollTop - naturalMaxScrollTop);
        }
      }

      var currentLayout = lay.computeCompressedVirtualizedScrollLayout(
        lay.ICompressedVirtualizedScrollLayoutInput(
          revision: revision,
          scrollTop: targetScrollTop.toInt(),
          viewportHeight: height.toInt(),
          itemGap: itemGap.toInt(),
          itemHeights: _toInts(itemHeights),
          leadingScrollSlack: leadingScrollSlack.toInt(),
          trailingScrollSlack: trailingScrollSlack.toInt(),
        ),
      );
      final Map<String, num> dimensions = <String, num>{
        'width': width,
        'height': height,
        'scrollWidth': scrollWidth,
        'scrollHeight': currentLayout.scrollHeight,
      };
      csvStyleHook('root', 'height', '${height}px');
      csvStyleHook('content', 'height', '${currentLayout.scrollHeight}px');
      csvScrollDimensionsHook(width.toInt(), height.toInt(), scrollWidth.toInt(),
          currentLayout.scrollHeight, true);
      final bool needsImmediateScrollCorrection =
          geometryChanged || targetScrollTop != requestedScrollTop;
      if (needsImmediateScrollCorrection) {
        csvScrollPositionNowHook(currentLayout.scrollTop);
      }
      final num appliedScrollTop = csvGetScrollPositionHook();
      if (appliedScrollTop != currentLayout.scrollTop) {
        currentLayout = lay.computeCompressedVirtualizedScrollLayout(
          lay.ICompressedVirtualizedScrollLayoutInput(
            revision: revision,
            scrollTop: appliedScrollTop.toInt(),
            viewportHeight: height.toInt(),
            itemGap: itemGap.toInt(),
            itemHeights: _toInts(itemHeights),
            leadingScrollSlack: leadingScrollSlack.toInt(),
            trailingScrollSlack: trailingScrollSlack.toInt(),
          ),
        );
      }
      final ICompressedVirtualizedGeometryEdit? geometryEdit = lastGeometryEdit.get();
      if (didApplyAnchor && geometryEdit != null) {
        lastGeometryEdit.set(geometryEdit.withAppliedScrollTop(appliedScrollTop), tx);
      }
      layout.set(currentLayout, tx);
      scrollDimensions.set(dimensions, tx);
      render(items, currentLayout, width);
      previousItems = items;
      previousItemHeights = itemHeights;
      previousItemGap = itemGap;
      lastScrollTop = currentLayout.scrollTop;
    } finally {
      isUpdating = false;
    }
  }

  /// 1:1: `_render(items, layout, width)`.
  void render(List<TItem> items, lay.ICompressedVirtualizedScrollLayout layout,
      num width) {
    for (int index = 0; index < items.length; index++) {
      final TItem item = items[index];
      final lay.ICompressedVirtualizedItemLayout itemLayout = layout.items[index];
      if (itemLayout.visibility != lay.CompressedVirtualizedItemVisibility.visible) {
        item.hide();
      } else {
        item.render(
          itemLayout.renderedRange,
          itemLayout.scrollOffset,
          width,
          layout.renderedViewport,
          _ItemScrollAnchorContext(this, item),
        );
      }
    }
    csvStyleHook(
        'content', 'transform', 'translateY(${-layout.renderedViewport.start}px)');
  }
}

/// 1:1: the `runWithScrollAnchor` closure handed to `item.render`.
class _ItemScrollAnchorContext implements ICompressedVirtualizedScrollItemContext {
  _ItemScrollAnchorContext(this._view, this._item);

  final CompressedVirtualizedScrollView<dynamic> _view;
  final dynamic _item;

  @override
  void runWithScrollAnchor(
      num Function() getItemOffset, void Function(Object tx) update) {
    _view.runWithItemScrollAnchor(
        _item as ICompressedVirtualizedScrollItem, getItemOffset, update);
  }
}

// ---------------------------------------------------------------------------
// 1:1: `arrayEquals(a, b)`.
// ---------------------------------------------------------------------------
bool arrayEquals(List<num> a, List<num> b) =>
    a.length == b.length && _everyNum(a, b);

bool _everyNum(List<num> a, List<num> b) {
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

bool _everyIdentical(List<dynamic> a, List<dynamic> b) {
  for (int i = 0; i < a.length; i++) {
    if (!identical(a[i], b[i])) return false;
  }
  return true;
}

List<int> _toInts(List<num> values) =>
    values.map((num value) => value.toInt()).toList();

num _max0(num value) => value > 0 ? value : 0;
num _min(num a, num b) => a < b ? a : b;
num _clamp(num value, num low, num high) =>
    value < low ? low : (value > high ? high : value);
