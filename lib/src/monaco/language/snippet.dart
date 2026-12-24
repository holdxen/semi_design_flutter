// Snippet parsing for `editor.action.insertSnippet` and snippet completions.
//
// Dart port of VS Code `src/vs/editor/contrib/snippet/browser/snippetParser.ts`
// (checkout `bfbf12b35b9`, version 1.148.0). Everything upstream parses is
// parsed here: tab stops, placeholders (nested, with defaults and with the
// upstream bad-input fallbacks), choices, mirrors, `$VAR` / `${VAR:default}`
// variables, variable and placeholder transforms (`/regex/format/options`)
// including format strings (`${1:/upcase}`, `${1:+if}`, `${1:-else}`,
// `${1:?if:else}`, `${1:else}`) and the upstream escape rules (`\$, \}, \\`).
//
// Parity notes:
//  * Transforms keep the upstream evaluation model: a transform contributes no
//    text while parsing (`Transform.toString()` is empty); its value is computed
//    from the current placeholder text by `SnippetSession` when leaving the tab
//    stop (upstream `OneSnippet.move`) or from the resolved variable value
//    (upstream `Variable.resolve`).
//  * Variables are resolved against the supplied `variables` map and/or a host
//    [SnippetVariableResolver] (upstream `VariableResolver` +
//    `TextmateSnippet.resolveVariables`). Explicit map entries win; a resolver
//    is asked per variable occurrence (upstream `VariableResolver.resolve`
//    receives each `Variable` marker) and its answers are snapshotted on the
//    [Snippet] so `adjustSnippetWhitespace` replays them. A resolver that only
//    knows names keeps the once-per-distinct-name call count; one that needs
//    the variable's template position (the controller's selection resolver
//    for the multiline `$SELECTION` indentation adjustment,
//    `snippetVariables.ts:107-137`) implements
//    [SnippetVariableOccurrenceResolver], whose `resolveOccurrence` receives a
//    [SnippetVariableInfo]. An unresolvable variable keeps its default
//    children and renders empty when it has none. [CompositeSnippetVariableResolver]
//    mirrors upstream's first-non-null delegate order and
//    [MapSnippetVariableResolver] exposes a host environment map through it.
//  * Environment variables live in `snippetVariables.ts` upstream.
//    [SnippetTimeVariableResolver] / [snippetTimeVariables] port
//    `TimeBasedVariableResolver` (all `CURRENT_*` names). `CURRENT_TIMEZONE_NAME`
//    is an IANA zone name the host injects (`timezoneName`), because Dart has
//    no IANA timezone lookup; without it the variable stays unresolved. The
//    editor-state variables (clipboard, selection, workspace, comments,
//    randomness) are built by the controller's `SnippetContextVariableResolver`
//    / `snippetVariableResolverFactory` from the controller, model and host
//    inputs; this language layer stays editor-agnostic and accepts any map or
//    resolver. In `SnippetSession.applyEdits` and `merge` the factory is
//    called per edit/selection with `SnippetVariableContext`, mirroring
//    upstream's per-edit `CompositeSnippetVariableResolver`
//    (`snippetSession.ts:636-647,554-575`); resolved variables are then
//    materialized to their text before the port's template round-trip
//    (`Snippet.resolvedTemplateString`), like upstream's `preExistingVariables`
//    guard.
//  * The choice picker is a suggestion-widget concern upstream
//    (`snippetController2`); this file parses choices and `SnippetSession`
//    exposes the options plus a programmatic way to apply one.
//  * Transform regexp flags are compiled like upstream `new RegExp(pattern,
//    options)` (`snippetParser.ts:1052`): `g i m s u y d v` in any order, no
//    duplicates, `u` and `v` mutually exclusive; any other flag or invalid
//    pattern makes the transform fall back to literal text, exactly like
//    upstream `_parseTransform`. Dart's `RegExp` maps `i`/`m`/`s`/`u`
//    directly. `d` (`hasIndices`) only adds `.indices` to match results, which
//    `Transform` never reads, so it is accepted and has no observable effect.
//    `y` (sticky) is emulated with `RegExp.matchAsPrefix` at the regexp's
//    `lastIndex` (kept across `resolve` calls for non-global sticky, like a JS
//    `RegExp` object): a sticky match only starts at `lastIndex`; with `g` it
//    continues from the end of each match and stops at the first position that
//    does not match; empty matches advance one code unit, or one code point
//    when `u`/`v` is active (`String.prototype.replace` semantics).
//    `v` (`unicodeSets`): Dart has no unicodeSets engine. Patterns whose v and
//    u semantics coincide are compiled with `unicode: true`; v-only set
//    notation (`&&`, `--`, nested classes inside a class), `\q{...}`, string
//    property escapes, and property escapes combined with `i` (V8 folds case
//    differently for `\p`/`\P` sets in v mode) are rejected so the transform
//    falls back instead of silently using different semantics. v-only
//    strictness for punctuators inside classes is not reproduced (u-legal
//    patterns such as `[()]` are accepted where upstream would reject them).
//  * `SnippetSession.adjustWhitespace` (multi-line indentation normalization,
//    upstream `snippetSession.ts:427-478`) is ported as
//    [adjustSnippetWhitespace] and, for the insertion paths,
//    [SnippetWhitespaceAdjustment] passed to [SnippetParser.parse], which runs
//    it between parsing and variable resolution exactly like upstream (so a
//    variable resolver reads the adjusted template text; needed by the
//    multiline `$SELECTION` indentation rule). The walk uses the port's model
//    `normalizeIndentation` (`tabSize` / `insertSpaces`) and the insertion
//    line's leading whitespace. `OneSnippet.move`'s re-indentation
//    of multiline transform output (`snippetSession.ts:105-121`) is ported in
//    `SnippetSession`: it splits the resolved text, normalizes every line
//    after the first with the stored leading whitespace and joins with the
//    model EOL, without calling `adjustWhitespace` again.

import '../textbuffer/indentation.dart' show normalizeIndentation;
import '../textbuffer/model_types.dart' show getLeadingWhitespace;

/// A tab stop / placeholder occurrence in the expanded snippet text.
class SnippetTabStop {
  const SnippetTabStop({
    required this.index,
    required this.start,
    required this.end,
    this.choices = const <String>[],
    this.transform,
    this.enclosingStops = const <SnippetTabStop>[],
  });

  final int index;
  final int start;
  final int end;

  /// The available options for a choice placeholder, in source order.
  final List<String> choices;

  /// The transform attached to this occurrence (`${1/regex/format/options}`),
  /// or null. Upstream evaluates it when the tab stop is left.
  final SnippetTransform? transform;

  /// The placeholders enclosing this occurrence, nearest first, like upstream
  /// `TextmateSnippet.enclosingPlaceholders` (the parent chain). The session
  /// uses this for `OneSnippet.move`'s "placeholders enclosing active
  /// placeholders" decoration stickiness (`snippetSession.ts:169-175`).
  final List<SnippetTabStop> enclosingStops;
}

class Snippet {
  const Snippet({
    required this.text,
    required this.tabStops,
    this.textmateString,
  }) : _unresolvedTree = null,
       _variables = const <String, String>{},
       _resolvedOccurrences = const <String?>[],
       _isTrivialSnippet = null,
       transportTextmateString = null,
       resolvedTemplateString = null;

  const Snippet._(
    this._unresolvedTree,
    this._variables,
    this._resolvedOccurrences,
    this._isTrivialSnippet, {
    required this.text,
    required this.tabStops,
    this.textmateString,
    this.transportTextmateString,
    this.resolvedTemplateString,
  });

  /// The insertable text, i.e. `TextmateSnippet.toString()`.
  final String text;

  /// Placeholder occurrences in upstream walk (pre-order) order.
  final List<SnippetTabStop> tabStops;

  /// The parsed tree serialized back to snippet syntax
  /// (`TextmateSnippet.toTextmateString()`), or null when [Snippet] was built
  /// by hand.
  final String? textmateString;

  /// Serialization that preserves every transform flag, for
  /// `SnippetSession.applyEdits`' template merge (upstream parses the edit
  /// fragments into one marker tree and never loses flags; this port
  /// serializes and re-parses, where upstream `toTextmateString` would drop
  /// everything except `i`/`g`). A transform placeholder whose default
  /// children were copied from another placeholder of the same index is
  /// written without those children (`${1/…/}`), because `${1:a/…/}` is
  /// default text for the snippet parser; re-parsing backfills them again.
  final String? transportTextmateString;

  /// Serialization used by `SnippetSession.applyEdits`' template merge: like
  /// [transportTextmateString] it preserves every transform flag, and every
  /// variable is written as the text it resolved to in this snippet instead
  /// of as `${NAME:value}`. Upstream parses each edit fragment into the same
  /// marker tree and resolves only the newly parsed variables
  /// (`snippetSession.ts:636-647`), so an already resolved variable is a
  /// `Text` child (`snippetParser.ts:496-505`) and is never re-resolved when a
  /// later fragment is parsed; materializing it keeps that property across
  /// this port's serialize-and-reparse merge. Backfilled transform
  /// placeholders use [transportTextmateString]'s parseable
  /// `${index/…/}` form so the transform survives the re-parse.
  final String? resolvedTemplateString;

  /// The marker tree as parsed, before variable resolution and before
  /// `adjustWhitespace`. Upstream runs `adjustWhitespace` at that point
  /// (`SnippetSession.createEditsAndSnippetsFromSelections`), so keeping it
  /// lets [adjustSnippetWhitespace] re-run the normalization and then resolve
  /// variables in upstream order. Null when this [Snippet] was built by hand.
  final _SnippetTree? _unresolvedTree;

  /// The variables the tree was resolved with (`SnippetParser.parse`), kept
  /// alongside [_unresolvedTree] so [adjustSnippetWhitespace] can resolve the
  /// adjusted tree again.
  final Map<String, String> _variables;

  /// The pre-transform answer of every visited variable occurrence, in the
  /// unresolved tree's walk order. Upstream resolves each `Variable` marker
  /// once with the occurrence's own resolver answer; a
  /// [SnippetVariableOccurrenceResolver] can return different values for two
  /// occurrences of the same name (for example the multiline
  /// `$SELECTION` indentation adjustment depends on the occurrence's
  /// template indentation, `snippetVariables.ts:107-137`). Name-keyed
  /// [_variables] only keeps the last answer, so the occurrence list is what
  /// lets [adjustSnippetWhitespace] replay the original per-occurrence
  /// answers instead of collapsing them by name. A null entry is an
  /// unresolved occurrence (its default children stay).
  final List<String?> _resolvedOccurrences;

  /// Whether the snippet is trivial in upstream `OneSnippet.isTrivialSnippet`
  /// terms: it has no placeholders, or only a final tab stop that is the
  /// snippet's right-most descendant. Computed from the resolved marker tree,
  /// so a final tab stop followed by text or an unresolved variable is not
  /// trivial. Null for a [Snippet] built by hand; the getter then uses the
  /// best approximation available from [tabStops] and [text].
  final bool? _isTrivialSnippet;

  bool get isTrivialSnippet {
    final bool? known = _isTrivialSnippet;
    if (known != null) return known;
    if (tabStops.isEmpty) return true;
    if (tabStops.length == 1) {
      final SnippetTabStop stop = tabStops.first;
      return stop.index == 0 &&
          stop.start == text.length &&
          stop.end == text.length;
    }
    return false;
  }

  SnippetTabStop? stopAt(int index) {
    for (final SnippetTabStop stop in tabStops) {
      if (stop.index == index) return stop;
    }
    return null;
  }

  String toTextmateString({bool preserveTransformFlags = false}) =>
      (preserveTransformFlags
          ? (transportTextmateString ?? textmateString)
          : textmateString) ??
      text;

  /// Template serialization for `SnippetSession.applyEdits`: every transform
  /// flag is preserved and every variable is materialized to its resolved
  /// text (see [resolvedTemplateString]). Falls back to [text] for a [Snippet]
  /// built by hand.
  String toResolvedTemplateString() => resolvedTemplateString ?? text;
}

/// Port of upstream `FormatString`: one replacement part of a transform.
///
/// `value` is a matched regexp group (`null` when the group did not participate).
class SnippetFormatString {
  const SnippetFormatString(
    this.index, {
    this.shorthandName,
    this.ifValue,
    this.elseValue,
  });

  final int index;
  final String? shorthandName;
  final String? ifValue;
  final String? elseValue;

  String resolve(String? value) {
    final String? shorthand = shorthandName;
    if (shorthand == 'upcase') {
      return _isEmpty(value) ? '' : value!.toUpperCase();
    } else if (shorthand == 'downcase') {
      return _isEmpty(value) ? '' : value!.toLowerCase();
    } else if (shorthand == 'capitalize') {
      return _isEmpty(value)
          ? ''
          : value![0].toUpperCase() + value.substring(1);
    } else if (shorthand == 'pascalcase') {
      return _isEmpty(value) ? '' : _toPascalCase(value!);
    } else if (shorthand == 'camelcase') {
      return _isEmpty(value) ? '' : _toCamelCase(value!);
    } else if (shorthand == 'kebabcase') {
      return _isEmpty(value) ? '' : _toKebabCase(value!);
    } else if (shorthand == 'snakecase') {
      return _isEmpty(value) ? '' : _toSnakeCase(value!);
    } else if (!_isEmpty(value) && ifValue != null) {
      return ifValue!;
    } else if (_isEmpty(value) && elseValue != null) {
      return elseValue!;
    } else {
      return value ?? '';
    }
  }

  String toTextmateString() {
    final StringBuffer value = StringBuffer(r'${');
    value.write(index);
    final String? shorthand = shorthandName;
    if (shorthand != null) {
      value.write(':/$shorthand');
    } else if (ifValue != null && elseValue != null) {
      value.write(':?$ifValue:$elseValue');
    } else if (ifValue != null) {
      value.write(':+$ifValue');
    } else if (elseValue != null) {
      value.write(':-$elseValue');
    }
    value.write('}');
    return value.toString();
  }

  static bool _isEmpty(String? value) => value == null || value.isEmpty;

  static String _toPascalCase(String value) {
    final List<String> words = _words(value);
    if (words.isEmpty) return value;
    return words
        .map((String word) => word[0].toUpperCase() + word.substring(1))
        .join();
  }

  static String _toCamelCase(String value) {
    final List<String> words = _words(value);
    if (words.isEmpty) return value;
    final StringBuffer result = StringBuffer();
    for (int i = 0; i < words.length; i++) {
      final String word = words[i];
      result.write(
        i == 0
            ? word[0].toLowerCase() + word.substring(1)
            : word[0].toUpperCase() + word.substring(1),
      );
    }
    return result.toString();
  }

  /// Upstream `value.match(/[\p{L}0-9]+/gu)`.
  static List<String> _words(String value) => _wordRegExp
      .allMatches(value)
      .map((Match match) => match[0]!)
      .toList(growable: false);

  // Upstream `FormatString._toKebabCase` (including its quirks: words are
  // matched with case-aware runs, a value without case information falls back
  // to trimming and separator replacement).
  static String _toKebabCase(String value) {
    final Iterable<Match> match = _wordRegExp.allMatches(value);
    if (match.isEmpty) return value;

    if (!_hasLetterOrDigitRegExp.hasMatch(value)) {
      return value
          .trim()
          .toLowerCase()
          .replaceAll(_leadingTrailingUnderscoreRegExp, '')
          .replaceAll(_spaceOrUnderscoreRegExp, '-');
    }

    final String cleaned =
        value.trim().replaceAll(_leadingTrailingUnderscoreRegExp, '');

    final Iterable<Match> match2 = _wordCaseRegExp.allMatches(cleaned);
    if (match2.isEmpty) {
      return cleaned
          .split(_spaceOrUnderscoreOrDashRegExp)
          .where((String word) => word.isNotEmpty)
          .map((String word) => word.toLowerCase())
          .join('-');
    }

    return match2.map((Match m) => m[0]!.toLowerCase()).join('-');
  }

  // Upstream `FormatString._toSnakeCase`.
  static String _toSnakeCase(String value) {
    return value
        .replaceAllMapped(
          RegExp(r'(\p{Ll})(\p{Lu})', unicode: true),
          (Match match) => '${match[1]}_${match[2]}',
        )
        .replaceAll(_spaceOrDashRegExp, '_')
        .toLowerCase();
  }
}

final RegExp _wordRegExp = RegExp(r'[\p{L}0-9]+', unicode: true);
final RegExp _hasLetterOrDigitRegExp = RegExp(r'[\p{L}0-9]', unicode: true);
final RegExp _leadingTrailingUnderscoreRegExp = RegExp(r'^_+|_+$');
final RegExp _spaceOrUnderscoreRegExp = RegExp(r'[\s_]+');
final RegExp _spaceOrUnderscoreOrDashRegExp = RegExp(r'[\s_-]+');
final RegExp _spaceOrDashRegExp = RegExp(r'[\s\-]+');
final RegExp _wordCaseRegExp = RegExp(
  r'\p{Lu}{2,}(?=\p{Lu}\p{Ll}+[0-9]*|[\s_-]|$)|\p{Lu}?\p{Ll}+[0-9]*|\p{Lu}(?=\p{Lu}\p{Ll})|\p{Lu}(?=[\s_-]|$)|[0-9]+',
  unicode: true,
);
final RegExp _lineBreakRegExp = RegExp(r'\r\n|\r|\n');

/// Port of upstream `Transform`: a `regex/format/options` replacement.
class SnippetTransform {
  SnippetTransform._(
    this._regexp,
    this._parts, {
    required this.pattern,
    required this.options,
    required this.ignoreCase,
    required this.global,
    required this.multiLine,
    required this.dotAll,
    required this.unicode,
    required this.sticky,
    required this.hasIndices,
    required this.unicodeSets,
  });

  /// The regexp source as written in the snippet.
  final String pattern;

  /// The raw option string as written in the snippet.
  final String options;

  /// `i` flag: case-insensitive matching.
  final bool ignoreCase;

  /// `g` flag: replace every match instead of only the first one.
  final bool global;

  /// `m` flag: `^` / `$` also match at line breaks.
  final bool multiLine;

  /// `s` flag: `.` also matches line breaks.
  final bool dotAll;

  /// `u` flag: Unicode (`u`) mode; Dart's `RegExp(unicode: true)`.
  final bool unicode;

  /// `y` flag: sticky matching, emulated on top of [_regexp].
  final bool sticky;

  /// `d` flag: JS `hasIndices`. Transform output only reads match groups and
  /// text, never the added `indices` array, so this is accepted and ignored.
  final bool hasIndices;

  /// `v` flag: JS `unicodeSets`. Only exercised by [_buildTransform] (patterns
  /// that need real unicodeSets semantics are rejected there).
  final bool unicodeSets;

  final RegExp _regexp;

  /// Replacement parts: literal [String] values and [SnippetFormatString]s.
  final List<Object> _parts;

  /// `lastIndex` of a JS `RegExp` for a sticky, non-global regexp. JS
  /// `String.prototype.replace` reads it when the regexp is sticky and does
  /// not reset it for a non-global replace, so a reused transform observes the
  /// end of its previous match (an empty match leaves it unchanged).
  int _stickyLastIndex = 0;

  /// JS `fullUnicode` (`u` or `v`): empty matches advance by a code point.
  bool get _fullUnicode => unicode || unicodeSets;

  /// Port of upstream `Transform.resolve`.
  String resolve(String value) {
    bool didMatch = false;
    String replaceMatch(Match match) {
      didMatch = true;
      final List<String?> groups = <String?>[];
      for (int i = 0; i <= match.groupCount; i++) {
        groups.add(match[i]);
      }
      return _replace(groups);
    }

    String result;
    if (sticky) {
      result = global
          ? _replaceStickyGlobal(value, replaceMatch)
          : _replaceStickyFirst(value, replaceMatch);
    } else {
      result = global
          ? value.replaceAllMapped(_regexp, replaceMatch)
          : value.replaceFirstMapped(_regexp, replaceMatch);
    }

    // When the regexp did not match and there are else branches, run those.
    if (!didMatch &&
        _parts.any(
          (Object part) =>
              part is SnippetFormatString && part.elseValue != null,
        )) {
      result = _replace(const <String?>[]);
    }
    return result;
  }

  /// Emulates `value.replace(/pattern/gy, ...)`: sticky matching starts at 0
  /// and continues at the end of each match, stopping at the first position
  /// that does not match (`RegExpBuiltinExec` fails and `@@replace` stops).
  /// Empty matches advance to the next code unit (code point with `u`/`v`).
  String _replaceStickyGlobal(
    String value,
    String Function(Match match) replaceMatch,
  ) {
    final StringBuffer buffer = StringBuffer();
    int copiedUpTo = 0;
    int index = 0;
    while (index <= value.length) {
      final Match? match = _regexp.matchAsPrefix(value, index);
      if (match == null || match.start != index) break;
      buffer.write(value.substring(copiedUpTo, match.start));
      buffer.write(replaceMatch(match));
      copiedUpTo = match.end;
      index = match.end == match.start
          ? _advanceIndex(value, match.start)
          : match.end;
    }
    buffer.write(value.substring(copiedUpTo));
    return buffer.toString();
  }

  /// Emulates a non-global sticky `String.prototype.replace`: a single
  /// anchored match attempt at the regexp's `lastIndex` (0 initially). A
  /// non-empty match sets `lastIndex` to its end; a failed attempt resets it
  /// to 0; an empty match leaves it unchanged. The match itself is replaced
  /// in place.
  String _replaceStickyFirst(
    String value,
    String Function(Match match) replaceMatch,
  ) {
    final int start = _stickyLastIndex;
    if (start > value.length) {
      _stickyLastIndex = 0;
      return value;
    }
    final Match? match = _regexp.matchAsPrefix(value, start);
    if (match == null || match.start != start) {
      _stickyLastIndex = 0;
      return value;
    }
    final String result =
        value.substring(0, match.start) +
        replaceMatch(match) +
        value.substring(match.end);
    if (match.end != match.start) {
      _stickyLastIndex = match.end;
    }
    return result;
  }

  /// JS `AdvanceStringIndex`: skip a surrogate pair when Unicode mode is on.
  int _advanceIndex(String value, int index) {
    if (_fullUnicode &&
        index + 1 < value.length &&
        value.codeUnitAt(index) >= 0xD800 &&
        value.codeUnitAt(index) <= 0xDBFF) {
      final int trail = value.codeUnitAt(index + 1);
      if (trail >= 0xDC00 && trail <= 0xDFFF) return index + 2;
    }
    return index + 1;
  }

  String _replace(List<String?> groups) {
    final StringBuffer result = StringBuffer();
    for (final Object part in _parts) {
      if (part is SnippetFormatString) {
        final String value = part.index < groups.length
            ? (groups[part.index] ?? '')
            : '';
        result.write(part.resolve(value));
      } else {
        result.write(part as String);
      }
    }
    return result.toString();
  }

  /// A fresh transform with the same regexp, parts and flags but `lastIndex`
  /// back at 0. `adjustSnippetWhitespace` replays variable resolution from the
  /// unresolved tree; upstream parses a fresh transform, adjusts whitespace and
  /// only then resolves variables once, so the replay must not inherit sticky
  /// state from the eager resolution `SnippetParser.parse` already performed.
  SnippetTransform _copyForReplay() => SnippetTransform._(
    _regexp,
    _parts,
    pattern: pattern,
    options: options,
    ignoreCase: ignoreCase,
    global: global,
    multiLine: multiLine,
    dotAll: dotAll,
    unicode: unicode,
    sticky: sticky,
    hasIndices: hasIndices,
    unicodeSets: unicodeSets,
  );

  /// Upstream `Transform.toTextmateString` (`snippetParser.ts:355-357`): only
  /// the `i` and `g` flags are written back.
  String toTextmateString() => _serializeTransform(preserveAllFlags: false);

  /// Internal round-trip form used by `SnippetSession.applyEdits`: upstream
  /// parses the edit fragments directly into one marker tree, so every valid
  /// transform flag survives; the port's template merge goes through text and
  /// therefore has to write the flags that `toTextmateString` drops.
  String _serializeTransform({required bool preserveAllFlags}) {
    final StringBuffer value = StringBuffer('/');
    value.write(pattern);
    value.write('/');
    for (final Object part in _parts) {
      value.write(
        part is SnippetFormatString
            ? part.toTextmateString()
            : SnippetParser.escape(part as String),
      );
    }
    value.write('/');
    if (preserveAllFlags) {
      // The raw option string was already validated by `_buildTransform`;
      // writing it verbatim keeps `m`, `s`, `u`, `y`, `d` and `v` on re-parse.
      value.write(options);
    } else {
      value.write(ignoreCase ? 'i' : '');
      value.write(global ? 'g' : '');
    }
    return value.toString();
  }
}

/// Port of upstream `VariableResolver` (`snippetParser.ts:530-532`).
///
/// Upstream passes the parsed `Variable` marker to `resolve(variable)` and
/// treats `undefined` as "not resolved". The port's basic seam passes the
/// variable's name ([resolve]); resolvers that need the occurrence's template
/// position implement [SnippetVariableOccurrenceResolver]. An unresolved
/// variable keeps its default children (upstream `Variable.resolve`).
abstract class SnippetVariableResolver {
  const SnippetVariableResolver();

  /// Returns the value of the variable called [name], or null when this
  /// resolver does not define it.
  String? resolve(String name);
}

/// A [SnippetVariableResolver] that reads the parsed variable occurrence, like
/// upstream `VariableResolver.resolve(variable)` which receives the `Variable`
/// marker; `SelectionBasedVariableResolver` reads `variable.snippet` for the
/// multiline `$SELECTION`/`$TM_SELECTED_TEXT` indentation adjustment
/// (`snippetVariables.ts:107-137`).
///
/// The snippet walk asks an occurrence resolver once per variable occurrence
/// (upstream calls the resolver for every `Variable` marker). Plain
/// `implements SnippetVariableResolver` classes stay source-compatible and
/// keep the port's once-per-distinct-name call count.
abstract class SnippetVariableOccurrenceResolver
    implements SnippetVariableResolver {
  /// Upstream `VariableResolver.resolve(variable)`.
  String? resolveOccurrence(SnippetVariableInfo variable);
}

/// The parsed variable occurrence a [SnippetVariableResolver] is resolving.
///
/// Upstream `VariableResolver.resolve(variable)` receives the `Variable` marker
/// itself; `SelectionBasedVariableResolver` reads `variable.snippet`
/// (`snippetVariables.ts:107-137`). The port passes the name and the leading
/// whitespace of the last line of template text preceding the occurrence,
/// computed with the same walk as upstream:
///
/// ```ts
/// variable.snippet.walk(marker => {
///   if (marker === variable) return false;
///   if (marker instanceof Text) {
///     varLeadingWhitespace = getLeadingWhitespace(splitLines(marker.value).pop()!);
///   }
///   return true;
/// });
/// ```
///
/// The snippet must have been whitespace-adjusted before this walk (upstream
/// runs `adjustWhitespace` before `resolveVariables`), so
/// [templateLeadingWhitespace] is the adjusted text's indentation.
class SnippetVariableInfo {
  const SnippetVariableInfo({
    required this.name,
    this.templateLeadingWhitespace = '',
  });

  /// The variable name (`SELECTION`, `TM_SELECTED_TEXT`, ...).
  final String name;

  /// Leading whitespace of the last line of the template text before this
  /// variable occurrence; empty when no template text precedes it.
  final String templateLeadingWhitespace;
}

/// Port of upstream `CompositeSnippetVariableResolver`
/// (`snippetVariables.ts:62-77`): the first delegate that returns a non-null
/// value wins, later delegates are not consulted.
class CompositeSnippetVariableResolver
    implements SnippetVariableResolver, SnippetVariableOccurrenceResolver {
  const CompositeSnippetVariableResolver(this.resolvers);

  final List<SnippetVariableResolver> resolvers;

  @override
  String? resolve(String name) {
    for (final SnippetVariableResolver resolver in resolvers) {
      final String? value = resolver.resolve(name);
      if (value != null) return value;
    }
    return null;
  }

  @override
  String? resolveOccurrence(SnippetVariableInfo variable) {
    for (final SnippetVariableResolver resolver in resolvers) {
      final String? value = resolver is SnippetVariableOccurrenceResolver
          ? resolver.resolveOccurrence(variable)
          : resolver.resolve(variable.name);
      if (value != null) return value;
    }
    return null;
  }
}

/// Adapts a host-injectable variable map (for example an environment map or
/// values derived from the editor state) to the [SnippetVariableResolver]
/// seam, so it can be composed with [SnippetTimeVariableResolver] or another
/// resolver. A missing key resolves to null, like upstream's `undefined`.
class MapSnippetVariableResolver implements SnippetVariableResolver {
  const MapSnippetVariableResolver(this.values);

  final Map<String, String> values;

  @override
  String? resolve(String name) => values[name];
}

/// The whitespace adjustment upstream `SnippetSession.adjustWhitespace`
/// (`snippetSession.ts:427-478`) applies to a parsed template before variable
/// resolution (called from `createEditsAndSnippetsFromSelections`
/// `:561-565`, `createEditsAndSnippetsFromEdits` `:639-642` and `insert`
/// `:704-705`).
///
/// Passing one to [SnippetParser.parse] runs the adjustment on the unresolved
/// tree before the resolver is called, matching upstream's order
/// (`parse -> adjustWhitespace -> resolveVariables`). That is what lets
/// `SelectionBasedVariableResolver` read the adjusted template indentation
/// before a `$SELECTION`/`$TM_SELECTED_TEXT` occurrence
/// (`snippetVariables.ts:107-137`).
class SnippetWhitespaceAdjustment {
  const SnippetWhitespaceAdjustment({
    required this.lineLeadingWhitespace,
    required this.tabSize,
    required this.insertSpaces,
    this.eol = '\n',
    this.adjustIndentation = true,
  });

  /// `getLeadingWhitespace(line, 0, position.column - 1)` of the insertion
  /// line (upstream `SnippetSession.adjustWhitespace`'s local).
  final String lineLeadingWhitespace;

  /// Model indentation options used by `normalizeIndentation`.
  final int tabSize;
  final bool insertSpaces;

  /// Model EOL; every line break inside a text marker is replaced with it.
  final String eol;

  /// `adjustIndentation` argument of upstream `adjustWhitespace`:
  /// `!(insertTextRules & KeepWhitespace)` on the suggestion path. When false
  /// only line endings are normalized.
  final bool adjustIndentation;
}

/// Port of upstream `SnippetParser`.
class SnippetParser {
  const SnippetParser();

  /// Parses [source] and expands it to insertable text.
  ///
  /// Variables are resolved from [variables] and, for names the map does not
  /// define, from the optional host [resolver] (like upstream
  /// `TextmateSnippet.resolveVariables`); unresolved variables without a
  /// default render empty (upstream `Variable.resolve` returns false and the
  /// variable keeps its children, which are empty). The resolver is asked per
  /// variable occurrence when it is a [SnippetVariableOccurrenceResolver]
  /// (upstream `VariableResolver.resolve(variable)`), otherwise at most once
  /// per distinct variable name; the answers are snapshotted on the returned
  /// [Snippet].
  ///
  /// [insertFinalTabstop] matches upstream `SnippetParser.parse(..., true, ...)`
  /// and appends a final tab stop when the snippet uses placeholders but has
  /// none. [enforceFinalTabstop] appends one even without placeholders.
  ///
  /// [whitespaceAdjustment], when given, runs upstream
  /// `SnippetSession.adjustWhitespace` on the parsed tree with the final tab
  /// stops already ensured and **before** variable resolution, like upstream
  /// (`snippetSession.ts:554-575,636-650,700-748`). The retained unresolved
  /// tree is the adjusted tree, so [adjustSnippetWhitespace] replays from that
  /// state without re-indenting.
  static Snippet parse(
    String source, {
    Map<String, String> variables = const <String, String>{},
    SnippetVariableResolver? resolver,
    bool insertFinalTabstop = false,
    bool enforceFinalTabstop = false,
    SnippetWhitespaceAdjustment? whitespaceAdjustment,
  }) {
    final _SnippetTree tree = _SnippetParser().parseFragment(source);
    tree.ensureFinalTabstop(enforceFinalTabstop, insertFinalTabstop);
    // Upstream calls `SnippetSession.adjustWhitespace` after parsing (with
    // final tab stops already ensured) and before variable resolution. When
    // the caller supplies the adjustment, it runs here; otherwise the retained
    // unresolved tree is the raw template for `adjustSnippetWhitespace` to
    // adjust later from the resolved snapshot.
    if (whitespaceAdjustment != null) {
      tree.adjustWhitespace(
        lineLeadingWhitespace: whitespaceAdjustment.lineLeadingWhitespace,
        tabSize: whitespaceAdjustment.tabSize,
        insertSpaces: whitespaceAdjustment.insertSpaces,
        eol: whitespaceAdjustment.eol,
        adjustIndentation: whitespaceAdjustment.adjustIndentation,
      );
    }
    final _SnippetTree unresolvedTree = tree.clone();
    final List<String?> resolvedOccurrences = <String?>[];
    final Map<String, String> resolved = tree.resolveVariables(
      variables,
      resolver: resolver,
      recordOccurrences: resolvedOccurrences,
    );
    return _toSnippet(
      tree,
      unresolvedTree: unresolvedTree,
      variables: resolved,
      resolvedOccurrences: resolvedOccurrences,
    );
  }

  /// Takes a snippet and returns the insertable string, without any tab stop,
  /// variable or transform (`SnippetParser.asInsertText`).
  static String asInsertText(String value) => parse(value).text;

  /// Upstream `SnippetParser.guessNeedsClipboard` (`snippetParser.ts:662-664`):
  /// `/\${?CLIPBOARD/.test(template)`.
  ///
  /// This is the exact upstream lexical test, not a parser pass: it matches
  /// both `$CLIPBOARD` and `${CLIPBOARD...}`, is case-sensitive, and reports
  /// true for any template containing that character sequence -- including
  /// the escaped literal `\$CLIPBOARD` (the parser renders that as plain text
  /// and never asks a resolver for it) and a longer variable name such as
  /// `$CLIPBOARD_NOT`. Callers use it only to decide whether an asynchronous
  /// `clipboardService.readText()` (upstream `MainThreadTextEditor.insertSnippet`
  /// and `SuggestModel._onNewModel`) is worth awaiting.
  static bool guessNeedsClipboard(String template) =>
      _clipboardReferencePattern.hasMatch(template);

  static final RegExp _clipboardReferencePattern = RegExp(r'\$\{?CLIPBOARD');

  /// Escapes `$`, `}` and `\` for snippet text (upstream `SnippetParser.escape`).
  static String escape(String value) =>
      value.replaceAllMapped(RegExp(r'[$}\\]'), (Match match) => '\\${match[0]}');
}

/// The variables upstream `KnownSnippetVariableNames` knows about.
const List<String> knownSnippetVariableNames = <String>[
  'CURRENT_YEAR',
  'CURRENT_YEAR_SHORT',
  'CURRENT_MONTH',
  'CURRENT_DATE',
  'CURRENT_HOUR',
  'CURRENT_MINUTE',
  'CURRENT_SECOND',
  'CURRENT_MILLISECOND',
  'CURRENT_DAY_NAME',
  'CURRENT_DAY_NAME_SHORT',
  'CURRENT_MONTH_NAME',
  'CURRENT_MONTH_NAME_SHORT',
  'CURRENT_SECONDS_UNIX',
  'CURRENT_MILLISECONDS_UNIX',
  'CURRENT_TIMEZONE_OFFSET',
  'CURRENT_TIMEZONE_NAME',
  'SELECTION',
  'CLIPBOARD',
  'TM_SELECTED_TEXT',
  'TM_CURRENT_LINE',
  'TM_CURRENT_WORD',
  'TM_LINE_INDEX',
  'TM_LINE_NUMBER',
  'TM_FILENAME',
  'TM_FILENAME_BASE',
  'TM_DIRECTORY',
  'TM_DIRECTORY_BASE',
  'TM_FILEPATH',
  'CURSOR_INDEX',
  'CURSOR_NUMBER',
  'RELATIVE_FILEPATH',
  'BLOCK_COMMENT_START',
  'BLOCK_COMMENT_END',
  'LINE_COMMENT',
  'WORKSPACE_NAME',
  'WORKSPACE_FOLDER',
  'RANDOM',
  'RANDOM_HEX',
  'UUID',
];

const List<String> _dayNames = <String>[
  'Sunday',
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
];
const List<String> _dayNamesShort = <String>[
  'Sun',
  'Mon',
  'Tue',
  'Wed',
  'Thu',
  'Fri',
  'Sat',
];
const List<String> _monthNames = <String>[
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];
const List<String> _monthNamesShort = <String>[
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// Port of upstream `TimeBasedVariableResolver` (`snippetVariables.ts:270-325`).
///
/// Like upstream, the clock is captured when the resolver is created, so all
/// `CURRENT_*` variables of one snippet resolve against the same instant. The
/// clock is injected so callers (and tests) control it.
///
/// `CURRENT_TIMEZONE_NAME` is an IANA timezone name upstream (for example
/// `Europe/Berlin`, read from `Intl.DateTimeFormat().resolvedOptions().timeZone`).
/// Dart only exposes the platform abbreviation and offset, so the host injects
/// [timezoneName]. Without it `CURRENT_TIMEZONE_NAME` resolves to null, like
/// any unknown variable (leaving a default untouched).
class SnippetTimeVariableResolver implements SnippetVariableResolver {
  SnippetTimeVariableResolver(DateTime now, {String? timezoneName})
      : _now = now,
        // ignore: prefer_initializing_formals
        _timezoneName = timezoneName;

  final DateTime _now;
  final String? _timezoneName;

  @override
  String? resolve(String name) {
    switch (name) {
      case 'CURRENT_YEAR':
        return '${_now.year}';
      case 'CURRENT_YEAR_SHORT':
        final String year = '${_now.year}';
        return year.length > 2 ? year.substring(year.length - 2) : year;
      case 'CURRENT_MONTH':
        return _pad(_now.month, 2);
      case 'CURRENT_DATE':
        return _pad(_now.day, 2);
      case 'CURRENT_HOUR':
        return _pad(_now.hour, 2);
      case 'CURRENT_MINUTE':
        return _pad(_now.minute, 2);
      case 'CURRENT_SECOND':
        return _pad(_now.second, 2);
      case 'CURRENT_MILLISECOND':
        return _pad(_now.millisecond, 3);
      case 'CURRENT_DAY_NAME':
        return _dayNames[_now.weekday % 7];
      case 'CURRENT_DAY_NAME_SHORT':
        return _dayNamesShort[_now.weekday % 7];
      case 'CURRENT_MONTH_NAME':
        return _monthNames[_now.month - 1];
      case 'CURRENT_MONTH_NAME_SHORT':
        return _monthNamesShort[_now.month - 1];
      case 'CURRENT_SECONDS_UNIX':
        return '${_now.millisecondsSinceEpoch ~/ 1000}';
      case 'CURRENT_MILLISECONDS_UNIX':
        return '${_now.millisecondsSinceEpoch}';
      case 'CURRENT_TIMEZONE_OFFSET':
        return _timezoneOffset(_now);
      case 'CURRENT_TIMEZONE_NAME':
        return _timezoneName;
    }
    return null;
  }

  /// The values this resolver defines, in the shape of the `variables` map
  /// [SnippetParser.parse] accepts. `CURRENT_TIMEZONE_NAME` is present only
  /// when the host supplied a timezone name.
  Map<String, String> toVariables() {
    final Map<String, String> values = <String, String>{};
    for (final String name in _currentTimeVariableNames) {
      final String? value = resolve(name);
      if (value != null) values[name] = value;
    }
    return values;
  }
}

// The `CURRENT_*` names upstream `TimeBasedVariableResolver.resolve` handles,
// in the order the port's map returned them. `CURRENT_TIMEZONE_NAME` is last
// and only present when the host injected a timezone name.
const List<String> _currentTimeVariableNames = <String>[
  'CURRENT_YEAR',
  'CURRENT_YEAR_SHORT',
  'CURRENT_MONTH',
  'CURRENT_DATE',
  'CURRENT_HOUR',
  'CURRENT_MINUTE',
  'CURRENT_SECOND',
  'CURRENT_MILLISECOND',
  'CURRENT_DAY_NAME',
  'CURRENT_DAY_NAME_SHORT',
  'CURRENT_MONTH_NAME',
  'CURRENT_MONTH_NAME_SHORT',
  'CURRENT_SECONDS_UNIX',
  'CURRENT_MILLISECONDS_UNIX',
  'CURRENT_TIMEZONE_OFFSET',
  'CURRENT_TIMEZONE_NAME',
];

/// Values for the `CURRENT_*` variables of upstream `TimeBasedVariableResolver`.
///
/// The clock is injected so callers (and tests) control it. Pass
/// [timezoneName] (the host's IANA zone name, for example `Europe/Berlin`) to
/// include `CURRENT_TIMEZONE_NAME`; without it the map omits that variable
/// because Dart has no IANA timezone lookup.
Map<String, String> snippetTimeVariables(
  DateTime now, {
  String? timezoneName,
}) => SnippetTimeVariableResolver(
  now,
  timezoneName: timezoneName,
).toVariables();

String _pad(int value, int width) => '$value'.padLeft(width, '0');

// Upstream builds the offset from `getTimezoneOffset()` (minutes west of UTC)
// as sign + "HH:MM".
String _timezoneOffset(DateTime now) {
  final int raw = -now.timeZoneOffset.inMinutes;
  final String sign = raw > 0 ? '-' : '+';
  final int hours = raw.abs() ~/ 60;
  final int minutes = raw.abs() - hours * 60;
  return '$sign${_pad(hours, 2)}:${_pad(minutes, 2)}';
}

Snippet _toSnippet(
  _SnippetTree tree, {
  required _SnippetTree unresolvedTree,
  required Map<String, String> variables,
  List<String?> resolvedOccurrences = const <String?>[],
}) {
  final List<SnippetTabStop> stops = <SnippetTabStop>[];
  _collectStops(tree, tree, 0, stops, const <SnippetTabStop>[]);
  return Snippet._(
    unresolvedTree,
    variables,
    resolvedOccurrences,
    _isTrivialSnippet(tree),
    text: tree.toString(),
    tabStops: List<SnippetTabStop>.unmodifiable(stops),
    textmateString: tree.toTextmateString(),
    transportTextmateString: tree.toTextmateString(
      preserveTransformFlags: true,
    ),
    resolvedTemplateString: tree.toTextmateString(
      preserveTransformFlags: true,
      resolvedVariablesAsText: true,
    ),
  );
}

/// Port of upstream `OneSnippet.isTrivialSnippet` (`snippetSession.ts:227-240`)
/// evaluated on the resolved marker tree: no placeholder, or only a final tab
/// stop that is the snippet's right-most descendant.
bool _isTrivialSnippet(_SnippetTree tree) {
  final List<_Placeholder> placeholders = tree.placeholders;
  if (placeholders.isEmpty) return true;
  if (placeholders.length == 1) {
    final _Placeholder placeholder = placeholders.first;
    if (placeholder.isFinalTabstop &&
        identical(tree.rightMostDescendant, placeholder)) {
      return true;
    }
  }
  return false;
}

/// Port of the text-normalizing part of upstream
/// `SnippetSession.adjustWhitespace` (`snippetSession.ts:427-478`).
///
/// [lineLeadingWhitespace] is the leading whitespace of the insertion line up
/// to the insertion column (`getLeadingWhitespace(line, 0, column - 1)`);
/// [tabSize] and [insertSpaces] are the model's indentation options used by
/// `normalizeIndentation`; [eol] is the model's EOL and replaces every line
/// break in normalized text.
///
/// Like upstream, text markers are visited in walk order except text inside
/// choice options (`#46266`): the first line of a marker at snippet offset 0
/// is normalized without extra indentation, the first line of a marker that
/// directly follows a line break is normalized with [lineLeadingWhitespace],
/// and every later line is normalized with [lineLeadingWhitespace] as well.
/// When [adjustIndentation] is false only line endings are changed to [eol].
/// The walk runs before variables are resolved, matching the upstream order,
/// so multiline variable values are not re-indented.
///
/// Returns a new [Snippet]; [snippet] is not modified. A [Snippet] built by
/// hand (not through [SnippetParser.parse]) has no marker tree and is returned
/// unchanged.
Snippet adjustSnippetWhitespace(
  Snippet snippet, {
  required String lineLeadingWhitespace,
  required int tabSize,
  required bool insertSpaces,
  String eol = '\n',
  bool adjustIndentation = true,
}) {
  final _SnippetTree? unresolvedTree = snippet._unresolvedTree;
  if (unresolvedTree == null) return snippet;
  final _SnippetTree tree = unresolvedTree.clone();
  // Marker clones share transform instances. Replaying variable resolution
  // must start from a fresh JS `RegExp` (`lastIndex` 0), as upstream resolves
  // variables only once after `adjustWhitespace`.
  tree.walk((_Marker marker) {
    if (marker is _TransformableMarker && marker.transform != null) {
      marker.transform = marker.transform!._copyForReplay();
    }
    return true;
  });
  tree.adjustWhitespace(
    lineLeadingWhitespace: lineLeadingWhitespace,
    tabSize: tabSize,
    insertSpaces: insertSpaces,
    eol: eol,
    adjustIndentation: adjustIndentation,
  );
  tree.resolveVariables(
    snippet._variables,
    replayOccurrences: snippet._resolvedOccurrences,
  );
  return _toSnippet(
    tree,
    unresolvedTree: unresolvedTree,
    variables: snippet._variables,
    resolvedOccurrences: snippet._resolvedOccurrences,
  );
}

void _collectStops(
  _SnippetTree tree,
  _Marker marker,
  int start,
  List<SnippetTabStop> stops,
  List<SnippetTabStop> ancestors,
) {
  List<SnippetTabStop> childAncestors = ancestors;
  if (marker is _Placeholder) {
    final _Choice? choice = marker.choice;
    final SnippetTabStop stop = SnippetTabStop(
      index: marker.index,
      start: start,
      end: start + tree.fullLen(marker),
      choices: choice == null
          ? const <String>[]
          : List<String>.unmodifiable(
              choice.options.map((_Text option) => option.value),
            ),
      transform: marker.transform,
      enclosingStops: List<SnippetTabStop>.unmodifiable(
        ancestors.reversed,
      ),
    );
    stops.add(stop);
    childAncestors = <SnippetTabStop>[...ancestors, stop];
  }
  int childStart = start;
  for (final _Marker child in marker.children) {
    _collectStops(tree, child, childStart, stops, childAncestors);
    childStart += tree.fullLen(child);
  }
}

// ---------------------------------------------------------------------------
// Marker tree (upstream `Marker` and friends).
// ---------------------------------------------------------------------------

abstract class _Marker {
  _Marker? parent;
  // Upstream replaces the child array (`parent._children = newChildren`) instead
  // of mutating it, so a snapshot such as the placeholder default-value map
  // keeps referring to the children it was built from.
  List<_Marker> _children = <_Marker>[];

  List<_Marker> get children => _children;

  /// Port of upstream `Marker.rightMostDescendant`: the last leaf in the
  /// subtree, following the last child while there is one.
  _Marker get rightMostDescendant =>
      _children.isEmpty ? this : _children.last.rightMostDescendant;

  void appendChild(_Marker child) {
    if (child is _Text && _children.isNotEmpty && _children.last is _Text) {
      // this and previous child are text -> merge them
      (_children.last as _Text).value += child.value;
    } else {
      child.parent = this;
      _children.add(child);
    }
  }

  void replace(_Marker child, List<_Marker> others) {
    final _Marker? markerParent = child.parent;
    if (markerParent == null) return;
    final int idx = markerParent._children.indexOf(child);
    if (idx < 0) return;
    final List<_Marker> newChildren = markerParent._children.toList()
      ..replaceRange(idx, idx + 1, others);
    markerParent._children = newChildren;
    _fixParents(others, markerParent);
  }

  static void _fixParents(List<_Marker> markers, _Marker parent) {
    for (final _Marker marker in markers) {
      marker.parent = parent;
      _fixParents(marker.children, marker);
    }
  }

  @override
  String toString() =>
      _children.map((_Marker child) => child.toString()).join();

  /// Upstream `Marker.len`: only text and choices contribute.
  int get len => 0;

  /// Upstream `Marker.toTextmateString`. [preserveTransformFlags] is a port
  /// extension used only when the adjusted snippet is serialized back to a
  /// template and re-parsed in `SnippetSession.applyEdits`: it keeps every
  /// transform flag instead of only `i`/`g`. [resolvedVariablesAsText] is a
  /// second applyEdits-only extension: a variable is written as the text its
  /// children resolved to (see [Snippet.resolvedTemplateString]).
  String toTextmateString({
    bool preserveTransformFlags = false,
    bool resolvedVariablesAsText = false,
  });

  _Marker clone();
}

void _walkMarkers(List<_Marker> markers, bool Function(_Marker marker) visitor) {
  final List<_Marker> stack = <_Marker>[...markers];
  while (stack.isNotEmpty) {
    final _Marker marker = stack.removeAt(0);
    final bool recurse = visitor(marker);
    if (!recurse) break;
    stack.insertAll(0, marker.children);
  }
}

class _Text extends _Marker {
  _Text(this.value);

  String value;

  @override
  String toString() => value;

  @override
  int get len => value.length;

  @override
  String toTextmateString({
    bool preserveTransformFlags = false,
    bool resolvedVariablesAsText = false,
  }) =>
      SnippetParser.escape(value);

  @override
  _Marker clone() => _Text(value);
}

class _Choice extends _Marker {
  final List<_Text> options = <_Text>[];

  @override
  void appendChild(_Marker marker) {
    if (marker is _Text) {
      marker.parent = this;
      options.add(marker);
    }
  }

  @override
  String toString() => options.first.value;

  @override
  int get len => options.first.len;

  @override
  String toTextmateString({
    bool preserveTransformFlags = false,
    bool resolvedVariablesAsText = false,
  }) =>
      options
          .map(
            (_Text option) => option.value.replaceAllMapped(
              RegExp(r'[|,\\]'),
              (Match match) => '\\${match[0]}',
            ),
          )
          .join(',');

  @override
  _Marker clone() {
    final _Choice copy = _Choice();
    for (final _Text option in options) {
      copy.appendChild(option.clone());
    }
    return copy;
  }
}

abstract class _TransformableMarker extends _Marker {
  SnippetTransform? transform;
}

class _Placeholder extends _TransformableMarker {
  _Placeholder(this.index);

  final int index;

  /// Whether this placeholder's children were copied from another placeholder
  /// of the same index by `fillInIncompletePlaceholder` (upstream
  /// `snippetParser.ts:676-730`). The snippet syntax has no form for a
  /// placeholder carrying both default children and a transform (`${1:a/.../}`
  /// is literal default text for the parser, upstream's included), so the
  /// transport serializations preserved by [preserveTransformFlags] write a
  /// backfilled transform placeholder without its copied children; re-parsing
  /// the merged template backfills them from the placeholder that supplied the
  /// default and keeps the transform.
  bool _backfilledChildren = false;

  bool get isFinalTabstop => index == 0;

  _Choice? get choice {
    return _children.length == 1 && _children[0] is _Choice
        ? _children[0] as _Choice
        : null;
  }

  @override
  String toTextmateString({
    bool preserveTransformFlags = false,
    bool resolvedVariablesAsText = false,
  }) {
    final String transformString = transform == null
        ? ''
        : transform!._serializeTransform(
            preserveAllFlags: preserveTransformFlags,
          );
    if (_children.isEmpty && transform == null) {
      return '\$$index';
    } else if (_children.isEmpty) {
      return '\${$index$transformString}';
    } else if (preserveTransformFlags &&
        transform != null &&
        _backfilledChildren &&
        choice == null) {
      // `${1:a/.../}` cannot be re-parsed as a transform (it is default text,
      // like upstream); the originating placeholder is still in the tree and
      // supplies the default through the backfill pass on re-parse.
      return '\${$index$transformString}';
    } else if (choice != null) {
      return '\${$index|${choice!.toTextmateString(preserveTransformFlags: preserveTransformFlags, resolvedVariablesAsText: resolvedVariablesAsText)}|$transformString}';
    } else {
      return '\${$index:${_children.map((_Marker child) => child.toTextmateString(preserveTransformFlags: preserveTransformFlags, resolvedVariablesAsText: resolvedVariablesAsText)).join()}$transformString}';
    }
  }

  @override
  _Marker clone() {
    final _Placeholder copy = _Placeholder(index);
    copy.transform = transform;
    copy._backfilledChildren = _backfilledChildren;
    for (final _Marker child in _children) {
      copy.appendChild(child.clone());
    }
    return copy;
  }
}

class _Variable extends _TransformableMarker {
  _Variable(this.name);

  final String name;

  /// Port of upstream `Variable.resolve`: resolve with [value], applying the
  /// transform to `value ?? ''` even when the variable is unresolved (upstream
  /// `value = this.transform.resolve(value || '')` before the `undefined`
  /// check, `snippetParser.ts:496-506`). A null result keeps the default
  /// children untouched.
  void resolveValue(String? value) {
    final SnippetTransform? markerTransform = transform;
    if (markerTransform != null) {
      value = markerTransform.resolve(value ?? '');
    }
    if (value != null) {
      _children.clear();
      appendChild(_Text(value));
    }
  }

  @override
  String toTextmateString({
    bool preserveTransformFlags = false,
    bool resolvedVariablesAsText = false,
  }) {
    if (resolvedVariablesAsText) {
      // A variable's children are its resolved value (or its default when the
      // variable was not resolved); writing them as text is what upstream's
      // resolved marker tree renders and keeps a later fragment's parse from
      // resolving this variable again (`snippetSession.ts:636-647`).
      return _children
          .map(
            (_Marker child) => child.toTextmateString(
              preserveTransformFlags: preserveTransformFlags,
              resolvedVariablesAsText: resolvedVariablesAsText,
            ),
          )
          .join();
    }
    final String transformString = transform == null
        ? ''
        : transform!._serializeTransform(
            preserveAllFlags: preserveTransformFlags,
          );
    if (_children.isEmpty) {
      return '\${$name$transformString}';
    } else {
      return '\${$name:${_children.map((_Marker child) => child.toTextmateString(preserveTransformFlags: preserveTransformFlags, resolvedVariablesAsText: resolvedVariablesAsText)).join()}$transformString}';
    }
  }

  @override
  _Marker clone() {
    final _Variable copy = _Variable(name);
    copy.transform = transform;
    for (final _Marker child in _children) {
      copy.appendChild(child.clone());
    }
    return copy;
  }
}

class _SnippetTree extends _Marker {
  List<_Placeholder> get placeholders {
    final List<_Placeholder> all = <_Placeholder>[];
    walk((_Marker marker) {
      if (marker is _Placeholder) all.add(marker);
      return true;
    });
    return all;
  }

  void walk(bool Function(_Marker marker) visitor) =>
      _walkMarkers(_children, visitor);

  /// Port of upstream `TextmateSnippet.offset`: the text offset of [marker], or
  /// -1 when it is not part of this tree.
  int offset(_Marker marker) {
    int pos = 0;
    bool found = false;
    walk((_Marker candidate) {
      if (candidate == marker) {
        found = true;
        return false;
      }
      pos += candidate.len;
      return true;
    });
    return found ? pos : -1;
  }

  /// Port of upstream `TextmateSnippet.fullLen`.
  int fullLen(_Marker marker) {
    int ret = 0;
    _walkMarkers(<_Marker>[marker], (_Marker candidate) {
      ret += candidate.len;
      return true;
    });
    return ret;
  }

  /// Port of upstream `TextmateSnippet.resolveVariables` (`snippetParser.ts:611-621`).
  ///
  /// Resolves every variable in walk order and returns the effective values:
  /// [variables] plus the non-null answers of the optional host [resolver].
  /// Like upstream, resolving a variable replaces its children before the
  /// walk descends, so variables inside a replaced default are not visited.
  ///
  /// A [SnippetVariableOccurrenceResolver] is asked once per variable
  /// occurrence with a [SnippetVariableInfo] holding the leading whitespace of
  /// the template text preceding it (the walk mirrors upstream
  /// `variable.snippet.walk` in `snippetVariables.ts:119-131`, including the
  /// resolved `Text` children visited after a resolved variable). A plain
  /// name-based resolver keeps the port's once-per-distinct-name call count;
  /// the answers are also stored in the effective map so a later
  /// [adjustSnippetWhitespace] replay (which has no resolver) resolves from
  /// the snapshot.
  ///
  /// When [replayOccurrences] is supplied (the replay path), the walk does not
  /// consult [variables] or [resolver] at all: every visited variable
  /// occurrence takes its pre-transform answer from that list by occurrence
  /// index. That preserves an occurrence-aware resolver's original answer for
  /// each occurrence (`$SELECTION` indentation, for example); the name-keyed
  /// [variables] map alone would use the last answer for every occurrence.
  /// When [recordOccurrences] is supplied (the parse path), the pre-transform
  /// answer of every visited occurrence is appended to it in walk order, for
  /// a later [adjustSnippetWhitespace] replay.
  Map<String, String> resolveVariables(
    Map<String, String> variables, {
    SnippetVariableResolver? resolver,
    List<String?>? replayOccurrences,
    List<String?>? recordOccurrences,
  }) {
    final Map<String, String> effective = Map<String, String>.of(variables);
    final SnippetVariableOccurrenceResolver? occurrenceResolver =
        resolver is SnippetVariableOccurrenceResolver ? resolver : null;
    final Set<String> asked = <String>{};
    int occurrenceIndex = 0;
    String templateLeadingWhitespace = '';
    walk((_Marker marker) {
      if (marker is _Text) {
        // Upstream resolver walk: `getLeadingWhitespace(splitLines(marker.value).pop()!)`.
        templateLeadingWhitespace = getLeadingWhitespace(
          marker.value.split(_lineBreakRegExp).last,
        );
      } else if (marker is _Variable) {
        final String name = marker.name;
        final int currentOccurrence = occurrenceIndex++;
        String? value;
        if (replayOccurrences != null) {
          value = currentOccurrence < replayOccurrences.length
              ? replayOccurrences[currentOccurrence]
              : null;
        } else if (variables.containsKey(name)) {
          value = variables[name];
        } else if (resolver != null &&
            (occurrenceResolver != null || asked.add(name))) {
          final SnippetVariableInfo info = SnippetVariableInfo(
            name: name,
            templateLeadingWhitespace: templateLeadingWhitespace,
          );
          value = occurrenceResolver != null
              ? occurrenceResolver.resolveOccurrence(info)
              : resolver.resolve(name);
          if (value != null) effective[name] = value;
        } else {
          // Replay from the snapshot, or a later occurrence of a name a plain
          // resolver already answered (the port's map-shaped model).
          value = effective[name];
        }
        recordOccurrences?.add(value);
        marker.resolveValue(value);
      }
      return true;
    });
    return effective;
  }

  /// Port of upstream `SnippetParser.ensureFinalTabstop`.
  void ensureFinalTabstop(bool enforceFinalTabstop, bool insertFinalTabstop) {
    if (enforceFinalTabstop ||
        (insertFinalTabstop && placeholders.isNotEmpty)) {
      final bool hasFinalTabstop = placeholders.any(
        (_Placeholder placeholder) => placeholder.index == 0,
      );
      if (!hasFinalTabstop) appendChild(_Placeholder(0));
    }
  }

  /// Port of the marker walk in upstream `SnippetSession.adjustWhitespace`
  /// (`snippetSession.ts:431-476`); see [adjustSnippetWhitespace].
  void adjustWhitespace({
    required String lineLeadingWhitespace,
    required int tabSize,
    required bool insertSpaces,
    required String eol,
    required bool adjustIndentation,
  }) {
    // `snippetTextString` caches `toString()` for the "text starts after a
    // line break" check and is reset whenever a text marker is replaced.
    String? snippetTextString;
    walk((_Marker marker) {
      // All text elements that are not inside a choice.
      if (marker is! _Text || marker.parent is _Choice) return true;

      final List<String> lines = marker.value.split(_lineBreakRegExp);
      if (adjustIndentation) {
        // - the snippet start doesn't get extra-indented
        //   (lineLeadingWhitespace), only normalized
        // - all N+1 lines get extra-indented and normalized
        // - the text start gets extra-indented and normalized when following
        //   a line break
        final int offset = this.offset(marker);
        if (offset == 0) {
          lines[0] = normalizeIndentation(lines[0], tabSize, insertSpaces);
        } else if (offset > 0) {
          final String textString = snippetTextString ??= toString();
          final int prevChar = textString.codeUnitAt(offset - 1);
          if (prevChar == 0x0A || prevChar == 0x0D) {
            lines[0] = normalizeIndentation(
              lineLeadingWhitespace + lines[0],
              tabSize,
              insertSpaces,
            );
          }
        }
        for (int i = 1; i < lines.length; i++) {
          lines[i] = normalizeIndentation(
            lineLeadingWhitespace + lines[i],
            tabSize,
            insertSpaces,
          );
        }
      }
      final String newValue = lines.join(eol);
      if (newValue != marker.value) {
        final _Marker? parent = marker.parent;
        parent?.replace(marker, <_Marker>[_Text(newValue)]);
        snippetTextString = null;
      }
      return true;
    });
  }

  @override
  String toTextmateString({
    bool preserveTransformFlags = false,
    bool resolvedVariablesAsText = false,
  }) =>
      _children
          .map(
            (_Marker child) => child.toTextmateString(
              preserveTransformFlags: preserveTransformFlags,
              resolvedVariablesAsText: resolvedVariablesAsText,
            ),
          )
          .join();

  @override
  _SnippetTree clone() {
    final _SnippetTree copy = _SnippetTree();
    for (final _Marker child in _children) {
      copy.appendChild(child.clone());
    }
    return copy;
  }
}

// ---------------------------------------------------------------------------
// Scanner (upstream `Scanner`).
// ---------------------------------------------------------------------------

enum _TokenType {
  dollar,
  colon,
  comma,
  curlyOpen,
  curlyClose,
  backslash,
  forwardslash,
  pipe,
  int,
  variableName,
  format,
  plus,
  dash,
  questionMark,
  eof,
}

class _Token {
  const _Token(this.type, this.pos, this.len);

  final _TokenType type;
  final int pos;
  final int len;
}

class _Scanner {
  static const Map<int, _TokenType> _table = <int, _TokenType>{
    0x24: _TokenType.dollar, // $
    0x3A: _TokenType.colon, // :
    0x2C: _TokenType.comma, // ,
    0x7B: _TokenType.curlyOpen, // {
    0x7D: _TokenType.curlyClose, // }
    0x5C: _TokenType.backslash, // \
    0x2F: _TokenType.forwardslash, // /
    0x7C: _TokenType.pipe, // |
    0x2B: _TokenType.plus, // +
    0x2D: _TokenType.dash, // -
    0x3F: _TokenType.questionMark, // ?
  };

  static bool isDigitCharacter(int ch) => ch >= 0x30 && ch <= 0x39;

  static bool isVariableCharacter(int ch) =>
      ch == 0x5F ||
      (ch >= 0x61 && ch <= 0x7A) ||
      (ch >= 0x41 && ch <= 0x5A);

  String value = '';
  int pos = 0;

  void text(String source) {
    value = source;
    pos = 0;
  }

  String tokenText(_Token token) =>
      value.substring(token.pos, token.pos + token.len);

  int? _codeAt(int index) =>
      index >= 0 && index < value.length ? value.codeUnitAt(index) : null;

  _Token next() {
    if (pos >= value.length) {
      return _Token(_TokenType.eof, pos, 0);
    }

    final int start = pos;
    final int ch = value.codeUnitAt(start);
    final _TokenType? staticType = _table[ch];
    if (staticType != null) {
      pos += 1;
      return _Token(staticType, start, 1);
    }

    if (isDigitCharacter(ch)) {
      int len = 1;
      int? next = _codeAt(start + len);
      while (next != null && isDigitCharacter(next)) {
        len += 1;
        next = _codeAt(start + len);
      }
      pos += len;
      return _Token(_TokenType.int, start, len);
    }

    if (isVariableCharacter(ch)) {
      int len = 0;
      int? next;
      do {
        len += 1;
        next = _codeAt(start + len);
      } while (next != null &&
          (isVariableCharacter(next) || isDigitCharacter(next)));
      pos += len;
      return _Token(_TokenType.variableName, start, len);
    }

    // A run of characters that are neither special, digits nor variable chars.
    int len = 0;
    int? next = ch;
    while (next != null &&
        !_table.containsKey(next) &&
        !isDigitCharacter(next) &&
        !isVariableCharacter(next)) {
      len += 1;
      next = _codeAt(start + len);
    }
    pos += len;
    return _Token(_TokenType.format, start, len);
  }
}

// ---------------------------------------------------------------------------
// Parser (upstream `SnippetParser` internals).
// ---------------------------------------------------------------------------

class _SnippetParser {
  _SnippetParser();

  final _Scanner _scanner = _Scanner();
  _Token _token = const _Token(_TokenType.eof, 0, 0);

  _SnippetTree parseFragment(String value) {
    final _SnippetTree snippet = _SnippetTree();
    _scanner.text(value);
    _token = _scanner.next();
    while (_parse(snippet)) {
      // nothing
    }

    // Fill in values for placeholders. The first placeholder of an index that
    // has a value defines the value for all placeholders with that index.
    final Map<int, List<_Marker>?> placeholderDefaultValues =
        <int, List<_Marker>?>{
          // A final tab stop never provides a default value.
          0: null,
        };
    final List<_Placeholder> incompletePlaceholders = <_Placeholder>[];
    snippet.walk((_Marker marker) {
      if (marker is _Placeholder) {
        if (marker.index == 0) {
          placeholderDefaultValues[0] = null;
        } else if (!placeholderDefaultValues.containsKey(marker.index) &&
            marker.children.isNotEmpty) {
          placeholderDefaultValues[marker.index] = marker.children;
        } else {
          incompletePlaceholders.add(marker);
        }
      }
      return true;
    });

    void fillInIncompletePlaceholder(
      _Placeholder placeholder,
      Set<int> stack,
    ) {
      final List<_Marker>? defaultValues =
          placeholderDefaultValues[placeholder.index];
      if (defaultValues == null) return;
      final _Placeholder clone = _Placeholder(placeholder.index)
        ..transform = placeholder.transform
        .._backfilledChildren = true;
      for (final _Marker child in defaultValues) {
        final _Marker newChild = child.clone();
        clone.appendChild(newChild);
        // "recurse" on children that are again placeholders
        if (newChild is _Placeholder &&
            placeholderDefaultValues.containsKey(newChild.index) &&
            !stack.contains(newChild.index)) {
          stack.add(newChild.index);
          fillInIncompletePlaceholder(newChild, stack);
          stack.remove(newChild.index);
        }
      }
      snippet.replace(placeholder, <_Marker>[clone]);
    }

    final Set<int> stack = <int>{};
    for (final _Placeholder placeholder in incompletePlaceholders) {
      fillInIncompletePlaceholder(placeholder, stack);
    }
    return snippet;
  }

  // -------------------------------------------------------------------------
  // Token helpers (upstream `_accept`, `_backTo`, `_until`).
  // -------------------------------------------------------------------------

  bool _accept([_TokenType? type]) {
    if (type == null || _token.type == type) {
      _token = _scanner.next();
      return true;
    }
    return false;
  }

  /// Consumes [type] and returns its text, or null when the token does not
  /// match. Passing null accepts any token (`_accept(undefined, true)`).
  String? _acceptText([_TokenType? type]) {
    if (type == null || _token.type == type) {
      final String text = _scanner.tokenText(_token);
      _token = _scanner.next();
      return text;
    }
    return null;
  }

  bool _backTo(_Token token) {
    _scanner.pos = token.pos + token.len;
    _token = token;
    return false;
  }

  /// Port of upstream `_until`; returns null where upstream returns false.
  String? _until(_TokenType type) {
    final _Token start = _token;
    while (_token.type != type) {
      if (_token.type == _TokenType.eof) {
        return null;
      } else if (_token.type == _TokenType.backslash) {
        final _Token nextToken = _scanner.next();
        if (nextToken.type != _TokenType.dollar &&
            nextToken.type != _TokenType.curlyClose &&
            nextToken.type != _TokenType.backslash) {
          return null;
        }
      }
      _token = _scanner.next();
    }
    final String value = _scanner.value
        .substring(start.pos, _token.pos)
        .replaceAllMapped(
          RegExp(r'\\(\$|\}|\\)'),
          (Match match) => match[1]!,
        );
    _token = _scanner.next();
    return value;
  }

  // -------------------------------------------------------------------------
  // Grammar rules (upstream `_parse*`).
  // -------------------------------------------------------------------------

  bool _parse(_Marker marker) {
    return _parseEscaped(marker) ||
        _parseTabstopOrVariableName(marker) ||
        _parseComplexPlaceholder(marker) ||
        _parseComplexVariable(marker) ||
        _parseAnything(marker);
  }

  /// `$, \\, \}` -> just text.
  bool _parseEscaped(_Marker marker) {
    String? value = _acceptText(_TokenType.backslash);
    if (value == null) return false;
    value =
        _acceptText(_TokenType.dollar) ??
        _acceptText(_TokenType.curlyClose) ??
        _acceptText(_TokenType.backslash) ??
        value;
    marker.appendChild(_Text(value));
    return true;
  }

  /// `$foo` -> variable, `$1` -> tab stop.
  bool _parseTabstopOrVariableName(_Marker parent) {
    final _Token token = _token;
    if (!_accept(_TokenType.dollar)) return _backTo(token);
    final String? value =
        _acceptText(_TokenType.variableName) ?? _acceptText(_TokenType.int);
    if (value == null) return _backTo(token);
    parent.appendChild(
      RegExp(r'^\d+$').hasMatch(value)
          ? _Placeholder(int.parse(value))
          : _Variable(value),
    );
    return true;
  }

  /// `${1:<children>}`, `${1}`, `${1|a,b|}` and `${1/regex/format/options}`.
  bool _parseComplexPlaceholder(_Marker parent) {
    final _Token token = _token;
    if (!_accept(_TokenType.dollar) || !_accept(_TokenType.curlyOpen)) {
      return _backTo(token);
    }
    final String? index = _acceptText(_TokenType.int);
    if (index == null) return _backTo(token);

    final _Placeholder placeholder = _Placeholder(int.parse(index));

    if (_accept(_TokenType.colon)) {
      // ${1:<children>}
      while (true) {
        if (_accept(_TokenType.curlyClose)) {
          parent.appendChild(placeholder);
          return true;
        }
        if (_parse(placeholder)) continue;
        // fallback
        parent.appendChild(_Text('\${$index:'));
        for (final _Marker child in placeholder.children) {
          parent.appendChild(child);
        }
        return true;
      }
    } else if (placeholder.index > 0 && _accept(_TokenType.pipe)) {
      // ${1|one,two,three|}
      final _Choice choice = _Choice();
      while (true) {
        if (_parseChoiceElement(choice)) {
          if (_accept(_TokenType.comma)) continue;
          if (_accept(_TokenType.pipe)) {
            placeholder.appendChild(choice);
            if (_accept(_TokenType.curlyClose)) {
              parent.appendChild(placeholder);
              return true;
            }
          }
        }
        _backTo(token);
        return false;
      }
    } else if (_accept(_TokenType.forwardslash)) {
      // ${1/<regex>/<format>/<options>}
      if (_parseTransform(placeholder)) {
        parent.appendChild(placeholder);
        return true;
      }
      return _backTo(token);
    } else if (_accept(_TokenType.curlyClose)) {
      // ${1}
      parent.appendChild(placeholder);
      return true;
    } else {
      // ${1 <- missing curly or colon
      return _backTo(token);
    }
  }

  bool _parseChoiceElement(_Choice parent) {
    final _Token token = _token;
    final List<String> values = <String>[];
    while (true) {
      if (_token.type == _TokenType.comma || _token.type == _TokenType.pipe) {
        break;
      }
      String? value = _acceptText(_TokenType.backslash);
      if (value != null) {
        // \, \|, or \\
        value =
            _acceptText(_TokenType.comma) ??
            _acceptText(_TokenType.pipe) ??
            _acceptText(_TokenType.backslash) ??
            value;
      } else {
        value = _acceptText();
      }
      if (value == null || value.isEmpty) {
        // EOF
        return _backTo(token);
      }
      values.add(value);
    }
    if (values.isEmpty) return _backTo(token);
    parent.appendChild(_Text(values.join()));
    return true;
  }

  /// `${foo:<children>}`, `${foo}` and `${foo/regex/format/options}`.
  bool _parseComplexVariable(_Marker parent) {
    final _Token token = _token;
    if (!_accept(_TokenType.dollar) || !_accept(_TokenType.curlyOpen)) {
      return _backTo(token);
    }
    final String? name = _acceptText(_TokenType.variableName);
    if (name == null) return _backTo(token);

    final _Variable variable = _Variable(name);

    if (_accept(_TokenType.colon)) {
      // ${foo:<children>}
      while (true) {
        if (_accept(_TokenType.curlyClose)) {
          parent.appendChild(variable);
          return true;
        }
        if (_parse(variable)) continue;
        // fallback
        parent.appendChild(_Text('\${$name:'));
        for (final _Marker child in variable.children) {
          parent.appendChild(child);
        }
        return true;
      }
    } else if (_accept(_TokenType.forwardslash)) {
      // ${foo/<regex>/<format>/<options>}
      if (_parseTransform(variable)) {
        parent.appendChild(variable);
        return true;
      }
      return _backTo(token);
    } else if (_accept(_TokenType.curlyClose)) {
      // ${foo}
      parent.appendChild(variable);
      return true;
    } else {
      // ${foo <- missing curly or colon
      return _backTo(token);
    }
  }

  /// `...<regex>/<format>/<options>}` (upstream `_parseTransform`).
  bool _parseTransform(_TransformableMarker parent) {
    String regexValue = '';
    String regexOptions = '';
    final List<Object> parts = <Object>[];

    // (1) /regex
    while (true) {
      if (_accept(_TokenType.forwardslash)) break;
      final String? escaped = _acceptText(_TokenType.backslash);
      if (escaped != null) {
        regexValue += _acceptText(_TokenType.forwardslash) ?? escaped;
        continue;
      }
      if (_token.type != _TokenType.eof) {
        regexValue += _acceptText()!;
        continue;
      }
      return false;
    }

    // (2) /format
    while (true) {
      if (_accept(_TokenType.forwardslash)) break;
      final String? escaped = _acceptText(_TokenType.backslash);
      if (escaped != null) {
        _appendPart(
          parts,
          _acceptText(_TokenType.backslash) ??
              _acceptText(_TokenType.forwardslash) ??
              escaped,
        );
        continue;
      }
      if (_parseFormatString(parts)) continue;
      if (_parseAnythingPart(parts)) continue;
      return false;
    }

    // (3) /option
    while (true) {
      if (_accept(_TokenType.curlyClose)) break;
      if (_token.type != _TokenType.eof) {
        regexOptions += _acceptText()!;
        continue;
      }
      return false;
    }

    final SnippetTransform? transform = _buildTransform(
      regexValue,
      regexOptions,
      parts,
    );
    if (transform == null) {
      // invalid regexp
      return false;
    }
    parent.transform = transform;
    return true;
  }

  void _appendPart(List<Object> parts, String text) {
    if (parts.isNotEmpty && parts.last is String) {
      parts[parts.length - 1] = (parts.last as String) + text;
    } else {
      parts.add(text);
    }
  }

  /// `${1:/upcase}`, `${1:+if}`, `${1:-else}`, `${1:?if:else}`, `${1:else}`
  /// (upstream `_parseFormatString`).
  bool _parseFormatString(List<Object> parts) {
    final _Token token = _token;
    if (!_accept(_TokenType.dollar)) return false;

    bool complex = false;
    if (_accept(_TokenType.curlyOpen)) complex = true;

    final String? index = _acceptText(_TokenType.int);
    if (index == null || index.isEmpty) return _backTo(token);
    final int formatIndex = int.parse(index);

    if (!complex) {
      // $1
      parts.add(SnippetFormatString(formatIndex));
      return true;
    } else if (_accept(_TokenType.curlyClose)) {
      // ${1}
      parts.add(SnippetFormatString(formatIndex));
      return true;
    } else if (!_accept(_TokenType.colon)) {
      return _backTo(token);
    }

    if (_accept(_TokenType.forwardslash)) {
      // ${1:/upcase}
      final String? shorthand = _acceptText(_TokenType.variableName);
      if (shorthand == null || !_accept(_TokenType.curlyClose)) {
        return _backTo(token);
      }
      parts.add(SnippetFormatString(formatIndex, shorthandName: shorthand));
      return true;
    } else if (_accept(_TokenType.plus)) {
      // ${1:+<if>}
      final String? ifValue = _until(_TokenType.curlyClose);
      if (ifValue != null && ifValue.isNotEmpty) {
        parts.add(SnippetFormatString(formatIndex, ifValue: ifValue));
        return true;
      }
    } else if (_accept(_TokenType.dash)) {
      // ${2:-<else>}
      final String? elseValue = _until(_TokenType.curlyClose);
      if (elseValue != null && elseValue.isNotEmpty) {
        parts.add(SnippetFormatString(formatIndex, elseValue: elseValue));
        return true;
      }
    } else if (_accept(_TokenType.questionMark)) {
      // ${2:?<if>:<else>}
      final String? ifValue = _until(_TokenType.colon);
      if (ifValue != null && ifValue.isNotEmpty) {
        final String? elseValue = _until(_TokenType.curlyClose);
        if (elseValue != null && elseValue.isNotEmpty) {
          parts.add(
            SnippetFormatString(
              formatIndex,
              ifValue: ifValue,
              elseValue: elseValue,
            ),
          );
          return true;
        }
      }
    } else {
      // ${1:<else>}
      final String? elseValue = _until(_TokenType.curlyClose);
      if (elseValue != null && elseValue.isNotEmpty) {
        parts.add(SnippetFormatString(formatIndex, elseValue: elseValue));
        return true;
      }
    }
    return _backTo(token);
  }

  bool _parseAnything(_Marker marker) {
    if (_token.type != _TokenType.eof) {
      marker.appendChild(_Text(_scanner.tokenText(_token)));
      _accept();
      return true;
    }
    return false;
  }

  bool _parseAnythingPart(List<Object> parts) {
    if (_token.type != _TokenType.eof) {
      _appendPart(parts, _scanner.tokenText(_token));
      _accept();
      return true;
    }
    return false;
  }
}

/// Builds a transform, or returns null when the regexp or flags are invalid
/// (upstream relies on `new RegExp` throwing, which makes the parse fall back
/// to literal text).
///
/// Flag validation follows JS `RegExp`: `g i m s u y d v` in any order, no
/// duplicates, and `u` / `v` are mutually exclusive. Dart's `RegExp` has no
/// `y`, `d` or `v` flag; `y` is emulated by [SnippetTransform], `d` is a no-op
/// for transform output, and `v` is compiled as `u` only for patterns whose
/// v and u semantics coincide (see [_unicodeSetsNeedsUnicodeMode]).
SnippetTransform? _buildTransform(
  String pattern,
  String options,
  List<Object> parts,
) {
  final Set<String> seen = <String>{};
  bool ignoreCase = false;
  bool global = false;
  bool multiLine = false;
  bool dotAll = false;
  bool unicode = false;
  bool sticky = false;
  bool hasIndices = false;
  bool unicodeSets = false;
  for (int i = 0; i < options.length; i++) {
    final String flag = options[i];
    // `new RegExp` throws SyntaxError for a duplicate flag.
    if (!seen.add(flag)) return null;
    if (flag == 'g') {
      global = true;
    } else if (flag == 'i') {
      ignoreCase = true;
    } else if (flag == 'm') {
      multiLine = true;
    } else if (flag == 's') {
      dotAll = true;
    } else if (flag == 'u') {
      unicode = true;
    } else if (flag == 'y') {
      sticky = true;
    } else if (flag == 'd') {
      hasIndices = true;
    } else if (flag == 'v') {
      unicodeSets = true;
    } else {
      return null;
    }
  }
  // `new RegExp` throws for `u` and `v` together.
  if (unicode && unicodeSets) return null;
  if (unicodeSets &&
      _unicodeSetsNeedsUnicodeMode(pattern, ignoreCase: ignoreCase)) {
    // Real unicodeSets semantics cannot be reproduced by Dart's `u` engine.
    // Reject the pattern (parse falls back to literal text) instead of
    // silently accepting a different meaning.
    return null;
  }
  try {
    final RegExp regexp = RegExp(
      pattern,
      caseSensitive: !ignoreCase,
      multiLine: multiLine,
      dotAll: dotAll,
      // Valid `v` patterns in the supported subset have the same semantics as
      // `u` mode; string property escapes (`\p{RGI_Emoji}`) etc. are unknown
      // to the `u` engine and throw, so they fall back as well.
      unicode: unicode || unicodeSets,
    );
    return SnippetTransform._(
      regexp,
      parts,
      pattern: pattern,
      options: options,
      ignoreCase: ignoreCase,
      global: global,
      multiLine: multiLine,
      dotAll: dotAll,
      unicode: unicode,
      sticky: sticky,
      hasIndices: hasIndices,
      unicodeSets: unicodeSets,
    );
  } on FormatException {
    return null;
  }
}

/// Whether a `v` (`unicodeSets`) flag pattern uses v-only syntax or semantics
/// that Dart's `unicode: true` (`u`) engine cannot reproduce.
///
/// Compared with `u` mode, V8's `v` mode adds set notation (`&&`, `--`, nested
/// classes inside a class), `\q{...}` string literals, string property escapes
/// and a different case-folding path for `\p`/`\P` property sets: e.g.
/// `/\p{ASCII}/iu` matches the Kelvin sign and long s while `/\p{ASCII}/iv`
/// does not, and `\P{Lowercase_Letter}/iv` folds the complement unlike `iu`.
/// Patterns combining `v` + `i` with any property escape are therefore
/// rejected as well; positive property escapes without `i` behave like `u`.
/// String property escapes are rejected later by the Dart engine (`u` unknown
/// property) even though this scanner does not special-case them.
bool _unicodeSetsNeedsUnicodeMode(String pattern, {required bool ignoreCase}) {
  bool inClass = false;
  for (int i = 0; i < pattern.length; i++) {
    final String ch = pattern[i];
    if (ch == '\\') {
      if (i + 1 >= pattern.length) break; // dangling escape; RegExp rejects it
      final String escaped = pattern[i + 1];
      if (escaped == 'q') return true;
      if (ignoreCase && (escaped == 'p' || escaped == 'P')) return true;
      i++;
      continue;
    }
    if (inClass) {
      if (ch == ']') {
        inClass = false;
      } else if (ch == '[') {
        // v-only nested class / set operand (`[[a-z]--[aeiou]]`).
        return true;
      } else if (i + 1 < pattern.length &&
          ((ch == '&' && pattern[i + 1] == '&') ||
              (ch == '-' && pattern[i + 1] == '-'))) {
        // v-only set intersection / subtraction.
        return true;
      }
    } else if (ch == '[') {
      inClass = true;
    }
  }
  return false;
}
