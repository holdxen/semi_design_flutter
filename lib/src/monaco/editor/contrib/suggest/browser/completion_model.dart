// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/suggest/browser/completionModel.ts
// (283 lines). Translated 1:1. Do not refactor.
//
// Adaptations: provider/distance/options contracts are carried by `dynamic`;
// `StrictCompletionItem` is the same [CompletionItem] class with its fields
// initialized by the filtering pass.
// ---------------------------------------------------------------------------

import '../../../../base/common/arrays.dart' show quickSelect;
import '../../../../base/common/char_code.dart' show CharCode;
import '../../../../base/common/filters.dart'
    show
        FuzzyScoreNS,
        FuzzyScoreOptions,
        FuzzyScorer,
        anyScore,
        fuzzyScore,
        fuzzyScoreGracefulAggressive;
import '../../../../base/common/strings.dart' show compareIgnoreCase;
import '../../../common/languages.dart' show CompletionItemKind;
import './suggest.dart' show CompletionItem;

/// 1:1: `interface ICompletionStats`.
class ICompletionStats {
  ICompletionStats(this.pLabelLen);
  final num pLabelLen;
}

/// 1:1: `class LineContext`.
class LineContext {
  LineContext(this.leadingLineContent, this.characterCountDelta);

  final String leadingLineContent;
  final int characterCountDelta;
}

/// 1:1: `const enum Refilter`.
class Refilter {
  static const int Nothing = 0;
  static const int All = 1;
  static const int Incr = 2;
  const Refilter._();
}

/// Sorted, filtered completion view model — 1:1 `class CompletionModel`.
class CompletionModel {
  CompletionModel(
    this._items,
    this._column,
    this._lineContext,
    this._wordDistance,
    this._options,
    String snippetSuggestions, [
    FuzzyScoreOptions? fuzzyScoreOptions,
    this.clipboardText,
  ])  : _fuzzyScoreOptions = fuzzyScoreOptions ?? FuzzyScoreOptions.defaultOptions {
    if (snippetSuggestions == 'top') {
      _snippetCompareFn = _compareCompletionItemsSnippetsUp;
    } else if (snippetSuggestions == 'bottom') {
      _snippetCompareFn = _compareCompletionItemsSnippetsDown;
    }
  }

  final List<CompletionItem> _items;
  final int _column;
  final dynamic _wordDistance;
  final dynamic _options;
  final FuzzyScoreOptions _fuzzyScoreOptions;
  final String? clipboardText;

  int Function(CompletionItem, CompletionItem) _snippetCompareFn =
      _compareCompletionItems;

  late LineContext _lineContext;
  int _refilterKind = Refilter.All;
  List<CompletionItem>? _filteredItems;
  Map<dynamic, List<CompletionItem>>? _itemsByProvider;
  ICompletionStats? _stats;

  /// 1:1: `get lineContext`.
  LineContext get lineContext => _lineContext;

  /// 1:1: `set lineContext(value)`.
  set lineContext(LineContext value) {
    if (_lineContext.leadingLineContent != value.leadingLineContent ||
        _lineContext.characterCountDelta != value.characterCountDelta) {
      _refilterKind = _lineContext.characterCountDelta < value.characterCountDelta &&
              _filteredItems != null
          ? Refilter.Incr
          : Refilter.All;
      _lineContext = value;
    }
  }

  /// 1:1: `get items`.
  List<CompletionItem> get items {
    _ensureCachedState();
    return _filteredItems!;
  }

  /// 1:1: `getItemsByProvider()`.
  Map<dynamic, List<CompletionItem>> getItemsByProvider() {
    _ensureCachedState();
    return _itemsByProvider!;
  }

  /// 1:1: `getIncompleteProvider()`.
  Set<dynamic> getIncompleteProvider() {
    _ensureCachedState();
    final Set<dynamic> result = <dynamic>{};
    for (final MapEntry<dynamic, List<CompletionItem>> entry
        in getItemsByProvider().entries) {
      if (entry.value.isNotEmpty &&
          (entry.value[0].container.incomplete as bool)) {
        result.add(entry.key);
      }
    }
    return result;
  }

  /// 1:1: `get stats`.
  ICompletionStats get stats {
    _ensureCachedState();
    return _stats!;
  }

  void _ensureCachedState() {
    if (_refilterKind != Refilter.Nothing) {
      _createCachedState();
    }
  }

  /// 1:1: `_createCachedState()`.
  void _createCachedState() {
    _itemsByProvider = <dynamic, List<CompletionItem>>{};
    final List<int> labelLengths = <int>[];

    final String leadingLineContent = _lineContext.leadingLineContent;
    final int characterCountDelta = _lineContext.characterCountDelta;
    String word = '';
    String wordLow = '';

    // Incrementally filter less.
    final List<CompletionItem> source =
        _refilterKind == Refilter.All ? _items : _filteredItems!;
    final List<CompletionItem> target = <CompletionItem>[];

    final FuzzyScorer scoreFn = (!_options.filterGraceful || source.length > 2000)
        ? fuzzyScore
        : fuzzyScoreGracefulAggressive;

    for (int i = 0; i < source.length; i++) {
      final CompletionItem item = source[i];

      if (item.isInvalid) {
        continue; // SKIP invalid items
      }

      final List<CompletionItem>? arr = _itemsByProvider![item.provider];
      if (arr != null) {
        arr.add(item);
      } else {
        _itemsByProvider![item.provider] = <CompletionItem>[item];
      }

      final int overwriteBefore =
          item.position.column - item.editStart.column;
      final int wordLen = overwriteBefore +
          characterCountDelta -
          (item.position.column - _column);
      if (word.length != wordLen) {
        word = wordLen == 0
            ? ''
            : leadingLineContent.substring(
                leadingLineContent.length - wordLen < 0
                    ? 0
                    : leadingLineContent.length - wordLen);
        wordLow = word.toLowerCase();
      }
      item.word = word;

      if (wordLen == 0) {
        item.score = List<int>.from(FuzzyScoreNS.Default);
      } else {
        int wordPos = 0;
        while (wordPos < overwriteBefore) {
          final int ch = word.codeUnitAt(wordPos);
          if (ch == CharCode.Space || ch == CharCode.Tab) {
            wordPos += 1;
          } else {
            break;
          }
        }

        if (wordPos >= wordLen) {
          item.score = List<int>.from(FuzzyScoreNS.Default);
        } else if (item.completion.filterText is String) {
          final String filterText = item.completion.filterText as String;
          final List<int>? match = scoreFn(word, wordLow, wordPos, filterText,
              item.filterTextLow ?? '', 0, _fuzzyScoreOptions);
          if (match == null) {
            continue; // NO match
          }
          if (compareIgnoreCase(filterText, item.textLabel) == 0) {
            item.score = match;
          } else {
            item.score = anyScore(
                word, wordLow, wordPos, item.textLabel, item.labelLow, 0);
            item.score[0] = match[0]; // use score from filterText
          }
        } else {
          final List<int>? match = scoreFn(word, wordLow, wordPos, item.textLabel,
              item.labelLow, 0, _fuzzyScoreOptions);
          if (match == null) {
            continue; // NO match
          }
          item.score = match;
        }
      }

      item.idx = i;
      item.distance = _wordDistance.distance(item.position, item.completion) as int;
      target.add(item);
      labelLengths.add(item.textLabel.length);
    }

    target.sort(_snippetCompareFn);
    _filteredItems = target;
    _refilterKind = Refilter.Nothing;
    _stats = ICompletionStats(
      labelLengths.isNotEmpty
          ? quickSelect(
              labelLengths.length - 0.85, labelLengths, (a, b) => a - b).toInt()
          : 0,
    );
  }

  /// 1:1: `_compareCompletionItems(a, b)`.
  static int _compareCompletionItems(CompletionItem a, CompletionItem b) {
    if (a.score[0] > b.score[0]) {
      return -1;
    } else if (a.score[0] < b.score[0]) {
      return 1;
    } else if (a.distance < b.distance) {
      return -1;
    } else if (a.distance > b.distance) {
      return 1;
    } else if ((a.idx ?? 0) < (b.idx ?? 0)) {
      return -1;
    } else if ((a.idx ?? 0) > (b.idx ?? 0)) {
      return 1;
    } else {
      return 0;
    }
  }

  /// 1:1: `_compareCompletionItemsSnippetsDown(a, b)`.
  static int _compareCompletionItemsSnippetsDown(
      CompletionItem a, CompletionItem b) {
    if (a.completion.kind != b.completion.kind) {
      if (a.completion.kind == CompletionItemKind.Snippet) {
        return 1;
      } else if (b.completion.kind == CompletionItemKind.Snippet) {
        return -1;
      }
    }
    return _compareCompletionItems(a, b);
  }

  /// 1:1: `_compareCompletionItemsSnippetsUp(a, b)`.
  static int _compareCompletionItemsSnippetsUp(
      CompletionItem a, CompletionItem b) {
    if (a.completion.kind != b.completion.kind) {
      if (a.completion.kind == CompletionItemKind.Snippet) {
        return -1;
      } else if (b.completion.kind == CompletionItemKind.Snippet) {
        return 1;
      }
    }
    return _compareCompletionItems(a, b);
  }
}
