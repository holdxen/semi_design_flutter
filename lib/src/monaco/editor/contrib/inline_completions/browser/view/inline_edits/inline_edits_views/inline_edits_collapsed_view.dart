// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/inlineCompletions/browser/view/
//   inlineEdits/inlineEditsViews/inlineEditsCollapsedView.ts @bfbf12b
//   (140 lines). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * `ICodeEditor` / `ObservableCodeEditor` / `IAccessibilityService` are
//     dynamic handles; an optional `editorObs` override lets tests inject a
//     fake ObservableCodeEditor.
//   * The `n` DOM builder (incl. `n.ref`) is abstracted behind
//     [CollapsedViewDom] (default noop) — same browser-carrier approach as the
//     other inlineEdits views.
//   * Web Animations `Animation` is represented by an injectable
//     `animateIcon` hook returning `Future<void>`; reduced-motion short-circuits
//     via `IAccessibilityService.isMotionReduced()`.
//   * `Event.None` → `eventNone`; `singleTextRemoveCommonPrefix`'s model
//     argument goes through a small forwarding adapter.
//   * `createIconPath` is public so truth replay can observe it.
// ---------------------------------------------------------------------------

import '../../../../../../../base/common/event.dart' show Event, eventNone;
import '../../../../../../../base/common/lifecycle.dart'
    show Disposable, DisposableStore;
import '../../../../../../../base/common/observable.dart'
    show IObservable, IReader, constObservable, derived;
import '../../../../../../../platform/theme/common/color_utils.dart'
    show asCssVariable;
import '../../../../../../browser/observable_code_editor.dart'
    show ICodeEditorForObservableCodeEditor, ObservableCodeEditor,
        observableCodeEditor;
import '../../../../../../common/core/2d/point.dart' show Point;
import '../../../../../../common/core/range.dart' show Range;
import '../../../../../inlineCompletions/browser/model/single_text_edit_helpers.dart'
    show ITextModelForSingleTextEditHelpers, singleTextRemoveCommonPrefix;
import '../../../../../inlineCompletions/browser/view/inlineEdits/inline_edit_with_changes.dart' show InlineEditWithChanges;
import '../../../../../inlineCompletions/browser/view/inlineEdits/inline_edits_view_interface.dart'
    show IInlineEditsView, InlineEditClickEvent;
import '../theme.dart' show inlineEditIndicatorPrimaryBorder;
import '../utils/utils.dart'
    show PathBuilder, getEditorValidOverlayRect, rectToProps;

/// A buildable DOM node (or `null` element for the noop builder).
class CollapsedViewNode {
  const CollapsedViewNode(this.element);

  final Object? element;

  CollapsedViewNode keepUpdated(DisposableStore store) => this;
}

/// `n.ref<T>()` equivalent: a holder whose [element] the builder may fill.
class CollapsedViewRef {
  Object? element;
}

/// 1:1: the `n` DOM builder surface used by this view.
abstract class CollapsedViewDom {
  const CollapsedViewDom();

  CollapsedViewRef ref();
  CollapsedViewNode div(Map<String, Object?> attrs, List<Object?> children);
  CollapsedViewNode svg(
      Map<String, Object?> attrs, List<Object?> children, CollapsedViewRef ref);
  CollapsedViewNode svgElem(String tag, Map<String, Object?> attrs);

  static const CollapsedViewDom noop = _NoopCollapsedViewDom();
}

class _NoopCollapsedViewDom extends CollapsedViewDom {
  const _NoopCollapsedViewDom();

  @override
  CollapsedViewRef ref() => CollapsedViewRef();

  @override
  CollapsedViewNode div(Map<String, Object?> attrs, List<Object?> children) =>
      const CollapsedViewNode(null);

  @override
  CollapsedViewNode svg(Map<String, Object?> attrs, List<Object?> children,
          CollapsedViewRef ref) =>
      const CollapsedViewNode(null);

  @override
  CollapsedViewNode svgElem(String tag, Map<String, Object?> attrs) =>
      const CollapsedViewNode(null);
}

/// Minimal `ITextModel` adapter for `singleTextRemoveCommonPrefix`.
class _CollapsedTextModelAdapter
    implements ITextModelForSingleTextEditHelpers {
  _CollapsedTextModelAdapter(this._model);

  final dynamic _model;

  @override
  String getValueInRange(Range range, [int? endOfLinePreference]) {
    if (endOfLinePreference == null) {
      return _model.getValueInRange(range) as String;
    }
    return _model.getValueInRange(range, endOfLinePreference) as String;
  }
}

/// 1:1: `export class InlineEditsCollapsedView extends Disposable implements
/// IInlineEditsView`.
class InlineEditsCollapsedView extends Disposable implements IInlineEditsView {
  InlineEditsCollapsedView(
    this._editor,
    this._edit,
    this._accessibilityService, {
    dynamic editorObs,
    CollapsedViewDom? dom,
    Future<void> Function(List<Map<String, Object?>> keyframes,
            Map<String, Object?> options)? animateIcon,
  }) : super() {
    // In TS the observable module registers `derived` as an import side effect
    // (module-split setters); in the Dart port it is lazy, and `map(...)` relies
    // on it. Trigger the registration once before the first `.map(...)` below.
    derived<Object?, void>((IReader _) => null);

    final DisposableStore disposables = DisposableStore();
    register(disposables);
    _disposables = disposables;
    _dom = dom ?? CollapsedViewDom.noop;
    _animateIcon = animateIcon;
    _iconRef = _dom.ref();

    final dynamic ed = _editor;
    _editorObs = editorObs ??
        observableCodeEditor(ed as ICodeEditorForObservableCodeEditor);

    final IObservable<dynamic> firstEdit = _edit.map(
        (InlineEditWithChanges? inlineEdit, IReader reader) {
      final List<dynamic>? replacements =
          inlineEdit?.edit?.replacements as List<dynamic>?;
      if (replacements != null && replacements.isNotEmpty) {
        return replacements[0];
      }
      return null;
    });

    final IObservable<dynamic> startPosition =
        firstEdit.map((dynamic edit, IReader reader) {
      if (edit == null) {
        return null;
      }
      final dynamic model = ed.getModel();
      return singleTextRemoveCommonPrefix(
              edit as dynamic, _CollapsedTextModelAdapter(model))
          .range
          .getStartPosition();
    });
    final dynamic observedStartPoint = (_editorObs as dynamic)
        .observePosition(startPosition, disposables);
    startPoint = derived<Point?, void>((IReader reader) {
      final Point? point = (observedStartPoint as IObservable<Point?>).read(reader);
      if (point == null) {
        return null;
      }

      final num contentLeft =
          ((_editorObs as dynamic).layoutInfoContentLeft as IObservable<num>)
              .read(reader);
      final num scrollLeft =
          ((_editorObs as dynamic).scrollLeft as IObservable<num>).read(reader);
      return Point(contentLeft + point.x - scrollLeft, point.y);
    });

    final Object? overlayElement = _dom
        .div(<String, Object?>{
          'class': 'inline-edits-collapsed-view',
          'style': <String, Object?>{
            'position': 'absolute',
            'overflow': 'visible',
            'top': '0px',
            'left': '0px',
            'display': 'block',
          },
        }, <Object?>[
          <Object?>[getCollapsedIndicator(startPoint)],
        ])
        .keepUpdated(_disposables)
        .element;

    register(((_editorObs as dynamic).createOverlayWidget(<String, Object?>{
      'domNode': overlayElement,
      'position': constObservable<Object?>(null),
      'allowEditorOverflow': false,
      'minContentWidthInPx': constObservable<num>(0),
    })) as dynamic);

    isVisible = _edit.map((InlineEditWithChanges? inlineEdit, IReader reader) =>
        inlineEdit != null && startPoint.read(reader) != null);
  }

  final dynamic _editor;

  final IObservable<InlineEditWithChanges?> _edit;

  final dynamic _accessibilityService;

  late final DisposableStore _disposables;

  late final dynamic _editorObs;

  late final CollapsedViewDom _dom;

  late final Future<void> Function(List<Map<String, Object?>> keyframes,
      Map<String, Object?> options)? _animateIcon;

  late final CollapsedViewRef _iconRef;

  late final IObservable<Point?> startPoint;

  late final IObservable<bool> isVisible;

  late final IObservable<bool> isHovered = constObservable(false);

  @override
  IObservable<num>? get minEditorScrollHeight => null;

  @override
  Event<InlineEditClickEvent> get onDidClick => eventNone;

  Future<void> triggerAnimation() async {
    if (_accessibilityService.isMotionReduced() as bool) {
      return;
    }

    // PULSE ANIMATION:
    final Future<void> Function(List<Map<String, Object?>>,
        Map<String, Object?>)? animate = _animateIcon;
    if (animate != null) {
      await animate(<Map<String, Object?>>[
        <String, Object?>{'offset': 0.00, 'transform': 'translateY(-3px)'},
        <String, Object?>{'offset': 0.20, 'transform': 'translateY(1px)'},
        <String, Object?>{'offset': 0.36, 'transform': 'translateY(-1px)'},
        <String, Object?>{'offset': 0.52, 'transform': 'translateY(1px)'},
        <String, Object?>{'offset': 0.68, 'transform': 'translateY(-1px)'},
        <String, Object?>{'offset': 0.84, 'transform': 'translateY(1px)'},
        <String, Object?>{'offset': 1.00, 'transform': 'translateY(0px)'},
      ], <String, Object?>{'duration': 2000});
    }
  }

  CollapsedViewNode getCollapsedIndicator(IObservable<Point?> startPoint) {
    final IObservable<num> contentLeft =
        (_editorObs as dynamic).layoutInfoContentLeft as IObservable<num>;
    final IObservable<Point?> startPointTranslated = startPoint.map(
        (Point? p, IReader reader) =>
            p != null ? p.deltaX(-contentLeft.read(reader)) : null);
    final IObservable<String> iconPath = createIconPath(startPointTranslated);

    return _dom.svg(<String, Object?>{
      'class': 'collapsedView',
      'style': <String, Object?>{
        'position': 'absolute',
        ...rectToProps((IReader r) =>
            getEditorValidOverlayRect(_editorObs as ObservableCodeEditor)
                .read(r)),
        'overflow': 'hidden',
        'pointerEvents': 'none',
      },
    }, <Object?>[
      _dom.svgElem('path', <String, Object?>{
        'class': 'collapsedViewPath',
        'd': iconPath,
        'fill': asCssVariable(inlineEditIndicatorPrimaryBorder),
      }),
    ], _iconRef);
  }

  IObservable<String> createIconPath(IObservable<Point?> indicatorPoint) {
    const num width = 6;
    const num triangleHeight = 3;
    const num baseHeight = 1;

    return indicatorPoint.map((Point? point, IReader reader) {
      if (point == null) {
        return PathBuilder().build();
      }
      final Point baseTopLeft = point.deltaX(-width / 2).deltaY(-baseHeight);
      final Point baseTopRight = baseTopLeft.deltaX(width);
      final Point baseBottomLeft = baseTopLeft.deltaY(baseHeight);
      final Point baseBottomRight = baseTopRight.deltaY(baseHeight);
      final Point triangleBottomCenter =
          baseBottomLeft.deltaX(width / 2).deltaY(triangleHeight);
      return PathBuilder()
          .moveTo(baseTopLeft)
          .lineTo(baseTopRight)
          .lineTo(baseBottomRight)
          .lineTo(triangleBottomCenter)
          .lineTo(baseBottomLeft)
          .lineTo(baseTopLeft)
          .build();
    });
  }
}