// Model-level decoration providers: the seam between `TextModel`'s decoration
// tree and decorations that are computed on demand rather than stored in it.
//
// 1:1 reference: `src/vs/editor/common/model/decorationProvider.ts` plus the two
// providers `TextModel` owns upstream:
//   * `ColorizedBracketPairsDecorationProvider`
//     (`model/bracketPairsTextModelPart/colorizedBracketPairsDecorationProvider.ts`)
//     — bracket-pair colorization;
//   * `TokenizationFontDecorationProvider`
//     (`model/tokens/tokenizationFontDecorationsProvider.ts`) — font-size /
//     line-height / font-family decorations produced by tokenization.
//
// In Upstream those providers are bound to the bracket-pairs / tokenization
// model parts and the theme. This port does not have those model parts yet, so
// the providers are adapted at the same boundary: they keep the exact
// decoration shapes (`id`, `ownerId`, `range`, `options`), owner/minimap
// filtering and class-name formulas, and read the feature-specific data
// (bracket pairs / font-token annotations) through a callback. A future
// bracket-pair or tokenization model part plugs in by supplying that callback —
// `TextModel`'s query methods (`getAllDecorations`, `getLine(s)Decorations`,
// `getDecorationsInRange`, `getCustomLineHeightsDecorations*`) then merge the
// provider decorations in the same order Upstream does.
//
// Dart difference: `IModelDecorationOptions.inlineClassName` is carried on the
// port's [DecorationOptionsLike.className] (the port's single inline CSS class
// slot); provider tests assert that slot.

import 'decorations.dart' show ModelDecoration;
import 'interval_tree.dart' show DecorationOptionsLike;
import 'range.dart';

/// 1:1: `DecorationProvider` — computed decorations for a range / the model.
abstract class DecorationProvider {
  /// 1:1: `getDecorationsInRange(range, ownerId, filterOutValidation,
  /// filterFontDecorations, onlyMinimapDecorations)`.
  List<ModelDecoration> getDecorationsInRange(
    Range range, {
    int? ownerId,
    bool filterOutValidation = false,
    bool filterFontDecorations = false,
    bool onlyMinimapDecorations = false,
  });

  /// 1:1: `getAllDecorations(ownerId, filterOutValidation,
  /// filterFontDecorations, onlyMinimapDecorations)`.
  List<ModelDecoration> getAllDecorations({
    int? ownerId,
    bool filterOutValidation = false,
    bool filterFontDecorations = false,
    bool onlyMinimapDecorations = false,
  });
}

// ---------------------------------------------------------------------------
// Bracket-pair colorization provider
// ---------------------------------------------------------------------------

/// The bracket facts `ColorizedBracketPairsDecorationProvider` needs.
///
/// Mirrors the fields of Upstream's `BracketInfo` that the provider reads:
/// `range`, `nestingLevel`, `nestingLevelOfEqualBracketType` and `isInvalid`.
class BracketPairDecorationInfo {
  const BracketPairDecorationInfo({
    required this.range,
    required this.nestingLevel,
    int? nestingLevelOfEqualBracketType,
    this.isInvalid = false,
  }) : nestingLevelOfEqualBracketType =
            nestingLevelOfEqualBracketType ?? nestingLevel;

  final Range range;

  /// 1:1: `BracketInfo.nestingLevel`.
  final int nestingLevel;

  /// 1:1: `BracketInfo.nestingLevelOfEqualBracketType`.
  final int nestingLevelOfEqualBracketType;

  /// 1:1: `BracketInfo.isInvalid` — an unexpected closing bracket.
  final bool isInvalid;
}

/// Supplies the brackets to colorize, 1:1 with the subset of
/// `IBracketPairsTextModelPart.getBracketsInRange(range, onlyColorizedBrackets)`
/// the provider calls.
typedef BracketsInRangeProvider = List<BracketPairDecorationInfo> Function(
    Range range, bool onlyColorizedBrackets);

/// 1:1: `ColorizedBracketPairsDecorationProvider`.
///
/// Upstream always creates this provider for a model; it returns an empty list
/// unless colorization is enabled, the caller passed an owner id, and the query
/// is not minimap-only. The same guards are kept here so a future
/// bracket-pair model part can supply [getBracketsInRange] without changing the
/// model queries.
class ColorizedBracketPairsDecorationProvider implements DecorationProvider {
  ColorizedBracketPairsDecorationProvider({
    required BracketsInRangeProvider getBracketsInRange,
    required int Function() getLineCount,
    bool enabled = true,
    bool independentColorPoolPerBracketType = false,
  })  : _getBracketsInRange = getBracketsInRange,
        _getLineCount = getLineCount,
        enabled = enabled,
        independentColorPoolPerBracketType =
            independentColorPoolPerBracketType;

  final BracketsInRangeProvider _getBracketsInRange;
  final int Function() _getLineCount;

  /// 1:1: `colorizationOptions.enabled`.
  bool enabled;

  /// 1:1: `colorizationOptions.independentColorPoolPerBracketType`.
  bool independentColorPoolPerBracketType;

  /// 1:1: `ColorProvider.getInlineClassName(bracket, independent)`.
  String inlineClassNameFor(BracketPairDecorationInfo bracket) {
    if (bracket.isInvalid) {
      return 'unexpected-closing-bracket';
    }
    return inlineClassNameForLevel(independentColorPoolPerBracketType
        ? bracket.nestingLevelOfEqualBracketType
        : bracket.nestingLevel);
  }

  /// 1:1: `ColorProvider.getInlineClassNameOfLevel(level)`.
  String inlineClassNameForLevel(int level) =>
      'bracket-highlighting-${level % 30}';

  @override
  List<ModelDecoration> getDecorationsInRange(
    Range range, {
    int? ownerId,
    bool filterOutValidation = false,
    bool filterFontDecorations = false,
    bool onlyMinimapDecorations = false,
  }) {
    // Upstream: bracket pair colorization decorations are not rendered in the
    // minimap; no owner id means "no colorization request"; disabled means none.
    if (onlyMinimapDecorations) return const <ModelDecoration>[];
    if (ownerId == null) return const <ModelDecoration>[];
    if (!enabled) return const <ModelDecoration>[];

    final List<BracketPairDecorationInfo> brackets =
        _getBracketsInRange(range, true);
    return <ModelDecoration>[
      for (final BracketPairDecorationInfo bracket in brackets)
        ModelDecoration(
          id: 'bracket${bracket.range}-${bracket.nestingLevel}',
          ownerId: 0,
          range: bracket.range,
          options: DecorationOptionsLike(
            description: 'BracketPairColorization',
            className: inlineClassNameFor(bracket),
          ),
        ),
    ];
  }

  @override
  List<ModelDecoration> getAllDecorations({
    int? ownerId,
    bool filterOutValidation = false,
    bool filterFontDecorations = false,
    bool onlyMinimapDecorations = false,
  }) {
    if (ownerId == null) return const <ModelDecoration>[];
    if (!enabled) return const <ModelDecoration>[];
    return getDecorationsInRange(
      Range(1, 1, _getLineCount(), 1),
      ownerId: ownerId,
      filterOutValidation: filterOutValidation,
      filterFontDecorations: filterFontDecorations,
      onlyMinimapDecorations: onlyMinimapDecorations,
    );
  }
}

// ---------------------------------------------------------------------------
// Font-token decoration provider
// ---------------------------------------------------------------------------

/// One font-token coverage span, 1:1 with the `IFontTokenAnnotation` carried by
/// Upstream's `TokenizationFontDecorationProvider`.
class FontTokenAnnotation {
  const FontTokenAnnotation({
    required this.decorationId,
    required this.range,
    this.fontFamily,
    this.fontSizeMultiplier,
    this.lineHeightMultiplier,
  });

  /// 1:1: `IFontTokenAnnotation.decorationId`.
  final String decorationId;

  final Range range;

  /// 1:1: `IFontTokenOption.fontFamily`.
  final String? fontFamily;

  /// 1:1: `IFontTokenOption.fontSizeMultiplier`.
  final double? fontSizeMultiplier;

  /// 1:1: `IFontTokenOption.lineHeightMultiplier`.
  final double? lineHeightMultiplier;
}

/// Supplies the font-token annotations intersecting [range], 1:1 with
/// `IAnnotatedString.getAnnotationsIntersecting` in Upstream's provider.
typedef FontTokenAnnotationsProvider = List<FontTokenAnnotation> Function(
    Range range);

/// 1:1: `TokenizationFontDecorationProvider` at the model-query boundary.
///
/// Upstream's provider tracks font-token annotations pushed by the tokenization
/// part and turns them into decorations:
///  * `affectsFont = !!(fontFamily || fontSizeMultiplier)`;
///  * `description: 'FontOptionDecoration'`;
///  * `lineHeight: lineHeightMultiplier`;
///  * class name `font-decoration-<family>-<multiplier>`;
///  * `filterFontDecorations` skips font-affecting entries;
///  * every produced decoration belongs to owner 0.
///
/// The port reads the annotations through [getAnnotationsInRange] so a future
/// tokenization model part can drive it without changing the model queries.
class TokenizationFontDecorationProvider implements DecorationProvider {
  TokenizationFontDecorationProvider({
    required FontTokenAnnotationsProvider getAnnotationsInRange,
    required int Function() getLineCount,
    required int Function(int lineNumber) getLineMaxColumn,
  })  : _getAnnotationsInRange = getAnnotationsInRange,
        _getLineCount = getLineCount,
        _getLineMaxColumn = getLineMaxColumn;

  final FontTokenAnnotationsProvider _getAnnotationsInRange;
  final int Function() _getLineCount;
  final int Function(int lineNumber) _getLineMaxColumn;

  /// 1:1: `classNameForFontTokenDecorations(fontFamily, fontSize)`.
  static String classNameForFontToken(String fontFamily, double fontSize) {
    return _cleanClassName(
      'font-decoration-${_sanitizeFontFamilyForClassName(fontFamily)}-${_jsNumber(fontSize)}',
    );
  }

  /// JavaScript `Number.prototype.toString` for the values that reach the class
  /// name: integral doubles render without the Dart `.0` suffix (`0`, `2`),
  /// fractional ones keep their decimal form (`1.25`, `0.5`).
  static String _jsNumber(double value) {
    if (value.isFinite && value == value.truncateToDouble()) {
      return value.toInt().toString();
    }
    return value.toString();
  }

  static String _sanitizeFontFamilyForClassName(String fontFamily) {
    final String normalized = fontFamily.toLowerCase().trim();
    if (normalized.isEmpty) return 'default';
    return _cleanClassName(normalized);
  }

  static String _cleanClassName(String className) =>
      className.replaceAll(RegExp(r'[^a-z0-9_-]', caseSensitive: false), '-');

  @override
  List<ModelDecoration> getDecorationsInRange(
    Range range, {
    int? ownerId,
    bool filterOutValidation = false,
    bool filterFontDecorations = false,
    bool onlyMinimapDecorations = false,
  }) {
    final List<FontTokenAnnotation> annotations =
        _getAnnotationsInRange(range);
    final List<ModelDecoration> decorations = <ModelDecoration>[];
    for (final FontTokenAnnotation annotation in annotations) {
      final bool affectsFont = (annotation.fontFamily != null &&
              annotation.fontFamily!.isNotEmpty) ||
          (annotation.fontSizeMultiplier != null &&
              annotation.fontSizeMultiplier != 0);
      if (!(affectsFont && filterFontDecorations)) {
        decorations.add(ModelDecoration(
          id: annotation.decorationId,
          ownerId: 0,
          range: annotation.range,
          options: DecorationOptionsLike(
            description: 'FontOptionDecoration',
            className: classNameForFontToken(
              annotation.fontFamily ?? '',
              annotation.fontSizeMultiplier ?? 0,
            ),
            lineHeight: annotation.lineHeightMultiplier,
            affectsFont: affectsFont,
          ),
        ));
      }
    }
    return decorations;
  }

  @override
  List<ModelDecoration> getAllDecorations({
    int? ownerId,
    bool filterOutValidation = false,
    bool filterFontDecorations = false,
    bool onlyMinimapDecorations = false,
  }) {
    // 1:1: upstream `getAllDecorations` delegates to `getDecorationsInRange`
    // with `[1,1 -> lineCount, maxColumn(lastLine)]`.
    final int lineCount = _getLineCount();
    return getDecorationsInRange(
      Range(1, 1, lineCount, _getLineMaxColumn(lineCount)),
      ownerId: ownerId,
      filterOutValidation: filterOutValidation,
      filterFontDecorations: filterFontDecorations,
      onlyMinimapDecorations: onlyMinimapDecorations,
    );
  }
}
