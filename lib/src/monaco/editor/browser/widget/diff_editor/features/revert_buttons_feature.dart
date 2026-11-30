// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/widget/diff_editor/features/revertButtonsFeature.ts
// (180 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../../../base/browser/dom.dart' as dom
    show DomElement, EventType, addDisposableListener, document;
import '../../../../../base/common/lifecycle.dart' show Disposable, toDisposable;
import '../../../../../base/common/observable.dart'
    show autorunWithStore, derived;
import '../../../../../nls.dart' show localize;
import '../../../../common/core/range.dart' show Range;
import '../../../../common/core/ranges/line_range.dart' show LineRange, LineRangeSet;
import '../../../../common/diff/range_mapping.dart' show LineRangeMapping;
import '../../../../common/model.dart' show GlyphMarginLane;

/// 1:1: `export class RevertButton`.
class RevertButton extends Disposable {
  RevertButton(this._lineNumber, this._widget, this._diffs, this._revertSelection)
      : super() {
    _id = 'revertButton${RevertButton.counter++}';
    _domNode = dom.document.createElement('div');
    _domNode.className = 'revertButton';
    _domNode.setAttribute(
      'title',
      _revertSelection
          ? localize('revertSelectedChanges', 'Revert Selected Changes')
          : localize('revertChange', 'Revert Change'),
    );
    _domNode.appendChild(dom.document.createElement('span'));

    register(dom.addDisposableListener(
        _domNode, dom.EventType.MOUSE_DOWN, (Object e) {
      if ((e as dynamic).button != 2) {
        (e as dynamic).stopPropagation();
        (e as dynamic).preventDefault();
      }
    }));
    register(dom.addDisposableListener(_domNode, dom.EventType.MOUSE_UP, (Object e) {
      (e as dynamic).stopPropagation();
      (e as dynamic).preventDefault();
    }));
    register(dom.addDisposableListener(_domNode, dom.EventType.CLICK, (Object e) {
      final Object diffs = _diffs;
      if (diffs is LineRangeMapping) {
        (_widget as dynamic).revert(diffs);
      } else {
        (_widget as dynamic).revertRangeMappings(diffs);
      }
      (e as dynamic).stopPropagation();
      (e as dynamic).preventDefault();
    }));
  }

  static int counter = 0;

  final int _lineNumber;
  final Object _widget;
  final Object _diffs;
  final bool _revertSelection;
  late final String _id;
  late final dom.DomElement _domNode;

  String getId() => _id;

  dom.DomElement getDomNode() => _domNode;

  Object getPosition() => <String, Object?>{
        'lane': GlyphMarginLane.Right,
        'range': <String, Object?>{
          'startColumn': 1,
          'startLineNumber': _lineNumber,
          'endColumn': 1,
          'endLineNumber': _lineNumber,
        },
        'zIndex': 10001,
      };
}

/// 1:1: `export class RevertButtonsFeature`.
class RevertButtonsFeature extends Disposable {
  RevertButtonsFeature(
    this._editors,
    this._diffModel,
    this._options,
    this._widget,
  ) : super() {
    _selectedDiffs = derived<Object, Object>((Object reader) {
      final Object? m = (_diffModel as dynamic).read(reader);
      final Object? diff = m == null ? null : (m as dynamic).diff.read(reader);
      if (diff == null) return <Object>[];
      final List<dynamic> selections =
          (_editors as dynamic).modifiedSelections.read(reader) as List<dynamic>;
      if (selections.every((dynamic s) => s.isEmpty())) return <Object>[];
      final LineRangeSet selectedLineNumbers =
          LineRangeSet(selections.map((dynamic s) => LineRange.fromRangeInclusive(s as Range)).toList());
      final List<dynamic> mappings = (diff as dynamic).mappings as List<dynamic>;
      final List<Object> result = <Object>[];
      for (final dynamic mapping in mappings) {
        final Object? inner = mapping.lineRangeMapping.innerChanges;
        if (inner == null || !selectedLineNumbers.intersects(mapping.lineRangeMapping)) continue;
        final List<Object> rangeMappings = (inner as List<dynamic>)
            .where((dynamic c) => selections.any((dynamic s) =>
                Range.areIntersecting(c.modifiedRange as Range, s as Range)))
            .cast<Object>()
            .toList();
        result.add(<String, Object?>{'mapping': mapping, 'rangeMappings': rangeMappings});
      }
      if (result.isEmpty ||
          result.every((Object r) =>
              ((r as Map<String, Object?>)['rangeMappings'] as List).isEmpty)) {
        return <Object>[];
      }
      return result;
    });

    register(autorunWithStore((dynamic reader, dynamic store) {
      if (!((_options as dynamic).shouldRenderOldRevertArrows.read(reader) as bool)) return;
      final Object? model = (_diffModel as dynamic).read(reader);
      final Object? diff = model == null ? null : (model as dynamic).diff.read(reader);
      if (model == null || diff == null) return;
      if ((model as dynamic).movedTextToCompare.read(reader) == true) return;

      final List<Object> glyphWidgetsModified = <Object>[];
      final List<dynamic> selectedDiffs = (_selectedDiffs as dynamic).read(reader) as List<dynamic>;
      if (selectedDiffs.isNotEmpty) {
        final List<dynamic> selections =
            (_editors as dynamic).modifiedSelections.read(reader) as List<dynamic>;
        final RevertButton btn = store.add(RevertButton(
          (selections.last as dynamic).positionLineNumber as int,
          _widget,
          selectedDiffs.expand((dynamic d) => d.rangeMappings as List<dynamic>).toList(),
          true,
        ));
        (_editors as dynamic).modified.addGlyphMarginWidget(btn);
        glyphWidgetsModified.add(btn);
      }
      for (final dynamic m in (diff as dynamic).mappings as List<dynamic>) {
        if (selectedDiffs.any((dynamic d) =>
            identical(d['mapping'], m))) continue;
        final Object mapping = m.lineRangeMapping;
        if ((mapping as dynamic).modified.isEmpty ||
            (mapping as dynamic).innerChanges == null) continue;
        final RevertButton btn = store.add(RevertButton(
          (mapping as dynamic).modified.startLineNumber as int,
          _widget,
          mapping,
          false,
        ));
        (_editors as dynamic).modified.addGlyphMarginWidget(btn);
        glyphWidgetsModified.add(btn);
      }
      store.add(toDisposable(() {
        for (final Object w in glyphWidgetsModified) {
          (_editors as dynamic).modified.removeGlyphMarginWidget(w);
        }
      }));
    }));
  }

  final Object _editors;
  final Object _diffModel;
  final Object _options;
  final Object _widget;
  late final Object _selectedDiffs;
}
