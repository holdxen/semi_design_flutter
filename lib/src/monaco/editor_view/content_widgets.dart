// Host content widgets: the Flutter-side analogue of VS Code's
// `ViewContentWidgets` view part + the `CodeEditorWidget` widget registry.
//
// Upstream references (VS Code HEAD bfbf12b35b9, 1.148.0):
//   * `editor/browser/viewParts/contentWidgets/contentWidgets.ts`
//     (`ViewContentWidgets.addWidget` :110, `setWidgetPosition` :123,
//     `removeWidget` :132, `Widget.setPosition` :272, `_layoutBoxInViewport`
//     :317, `_layoutBoxInPage` :373, `_getAnchorsCoordinates` :415,
//     `_reduceAnchorCoordinates` :439, `_prepareRenderWidget` :455,
//     `render` :564);
//   * `editor/browser/editorBrowser.ts` (`ContentWidgetPositionPreference`
//     :126, `IContentWidgetPosition` :143, `IContentWidget` :177,
//     `ICodeEditor.addContentWidget` / `layoutContentWidget` /
//     `removeContentWidget` :1177-1186);
//   * `editor/browser/widget/codeEditor/codeEditorWidget.ts`
//     (`addContentWidget` :1538, `layoutContentWidget` :1555,
//     `removeContentWidget` :1566);
//   * `editor/browser/view.ts` (`addContentWidget` :767,
//     `layoutContentWidget` :773, `removeContentWidget` :786).
//
// The port keeps the same three layers:
//   * [EditorContentWidget] is the `IContentWidget` contract (id, builder,
//     position, preferences, flags and render hooks). A Flutter `Widget`
//     builder replaces `getDomNode()`.
//   * [ContentWidgetRegistry] is the host-owned map on the editor widget
//     (`_contentWidgets` upstream): add / layout / remove, with id-based
//     replacement. Upstream has no `onDidChangeContentWidgets` event; the
//     registry is a [ChangeNotifier] so the host view (or any listener) rebuilds
//     when a widget is added, moved, replaced or removed.
//   * [ContentWidgetViewportGeometry] + [ContentWidgetPlacement] are the
//     coordinate conversion and preference selection of `_prepareRenderWidget`
//     (line/column -> viewport pixels, two-pass ABOVE/BELOW/EXACT choice,
//     `allowEditorOverflow`).
//
// `MonacoEditorView` consumes a registry through its `contentWidgetRegistry`
// prop and renders the widgets in its overlay stack.
//
// Differences from the DOM original, stated explicitly:
//   * `allowEditorOverflow` layout has no browser page to clamp against, so
//     `_layoutBoxInPage`'s page-padding checks are approximated with the editor
//     viewport for fit decisions; the horizontal `_layoutHorizontalSegmentInPage`
//     clamp is omitted (the host decides where overflow may go). Non-overflow
//     widgets still use the exact `_layoutBoxInViewport` clamp.
//   * `positionAffinity` drives content-widget placement: the view position
//     comes from `ViewModel.modelToViewPosition(..., affinity:)` (wrap
//     boundary affinity) and `_getAnchorsCoordinates` left-aligns a widget to
//     content-space `0` when `viewPosition.column == 1` and affinity is
//     `PositionAffinity.leftOfInjectedText` (`contentWidgets.ts:432`).
//     Injected-text pixel offsets inside a line come from `columnOffset`, as
//     before (`leftOfInjectedText` itself only changes the column-1 rule and
//     wrap boundary choice here).
//   * `fixedOverflowWidgets` has no Flutter counterpart; overflowing widgets
//     are always placed in the host's non-clipped overlay layer.
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import 'view_layout.dart';
import 'view_model.dart';
import 'view_zones.dart' show PositionAffinity;

/// 1:1: `ContentWidgetPositionPreference` (`editorBrowser.ts:126`).
///
/// The order is the upstream enum order; a widget lists preferences in the
/// order it would like them tried.
enum ContentWidgetPositionPreference {
  /// Place the content widget exactly at a position.
  exact,

  /// Place the content widget above a position.
  above,

  /// Place the content widget below a position.
  below,
}

/// 1:1: `IContentWidgetPosition` (`editorBrowser.ts:143`).
///
/// [position] is the anchor. [secondaryPosition] must be on the same line as
/// the primary anchor; if the widget can touch it as well, it is placed so
/// that it does (`_reduceAnchorCoordinates`). [preference] is in order of
  /// preference. [positionAffinity] is the upstream injected-text affinity;
  /// it selects wrap-boundary view placement and (for `leftOfInjectedText` at
  /// view column 1) left-aligns the anchor to content-space `0`.
@immutable
class EditorContentWidgetPosition {
  const EditorContentWidgetPosition({
    this.position,
    this.secondaryPosition,
    this.preference = const <ContentWidgetPositionPreference>[
      ContentWidgetPositionPreference.exact,
    ],
    this.positionAffinity,
  });

  /// Desired anchor in model coordinates (1-based line/column).
  ///
  /// `null` places the widget off-screen, exactly like `getPosition()`
  /// returning `null` upstream.
  final Position? position;

  /// Optional secondary anchor on the same line as [position].
  final Position? secondaryPosition;

  /// Placement preference, in order of preference. Empty means hidden.
  final List<ContentWidgetPositionPreference> preference;

  /// Upstream `positionAffinity`. When `leftOfInjectedText`, an anchor whose
  /// view position is at column 1 is left-aligned to content-space `0`
  /// (`contentWidgets.ts:432`); `left`/`null` keep normal horizontal position.
  final PositionAffinity? positionAffinity;

  /// Returns a copy with the given fields replaced.
  EditorContentWidgetPosition copyWith({
    Position? position,
    Position? secondaryPosition,
    List<ContentWidgetPositionPreference>? preference,
    PositionAffinity? positionAffinity,
    bool clearPosition = false,
    bool clearSecondaryPosition = false,
  }) {
    return EditorContentWidgetPosition(
      position: clearPosition ? null : (position ?? this.position),
      secondaryPosition: clearSecondaryPosition
          ? null
          : (secondaryPosition ?? this.secondaryPosition),
      preference: preference ?? this.preference,
      positionAffinity: positionAffinity ?? this.positionAffinity,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EditorContentWidgetPosition &&
          other.position == position &&
          other.secondaryPosition == secondaryPosition &&
          listEquals(other.preference, preference) &&
          other.positionAffinity == positionAffinity;

  @override
  int get hashCode => Object.hash(
    position,
    secondaryPosition,
    Object.hashAll(preference),
    positionAffinity,
  );

  @override
  String toString() =>
      'EditorContentWidgetPosition(position: $position, '
      'secondaryPosition: $secondaryPosition, preference: $preference, '
      'positionAffinity: $positionAffinity)';
}

/// 1:1: `IContentWidgetRenderedCoordinate` (`editorBrowser.ts:223`).
///
/// The coordinate passed to [EditorContentWidget.afterRender]: viewport-space
/// `top`/`left` for the selected placement (the same coordinate
/// `ViewContentWidgets` hands to `afterRender`).
@immutable
class ContentWidgetRenderedCoordinate {
  const ContentWidgetRenderedCoordinate({
    required this.top,
    required this.left,
  });

  final double top;
  final double left;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ContentWidgetRenderedCoordinate &&
          other.top == top &&
          other.left == left;

  @override
  int get hashCode => Object.hash(top, left);

  @override
  String toString() =>
      'ContentWidgetRenderedCoordinate(top: $top, left: $left)';
}

/// 1:1: `IContentWidget` (`editorBrowser.ts:177`).
///
/// A content widget renders near a model position (suggest, parameter hints,
/// code lenses, inline progress...). Upstream's DOM node is a Flutter [Widget]
/// built by [build]; `getPosition()` is the [position] getter.
///
/// Ownership: adding a widget to a [ContentWidgetRegistry] transfers its
/// lifecycle to the registry. Replacing its id or disposing the registry calls
/// [dispose]. Removing it hands ownership back to the caller (upstream's
/// `removeContentWidget` only detaches the node).
abstract class EditorContentWidget {
  const EditorContentWidget();

  /// 1:1: `getId()`. Stable identity; adding another widget with the same id
  /// replaces this one.
  String get id;

  /// 1:1: `getDomNode()`: build the visual representation.
  Widget build(BuildContext context);

  /// 1:1: `getPosition()`. `null` places the widget off-screen.
  EditorContentWidgetPosition? get position;

  /// 1:1: `allowEditorOverflow`. When true (and the host's `allowOverflow`
  /// option is on) the widget may leave the editor viewport and is rendered in
  /// the non-clipped overlay layer.
  bool get allowEditorOverflow => false;

  /// 1:1: `useDisplayNone`. When true the widget has no visual representation
  /// (upstream keeps its `display: none`); placement and `afterRender` still
  /// run.
  bool get useDisplayNone => false;

  /// 1:1: `suppressMouseDown`. When true, presses on the widget do not reach
  /// the editor's selection/caret handling.
  bool get suppressMouseDown => false;

  /// 1:1: `beforeRender?()`. Optional preferred dimensions; when non-null the
  /// editor places using them instead of the measured widget size.
  Size? beforeRender() => null;

  /// 1:1: `afterRender?(position, coordinate)`. Invoked after rendering with
  /// the selected preference and coordinate, or `(null, null)` when the widget
  /// is not rendered (no anchor / empty preference).
  void afterRender(
    ContentWidgetPositionPreference? position,
    ContentWidgetRenderedCoordinate? coordinate,
  ) {}

  /// Releases resources held by this widget. Called when a widget with the same
  /// id replaces it, and when the registry that owns it is disposed.
  void dispose() {}
}

/// Upstream `IContentWidgetData` (`view.ts:72`): the stored widget plus its
/// last-read position snapshot.
class ContentWidgetData {
  ContentWidgetData({required this.widget, required this.position});

  final EditorContentWidget widget;

  /// Last position the host read for [widget] (`addContentWidget` /
  /// `layoutContentWidget`). Mutable because `layoutContentWidget` updates the
  /// snapshot in place upstream (`widgetData.position = widget.getPosition()`).
  EditorContentWidgetPosition? position;

  String get id => widget.id;
}

/// Host-owned content-widget registry: the Flutter counterpart of
/// `CodeEditorWidget._contentWidgets` + `ViewContentWidgets._widgets`.
///
/// API mapping:
///   * [addContentWidget]   — `CodeEditorWidget.addContentWidget` /
///                            `ViewContentWidgets.addWidget`;
///   * [layoutContentWidget] — `CodeEditorWidget.layoutContentWidget` (the
///                            reposition "ping": re-reads `widget.position`);
///   * [removeContentWidget] — `removeContentWidget` / `removeWidget`;
///   * [moveContentWidget] / [changeContentWidgetPosition] — explicit-position
///                            conveniences (upstream has no separate move API;
///                            layout is the move);
///   * [clear] / [dispose]   — release every entry.
///
/// Upstream has no `onDidChangeContentWidgets` event; listeners registered with
/// [addListener] are notified after every add / replace / layout / move /
/// remove / clear. A no-op (removing an unknown id, laying out an unregistered
/// widget) does not notify.
class ContentWidgetRegistry extends ChangeNotifier {
  final Map<String, ContentWidgetData> _widgets = <String, ContentWidgetData>{};
  int _revision = 0;
  bool _disposed = false;

  /// Bumped whenever the registered set or a stored position changes.
  int get revision => _revision;

  /// The entries in insertion order (the upstream `_widgets` object order;
  /// replacing an id keeps its original slot, a new id appends).
  List<ContentWidgetData> get entries =>
      List<ContentWidgetData>.unmodifiable(_widgets.values);

  /// The registered widgets, in insertion order.
  Iterable<EditorContentWidget> get widgets =>
      _widgets.values.map((ContentWidgetData data) => data.widget);

  /// The number of registered widgets.
  int get length => _widgets.length;

  /// Whether nothing is registered.
  bool get isEmpty => _widgets.isEmpty;

  /// Whether [dispose] has run.
  bool get isDisposed => _disposed;

  /// The stored entry for [id], or `null`.
  ContentWidgetData? entryFor(String id) => _widgets[id];

  /// The registered widget for [id], or `null`.
  EditorContentWidget? widgetById(String id) => _widgets[id]?.widget;

  /// Whether a widget with [id] is registered.
  bool contains(String id) => _widgets.containsKey(id);

  /// The stored position snapshot for [id], or `null` when unregistered.
  EditorContentWidgetPosition? positionFor(String id) => _widgets[id]?.position;

  /// 1:1: `addContentWidget(widget)`. Reads [EditorContentWidget.position]
  /// once at add time, stores it, and overwrites the entry with the same id
  /// (upstream warns; the port replaces in place and disposes the overwritten
  /// widget object when it is a different instance).
  void addContentWidget(EditorContentWidget widget) {
    _ensureAlive();
    final EditorContentWidget? previous = _widgets[widget.id]?.widget;
    final ContentWidgetData data = ContentWidgetData(
      widget: widget,
      position: widget.position,
    );
    // Assigning to an existing key keeps the insertion-order slot, matching a
    // JS object overwrite.
    _widgets[widget.id] = data;
    _revision++;
    if (previous != null && !identical(previous, widget)) {
      previous.dispose();
    }
    notifyListeners();
  }

  /// 1:1: `layoutContentWidget(widget)`: re-read [EditorContentWidget.position]
  /// for an already-registered widget and store the new snapshot. Does nothing
  /// when the id is not registered (upstream's `hasOwnProperty` guard).
  void layoutContentWidget(EditorContentWidget widget) {
    _ensureAlive();
    final ContentWidgetData? data = _widgets[widget.id];
    if (data == null) return;
    data.position = widget.position;
    _revision++;
    notifyListeners();
  }

  /// Moves a registered widget to [position], or re-reads `widget.position`
  /// when [position] is omitted (then identical to [layoutContentWidget]).
  ///
  /// Upstream has no separate `moveContentWidget`: `layoutContentWidget` is the
  /// move. This helper covers hosts that compute the new position themselves.
  void moveContentWidget(
    EditorContentWidget widget, [
    EditorContentWidgetPosition? position,
  ]) {
    _ensureAlive();
    final ContentWidgetData? data = _widgets[widget.id];
    if (data == null) return;
    data.position = position ?? widget.position;
    _revision++;
    notifyListeners();
  }

  /// Changes the stored placement of a registered widget, including its
  /// preference list and secondary anchor ([EditorContentWidgetPosition]).
  ///
  /// A `null` [position] places the widget off-screen. Does nothing when the
  /// id is not registered.
  void changeContentWidgetPosition(
    EditorContentWidget widget,
    EditorContentWidgetPosition? position,
  ) {
    _ensureAlive();
    final ContentWidgetData? data = _widgets[widget.id];
    if (data == null) return;
    data.position = position;
    _revision++;
    notifyListeners();
  }

  /// Removes the widget with [id] (or the widget's own id when passed an
  /// [EditorContentWidget]). Returns whether an entry was removed.
  ///
  /// Upstream `removeContentWidget` silently ignores unknown ids; the port
  /// reports that as `false` without notifying. The removed widget is not
  /// disposed: ownership returns to the caller.
  bool removeContentWidget(Object widgetOrId) {
    _ensureAlive();
    final String id;
    if (widgetOrId is String) {
      id = widgetOrId;
    } else if (widgetOrId is EditorContentWidget) {
      id = widgetOrId.id;
    } else {
      throw ArgumentError.value(
        widgetOrId,
        'widgetOrId',
        'must be a widget id (String) or an EditorContentWidget',
      );
    }
    final ContentWidgetData? data = _widgets.remove(id);
    if (data == null) return false;
    _revision++;
    notifyListeners();
    return true;
  }

  /// Removes every registered widget. Does not dispose the widgets (ownership
  /// returns to the caller).
  void clear() {
    _ensureAlive();
    if (_widgets.isEmpty) return;
    _widgets.clear();
    _revision++;
    notifyListeners();
  }

  @override
  void addListener(VoidCallback listener) {
    _ensureAlive();
    super.addListener(listener);
  }

  /// Releases the registry: drops all entries, disposes the still-registered
  /// widgets, and tears down the [ChangeNotifier]. Idempotent. Mutating or
  /// listening after disposal throws a [StateError].
  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    final List<ContentWidgetData> remaining = _widgets.values.toList(
      growable: false,
    );
    _widgets.clear();
    for (final ContentWidgetData data in remaining) {
      data.widget.dispose();
    }
    super.dispose();
  }

  void _ensureAlive() {
    if (_disposed) {
      throw StateError('ContentWidgetRegistry was disposed.');
    }
  }
}

/// An anchor resolved to viewport pixels: the primary (or reduced primary +
/// secondary) anchor of `_getAnchorsCoordinates` / `_reduceAnchorCoordinates`.
@immutable
class ContentWidgetAnchor {
  const ContentWidgetAnchor({
    required this.top,
    required this.left,
    required this.height,
  });

  /// Viewport-relative top edge of the anchor line (`getVerticalOffsetForLine`
  /// minus scrollTop).
  final double top;

  /// Viewport-relative left edge of the anchor column (`anchor.left - scrollLeft`).
  final double left;

  /// Height of the anchor line.
  final double height;
}

/// One selected placement from `_prepareRenderWidget`: viewport `top`/`left`
/// plus the preference that won.
@immutable
class ContentWidgetPlacement {
  const ContentWidgetPlacement({
    required this.top,
    required this.left,
    required this.preference,
  });

  final double top;
  final double left;
  final ContentWidgetPositionPreference preference;

  ContentWidgetRenderedCoordinate get coordinate =>
      ContentWidgetRenderedCoordinate(top: top, left: left);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ContentWidgetPlacement &&
          other.top == top &&
          other.left == left &&
          other.preference == preference;

  @override
  int get hashCode => Object.hash(top, left, preference);

  @override
  String toString() =>
      'ContentWidgetPlacement(top: $top, left: $left, preference: $preference)';
}

/// Coordinate conversion + preference selection for content widgets in one
/// editor viewport.
///
/// This is the pure part of `ViewContentWidgets`:
///   * `_setPosition` / `getValidPositionPair` (validate the widget's model
///     position, drop hidden/invalid positions, convert to a view position);
///   * `_getAnchorsCoordinates` (row top minus scroll, column x minus scroll,
///     row height);
///   * `_reduceAnchorCoordinates` (touch the secondary anchor when possible);
///   * `_layoutBoxInViewport` / `_layoutBoxInPage` (fitsAbove / fitsBelow and
///     the horizontal clamp);
///   * `_prepareRenderWidget`'s two-pass preference loop.
///
/// The host view supplies [layout], the current [scrollLeft], and
/// [columnOffset] (the shaped row's column -> content-space x, so tabs,
/// inlay hints and proportional fonts agree with the caret).
@immutable
class ContentWidgetViewportGeometry {
  const ContentWidgetViewportGeometry({
    required this.layout,
    required this.document,
    required this.viewModel,
    required this.scrollLeft,
    required this.viewportWidth,
    required this.viewportHeight,
    required this.columnOffset,
    required this.typicalFullwidthCharacterWidth,
    this.contentLeft = 0,
  });

  /// Vertical/zone/custom-height layout for the frame.
  final ViewLayout layout;

  /// The model, used to validate widget positions.
  final Document document;

  /// Projection into view lines, when the view is folded/wrapped.
  final ViewModel? viewModel;

  /// Horizontal scroll offset; anchors are returned viewport-relative.
  final double scrollLeft;

  /// Viewport dimensions in logical pixels.
  final double viewportWidth;
  final double viewportHeight;

  /// Content-space x of a view column (`column - 1` style coordinates, already
  /// tab/inlay/proportional-font aware). `columnOffset(viewLine, viewColumn)`.
  final double Function(int viewLine, int viewColumn) columnOffset;

  /// `layoutInfo.contentLeft`: gutter offset of the editor view relative to
  /// the widget host (0 for `MonacoEditorView`, whose overlay is already inside
  /// the text area; a host that owns the gutter can pass its width so
  /// `EXACT` + `allowEditorOverflow` widgets can be placed in editor page
  /// coordinates like upstream).
  final double contentLeft;

  /// `FontInfo.typicalFullwidthCharacterWidth` used by
  /// `_reduceAnchorCoordinates`; the port's metrics expose one `charWidth`.
  final double typicalFullwidthCharacterWidth;

  /// The view line a model position lands on, or `null` when the position is
  /// not visible (out of the model, or hidden by a fold / hidden area).
  int? viewLineFor(Position? modelPosition, {PositionAffinity? affinity}) {
    if (modelPosition == null) return null;
    final Position validated = _validate(modelPosition);
    final ViewModel? vm = viewModel;
    if (vm == null) {
      return validated.lineNumber;
    }
    final int viewLine = vm.modelToViewPosition(
      validated,
      affinity: affinity,
    ).lineNumber;
    if (viewLine < 1 || viewLine > vm.viewLineCount) return null;
    // Collapsed/hidden model lines map to a view line that stands for another
    // model line: `modelPositionIsVisible` is false upstream, so the widget is
    // not anchored.
    if (vm.getLine(viewLine).modelLineNumber != validated.lineNumber) {
      return null;
    }
    return viewLine;
  }

  /// Resolves the primary anchor of [position] (no secondary reduction).
  ///
  /// Returns `null` when the position is `null`, hidden, or its view line is
  /// outside the viewport — the three cases upstream `_getAnchorsCoordinates`
  /// reports as "off viewport" / not visible.
  ContentWidgetAnchor? primaryAnchor(EditorContentWidgetPosition position) {
    final _ResolvedAnchor? primary = _resolve(
      position.position,
      affinity: position.positionAffinity,
    );
    return primary?.anchor;
  }

  /// Selects a placement for [position] given the measured [widgetSize].
  ///
  /// Mirrors `_prepareRenderWidget`: `null` when the widget has no position,
  /// no preference, or no visible primary anchor; otherwise the two-pass loop
  /// returns the first preference that fits (pass 1) or the first listed
  /// preference (pass 2). [allowEditorOverflow] must already be the effective
  /// value (the widget's flag AND the host's `allowOverflow` option).
  ContentWidgetPlacement? place({
    required EditorContentWidgetPosition? position,
    required Size widgetSize,
    required bool allowEditorOverflow,
  }) {
    if (position == null) return null;
    final List<ContentWidgetPositionPreference> preference =
        position.preference;
    if (preference.isEmpty) return null;

    final _ResolvedAnchor? primary = _resolve(
      position.position,
      affinity: position.positionAffinity,
    );
    if (primary == null) return null;

    final double anchorTop = primary.anchor.top;
    double anchorLeft = primary.anchor.left;
    final double anchorHeight = primary.anchor.height;

    final _ResolvedAnchor? secondary = _resolve(
      position.secondaryPosition,
      affinity: position.positionAffinity,
    );
    if (secondary != null && secondary.viewLine == primary.viewLine) {
      anchorLeft = _reduceLeft(
        primaryLeft: primary.anchor.left,
        secondaryLeft: secondary.anchor.left,
        width: widgetSize.width,
      );
    }

    final double widgetWidth = widgetSize.width;
    final double widgetHeight = widgetSize.height;
    final double aboveTop = anchorTop - widgetHeight;
    final double belowTop = anchorTop + anchorHeight;
    final bool fitsAbove;
    final bool fitsBelow;
    late double left;

    if (allowEditorOverflow) {
      // `_layoutBoxInPage` (page padding approximated with the editor viewport
      // because a Flutter host has no browser page; the horizontal page clamp
      // is the host's responsibility).
      left = anchorLeft + contentLeft;
      fitsAbove = aboveTop >= 0;
      fitsBelow = belowTop + widgetHeight <= viewportHeight;
    } else {
      // `_layoutBoxInViewport`.
      fitsAbove = anchorTop >= widgetHeight;
      fitsBelow = viewportHeight - belowTop >= widgetHeight;
      left = anchorLeft;
      if (left + widgetWidth > viewportWidth) {
        left = viewportWidth - widgetWidth;
      }
      if (left < 0) left = 0;
    }

    // Two passes, first for a perfect fit, second picks the first option.
    // `EXACT` always wins immediately in both passes; the order in which
    // preferences are tried is the widget's own order (upstream :510-545).
    for (int pass = 1; pass <= 2; pass++) {
      for (final ContentWidgetPositionPreference pref in preference) {
        switch (pref) {
          case ContentWidgetPositionPreference.above:
            if (pass == 2 || fitsAbove) {
              return ContentWidgetPlacement(
                top: aboveTop,
                left: left,
                preference: ContentWidgetPositionPreference.above,
              );
            }
            break;
          case ContentWidgetPositionPreference.below:
            if (pass == 2 || fitsBelow) {
              return ContentWidgetPlacement(
                top: belowTop,
                left: left,
                preference: ContentWidgetPositionPreference.below,
              );
            }
            break;
          case ContentWidgetPositionPreference.exact:
            return ContentWidgetPlacement(
              top: anchorTop,
              // `_prepareRenderWidgetAtExactPositionOverflowing` adds
              // `contentLeft`; a non-overflow exact widget stays at the raw
              // anchor (no viewport clamp).
              left: allowEditorOverflow ? left : anchorLeft,
              preference: ContentWidgetPositionPreference.exact,
            );
        }
      }
    }
    // Unreachable: pass 2 picks the first ABOVE/BELOW preference, and EXACT
    // returns in pass 1. Kept for analyser exhaustiveness.
    return null;
  }

  Position _validate(Position position) {
    final ViewModel? vm = viewModel;
    if (vm != null) {
      return vm.model.validatePosition(position);
    }
    final int lineCount = document.getLineCount();
    if (lineCount <= 0) return const Position(1, 1);
    final int line = position.lineNumber.clamp(1, lineCount);
    final int maxColumn = document.getLineMaxColumn(line);
    final int column = position.column.clamp(1, maxColumn);
    if (line == position.lineNumber && column == position.column) {
      return position;
    }
    return Position(line, column);
  }

  _ResolvedAnchor? _resolve(
    Position? modelPosition, {
    PositionAffinity? affinity,
  }) {
    if (modelPosition == null) return null;
    final Position validated = _validate(modelPosition);
    final int? viewLine = viewLineFor(validated, affinity: affinity);
    if (viewLine == null) return null;
    if (layout.viewLineCount <= 0 ||
        viewLine < 1 ||
        viewLine > layout.viewLineCount) {
      return null;
    }
    // `ctx.visibleRangeForPosition(position)` returns null unless the line is
    // in the current viewport's visible range.
    if (viewLine < layout.firstVisibleLine ||
        viewLine > layout.lastVisibleLine) {
      return null;
    }
    int viewColumn = validated.column;
    final ViewModel? vm = viewModel;
    if (vm != null) {
      viewColumn = vm.modelToViewPosition(
        validated,
        affinity: affinity,
      ).column;
    }
    final double top = layout.lineTop(viewLine) - layout.scrollTop;
    final double height = layout.lineHeightFor(viewLine);
    // Upstream `getCoordinates` (`contentWidgets.ts:421-437`) receives the VIEW
    // position and computes `left = position.column === 1 && affinity ===
    // PositionAffinity.LeftOfInjectedText ? 0 : horizontalPosition.left` in
    // content space (before subtracting `ctx.scrollLeft`; see `_layoutBoxInPage`
    // :384 and `_layoutBoxInViewport` :338-342). Our `ContentWidgetAnchor.left`
    // is already viewport-local (`horizontalPosition.left - scrollLeft`), so
    // upstream's content-space `0` corresponds to `-scrollLeft` here.
    final double x = viewColumn == 1 &&
            affinity == PositionAffinity.leftOfInjectedText
        ? -scrollLeft
        : columnOffset(viewLine, viewColumn) - scrollLeft;
    return _ResolvedAnchor(
      viewLine: viewLine,
      anchor: ContentWidgetAnchor(top: top, left: x, height: height),
    );
  }

  /// `_reduceAnchorCoordinates`: keep the primary anchor's top/height and move
  /// the left edge toward the secondary anchor when the widget can touch it.
  double _reduceLeft({
    required double primaryLeft,
    required double secondaryLeft,
    required double width,
  }) {
    double left = secondaryLeft;
    if (left < primaryLeft) {
      left = math.max(
        left,
        primaryLeft - width + typicalFullwidthCharacterWidth,
      );
    } else {
      left = math.min(
        left,
        primaryLeft + width - typicalFullwidthCharacterWidth,
      );
    }
    return left;
  }

  @override
  String toString() =>
      'ContentWidgetViewportGeometry(viewport: ${viewportWidth}x$viewportHeight, '
      'scrollLeft: $scrollLeft, contentLeft: $contentLeft, '
      'layout: $layout)';
}

class _ResolvedAnchor {
  const _ResolvedAnchor({required this.viewLine, required this.anchor});

  final int viewLine;
  final ContentWidgetAnchor anchor;
}
