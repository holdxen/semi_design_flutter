// Port of vscode/src/vs/editor/contrib/inline_completions/browser/view/inline_edits/inline_edits_views/inlineEditsDeletionView.ts @bfbf12b (209 lines). Translated 1:1. Do not refactor.
//
// Adaptations (no algorithm/control-flow change):
//   - DOM nodes (`n.div`), editor observables, theme colors and all browser
//     services are dynamic carriers recorded by the injectable
//     [DeletionEnv], so the real control flow can be replayed headlessly.
//   - Erased TS interfaces (`InlineEditWithChanges`, `LineRange`, `Range`,
//     `ICodeEditor`, ...) are carried as plain Dart classes/maps.
//   - TS private members stay public where truth replay needs to observe them.
// ---------------------------------------------------------------------------

// Real source constants (kept 1:1).
const int horizontalPadding = 0;
const int verticalPadding = 0;
const int borderWidth = 1;
const int widgetSeparatorWidth = 1;
const int widgetSeparatorDiffEditorWidth = 3;
const int borderRadius = 3; // INLINE_EDITS_BORDER_RADIUS
const int maxSafeInteger = 9007199254740991;

// ---------------------------------------------------------------------------
// Truth replay environment (reset per case by the replay test).
// ---------------------------------------------------------------------------

/// Carries the fake environment shared by the port's dynamic carriers.
class DeletionEnv {
  DeletionEnv();

  int derivedCounter = 0;
  final List<DeletionDerived> deriveds = <DeletionDerived>[];
  final List<Object?> registers = <Object?>[];
  final List<Object?> reads = <Object?>[];
  int elementCounter = 0;
  final Map<String, DeletionElement> elements = <String, DeletionElement>{};
  final List<List<Object?>> creates = <List<Object?>>[];
  final List<Object?> overlayWidgets = <Object?>[];
  final List<Object?> observePositions = <Object?>[];
  final List<Object?> getTopCalls = <Object?>[];
  final List<Object?> prefixTrimCalls = <Object?>[];
  final List<Object?> maxWidthCalls = <Object?>[];
  final List<Object?> cssVars = <Object?>[];
  final List<Object?> bgColors = <Object?>[];
  final List<Object?> borderColorCalls = <Object?>[];
  final List<Object?> optionReads = <Object?>[];
  final List<Object?> obsSets = <Object?>[];

  // Configurable fake values.
  num prefixTrimValue = 0;
  num prefixLeftOffsetValue = 0;
  num maxWidthValue = 50;
  int contentLeft = 100;
  int fontWidth = 8;
  int versionId = 1;
  int scrollLeft = 0;
  int scrollTop = 0;
  bool noModel = false;
}

/// 1:1: the resettable module environment used by every replay case.
DeletionEnv deletionEnv = DeletionEnv();

/// Replay aid: install a fresh fake environment.
void resetDeletionEnv() {
  deletionEnv = DeletionEnv();
}

bool _truthy(Object? value) {
  if (value == null || value == false) return false;
  if (value is num && (value == 0 || value.isNaN)) return false;
  if (value is String && value.isEmpty) return false;
  return true;
}

/// Recursive normalizer: JS numbers / Dart ints are kept as-is; functions and
/// opaque carriers become stable markers; maps are emitted with sorted keys.
Object? normDeletion(Object? value) {
  if (value == null) return null;
  if (value is num || value is String || value is bool) return value;
  if (value is List) return value.map(normDeletion).toList();
  if (value is Map) {
    final List<MapEntry<String, Object?>> entries = value.entries
        .map((MapEntry<Object?, Object?> entry) => MapEntry<String, Object?>(
              entry.key.toString(),
              normDeletion(entry.value),
            ))
        .toList();
    entries.sort((MapEntry<String, Object?> a, MapEntry<String, Object?> b) =>
        a.key.compareTo(b.key));
    return Map.fromEntries(entries);
  }
  if (value is DeletionRect) return normDeletion(value.toTruthMap());
  if (value is DeletionDisposable || value is DeletionNode) {
    return <String, Object?>{};
  }
  return value.toString();
}

// ---------------------------------------------------------------------------
// Minimal observable carriers (lazy cached derived values).
// ---------------------------------------------------------------------------

/// 1:1: `IReader` — `read` plus the owning disposable store.
class DeletionReader {
  DeletionReader([DeletionDisposableStore? store])
      : store = store ?? DeletionDisposableStore('none');

  final DeletionDisposableStore store;

  Object? read(DeletionObservable observable) => observable.get();
}

/// 1:1: the disposable surface of `DisposableStore` / `toDisposable`.
class DeletionDisposable {
  /// 1:1: `Disposable._register`.
  Object? register(Object? item) => _disposableStore.add(item);

  /// 1:1: `Disposable._register` (TS private name).
  Object? _register(Object? item) => register(item);

  final DeletionDisposableStore _disposableStore =
      DeletionDisposableStore('disposable');

  void dispose() => _disposableStore.dispose();
}

/// 1:1: `DisposableStore`.
class DeletionDisposableStore {
  DeletionDisposableStore(this.id);

  final String id;
  final List<Object?> _items = <Object?>[];
  bool _isDisposed = false;

  Object? add(Object? item) {
    if (item == null) return null;
    deletionEnv.registers.add(normDeletion(item));
    _items.add(item);
    return item;
  }

  bool get isDisposed => _isDisposed;

  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    for (final Object? item in List<Object?>.from(_items).reversed) {
      if (item is DeletionDisposable) item.dispose();
    }
    _items.clear();
  }
}

final DeletionReader _getReader = DeletionReader(DeletionDisposableStore('getStore'));

void _invalidateDeriveds() {
  for (final DeletionDerived derived in deletionEnv.deriveds) {
    derived._valid = false;
  }
}

/// 1:1: `IObservable<T>` (carrier uses `Object?` for the erased TS types).
abstract class DeletionObservable {
  String get name;

  Object? get();

  Object? read(DeletionReader reader);

  DeletionObservable map(Object? Function(Object? value) fn);

  DeletionObservable mapReader(Object? Function(Object? value, DeletionReader reader) fn);
}

/// 1:1: `derived(owner, fn)` — cached, invalidated by observable writes.
class DeletionDerived implements DeletionObservable {
  DeletionDerived(this.name, this._fn) {
    deletionEnv.deriveds.add(this);
  }

  @override
  final String name;
  final Object? Function(DeletionReader reader) _fn;
  Object? _value;
  bool _valid = false;

  Object? _compute(DeletionReader reader) {
    if (!_valid) {
      _value = _fn(reader);
      _valid = true;
    }
    return _value;
  }

  @override
  Object? get() => _compute(_getReader);

  @override
  Object? read(DeletionReader reader) => _compute(reader);

  @override
  DeletionObservable map(Object? Function(Object? value) fn) =>
      DeletionDerived('map:$name', (DeletionReader reader) => fn(read(reader)));

  @override
  DeletionObservable mapReader(
          Object? Function(Object? value, DeletionReader reader) fn) =>
      DeletionDerived('map:$name',
          (DeletionReader reader) => fn(read(reader), reader));

  /// 1:1: `recomputeInitiallyAndOnChange`: the replay carrier evaluates lazily.
  DeletionObservable recomputeInitiallyAndOnChange(DeletionDisposableStore store) => this;
}

/// 1:1: `derived(owner, fn)` factory.
DeletionDerived derived(Object? owner, Object? Function(DeletionReader reader) fn) =>
    DeletionDerived('derived${++deletionEnv.derivedCounter}', fn);

/// 1:1: `derivedObservableWithCache(owner, fn)`.
DeletionObservable derivedObservableWithCache(
    Object? owner, Object? Function(DeletionReader reader, Object? lastValue) fn) {
  Object? last;
  return derived(owner, (DeletionReader reader) {
    final Object? value = fn(reader, last);
    last = value;
    return value;
  });
}

/// 1:1: `constObservable(value)`.
class DeletionConstObservable implements DeletionObservable {
  DeletionConstObservable(this._value, [this.name = 'const']);

  final Object? _value;

  @override
  final String name;

  @override
  Object? get() => _value;

  @override
  Object? read(DeletionReader reader) => _value;

  @override
  DeletionObservable map(Object? Function(Object? value) fn) =>
      DeletionDerived('map:$name', (DeletionReader reader) => fn(_value));

  @override
  DeletionObservable mapReader(
          Object? Function(Object? value, DeletionReader reader) fn) =>
      DeletionDerived('map:$name', (DeletionReader reader) => fn(_value, reader));
}

DeletionConstObservable constDeletionObservable(Object? value) =>
    DeletionConstObservable(value, 'const');

/// 1:1: settable observable (`observableValue`).
class DeletionStoredObservable implements DeletionObservable {
  DeletionStoredObservable(this.name, this._value);

  @override
  final String name;
  Object? _value;

  @override
  Object? get() => _value;

  @override
  Object? read(DeletionReader reader) {
    deletionEnv.reads.add(<Object?>[reader.store.id, name]);
    return _value;
  }

  void set(Object? value) {
    deletionEnv.obsSets.add(<Object?>[name, normDeletion(value)]);
    _value = value;
    _invalidateDeriveds();
  }

  @override
  DeletionObservable map(Object? Function(Object? value) fn) =>
      DeletionDerived('map:$name', (DeletionReader reader) => fn(read(reader)));

  @override
  DeletionObservable mapReader(
          Object? Function(Object? value, DeletionReader reader) fn) =>
      DeletionDerived('map:$name',
          (DeletionReader reader) => fn(read(reader), reader));
}

/// 1:1: `mapOutFalsy(obs)` from utils.ts.
DeletionObservable mapOutFalsy(DeletionObservable obs) {
  Object? last = null;
  final DeletionDerived cache = DeletionDerived(
      'mapOutFalsyCache:${obs.name}', (DeletionReader reader) {
    final Object? value = obs.read(reader);
    final Object? result = _truthy(value) ? value : last;
    last = result;
    return result;
  });
  return DeletionDerived('${obs.name}.mapOutFalsy', (DeletionReader reader) {
    cache.read(reader);
    final Object? value = obs.read(reader);
    if (!_truthy(value)) return null;
    return obs;
  });
}

// ---------------------------------------------------------------------------
// Fake DOM carrier (`n.div`).
// ---------------------------------------------------------------------------

/// 1:1: the DOM element created by `n.div`.
class DeletionElement {
  DeletionElement(this.id, this.tag, this.cls);

  final String id;
  final String tag;
  final String? cls;
  Map<String, Object?> style = <String, Object?>{};
  List<String> children = <String>[];

  Map<String, Object?> describe() => <String, Object?>{
        'id': id,
        'tag': tag,
        'cls': cls,
        'style': normDeletion(style),
        'children': children,
      };
}

/// 1:1: the node returned by `n.div(...)` (plus replay forcing).
class DeletionNode {
  DeletionNode(this.element, this.props, this.childrenSource);

  final DeletionElement element;
  final Map<String, Object?> props;
  final Object? childrenSource;

  DeletionNode keepUpdated(DeletionDisposableStore store) => this;

  void dispose() {}

  /// Replay aid: resolve style/children with [reader] exactly once per force.
  void forceWithReader(DeletionReader reader) {
    final Map<String, Object?> style = <String, Object?>{};
    props.forEach((String key, Object? value) {
      Object? resolved = value;
      if (resolved is DeletionObservable) resolved = resolved.read(reader);
      style[key] = normDeletion(resolved);
    });
    element.style = style;
    final List<Object?> record = deletionEnv.creates
        .firstWhere((List<Object?> item) => item[0] == element.id);
    record[3] = style;

    final List<DeletionElement> out = <DeletionElement>[];
    _collectChildren(childrenSource, out, reader);
    element.children = out.map((DeletionElement e) => e.id).toList();
    record[4] = element.children;
  }
}

void _collectChildren(
    Object? value, List<DeletionElement> out, DeletionReader reader) {
  if (value == null) return;
  if (value is DeletionObservable) {
    _collectChildren(value.read(reader), out, reader);
    return;
  }
  if (value is List) {
    for (final Object? child in value) {
      _collectChildren(child, out, reader);
    }
    return;
  }
  if (value is DeletionNode) {
    value.forceWithReader(reader);
    out.add(value.element);
  }
}

/// 1:1: `n.div(props, children)`.
DeletionNode nDiv(Map<String, Object?>? props, Object? children) {
  final DeletionElement element = DeletionElement(
      'e${++deletionEnv.elementCounter}', 'div', props?['class'] as String?);
  deletionEnv.elements[element.id] = element;
  deletionEnv.creates.add(<Object?>[element.id, 'div', element.cls, null, null]);
  final Map<String, Object?> styleProps =
      (props?['style'] as Map<String, Object?>?) ?? <String, Object?>{};
  return DeletionNode(element, styleProps, children);
}

// ---------------------------------------------------------------------------
// Fake geometry carriers.
// ---------------------------------------------------------------------------

/// 1:1: `Rect`.
class DeletionRect {
  DeletionRect(this.left, this.top, this.right, this.bottom);

  final num left;
  final num top;
  final num right;
  final num bottom;

  num get width => right - left;
  num get height => bottom - top;

  factory DeletionRect.fromLeftTopRightBottom(num l, num t, num r, num b) =>
      DeletionRect(l, t, r, b);

  DeletionRect withMargin(num verticalOrTop, [num? horizontalOrRight, num? bottom, num? left]) {
    late final num marginLeft;
    late final num marginRight;
    late final num marginTop;
    late final num marginBottom;
    if (horizontalOrRight == null && bottom == null && left == null) {
      marginLeft = marginRight = marginTop = marginBottom = verticalOrTop;
    } else if (bottom == null && left == null) {
      marginLeft = marginRight = horizontalOrRight!;
      marginTop = marginBottom = verticalOrTop;
    } else {
      marginLeft = left!;
      marginRight = horizontalOrRight!;
      marginTop = verticalOrTop;
      marginBottom = bottom!;
    }
    return DeletionRect(
        this.left - marginLeft,
        this.top - marginTop,
        this.right + marginRight,
        this.bottom + marginBottom);
  }

  DeletionRect intersectHorizontal(DeletionOffsetRange range) {
    final num newLeft = left > range.start ? left : range.start;
    final num newRight = right < range.endExclusive ? right : range.endExclusive;
    return DeletionRect(newLeft, top, newLeft > newRight ? newLeft : newRight, bottom);
  }

  Map<String, Object?> toStyles() => <String, Object?>{
        'position': 'absolute',
        'left': '${left}px',
        'top': '${top}px',
        'width': '${width}px',
        'height': '${height}px',
      };

  Map<String, Object?> toTruthMap() => <String, Object?>{
        'bottom': bottom,
        'left': left,
        'right': right,
        'top': top,
      };
}

/// 1:1: `OffsetRange`.
class DeletionOffsetRange {
  DeletionOffsetRange(this.start, this.endExclusive);

  final num start;
  final num endExclusive;
}

/// 1:1: `Position`.
class DeletionPosition {
  DeletionPosition(this.lineNumber, this.column);

  final num lineNumber;
  final num column;
}

/// 1:1: `LineRange` carrier.
class DeletionLineRange {
  DeletionLineRange(this.startLineNumber, this.endLineNumberExclusive);

  final num startLineNumber;
  final num endLineNumberExclusive;
}

/// 1:1: `InlineEditWithChanges` carrier.
class DeletionInlineEdit {
  DeletionInlineEdit(this.originalLineRange);

  final DeletionLineRange originalLineRange;
}

// ---------------------------------------------------------------------------
// Fake theme / utils / editor services.
// ---------------------------------------------------------------------------

String asCssVariable(Object? value) {
  deletionEnv.cssVars.add(normDeletion(value));
  return 'var($value)';
}

String getEditorBackgroundColor(Object? type) {
  deletionEnv.bgColors.add(normDeletion(type));
  return 'bg:$type';
}

DeletionObservable getOriginalBorderColor(Object? tabAction) {
  deletionEnv.borderColorCalls.add('get');
  return (tabAction as DeletionObservable).map(
      (Object? action) => action == 'accept' ? 'border-accept' : 'border-normal');
}

Map<String, Object?> getPrefixTrim(Object? deletions, Object? originalRange,
    Object? modifiedLines, Object? editor) {
  deletionEnv.prefixTrimCalls.add(<Object?>[
    normDeletion(deletions),
    normDeletion(originalRange),
    normDeletion(modifiedLines),
  ]);
  return <String, Object?>{
    'prefixTrim': deletionEnv.prefixTrimValue,
    'prefixLeftOffset': deletionEnv.prefixLeftOffsetValue,
  };
}

num maxContentWidthInRange(
    Object? editorObs, Object? range, DeletionReader reader) {
  deletionEnv.maxWidthCalls.add(normDeletion(range));
  return deletionEnv.maxWidthValue;
}

// ---------------------------------------------------------------------------
// Fake observable editor.
// ---------------------------------------------------------------------------

/// 1:1: `ObservableCodeEditor`.
class DeletionEditorObs {
  DeletionEditorObs(this._editor);

  final DeletionEditor _editor;

  late final DeletionStoredObservable versionId =
      DeletionStoredObservable('versionId', deletionEnv.versionId);
  late final DeletionStoredObservable layoutInfo = DeletionStoredObservable(
      'layoutInfo',
      <String, Object?>{'contentLeft': deletionEnv.contentLeft});
  late final DeletionStoredObservable scrollLeft =
      DeletionStoredObservable('scrollLeft', deletionEnv.scrollLeft);
  late final DeletionStoredObservable scrollTop =
      DeletionStoredObservable('scrollTop', deletionEnv.scrollTop);
  late final DeletionStoredObservable model = DeletionStoredObservable(
      'model', deletionEnv.noModel ? null : <String, Object?>{'name': 'textModel'});

  Object? getOption(Object? option) {
    deletionEnv.optionReads.add(normDeletion(option));
    return DeletionConstObservable(
        <String, Object?>{'typicalHalfwidthCharacterWidth': deletionEnv.fontWidth},
        'fontInfo');
  }

  Object? getWidthOfLine(Object? line, DeletionReader reader) => 0;

  Object? observePosition(DeletionObservable positionObs, DeletionDisposableStore store) {
    deletionEnv.observePositions.add(positionObs.name);
    return positionObs.map((Object? position) {
      if (position == null) return null;
      final DeletionPosition pos = position as DeletionPosition;
      return <String, Object?>{
        'y': _editor.getTopForLineNumber(pos.lineNumber),
        'x': pos.column * 7,
      };
    });
  }

  Object? createOverlayWidget(Map<String, Object?> options) {
    final DeletionElement domNode = options['domNode'] as DeletionElement;
    final DeletionObservable minWidth =
        options['minContentWidthInPx'] as DeletionObservable;
    final DeletionObservable position = options['position'] as DeletionObservable;
    deletionEnv.overlayWidgets.add(<Object?>[
      domNode.id,
      options['allowEditorOverflow'],
      normDeletion(minWidth.get()),
      normDeletion(position.get()),
    ]);
    return DeletionDisposable();
  }
}

/// 1:1: `ICodeEditor` carrier used by this port.
class DeletionEditor {
  DeletionEditor() {
    obs = DeletionEditorObs(this);
  }

  late final DeletionEditorObs obs;

  num getTopForLineNumber(num line) {
    deletionEnv.getTopCalls.add(line);
    return 20 * line;
  }

  Object? getModel() => obs.model.get();

  num getOffsetForColumn(num line, num column) => column * 8;
}

DeletionEditorObs observableCodeEditor(Object? editor) =>
    (editor as DeletionEditor).obs;

// ---------------------------------------------------------------------------
// 1:1 port of the InlineEditsDeletionView class.
// ---------------------------------------------------------------------------

class InlineEditsDeletionView extends DeletionDisposable {
  late final DeletionEditor _editor;
  late final DeletionObservable _edit;
  late final DeletionObservable _uiState;
  late final DeletionObservable _tabAction;

  late final DeletionEditorObs _editorObs;
  late final DeletionObservable _originalVerticalStartPosition;
  late final DeletionObservable _originalVerticalEndPosition;
  late final DeletionObservable _originalDisplayRange;

  late final Object? onDidClick;
  late final DeletionObservable _display;
  late final DeletionObservable _editorMaxContentWidthInRange;
  late final DeletionObservable _maxPrefixTrim;
  late final DeletionObservable _editorLayoutInfo;
  late final DeletionNode _originalOverlay;
  late final DeletionNode _nonOverflowView;
  late final DeletionObservable isHovered;

  final DeletionDisposableStore _store = DeletionDisposableStore('disposable');

  InlineEditsDeletionView(
    Object? editor,
    Object? edit,
    Object? uiState,
    Object? tabAction,
  ) {
    this._editor = editor as DeletionEditor;
    this._edit = edit as DeletionObservable;
    this._uiState = uiState as DeletionObservable;
    this._tabAction = tabAction as DeletionObservable;

    this.onDidClick = 'eventNone';

    this._display = derived(this, (DeletionReader reader) =>
        _truthy(this._uiState.read(reader)) ? 'block' : 'none');

    this._editorMaxContentWidthInRange = derived(this, (DeletionReader reader) {
      final Object? originalDisplayRange = this._originalDisplayRange.read(reader);
      if (originalDisplayRange == null) {
        return constDeletionObservable(0);
      }
      this._editorObs.versionId.read(reader);
      return derivedObservableWithCache(this,
          (DeletionReader reader, Object? lastValue) {
        final num maxWidth = maxContentWidthInRange(
            this._editorObs, originalDisplayRange, reader);
        final num last = (lastValue as num?) ?? 0;
        return maxWidth > last ? maxWidth : last;
      });
    }).mapReader((Object? value, DeletionReader reader) =>
        (value as DeletionObservable).read(reader));

    this._maxPrefixTrim = derived(this, (DeletionReader reader) {
      final Object? state = this._uiState.read(reader);
      if (state == null) {
        return <String, Object?>{'prefixTrim': 0, 'prefixLeftOffset': 0};
      }
      final Map<String, Object?> map = state as Map<String, Object?>;
      return getPrefixTrim(map['deletions'], map['originalRange'], <Object?>[],
          this._editor);
    });

    this._editorLayoutInfo = derived(this, (DeletionReader reader) {
      final Object? inlineEditValue = this._edit.read(reader);
      if (inlineEditValue == null) {
        return null;
      }
      final DeletionInlineEdit inlineEdit = inlineEditValue as DeletionInlineEdit;
      final Object? state = this._uiState.read(reader);
      if (state == null) {
        return null;
      }

      final Object? editorLayoutValue = this._editorObs.layoutInfo.read(reader);
      final Map<String, Object?> editorLayout =
          editorLayoutValue as Map<String, Object?>;
      final num horizontalScrollOffset =
          (this._editorObs.scrollLeft.read(reader) as num?) ?? 0;
      final DeletionConstObservable fontInfo =
          this._editorObs.getOption('fontInfo') as DeletionConstObservable;
      final Map<String, Object?> fontMap = fontInfo.get() as Map<String, Object?>;
      final num w = (fontMap['typicalHalfwidthCharacterWidth'] as num?) ?? 0;

      final num contentLeft = (editorLayout['contentLeft'] as num?) ?? 0;
      final num maxWidth =
          (this._editorMaxContentWidthInRange.read(reader) as num?) ?? 0;
      final num right = contentLeft +
          (maxWidth > w ? maxWidth : w) -
          horizontalScrollOffset;

      final num selectionTop =
          (this._originalVerticalStartPosition.read(reader) as num?) ??
          this._editor.getTopForLineNumber(
                  inlineEdit.originalLineRange.startLineNumber) -
              (this._editorObs.scrollTop.read(reader) as num);
      final num selectionBottom =
          (this._originalVerticalEndPosition.read(reader) as num?) ??
          this._editor.getTopForLineNumber(
                  inlineEdit.originalLineRange.endLineNumberExclusive) -
              (this._editorObs.scrollTop.read(reader) as num);

      final Map<String, Object?> prefixTrim =
          this._maxPrefixTrim.read(reader) as Map<String, Object?>;
      final num left = contentLeft +
          (prefixTrim['prefixLeftOffset'] as num) -
          horizontalScrollOffset;

      if (right <= left) {
        return null;
      }

      final DeletionRect codeRect = DeletionRect.fromLeftTopRightBottom(
              left, selectionTop, right, selectionBottom)
          .withMargin(verticalPadding, horizontalPadding);

      return <String, Object?>{
        'codeRect': codeRect,
        'contentLeft': contentLeft,
      };
    }).recomputeInitiallyAndOnChange(this._store);

    this._originalOverlay = nDiv(<String, Object?>{
      'style': <String, Object?>{'pointerEvents': 'none'},
    }, derived(this, (DeletionReader reader) {
      final Object? layoutInfoObsValue =
          mapOutFalsy(this._editorLayoutInfo).read(reader);
      if (layoutInfoObsValue == null) {
        return null;
      }
      final DeletionObservable layoutInfoObs =
          layoutInfoObsValue as DeletionObservable;

      final DeletionObservable overlayhider = layoutInfoObs.mapReader(
          (Object? layoutInfoValue, DeletionReader reader) {
        final Map<String, Object?> layoutInfo =
            layoutInfoValue as Map<String, Object?>;
        final DeletionRect rect = layoutInfo['codeRect'] as DeletionRect;
        final num contentLeft = (layoutInfo['contentLeft'] as num?) ?? 0;
        return DeletionRect.fromLeftTopRightBottom(
          contentLeft - borderRadius - borderWidth,
          rect.top,
          contentLeft,
          rect.bottom,
        );
      });

      final DeletionObservable overlayRect =
          derived(this, (DeletionReader reader) {
        final Map<String, Object?> layoutInfo =
            layoutInfoObs.read(reader) as Map<String, Object?>;
        final DeletionRect rect = layoutInfo['codeRect'] as DeletionRect;
        final DeletionRect overlayHider =
            overlayhider.read(reader) as DeletionRect;
        return rect.intersectHorizontal(
            DeletionOffsetRange(overlayHider.left, maxSafeInteger));
      });

      final Object? separatorWidthValue = this._uiState
          .map((Object? state) {
            if (state is Map<String, Object?> &&
                state['editorType'] == 'diffEditor') {
              return widgetSeparatorDiffEditorWidth;
            }
            return widgetSeparatorWidth;
          })
          .read(reader);
      final num separatorWidth = (separatorWidthValue as num?) ?? 0;

      final DeletionObservable separatorRect = overlayRect
          .map((Object? rect) => (rect as DeletionRect)
              .withMargin(separatorWidth, separatorWidth));

      final Object? editorTypeValue = this._uiState
          .map((Object? state) {
            if (state is Map<String, Object?>) {
              final Object? type = state['editorType'];
              if (type != null) return type;
            }
            return 'textEditor';
          })
          .read(reader);
      final String editorBackground = getEditorBackgroundColor(editorTypeValue);

      return <Object?>[
        nDiv(<String, Object?>{
          'class': 'originalSeparatorDeletion',
          'style': <String, Object?>{
            ...(separatorRect.read(reader) as DeletionRect).toStyles(),
            'borderRadius': '${borderRadius}px',
            'border': '${borderWidth + separatorWidth}px solid $editorBackground',
            'boxSizing': 'border-box',
          },
        }, null),
        nDiv(<String, Object?>{
          'class': 'originalOverlayDeletion',
          'style': <String, Object?>{
            ...(overlayRect.read(reader) as DeletionRect).toStyles(),
            'borderRadius': '${borderRadius}px',
            'border': getOriginalBorderColor(this._tabAction)
                .map((Object? bc) => '${borderWidth}px solid ${asCssVariable(bc)}'),
            'boxSizing': 'border-box',
            'backgroundColor': asCssVariable('originalBackground'),
          },
        }, null),
        nDiv(<String, Object?>{
          'class': 'originalOverlayHiderDeletion',
          'style': <String, Object?>{
            ...(overlayhider.read(reader) as DeletionRect).toStyles(),
            'backgroundColor': editorBackground,
          },
        }, null),
      ];
    })).keepUpdated(this._store);

    this._nonOverflowView = nDiv(<String, Object?>{
      'class': 'inline-edits-view',
      'style': <String, Object?>{
        'position': 'absolute',
        'overflow': 'visible',
        'top': '0px',
        'left': '0px',
        'display': this._display,
      },
    }, <Object?>[
      <Object?>[this._originalOverlay],
    ]).keepUpdated(this._store);

    this.isHovered = constDeletionObservable(false);

    this._editorObs = observableCodeEditor(this._editor);

    final DeletionDerived originalStartPosition =
        derived(this, (DeletionReader reader) {
      final Object? inlineEdit = this._edit.read(reader);
      return inlineEdit == null
          ? null
          : DeletionPosition(
              (inlineEdit as DeletionInlineEdit).originalLineRange.startLineNumber,
              1);
    });

    final DeletionDerived originalEndPosition =
        derived(this, (DeletionReader reader) {
      final Object? inlineEdit = this._edit.read(reader);
      return inlineEdit == null
          ? null
          : DeletionPosition(
              (inlineEdit as DeletionInlineEdit)
                  .originalLineRange.endLineNumberExclusive,
              1);
    });

    this._originalDisplayRange =
        this._uiState.map((Object? state) => state == null
            ? null
            : (state as Map<String, Object?>)['originalRange']);

    this._originalVerticalStartPosition = (this._editorObs
            .observePosition(originalStartPosition, this._store)
            as DeletionObservable)
        .map((Object? pos) => pos == null ? null : (pos as Map<String, Object?>)['y']);

    this._originalVerticalEndPosition = (this._editorObs
            .observePosition(originalEndPosition, this._store)
            as DeletionObservable)
        .map((Object? pos) => pos == null ? null : (pos as Map<String, Object?>)['y']);

    this._register(this._editorObs.createOverlayWidget(<String, Object?>{
      'domNode': this._nonOverflowView.element,
      'position': constDeletionObservable(null),
      'allowEditorOverflow': false,
      'minContentWidthInPx': derived(this, (DeletionReader reader) {
        final Object? info = this._editorLayoutInfo.read(reader);
        if (info == null) {
          return 0;
        }
        final DeletionRect rect =
            (info as Map<String, Object?>)['codeRect'] as DeletionRect;
        return rect.width;
      }),
    }));
  }

  /// Replay aid: the observable editor carrier (used for version changes).
  DeletionEditorObs get editorObsForReplay => _editorObs;

  /// Replay aid: write the `_uiState` observable.
  void setUiStateForReplay(Object? state) =>
      (_uiState as DeletionStoredObservable).set(state);

  /// 1:1: snapshot of observable values used by the truth replay.
  Map<String, Object?> readState() => <String, Object?>{
        'display': _display.get(),
        'isHovered': isHovered.get(),
        'onDidClick': 'eventNone',
        'editorMaxContentWidthInRange':
            normDeletion(_editorMaxContentWidthInRange.get()),
        'maxPrefixTrim': normDeletion(_maxPrefixTrim.get()),
        'editorLayoutInfo': normDeletion(_editorLayoutInfo.get()),
        'originalDisplayRange': normDeletion(_originalDisplayRange.get()),
        'originalVerticalStartPosition':
            normDeletion(_originalVerticalStartPosition.get()),
        'originalVerticalEndPosition':
            normDeletion(_originalVerticalEndPosition.get()),
      };

  /// Replay aid: full environment + forced-DOM snapshot.
  Map<String, Object?> truthSnapshot([Map<String, Object?>? extra]) {
    final Map<String, Object?> state = readState();
    _nonOverflowView.forceWithReader(_getReader);
    final Map<String, Object?> result = <String, Object?>{
      'elements': deletionEnv.elements.values
          .map((DeletionElement element) => element.describe())
          .toList(),
      'creates': deletionEnv.creates
          .map((List<Object?> item) => normDeletion(item))
          .toList(),
      'overlayWidgets': normDeletion(deletionEnv.overlayWidgets),
      'observePositions': normDeletion(deletionEnv.observePositions),
      'getTopCalls': normDeletion(deletionEnv.getTopCalls),
      'prefixTrimCalls': normDeletion(deletionEnv.prefixTrimCalls),
      'maxWidthCalls': normDeletion(deletionEnv.maxWidthCalls),
      'cssVars': normDeletion(deletionEnv.cssVars),
      'bgColors': normDeletion(deletionEnv.bgColors),
      'borderColorCalls': normDeletion(deletionEnv.borderColorCalls),
      'optionReads': normDeletion(deletionEnv.optionReads),
      'obsSets': normDeletion(deletionEnv.obsSets),
      'registers': normDeletion(deletionEnv.registers),
      'state': state,
    };
    if (extra != null) result.addAll(extra);
    return result;
  }

  @override
  void dispose() {
    _store.dispose();
  }
}
