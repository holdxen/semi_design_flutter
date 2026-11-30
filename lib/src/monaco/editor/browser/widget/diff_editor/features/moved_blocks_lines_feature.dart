// Port of vscode/src/vs/editor/browser/widget/diff_editor/features/movedBlocksLinesFeature.ts @bfbf12b (377 lines). Translated 1:1. Do not refactor.
//
// Adaptations (no algorithm/control-flow change):
//   - `SVGElement`, `HTMLElement`, editors, diff model, view zones, action bar,
//     actions, observables and the `h`/DOM helpers are opaque dynamic carriers.
//   - `observableFromEvent`, `derived`, `autorun`, `autorunWithStore`,
//     `autorunHandleChanges`, `applyStyle`, `applyViewZones`, `ActionBar`,
//     `Action` and `localize` go through the injectable
//     [MovedBlocksLinesFeatureEnvironment] so the flow can be replayed
//     headlessly.
//   - `OffsetRange`/`OffsetRangeSet` are repeated here with `num` coordinates
//     because TS computes fractional line midpoints.
//   - Registration/lazy init: the source has no top-level registration
//     statements; the injected environment is a `late` global (lazy by
//     language semantics).
// ---------------------------------------------------------------------------

import '../../../../../base/common/arrays.dart'
    show booleanComparator, compareBy, tieBreakComparators;
import '../../../../../base/common/arrays_find.dart' show findMaxIdx;
import '../../../../../base/common/lifecycle.dart' show Disposable, IDisposable;

/// 1:1: `document.createElementNS(namespace, tagName)` seam.
typedef MovedBlocksLinesCreateElementNS = Object Function(String ns, String tag);

/// 1:1: `h(spec, attributes, children)` seam.
typedef MovedBlocksLinesH = Object Function(
  String spec, [
  Map<String, Object?>? attributes,
  List<Object?>? children,
]);

/// 1:1: `observableFromEvent(...)` seam (2- or 3-argument form).
typedef MovedBlocksLinesObservableFromEvent = Object Function(
  Object ownerOrEvent,
  Object eventOrGetValue, [
  Object? getValue,
]);

/// 1:1: `observableSignalFromEvent(name, event)` seam.
typedef MovedBlocksLinesObservableSignalFromEvent = Object Function(
  String name,
  Object event,
);

/// 1:1: `observableValue(owner, initialValue)` seam.
typedef MovedBlocksLinesObservableValue = Object Function(
  Object? owner,
  Object? initialValue,
);

/// 1:1: `derived(...)` seam (1- or 2-argument form).
typedef MovedBlocksLinesDerived = Object Function(
  Object ownerOrCompute, [
  Object? compute,
]);

/// 1:1: `autorun(fn)` seam.
typedef MovedBlocksLinesAutorun = Object Function(
  void Function(dynamic reader) fn,
);

/// 1:1: `autorunWithStore(fn)` seam.
typedef MovedBlocksLinesAutorunWithStore = Object Function(
  void Function(dynamic reader, dynamic store) fn,
);

/// 1:1: `autorunHandleChanges(options, fn)` seam.
typedef MovedBlocksLinesAutorunHandleChanges = Object Function(
  Object options,
  void Function(dynamic reader) fn,
);

/// 1:1: `recomputeInitiallyAndOnChange(observable)` seam.
typedef MovedBlocksLinesRecompute = Object Function(Object observable);

/// 1:1: `constObservable(value)` seam.
typedef MovedBlocksLinesConstObservable = Object Function(Object? value);

/// 1:1: `toDisposable(fn)` seam.
typedef MovedBlocksLinesToDisposable = Object Function(void Function() fn);

/// 1:1: `applyViewZones(editor, observable)` seam.
typedef MovedBlocksLinesApplyViewZones = Object Function(
  Object editor,
  Object viewZones,
);

/// 1:1: `applyStyle(domNode, style)` seam.
typedef MovedBlocksLinesApplyStyle = Object Function(
  Object domNode,
  Map<String, Object?> style,
);

/// 1:1: `super(editor, viewZone, htmlElement)` of `ViewZoneOverlayWidget` seam.
typedef MovedBlocksLinesCreateOverlayWidget = void Function(
  Object widget,
  Object editor,
  Object viewZone,
  Object htmlElement,
);

/// 1:1: `new PlaceholderViewZone(constObservable(line), 18)` seam.
typedef MovedBlocksLinesCreatePlaceholderViewZone = Object Function(
  Object afterLineNumber,
  int heightInPx,
);

/// 1:1: `new ActionBar(container, options)` seam.
typedef MovedBlocksLinesCreateActionBar = Object Function(
  Object container,
  Map<String, Object?> options,
);

/// 1:1: `new Action(id, label, cssClass, enabled, run)` seam.
typedef MovedBlocksLinesCreateAction = Object Function(
  String id,
  String label,
  String cssClass,
  bool enabled, [
  void Function()? run,
]);

/// 1:1: `localize(key, message, ...args)` seam.
typedef MovedBlocksLinesLocalize = String Function(
  String key,
  String message,
  List<Object?> args,
);

/// 1:1: `ThemeIcon.asClassName(Codicon.compareChanges)` seam.
typedef MovedBlocksLinesThemeIconAsClassName = String Function(String iconId);

/// 1:1: `setTimeout(cb, 0)` seam.
typedef MovedBlocksLinesSetTimeout = void Function(void Function() cb);

/// 1:1: module environment (host may inject headless fakes).
class MovedBlocksLinesFeatureEnvironment {
  MovedBlocksLinesFeatureEnvironment({
    required this.createElementNS,
    required this.h,
    required this.observableFromEvent,
    required this.observableSignalFromEvent,
    required this.observableValue,
    required this.derived,
    required this.autorun,
    required this.autorunWithStore,
    required this.autorunHandleChanges,
    required this.recomputeInitiallyAndOnChange,
    required this.constObservable,
    required this.toDisposable,
    required this.applyViewZones,
    required this.applyStyle,
    required this.createViewZoneOverlayWidget,
    required this.createPlaceholderViewZone,
    required this.createActionBar,
    required this.createAction,
    required this.localize,
    required this.themeIconAsClassName,
    required this.setTimeout,
  });

  final MovedBlocksLinesCreateElementNS createElementNS;
  final MovedBlocksLinesH h;
  final MovedBlocksLinesObservableFromEvent observableFromEvent;
  final MovedBlocksLinesObservableSignalFromEvent observableSignalFromEvent;
  final MovedBlocksLinesObservableValue observableValue;
  final MovedBlocksLinesDerived derived;
  final MovedBlocksLinesAutorun autorun;
  final MovedBlocksLinesAutorunWithStore autorunWithStore;
  final MovedBlocksLinesAutorunHandleChanges autorunHandleChanges;
  final MovedBlocksLinesRecompute recomputeInitiallyAndOnChange;
  final MovedBlocksLinesConstObservable constObservable;
  final MovedBlocksLinesToDisposable toDisposable;
  final MovedBlocksLinesApplyViewZones applyViewZones;
  final MovedBlocksLinesApplyStyle applyStyle;
  final MovedBlocksLinesCreateOverlayWidget createViewZoneOverlayWidget;
  final MovedBlocksLinesCreatePlaceholderViewZone createPlaceholderViewZone;
  final MovedBlocksLinesCreateActionBar createActionBar;
  final MovedBlocksLinesCreateAction createAction;
  final MovedBlocksLinesLocalize localize;
  final MovedBlocksLinesThemeIconAsClassName themeIconAsClassName;
  final MovedBlocksLinesSetTimeout setTimeout;
}

/// 1:1: module environment (mutable seam used by truth replay).
late MovedBlocksLinesFeatureEnvironment movedBlocksLinesFeatureEnvironment;

/// 1:1: JS `${number}` formatting for SVG attribute values.
String _fmt(Object? value) {
  if (value is int) return value.toString();
  if (value is num) {
    final double d = value.toDouble();
    if (d == d.roundToDouble()) return d.toInt().toString();
    return d.toString();
  }
  return '$value';
}

/// 1:1: `class OffsetRange`, with `num` instead of TS `number`.
class MovedBlocksOffsetRange {
  MovedBlocksOffsetRange(this.start, this.endExclusive);

  final num start;
  final num endExclusive;

  num get length => this.endExclusive - this.start;

  MovedBlocksOffsetRange? intersect(MovedBlocksOffsetRange other) {
    final num start = this.start > other.start ? this.start : other.start;
    final num end = this.endExclusive < other.endExclusive
        ? this.endExclusive
        : other.endExclusive;
    if (start <= end) return MovedBlocksOffsetRange(start, end);
    return null;
  }

  static void addRange(
    MovedBlocksOffsetRange range,
    List<MovedBlocksOffsetRange> sortedRanges,
  ) {
    int i = 0;
    while (i < sortedRanges.length && sortedRanges[i].endExclusive < range.start) {
      i++;
    }
    int j = i;
    while (j < sortedRanges.length && sortedRanges[j].start <= range.endExclusive) {
      j++;
    }
    if (i == j) {
      sortedRanges.insert(i, range);
    } else {
      final num start = range.start < sortedRanges[i].start
          ? range.start
          : sortedRanges[i].start;
      final num end = range.endExclusive > sortedRanges[j - 1].endExclusive
          ? range.endExclusive
          : sortedRanges[j - 1].endExclusive;
      sortedRanges.replaceRange(
          i, j, <MovedBlocksOffsetRange>[MovedBlocksOffsetRange(start, end)]);
    }
  }
}

/// 1:1: `class OffsetRangeSet`, with `num` instead of TS `number`.
class MovedBlocksOffsetRangeSet {
  final List<MovedBlocksOffsetRange> _sortedRanges =
      <MovedBlocksOffsetRange>[];

  List<MovedBlocksOffsetRange> get ranges =>
      List<MovedBlocksOffsetRange>.from(this._sortedRanges);

  void addRange(MovedBlocksOffsetRange range) =>
      MovedBlocksOffsetRange.addRange(range, this._sortedRanges);

  /// Returns if there is a value contained in this instance and [other].
  bool intersectsStrict(MovedBlocksOffsetRange other) {
    // TODO use binary search
    int i = 0;
    while (i < this._sortedRanges.length &&
        this._sortedRanges[i].endExclusive <= other.start) {
      i++;
    }
    return i < this._sortedRanges.length &&
        this._sortedRanges[i].start < other.endExclusive;
  }

  MovedBlocksOffsetRangeSet intersectWithRange(MovedBlocksOffsetRange other) {
    // TODO use binary search + slice
    final MovedBlocksOffsetRangeSet result = MovedBlocksOffsetRangeSet();
    for (final MovedBlocksOffsetRange range in this._sortedRanges) {
      final MovedBlocksOffsetRange? intersection = range.intersect(other);
      if (intersection != null) result.addRange(intersection);
    }
    return result;
  }

  num intersectWithRangeLength(MovedBlocksOffsetRange other) =>
      this.intersectWithRange(other).length;

  num get length => this._sortedRanges.fold<num>(0, (num prev,
          MovedBlocksOffsetRange cur) =>
      prev + cur.length);
}

/// 1:1: `class LinesLayout`.
class MovedBlocksLinesLayout {
  static MovedBlocksLinesLayout compute(List<MovedBlocksOffsetRange> lines) {
    final List<MovedBlocksOffsetRangeSet> setsPerTrack =
        <MovedBlocksOffsetRangeSet>[];
    final List<int> trackPerLineIdx = <int>[];

    for (final MovedBlocksOffsetRange line in lines) {
      int trackIdx = setsPerTrack
          .indexWhere((MovedBlocksOffsetRangeSet set) =>
              !set.intersectsStrict(line));
      if (trackIdx == -1) {
        const int maxTrackCount = 6;
        if (setsPerTrack.length >= maxTrackCount) {
          trackIdx = findMaxIdx<MovedBlocksOffsetRangeSet>(
            setsPerTrack,
            (MovedBlocksOffsetRangeSet a, MovedBlocksOffsetRangeSet b) {
              final num delta = a.intersectWithRangeLength(line) -
                  b.intersectWithRangeLength(line);
              return delta > 0 ? 1 : delta < 0 ? -1 : 0;
            },
          );
        } else {
          trackIdx = setsPerTrack.length;
          setsPerTrack.add(MovedBlocksOffsetRangeSet());
        }
      }
      setsPerTrack[trackIdx].addRange(line);
      trackPerLineIdx.add(trackIdx);
    }

    return MovedBlocksLinesLayout._(setsPerTrack.length, trackPerLineIdx);
  }

  MovedBlocksLinesLayout._(this._trackCount, this.trackPerLineIdx);

  final int _trackCount;
  final List<int> trackPerLineIdx;

  int getTrack(int lineIdx) => this.trackPerLineIdx[lineIdx];

  int getTrackCount() => this._trackCount;
}

/// One element of the sorted `lines` array inside the state derivation.
class _MovedBlocksLine {
  _MovedBlocksLine(
    this.range,
    this.from,
    this.to,
    this.fromWithoutScroll,
    this.toWithoutScroll,
    this.move,
  );

  final MovedBlocksOffsetRange range;
  final num from;
  final num to;
  final num fromWithoutScroll;
  final num toWithoutScroll;
  final Object move;
}

/// Stable sort helper: JS `Array.prototype.sort` is stable, Dart's is not.
class _MovedBlocksIndexedLine {
  _MovedBlocksIndexedLine(this.line, this.index);

  final _MovedBlocksLine line;
  final int index;
}

/// 1:1: `export class MovedBlocksLinesFeature extends Disposable`.
class MovedBlocksLinesFeature extends Disposable {
  static const int movedCodeBlockPadding = 4;

  late final Object _element;
  late final dynamic _originalScrollTop;
  late final dynamic _modifiedScrollTop;
  late final dynamic _viewZonesChanged;
  late final dynamic width;
  late final dynamic _modifiedViewZonesChangedSignal;
  late final dynamic _originalViewZonesChangedSignal;
  late final dynamic _state;

  final Object _rootElement;
  final dynamic _diffModel;
  final dynamic _originalEditorLayoutInfo;
  final dynamic _modifiedEditorLayoutInfo;
  final dynamic _editors;

  MovedBlocksLinesFeature(
    this._rootElement,
    this._diffModel,
    this._originalEditorLayoutInfo,
    this._modifiedEditorLayoutInfo,
    this._editors,
  ) : super() {
    final MovedBlocksLinesFeatureEnvironment env =
        movedBlocksLinesFeatureEnvironment;

    this._originalScrollTop = env.observableFromEvent(
      this,
      (this._editors as dynamic).original.onDidScrollChange,
      () => (this._editors as dynamic).original.getScrollTop(),
    );
    this._modifiedScrollTop = env.observableFromEvent(
      this,
      (this._editors as dynamic).modified.onDidScrollChange,
      () => (this._editors as dynamic).modified.getScrollTop(),
    );
    this._viewZonesChanged = env.observableSignalFromEvent(
      'onDidChangeViewZones',
      (this._editors as dynamic).modified.onDidChangeViewZones,
    );
    this.width = env.observableValue(this, 0);
    this._modifiedViewZonesChangedSignal = env.observableSignalFromEvent(
      'modified.onDidChangeViewZones',
      (this._editors as dynamic).modified.onDidChangeViewZones,
    );
    this._originalViewZonesChangedSignal = env.observableSignalFromEvent(
      'original.onDidChangeViewZones',
      (this._editors as dynamic).original.onDidChangeViewZones,
    );

    this._state = env.derived(this, (dynamic reader) {
      /** @description state */
      final dynamic element = this._element;
      element.replaceChildren();
      final dynamic model = this._diffModel.read(reader);
      final dynamic moves = model == null
          ? null
          : model.diff.read(reader)?.movedTexts;
      if (moves == null || (moves as List<Object?>).isEmpty) {
        this.width.set(0, null);
        return;
      }

      this._viewZonesChanged.read(reader);

      final dynamic infoOrig = this._originalEditorLayoutInfo.read(reader);
      final dynamic infoMod = this._modifiedEditorLayoutInfo.read(reader);
      if (infoOrig == null || infoMod == null) {
        this.width.set(0, null);
        return;
      }

      this._modifiedViewZonesChangedSignal.read(reader);
      this._originalViewZonesChangedSignal.read(reader);

      num computeLineStart(Object lineRange, Object editor) {
        final dynamic range = lineRange;
        final dynamic e = editor;
        final num t1 = e.getTopForLineNumber(range.startLineNumber, true) as num;
        final num t2 =
            e.getTopForLineNumber(range.endLineNumberExclusive, true) as num;
        return (t1 + t2) / 2;
      }

      final List<_MovedBlocksLine> lines = <_MovedBlocksLine>[];
      for (final Object? move in moves) {
        final dynamic m = move;
        final num start = computeLineStart(
            m.lineRangeMapping.original, (this._editors as dynamic).original);
        final num startOffset =
            this._originalScrollTop.read(reader) as num;
        final num end = computeLineStart(
            m.lineRangeMapping.modified, (this._editors as dynamic).modified);
        final num endOffset = this._modifiedScrollTop.read(reader) as num;

        final num from = start - startOffset;
        final num to = end - endOffset;

        final num top = start < end ? start : end;
        final num bottom = start > end ? start : end;

        lines.add(_MovedBlocksLine(
          MovedBlocksOffsetRange(top, bottom),
          from,
          to,
          start,
          end,
          move as Object,
        ));
      }

      final Comparator<_MovedBlocksLine> comparator = tieBreakComparators<
          _MovedBlocksLine>(<Comparator<_MovedBlocksLine>>[
        compareBy<_MovedBlocksLine, bool>(
          (_MovedBlocksLine l) =>
              l.fromWithoutScroll > l.toWithoutScroll,
          booleanComparator,
        ),
        compareBy<_MovedBlocksLine, num>(
          (_MovedBlocksLine l) =>
              l.fromWithoutScroll > l.toWithoutScroll
                  ? l.fromWithoutScroll
                  : -l.toWithoutScroll,
          (num a, num b) => a > b ? 1 : a < b ? -1 : 0,
        ),
      ]);
      final List<_MovedBlocksIndexedLine> indexed =
          List<_MovedBlocksIndexedLine>.generate(
        lines.length,
        (int i) => _MovedBlocksIndexedLine(lines[i], i),
      );
      indexed.sort((_MovedBlocksIndexedLine a, _MovedBlocksIndexedLine b) {
        final int result = comparator(a.line, b.line);
        return result != 0 ? result : a.index.compareTo(b.index);
      });
      final List<_MovedBlocksLine> sorted =
          indexed.map((_MovedBlocksIndexedLine l) => l.line).toList();

      final MovedBlocksLinesLayout layout = MovedBlocksLinesLayout.compute(
          sorted.map((_MovedBlocksLine l) => l.range).toList());

      const int padding = 10;
      final num lineAreaLeft = infoOrig.verticalScrollbarWidth as num;
      final num lineAreaWidth =
          (layout.getTrackCount() - 1) * 10 + padding * 2;
      final num width = lineAreaLeft +
          lineAreaWidth +
          ((infoMod.contentLeft as num) - movedCodeBlockPadding);

      int idx = 0;
      for (final _MovedBlocksLine line in sorted) {
        final int track = layout.getTrack(idx);
        final num verticalY = lineAreaLeft + padding + track * 10;

        const int arrowHeight = 15;
        const int arrowWidth = 15;
        final num right = width;

        final num rectWidth =
            (infoMod.glyphMarginWidth as num) + (infoMod.lineNumbersWidth as num);
        const int rectHeight = 18;
        final Object rect = env.createElementNS(
            'http://www.w3.org/2000/svg', 'rect');
        (rect as dynamic).classList.add('arrow-rectangle');
        (rect as dynamic).setAttribute('x', _fmt(right - rectWidth));
        (rect as dynamic)
            .setAttribute('y', _fmt(line.to - rectHeight / 2));
        (rect as dynamic).setAttribute('width', _fmt(rectWidth));
        (rect as dynamic).setAttribute('height', _fmt(rectHeight));
        element.appendChild(rect);

        final Object g =
            env.createElementNS('http://www.w3.org/2000/svg', 'g');
        final Object path =
            env.createElementNS('http://www.w3.org/2000/svg', 'path');

        (path as dynamic).setAttribute(
            'd',
            'M 0 ${_fmt(line.from)} L ${_fmt(verticalY)} ${_fmt(line.from)}'
                ' L ${_fmt(verticalY)} ${_fmt(line.to)}'
                ' L ${_fmt(right - arrowWidth)} ${_fmt(line.to)}');
        (path as dynamic).setAttribute('fill', 'none');
        (g as dynamic).appendChild(path);

        final Object arrowRight =
            env.createElementNS('http://www.w3.org/2000/svg', 'polygon');
        (arrowRight as dynamic).classList.add('arrow');

        (reader as dynamic).store.add(env.autorun((dynamic r) {
          (path as dynamic).classList.toggle(
              'currentMove',
              identical(line.move,
                  model.activeMovedText.read(r)));
          (arrowRight as dynamic).classList.toggle(
              'currentMove',
              identical(line.move,
                  model.activeMovedText.read(r)));
        }));

        (arrowRight as dynamic).setAttribute(
            'points',
            '${_fmt(right - arrowWidth)},${_fmt(line.to - arrowHeight / 2)}'
                ' ${_fmt(right)},${_fmt(line.to)}'
                ' ${_fmt(right - arrowWidth)},${_fmt(line.to + arrowHeight / 2)}');
        (g as dynamic).appendChild(arrowRight);

        element.appendChild(g);
        idx++;
      }

      this.width.set(lineAreaWidth, null);
    });

    this._element =
        env.createElementNS('http://www.w3.org/2000/svg', 'svg');
    (this._element as dynamic).setAttribute('class', 'moved-blocks-lines');
    (this._rootElement as dynamic).appendChild(this._element);
    register(env.toDisposable(() {
      (this._element as dynamic).remove();
    }) as IDisposable);

    register(env.autorun((dynamic reader) {
      /** @description update moved blocks lines positioning */
      final dynamic info = this._originalEditorLayoutInfo.read(reader);
      final dynamic info2 = this._modifiedEditorLayoutInfo.read(reader);
      if (info == null || info2 == null) {
        return;
      }

      (this._element as dynamic).style.left =
          '${info.width - info.verticalScrollbarWidth}px';
      (this._element as dynamic).style.height = '${info.height}px';
      (this._element as dynamic).style.width =
          '${info.verticalScrollbarWidth + info.contentLeft - movedCodeBlockPadding + this.width.read(reader)}px';
    }) as IDisposable);

    register(env.recomputeInitiallyAndOnChange(this._state) as IDisposable);

    final dynamic movedBlockViewZones = env.derived((dynamic reader) {
      final dynamic model = this._diffModel.read(reader);
      final dynamic d = model == null ? null : model.diff.read(reader);
      if (d == null) {
        return <Object?>[];
      }
      return (d.movedTexts as List<Object?>).map((Object? move) {
        final dynamic m = move;
        return <String, Object?>{
          'move': move as Object,
          'original': env.createPlaceholderViewZone(
            env.constObservable(
                m.lineRangeMapping.original.startLineNumber - 1),
            18,
          ),
          'modified': env.createPlaceholderViewZone(
            env.constObservable(
                m.lineRangeMapping.modified.startLineNumber - 1),
            18,
          ),
        };
      }).toList();
    });

    register(env.applyViewZones(
      (this._editors as dynamic).original,
      movedBlockViewZones.map((Object? zones) =>
          (zones as List<Object?>)
              .map((Object? z) => (z as dynamic)['original'])
              .toList()),
    ) as IDisposable);
    register(env.applyViewZones(
      (this._editors as dynamic).modified,
      movedBlockViewZones.map((Object? zones) =>
          (zones as List<Object?>)
              .map((Object? z) => (z as dynamic)['modified'])
              .toList()),
    ) as IDisposable);

    register(env.autorunWithStore((dynamic reader, dynamic store) {
      final dynamic blocks = movedBlockViewZones.read(reader);
      for (final Object? b in (blocks as List<Object?>)) {
        final dynamic block = b;
        store.add(MovedBlockOverlayWidget(
          (this._editors as dynamic).original,
          block['original'] as Object,
          block['move'] as Object,
          'original',
          (this._diffModel as dynamic).get() as Object,
        ) as IDisposable);
        store.add(MovedBlockOverlayWidget(
          (this._editors as dynamic).modified,
          block['modified'] as Object,
          block['move'] as Object,
          'modified',
          (this._diffModel as dynamic).get() as Object,
        ) as IDisposable);
      }
    }) as IDisposable);

    final dynamic originalHasFocus = env.observableSignalFromEvent(
      'original.onDidFocusEditorWidget',
      (dynamic e) => (this._editors as dynamic).original.onDidFocusEditorWidget(
          () => env.setTimeout(() => e(null))),
    );
    final dynamic modifiedHasFocus = env.observableSignalFromEvent(
      'modified.onDidFocusEditorWidget',
      (dynamic e) => (this._editors as dynamic).modified.onDidFocusEditorWidget(
          () => env.setTimeout(() => e(null))),
    );

    String lastChangedEditor = 'modified';

    register(env.autorunHandleChanges(<dynamic, dynamic>{
      'changeTracker': <dynamic, dynamic>{
        'createChangeSummary': () => null,
        'handleChange': (dynamic ctx, dynamic summary) {
          if (ctx.didChange(originalHasFocus)) {
            lastChangedEditor = 'original';
          }
          if (ctx.didChange(modifiedHasFocus)) {
            lastChangedEditor = 'modified';
          }
          return true;
        },
      },
    }, (dynamic reader) {
      /** @description MovedBlocksLines.setActiveMovedTextFromCursor */
      originalHasFocus.read(reader);
      modifiedHasFocus.read(reader);

      final dynamic m = this._diffModel.read(reader);
      if (m == null) {
        return;
      }
      final dynamic diff = m.diff.read(reader);

      Object? movedText;

      if (diff != null && lastChangedEditor == 'original') {
        final dynamic originalPos =
            (this._editors as dynamic).originalCursor.read(reader);
        if (originalPos != null) {
          for (final Object? candidate in (diff.movedTexts as List<Object?>)) {
            final dynamic c = candidate;
            if (c.lineRangeMapping.original.contains(originalPos.lineNumber)) {
              movedText = candidate;
              break;
            }
          }
        }
      }

      if (diff != null && lastChangedEditor == 'modified') {
        final dynamic modifiedPos =
            (this._editors as dynamic).modifiedCursor.read(reader);
        if (modifiedPos != null) {
          for (final Object? candidate in (diff.movedTexts as List<Object?>)) {
            final dynamic c = candidate;
            if (c.lineRangeMapping.modified.contains(modifiedPos.lineNumber)) {
              movedText = candidate;
              break;
            }
          }
        }
      }

      if (!identical(movedText, m.movedTextToCompare.read(null))) {
        m.movedTextToCompare.set(null, null);
      }
      m.setActiveMovedText(movedText);
    }) as IDisposable);
  }
}

/// 1:1: the `ViewZoneOverlayWidget` superclass seam.
class MovedBlockViewZoneOverlayWidget extends Disposable {
  MovedBlockViewZoneOverlayWidget(
    Object editor,
    Object viewZone,
    this.htmlElementWrapper,
  ) : super() {
    movedBlocksLinesFeatureEnvironment.createViewZoneOverlayWidget(
      this,
      editor,
      viewZone,
      (this.htmlElementWrapper as dynamic).root as Object,
    );
  }

  final Object htmlElementWrapper;
}

/// 1:1: `class MovedBlockOverlayWidget extends ViewZoneOverlayWidget`.
class MovedBlockOverlayWidget extends MovedBlockViewZoneOverlayWidget {
  late final dynamic _nodes;

  MovedBlockOverlayWidget(
    Object editor,
    Object viewZone,
    this._move,
    this._kind,
    this._diffModel,
  ) : super(
          editor,
          viewZone,
          movedBlocksLinesFeatureEnvironment
              .h('div.diff-hidden-lines-widget'),
        ) {
    final MovedBlocksLinesFeatureEnvironment env =
        movedBlocksLinesFeatureEnvironment;
    final dynamic root = this.htmlElementWrapper;
    this._nodes = env.h(
      'div.diff-moved-code-block',
      <String, Object?>{
        'style': <String, Object?>{'marginRight': '4px'},
      },
      <Object?>[
        env.h('div.text-content@textContent'),
        env.h('div.action-bar@actionBar'),
      ],
    );
    root.root.appendChild((this._nodes as dynamic).root);

    final dynamic editorLayout = env.observableFromEvent(
      (editor as dynamic).onDidLayoutChange,
      () => (editor as dynamic).getLayoutInfo(),
    );

    register(env.applyStyle((this._nodes as dynamic).root as Object,
        <String, Object?>{
      'paddingRight':
          editorLayout.map((Object? l) => (l as dynamic).verticalScrollbarWidth),
    }) as IDisposable);

    late final String text;

    if ((_move as dynamic).changes.length > 0) {
      text = this._kind == 'original'
          ? env.localize(
              'codeMovedToWithChanges',
              'Code moved with changes to line {0}-{1}',
              <Object?>[
                (_move as dynamic).lineRangeMapping.modified.startLineNumber,
                (_move as dynamic)
                        .lineRangeMapping.modified.endLineNumberExclusive -
                    1,
              ],
            )
          : env.localize(
              'codeMovedFromWithChanges',
              'Code moved with changes from line {0}-{1}',
              <Object?>[
                (_move as dynamic).lineRangeMapping.original.startLineNumber,
                (_move as dynamic)
                        .lineRangeMapping.original.endLineNumberExclusive -
                    1,
              ],
            );
    } else {
      text = this._kind == 'original'
          ? env.localize(
              'codeMovedTo',
              'Code moved to line {0}-{1}',
              <Object?>[
                (_move as dynamic).lineRangeMapping.modified.startLineNumber,
                (_move as dynamic)
                        .lineRangeMapping.modified.endLineNumberExclusive -
                    1,
              ],
            )
          : env.localize(
              'codeMovedFrom',
              'Code moved from line {0}-{1}',
              <Object?>[
                (_move as dynamic).lineRangeMapping.original.startLineNumber,
                (_move as dynamic)
                        .lineRangeMapping.original.endLineNumberExclusive -
                    1,
              ],
            );
    }

    final Object actionBar = register(env.createActionBar(
      (this._nodes as dynamic).actionBar as Object,
      <String, Object?>{'highlightToggledItems': true},
    ) as IDisposable);

    final Object caption = register(env.createAction('', text, '', false)
        as IDisposable);
    (actionBar as dynamic).push(caption, <String, Object?>{
      'icon': false,
      'label': true,
    });

    final Object actionCompare = register(env.createAction(
      '',
      'Compare',
      env.themeIconAsClassName('compareChanges'),
      true,
      () {
        (editor as dynamic).focus();
        final dynamic compare = (_diffModel as dynamic).movedTextToCompare;
        compare.set(
          identical(compare.get(), _move) ? null : _move,
          null,
        );
      },
    ) as IDisposable);
    register(env.autorun((dynamic reader) {
      final bool isActive = identical(
          (_diffModel as dynamic).movedTextToCompare.read(reader), _move);
      (actionCompare as dynamic).checked = isActive;
    }) as IDisposable);

    (actionBar as dynamic).push(actionCompare, <String, Object?>{
      'icon': false,
      'label': true,
    });
  }

  final Object _move;
  final String _kind;
  final Object _diffModel;
}
