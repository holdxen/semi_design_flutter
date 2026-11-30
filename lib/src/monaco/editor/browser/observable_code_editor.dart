// ---------------------------------------------------------------------------
// 1:1 port of vscode/src/vs/editor/browser/observableCodeEditor.ts (587 lines)
// @bfbf12b. Translated 1:1. Do not refactor.
//
// Adaptations (repo conventions):
//   - `ICodeEditor` / `ITextModel` and the widget/event interfaces are
//     type-level in the source; a file-local narrow carrier
//     [ICodeEditorForObservableCodeEditor] is used for the editor surface
//     actually accessed here, and the model is typed as the ported [TextModel]
//     (the only model implementation). Widget shapes are small local classes.
//   - `IModelContentChangedEvent` is the repo's structural `Map<String,dynamic>`
//     (see editor/common/model/textModel.dart).
//   - TS overloads (`forceUpdate`, `observeLineHeightForPosition`,
//     `observeLineHeightForLine`, `observeLineHeightsForLineRange`) are merged
//     into single Dart functions dispatched on the argument type, exactly as
//     the source implementation signature does.
//   - `document.createElement` uses the ported DOM facade; `ResizeObserver`
//     uses the ported `DomResizeObserver` test seam.
//   - `Event<T>` is the ported callable listener-registration typedef, so the
//     source's inline `e => { register two emitters }` Event implementations
//     remain closures.
// ---------------------------------------------------------------------------

import '../../base/browser/dom.dart'
    show DomElement, DomResizeObserver, document;
import '../../base/common/event.dart' show Event;
import '../../base/common/equals.dart' show arrayEqualsC, equalsIfDefinedC;
import '../../base/common/lifecycle.dart'
    show Disposable, DisposableStore, IDisposable, toDisposable;
import '../../base/common/observable.dart'
    show
        DebugLocation,
        IObservable,
        IObservableSignal,
        IObservableWithChange,
        IReader,
        ISettableObservable,
        ITransaction,
        TransactionImpl,
        autorun,
        autorunOpts,
        derived,
        derivedOpts,
        derivedWithSetter,
        observableFromEvent,
        observableFromEventOpts,
        observableSignal,
        observableSignalFromEvent,
        observableValue,
        observableValueOpts;
import '../../base/common/observable_internal/debug_name.dart'
    show DebugNameDataLike;
import '../../base/common/observable_internal/observables/derived.dart'
    show DerivedOpts;
import '../../base/common/observable_internal/observables/observable_from_event.dart'
    show ObservableFromEventOpts;
import '../../base/common/observable_internal/observables/observable_value_opts.dart'
    show ObservableValueOpts;
import '../common/config/editor_options.dart'
    show EditorLayoutInfo, EditorMinimapLayoutInfo, EditorOption;
import '../common/core/2d/point.dart' show Point;
import '../common/core/position.dart' show Position;
import '../common/core/ranges/line_range.dart' show LineRange;
import '../common/core/ranges/offset_range.dart' show OffsetRange;
import '../common/core/selection.dart' show Selection;
import '../common/cursor_events.dart' show ICursorSelectionChangedEvent;
import '../common/model/text_model.dart' show TextModel;
import './editor_browser.dart' show ContentWidgetPositionPreference;

// ---------------------------------------------------------------------------
// Erased-interface carriers.
// ---------------------------------------------------------------------------

/// 1:1: subset of `ICodeEditor` accessed by this file.
abstract class ICodeEditorForObservableCodeEditor {
  // Events (all `Event<T>` values; listeners are callable with one arg).
  Event<void> get onDidDispose;
  Event<Object?> get onDidChangeConfiguration;
  Event<void> get onBeginUpdate;
  Event<void> get onEndUpdate;
  Event<Object?> get onDidChangeModel;
  Event<Object?> get onDidChangeModelContent;
  Event<ICursorSelectionChangedEvent> get onDidChangeCursorSelection;
  Event<String> get onDidType;
  Event<Object?> get onDidPaste;
  Event<void> get onDidFocusEditorWidget;
  Event<void> get onDidBlurEditorWidget;
  Event<void> get onDidFocusEditorText;
  Event<void> get onDidBlurEditorText;
  Event<void> get onDidCompositionStart;
  Event<void> get onDidCompositionEnd;
  Event<Object?> get onDidScrollChange;
  Event<Object?> get onDidLayoutChange;
  Event<Object?> get onDidContentSizeChange;
  Event<Object?> get onDidChangeViewZones;
  Event<Object?> get onDidChangeHiddenAreas;
  Event<Object?> get onDidChangeLineHeight;
  Event<Object?> get onMouseMove;
  Event<Object?> get onMouseLeave;

  // State / commands.
  TextModel? getModel();
  bool hasModel();
  List<Selection>? getSelections();
  Position? getPosition();
  void setPosition(Position position, [String source = 'api']);
  void setSelections(List<Selection> ranges,
      [String source = 'api', int reason = 0]);
  void trigger(String? source, String handlerId, Object? payload);
  Object? getOption(int id);
  void updateOptions(Object? options);

  bool get hasWidgetFocus;
  bool get hasTextFocus;
  bool get inComposition;

  num getScrollTop();
  num getScrollLeft();
  void setScrollTop(num value);
  void setScrollLeft(num value);

  num getContentWidth();
  num getContentHeight();
  EditorLayoutInfo getLayoutInfo();
  DomElement? getDomNode();
  DomElement getContainerDomNode();

  num getBottomForLineNumber(int lineNumber);
  num getTopForLineNumber(int lineNumber);
  int getOffsetForColumn(int lineNumber, int column);
  num getLineHeightForPosition(Position position);
  num getWidthOfLine(int lineNumber);
  void resetLineWidthCaches();

  Object? createDecorationsCollection();
  void addOverlayWidget(Object? widget);
  void removeOverlayWidget(Object? widget);
  void layoutOverlayWidget(Object? widget);
  void addContentWidget(Object? widget);
  void removeContentWidget(Object? widget);
  void layoutContentWidget(Object? widget);
}

/// 1:1: `IObservableOverlayWidget`.
abstract class IObservableOverlayWidget {
  Object? get domNode;
  IObservable<IOverlayWidgetPosition?> get position;
  IObservable<num> get minContentWidthInPx;
  bool get allowEditorOverflow;
}

/// 1:1: `IObservableContentWidget`.
abstract class IObservableContentWidget {
  Object? get domNode;
  IObservable<IContentWidgetPosition?> get position;
  bool get allowEditorOverflow;
}

/// 1:1: `IOverlayWidgetPosition`.
class IOverlayWidgetPosition {
  final int preference;
  final num? stackOrdinal;
  const IOverlayWidgetPosition(this.preference, [this.stackOrdinal]);
}

/// 1:1: `IContentWidgetPosition`.
class IContentWidgetPosition {
  final List<int> preference;
  final Object? position;
  const IContentWidgetPosition(this.preference, this.position);
}

/// 1:1: overlay widget object literal constructed by `createOverlayWidget`.
class _OverlayWidget {
  _OverlayWidget(
    this.getDomNode,
    this.getPosition,
    this.getId,
    this.allowEditorOverflow,
    this.getMinContentWidthInPx,
  );

  final Object? Function() getDomNode;
  final IOverlayWidgetPosition? Function() getPosition;
  final String Function() getId;
  final bool allowEditorOverflow;
  final num Function() getMinContentWidthInPx;
}

/// 1:1: content widget object literal constructed by `createContentWidget`.
class _ContentWidget {
  _ContentWidget(
    this.getDomNode,
    this.getPosition,
    this.getId,
    this.allowEditorOverflow, {
    this.useDisplayNone = false,
    this.afterRender,
  });

  final Object? Function() getDomNode;
  final IContentWidgetPosition? Function() getPosition;
  final String Function() getId;
  final bool allowEditorOverflow;
  final bool useDisplayNone;
  final void Function(Object? position, Object? coordinate)? afterRender;
}

/// 1:1: `export function observableCodeEditor(editor)`
ObservableCodeEditor observableCodeEditor(
        ICodeEditorForObservableCodeEditor editor) =>
    ObservableCodeEditor.get(editor);

/// 1:1: `export class ObservableCodeEditor extends Disposable`
class ObservableCodeEditor extends Disposable {
  /// 1:1: `private static readonly _map = new Map<ICodeEditor, ...>()`
  static final Map<ICodeEditorForObservableCodeEditor, ObservableCodeEditor>
      _map = <ICodeEditorForObservableCodeEditor, ObservableCodeEditor>{};

  /// 1:1: `public static get(editor)`
  static ObservableCodeEditor get(ICodeEditorForObservableCodeEditor editor) {
    ObservableCodeEditor? result = _map[editor];
    if (result == null) {
      result = ObservableCodeEditor._(editor);
      _map[editor] = result;
      late final IDisposable d;
      d = editor.onDidDispose((Object? _) {
        final ObservableCodeEditor? item = _map[editor];
        if (item != null) {
          _map.remove(editor);
          item.dispose();
          d.dispose();
        }
      });
    }
    return result;
  }

  int _updateCounter;
  TransactionImpl? _currentTransaction;

  void _beginUpdate() {
    _updateCounter++;
    if (_updateCounter == 1) {
      _currentTransaction = TransactionImpl(() {
        // @description Update editor state
      });
    }
  }

  void _endUpdate() {
    _updateCounter--;
    if (_updateCounter == 0) {
      final TransactionImpl t = _currentTransaction!;
      _currentTransaction = null;
      t.finish();
    }
  }

  ObservableCodeEditor._(this.editor)
      : _updateCounter = 0,
        _currentTransaction = null,
        _widgetCounter = 0 {
    _model = observableValue<TextModel?, void>(this, editor.getModel());
    model = _model;
    isReadonly = observableFromEventOpts<Object?, Object?>(
        ObservableFromEventOpts(
          owner: this,
          getTransaction: () => _currentTransaction,
        ),
        editor.onDidChangeConfiguration,
        (Object? _) => editor.getOption(EditorOption.readOnly));
    _versionId =
        observableValueOpts<int?, Map<String, dynamic>?>(
            ObservableValueOpts<int?>(
              owner: this,
              lazy: true,
            ),
            editor.getModel()?.getVersionId() ?? null);
    versionId = _versionId;
    _selections = observableValueOpts<List<Selection>?,
            ICursorSelectionChangedEvent?>(
        ObservableValueOpts<List<Selection>?>(
          owner: this,
          equalsFn: equalsIfDefinedC<List<Selection>>(
              arrayEqualsC<Selection>(
                  (Selection a, Selection b) => Selection.selectionsEqual(a, b))),
          lazy: true,
        ),
        editor.getSelections() ?? null);
    selections = _selections;
    positions = derivedOpts<List<Position>?>(
        DerivedOpts<List<Position>?>(
          owner: this,
          equalsFn: equalsIfDefinedC<List<Position>>(
              arrayEqualsC<Position>(
                  (Position a, Position b) => Position.equalsStatic(a, b))),
        ),
        (IReader reader) =>
            _selections.read(reader)?.map((Selection s) => s.getStartPosition()).toList() ??
            null);
    isFocused = observableFromEventOpts<bool, Object?>(
        ObservableFromEventOpts(
          owner: this,
          getTransaction: () => _currentTransaction,
        ),
        (dynamic listener, [dynamic thisArgs, dynamic disposables]) {
          final IDisposable d1 = editor.onDidFocusEditorWidget(listener);
          final IDisposable d2 = editor.onDidBlurEditorWidget(listener);
          return toDisposable(() {
            d1.dispose();
            d2.dispose();
          });
        },
        (Object? _) => editor.hasWidgetFocus);
    isTextFocused = observableFromEventOpts<bool, Object?>(
        ObservableFromEventOpts(
          owner: this,
          getTransaction: () => _currentTransaction,
        ),
        (dynamic listener, [dynamic thisArgs, dynamic disposables]) {
          final IDisposable d1 = editor.onDidFocusEditorText(listener);
          final IDisposable d2 = editor.onDidBlurEditorText(listener);
          return toDisposable(() {
            d1.dispose();
            d2.dispose();
          });
        },
        (Object? _) => editor.hasTextFocus);
    inComposition = observableFromEventOpts<bool, Object?>(
        ObservableFromEventOpts(
          owner: this,
          getTransaction: () => _currentTransaction,
        ),
        (dynamic listener, [dynamic thisArgs, dynamic disposables]) {
          final IDisposable d1 = editor.onDidCompositionStart(
              (Object? _) => (listener as dynamic)(null));
          final IDisposable d2 = editor.onDidCompositionEnd(
              (Object? _) => (listener as dynamic)(null));
          return toDisposable(() {
            d1.dispose();
            d2.dispose();
          });
        },
        (Object? _) => editor.inComposition);
    value = derivedWithSetter<String>(
        this,
        (IReader reader) {
          versionId.read(reader);
          return model.read(reader)?.getValue() ?? '';
        },
        (String value, ITransaction? tx) {
          final TextModel? model = this.model.get();
          if (model != null) {
            if (value != model.getValue()) {
              model.setValue(value);
            }
          }
        });
    valueIsEmpty = derived<bool, void>(this, (IReader reader) {
      versionId.read(reader);
      return editor.getModel()?.getValueLength() == 0;
    });
    cursorSelection = derivedOpts<Selection?>(
        DerivedOpts<Selection?>(
          owner: this,
          equalsFn: equalsIfDefinedC<Selection>(
              (Selection a, Selection b) => Selection.selectionsEqual(a, b)),
        ),
        (IReader reader) {
          final List<Selection>? selections = _selections.read(reader);
          return selections == null || selections.isEmpty ? null : selections[0];
        });
    cursorPosition = derivedOpts<Position?>(
        DerivedOpts<Position?>(
          owner: this,
          equalsFn: equalsIfDefinedC<Position>(
              (Position a, Position b) => Position.equalsStatic(a, b)),
        ),
        (IReader reader) {
          final List<Selection>? selections = _selections.read(reader);
          return selections == null || selections.isEmpty
              ? null
              : selections[0].getPosition();
        });
    cursorLineNumber = derived<int?, void>(this,
        (IReader reader) => cursorPosition.read(reader)?.lineNumber);
    onDidType = observableSignal<String>(this);
    onDidPaste = observableSignal<Object?>(this);
    scrollTop = observableFromEventOpts<num, Object?>(
        ObservableFromEventOpts(
          owner: this,
          getTransaction: () => _currentTransaction,
        ),
        editor.onDidScrollChange,
        (Object? _) => editor.getScrollTop());
    scrollLeft = observableFromEventOpts<num, Object?>(
        ObservableFromEventOpts(
          owner: this,
          getTransaction: () => _currentTransaction,
        ),
        editor.onDidScrollChange,
        (Object? _) => editor.getScrollLeft());
    layoutInfo = observableFromEventOpts<EditorLayoutInfo, Object?>(
        ObservableFromEventOpts(
          owner: this,
          getTransaction: () => _currentTransaction,
        ),
        editor.onDidLayoutChange,
        (Object? _) => editor.getLayoutInfo());
    layoutInfoContentLeft =
        layoutInfo.map<num>((EditorLayoutInfo l, IReader _) => l.contentLeft);
    layoutInfoDecorationsLeft = layoutInfo
        .map<num>((EditorLayoutInfo l, IReader _) => l.decorationsLeft);
    layoutInfoWidth =
        layoutInfo.map<num>((EditorLayoutInfo l, IReader _) => l.width);
    layoutInfoHeight =
        layoutInfo.map<num>((EditorLayoutInfo l, IReader _) => l.height);
    layoutInfoMinimap = layoutInfo.map<EditorMinimapLayoutInfo>(
        (EditorLayoutInfo l, IReader _) => l.minimap);
    layoutInfoVerticalScrollbarWidth = layoutInfo.map<num>(
        (EditorLayoutInfo l, IReader _) => l.verticalScrollbarWidth);
    contentWidth = observableFromEventOpts<num, Object?>(
        ObservableFromEventOpts(
          owner: this,
          getTransaction: () => _currentTransaction,
        ),
        editor.onDidContentSizeChange,
        (Object? _) => editor.getContentWidth());
    contentHeight = observableFromEventOpts<num, Object?>(
        ObservableFromEventOpts(
          owner: this,
          getTransaction: () => _currentTransaction,
        ),
        editor.onDidContentSizeChange,
        (Object? _) => editor.getContentHeight());
    _onDidChangeViewZones =
        observableSignalFromEvent(this, editor.onDidChangeViewZones);
    _onDidHiddenAreasChanged =
        observableSignalFromEvent(this, editor.onDidChangeHiddenAreas);
    _onDidLineHeightChanged =
        observableSignalFromEvent(this, editor.onDidChangeLineHeight);

    openedPeekWidgets = observableValue<int, void>(this, 0);

    register(editor.onBeginUpdate((Object? _) => _beginUpdate()));
    register(editor.onEndUpdate((Object? _) => _endUpdate()));

    register(editor.onDidChangeModel((Object? _) {
      _beginUpdate();
      try {
        _model.set(editor.getModel(), _currentTransaction, null);
        _forceUpdate();
      } finally {
        _endUpdate();
      }
    }));

    register(editor.onDidType((String e) {
      _beginUpdate();
      try {
        _forceUpdate();
        onDidType.trigger(_currentTransaction, e);
      } finally {
        _endUpdate();
      }
    }));

    register(editor.onDidPaste((Object? e) {
      _beginUpdate();
      try {
        _forceUpdate();
        onDidPaste.trigger(_currentTransaction, e);
      } finally {
        _endUpdate();
      }
    }));

    register(editor.onDidChangeModelContent((Object? e) {
      _beginUpdate();
      try {
        _versionId.set(
            editor.getModel()?.getVersionId() ?? null,
            _currentTransaction,
            e as Map<String, dynamic>?);
        _forceUpdate();
      } finally {
        _endUpdate();
      }
    }));

    register(editor.onDidChangeCursorSelection(
        (ICursorSelectionChangedEvent e) {
      _beginUpdate();
      try {
        _selections.set(editor.getSelections(), _currentTransaction, e);
        _forceUpdate();
      } finally {
        _endUpdate();
      }
    }));

    domNode = derived<DomElement?, void>((IReader reader) {
      model.read(reader);
      return editor.getDomNode();
    });

    _onDidContainerResize = observableFromEventOpts<Map<String, dynamic>,
        Object?>(
      ObservableFromEventOpts(
        owner: this,
        getTransaction: () => _currentTransaction,
      ),
      (dynamic listener, [dynamic thisArgs, dynamic disposables]) {
        final DomElement container = editor.getContainerDomNode();
        final DomResizeObserver resizeObserver =
            DomResizeObserver((_, DomResizeObserver observer) {
          // If we previously saw a 0 width, the editor was likely hidden.
          // Now that it resized (became visible), flush the cached widths.
          if (_sawZeroLineWidth) {
            _sawZeroLineWidth = false;
            editor.resetLineWidthCaches();
          }
          (listener as dynamic)(null);
        });
        resizeObserver.observe(container);
        return toDisposable(() => resizeObserver.disconnect());
      },
      // Return new object each time to ensure change detection.
      (Object? _) => <String, dynamic>{},
    );
  }

  /// 1:1: `public transaction<T>(cb)`
  T transaction<T>(T Function(ITransaction tx) cb) {
    _beginUpdate();
    try {
      return cb(_currentTransaction!);
    } finally {
      _endUpdate();
    }
  }

  // 1:1: `forceUpdate()` / `forceUpdate(cb)` overloads.
  Object? forceUpdate([Object? Function(ITransaction tx)? cb]) {
    _beginUpdate();
    try {
      _forceUpdate();
      if (cb == null) {
        return null;
      }
      return cb(_currentTransaction!);
    } finally {
      _endUpdate();
    }
  }

  void _forceUpdate() {
    _beginUpdate();
    try {
      _model.set(editor.getModel(), _currentTransaction, null);
      _versionId.set(editor.getModel()?.getVersionId() ?? null,
          _currentTransaction, null);
      _selections.set(editor.getSelections(), _currentTransaction, null);
    } finally {
      _endUpdate();
    }
  }

  final ICodeEditorForObservableCodeEditor editor;

  late final ISettableObservable<TextModel?, void> _model;
  late final IObservable<TextModel?> model;

  late final IObservable<Object?> isReadonly;

  late final ISettableObservable<int?, Map<String, dynamic>?> _versionId;
  late final IObservableWithChange<int?, Map<String, dynamic>?> versionId;

  late final ISettableObservable<List<Selection>?,
      ICursorSelectionChangedEvent?> _selections;
  late final IObservableWithChange<List<Selection>?,
      ICursorSelectionChangedEvent?> selections;

  late final IObservable<List<Position>?> positions;

  late final IObservable<bool> isFocused;
  late final IObservable<bool> isTextFocused;
  late final IObservable<bool> inComposition;

  late final ISettableObservable<String, void> value;
  late final IObservable<bool> valueIsEmpty;
  late final IObservable<Selection?> cursorSelection;
  late final IObservable<Position?> cursorPosition;
  late final IObservable<int?> cursorLineNumber;

  late final IObservableSignal<String> onDidType;
  late final IObservableSignal<Object?> onDidPaste;

  late final IObservable<num> scrollTop;
  late final IObservable<num> scrollLeft;

  late final IObservable<EditorLayoutInfo> layoutInfo;
  late final IObservable<num> layoutInfoContentLeft;
  late final IObservable<num> layoutInfoDecorationsLeft;
  late final IObservable<num> layoutInfoWidth;
  late final IObservable<num> layoutInfoHeight;
  late final IObservable<EditorMinimapLayoutInfo> layoutInfoMinimap;
  late final IObservable<num> layoutInfoVerticalScrollbarWidth;

  late final IObservable<num> contentWidth;
  late final IObservable<num> contentHeight;

  late final IObservable<DomElement?> domNode;

  /// 1:1: `public getOption(id, debugLocation?)`
  IObservable<Object?> getOption(int id, [DebugLocation? debugLocation]) {
    return observableFromEvent<Object?, Object?>(
      this,
      (dynamic listener, [dynamic thisArgs, dynamic disposables]) =>
          editor.onDidChangeConfiguration((Object? e) {
        if ((e as dynamic).hasChanged(id)) {
          (listener as dynamic)(null);
        }
      }),
      (Object? _) => editor.getOption(id),
      debugLocation,
    );
  }

  /// 1:1: `public setDecorations(decorations): IDisposable`
  IDisposable setDecorations(IObservable<List<Object?>> decorations) {
    final DisposableStore d = DisposableStore();
    final Object? decorationsCollection = editor.createDecorationsCollection();
    d.add(autorunOpts(
        DebugNameDataLike(
            owner: this,
            debugName: () =>
                'Apply decorations from ${decorations.debugName}'), (IReader reader) {
      final List<Object?> d = decorations.read(reader);
      (decorationsCollection as dynamic).set(d);
    }));
    d.add(toDisposable(() {
      (decorationsCollection as dynamic).clear();
    }));
    return d;
  }

  int _widgetCounter;

  /// 1:1: `public createOverlayWidget(widget)`
  IDisposable createOverlayWidget(IObservableOverlayWidget widget) {
    final String overlayWidgetId =
        'observableOverlayWidget' + (_widgetCounter++).toString();
    final _OverlayWidget w = _OverlayWidget(
      () => widget.domNode,
      () => widget.position.get(),
      () => overlayWidgetId,
      widget.allowEditorOverflow,
      () => widget.minContentWidthInPx.get(),
    );
    editor.addOverlayWidget(w);
    final IDisposable d = autorun((IReader reader) {
      widget.position.read(reader);
      widget.minContentWidthInPx.read(reader);
      editor.layoutOverlayWidget(w);
    });
    return toDisposable(() {
      d.dispose();
      editor.removeOverlayWidget(w);
    });
  }

  /// 1:1: `public createContentWidget(widget)`
  IDisposable createContentWidget(IObservableContentWidget widget) {
    final String contentWidgetId =
        'observableContentWidget' + (_widgetCounter++).toString();
    final _ContentWidget w = _ContentWidget(
      () => widget.domNode,
      () => widget.position.get(),
      () => contentWidgetId,
      widget.allowEditorOverflow,
    );
    editor.addContentWidget(w);
    final IDisposable d = autorun((IReader reader) {
      widget.position.read(reader);
      editor.layoutContentWidget(w);
    });
    return toDisposable(() {
      d.dispose();
      editor.removeContentWidget(w);
    });
  }

  /// 1:1: `public observeLineOffsetRange(lineRange, store)`
  IObservable<OffsetRange> observeLineOffsetRange(
      IObservable<LineRange> lineRange, DisposableStore store) {
    final IObservable<Point?> start = observePosition(
        lineRange.map<Position>((LineRange r, IReader _) =>
            Position(r.startLineNumber, 1)),
        store);
    final IObservable<Point?> end = observePosition(
        lineRange.map<Position>((LineRange r, IReader _) =>
            Position(r.endLineNumberExclusive + 1, 1)),
        store);

    return derived<OffsetRange, void>((IReader reader) {
      start.read(reader);
      end.read(reader);
      final LineRange range = lineRange.read(reader);
      final int? lineCount = model.read(reader)?.getLineCount();
      final num s = (lineCount != null && range.startLineNumber > lineCount
              ? editor.getBottomForLineNumber(lineCount)
              : editor.getTopForLineNumber(range.startLineNumber)) -
          scrollTop.read(reader);
      final num e = range.isEmpty
          ? s
          : (editor.getBottomForLineNumber(
                  range.endLineNumberExclusive - 1) -
              scrollTop.read(reader));
      return OffsetRange(s.toInt(), e.toInt());
    });
  }

  /// 1:1: `getLeftOfPosition(position, reader)`
  num getLeftOfPosition(Position position, IReader? reader) {
    layoutInfo.read(reader);
    value.read(reader);

    num offset =
        editor.getOffsetForColumn(position.lineNumber, position.column);
    if (offset == -1) {
      // approximation
      final dynamic fontInfo = editor.getOption(EditorOption.fontInfo);
      final num typicalHalfwidthCharacterWidth =
          (fontInfo as dynamic).typicalHalfwidthCharacterWidth as num;
      offset = position.column * typicalHalfwidthCharacterWidth;
    }
    return offset;
  }

  /// 1:1: `public observePosition(position, store)`
  IObservable<Point?> observePosition(
      IObservable<Position?> position, DisposableStore store) {
    Position? pos = position.get();
    final ISettableObservable<Point?, void> result =
        observableValueOpts<Point?, void>(
            ObservableValueOpts<Point?>(
              owner: this,
              debugName: () => 'topLeftOfPosition${pos?.toString()}',
              equalsFn: equalsIfDefinedC<Point>(
                  (Point a, Point b) => Point.equals(a, b)),
            ),
            Point(0, 0));
    final String contentWidgetId =
        'observablePositionWidget' + (_widgetCounter++).toString();
    final DomElement domNode = document.createElement('div');
    final _ContentWidget w = _ContentWidget(
      () => domNode,
      () => pos != null
          ? IContentWidgetPosition(
              <int>[ContentWidgetPositionPreference.EXACT], position.get())
          : null,
      () => contentWidgetId,
      false,
      useDisplayNone: true,
      afterRender: (Object? _position, Object? coordinate) {
        final TextModel? model = _model.get();
        final Position? p = pos;
        if (model != null && p != null && p.lineNumber > model.getLineCount()) {
          // the position is after the last line
          result.set(
              Point(
                  0,
                  editor.getBottomForLineNumber(model.getLineCount()) -
                      scrollTop.get()),
              null,
              null);
        } else {
          result.set(
              coordinate != null
                  ? Point(
                      (coordinate as dynamic).left as num,
                      (coordinate as dynamic).top as num)
                  : null,
              null,
              null);
        }
      },
    );
    editor.addContentWidget(w);
    store.add(autorun((IReader reader) {
      pos = position.read(reader);
      editor.layoutContentWidget(w);
    }));
    store.add(toDisposable(() {
      editor.removeContentWidget(w);
    }));
    return result;
  }

  late final ISettableObservable<int, void> openedPeekWidgets;

  /// 1:1: `isTargetHovered(predicate, store)`
  IObservable<bool> isTargetHovered(
      bool Function(Object? target) predicate, DisposableStore store) {
    final ISettableObservable<bool, void> isHovered =
        observableValue<bool, void>('isInjectedTextHovered', false);
    store.add(editor.onMouseMove((Object? e) {
      final bool val = predicate(e);
      isHovered.set(val, null, null);
    }));

    store.add(editor.onMouseLeave((Object? e) {
      isHovered.set(false, null, null);
    }));
    return isHovered;
  }

  /// 1:1: `observeLineHeightForPosition` overloads.
  IObservable<int?> observeLineHeightForPosition(Object position) {
    return derived<int?, void>((IReader reader) {
      final Position? pos =
          position is Position ? position : (position as IObservable<Position?>).read(reader);
      if (pos == null) {
        return null;
      }

      getOption(EditorOption.lineHeight).read(reader);

      return editor.getLineHeightForPosition(pos).toInt();
    });
  }

  /// 1:1: `observeLineHeightForLine` overloads.
  IObservable<int?> observeLineHeightForLine(Object lineNumber) {
    if (lineNumber is num) {
      return observeLineHeightForPosition(Position(lineNumber.toInt(), 1));
    }

    return derived<int?, void>((IReader reader) {
      final int? line = (lineNumber as IObservable<int?>).read(reader);
      if (line == null) {
        return null;
      }

      return observeLineHeightForPosition(Position(line, 1)).read(reader);
    });
  }

  /// 1:1: `observeLineHeightsForLineRange(lineNumber)`
  IObservable<List<int>> observeLineHeightsForLineRange(Object lineNumber) {
    return derived<List<int>, void>((IReader reader) {
      final LineRange range = lineNumber is LineRange
          ? lineNumber
          : (lineNumber as IObservable<LineRange>).read(reader);

      final List<int> heights = <int>[];
      for (int i = range.startLineNumber;
          i < range.endLineNumberExclusive;
          i++) {
        heights.add(observeLineHeightForLine(i).read(reader)!);
      }
      return heights;
    });
  }

  late final IObservable<void> _onDidChangeViewZones;
  late final IObservable<void> _onDidHiddenAreasChanged;
  late final IObservable<void> _onDidLineHeightChanged;

  /// Tracks whether getWidthOfLine returned 0, indicating the editor may be
  /// hidden. When resize happens and this flag is set, we reset cached line
  /// widths.
  bool _sawZeroLineWidth = false;

  /// Fires when the editor container resizes. Lazily created only when someone
  /// subscribes to it.
  late final IObservable<Map<String, dynamic>> _onDidContainerResize;

  /// 1:1: `getWidthOfLine(lineNumber, reader)`
  num getWidthOfLine(int lineNumber, IReader? reader) {
    layoutInfo.read(reader);
    value.read(reader);
    scrollTop.read(reader);
    final num width = editor.getWidthOfLine(lineNumber);
    _onDidContainerResize.read(reader);
    if (width == 0) {
      _sawZeroLineWidth = true;
    }
    return width;
  }

  /// 1:1: `observeTopForLineNumber(lineNumber)`
  IObservable<num> observeTopForLineNumber(int lineNumber) {
    return derived<num, void>((IReader reader) {
      layoutInfo.read(reader);
      _onDidChangeViewZones.read(reader);
      _onDidHiddenAreasChanged.read(reader);
      _onDidLineHeightChanged.read(reader);
      _versionId.read(reader);
      return editor.getTopForLineNumber(lineNumber);
    });
  }

  /// 1:1: `observeBottomForLineNumber(lineNumber)`
  IObservable<num> observeBottomForLineNumber(int lineNumber) {
    return derived<num, void>((IReader reader) {
      layoutInfo.read(reader);
      _onDidChangeViewZones.read(reader);
      _onDidHiddenAreasChanged.read(reader);
      _onDidLineHeightChanged.read(reader);
      _versionId.read(reader);
      return editor.getBottomForLineNumber(lineNumber);
    });
  }
}
