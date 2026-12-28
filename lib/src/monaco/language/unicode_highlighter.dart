// Unicode highlighter core for the standalone Monaco port (MON-F-60).
//
// Pure-Dart port of VS Code's Unicode highlighter computation:
//
//   * `src/vs/editor/common/services/unicodeTextModelHighlighter.ts`
//     (`UnicodeTextModelHighlighter`, `CodePointHighlighter`,
//     `computeUnicodeHighlights`, `computeUnicodeHighlightReason`)
//   * `src/vs/base/common/strings.ts` (`isBasicASCII`, `AmbiguousCharacters`,
//     `InvisibleCharacters`)
//   * `src/vs/editor/common/config/editorOptions.ts` (`IUnicodeHighlightOptions`
//     defaults, `inUntrustedWorkspace`, `resolveOptions` in
//     `contrib/unicodeHighlighter/browser/unicodeHighlighter.ts`)
//   * `src/vs/editor/common/viewModel/viewModelDecoration.ts`
//     (`isModelDecorationInComment` / `isModelDecorationInString`, adapted to a
//     token classifier callback; see [TokenizedUnicodeHighlightContext]).
//
// This file is UI-free: it produces highlight ranges/reasons/counts and never
// renders decorations, banners or hover.  Wiring it into the controller / view
// is intentionally out of scope for this step.
//
// Upstream semantics preserved
// ----------------------------
// * Defaults match `EditorOption.unicodeHighlighting`:
//   `nonBasicASCII: 'inUntrustedWorkspace'`, `invisibleCharacters: true`,
//   `ambiguousCharacters: true`, `includeComments: 'inUntrustedWorkspace'`,
//   `includeStrings: true`, `allowedCharacters: {}`,
//   `allowedLocales: {_os: true, _vscode: true}`.
//   `resolveOptions` maps `inUntrustedWorkspace` to `!trusted`.  So in a
//   trusted workspace the defaults are: highlight invisible + ambiguous
//   characters, skip comments (`includeComments` resolves to false), include
//   strings, and do NOT highlight all non-basic ASCII.  In an untrusted
//   workspace non-basic ASCII is highlighted, comments are included and
//   strings stay included ("all non-ASCII characters are highlighted in
//   untrusted workspaces", VS Code 1.63 release notes).
// * Priority inside the per-character decision: `allowedCharacters` first, then
//   `nonBasicASCII` (everything non-basic ASCII), then the "native word" rule,
//   then invisible, then ambiguous.  A character whose highlight is decided by
//   `nonBasicASCII` is reported as `nonBasicAscii`, not invisible/ambiguous.
// * "Native word" rule (upstream `shouldHighlightNonBasicASCII`): a candidate is
//   not highlighted when the default word containing it has no basic ASCII
//   character but at least one non-ambiguous, non-invisible non-basic ASCII
//   character.  This keeps ordinary Cyrillic/Greek/Chinese words from being
//   flagged while still flagging mixed-script spoofing (`pривет`).
// * `allowedLocales` follows upstream `AmbiguousCharacters.getInstance`: keep
//   only locale names present in the data, intersect their maps (a character is
//   unambiguous in a locale when that locale's bucket omits it), fall back to
//   the `_default` bucket when no locale is recognised, and always merge the
//   `_common` bucket.  `_os` / `_vscode` are resolved to injected locale
//   strings before this step (unresolved entries are skipped; upstream maps
//   them to the OS / VS Code locale).
// * Invisible characters use the flattened union of every locale bucket, like
//   `InvisibleCharacters.getData()`; they are not locale-filtered.
// * The 1000-result cap and count bookkeeping mirror the worker: counts include
//   every detected character, `hasMore` is set when a 1001st character is found
//   (that character increments its counter but is not reported).
//
// Deliberate differences from upstream (documented per member)
// ------------------------------------------------------------
// * `includeComments` / `includeStrings` are applied here: upstream's worker
//   returns every range and the decoration layer hides comment/string
//   decorations (`hideInCommentTokens` / `hideInStringTokens`).  This service
//   accepts a [UnicodeHighlightContextProvider] and omits suppressed ranges
//   from `highlights`; counters still count them, like the upstream worker.
// * Scanning is per Unicode code point (runes).  Upstream builds a JS regex
//   without the `u` flag, so astral characters can produce a partial
//   high-surrogate range and a second full-pair range on the same character.
//   This port always reports exactly one range covering the full surrogate
//   pair (columns are still UTF-16 code-unit columns, like Monaco).
// * `severity` is carried on each result (default `warning`, upstream's
//   warning styling); upstream has no severity field in the computation.
// * `startOffset` / `endOffset` (UTF-16 document offsets) are provided for
//   consumers; when no `offsetAt` callback is supplied they assume `\n` line
//   separators.  `UnicodeHighlighter.highlight(Document, ...)` uses
//   `Document.getOffsetAt`, so `\r\n` documents are exact there.

import 'dart:math' as math;

import '../textbuffer/document.dart';
import '../textbuffer/range.dart';
import 'tokenization/tokenization_types.dart';
import 'unicode_highlighter_data.dart';

/// Upstream `MAX_RESULT_LENGTH` in `computeUnicodeHighlights`.
const int unicodeHighlightMaxResultLength = 1000;

/// Characters the invisible check never reports:
/// upstream `isAllowedInvisibleCharacter` (`' '`, `'\n'`, `'\t'`).
const Set<int> _allowedInvisibleCodePoints = <int>{0x20, 0x0A, 0x09};

/// 1:1: `strings.isBasicASCII` for a single code point.
///
/// Basic ASCII is U+0020..U+007E plus tab, line feed and carriage return.
/// DEL (U+007F), C0 controls other than tab/LF/CR and every character above
/// U+007E are non-basic ASCII, exactly like upstream / the option description.
bool isBasicAsciiCodePoint(int codePoint) =>
    codePoint == 0x09 ||
    codePoint == 0x0A ||
    codePoint == 0x0D ||
    (codePoint >= 0x20 && codePoint <= 0x7E);

/// 1:1: `strings.isBasicASCII(str)`.
///
/// True when every code point in [value] is basic ASCII; the empty string is
/// basic ASCII (upstream regex `^[\t\n\r\x20-\x7E]*$`).
bool isBasicAscii(String value) {
  for (final int codePoint in value.runes) {
    if (!isBasicAsciiCodePoint(codePoint)) return false;
  }
  return true;
}

/// 1:1: `strings.InvisibleCharacters` (`src/vs/base/common/strings.ts`).
///
/// Upstream flattens every bucket of its raw data (including locale-specific
/// buckets) into one set; [codePoints] and [isInvisibleCharacter] mirror that.
/// The data itself lives in `unicode_highlighter_data.dart`.
class UnicodeInvisibleCharacters {
  UnicodeInvisibleCharacters._();

  static final Set<int> _data = Set<int>.unmodifiable(
    invisibleCharacterCodePoints,
  );

  /// 1:1: `InvisibleCharacters.codePoints`.
  static Set<int> get codePoints => _data;

  /// 1:1: `InvisibleCharacters.isInvisibleCharacter`.
  static bool isInvisibleCharacter(int codePoint) => _data.contains(codePoint);

  /// 1:1: `InvisibleCharacters.containsInvisibleCharacter` (also treats a
  /// plain space as "invisible" for this looser query, matching upstream).
  static bool containsInvisibleCharacter(String value) {
    for (final int codePoint in value.runes) {
      if (isInvisibleCharacter(codePoint) || codePoint == 0x20) return true;
    }
    return false;
  }
}

/// 1:1: `strings.AmbiguousCharacters` (`src/vs/base/common/strings.ts`).
///
/// A locale-aware map from a non-basic-ASCII code point to the basic ASCII
/// character it can be confused with (upstream's "primary confusable").
/// [getInstance] merges the `_common` bucket with the intersection of the
/// recognised [allowedLocales] buckets and falls back to `_default` when none
/// of the supplied locales is present in the data.
class UnicodeAmbiguousCharacters {
  UnicodeAmbiguousCharacters._(this._confusableDictionary);

  final Map<int, int> _confusableDictionary;

  static final Map<String, UnicodeAmbiguousCharacters> _cache =
      <String, UnicodeAmbiguousCharacters>{};

  static final List<String> _locales = List<String>.unmodifiable(
    ambiguousCharacterData.keys.where((String key) => !key.startsWith('_')),
  );

  /// 1:1: `AmbiguousCharacters.getLocales()` — the locale bucket names, in
  /// data order (`cs`, `de`, `es`, `fr`, `it`, `ja`, `ko`, `pl`, `pt-BR`,
  /// `qps-ploc`, `ru`, `tr`, `zh-hans`, `zh-hant`).
  static List<String> getLocales() => _locales;

  /// 1:1: `AmbiguousCharacters.getInstance(locales)`.
  static UnicodeAmbiguousCharacters getInstance(Iterable<String> locales) {
    final List<String> localeList = locales.toList(growable: false);
    // Upstream caches by `Array.from(locales).join(',')`; same key here.
    final String cacheKey = localeList.join(',');
    return _cache.putIfAbsent(
      cacheKey,
      () => UnicodeAmbiguousCharacters._fromLocales(localeList),
    );
  }

  static UnicodeAmbiguousCharacters _fromLocales(List<String> locales) {
    List<String> filtered = locales
        .where(
          (String locale) =>
              !locale.startsWith('_') &&
              ambiguousCharacterData.containsKey(locale),
        )
        .toList(growable: false);
    if (filtered.isEmpty) filtered = const <String>['_default'];

    Map<int, int>? languageSpecificMap;
    for (final String locale in filtered) {
      final Map<int, int> map = _arrayToMap(ambiguousCharacterData[locale]!);
      if (languageSpecificMap == null) {
        languageSpecificMap = map;
      } else {
        // Upstream `intersectMaps`: keep keys present in every locale bucket,
        // taking the value from the first bucket (all buckets agree upstream).
        final Map<int, int> first = languageSpecificMap;
        languageSpecificMap = <int, int>{
          for (final MapEntry<int, int> entry in first.entries)
            if (map.containsKey(entry.key)) entry.key: entry.value,
        };
      }
    }

    final Map<int, int> result = _arrayToMap(
      ambiguousCharacterData['_common']!,
    );
    // Upstream `mergeMaps(commonMap, languageSpecificMap)`: locale entries win;
    // upstream's buckets are disjoint from `_common`, so order is immaterial.
    result.addAll(languageSpecificMap!);
    return UnicodeAmbiguousCharacters._(Map<int, int>.unmodifiable(result));
  }

  static Map<int, int> _arrayToMap(List<int> flatPairs) {
    final Map<int, int> result = <int, int>{};
    for (int i = 0; i + 1 < flatPairs.length; i += 2) {
      result[flatPairs[i]] = flatPairs[i + 1];
    }
    return result;
  }

  /// 1:1: `isAmbiguous(codePoint)`.
  bool isAmbiguous(int codePoint) =>
      _confusableDictionary.containsKey(codePoint);

  /// 1:1: `containsAmbiguousCharacter(str)`.
  bool containsAmbiguousCharacter(String value) {
    for (final int codePoint in value.runes) {
      if (isAmbiguous(codePoint)) return true;
    }
    return false;
  }

  /// 1:1: `getPrimaryConfusable(codePoint)` — the basic ASCII code point the
  /// character can be confused with, or null when it is not ambiguous.
  int? getPrimaryConfusable(int codePoint) => _confusableDictionary[codePoint];

  /// 1:1: `getConfusableCodePoints()`.
  Set<int> getConfusableCodePoints() => _confusableDictionary.keys.toSet();
}

/// Upstream config value type `boolean | 'inUntrustedWorkspace'` used by
/// `nonBasicASCII`, `includeComments` and `includeStrings`.
enum UnicodeHighlightToggle {
  enabled,
  disabled,
  inUntrustedWorkspace;

  /// Upstream `resolveOptions`: `inUntrustedWorkspace` becomes `!trusted`.
  bool resolve({required bool workspaceTrusted}) {
    switch (this) {
      case UnicodeHighlightToggle.enabled:
        return true;
      case UnicodeHighlightToggle.disabled:
        return false;
      case UnicodeHighlightToggle.inUntrustedWorkspace:
        return !workspaceTrusted;
    }
  }
}

/// Severity carried by a highlight.  Upstream renders unicode highlights and
/// the "many characters" banner with warning styling, so [warning] is the
/// default; the enum mirrors [MarkerSeverity] so a UI can map it directly.
enum UnicodeHighlightSeverity { hint, info, warning, error }

/// Per-language default overrides for `editor.unicodeHighlight.*`.
///
/// 1:1 with VS Code's language-specific default configuration in
/// `src/vs/editor/common/languages/modesRegistry.ts` at `bfbf12b35b9`:
///
/// ```json
/// "[plaintext]": {
///   "editor.unicodeHighlight.ambiguousCharacters": false,
///   "editor.unicodeHighlight.invisibleCharacters": false
/// }
/// ```
///
/// `nonBasicASCII` and `includeComments` stay at their configured
/// `inUntrustedWorkspace` value: upstream only disables the ambiguous and
/// invisible checks for plain text. This port's diff panes default to
/// `languageId: 'plaintext'`, so they inherit the override; an explicit
/// `'diff'` language id gets the same overrides for hosts that label diff
/// documents that way.
const Map<String, Map<String, Object?>> unicodeHighlightLanguageDefaults =
    <String, Map<String, Object?>>{
      'plaintext': <String, Object?>{
        'ambiguousCharacters': false,
        'invisibleCharacters': false,
      },
      'diff': <String, Object?>{
        'ambiguousCharacters': false,
        'invisibleCharacters': false,
      },
    };

/// Merges the raw `editor.unicodeHighlight` option value with the upstream
/// per-language default overrides for [languageId].
///
/// Language-specific configuration wins over the base value, matching VS
/// Code's `[language]` configuration override semantics.
Map<String, Object?> unicodeHighlightConfigForLanguage(
  Map<String, Object?> config, {
  String? languageId,
}) {
  final Map<String, Object?> overrides =
      unicodeHighlightLanguageDefaults[languageId] ?? const <String, Object?>{};
  if (overrides.isEmpty) return Map<String, Object?>.of(config);
  return <String, Object?>{...config, ...overrides};
}

/// Raw unicode-highlight configuration, mirroring upstream
/// `IUnicodeHighlightOptions` / `editor.unicodeHighlight.*`.
///
/// The defaults below are identical to the `defaults` object in
/// `UnicodeHighlight` (`editorOptions.ts`) and to the `unicodeHighlight`
/// entry of the controller's `options_registry` (`explicitException` at the
/// time of writing).  [UnicodeHighlightOptions.fromConfig] reads that option's
/// `Map<String, Object?>` value unchanged, so wiring the registry later does
/// not need a second parser.
class UnicodeHighlightOptions {
  const UnicodeHighlightOptions({
    this.nonBasicASCII = UnicodeHighlightToggle.inUntrustedWorkspace,
    this.invisibleCharacters = true,
    this.ambiguousCharacters = true,
    this.includeComments = UnicodeHighlightToggle.inUntrustedWorkspace,
    this.includeStrings = UnicodeHighlightToggle.enabled,
    this.allowedCharacters = const <String>{},
    this.allowedLocales = const <String>{'_os', '_vscode'},
    this.severity = UnicodeHighlightSeverity.warning,
  });

  /// Builds options from the raw `editor.unicodeHighlight` value shape (the
  /// `defaultValue` of the `unicodeHighlight` option in `options_registry`):
  ///
  /// ```json
  /// {"nonBasicASCII": "inUntrustedWorkspace", "invisibleCharacters": true,
  ///  "ambiguousCharacters": true, "includeComments": "inUntrustedWorkspace",
  ///  "includeStrings": true, "allowedCharacters": {}, "allowedLocales": {"_os": true}}
  /// ```
  ///
  /// Missing or malformed entries fall back to [UnicodeHighlightOptions]
  /// defaults.  Like upstream `UnicodeHighlight.validate`
  /// (`validateBooleanMap`, `editorOptions.ts:4574-4589`), `allowedCharacters`
  /// and `allowedLocales` keep only map entries whose value is boolean `true`
  /// (upstream `value === true`); `_updateHighlighter` then reads `Object.keys`
  /// of that validated map (`unicodeHighlighter.ts:164-165`).
  factory UnicodeHighlightOptions.fromConfig(Map<String, Object?> config) {
    const UnicodeHighlightOptions defaults = UnicodeHighlightOptions();
    return UnicodeHighlightOptions(
      nonBasicASCII: _toggleFromConfig(
        config['nonBasicASCII'],
        defaults.nonBasicASCII,
      ),
      invisibleCharacters: _boolFromConfig(
        config['invisibleCharacters'],
        defaults.invisibleCharacters,
      ),
      ambiguousCharacters: _boolFromConfig(
        config['ambiguousCharacters'],
        defaults.ambiguousCharacters,
      ),
      includeComments: _toggleFromConfig(
        config['includeComments'],
        defaults.includeComments,
      ),
      includeStrings: _toggleFromConfig(
        config['includeStrings'],
        defaults.includeStrings,
      ),
      allowedCharacters: _keysFromConfig(config['allowedCharacters']),
      allowedLocales:
          config.containsKey('allowedLocales') &&
              config['allowedLocales'] is Map
          ? _keysFromConfig(config['allowedLocales'])
          : defaults.allowedLocales,
      severity: _severityFromConfig(config['severity'], defaults.severity),
    );
  }

  /// Builds options from the raw `editor.unicodeHighlight` option value (for
  /// example `MonacoEditorOptions.optionValue('unicodeHighlight')`) and the
  /// upstream per-language default overrides for [languageId].
  ///
  /// A missing or non-map value is treated as an empty configuration, so the
  /// registry defaults apply before the language overrides.
  factory UnicodeHighlightOptions.fromOptionValue(
    Object? value, {
    String? languageId,
  }) {
    final Map<String, Object?> config = <String, Object?>{
      if (value is Map)
        for (final MapEntry<Object?, Object?> entry in value.entries)
          if (entry.key is String) entry.key! as String: entry.value,
    };
    return UnicodeHighlightOptions.fromConfig(
      unicodeHighlightConfigForLanguage(config, languageId: languageId),
    );
  }

  /// Upstream `editor.unicodeHighlight.nonBasicASCII` default.
  final UnicodeHighlightToggle nonBasicASCII;

  /// Upstream `editor.unicodeHighlight.invisibleCharacters` default: `true`.
  final bool invisibleCharacters;

  /// Upstream `editor.unicodeHighlight.ambiguousCharacters` default: `true`.
  final bool ambiguousCharacters;

  /// Upstream `editor.unicodeHighlight.includeComments` default:
  /// `inUntrustedWorkspace`.
  final UnicodeHighlightToggle includeComments;

  /// Upstream `editor.unicodeHighlight.includeStrings` default: `true`.
  final UnicodeHighlightToggle includeStrings;

  /// Characters (as strings; only the first code point is significant, like
  /// upstream `Object.keys(...).map(c => c.codePointAt(0))`) exempt from
  /// highlighting.
  final Set<String> allowedCharacters;

  /// Locale names; `_os` / `_vscode` are placeholders for the OS and VS Code
  /// locale, resolved by [resolve].
  final Set<String> allowedLocales;

  /// Dart extension (not an upstream option): severity attached to highlights.
  final UnicodeHighlightSeverity severity;

  /// Resolves placeholders and the trust-dependent toggles, mirroring
  /// upstream `resolveOptions` + `highlightOptions` construction in
  /// `contrib/unicodeHighlighter/browser/unicodeHighlighter.ts`.
  ///
  /// [workspaceTrusted] defaults to `true` (a trusted standalone workspace);
  /// [osLocale] / [vscodeLocale] stand in for
  /// `Intl.NumberFormat().resolvedOptions().locale` / `platform.language`.
  /// When a `_os` / `_vscode` placeholder has no injected value it is dropped
  /// (upstream substitutes the real locale; an unresolved placeholder is
  /// ignored by `AmbiguousCharacters` anyway).
  ///
  /// With the default options, resolution yields:
  /// * trusted: `nonBasicASCII=false`, `invisibleCharacters=true`,
  ///   `ambiguousCharacters=true`, `includeComments=false`,
  ///   `includeStrings=true`;
  /// * untrusted: `nonBasicASCII=true`, `includeComments=true`,
  ///   `includeStrings=true` (the other two are unchanged).
  ResolvedUnicodeHighlightOptions resolve({
    bool workspaceTrusted = true,
    String? osLocale,
    String? vscodeLocale,
  }) {
    final List<String> resolvedLocales = <String>[];
    for (final String locale in allowedLocales) {
      if (locale == '_os') {
        if (osLocale != null && osLocale.isNotEmpty) {
          resolvedLocales.add(osLocale);
        }
      } else if (locale == '_vscode') {
        if (vscodeLocale != null && vscodeLocale.isNotEmpty) {
          resolvedLocales.add(vscodeLocale);
        }
      } else if (locale.isNotEmpty) {
        resolvedLocales.add(locale);
      }
    }

    final Set<int> resolvedCodePoints = <int>{};
    for (final String character in allowedCharacters) {
      if (character.isEmpty) continue;
      resolvedCodePoints.add(character.runes.first);
    }

    return ResolvedUnicodeHighlightOptions(
      nonBasicASCII: nonBasicASCII.resolve(workspaceTrusted: workspaceTrusted),
      invisibleCharacters: invisibleCharacters,
      ambiguousCharacters: ambiguousCharacters,
      includeComments: includeComments.resolve(
        workspaceTrusted: workspaceTrusted,
      ),
      includeStrings: includeStrings.resolve(
        workspaceTrusted: workspaceTrusted,
      ),
      allowedCodePoints: Set<int>.unmodifiable(resolvedCodePoints),
      allowedLocales: List<String>.unmodifiable(resolvedLocales),
      severity: severity,
    );
  }

  static UnicodeHighlightToggle _toggleFromConfig(
    Object? value,
    UnicodeHighlightToggle fallback,
  ) {
    if (value is bool) {
      return value
          ? UnicodeHighlightToggle.enabled
          : UnicodeHighlightToggle.disabled;
    }
    if (value == 'inUntrustedWorkspace') {
      return UnicodeHighlightToggle.inUntrustedWorkspace;
    }
    return fallback;
  }

  static bool _boolFromConfig(Object? value, bool fallback) =>
      value is bool ? value : fallback;

  static Set<String> _keysFromConfig(Object? value) {
    if (value is Map) {
      return Set<String>.unmodifiable(<String>[
        for (final MapEntry<Object?, Object?> entry in value.entries)
          if (entry.key is String &&
              entry.value is bool &&
              (entry.value as bool))
            entry.key! as String,
      ]);
    }
    return const <String>{};
  }

  static UnicodeHighlightSeverity _severityFromConfig(
    Object? value,
    UnicodeHighlightSeverity fallback,
  ) {
    if (value is String) {
      for (final UnicodeHighlightSeverity severity
          in UnicodeHighlightSeverity.values) {
        if (severity.name == value) return severity;
      }
    }
    return fallback;
  }
}

/// Resolved options passed to the pure computation; 1:1 with upstream
/// `UnicodeHighlighterOptions` plus the resolved severity and an [isEnabled]
/// helper mirroring the `every(option => option === false)` guard in
/// `UnicodeHighlighter._updateHighlighter`.
class ResolvedUnicodeHighlightOptions {
  const ResolvedUnicodeHighlightOptions({
    required this.nonBasicASCII,
    required this.invisibleCharacters,
    required this.ambiguousCharacters,
    required this.includeComments,
    required this.includeStrings,
    this.allowedCodePoints = const <int>{},
    this.allowedLocales = const <String>[],
    this.severity = UnicodeHighlightSeverity.warning,
  });

  final bool nonBasicASCII;
  final bool invisibleCharacters;
  final bool ambiguousCharacters;
  final bool includeComments;
  final bool includeStrings;
  final Set<int> allowedCodePoints;
  final List<String> allowedLocales;
  final UnicodeHighlightSeverity severity;

  /// Upstream skips the computation entirely when non-basic ASCII, ambiguous
  /// and invisible highlighting are all off (`includeComments`/`includeStrings`
  /// do not count).
  bool get isEnabled =>
      nonBasicASCII || ambiguousCharacters || invisibleCharacters;

  bool get isDisabled => !isEnabled;

  /// Returns a copy with the resolved (already trusted/locale-resolved)
  /// fields patched by [overrides].
  ///
  /// Keys are the `editor.unicodeHighlight.*` names from
  /// [MonacoUnicodeHighlightConfigKeys] (`nonBasicASCII`,
  /// `ambiguousCharacters`, `invisibleCharacters`, `includeComments`,
  /// `includeStrings`, `allowedCharacters`, `allowedLocales`); unknown keys are
  /// ignored.  The port uses this to layer the user-level values written by
  /// `editor.action.unicodeHighlight.*` on top of a resolved option set
  /// without re-resolving trust/locale placeholders (upstream reads the merged
  /// configuration instead; see the widget's unicode command handlers).
  ResolvedUnicodeHighlightOptions applyOverrides(
    Map<String, Object?> overrides,
  ) {
    if (overrides.isEmpty) return this;
    bool toggle(String key, bool current) {
      final Object? value = overrides[key];
      if (value is bool) return value;
      return current;
    }

    // Upstream `validateBooleanMap` (`editorOptions.ts:4579-4589`): only
    // boolean `true` values survive into the effective configuration map.
    Set<String> stringKeys(String key, Set<String> current) {
      final Object? value = overrides[key];
      if (value is Map) {
        return Set<String>.unmodifiable(<String>[
          for (final MapEntry<Object?, Object?> entry in value.entries)
            if (entry.key is String &&
                entry.value is bool &&
                (entry.value as bool))
              entry.key! as String,
        ]);
      }
      return current;
    }

    List<String> localeList(String key, List<String> current) {
      final Object? value = overrides[key];
      if (value is Map) {
        return List<String>.unmodifiable(<String>[
          for (final MapEntry<Object?, Object?> entry in value.entries)
            if (entry.key is String &&
                entry.value is bool &&
                (entry.value as bool))
              entry.key! as String,
        ]);
      }
      if (value is Iterable) {
        return List<String>.unmodifiable(value.whereType<String>());
      }
      return current;
    }

    return ResolvedUnicodeHighlightOptions(
      nonBasicASCII: toggle('nonBasicASCII', nonBasicASCII),
      invisibleCharacters: toggle('invisibleCharacters', invisibleCharacters),
      ambiguousCharacters: toggle('ambiguousCharacters', ambiguousCharacters),
      includeComments: toggle('includeComments', includeComments),
      includeStrings: toggle('includeStrings', includeStrings),
      allowedCodePoints: overrides.containsKey('allowedCharacters')
          ? stringKeys('allowedCharacters', const <String>{})
                .map((String character) =>
                    character.isEmpty ? -1 : character.runes.first)
                .where((int codePoint) => codePoint >= 0)
                .toSet()
          : allowedCodePoints,
      allowedLocales: overrides.containsKey('allowedLocales')
          ? localeList('allowedLocales', allowedLocales)
          : allowedLocales,
      severity: severity,
    );
  }
}

/// Upstream `UnicodeHighlighterReasonKind`.
enum UnicodeHighlightReasonKind { ambiguous, invisible, nonBasicAscii }

/// Upstream `UnicodeHighlighterReason` discriminated union.
sealed class UnicodeHighlightReason {
  const UnicodeHighlightReason();

  UnicodeHighlightReasonKind get kind;
}

/// Upstream `{ kind: Ambiguous, confusableWith, notAmbiguousInLocales }`.
final class UnicodeAmbiguousReason extends UnicodeHighlightReason {
  const UnicodeAmbiguousReason({
    required this.confusableWith,
    required this.notAmbiguousInLocales,
  });

  /// The basic ASCII character this code point is easily confused with.
  final String confusableWith;

  /// Locales that, when added to the allowed locales, would make the character
  /// unambiguous (upstream hover offers "Allow ... in language" for each).
  final List<String> notAmbiguousInLocales;

  @override
  UnicodeHighlightReasonKind get kind => UnicodeHighlightReasonKind.ambiguous;

  @override
  String toString() =>
      'UnicodeAmbiguousReason(confusableWith: $confusableWith, '
      'notAmbiguousInLocales: $notAmbiguousInLocales)';
}

/// Upstream `{ kind: Invisible }`.
final class UnicodeInvisibleReason extends UnicodeHighlightReason {
  const UnicodeInvisibleReason();

  @override
  UnicodeHighlightReasonKind get kind => UnicodeHighlightReasonKind.invisible;

  @override
  String toString() => 'UnicodeInvisibleReason()';
}

/// Upstream `{ kind: NonBasicAscii }`.
final class UnicodeNonBasicAsciiReason extends UnicodeHighlightReason {
  const UnicodeNonBasicAsciiReason();

  @override
  UnicodeHighlightReasonKind get kind =>
      UnicodeHighlightReasonKind.nonBasicAscii;

  @override
  String toString() => 'UnicodeNonBasicAsciiReason()';
}

/// One highlighted character.  Upstream's worker only reports `Range`s and the
/// decoration layer recomputes the reason from the character; this model keeps
/// the reason, character and flags together so a UI can decorate and render
/// hover information without re-running the classifier.
class UnicodeHighlight {
  const UnicodeHighlight({
    required this.range,
    required this.character,
    required this.codePoint,
    required this.reason,
    required this.severity,
    required this.inComment,
    required this.inString,
    required this.startOffset,
    required this.endOffset,
  });

  /// 1-based line / UTF-16 column range, end-exclusive (Monaco `Range`).
  final Range range;

  /// The highlighted source text: one Unicode code point (two UTF-16 code
  /// units for astral characters, matching the range width).
  final String character;

  /// Unicode scalar value of [character].
  final int codePoint;

  /// Why the character was highlighted.
  final UnicodeHighlightReason reason;

  /// Severity assigned from the options (defaults to warning).
  final UnicodeHighlightSeverity severity;

  /// Whether the range lies in a comment token (from the token context
  /// provider; false when no provider was supplied).
  final bool inComment;

  /// Whether the range lies in a string token.
  final bool inString;

  /// 0-based UTF-16 offset of the first code unit, inclusive.
  final int startOffset;

  /// 0-based UTF-16 offset one past the last code unit, exclusive.
  final int endOffset;

  /// Width in UTF-16 code units (1 for BMP, 2 for astral code points).
  int get length => endOffset - startOffset;

  @override
  String toString() =>
      'UnicodeHighlight(U+${codePoint.toRadixString(16).toUpperCase().padLeft(4, '0')} '
      '${reason.kind.name} @ $range'
      '${inComment ? ' comment' : ''}${inString ? ' string' : ''})';
}

/// Result of one scan; 1:1 with upstream `IUnicodeHighlightsResult`, plus the
/// richer [highlights] view and comment/string annotations.
class UnicodeHighlightsResult {
  const UnicodeHighlightsResult({
    required this.highlights,
    required this.ambiguousCharacterCount,
    required this.invisibleCharacterCount,
    required this.nonBasicAsciiCharacterCount,
    required this.hasMore,
  });

  /// Empty result (feature disabled, empty document or no anomalies).
  static const UnicodeHighlightsResult empty = UnicodeHighlightsResult(
    highlights: <UnicodeHighlight>[],
    ambiguousCharacterCount: 0,
    invisibleCharacterCount: 0,
    nonBasicAsciiCharacterCount: 0,
    hasMore: false,
  );

  /// Reported highlights.  Ranges suppressed by `includeComments` /
  /// `includeStrings` are omitted here; the counters below still include them
  /// (upstream computes counts before the decoration layer hides them).
  final List<UnicodeHighlight> highlights;

  /// Upstream `ambiguousCharacterCount`: every detected ambiguous character,
  /// including those omitted from [highlights] by comment/string filtering.
  final int ambiguousCharacterCount;

  /// Upstream `invisibleCharacterCount`.
  final int invisibleCharacterCount;

  /// Upstream `nonBasicAsciiCharacterCount`.
  final int nonBasicAsciiCharacterCount;

  /// Upstream `hasMore`: a 1001st highlight was detected; callers show the
  /// "many characters" banner instead of decorations.  The [highlights] list
  /// holds at most [unicodeHighlightMaxResultLength] entries.
  final bool hasMore;

  /// Upstream `IUnicodeHighlightsResult.ranges` compatibility view.
  List<Range> get ranges => List<Range>.unmodifiable(
    highlights.map((UnicodeHighlight highlight) => highlight.range),
  );

  /// Total detected highlights across all reasons (includes suppressed ones).
  int get totalCharacterCount =>
      ambiguousCharacterCount +
      invisibleCharacterCount +
      nonBasicAsciiCharacterCount;

  bool get isEmpty => highlights.isEmpty;
  bool get hasHighlights => highlights.isNotEmpty;
}

/// Comment/string classification for one candidate range.
///
/// Mirrors upstream `UnicodeHighlighterDecorationInfo` (`inComment`,
/// `inString`) as returned by `DocumentUnicodeHighlighter.getDecorationInfo`.
class UnicodeHighlightContext {
  const UnicodeHighlightContext({
    this.inComment = false,
    this.inString = false,
  });

  /// No comment/string context (plain code).
  static const UnicodeHighlightContext none = UnicodeHighlightContext();

  final bool inComment;
  final bool inString;

  bool get isCode => !inComment && !inString;

  @override
  bool operator ==(Object other) =>
      other is UnicodeHighlightContext &&
      other.inComment == inComment &&
      other.inString == inString;

  @override
  int get hashCode => Object.hash(inComment, inString);

  @override
  String toString() =>
      'UnicodeHighlightContext(inComment: $inComment, inString: $inString)';
}

/// Callback classifying a candidate range (1-based columns, end-exclusive)
/// into comment/string context.  Called only for characters that would be
/// highlighted; returning [UnicodeHighlightContext.none] means "plain code".
///
/// A language service / tokenizer adapter should be supplied by the caller;
/// [TokenizedUnicodeHighlightContext.contextAt] is the ready-made adapter for
/// [TokenizedLine] streams.
typedef UnicodeHighlightContextProvider = UnicodeHighlightContext Function(
  int lineNumber,
  int startColumn,
  int endColumn,
);

/// Upstream `StandardTokenType` subset relevant to unicode highlighting.
enum UnicodeHighlightTokenType { other, comment, string, regex }

final RegExp _standardTokenTypePattern = RegExp(
  r'\b(comment|string|regex|regexp)\b',
);

/// 1:1: `toStandardTokenType(tokenType)` in
/// `src/vs/editor/common/languages/supports/tokenization.ts`.
///
/// The token type/scope is matched for the words `comment`, `string`, `regex`
/// or `regexp`; anything else is [UnicodeHighlightTokenType.other].  This is
/// how upstream derives `StandardTokenType` for Monarch tokens, which is what
/// `isModelDecorationInComment` / `isModelDecorationInString` inspect.
UnicodeHighlightTokenType toStandardTokenType(String tokenType) {
  final RegExpMatch? match = _standardTokenTypePattern.firstMatch(tokenType);
  if (match == null) return UnicodeHighlightTokenType.other;
  switch (match.group(1)) {
    case 'comment':
      return UnicodeHighlightTokenType.comment;
    case 'string':
      return UnicodeHighlightTokenType.string;
    case 'regex':
    case 'regexp':
      return UnicodeHighlightTokenType.regex;
    default:
      return UnicodeHighlightTokenType.other;
  }
}

/// Adapts tokenized lines to [UnicodeHighlightContext] using the same rule as
/// upstream `isModelDecorationInComment` / `isModelDecorationInString`.
///
/// Upstream walks the tokens covering a range and reports "in comment" only
/// when **every** token touched by the range is a comment (and analogously for
/// strings).  A single-character highlight normally touches one token, so this
/// is equivalent to looking up the token at the character.  The adapter keeps
/// upstream's boundary condition (`token.startOffset > endColumn - 1` stops the
/// scan) for exactness.  A range that touches no token is treated as code.
class TokenizedUnicodeHighlightContext {
  TokenizedUnicodeHighlightContext(Iterable<TokenizedLine> lines)
    : _tokensByLine = <int, List<TokenizedToken>>{
        for (final TokenizedLine line in lines) line.lineNumber: line.tokens,
      };

  /// Builds the adapter from a [TokenizedDocument] (for example the result of
  /// `LanguageTokenizationRegistry.tokenize`).
  factory TokenizedUnicodeHighlightContext.fromDocument(
    TokenizedDocument document,
  ) => TokenizedUnicodeHighlightContext(document.lines);

  final Map<int, List<TokenizedToken>> _tokensByLine;

  /// Classifies the 1-based, end-exclusive range `[startColumn, endColumn)` on
  /// [lineNumber].  Pass as `contextProvider` (tear-off `contextAt`).
  UnicodeHighlightContext contextAt(
    int lineNumber,
    int startColumn,
    int endColumn,
  ) {
    final List<TokenizedToken>? tokens = _tokensByLine[lineNumber];
    if (tokens == null || tokens.isEmpty) return UnicodeHighlightContext.none;

    final int startOffset = startColumn - 1;
    final int endOffset = endColumn - 1;

    int tokenIndex = -1;
    for (int i = 0; i < tokens.length; i++) {
      final TokenizedToken token = tokens[i];
      if (token.startIndex <= startOffset && startOffset < token.endIndex) {
        tokenIndex = i;
        break;
      }
      if (token.startIndex > startOffset) break;
    }
    if (tokenIndex < 0) return UnicodeHighlightContext.none;

    bool sawToken = false;
    bool allComment = true;
    bool allString = true;
    for (int i = tokenIndex; i < tokens.length; i++) {
      final TokenizedToken token = tokens[i];
      // Upstream `testTokensInRange`: stop when token start > range.endColumn - 1.
      if (token.startIndex > endOffset) break;
      sawToken = true;
      final UnicodeHighlightTokenType type = toStandardTokenType(
        token.type.isNotEmpty ? token.type : token.scope,
      );
      if (type != UnicodeHighlightTokenType.comment) allComment = false;
      if (type != UnicodeHighlightTokenType.string) allString = false;
      // Once both flags are false no later token can restore them.
      if (!allComment && !allString) break;
    }
    if (!sawToken) return UnicodeHighlightContext.none;
    return UnicodeHighlightContext(inComment: allComment, inString: allString);
  }
}

/// 1:1: upstream `IUnicodeCharacterSearcherTarget`.
///
/// Implement this for a minimal text source, or wrap a [Document] with
/// [DocumentUnicodeCharacterSearcherTarget].  ([Document] predates this
/// interface and cannot be edited from this module; the wrapper keeps the
/// computation free of model dependencies.)
abstract interface class UnicodeCharacterSearcherTarget {
  int getLineCount();
  String getLineContent(int lineNumber);
}

/// Adapts a textbuffer [Document] to [UnicodeCharacterSearcherTarget].
class DocumentUnicodeCharacterSearcherTarget
    implements UnicodeCharacterSearcherTarget {
  const DocumentUnicodeCharacterSearcherTarget(this.document);

  final Document document;

  @override
  int getLineCount() => document.getLineCount();

  @override
  String getLineContent(int lineNumber) => document.getLineContent(lineNumber);
}

enum _SimpleHighlightReason { none, nonBasicASCII, invisible, ambiguous }

/// 1:1: upstream `CodePointHighlighter` (private class in
/// `unicodeTextModelHighlighter.ts`).
class _CodePointHighlighter {
  _CodePointHighlighter(this.options)
    : allowedCodePoints = options.allowedCodePoints,
      ambiguousCharacters = UnicodeAmbiguousCharacters.getInstance(
        options.allowedLocales,
      );

  final ResolvedUnicodeHighlightOptions options;
  final Set<int> allowedCodePoints;
  final UnicodeAmbiguousCharacters ambiguousCharacters;

  /// 1:1: `getCandidateCodePoints()`.  `null` stands for upstream's
  /// `'allNonBasicAscii'` sentinel: with `nonBasicASCII` every non-basic ASCII
  /// code point is a candidate.
  Set<int>? getCandidateCodePoints() {
    if (options.nonBasicASCII) return null;

    final Set<int> set = <int>{};
    if (options.invisibleCharacters) {
      for (final int codePoint in UnicodeInvisibleCharacters.codePoints) {
        if (!_isAllowedInvisibleCodePoint(codePoint)) set.add(codePoint);
      }
    }
    if (options.ambiguousCharacters) {
      set.addAll(ambiguousCharacters.getConfusableCodePoints());
    }
    set.removeAll(allowedCodePoints);
    return set;
  }

  /// 1:1: `shouldHighlightNonBasicASCII(character, wordContext)`.
  ///
  /// [character] is the source text of one code point; [wordContext] is the
  /// default-regexp word containing it, or null when there is none (or the
  /// word ends at the candidate, like upstream's `word.endColumn <= startIndex
  /// + 1` guard).
  _SimpleHighlightReason shouldHighlightNonBasicAscii(
    String character,
    String? wordContext,
  ) {
    final int codePoint = character.runes.first;

    if (allowedCodePoints.contains(codePoint)) {
      return _SimpleHighlightReason.none;
    }

    if (options.nonBasicASCII) {
      return _SimpleHighlightReason.nonBasicASCII;
    }

    bool hasBasicAsciiCharacters = false;
    bool hasNonConfusableNonBasicAsciiCharacter = false;
    if (wordContext != null) {
      for (final int wordCodePoint in wordContext.runes) {
        final bool basicAscii = isBasicAsciiCodePoint(wordCodePoint);
        if (basicAscii) hasBasicAsciiCharacters = true;
        if (!basicAscii &&
            !ambiguousCharacters.isAmbiguous(wordCodePoint) &&
            !UnicodeInvisibleCharacters.isInvisibleCharacter(wordCodePoint)) {
          hasNonConfusableNonBasicAsciiCharacter = true;
        }
      }
    }

    // "Don't allow mixing weird looking characters with ASCII": a word with no
    // basic ASCII but at least one obviously weird (non-confusable,
    // non-invisible) non-basic ASCII character is treated as native text.
    if (!hasBasicAsciiCharacters && hasNonConfusableNonBasicAsciiCharacter) {
      return _SimpleHighlightReason.none;
    }

    if (options.invisibleCharacters) {
      // Upstream TODO: emojis are not special-cased here; a ZWJ inside an
      // emoji sequence falls under the native-word rule above.
      if (!_isAllowedInvisibleCharacter(character) &&
          UnicodeInvisibleCharacters.isInvisibleCharacter(codePoint)) {
        return _SimpleHighlightReason.invisible;
      }
    }

    if (options.ambiguousCharacters) {
      if (ambiguousCharacters.isAmbiguous(codePoint)) {
        return _SimpleHighlightReason.ambiguous;
      }
    }

    return _SimpleHighlightReason.none;
  }
}

bool _isAllowedInvisibleCodePoint(int codePoint) =>
    _allowedInvisibleCodePoints.contains(codePoint);

/// Upstream `isAllowedInvisibleCharacter`: `' '`, `'\n'`, `'\t'`.
bool _isAllowedInvisibleCharacter(String character) =>
    character == ' ' || character == '\n' || character == '\t';

/// Default word definition, `DEFAULT_WORD_REGEXP` from
/// `src/vs/editor/common/core/wordHelper.ts` (same pattern as
/// `defaultWordPattern` in `document_highlight.dart`).
const String _defaultWordPattern =
    r'''(-?\d*\.\d\w*)|([^`~!@#$%^&*()\-=+\[\]\\|;:'",.<>/?\s]+)''';

final RegExp _wordRegexp = RegExp(_defaultWordPattern);

/// Lazily walks the default-regexp word matches of one line so candidates
/// (scanned left to right) get their enclosing word in amortised O(1).
///
/// Upstream calls `getWordAtText(startIndex + 1, DEFAULT_WORD_REGEXP, line, 0)`
/// and then discards the word when `word.endColumn <= startIndex + 1`; that
/// guard means a word ending exactly at the candidate's position does not
/// count (so a separator candidate following a word sees no word context).
/// The default regexp's matches cover every run of non-separator,
/// non-whitespace characters, so the first match whose half-open range
/// contains the candidate is the enclosing word.  (Upstream's sliding-window
/// search exists only to bound long-line regex cost; this port is deterministic
/// and time-budget free, and produces the same word.)
class _LineWordMatcher {
  _LineWordMatcher(String line)
    : _iterator = _wordRegexp.allMatches(line).iterator {
    _advance();
  }

  final Iterator<RegExpMatch> _iterator;
  RegExpMatch? _current;
  bool _hasCurrent = false;

  void _advance() {
    _hasCurrent = _iterator.moveNext();
    if (_hasCurrent) _current = _iterator.current;
  }

  /// Returns the word enclosing the 0-based UTF-16 [position], or null when
  /// the position is not inside a word or the word ends at the position.
  String? wordAt(int position) {
    while (_hasCurrent && _current!.end < position) {
      _advance();
    }
    if (!_hasCurrent) return null;
    final RegExpMatch match = _current!;
    if (match.start > position) return null;
    if (match.end == position) return null;
    return match.group(0);
  }
}

/// Cancellation token for a [UnicodeHighlightScanner] run.
///
/// Upstream never cancels a unicode scan (the worker computes one request at
/// a time); the port scans on the UI isolate, so a chunked scan must be able
/// to stop when a newer model version supersedes it.  Call [cancel] from any
/// isolate (the flag is synchronous and monotonic).
class UnicodeHighlightCancellationToken {
  bool _cancelled = false;

  /// Whether [cancel] was called.
  bool get isCancelled => _cancelled;

  /// Requests cancellation of every scan sharing this token.
  void cancel() => _cancelled = true;
}

/// Lines scanned per chunk when no explicit [UnicodeHighlightScanner.
/// maxLinesPerChunk] is given.
///
/// Upstream splits the cost differently: it scans a whole visible range in
/// one synchronous call (with its own 250 ms debounce). Scans that cover the
/// whole document are our equivalent of that cost, so they are split into
/// chunks of this size and a microtask is yielded between chunks; the
/// observable result is identical (the same rules are applied per line in the
/// same order), only the blocking unit shrinks.
const int unicodeHighlightDefaultChunkLineCount = 250;

/// Chunked, cancellable port of `UnicodeTextModelHighlighter.computeUnicodeHighlights`.
///
/// Same per-line rules and counters as upstream.  The scanner exists so the
/// caller can bound the blocking unit ([run] with [run]'s `maxLinesPerChunk`)
/// and abort mid-scan ([run]'s `cancel`), which the single-shot upstream worker
/// API cannot express but a UI-isolate port needs.  Line-based chunking is
/// exact: every rule (word context, counts, the 1000-result cap) is per line
/// and the line order is preserved, so chunk boundaries are invisible in the
/// result.
class UnicodeHighlightScanner {
  UnicodeHighlightScanner(
    this.model,
    this.options, {
    this.contextProvider,
    this.offsetAt,
    this.maxLinesPerChunk = unicodeHighlightDefaultChunkLineCount,
  }) : assert(maxLinesPerChunk >= 1);

  final UnicodeCharacterSearcherTarget model;
  final ResolvedUnicodeHighlightOptions options;
  final UnicodeHighlightContextProvider? contextProvider;
  final int Function(int lineNumber, int column)? offsetAt;

  /// Lines scanned per synchronous chunk (at least 1).
  final int maxLinesPerChunk;

  List<UnicodeHighlight> _highlights = <UnicodeHighlight>[];
  int _ambiguousCharacterCount = 0;
  int _invisibleCharacterCount = 0;
  int _nonBasicAsciiCharacterCount = 0;
  bool _hasMore = false;
  int _detectedCount = 0;

  /// Resolves the 1-based [range] clamp exactly like upstream (or the whole
  /// document when null).  Returns null when the range covers no line.
  ({int startLine, int endLine})? _clampRange(IRange? range, int lineCount) {
    if (lineCount <= 0) return null;
    int startLine = range?.startLineNumber ?? 1;
    int endLine = range?.endLineNumber ?? lineCount;
    if (startLine < 1) startLine = 1;
    if (endLine > lineCount) endLine = lineCount;
    if (startLine > endLine) return null;
    return (startLine: startLine, endLine: endLine);
  }

  /// Runs the scan synchronously, in chunks of [maxLinesPerChunk] lines.
  ///
  /// This is the exact equivalent of upstream's per-range worker call; it
  /// yields nothing between chunks.  Use [runAsync] to let the event loop
  /// breathe between chunks.
  UnicodeHighlightsResult run({
    IRange? range,
    UnicodeHighlightCancellationToken? cancel,
    int? maxLinesPerChunk,
  }) {
    final int chunk = maxLinesPerChunk ?? this.maxLinesPerChunk;
    final ({int startLine, int endLine})? bounds = _clampRange(
      range,
      model.getLineCount(),
    );
    if (bounds == null || !options.isEnabled) {
      return UnicodeHighlightsResult.empty;
    }
    if (cancel != null && cancel.isCancelled) {
      return UnicodeHighlightsResult.empty;
    }
    _reset();
    final _CodePointHighlighter codePointHighlighter = _CodePointHighlighter(
      options,
    );
    int lineStartOffset = _lineStartOffsetFor(bounds.startLine);
    for (
      int chunkStart = bounds.startLine;
      chunkStart <= bounds.endLine;
      chunkStart += chunk
    ) {
      if (cancel != null && cancel.isCancelled) {
        return UnicodeHighlightsResult.empty;
      }
      final int chunkEnd = math.min(chunkStart + chunk - 1, bounds.endLine);
      final int? nextOffset = _scanChunk(
        codePointHighlighter,
        chunkStart,
        chunkEnd,
        lineStartOffset,
      );
      if (nextOffset == null) break; // `hasMore`: upstream stops the loop.
      lineStartOffset = nextOffset;
    }
    return _result();
  }

  /// Runs the scan yielding to the event loop between chunks.
  ///
  /// Identical result to [run]; each chunk is one blocking unit of at most
  /// [maxLinesPerChunk] lines and the scan stops early when [cancel] fires.
  /// A cancelled scan returns [UnicodeHighlightsResult.empty].
  Future<UnicodeHighlightsResult> runAsync({
    IRange? range,
    UnicodeHighlightCancellationToken? cancel,
    int? maxLinesPerChunk,
  }) async {
    final int chunk = maxLinesPerChunk ?? this.maxLinesPerChunk;
    final ({int startLine, int endLine})? bounds = _clampRange(
      range,
      model.getLineCount(),
    );
    if (bounds == null || !options.isEnabled) {
      return UnicodeHighlightsResult.empty;
    }
    if (cancel != null && cancel.isCancelled) {
      return UnicodeHighlightsResult.empty;
    }
    _reset();
    final _CodePointHighlighter codePointHighlighter = _CodePointHighlighter(
      options,
    );
    int lineStartOffset = _lineStartOffsetFor(bounds.startLine);
    for (
      int chunkStart = bounds.startLine;
      chunkStart <= bounds.endLine;
      chunkStart += chunk
    ) {
      if (cancel != null && cancel.isCancelled) {
        return UnicodeHighlightsResult.empty;
      }
      final int chunkEnd = math.min(chunkStart + chunk - 1, bounds.endLine);
      final int? nextOffset = _scanChunk(
        codePointHighlighter,
        chunkStart,
        chunkEnd,
        lineStartOffset,
      );
      if (nextOffset == null) break;
      lineStartOffset = nextOffset;
      // Let the event loop run one microtask turn between chunks.
      await Future<void>.value();
    }
    return _result();
  }

  void _reset() {
    _highlights = <UnicodeHighlight>[];
    _ambiguousCharacterCount = 0;
    _invisibleCharacterCount = 0;
    _nonBasicAsciiCharacterCount = 0;
    _hasMore = false;
    _detectedCount = 0;
  }

  /// Document offset of the first character of [startLine] when [offsetAt] is
  /// not supplied (`\n` separators assumed, like the rest of this file).
  int _lineStartOffsetFor(int startLine) {
    if (offsetAt != null || startLine <= 1) return 0;
    int offset = 0;
    for (int lineNumber = 1; lineNumber < startLine; lineNumber++) {
      offset += model.getLineContent(lineNumber).length + 1;
    }
    return offset;
  }

  /// Scans lines [startLine]..[endLine]; returns the line-start offset after
  /// the last scanned line, or null when the 1000-result cap stopped the scan.
  int? _scanChunk(
    _CodePointHighlighter codePointHighlighter,
    int startLine,
    int endLine,
    int lineStartOffset,
  ) {
    final Set<int>? candidateCodePoints = codePointHighlighter
        .getCandidateCodePoints();
    for (int lineNumber = startLine; lineNumber <= endLine; lineNumber++) {
      final String lineContent = model.getLineContent(lineNumber);
      final int lineLength = lineContent.length;
      final _LineWordMatcher? wordMatcher = options.nonBasicASCII
          ? null
          : _LineWordMatcher(lineContent);

      int index = 0;
      while (index < lineLength) {
        final int codeUnit = lineContent.codeUnitAt(index);
        int codePoint;
        int width;
        if (codeUnit >= 0xD800 &&
            codeUnit <= 0xDBFF &&
            index + 1 < lineLength) {
          final int nextUnit = lineContent.codeUnitAt(index + 1);
          if (nextUnit >= 0xDC00 && nextUnit <= 0xDFFF) {
            codePoint =
                0x10000 + ((codeUnit - 0xD800) << 10) + (nextUnit - 0xDC00);
            width = 2;
          } else {
            codePoint = codeUnit;
            width = 1;
          }
        } else {
          codePoint = codeUnit;
          width = 1;
        }

        final bool isCandidate = candidateCodePoints == null
            ? !isBasicAsciiCodePoint(codePoint)
            : candidateCodePoints.contains(codePoint);
        if (!isCandidate) {
          index += width;
          continue;
        }

        final String character = lineContent.substring(index, index + width);
        // Upstream computes the word for every regex match, but
        // `shouldHighlightNonBasicASCII` returns before using it when
        // `nonBasicASCII` is on, so skipping it there is equivalent.
        final String? wordContext = options.nonBasicASCII
            ? null
            : wordMatcher!.wordAt(index);
        final _SimpleHighlightReason reason = codePointHighlighter
            .shouldHighlightNonBasicAscii(character, wordContext);

        if (reason == _SimpleHighlightReason.none) {
          index += width;
          continue;
        }

        switch (reason) {
          case _SimpleHighlightReason.ambiguous:
            _ambiguousCharacterCount++;
          case _SimpleHighlightReason.invisible:
            _invisibleCharacterCount++;
          case _SimpleHighlightReason.nonBasicASCII:
            _nonBasicAsciiCharacterCount++;
          case _SimpleHighlightReason.none:
            break;
        }

        // Upstream increments the reason counter first and only then checks
        // `ranges.length >= MAX_RESULT_LENGTH`: the 1001st match bumps the
        // counter and sets hasMore but is not reported.
        if (_detectedCount >= unicodeHighlightMaxResultLength) {
          _hasMore = true;
          return null;
        }
        _detectedCount++;

        final int startIndex = index;
        final int endIndex = index + width;
        final int startColumn = startIndex + 1;
        final int endColumn = endIndex + 1;

        final UnicodeHighlightContext context =
            contextProvider?.call(lineNumber, startColumn, endColumn) ??
            UnicodeHighlightContext.none;
        final bool suppressed =
            (context.inComment && !options.includeComments) ||
            (context.inString && !options.includeStrings);

        if (!suppressed) {
          final int Function(int lineNumber, int column)? mapper = offsetAt;
          final int startOffset = mapper != null
              ? mapper(lineNumber, startColumn)
              : lineStartOffset + startIndex;
          final int endOffset = mapper != null
              ? mapper(lineNumber, endColumn)
              : lineStartOffset + endIndex;
          _highlights.add(
            UnicodeHighlight(
              range: Range(lineNumber, startColumn, lineNumber, endColumn),
              character: character,
              codePoint: codePoint,
              reason: _reasonFromSimple(
                reason,
                codePoint,
                codePointHighlighter,
              ),
              severity: options.severity,
              inComment: context.inComment,
              inString: context.inString,
              startOffset: startOffset,
              endOffset: endOffset,
            ),
          );
        }

        index += width;
      }

      lineStartOffset += lineLength + 1;
    }
    return lineStartOffset;
  }

  UnicodeHighlightsResult _result() {
    if (_highlights.isEmpty &&
        _ambiguousCharacterCount == 0 &&
        _invisibleCharacterCount == 0 &&
        _nonBasicAsciiCharacterCount == 0 &&
        !_hasMore) {
      return UnicodeHighlightsResult.empty;
    }
    return UnicodeHighlightsResult(
      highlights: List<UnicodeHighlight>.unmodifiable(_highlights),
      ambiguousCharacterCount: _ambiguousCharacterCount,
      invisibleCharacterCount: _invisibleCharacterCount,
      nonBasicAsciiCharacterCount: _nonBasicAsciiCharacterCount,
      hasMore: _hasMore,
    );
  }
}

/// Pure computation ported 1:1 from `UnicodeTextModelHighlighter`
/// (`src/vs/editor/common/services/unicodeTextModelHighlighter.ts`).
class UnicodeTextModelHighlighter {
  UnicodeTextModelHighlighter._();

  /// 1:1: `computeUnicodeHighlights(model, options, range?)`.
  ///
  /// Scans the full lines covered by [range] (or the whole model).  The
  /// `includeComments` / `includeStrings` options are applied using
  /// [contextProvider]; ranges without context are treated as code.  [offsetAt]
  /// maps a 1-based position to a UTF-16 document offset; when omitted,
  /// offsets assume `\n` line separators.
  ///
  /// Pass [cancel] to abort a long scan (see [UnicodeHighlightScanner]); a
  /// cancelled scan returns [UnicodeHighlightsResult.empty].  Without a token
  /// the whole range is scanned in one call, exactly like upstream's worker
  /// computes it (`$computeUnicodeHighlights` -> `computeUnicodeHighlights`)
  /// for a single visible range.
  static UnicodeHighlightsResult computeUnicodeHighlights(
    UnicodeCharacterSearcherTarget model,
    ResolvedUnicodeHighlightOptions options, {
    IRange? range,
    UnicodeHighlightContextProvider? contextProvider,
    int Function(int lineNumber, int column)? offsetAt,
    UnicodeHighlightCancellationToken? cancel,
    int? maxLinesPerChunk,
  }) {
    return UnicodeHighlightScanner(
      model,
      options,
      contextProvider: contextProvider,
      offsetAt: offsetAt,
    ).run(
      range: range,
      cancel: cancel,
      maxLinesPerChunk: maxLinesPerChunk,
    );
  }

  /// 1:1: `computeUnicodeHighlightReason(char, options)` — the reason a single
  /// character would be highlighted, used for hover/tooltips without a model.
  ///
  /// Pass the exact source text of one code point (an astral character is a
  /// surrogate pair).  Returns null when the character is not highlighted.
  static UnicodeHighlightReason? computeUnicodeHighlightReason(
    String character,
    ResolvedUnicodeHighlightOptions options,
  ) {
    if (character.isEmpty) return null;
    if (!options.isEnabled) return null;

    final _CodePointHighlighter codePointHighlighter = _CodePointHighlighter(
      options,
    );
    // Upstream passes `null` for the word context here.
    final _SimpleHighlightReason reason = codePointHighlighter
        .shouldHighlightNonBasicAscii(character, null);
    switch (reason) {
      case _SimpleHighlightReason.none:
        return null;
      case _SimpleHighlightReason.invisible:
        return const UnicodeInvisibleReason();
      case _SimpleHighlightReason.nonBasicASCII:
        return const UnicodeNonBasicAsciiReason();
      case _SimpleHighlightReason.ambiguous:
        final int codePoint = character.runes.first;
        final int? primaryConfusable = codePointHighlighter.ambiguousCharacters
            .getPrimaryConfusable(codePoint);
        return UnicodeAmbiguousReason(
          confusableWith: String.fromCharCode(primaryConfusable!),
          notAmbiguousInLocales: _localesWhereUnambiguous(
            codePoint,
            options.allowedLocales,
          ),
        );
    }
  }
}

UnicodeHighlightReason _reasonFromSimple(
  _SimpleHighlightReason reason,
  int codePoint,
  _CodePointHighlighter codePointHighlighter,
) {
  switch (reason) {
    case _SimpleHighlightReason.invisible:
      return const UnicodeInvisibleReason();
    case _SimpleHighlightReason.nonBasicASCII:
      return const UnicodeNonBasicAsciiReason();
    case _SimpleHighlightReason.ambiguous:
      final int? primaryConfusable = codePointHighlighter.ambiguousCharacters
          .getPrimaryConfusable(codePoint);
      // Upstream `computeUnicodeHighlightReason` computes `notAmbiguousInLocales`
      // only there; scan results in the worker do not carry it (the decoration
      // layer re-derives the reason when hover needs it).  We expose it on
      // scan results as well, using the same rule.
      return UnicodeAmbiguousReason(
        confusableWith: String.fromCharCode(primaryConfusable!),
        notAmbiguousInLocales: _localesWhereUnambiguous(
          codePoint,
          codePointHighlighter.options.allowedLocales,
        ),
      );
    case _SimpleHighlightReason.none:
      throw StateError('none is not a highlight reason');
  }
}

List<String> _localesWhereUnambiguous(
  int codePoint,
  List<String> allowedLocales,
) {
  return List<String>.unmodifiable(
    UnicodeAmbiguousCharacters.getLocales()
        .where((String locale) {
          final UnicodeAmbiguousCharacters withLocale =
              UnicodeAmbiguousCharacters.getInstance(<String>{
                ...allowedLocales,
                locale,
              });
          return !withLocale.isAmbiguous(codePoint);
        })
        .toList(growable: false),
  );
}

/// Stateful facade over [UnicodeTextModelHighlighter] with configurable
/// options, workspace trust and locale resolution.
///
/// Upstream splits this between `UnicodeHighlighter` (the editor contribution,
/// which resolves options and owns decorations/banner/hover) and the pure
/// `UnicodeTextModelHighlighter` (the computation).  This service is the
/// computation half that can be wired into a controller later; it performs no
/// rendering and owns no editor state beyond its configuration.
class UnicodeHighlighter {
  // Public parameter names are part of the API; the lint's "private
  // initializing formal" alternative would leak underscore names.
  // ignore: prefer_initializing_formals
  UnicodeHighlighter({
    UnicodeHighlightOptions options = const UnicodeHighlightOptions(),
    bool workspaceTrusted = true,
    String? osLocale,
    String? vscodeLocale,
    // ignore: prefer_initializing_formals
  }) : _options = options,
       // ignore: prefer_initializing_formals
       _workspaceTrusted = workspaceTrusted,
       // ignore: prefer_initializing_formals
       _osLocale = osLocale,
       // ignore: prefer_initializing_formals
       _vscodeLocale = vscodeLocale;

  UnicodeHighlightOptions _options;
  bool _workspaceTrusted;
  String? _osLocale;
  String? _vscodeLocale;
  ResolvedUnicodeHighlightOptions? _resolved;

  /// Raw configuration.  Assigning invalidates the resolved cache.
  UnicodeHighlightOptions get options => _options;
  set options(UnicodeHighlightOptions value) {
    _options = value;
    _resolved = null;
  }

  /// Workspace trust used for `inUntrustedWorkspace` toggles.  Defaults to
  /// `true` (trusted), matching a normal VS Code window.
  bool get workspaceTrusted => _workspaceTrusted;
  set workspaceTrusted(bool value) {
    _workspaceTrusted = value;
    _resolved = null;
  }

  /// Value substituted for the `_os` allowed-locale entry, when present.
  String? get osLocale => _osLocale;
  set osLocale(String? value) {
    _osLocale = value;
    _resolved = null;
  }

  /// Value substituted for the `_vscode` allowed-locale entry, when present.
  String? get vscodeLocale => _vscodeLocale;
  set vscodeLocale(String? value) {
    _vscodeLocale = value;
    _resolved = null;
  }

  /// Resolved options (cached until a configuration setter is used).
  ResolvedUnicodeHighlightOptions get resolvedOptions =>
      _resolved ??= _resolve();

  /// Computes fresh resolved options, bypassing (and without touching) the
  /// [resolvedOptions] cache; the hover path uses this so a configuration or
  /// locale change is picked up on the next hover render even when the editor
  /// reuses its cached highlighter instance.
  ResolvedUnicodeHighlightOptions resolveUncached() => _resolve();

  ResolvedUnicodeHighlightOptions _resolve() => _options.resolve(
    workspaceTrusted: _workspaceTrusted,
    osLocale: _osLocale,
    vscodeLocale: _vscodeLocale,
  );

  /// Whether the feature is enabled: at least one of non-basic ASCII,
  /// ambiguous or invisible highlighting is on (upstream guard).
  bool get isEnabled => resolvedOptions.isEnabled;
  bool get isDisabled => !isEnabled;

  /// Hover-oriented reason for a single character, mirroring upstream
  /// `computeReason(char, options)` / `computeUnicodeHighlightReason`.
  UnicodeHighlightReason? highlightReason(String character) =>
      UnicodeTextModelHighlighter.computeUnicodeHighlightReason(
        character,
        resolvedOptions,
      );

  /// Scans a [Document].  Uses `Document.getOffsetAt` so document offsets are
  /// exact for `\r\n` documents.
  UnicodeHighlightsResult highlight(
    Document document, {
    IRange? range,
    UnicodeHighlightContextProvider? contextProvider,
  }) => UnicodeTextModelHighlighter.computeUnicodeHighlights(
    DocumentUnicodeCharacterSearcherTarget(document),
    resolvedOptions,
    range: range,
    contextProvider: contextProvider,
    offsetAt: document.getOffsetAt,
  );

  /// Scans any [UnicodeCharacterSearcherTarget].  [offsetAt] is optional; when
  /// omitted, offsets assume `\n` line separators.
  UnicodeHighlightsResult highlightTarget(
    UnicodeCharacterSearcherTarget target, {
    IRange? range,
    UnicodeHighlightContextProvider? contextProvider,
    int Function(int lineNumber, int column)? offsetAt,
  }) => UnicodeTextModelHighlighter.computeUnicodeHighlights(
    target,
    resolvedOptions,
    range: range,
    contextProvider: contextProvider,
    offsetAt: offsetAt,
  );
}
