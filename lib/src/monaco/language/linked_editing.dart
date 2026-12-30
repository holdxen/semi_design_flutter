// Linked-editing range providers and their feature service.
//
// Mirrors upstream `getLinkedEditingRanges` (linkedEditing.ts): providers are
// asked in priority order and the first one that returns a non-null result with
// at least one range wins. A null, empty or failing result falls through to the
// next provider; results arriving after cancellation are dropped.
//
// Word patterns: upstream's `LinkedEditingRanges.wordPattern` is a JavaScript
// `RegExp` and the language configuration's `wordPattern` is compiled to one by
// `LanguageConfiguration.getWordDefinition()`. Dart's [RegExp] implements most
// of the JS syntax (character classes, lookahead/lookbehind, named groups);
// [compileLinkedEditingWordPattern] covers the remaining differences (JS
// `/source/flags` literals, `\p{...}` needing Unicode mode, and gracefully
// disabling the restriction when a pattern cannot be compiled). The match rule
// is upstream's: the *first* match of the pattern must cover the whole
// reference value (see [linkedEditingWordPatternMatches]).
import '../controller/monaco_editor_controller.dart';
import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import 'language_features.dart';

/// Mirrors upstream `LinkedEditingRanges`.
///
/// The provider contract requires [ranges] to have identical length and text
/// content and to not overlap; the service passes them through unchanged, just
/// like upstream (the caller/editor enforces the contract while editing).
class LinkedEditingRanges {
  const LinkedEditingRanges({required this.ranges, this.wordPattern})
    : wordPatternSource = null;

  /// Builds ranges from a JS-style regex source string.
  ///
  /// Dart providers normally pass a [RegExp] through [wordPattern]. This
  /// constructor exists for hosts that receive a regex source from JS/JSON
  /// (for example a language contribution); [compileLinkedEditingWordPattern]
  /// converts it and falls back to `null` (no restriction) for unsupported
  /// constructs. Explicit [wordPattern] still wins when both are supplied by a
  /// host that mixes the two APIs.
  const LinkedEditingRanges.fromSource({
    required this.ranges,
    this.wordPattern,
    this.wordPatternSource,
  });

  final List<Range> ranges;

  /// Optional word pattern describing valid contents for [ranges]. When null,
  /// the language configuration's word pattern applies.
  final RegExp? wordPattern;

  /// Optional JS-style word regex source (for example `/[\w-]+/i` or a raw
  /// pattern string). Used when [wordPattern] is null; compiled by
  /// [compileLinkedEditingWordPattern].
  final String? wordPatternSource;
}

/// Compiles a JS-style word regex into a Dart [RegExp], or returns null when
/// there is no pattern.
///
/// Supported inputs:
///  * `null`/empty → no restriction (`null`);
///  * a JS regex literal `/source/flags` — `i`, `m`, `s` and `u`/`v` map to
///    Dart's `caseSensitive`, `multiLine`, `dotAll` and `unicode` flags; the
///    stateful `g`/`y` flags are accepted and ignored because linked editing
///    only asks for the first match;
///  * a raw pattern source (the shape used by `LanguageConfiguration.wordPattern`
///    and `.fromSource`).
///
/// Dart and JS regex syntax agree for the constructs linked editing uses
/// (character classes, quantifiers, alternation, lookaround and named groups).
/// Dart does not understand PCRE-only constructs such as `\A`, `\Z`,
/// `(?P<name>...)` or `(*...)`; if compilation fails the helper returns `null`
/// so the session degrades to "no word restriction" instead of breaking.
/// `\p{...}`/`\P{...}` require Unicode mode in Dart, so a pattern using them is
/// retried with `unicode: true` (matching JS `/u`).
RegExp? compileLinkedEditingWordPattern(String? pattern, {String flags = ''}) {
  if (pattern == null) return null;
  String source = pattern.trim();
  if (source.isEmpty) return null;

  bool caseSensitive = true;
  bool multiLine = false;
  bool dotAll = false;
  bool unicode = false;
  bool parsedLiteral = false;

  // A JS regex literal is `/body/flags` with flags drawn from the JS flag set
  // (an empty flag list is valid: `/^abc$/`). Require at least one character
  // of body so a bare "//" is treated as a raw pattern instead of an empty
  // literal.
  if (source.length >= 3 && source.startsWith('/')) {
    final int lastSlash = source.lastIndexOf('/');
    if (lastSlash > 0) {
      final String literalFlags = source.substring(lastSlash + 1);
      if (RegExp(r'^[dgimsuvy]*$').hasMatch(literalFlags)) {
        source = source.substring(1, lastSlash);
        parsedLiteral = true;
        caseSensitive = !literalFlags.contains('i');
        multiLine = literalFlags.contains('m');
        dotAll = literalFlags.contains('s');
        unicode = literalFlags.contains('u') || literalFlags.contains('v');
      }
    }
  }
  if (!parsedLiteral && flags.isNotEmpty) {
    // Language-configuration word patterns are raw sources whose JavaScript
    // flags are carried separately (`LanguageConfiguration.wordPatternFlags`).
    // Only `i`/`m`/`s`/`u`/`v` change a first-match check; `g`/`y`/`d` are
    // accepted and ignored like the literal parsing above.
    if (RegExp(r'^[dgimsuvy]*$').hasMatch(flags)) {
      caseSensitive = !flags.contains('i');
      multiLine = flags.contains('m');
      dotAll = flags.contains('s');
      unicode = flags.contains('u') || flags.contains('v');
    }
  }

  RegExp? compile({required bool unicodeMode}) {
    try {
      return RegExp(
        source,
        caseSensitive: caseSensitive,
        multiLine: multiLine,
        dotAll: dotAll,
        unicode: unicodeMode,
      );
    } on FormatException {
      return null;
    }
  }

  // JS `\p{...}` needs the `u` flag; Dart needs `unicode: true` for the same
  // character-property escapes. Dart's non-Unicode regexp silently treats
  // `\p` as a literal `p`, so detect the property escapes explicitly instead of
  // relying on a FormatException.
  final bool usesPropertyEscapes =
      source.contains(r'\p{') || source.contains(r'\P{');
  return compile(unicodeMode: unicode || usesPropertyEscapes);
}

/// Upstream's linked-editing word validation: take the first regex match of
/// [value] and require it to cover the whole value.
///
/// In JS this is `const match = value.match(wordPattern);
/// const matchLength = match ? match[0].length : 0;
/// if (matchLength !== value.length) { clearRanges(); }`. A pattern that is not
/// anchored simply matches a shorter prefix; the length comparison catches
/// that. A null pattern places no restriction.
bool linkedEditingWordPatternMatches(RegExp? wordPattern, String value) {
  if (wordPattern == null) return true;
  final RegExpMatch? match = wordPattern.firstMatch(value);
  final int matchLength = match == null ? 0 : match.group(0)!.length;
  return matchLength == value.length;
}

abstract interface class LinkedEditingRangeProvider {
  Future<LinkedEditingRanges?> provideLinkedEditingRanges(
    Document model,
    Position position,
    CancellationToken token,
  );
}

class LinkedEditingRangeService {
  LinkedEditingRangeService([
    LanguageFeatureRegistry<LinkedEditingRangeProvider>? registry,
  ]) : registry =
           registry ?? LanguageFeatureRegistry<LinkedEditingRangeProvider>();

  final LanguageFeatureRegistry<LinkedEditingRangeProvider> registry;

  Future<LinkedEditingRanges?> provideRanges({
    required MonacoEditorController controller,
    required Position position,
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    // Upstream `providers.ordered(model)` (`linkedEditing.ts:457`) inside
    // `getLinkedEditingRanges` (`:456-470`): the candidate-scored walk that
    // `first(...)` (`:462-468`) asks in `_compareByScoreAndTime` order
    // (`languageFeatureRegistry.ts:210-232`) until a provider answers with a
    // non-null result carrying a non-empty `ranges`. Scoring the candidate
    // (`_updateScores`, `:171-207`) applies the scheme/pattern/glob/notebook
    // selectors and the 50 MB synchronization gate
    // (`languageSelector.ts:66-68,78-126`), none of which the language-id-only
    // `providersFor` arm can see.
    for (final LinkedEditingRangeProvider provider in registry
        .providersForCandidate(controller.languageFeatureCandidate)) {
      if (effectiveToken.isCancelled) return null;
      try {
        final LinkedEditingRanges? ranges = await provider
            .provideLinkedEditingRanges(
              controller.model,
              position,
              effectiveToken,
            );
        // Upstream accepts a result only when it exists and has a non-empty
        // `ranges` array.
        if (ranges != null &&
            ranges.ranges.isNotEmpty &&
            !effectiveToken.isCancelled) {
          return ranges;
        }
      } catch (_) {
        continue;
      }
    }
    return null;
  }
}
