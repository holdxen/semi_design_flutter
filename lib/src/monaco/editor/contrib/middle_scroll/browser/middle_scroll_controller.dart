// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/middle_scroll/browser/
//   middleScrollController.ts @bfbf12b (159 lines). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * `ICodeEditor` / `ObservableCodeEditor` are dynamic handles; DOM
//     (`getWindow`, `addDisposableListener`, `n.div`, `setAttribute`,
//     `classList.toggle`, `getBoundingClientRect`) goes through
//     [MiddleScrollHost] (default no-op) so the session state machine and the
//     scroll math stay headless and replayable.
//   * `AnimationFrameScheduler.instance.invalidateOnNextAnimationFrame(reader)`
//     is a host hook; the source's rAF cadence is preserved by the caller.
//   * `Date.now()` → `DateTime.now().millisecondsSinceEpoch`.
// ---------------------------------------------------------------------------

import '../../../../base/common/lifecycle.dart'
    show Disposable, DisposableStore, IDisposable;
import '../../../../base/common/observable.dart'
    show
        IObservable,
        IReader,
        autorun,
        derived,
        disposableObservableValue,
        observableValue;
import '../../../browser/observable_code_editor.dart'
    show ObservableCodeEditor, observableCodeEditor;
import '../../../common/config/editor_options.dart' show EditorOption;
import '../../../common/core/2d/point.dart' show Point;

/// 1:1: `INewScrollPosition`.
class INewScrollPosition {
  const INewScrollPosition({this.scrollLeft, this.scrollTop});

  final num? scrollLeft;
  final num? scrollTop;
}

/// 1:1: `toScrollPosition(p)`.
INewScrollPosition toScrollPosition(Point p) =>
    INewScrollPosition(scrollLeft: p.x, scrollTop: p.y);

/// 1:1: the `scrollingSession` object literal
/// (`{ mouseDeltaAfterThreshold, initialMousePosInEditor, didScroll } & IDisposable`).
class MiddleScrollSession implements IDisposable {
  MiddleScrollSession({
    required this.mouseDeltaAfterThreshold,
    required this.initialMousePosInEditor,
    required this.didScroll,
    required void Function() dispose,
  }) : _dispose = dispose;

  final IObservable<Point> mouseDeltaAfterThreshold;
  final Point initialMousePosInEditor;
  bool didScroll;

  final void Function() _dispose;

  @override
  void dispose() => _dispose();
}

/// Host hooks for the browser surface of [MiddleScrollController].
class MiddleScrollHost {
  const MiddleScrollHost({
    this.getWindow,
    this.addMouseMoveListener,
    this.getBoundingClientRect,
    this.setScrollDirectionAttribute,
    this.appendDotElement,
    this.createDotElement,
    this.toggleEditorClass,
    this.invalidateOnNextAnimationFrame,
    this.now,
  });

  /// 1:1: `getWindow(editorDomNode)`.
  final Object? Function(Object editorDomNode)? getWindow;

  /// 1:1: `addDisposableListener(window, 'mousemove', handler)`.
  final IDisposable? Function(
      Object window, void Function(num pageX, num pageY) handler)? addMouseMoveListener;

  /// 1:1: `editorDomNode.getBoundingClientRect()`.
  final Map<String, num> Function(Object editorDomNode)? getBoundingClientRect;

  /// 1:1: `editorDomNode.setAttribute('data-scroll-direction', value)`.
  final void Function(Object editorDomNode, String value)? setScrollDirectionAttribute;

  /// 1:1: `n.div({...}).toDisposableLiveElement()` + `appendRemoveOnDispose(...)`.
  final IDisposable? Function()? appendDotElement;

  /// 1:1: the reactive dot element (class/style observables).
  final Object? Function(Object classes, Point Function(Object? session) position)?
      createDotElement;

  /// 1:1: `editorDomNode.classList.toggle(className, force)`.
  final void Function(Object editorDomNode, String className, bool force)?
      toggleEditorClass;

  /// 1:1: `AnimationFrameScheduler.instance.invalidateOnNextAnimationFrame(reader)`.
  final void Function(IReader reader)? invalidateOnNextAnimationFrame;

  /// 1:1: `Date.now()`.
  final int Function()? now;
}

/// 1:1: `MiddleScrollController extends Disposable implements IEditorContribution`.
class MiddleScrollController extends Disposable {
  MiddleScrollController(
    this._editor, {
    MiddleScrollHost host = const MiddleScrollHost(),
  }) : super() {
    _host = host;

    final ObservableCodeEditor obsEditor = observableCodeEditor(_editor);
    _obsEditor = obsEditor;
    final IObservable<bool> scrollOnMiddleClick =
        obsEditor
            .getOption(EditorOption.scrollOnMiddleClick)
            .map((Object? v, IReader _) => v as bool);

    register(autorun((IReader reader) {
      if (!scrollOnMiddleClick.read(reader)) {
        return;
      }
      final Object? editorDomNode =
          (obsEditor.domNode as IObservable<Object?>).read(reader);
      if (editorDomNode == null) {
        return;
      }

      final dynamic scrollingSession = (reader as dynamic).store.add(
        disposableObservableValue(
          'scrollingSession',
          null as MiddleScrollSession?,
        ),
      );

      (reader as dynamic).store.add(
        ((_editor as dynamic).onMouseDown((dynamic e) {
          final MiddleScrollSession? session =
              (scrollingSession as dynamic).read(null) as MiddleScrollSession?;
          if (session != null) {
            (scrollingSession as dynamic).set(null, null);
            return;
          }

          if (!((e as dynamic).event.middleButton as bool)) {
            return;
          }
          (e.event as dynamic).stopPropagation();
          (e.event as dynamic).preventDefault();

          final DisposableStore store = DisposableStore();
          final Point initialPos =
              Point((e.event.posx as num), (e.event.posy as num));
          final Object? window = _host.getWindow?.call(editorDomNode);
          final IObservable<Point> mousePos =
              _observeWindowMousePos(window, initialPos, store);
          final IObservable<Point> mouseDeltaAfterThreshold = mousePos
              .map((Point v, IReader _) => v.subtract(initialPos).withThreshold(5));

          final Map<String, num> rect = _host.getBoundingClientRect
                  ?.call(editorDomNode) ??
              const <String, num>{'left': 0, 'top': 0};
          final Point initialMousePosInEditor =
              Point(initialPos.x - rect['left']!, initialPos.y - rect['top']!);

          (scrollingSession as dynamic).set(
            MiddleScrollSession(
              mouseDeltaAfterThreshold: mouseDeltaAfterThreshold,
              initialMousePosInEditor: initialMousePosInEditor,
              didScroll: false,
              dispose: store.dispose,
            ),
            null,
          );

          store.add(((_editor as dynamic).onMouseUp((dynamic e) {
            final MiddleScrollSession? session =
                (scrollingSession as dynamic).read(null) as MiddleScrollSession?;
            if (session != null && session.didScroll) {
              // Only cancel session on release if the user scrolled during it
              (scrollingSession as dynamic).set(null, null);
            }
          })) as IDisposable);

          store.add(((_editor as dynamic).onKeyDown((dynamic e) {
            (scrollingSession as dynamic).set(null, null);
          })) as IDisposable);
        })) as IDisposable,
      );

      (reader as dynamic).store.add(autorun((IReader reader) {
        final MiddleScrollSession? session =
            (scrollingSession as dynamic).read(reader) as MiddleScrollSession?;
        if (session == null) {
          return;
        }

        int lastTime = _now();
        (reader as dynamic).store.add(autorun((IReader reader) {
          _host.invalidateOnNextAnimationFrame?.call(reader);

          final int curTime = _now();
          final int frameDurationMs = curTime - lastTime;
          lastTime = curTime;

          final Point mouseDelta = session.mouseDeltaAfterThreshold.read(null);

          // scroll by mouse delta every 32ms
          final num factor = frameDurationMs / 32;
          final Point scrollDelta = mouseDelta.scale(factor);

          final Point scrollPos = Point(
              (_editor as dynamic).getScrollLeft() as num,
              (_editor as dynamic).getScrollTop() as num);
          (_editor as dynamic)
              .setScrollPosition(toScrollPosition(scrollPos.add(scrollDelta)));
          if (!scrollDelta.isZero()) {
            session.didScroll = true;
          }
        }));

        final IObservable<String> directionAttr = derived<String, void>(
            (IReader reader) {
          final Point delta = session.mouseDeltaAfterThreshold.read(reader);
          String direction = '';
          direction += delta.y < 0 ? 'n' : (delta.y > 0 ? 's' : '');
          direction += delta.x < 0 ? 'w' : (delta.x > 0 ? 'e' : '');
          return direction;
        });
        (reader as dynamic).store.add(autorun((IReader reader) {
          _host.setScrollDirectionAttribute
              ?.call(editorDomNode, directionAttr.read(reader));
        }));
      }));

      final IDisposable? dot =
          _host.appendDotElement?.call() ??
              (_host.createDotElement != null
                  ? _host.createDotElement!(
                      const <Object?>[],
                      (Object? session) => session == null
                          ? Point(0, 0)
                          : (session as MiddleScrollSession)
                              .initialMousePosInEditor,
                    ) as IDisposable?
                  : null);
      if (dot != null) {
        (reader as dynamic).store.add(dot);
      }

      (reader as dynamic).store.add(autorun((IReader reader) {
        final MiddleScrollSession? session =
            (scrollingSession as dynamic).read(reader) as MiddleScrollSession?;
        _host.toggleEditorClass?.call(
            editorDomNode, 'scroll-editor-on-middle-click-editor', session != null);
      }));
    }));
  }

  /// 1:1: `public static readonly ID = 'editor.contrib.middleScroll'`.
  static const String ID = 'editor.contrib.middleScroll';

  /// 1:1: `static get(editor)`.
  static MiddleScrollController? get(dynamic editor) =>
      (editor as dynamic).getContribution(MiddleScrollController.ID)
          as MiddleScrollController?;

  final dynamic _editor;
  late final MiddleScrollHost _host;
  late final ObservableCodeEditor _obsEditor;

  int _now() =>
      _host.now?.call() ?? DateTime.now().millisecondsSinceEpoch;

  /// 1:1: `observeWindowMousePos(window, initialPos, store)`.
  IObservable<Point> _observeWindowMousePos(
      Object? window, Point initialPos, DisposableStore store) {
    final IObservable<Point> val = observableValue<Point, void>('pos', initialPos);
    final IDisposable? listener = window == null
        ? null
        : _host.addMouseMoveListener
            ?.call(window, (num pageX, num pageY) {
            (val as dynamic).set(Point(pageX, pageY), null);
          });
    if (listener != null) {
      store.add(listener);
    }
    return val;
  }

  /// Test/replay seam: the live `scrollingSession` slot is not exposed by the
  /// source; replay tests drive the controller through its host hooks.
  ObservableCodeEditor get obsEditor => _obsEditor;
}
