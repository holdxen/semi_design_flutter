// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/find/browser/findDecorations.ts
// (348 lines). Translated 1:1. Do not refactor.
// Adaptations: editor/model/change accessor are dynamic carriers; decoration
// options are erased maps keyed by `description`. The `ModelDecorationOptions`
// identity comparisons of the TS source become `description` comparisons
// because the ported model normalizes the erased maps into fresh instances.
// `set` accepts the ported model's `FindMatch` values (duck-typed `range`) and
// `_field` also reads the ported interval-tree node fields. `FindDecorations`
// declares `implements IDisposable` (structural in TS) so it can be registered
// in a `DisposableStore`. Decoration maps carry the source's `stickiness` /
// inline / collapsed flags so decoration ranges track edits identically.
// ---------------------------------------------------------------------------

import '../../../../base/common/lifecycle.dart' show IDisposable;
import '../../../common/core/range.dart' show Range;
import '../../../common/model.dart' show TrackedRangeStickiness;

String _themeColorFromId(String id) => 'color:$id';

/// Reads `obj[key]` from an erased map, or the source field for the ported
/// model's decoration/internals objects (interval-tree nodes expose `id`,
/// `range` and `options`). The TS source reads real fields; batch714 used
/// map-shaped fakes, so both shapes are accepted.
Object? _field(Object? obj, String key) {
  if (obj is Map) return obj[key];
  if (obj == null) return null;
  switch (key) {
    case 'options':
      return (obj as dynamic).options;
    case 'id':
      return (obj as dynamic).id;
  }
  return null;
}

/// 1:1: `FindMatch` (erased carrier).
class FindMatch {
  FindMatch(this.range);
  final Range range;
}

/// 1:1: `FindDecorations`.
class FindDecorations implements IDisposable {
  FindDecorations(this._editor) {
    _startPosition = _editor.getPosition() as dynamic;
  }

  final dynamic _editor;
  List<String> _decorations = <String>[];
  List<String> _overviewRulerApproximateDecorations = <String>[];
  List<String> _findScopeDecorationIds = <String>[];
  String? _rangeHighlightDecorationId;
  String? _highlightedDecorationId;
  late dynamic _startPosition;

  static const String overviewRulerFindMatchForeground = 'overview';
  static const String minimapFindMatch = 'minimapFindMatch';

  static final Map<String, Object?> _currentFindMatchDecoration =
      <String, Object?>{
    'description': 'current-find-match',
    'stickiness': TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges,
    'zIndex': 13,
    'className': 'currentFindMatch',
    'inlineClassName': 'currentFindMatchInline',
    'showIfCollapsed': true,
    'overviewRulerColor': _themeColorFromId(overviewRulerFindMatchForeground),
  };
  static final Map<String, Object?> _findMatchDecoration = <String, Object?>{
    'description': 'find-match',
    'stickiness': TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges,
    'zIndex': 10,
    'className': 'findMatch',
    'inlineClassName': 'findMatchInline',
    'showIfCollapsed': true,
    'overviewRulerColor': _themeColorFromId(overviewRulerFindMatchForeground),
  };
  static final Map<String, Object?> _findMatchNoOverviewDecoration =
      <String, Object?>{
    'description': 'find-match-no-overview',
    'stickiness': TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges,
    'className': 'findMatch',
    'showIfCollapsed': true,
  };
  static final Map<String, Object?> _findMatchOnlyOverviewDecoration =
      <String, Object?>{
    'description': 'find-match-only-overview',
    'stickiness': TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges,
    'overviewRulerColor': _themeColorFromId(overviewRulerFindMatchForeground),
  };
  static final Map<String, Object?> _rangeHighlightDecoration =
      <String, Object?>{
    'description': 'find-range-highlight',
    'stickiness': TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges,
    'className': 'rangeHighlight',
    'isWholeLine': true,
  };
  static final Map<String, Object?> _findScopeDecoration = <String, Object?>{
    'description': 'find-scope',
    'className': 'findScope',
    'isWholeLine': true,
  };

  void dispose() {
    _editor.removeDecorations(_allDecorations());
    reset();
  }

  void reset() {
    _decorations = <String>[];
    _overviewRulerApproximateDecorations = <String>[];
    _findScopeDecorationIds = <String>[];
    _rangeHighlightDecorationId = null;
    _highlightedDecorationId = null;
  }

  int getCount() => _decorations.length;

  Range? getFindScope() {
    if (_findScopeDecorationIds.isNotEmpty) {
      return _editor.getModel().getDecorationRange(_findScopeDecorationIds[0])
          as Range?;
    }
    return null;
  }

  List<Range>? getFindScopes() {
    if (_findScopeDecorationIds.isNotEmpty) {
      final List<Range> scopes = _findScopeDecorationIds
          .map((String id) => _editor.getModel().getDecorationRange(id) as Range?)
          .where((Range? r) => r != null)
          .cast<Range>()
          .toList();
      if (scopes.isNotEmpty) return scopes;
    }
    return null;
  }

  dynamic getStartPosition() => _startPosition;

  void setStartPosition(dynamic newStartPosition) {
    _startPosition = newStartPosition;
    setCurrentFindMatch(null);
  }

  int _getDecorationIndex(String decorationId) {
    final int index = _decorations.indexOf(decorationId);
    return index >= 0 ? index + 1 : 1;
  }

  Range? getDecorationRangeAt(int index) {
    final String? id = index < _decorations.length ? _decorations[index] : null;
    if (id != null) return _editor.getModel().getDecorationRange(id) as Range?;
    return null;
  }

  Object? _descriptionOf(Object? opts) => opts is Map
      ? opts['description']
      : (opts == null ? null : (opts as dynamic).description);

  int getCurrentMatchesPosition(Range desiredRange) {
    final List<dynamic> candidates =
        (_editor.getModel().getDecorationsInRange(desiredRange) as List<dynamic>);
    for (final dynamic candidate in candidates) {
      final Object? opts = _field(candidate as Object?, 'options');
      // TS compares the registered ModelDecorationOptions instances; the
      // ported model normalizes the erased option maps into fresh instances,
      // so compare their stable `description` instead.
      final Object? description = _descriptionOf(opts);
      if (description == 'find-match' ||
          description == 'find-match-no-overview' ||
          description == 'current-find-match') {
        return _getDecorationIndex(_field(candidate as Object?, 'id') as String);
      }
    }
    return 0;
  }

  int setCurrentFindMatch(Range? nextMatch) {
    String? newCurrentDecorationId;
    int matchPosition = 0;
    if (nextMatch != null) {
      for (int i = 0; i < _decorations.length; i++) {
        final Range? range =
            _editor.getModel().getDecorationRange(_decorations[i]) as Range?;
        if (nextMatch.equalsRange(range)) {
          newCurrentDecorationId = _decorations[i];
          matchPosition = i + 1;
          break;
        }
      }
    }
    if (_highlightedDecorationId != null || newCurrentDecorationId != null) {
      _editor.changeDecorations((dynamic accessor) {
        if (_highlightedDecorationId != null) {
          accessor.changeDecorationOptions(
              _highlightedDecorationId, _findMatchDecoration);
          _highlightedDecorationId = null;
        }
        if (newCurrentDecorationId != null) {
          _highlightedDecorationId = newCurrentDecorationId;
          accessor.changeDecorationOptions(
              _highlightedDecorationId, _currentFindMatchDecoration);
        }
        if (_rangeHighlightDecorationId != null) {
          accessor.removeDecoration(_rangeHighlightDecorationId);
          _rangeHighlightDecorationId = null;
        }
        if (newCurrentDecorationId != null) {
          Range rng = _editor
              .getModel()
              .getDecorationRange(newCurrentDecorationId) as Range;
          if (rng.startLineNumber != rng.endLineNumber && rng.endColumn == 1) {
            final int lineBeforeEnd = rng.endLineNumber - 1;
            final int maxColumn =
                _editor.getModel().getLineMaxColumn(lineBeforeEnd) as int;
            rng = Range(rng.startLineNumber, rng.startColumn,
                lineBeforeEnd, maxColumn);
          }
          _rangeHighlightDecorationId = accessor.addDecoration(
              rng, _rangeHighlightDecoration) as String;
        }
      });
    }
    return matchPosition;
  }

  void set(List<dynamic> findMatches, List<Range>? findScopes) {
    _editor.changeDecorations((dynamic accessor) {
      Map<String, Object?> findMatchesOptions = _findMatchDecoration;
      final List<Object?> newOverviewRulerApproximateDecorations = <Object?>[];
      if (findMatches.length > 1000) {
        findMatchesOptions = _findMatchNoOverviewDecoration;
        final int lineCount = _editor.getModel().getLineCount() as int;
        final num height = (_editor.getLayoutInfo() as Map<String, Object?>)['height'] as num;
        final num approxPixelsPerLine = height / lineCount;
        final int mergeLinesDelta =
            <num>[2, (3 / approxPixelsPerLine).ceil()].reduce((num a, num b) => a > b ? a : b) as int;
        final Range firstRange = findMatches[0].range as Range;
        int prevStartLineNumber = firstRange.startLineNumber;
        int prevEndLineNumber = firstRange.endLineNumber;
        for (int i = 1; i < findMatches.length; i++) {
          final Range range = findMatches[i].range as Range;
          if (prevEndLineNumber + mergeLinesDelta >= range.startLineNumber) {
            if (range.endLineNumber > prevEndLineNumber) {
              prevEndLineNumber = range.endLineNumber;
            }
          } else {
            newOverviewRulerApproximateDecorations.add(<String, Object?>{
              'range': Range(prevStartLineNumber, 1, prevEndLineNumber, 1),
              'options': _findMatchOnlyOverviewDecoration,
            });
            prevStartLineNumber = range.startLineNumber;
            prevEndLineNumber = range.endLineNumber;
          }
        }
        newOverviewRulerApproximateDecorations.add(<String, Object?>{
          'range': Range(prevStartLineNumber, 1, prevEndLineNumber, 1),
          'options': _findMatchOnlyOverviewDecoration,
        });
      }
      final List<Object?> newFindMatchesDecorations = findMatches
          .map((dynamic m) => <String, Object?>{
                'range': m.range,
                'options': findMatchesOptions,
              })
          .toList();
      _decorations = (accessor.deltaDecorations(
              _decorations, newFindMatchesDecorations) as List<Object?>)
          .cast<String>();
      _overviewRulerApproximateDecorations = (accessor.deltaDecorations(
              _overviewRulerApproximateDecorations,
              newOverviewRulerApproximateDecorations) as List<Object?>)
          .cast<String>();
      if (_rangeHighlightDecorationId != null) {
        accessor.removeDecoration(_rangeHighlightDecorationId);
        _rangeHighlightDecorationId = null;
      }
      if (_findScopeDecorationIds.isNotEmpty) {
        for (final String id in _findScopeDecorationIds) {
          accessor.removeDecoration(id);
        }
        _findScopeDecorationIds = <String>[];
      }
      if (findScopes != null && findScopes.isNotEmpty) {
        _findScopeDecorationIds = findScopes
            .map((Range scope) =>
                accessor.addDecoration(scope, _findScopeDecoration) as String)
            .toList();
      }
    });
  }

  Range? matchBeforePosition(dynamic position) {
    if (_decorations.isEmpty) return null;
    for (int i = _decorations.length - 1; i >= 0; i--) {
      final Range? r =
          _editor.getModel().getDecorationRange(_decorations[i]) as Range?;
      if (r == null || r.endLineNumber > position.lineNumber) continue;
      if (r.endLineNumber < position.lineNumber) return r;
      if (r.endColumn > position.column) continue;
      return r;
    }
    return _editor.getModel().getDecorationRange(_decorations.last) as Range?;
  }

  Range? matchAfterPosition(dynamic position) {
    if (_decorations.isEmpty) return null;
    for (final String id in _decorations) {
      final Range? r = _editor.getModel().getDecorationRange(id) as Range?;
      if (r == null || r.startLineNumber < position.lineNumber) continue;
      if (r.startLineNumber > position.lineNumber) return r;
      if (r.startColumn < position.column) continue;
      return r;
    }
    return _editor.getModel().getDecorationRange(_decorations.first) as Range?;
  }

  List<String> _allDecorations() {
    final List<String> result = <String>[]
      ..addAll(_decorations)
      ..addAll(_overviewRulerApproximateDecorations)
      ..addAll(_findScopeDecorationIds);
    if (_rangeHighlightDecorationId != null) {
      result.add(_rangeHighlightDecorationId!);
    }
    return result;
  }
}
