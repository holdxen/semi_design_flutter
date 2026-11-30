// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/find/browser/findState.ts (333 lines).
// Translated 1:1. Do not refactor.
// Adaptations:
//   - `MATCHES_LIMIT` is local (value 10000; truth regression batch712 depends
//     on it). findModel.dart keeps its own `MATCHES_LIMIT` (19999).
//   - `NewFindReplaceState.clearSearchScope` models TS `searchScope: null`
//     (explicitly clear) because Dart cannot distinguish an explicit null from
//     an omitted optional argument.
// ---------------------------------------------------------------------------

import '../../../../base/common/event.dart' show Emitter, Event;
import '../../../../base/common/lifecycle.dart' show Disposable;
import '../../../common/core/range.dart' show Range;

const int MATCHES_LIMIT = 10000;

/// 1:1: `FindReplaceStateChangedEvent`.
class FindReplaceStateChangedEvent {
  const FindReplaceStateChangedEvent({
    required this.moveCursor,
    required this.updateHistory,
    required this.searchString,
    required this.replaceString,
    required this.isRevealed,
    required this.isReplaceRevealed,
    required this.isRegex,
    required this.wholeWord,
    required this.matchCase,
    required this.preserveCase,
    required this.searchScope,
    required this.matchesPosition,
    required this.matchesCount,
    required this.currentMatch,
    required this.loop,
    required this.isSearching,
    required this.filters,
  });

  final bool moveCursor;
  final bool updateHistory;
  final bool searchString;
  final bool replaceString;
  final bool isRevealed;
  final bool isReplaceRevealed;
  final bool isRegex;
  final bool wholeWord;
  final bool matchCase;
  final bool preserveCase;
  final bool searchScope;
  final bool matchesPosition;
  final bool matchesCount;
  final bool currentMatch;
  final bool loop;
  final bool isSearching;
  final bool filters;

  List<String> trueKeys() => <String>[
        if (moveCursor) 'moveCursor',
        if (updateHistory) 'updateHistory',
        if (searchString) 'searchString',
        if (replaceString) 'replaceString',
        if (isRevealed) 'isRevealed',
        if (isReplaceRevealed) 'isReplaceRevealed',
        if (isRegex) 'isRegex',
        if (wholeWord) 'wholeWord',
        if (matchCase) 'matchCase',
        if (preserveCase) 'preserveCase',
        if (searchScope) 'searchScope',
        if (matchesPosition) 'matchesPosition',
        if (matchesCount) 'matchesCount',
        if (currentMatch) 'currentMatch',
        if (loop) 'loop',
        if (isSearching) 'isSearching',
        if (filters) 'filters',
      ]..sort();
}

/// 1:1: `FindOptionOverride`.
class FindOptionOverride {
  const FindOptionOverride._();
  static const int NotSet = 0;
  static const int True = 1;
  static const int False = 2;
}

bool _effectiveOptionValue(int override, bool value) {
  if (override == FindOptionOverride.True) return true;
  if (override == FindOptionOverride.False) return false;
  return value;
}

/// 1:1: `INewFindReplaceState`.
class NewFindReplaceState<T extends Object> {
  NewFindReplaceState({
    this.searchString,
    this.replaceString,
    this.isRevealed,
    this.isReplaceRevealed,
    this.isRegex,
    this.isRegexOverride,
    this.wholeWord,
    this.wholeWordOverride,
    this.matchCase,
    this.matchCaseOverride,
    this.preserveCase,
    this.preserveCaseOverride,
    this.searchScope,
    this.clearSearchScope = false,
    this.loop,
    this.isSearching,
    this.filters,
  });

  final String? searchString;
  final String? replaceString;
  final bool? isRevealed;
  final bool? isReplaceRevealed;
  final bool? isRegex;
  final int? isRegexOverride;
  final bool? wholeWord;
  final int? wholeWordOverride;
  final bool? matchCase;
  final int? matchCaseOverride;
  final bool? preserveCase;
  final int? preserveCaseOverride;
  final List<Range>? searchScope;

  /// TS distinguishes `searchScope: undefined` (leave unchanged) from
  /// `searchScope: null` (clear the scope). Dart cannot tell an explicitly
  /// passed `null` from an omitted argument, so callers that want to clear the
  /// scope set this flag.
  final bool clearSearchScope;
  final bool? loop;
  final bool? isSearching;
  final T? filters;

  /// TS builds partial updates with object spread (`{ ...stateChanges, x }`).
  /// Dart needs an explicit copy that only overrides the given fields.
  NewFindReplaceState<T> copyWith({
    String? searchString,
    String? replaceString,
    bool? isRevealed,
    bool? isReplaceRevealed,
    bool? isRegex,
    int? isRegexOverride,
    bool? wholeWord,
    int? wholeWordOverride,
    bool? matchCase,
    int? matchCaseOverride,
    bool? preserveCase,
    int? preserveCaseOverride,
    List<Range>? searchScope,
    bool? clearSearchScope,
    bool? loop,
    bool? isSearching,
    T? filters,
  }) =>
      NewFindReplaceState<T>(
        searchString: searchString ?? this.searchString,
        replaceString: replaceString ?? this.replaceString,
        isRevealed: isRevealed ?? this.isRevealed,
        isReplaceRevealed: isReplaceRevealed ?? this.isReplaceRevealed,
        isRegex: isRegex ?? this.isRegex,
        isRegexOverride: isRegexOverride ?? this.isRegexOverride,
        wholeWord: wholeWord ?? this.wholeWord,
        wholeWordOverride: wholeWordOverride ?? this.wholeWordOverride,
        matchCase: matchCase ?? this.matchCase,
        matchCaseOverride: matchCaseOverride ?? this.matchCaseOverride,
        preserveCase: preserveCase ?? this.preserveCase,
        preserveCaseOverride: preserveCaseOverride ?? this.preserveCaseOverride,
        searchScope: searchScope ?? this.searchScope,
        clearSearchScope: clearSearchScope ?? this.clearSearchScope,
        loop: loop ?? this.loop,
        isSearching: isSearching ?? this.isSearching,
        filters: filters ?? this.filters,
      );
}

FindReplaceStateChangedEvent _emptyEvent(bool moveCursor, bool updateHistory) =>
    FindReplaceStateChangedEvent(
      moveCursor: moveCursor,
      updateHistory: updateHistory,
      searchString: false,
      replaceString: false,
      isRevealed: false,
      isReplaceRevealed: false,
      isRegex: false,
      wholeWord: false,
      matchCase: false,
      preserveCase: false,
      searchScope: false,
      matchesPosition: false,
      matchesCount: false,
      currentMatch: false,
      loop: false,
      isSearching: false,
      filters: false,
    );

/// 1:1: `FindReplaceState`.
class FindReplaceState<T extends Object> extends Disposable {
  late String _searchString;
  late String _replaceString;
  late bool _isRevealed;
  late bool _isReplaceRevealed;
  late bool _isRegex;
  late int _isRegexOverride;
  late bool _wholeWord;
  late int _wholeWordOverride;
  late bool _matchCase;
  late int _matchCaseOverride;
  late bool _preserveCase;
  late int _preserveCaseOverride;
  late List<Range>? _searchScope;
  late int _matchesPosition;
  late int _matchesCount;
  late Range? _currentMatch;
  late bool _loop;
  late bool _isSearching;
  late T? _filters;
  late final Emitter<FindReplaceStateChangedEvent> _onFindReplaceStateChange;

  FindReplaceState() {
    _searchString = '';
    _replaceString = '';
    _isRevealed = false;
    _isReplaceRevealed = false;
    _isRegex = false;
    _isRegexOverride = FindOptionOverride.NotSet;
    _wholeWord = false;
    _wholeWordOverride = FindOptionOverride.NotSet;
    _matchCase = false;
    _matchCaseOverride = FindOptionOverride.NotSet;
    _preserveCase = false;
    _preserveCaseOverride = FindOptionOverride.NotSet;
    _searchScope = null;
    _matchesPosition = 0;
    _matchesCount = 0;
    _currentMatch = null;
    _loop = true;
    _isSearching = false;
    _filters = null;
    _onFindReplaceStateChange = register(Emitter<FindReplaceStateChangedEvent>());
  }

  String get searchString => _searchString;
  String get replaceString => _replaceString;
  bool get isRevealed => _isRevealed;
  bool get isReplaceRevealed => _isReplaceRevealed;
  bool get isRegex => _effectiveOptionValue(_isRegexOverride, _isRegex);
  bool get wholeWord => _effectiveOptionValue(_wholeWordOverride, _wholeWord);
  bool get matchCase => _effectiveOptionValue(_matchCaseOverride, _matchCase);
  bool get preserveCase =>
      _effectiveOptionValue(_preserveCaseOverride, _preserveCase);
  bool get actualIsRegex => _isRegex;
  bool get actualWholeWord => _wholeWord;
  bool get actualMatchCase => _matchCase;
  bool get actualPreserveCase => _preserveCase;
  List<Range>? get searchScope => _searchScope;
  int get matchesPosition => _matchesPosition;
  int get matchesCount => _matchesCount;
  Range? get currentMatch => _currentMatch;
  bool get isSearching => _isSearching;
  T? get filters => _filters;
  Event<FindReplaceStateChangedEvent> get onFindReplaceStateChange =>
      _onFindReplaceStateChange.event;

  void changeMatchInfo(int matchesPosition, int matchesCount,
      [Range? currentMatch]) {
    final FindReplaceStateChangedEvent old = _emptyEvent(false, false);
    // The event is mutable in TS; here we collect changed keys and rebuild it.
    final Set<String> changed = <String>{};
    if (matchesCount == 0) matchesPosition = 0;
    if (matchesPosition > matchesCount) matchesPosition = matchesCount;
    if (_matchesPosition != matchesPosition) {
      _matchesPosition = matchesPosition;
      changed.add('matchesPosition');
    }
    if (_matchesCount != matchesCount) {
      _matchesCount = matchesCount;
      changed.add('matchesCount');
    }
    if (currentMatch != null &&
        !Range.equalsRangeStatic(_currentMatch, currentMatch)) {
      _currentMatch = currentMatch;
      changed.add('currentMatch');
    }
    if (changed.isEmpty) return;
    _onFindReplaceStateChange.fire(_withChanges(old, changed));
  }

  void change(NewFindReplaceState<T> newState, bool moveCursor,
      [bool updateHistory = true]) {
    final Set<String> changed = <String>{};
    final bool oldEffectiveIsRegex = isRegex;
    final bool oldEffectiveWholeWords = wholeWord;
    final bool oldEffectiveMatchCase = matchCase;
    final bool oldEffectivePreserveCase = preserveCase;

    if (newState.searchString != null &&
        _searchString != newState.searchString) {
      _searchString = newState.searchString!;
      changed.add('searchString');
    }
    if (newState.replaceString != null &&
        _replaceString != newState.replaceString) {
      _replaceString = newState.replaceString!;
      changed.add('replaceString');
    }
    if (newState.isRevealed != null && _isRevealed != newState.isRevealed) {
      _isRevealed = newState.isRevealed!;
      changed.add('isRevealed');
    }
    if (newState.isReplaceRevealed != null &&
        _isReplaceRevealed != newState.isReplaceRevealed) {
      _isReplaceRevealed = newState.isReplaceRevealed!;
      changed.add('isReplaceRevealed');
    }
    if (newState.isRegex != null) _isRegex = newState.isRegex!;
    if (newState.wholeWord != null) _wholeWord = newState.wholeWord!;
    if (newState.matchCase != null) _matchCase = newState.matchCase!;
    if (newState.preserveCase != null) _preserveCase = newState.preserveCase!;
    if (newState.searchScope != null || newState.clearSearchScope) {
      final bool every = newState.searchScope == null
          ? false
          : newState.searchScope!.every((Range s) =>
              _searchScope?.any((Range e) => !Range.equalsRangeStatic(e, s)) ??
              false);
      if (!every) {
        _searchScope = newState.searchScope;
        changed.add('searchScope');
      }
    }
    if (newState.loop != null && _loop != newState.loop) {
      _loop = newState.loop!;
      changed.add('loop');
    }
    if (newState.isSearching != null && _isSearching != newState.isSearching) {
      _isSearching = newState.isSearching!;
      changed.add('isSearching');
    }
    if (newState.filters != null) {
      if (_filters != null) {
        final Object? f = _filters;
        if (f is Map && f['update'] is Function) {
          Function.apply(f['update'] as Function, <Object?>[newState.filters]);
        } else {
          (f as dynamic).update(newState.filters);
        }
      } else {
        _filters = newState.filters;
      }
      changed.add('filters');
    }

    _isRegexOverride = newState.isRegexOverride ?? FindOptionOverride.NotSet;
    _wholeWordOverride = newState.wholeWordOverride ?? FindOptionOverride.NotSet;
    _matchCaseOverride = newState.matchCaseOverride ?? FindOptionOverride.NotSet;
    _preserveCaseOverride =
        newState.preserveCaseOverride ?? FindOptionOverride.NotSet;

    if (oldEffectiveIsRegex != isRegex) changed.add('isRegex');
    if (oldEffectiveWholeWords != wholeWord) changed.add('wholeWord');
    if (oldEffectiveMatchCase != matchCase) changed.add('matchCase');
    if (oldEffectivePreserveCase != preserveCase) changed.add('preserveCase');

    if (changed.isEmpty) return;
    final FindReplaceStateChangedEvent e = _withChanges(
      _emptyEvent(moveCursor, updateHistory),
      changed,
    );
    _onFindReplaceStateChange.fire(e);
  }

  FindReplaceStateChangedEvent _withChanges(
      FindReplaceStateChangedEvent base, Set<String> changed) {
    bool has(String key) => changed.contains(key);
    return FindReplaceStateChangedEvent(
      moveCursor: base.moveCursor,
      updateHistory: base.updateHistory,
      searchString: base.searchString || has('searchString'),
      replaceString: base.replaceString || has('replaceString'),
      isRevealed: base.isRevealed || has('isRevealed'),
      isReplaceRevealed: base.isReplaceRevealed || has('isReplaceRevealed'),
      isRegex: base.isRegex || has('isRegex'),
      wholeWord: base.wholeWord || has('wholeWord'),
      matchCase: base.matchCase || has('matchCase'),
      preserveCase: base.preserveCase || has('preserveCase'),
      searchScope: base.searchScope || has('searchScope'),
      matchesPosition: base.matchesPosition || has('matchesPosition'),
      matchesCount: base.matchesCount || has('matchesCount'),
      currentMatch: base.currentMatch || has('currentMatch'),
      loop: base.loop || has('loop'),
      isSearching: base.isSearching || has('isSearching'),
      filters: base.filters || has('filters'),
    );
  }

  bool canNavigateBack() => canNavigateInLoop() || matchesPosition != 1;
  bool canNavigateForward() =>
      canNavigateInLoop() || matchesPosition < matchesCount;
  bool canNavigateInLoop() => _loop || matchesCount >= MATCHES_LIMIT;
}
