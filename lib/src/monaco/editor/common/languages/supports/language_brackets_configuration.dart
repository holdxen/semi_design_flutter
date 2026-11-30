// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/languages/supports/languageBracketsConfiguration.ts
// @bfbf12b
// Translated 1:1 from TypeScript. Do not refactor.
//
// Adaptations: TS tuple `[string, string]` -> `List<String>` (CharacterPair);
// `ReadonlyMap`/`ReadonlySet` -> `Map`/`Set` (Dart has no readonly view);
// closure-captured mutable sets mirror the source's CachedFunction value objects.
// ---------------------------------------------------------------------------

import '../../../../base/common/cache.dart' show CachedFunction;
import '../../../../base/common/strings.dart' show RegExpOptions;
import '../language_configuration.dart' show CharacterPair, LanguageConfiguration;
import './rich_edit_brackets.dart' show createBracketOrRegExp;

/// 1:1: `export class LanguageBracketsConfiguration`
class LanguageBracketsConfiguration {
  LanguageBracketsConfiguration(this.languageId, LanguageConfiguration config) {
    final List<CharacterPair> bracketPairs = config.brackets != null
        ? _filterValidBrackets(config.brackets!)
        : <CharacterPair>[];

    final CachedFunction<String, ({OpeningBracketKind info, Set<ClosingBracketKind> closing})>
        openingBracketInfos = CachedFunction((String bracket) {
      final Set<ClosingBracketKind> closing = <ClosingBracketKind>{};
      return (
        info: OpeningBracketKind(this, bracket, closing),
        closing: closing,
      );
    });
    final CachedFunction<String,
        ({
          ClosingBracketKind info,
          Set<OpeningBracketKind> opening,
          Set<OpeningBracketKind> openingColorized
        })> closingBracketInfos = CachedFunction((String bracket) {
      final Set<OpeningBracketKind> opening = <OpeningBracketKind>{};
      final Set<OpeningBracketKind> openingColorized = <OpeningBracketKind>{};
      return (
        info: ClosingBracketKind(this, bracket, opening, openingColorized),
        opening: opening,
        openingColorized: openingColorized,
      );
    });

    for (final CharacterPair pair in bracketPairs) {
      final String open = pair[0], close = pair[1];
      final opening = openingBracketInfos.get(open);
      final closing = closingBracketInfos.get(close);
      opening.closing.add(closing.info);
      closing.opening.add(opening.info);
    }

    // Treat colorized brackets as brackets, and mark them as colorized.
    final List<CharacterPair> colorizedBracketPairs = config.colorizedBracketPairs != null
        ? _filterValidBrackets(config.colorizedBracketPairs!)
        // If not configured: Take all brackets except `<` ... `>`
        : bracketPairs.where((CharacterPair p) =>
            !(p[0] == '<' && p[1] == '>')).toList();
    for (final CharacterPair pair in colorizedBracketPairs) {
      final String open = pair[0], close = pair[1];
      final opening = openingBracketInfos.get(open);
      final closing = closingBracketInfos.get(close);
      opening.closing.add(closing.info);
      closing.openingColorized.add(opening.info);
      closing.opening.add(opening.info);
    }

    _openingBrackets = <String, OpeningBracketKind>{
      for (final MapEntry<String,
              ({OpeningBracketKind info, Set<ClosingBracketKind> closing})> e
          in openingBracketInfos.cachedValues.entries)
        e.key: e.value.info,
    };
    _closingBrackets = <String, ClosingBracketKind>{
      for (final MapEntry<String,
              ({
                ClosingBracketKind info,
                Set<OpeningBracketKind> opening,
                Set<OpeningBracketKind> openingColorized
              }) > e
          in closingBracketInfos.cachedValues.entries)
        e.key: e.value.info,
    };
  }

  final String languageId;
  late final Map<String, OpeningBracketKind> _openingBrackets;
  late final Map<String, ClosingBracketKind> _closingBrackets;

  List<OpeningBracketKind> get openingBrackets =>
      _openingBrackets.values.toList();

  List<ClosingBracketKind> get closingBrackets =>
      _closingBrackets.values.toList();

  OpeningBracketKind? getOpeningBracketInfo(String bracketText) =>
      _openingBrackets[bracketText];

  ClosingBracketKind? getClosingBracketInfo(String bracketText) =>
      _closingBrackets[bracketText];

  BracketKind? getBracketInfo(String bracketText) =>
      getOpeningBracketInfo(bracketText) ?? getClosingBracketInfo(bracketText);

  RegExp getBracketRegExp([RegExpOptions? options]) {
    final List<String> brackets = <String>[
      ..._openingBrackets.keys,
      ..._closingBrackets.keys,
    ];
    return createBracketOrRegExp(brackets, options);
  }
}

/// 1:1: `filterValidBrackets`
List<CharacterPair> _filterValidBrackets(List<CharacterPair> bracketPairs) =>
    bracketPairs
        .where((CharacterPair pair) => pair[0] != '' && pair[1] != '')
        .toList();

/// 1:1: `export type BracketKind = OpeningBracketKind | ClosingBracketKind`
abstract class BracketKind {}

/// 1:1: `export class BracketKindBase`
abstract class BracketKindBase implements BracketKind {
  BracketKindBase(this.config, this.bracketText);

  final LanguageBracketsConfiguration config;
  final String bracketText;

  String get languageId => config.languageId;
}

/// 1:1: `export class OpeningBracketKind extends BracketKindBase`
class OpeningBracketKind extends BracketKindBase {
  OpeningBracketKind(
      LanguageBracketsConfiguration config, this.bracketText, this.openedBrackets)
      : super(config, bracketText);

  @override
  final String bracketText;
  final Set<ClosingBracketKind> openedBrackets;

  final bool isOpeningBracket = true;
}

/// 1:1: `export class ClosingBracketKind extends BracketKindBase`
class ClosingBracketKind extends BracketKindBase {
  ClosingBracketKind(
    LanguageBracketsConfiguration config,
    this.bracketText,
    this.openingBrackets,
    this._openingColorizedBrackets,
  ) : super(config, bracketText);

  @override
  final String bracketText;

  /// Non empty array of all opening brackets this bracket closes.
  final Set<OpeningBracketKind> openingBrackets;
  final Set<OpeningBracketKind> _openingColorizedBrackets;

  final bool isOpeningBracket = false;

  /// Checks if this bracket closes the given other bracket. If the bracket
  /// infos come from different configurations, this method returns false.
  bool closes(OpeningBracketKind other) {
    if (!identical(other.config, config)) return false;
    return openingBrackets.contains(other);
  }

  bool closesColorized(OpeningBracketKind other) {
    if (!identical(other.config, config)) return false;
    return _openingColorizedBrackets.contains(other);
  }

  List<OpeningBracketKind> getOpeningBrackets() => openingBrackets.toList();
}
