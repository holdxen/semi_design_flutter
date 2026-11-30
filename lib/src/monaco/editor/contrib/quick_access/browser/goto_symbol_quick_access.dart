// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/quick_access/browser/
//   gotoSymbolQuickAccess.ts @bfbf12b (488 lines, **no DOM references**).
//   Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * `AbstractEditorNavigationQuickAccessProvider` (ported) base + the quick
//     pick UI are host handles; the *symbol picking* pipeline
//     (`doGetSymbolPicks`: kind-scope query splitting, fuzzy scoring with the
//     icon-offset, container boosting, deprecated tags, score/kind sorting and
//     the `@:` kind separators) is translated and replayable.
//   * `prepareQuery` / `pieceToQuery` / `scoreFuzzy2` come from the ported
//     `fuzzyScorer.dart`.
// ---------------------------------------------------------------------------

import '../../../../base/common/filters.dart' show IMatch;
import '../../../../base/common/fuzzy_scorer.dart'
    show FuzzyScore2, IPreparedQuery, pieceToQuery, scoreFuzzy2;
import '../../../../base/common/lifecycle.dart' show Disposable, IDisposable;
import '../../../../base/common/strings.dart' show format, trim;
import '../../../common/core/range.dart' show Range;
import '../../../common/languages.dart' show SymbolKinds, SymbolTag;

/// 1:1: `IGotoSymbolQuickPickItem`.
class IGotoSymbolQuickPickItem {
  IGotoSymbolQuickPickItem({
    required this.kind,
    required this.index,
    this.score,
    this.uri,
    this.symbolName,
    this.label,
    this.ariaLabel,
    this.description,
    this.range,
    this.strikethrough = false,
    this.highlights,
  });

  final int kind;
  final int index;
  num? score;
  final Object? uri;
  final String? symbolName;
  final String? label;
  final String? ariaLabel;
  final String? description;
  final ({Range decoration, Range selection})? range;
  final bool strikethrough;
  final Map<String, List<IMatch>?>? highlights;
}

/// 1:1: `IQuickPickSeparator`.
class IQuickPickSeparator {
  const IQuickPickSeparator({this.label});

  final String? label;

  Map<String, Object?> toJson() =>
      <String, Object?>{'type': 'separator', 'label': label};
}

/// 1:1: `AbstractGotoSymbolQuickAccessProvider.PREFIX` / `SCOPE_PREFIX`.
abstract final class QuickAccessSymbolPrefixes {
  static const String prefix = '@';
  static const String scopePrefix = ':';
  static const String prefixByCategory = '@:';
}

/// 1:1: `FALLBACK_NLS_SYMBOL_KIND` (property → "properties ({0})").
const String fallbackNlsSymbolKind = 'properties ({0})';

/// 1:1: `NLS_SYMBOL_KIND_CACHE` — the plural `{0}` kind labels used by the
/// `@:` separators (and by `compareByKindAndScore`).
const Map<int, String> nlsSymbolKindCache = <int, String>{
  0: 'files ({0})',
  1: 'modules ({0})',
  2: 'namespaces ({0})',
  3: 'packages ({0})',
  4: 'classes ({0})',
  5: 'methods ({0})',
  6: 'properties ({0})',
  7: 'fields ({0})',
  8: 'constructors ({0})',
  9: 'enumerations ({0})',
  10: 'interfaces ({0})',
  11: 'functions ({0})',
  12: 'variables ({0})',
  13: 'constants ({0})',
  14: 'strings ({0})',
  15: 'numbers ({0})',
  16: 'booleans ({0})',
  17: 'arrays ({0})',
  18: 'objects ({0})',
  19: 'keys ({0})',
  21: 'enumeration members ({0})',
  22: 'structs ({0})',
  23: 'events ({0})',
  24: 'operators ({0})',
  25: 'type parameters ({0})',
};

/// 1:1: `compareByScore(symbolA, symbolB)`.
int compareByScore(IGotoSymbolQuickPickItem a, IGotoSymbolQuickPickItem b) {
  return compareEntries(a, b, <Object?>['score']);
}

/// 1:1: `compareByKindAndScore(symbolA, symbolB)`.
int compareByKindAndScore(
    IGotoSymbolQuickPickItem a, IGotoSymbolQuickPickItem b) {
  return compareEntries(a, b, <Object?>['kind', 'score']);
}

/// 1:1: `compareEntries(elementA, elementB, lookFor)` — ascending, with
/// `undefined` scores treated as "no score" (JS `defaultComparator`).
int compareEntries(
    IGotoSymbolQuickPickItem a, IGotoSymbolQuickPickItem b, List<Object?> keys) {
  for (final Object? key in keys) {
    final num? valueA = key == 'score' ? a.score : a.kind.toDouble();
    final num? valueB = key == 'score' ? b.score : b.kind.toDouble();
    if (valueA == null && valueB == null) {
      continue;
    }
    if (valueA == null) {
      return -1; // a comes first (no score)
    }
    if (valueB == null) {
      return 1;
    }
    if (valueA < valueB) {
      return -1;
    } else if (valueA > valueB) {
      return 1;
    }
  }
  return 0;
}

/// The result of [doGetSymbolPicksForTest].
class SymbolPicksResult {
  const SymbolPicksResult(this.picks);

  final List<Object?> picks; // `IGotoSymbolQuickPickItem | IQuickPickSeparator`

  List<IGotoSymbolQuickPickItem> get items =>
      picks.whereType<IGotoSymbolQuickPickItem>().toList();

  List<IQuickPickSeparator> get separators =>
      picks.whereType<IQuickPickSeparator>().toList();
}

/// 1:1: `doGetSymbolPicks(symbolsPromise, query, options, token, model)`.
///
/// `symbols` is the awaited `symbolsPromise`; `options.extraContainerLabel`
/// prefixes the container label.
SymbolPicksResult doGetSymbolPicks(
  List<dynamic> symbols,
  IPreparedQuery query, {
  String? extraContainerLabel,
  bool tokenCancelled = false,
}) {
  if (tokenCancelled) {
    return const SymbolPicksResult(<Object?>[]);
  }

  final bool filterBySymbolKind =
      query.original.startsWith(QuickAccessSymbolPrefixes.scopePrefix);
  final int filterPos = filterBySymbolKind ? 1 : 0;

  // Split between symbol and container query
  IPreparedQuery symbolQuery;
  IPreparedQuery? containerQuery;
  if (query.values != null && query.values!.length > 1) {
    // `pieceToQuery` accepts a piece or a list of pieces (two overloads).
    symbolQuery = pieceToQuery(
        query.values![0]); // symbol: only match on first part
    containerQuery = pieceToQuery(
        query.values!.sublist(1)); // container: match on all but first parts
  } else {
    symbolQuery = query;
  }

  final List<IGotoSymbolQuickPickItem> filteredSymbolPicks =
      <IGotoSymbolQuickPickItem>[];

  for (int index = 0; index < symbols.length; index++) {
    final dynamic symbol = symbols[index];

    final String symbolLabel = trim(symbol.name as String);
    final int symbolKind = symbol.kind as int;
    final String symbolLabelWithIcon =
        '\$(${SymbolKinds.toIcon(symbolKind).id}) $symbolLabel';
    final int symbolLabelIconOffset =
        symbolLabelWithIcon.length - symbolLabel.length;

    String? containerLabel = symbol.containerName as String?;
    if (extraContainerLabel != null) {
      if (containerLabel != null) {
        containerLabel = '$extraContainerLabel • $containerLabel';
      } else {
        containerLabel = extraContainerLabel;
      }
    }

    num? symbolScore;
    List<IMatch>? symbolMatches;

    num? containerScore;
    List<IMatch>? containerMatches;
    // `highlights` is a quick-pick UI concern; the port keeps the match arrays
    // observable on the item for hosts that render them.
    final Map<String, List<IMatch>?> matchesForItem = <String, List<IMatch>?>{};

    if (query.original.length > filterPos) {
      // First: try to score on the entire query, it is possible that the symbol
      // matches perfectly (e.g. searching for "change log" can be a match on a
      // markdown symbol "change log"). In that case we want to skip the
      // container query altogether.
      bool skipContainerQuery = false;
      if (!identical(symbolQuery, query)) {
        final FuzzyScore2 scored = scoreFuzzy2(
          symbolLabelWithIcon,
          PreparedQueryCopy(query).withoutValues(),
          filterPos,
          symbolLabelIconOffset,
        );
        symbolScore = scored.score;
        symbolMatches = scored.matches;
        if (symbolScore != null) {
          skipContainerQuery = true; // since we consumed the query, skip any container matching
        }
      }

      // Otherwise: score on the symbol query and match on the container later
      if (symbolScore == null) {
        final FuzzyScore2 scored = scoreFuzzy2(symbolLabelWithIcon, symbolQuery,
            filterPos, symbolLabelIconOffset);
        symbolScore = scored.score;
        symbolMatches = scored.matches;
        if (symbolScore == null) {
          continue;
        }
      }

      // Score by container if specified
      if (!skipContainerQuery && containerQuery != null) {
        if (containerLabel != null && containerQuery.original.isNotEmpty) {
          final FuzzyScore2 scored = scoreFuzzy2(containerLabel, containerQuery);
          containerScore = scored.score;
          containerMatches = scored.matches;
        }

        if (containerScore == null) {
          continue;
        }

        // (both are non-null here: the null cases returned above)
        symbolScore = symbolScore + containerScore;
      }
    }

    final List<int>? symbolTags = (symbol.tags as List<Object?>?)?.cast<int>();
    final bool deprecated =
        symbolTags != null && symbolTags.contains(SymbolTag.Deprecated);

    matchesForItem['label'] = symbolMatches;
    matchesForItem['description'] = containerMatches;

    filteredSymbolPicks.add(IGotoSymbolQuickPickItem(
      index: index,
      kind: symbolKind,
      score: symbolScore,
      label: symbolLabelWithIcon,
      ariaLabel: getAriaLabelForSymbol(symbol.name as String, symbolKind),
      description: containerLabel,
      range: (
        selection: Range.collapseToStartStatic(symbol.selectionRange as Range),
        decoration: symbol.range as Range,
      ),
      uri: null,
      symbolName: symbolLabel,
      strikethrough: deprecated,
      highlights: deprecated ? null : matchesForItem,
    ));
  }

  // Sort by score
  final List<IGotoSymbolQuickPickItem> sortedFilteredSymbolPicks =
      List<IGotoSymbolQuickPickItem>.of(filteredSymbolPicks)
        ..sort((IGotoSymbolQuickPickItem a, IGotoSymbolQuickPickItem b) =>
            filterBySymbolKind
                ? compareByKindAndScore(a, b)
                : compareByScore(a, b));

  // Add separator for types
  // - @  only total number of symbols
  // - @: grouped by symbol kind
  final List<Object?> symbolPicks = <Object?>[];
  if (filterBySymbolKind) {
    int? lastSymbolKind;
    IQuickPickSeparator? lastSeparator;
    int lastSymbolKindCounter = 0;

    void updateLastSeparatorLabel() {
      if (lastSeparator != null &&
          lastSymbolKind != null &&
          lastSymbolKindCounter > 0) {
        final String template =
            nlsSymbolKindCache[lastSymbolKind] ?? fallbackNlsSymbolKind;
        final int separatorIndex = symbolPicks.indexOf(lastSeparator);
        if (separatorIndex >= 0) {
          symbolPicks[separatorIndex] = IQuickPickSeparator(
              label: format(template, <Object?>[lastSymbolKindCounter]));
        }
      }
    }

    for (final IGotoSymbolQuickPickItem symbolPick
        in sortedFilteredSymbolPicks) {
      // Found new kind
      if (lastSymbolKind != symbolPick.kind) {
        // Update last separator with number of symbols we found for kind
        updateLastSeparatorLabel();

        lastSymbolKind = symbolPick.kind;
        lastSymbolKindCounter = 1;

        // Add new separator for new kind
        lastSeparator = const IQuickPickSeparator();
        symbolPicks.add(lastSeparator);
      }
      // Existing kind, keep counting
      else {
        lastSymbolKindCounter++;
      }

      // Add to final result
      symbolPicks.add(symbolPick);
    }
    updateLastSeparatorLabel();
  } else if (sortedFilteredSymbolPicks.isNotEmpty) {
    // 1:1: the non-kind branch prefixes a total-count separator.
    symbolPicks.add(IQuickPickSeparator(
        label: 'symbols (${filteredSymbolPicks.length})'));
    symbolPicks.addAll(sortedFilteredSymbolPicks);
  }

  return SymbolPicksResult(symbolPicks);
}

/// `{ ...query, values: undefined }` (disable multi-query support).
class PreparedQueryCopy {
  PreparedQueryCopy(this._query);

  final IPreparedQuery _query;

  IPreparedQuery withoutValues() => IPreparedQuery(
        _query.original,
        _query.originalLowercase,
        _query.pathNormalized,
        _query.normalized,
        _query.normalizedLowercase,
        _query.expectContiguousMatch,
        null,
        _query.containsPathSeparator,
      );
}

/// 1:1: `getAriaLabelForSymbol(name, kind)` (from languages.ts).
///
/// The ported `SymbolKinds` exposes `toIcon`/`toCompletionKind` only, so the
/// human-readable kind name comes from [symbolKindLabel] (the source's
/// `localize` table).
String getAriaLabelForSymbol(String name, int kind) =>
    '${symbolKindLabel(kind)}, $name';

/// 1:1: the localized symbol-kind labels.
const Map<int, String> _symbolKindLabels = <int, String>{
  0: 'File',
  1: 'Module',
  2: 'Namespace',
  3: 'Package',
  4: 'Class',
  5: 'Method',
  6: 'Property',
  7: 'Field',
  8: 'Constructor',
  9: 'Enum',
  10: 'Interface',
  11: 'Function',
  12: 'Variable',
  13: 'Constant',
  14: 'String',
  15: 'Number',
  16: 'Boolean',
  17: 'Array',
  18: 'Object',
  19: 'Key',
  20: 'Null',
  21: 'EnumMember',
  22: 'Struct',
  23: 'Event',
  24: 'Operator',
  25: 'TypeParameter',
};

/// The readable label of a symbol kind.
String symbolKindLabel(int kind) => _symbolKindLabels[kind] ?? 'Unknown';

/// 1:1: `AbstractGotoSymbolQuickAccessProvider` (registration surface).
abstract class AbstractGotoSymbolQuickAccessProvider extends Disposable {
  AbstractGotoSymbolQuickAccessProvider();

  static const String PREFIX = '@';
  static const String SCOPE_PREFIX = ':';
  static const String PREFIX_BY_CATEGORY = '@:';

  IDisposable provideWithoutTextEditor(dynamic picker) => Disposable.none;
}
