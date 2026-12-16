// The layer stack: composes the layers and guarantees paint order.
//
// 1:1 reference: `view.ts`'s `_viewParts` loop. Monaco registers view parts and
// calls `prepareRender` + `render` on each; ordering is implicit in registration.
// Flutter has no such ordering, so the stack sorts by [EditorLayerKind] — which
// means the order is declared once (in the enum) and enforced everywhere.
//
// The stack also owns the two things a naive loop gets wrong:
//   * **Skip work when only the caret moved** — layers that say
//     `repaintsOnCaretOnly` are the only ones invoked, so a blink does not
//     re-shape text.
//   * **Stable ordering for equal kinds** — two layers of the same kind keep
//     their insertion order, which is how the background stack (surface then
//     current-line) is expressed.

import 'dart:ui' show Canvas, PictureRecorder;

import 'editor_layer.dart';

/// Paints the layers in [EditorLayerKind] order.
class EditorLayerStack {
  EditorLayerStack(List<EditorLayer> layers) {
    _layers.addAll(layers);
    _sort();
  }

  final List<EditorLayer> _layers = <EditorLayer>[];

  /// Insertion order within a `kind`.
  final Map<EditorLayer, int> _insertionOrder = <EditorLayer, int>{};
  int _nextInsertionOrder = 0;

  /// The layers in paint order.
  List<EditorLayer> get layers => List.unmodifiable(_layers);

  /// The kinds actually present, in paint order (useful for tests).
  List<EditorLayerKind> get kindsInPaintOrder =>
      _layers.map((EditorLayer l) => l.kind).toList();

  void _sort() {
    for (final EditorLayer layer in _layers) {
      _insertionOrder.putIfAbsent(layer, () => _nextInsertionOrder++);
    }
    _layers.sort((EditorLayer a, EditorLayer b) {
      final int byKind = a.kind.index.compareTo(b.kind.index);
      if (byKind != 0) return byKind;
      return _insertionOrder[a]!.compareTo(_insertionOrder[b]!);
    });
  }

  /// Adds a layer, keeping the stack sorted.
  void add(EditorLayer layer) {
    _layers.add(layer);
    _insertionOrder[layer] = _nextInsertionOrder++;
    _sort();
  }

  /// Removes a layer. Returns whether it was present.
  bool remove(EditorLayer layer) {
    final bool removed = _layers.remove(layer);
    if (removed) _insertionOrder.remove(layer);
    return removed;
  }

  /// Replaces the layer occupying [kind], or appends when there is none.
  void replace(EditorLayerKind kind, EditorLayer layer) {
    final int index = _layers.indexWhere((EditorLayer l) => l.kind == kind);
    if (index < 0) {
      add(layer);
      return;
    }
    final int inheritedOrder =
        _insertionOrder.remove(_layers[index]) ?? _nextInsertionOrder++;
    _layers[index] = layer;
    _insertionOrder[layer] = inheritedOrder;
    _sort();
  }

  /// Whether any layer would repaint when only the caret moved.
  bool get hasCaretOnlyLayers =>
      _layers.any((EditorLayer l) => l.repaintsOnCaretOnly);

  /// Paints one frame.
  ///
  /// [caretOnly] skips the layers that are not marked
  /// [EditorLayer.repaintsOnCaretOnly] — the renderer uses it for caret blinks.
  void paint(EditorLayerContext context, {bool caretOnly = false}) {
    for (final EditorLayer layer in _layers) {
      if (caretOnly && !layer.repaintsOnCaretOnly) continue;
      layer.paint(context);
    }
  }

  /// Paints into a fresh picture and returns it.
  ///
  /// Useful for snapshot tests and for compositing the stack into one image
  /// before handing it to the compositor.
  void paintToRecorder(
    PictureRecorder recorder,
    EditorLayerContext context, {
    bool caretOnly = false,
  }) {
    final Canvas canvas = Canvas(recorder);
    final EditorLayerContext recorded = EditorLayerContext(
      canvas: canvas,
      document: context.document,
      geometry: context.geometry,
      selection: context.selection,
      selections: context.selections,
      focused: context.focused,
      caretPositions: context.caretPositions,
      viewModel: context.viewModel,
    );
    paint(recorded, caretOnly: caretOnly);
  }

  /// Releases the layers that hold cached resources.
  void dispose() {
    for (final EditorLayer layer in _layers) {
      final Object l = layer;
      if (l is EditorViewLinesDisposable) l.disposeLayer();
    }
    _layers.clear();
    _insertionOrder.clear();
  }
}

/// Implemented by layers that own resources (cached painters, images).
///
/// A separate interface rather than a method on [EditorLayer] so the base
/// contract stays minimal and `const`-constructible.
abstract class EditorViewLinesDisposable {
  /// Releases cached resources.
  void disposeLayer();
}
