// P1 of docs/monaco_flutter_引擎接管方案.md §4: decorations move to the engine.
//
// The component layer used to keep `List<MonacoDecoration>` and do all hit
// testing by hand in `render/decorations.dart`. The engine already has a
// tracked-range interval tree (`TextModel.deltaDecorations`) whose ranges move
// with edits — that is the behaviour the hand-rolled list could not reproduce.
//
// This adapter is the bridge the plan's P1 step calls for: it owns the engine's
// decoration ids and keeps them in sync with the component-layer value objects,
// so the renderer keeps talking `MonacoDecoration` while the truth lives in the
// model.

import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/model/text_model.dart'
    show IModelDeltaDecoration, IModelDecorationOptions;
import 'decorations_api.dart' show EditorDecorationTarget;
import '../render/decorations.dart' show MonacoDecoration;

/// The engine-side owner of the editor's decorations.
///
/// Only meaningful when [EngineFeature.model] is active: in `compat` mode the
/// controller keeps its plain list and never constructs this.
class EngineDecorationStore {
  EngineDecorationStore(this._target);

  final EditorDecorationTarget _target;

  /// Engine decoration ids currently owned by this store, in application order.
  List<String> _ids = const <String>[];

  /// The component-layer view of [_ids], rebuilt on every [apply] or refresh.
  List<MonacoDecoration> _decorations = const <MonacoDecoration>[];

  /// The styles supplied at [apply] time, in [_ids] order.
  ///
  /// The engine only tracks ranges, so the visuals have to be kept alongside
  /// and re-paired on every refresh.
  List<MonacoDecoration> _styles = const <MonacoDecoration>[];

  /// Model version the cached [_decorations] were read at.
  int _cachedVersion = -1;

  /// The renderer-facing decorations, with ranges refreshed from the model so
  /// they follow edits instead of going stale.
  ///
  /// Reads are lazy on the model version: a getter that always re-read every
  /// range would make this O(n) per frame in the render path.
  List<MonacoDecoration> get decorations {
    final int version = _target.getVersionId();
    if (version != _cachedVersion) _refresh();
    return _decorations;
  }

  /// Re-reads every tracked range from the model.
  void _refresh() {
    _cachedVersion = _target.getVersionId();
    _decorations = _readBack(_styles);
  }

  /// Replaces the whole decoration set.
  ///
  /// Follows the engine's `deltaDecorations(old, new)` contract: pass the
  /// previous ids so the tree reuses nodes, then record the new ones.
  void apply(List<MonacoDecoration> decorations) {
    final List<IModelDeltaDecoration> delta = decorations
        .map((MonacoDecoration d) => IModelDeltaDecoration(
              Range(d.startLine, d.startColumn, d.endLine, d.endColumn),
              _optionsFor(d),
            ))
        .toList();
    _ids = _target.deltaDecorations(_ids, delta);
    _styles = List<MonacoDecoration>.unmodifiable(decorations);
    _cachedVersion = -1; // force the next read to re-read from the model
    _refresh();
  }

  /// Drops every decoration.
  void clear() => apply(const <MonacoDecoration>[]);

  /// Reads the *current* ranges back out of the model.
  ///
  /// A decoration's stored range is a snapshot; the model's tracked range is
  /// the truth after edits. Rebuilding from the model is what makes decorations
  /// survive typing — the capability that motivated moving this to P1.
  List<MonacoDecoration> _readBack(List<MonacoDecoration> requested) {
    final List<MonacoDecoration> out = <MonacoDecoration>[];
    for (int i = 0; i < _ids.length && i < requested.length; i++) {
      final Range? range = _target.getDecorationRange(_ids[i]);
      final MonacoDecoration original = requested[i];
      if (range == null) {
        // The engine dropped the decoration (its range collapsed past the end
        // of the document, or the model was flushed).
        continue;
      }
      out.add(MonacoDecoration(
        startLine: range.startLineNumber,
        startColumn: range.startColumn,
        endLine: range.endLineNumber,
        endColumn: range.endColumn,
        inlineBackground: original.inlineBackground,
        wholeLineBackground: original.wholeLineBackground,
        overviewRuler: original.overviewRuler,
      ));
    }
    return out;
  }

  /// Maps a component-layer decoration onto engine options.
  ///
  /// The engine models visuals as CSS classes; the component layer carries
  /// `Color`s because Flutter paints directly. The colour is therefore kept on
  /// the `MonacoDecoration` (which the renderer reads) and the engine is told
  /// only the structural parts it needs for range tracking.
  IModelDecorationOptions _optionsFor(MonacoDecoration d) {
    return IModelDecorationOptions(
      description: 'flutter-decoration',
      isWholeLine: d.isWholeLine,
      // A whole-line decoration spans from column 1 to the line's end; the
      // engine needs `showIfCollapsed` so the highlight stays visible on an
      // empty line.
      showIfCollapsed: d.isWholeLine,
    );
  }

  /// Releases the engine decorations.
  void dispose() {
    _target.deltaDecorations(_ids, const <IModelDeltaDecoration>[]);
    _ids = const <String>[];
    _styles = const <MonacoDecoration>[];
    _decorations = const <MonacoDecoration>[];
    _cachedVersion = -1;
  }
}
