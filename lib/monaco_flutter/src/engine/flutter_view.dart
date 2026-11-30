// P3 of docs/monaco_flutter_引擎接管方案.md §4: the production Flutter view.
//
// `CodeEditorWidget` treats the view as an opaque `Object` guarded by a
// `hasRealView` boolean (the spike proved the `false` branch works with no view
// at all). Returning `true` is what makes the widget actually *drive* the view:
// it appends the view's DOM node, forwards content/overlay widget registrations,
// and asks for an initial `render`.
//
// This class is the smallest object that satisfies that contract. It does not
// paint — the Flutter render object already draws from `EditorRenderTarget` — it
// records what the engine wants shown so the widget layer can act on it.
//
// Reference: the `hasRealView` branch in `code_editor_widget.dart` and the
// `IView` members it touches. `view.ts` itself stays unported by design.

import 'package:semi_design_flutter/src/monaco/base/common/event.dart'
    show Emitter, Event;
import 'package:semi_design_flutter/src/monaco/base/browser/dom.dart'
    show DomElement;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show Disposable;

/// A content/overlay/glyph-margin widget the engine wants displayed.
///
/// Opaque on purpose: the engine's widget objects are `IContentWidget`
/// carriers, and the Flutter layer renders them itself once P5 lands. Until
/// then [FlutterView] just records them in order.
typedef RegisteredEditorWidget = Object;

/// The engine-facing view for a Flutter-hosted editor.
///
/// One instance per `CodeEditorWidget`. Disposal is the widget's job (it owns
/// the view), so [dispose] only releases the emitters.
class FlutterView extends Disposable {
  FlutterView() {
    _onWillCopy = register(Emitter<Object?>());
    onWillCopy = _onWillCopy.event;
    _onWillCut = register(Emitter<Object?>());
    onWillCut = _onWillCut.event;
    _onWillPaste = register(Emitter<Object?>());
    onWillPaste = _onWillPaste.event;
  }

  /// The DOM node the engine appends into the editor container.
  ///
  /// `CodeEditorWidget` reads `view.domNode.domNode` (a `View`-shaped carrier
  /// whose `domNode` field is itself the element), so this object exposes the
  /// element under both names.
  final _ViewDomCarrier domNode = _ViewDomCarrier();

  /// Content widgets in registration order.
  final List<RegisteredEditorWidget> contentWidgets = <RegisteredEditorWidget>[];

  /// Overlay widgets in registration order.
  final List<RegisteredEditorWidget> overlayWidgets = <RegisteredEditorWidget>[];

  /// Glyph-margin widgets in registration order.
  final List<RegisteredEditorWidget> glyphMarginWidgets =
      <RegisteredEditorWidget>[];

  late final Emitter<Object?> _onWillCopy;
  late final Event<Object?> onWillCopy;
  late final Emitter<Object?> _onWillCut;
  late final Event<Object?> onWillCut;
  late final Emitter<Object?> _onWillPaste;
  late final Event<Object?> onWillPaste;

  /// Number of `render` calls the engine requested.
  ///
  /// The Flutter layer does not need the engine's frames (it paints from
  /// `markNeedsPaint`), but a counter lets tests assert the widget actually
  /// drives the view instead of silently taking the `hasRealView == false` path.
  int renderCount = 0;

  /// Whether the last `render` asked for an immediate frame.
  bool lastRenderNow = false;

  /// 1:1: `IView.render(now, atTop)`.
  void render([bool now = false, bool atTop = false]) {
    renderCount++;
    lastRenderNow = now;
  }

  /// 1:1: `IView.layout(dimension, ...)`. Recorded, not applied: the Flutter
  /// render object owns layout.
  Object? lastLayoutDimension;

  /// 1:1: `IView.layout`.
  void layout([Object? dimension]) {
    lastLayoutDimension = dimension;
  }

  /// 1:1: `IView.addContentWidget`.
  void addContentWidget(RegisteredEditorWidget widget) =>
      contentWidgets.add(widget);

  /// 1:1: `IView.removeContentWidget`.
  void removeContentWidget(RegisteredEditorWidget widget) =>
      contentWidgets.remove(widget);

  /// 1:1: `IView.addOverlayWidget`.
  void addOverlayWidget(RegisteredEditorWidget widget) =>
      overlayWidgets.add(widget);

  /// 1:1: `IView.removeOverlayWidget`.
  void removeOverlayWidget(RegisteredEditorWidget widget) =>
      overlayWidgets.remove(widget);

  /// 1:1: `IView.addGlyphMarginWidget`.
  void addGlyphMarginWidget(RegisteredEditorWidget widget) =>
      glyphMarginWidgets.add(widget);

  /// 1:1: `IView.removeGlyphMarginWidget`.
  void removeGlyphMarginWidget(RegisteredEditorWidget widget) =>
      glyphMarginWidgets.remove(widget);

  /// 1:1: `IView.focus`. The Flutter focus node answers this, so the call is
  /// recorded for the host to observe.
  bool focusRequested = false;

  /// 1:1: `IView.focus`.
  void focus() => focusRequested = true;

  /// 1:1: `IView.isFocused`. The host owns focus; this is a settable mirror.
  bool focused = false;

  /// 1:1: `IView.isFocused`.
  bool isFocused() => focused;

  /// 1:1: `IView.writeScreenReaderContent`.
  String? lastScreenReaderContent;

  /// 1:1: `IView.writeScreenReaderContent`.
  void writeScreenReaderContent(Object? reason) {
    lastScreenReaderContent = reason?.toString();
  }
}

/// Carries the view's root element under the name `CodeEditorWidget` expects.
///
/// The widget reads `view.domNode.domNode`: the outer name is the port's
/// `View`-shaped carrier convention, the inner one is the element itself.
class _ViewDomCarrier {
  final DomElement domNode = DomElement('div')..className = 'editor-view';
}
