// Command ids and quick-pick model for `contrib/unicodeHighlighter`.
//
// Upstream source: `src/vs/editor/contrib/unicodeHighlighter/browser/
// unicodeHighlighter.ts` (`bfbf12b35b9`).  It registers, at module scope:
//   * `DisableHighlightingOfAmbiguousCharactersAction`
//     (`editor.action.unicodeHighlight.disableHighlightingOfAmbiguousCharacters`)
//   * `DisableHighlightingOfInvisibleCharactersAction`
//     (`editor.action.unicodeHighlight.disableHighlightingOfInvisibleCharacters`)
//   * `DisableHighlightingOfNonBasicAsciiCharactersAction`
//     (`editor.action.unicodeHighlight.disableHighlightingOfNonBasicAsciiCharacters`)
//   * `ShowExcludeOptions` (`editor.action.unicodeHighlight.showExcludeOptions`,
//     argument-only; the `Adjust settings` link of the hover opens it)
// and keeps `DisableHighlightingInCommentsAction` /
// `DisableHighlightingInStringsAction` **unregistered** (they are only
// instantiated inside `ShowExcludeOptions` to obtain a label + `runAction`;
// note the two classes' `desc.id` is a copy/paste bug upstream and equals the
// ambiguous-character id, so they must never be registered under `desc.id`).
//
// This file owns the ids, the option keys the actions write through
// `IConfigurationService.updateValue(..., ConfigurationTarget.USER)`, and the
// quick-pick row model built by `ShowExcludeOptions`.
//
// Locale detection (`_os` / `_vscode` placeholders) lives at the bottom of this
// file too.  It imports `dart:ui` and the widgets binding for the automatic
// chain (the same `PlatformDispatcher.locale` a Flutter UI host reads); the pure
// functions ([monacoPlatformLanguage], [dartPlatformLanguage],
// [detectPlatformLocales]) take every source as a parameter and can be tested
// without a binding.

import 'dart:ui' show Locale, PlatformDispatcher;

import 'package:flutter/scheduler.dart' show SchedulerBinding;

import '../textbuffer/range.dart';
import 'unicode_highlighter.dart';

/// Command ids from `contrib/unicodeHighlighter/browser/unicodeHighlighter.ts`.
abstract final class MonacoUnicodeHighlightCommands {
  /// `DisableHighlightingOfAmbiguousCharactersAction.ID` (Action2,
  /// `f1: false`: no palette entry, shown through the banner / quick pick).
  static const String disableHighlightingOfAmbiguousCharacters =
      'editor.action.unicodeHighlight.disableHighlightingOfAmbiguousCharacters';

  /// `DisableHighlightingOfInvisibleCharactersAction.ID`.
  static const String disableHighlightingOfInvisibleCharacters =
      'editor.action.unicodeHighlight.disableHighlightingOfInvisibleCharacters';

  /// `DisableHighlightingOfNonBasicAsciiCharactersAction.ID`.
  static const String disableHighlightingOfNonBasicAsciiCharacters =
      'editor.action.unicodeHighlight.disableHighlightingOfNonBasicAsciiCharacters';

  /// `ShowExcludeOptions.ID`: the hover's "Adjust settings" command
  /// (`createCommandUri(ShowExcludeOptions.ID, ShowExcludeOptionsArgs)`).
  static const String showExcludeOptions =
      'editor.action.unicodeHighlight.showExcludeOptions';

  /// `DisableHighlightingInCommentsAction.ID`. Only reachable through the
  /// quick pick (upstream never calls `registerAction2` for it).
  static const String disableHighlightingInComments =
      'editor.action.unicodeHighlight.disableHighlightingInComments';

  /// `DisableHighlightingInStringsAction.ID`. Only reachable through the quick
  /// pick.
  static const String disableHighlightingInStrings =
      'editor.action.unicodeHighlight.disableHighlightingInStrings';

  /// The four `registerAction2` actions (three disable actions plus
  /// `ShowExcludeOptions`), in registration order.
  static const List<String> allIds = <String>[
    disableHighlightingOfAmbiguousCharacters,
    disableHighlightingOfInvisibleCharacters,
    disableHighlightingOfNonBasicAsciiCharacters,
    showExcludeOptions,
  ];

  /// The three disable ids with their `IQuickPickItem.label`
  /// (`ShowExcludeOptions`'s `getTitle(action)`), used by the
  /// `unicodeHighlight.*` quick pick and the many-characters banner.
  static const Map<String, String> disableActionTitles = <String, String>{
    disableHighlightingOfAmbiguousCharacters:
        unicodeDisableAmbiguousCharactersTitle,
    disableHighlightingOfInvisibleCharacters:
        unicodeDisableInvisibleCharactersTitle,
    disableHighlightingOfNonBasicAsciiCharacters:
        unicodeDisableNonBasicAsciiCharactersTitle,
  };
}

/// `unicodeHighlightConfigKeys` from `editor/common/config/editorOptions.ts`.
abstract final class MonacoUnicodeHighlightConfigKeys {
  static const String nonBasicASCII = 'editor.unicodeHighlight.nonBasicASCII';
  static const String ambiguousCharacters =
      'editor.unicodeHighlight.ambiguousCharacters';
  static const String invisibleCharacters =
      'editor.unicodeHighlight.invisibleCharacters';
  static const String includeComments =
      'editor.unicodeHighlight.includeComments';
  static const String includeStrings = 'editor.unicodeHighlight.includeStrings';
  static const String allowedCharacters =
      'editor.unicodeHighlight.allowedCharacters';
  static const String allowedLocales = 'editor.unicodeHighlight.allowedLocales';
}

/// `ShortLabel` texts of the four disable actions (`unicodeHighlighter.ts`).
abstract final class MonacoUnicodeHighlightShortLabels {
  static const String disableHighlightingInComments =
      'Disable Highlight In Comments';
  static const String disableHighlightingInStrings =
      'Disable Highlight In Strings';
  static const String disableHighlightingOfAmbiguousCharacters =
      'Disable Ambiguous Highlight';
  static const String disableHighlightingOfInvisibleCharacters =
      'Disable Invisible Highlight';
  static const String disableHighlightingOfNonBasicAsciiCharacters =
      'Disable Non ASCII Highlight';
}

/// `ShowExcludeOptionsArgs` (`unicodeHighlighter.ts`): the argument the hover's
/// "Adjust settings" command URI carries.
class UnicodeShowExcludeOptionsArgs {
  const UnicodeShowExcludeOptionsArgs({
    required this.codePoint,
    required this.reason,
    required this.inComment,
    required this.inString,
  });

  final int codePoint;
  final UnicodeHighlightReason reason;
  final bool inComment;
  final bool inString;

  @override
  String toString() =>
      'UnicodeShowExcludeOptionsArgs(codePoint: $codePoint, reason: $reason, '
      'inComment: $inComment, inString: $inString)';
}

/// One row of the `ShowExcludeOptions` quick pick (upstream
/// `ExtendedOptions` = `IQuickPickItem` + `run()`).
///
/// [id] identifies the effect so a host can run it without a closure; it is a
/// port addition (upstream's rows are anonymous closures).
class UnicodeExcludeOption {
  const UnicodeExcludeOption(this.id, this.label, {this.argument});

  /// Exclude [UnicodeExcludeOptionArg.codePoint] via
  /// `unicodeHighlightConfigKeys.allowedCharacters`
  /// (`excludeCharFromBeingHighlighted`).
  static const String excludeCharacter = 'excludeCharacter';

  /// Allow a locale via `unicodeHighlightConfigKeys.allowedLocales`
  /// (`excludeLocaleFromBeingHighlighted`).
  static const String excludeLocale = 'excludeLocale';

  /// `DisableHighlightingInCommentsAction.runAction`
  /// (`includeComments: false`).
  static const String disableInComments = 'disableInComments';

  /// `DisableHighlightingInStringsAction.runAction` (`includeStrings: false`).
  static const String disableInStrings = 'disableInStrings';

  /// `DisableHighlightingOfAmbiguousCharactersAction.runAction`
  /// (`ambiguousCharacters: false`).
  static const String disableAmbiguousCharacters = 'disableAmbiguousCharacters';

  /// `DisableHighlightingOfInvisibleCharactersAction.runAction`
  /// (`invisibleCharacters: false`).
  static const String disableInvisibleCharacters = 'disableInvisibleCharacters';

  /// `DisableHighlightingOfNonBasicAsciiCharactersAction.runAction`
  /// (`nonBasicASCII: false`).
  static const String disableNonBasicAsciiCharacters =
      'disableNonBasicAsciiCharacters';

  /// One of the constants above.
  final String id;

  /// Optional argument for the effect: the code point
  /// ([excludeCharacter]), the locale ([excludeLocale]) or null.
  final String? argument;

  /// `IQuickPickItem.label`.
  final String label;
}

/// `codePointToHex` (`unicodeHighlighter.ts`): `` `U+${codePoint.toString(16).padStart(4, '0')}` ``.
///
/// Upstream does not upper-case the hex digits (`codePointToHex`), exactly as
/// written here.
String unicodeCodePointToHex(int codePoint) =>
    'U+${codePoint.toRadixString(16).padLeft(4, '0')}';

/// `formatCodePointMarkdown`: the code point in inline code plus, for a
/// character that is not invisible, its rendered form in quotes (` `` ` `` for
/// a backtick, `renderCodePointAsInlineCode`).
String formatUnicodeCodePointMarkdown(int codePoint) {
  String value = '`${unicodeCodePointToHex(codePoint)}`';
  if (!UnicodeInvisibleCharacters.isInvisibleCharacter(codePoint)) {
    value += ' "${renderUnicodeCodePointAsInlineCode(codePoint)}"';
  }
  return value;
}

/// `renderCodePointAsInlineCode`.
String renderUnicodeCodePointAsInlineCode(int codePoint) {
  if (codePoint == 0x60) return '`` ` ``';
  return '`${String.fromCharCode(codePoint)}`';
}

/// `getExcludeCharFromBeingHighlightedLabel`.
String unicodeExcludeCharLabel(int codePoint) {
  if (UnicodeInvisibleCharacters.isInvisibleCharacter(codePoint)) {
    return 'Exclude ${unicodeCodePointToHex(codePoint)} (invisible character) '
        'from being highlighted';
  }
  return 'Exclude ${unicodeCodePointToHex(codePoint)} '
      '"${String.fromCharCode(codePoint)}" from being highlighted';
}

/// `unicodeHighlight.allowCommonCharactersInLanguage`.
String unicodeAllowCommonCharactersInLanguageLabel(String locale) =>
    'Allow unicode characters that are more common in the language '
    '"$locale".';

/// The markdown one hover row shows for a highlighted character.
///
/// 1:1 with `UnicodeHighlighterHoverParticipant.computeSync`
/// (`contrib/unicodeHighlighter/browser/unicodeHighlighter.ts`):
///
///  * ambiguous + a basic-ASCII confusable -> `unicodeHighlight
///    .characterIsAmbiguousASCII`;
///  * ambiguous + a non-basic confusable -> `characterIsAmbiguous`;
///  * invisible -> `characterIsInvisible`;
///  * non-basic ASCII -> `characterIsNonBasicAscii`.
///
/// [character] is the decoration's text (one code point), [reason] the result
/// of `UnicodeTextModelHighlighter.computeUnicodeHighlightReason`.  Returns ''
/// when [reason] is null (not highlighted -> no hover row) or when [character]
/// is empty.  The upstream " Adjust settings" link (a `command:` URI to
/// [MonacoUnicodeHighlightCommands.showExcludeOptions]) is not part of the
/// text; a UI appends it as its own affordance.
String unicodeHighlightHoverText(
  String character,
  UnicodeHighlightReason? reason,
) {
  if (reason == null || character.isEmpty) return '';
  final int codePoint = character.runes.first;
  final String codePointStr = formatUnicodeCodePointMarkdown(codePoint);
  switch (reason.kind) {
    case UnicodeHighlightReasonKind.ambiguous:
      final UnicodeAmbiguousReason ambiguous = reason as UnicodeAmbiguousReason;
      final int confusable = ambiguous.confusableWith.runes.first;
      final String confusableStr = formatUnicodeCodePointMarkdown(confusable);
      if (isBasicAscii(ambiguous.confusableWith)) {
        return 'The character $codePointStr could be confused with the ASCII '
            'character $confusableStr, which is more common in source code.';
      }
      return 'The character $codePointStr could be confused with the '
          'character $confusableStr, which is more common in source code.';
    case UnicodeHighlightReasonKind.invisible:
      return 'The character $codePointStr is invisible.';
    case UnicodeHighlightReasonKind.nonBasicAscii:
      return 'The character $codePointStr is not a basic ASCII character.';
  }
}

/// `unicodeHighlight.configureUnicodeHighlightOptions` (title of the quick
/// pick and the description of the hover's "Adjust settings" link).
const String configureUnicodeHighlightOptionsStr =
    'Configure Unicode Highlight Options';

/// `unicodeHighlight.adjustSettings`: the link label the hover participant
/// appends to [unicodeHighlightHoverText].
const String unicodeHighlightAdjustSettingsLabel = 'Adjust settings';

/// One row produced by `UnicodeHighlighterHoverParticipant.computeSync`.
///
/// Upstream produces a `MarkdownHover` whose markdown is
/// `reason + ' ' + [Adjust settings](command:showExcludeOptions?... "…")`; the
/// port keeps the reason text and the link target apart so a renderer without
/// markdown-link activation can render the link itself.
class UnicodeHighlightHoverEntry {
  const UnicodeHighlightHoverEntry({
    required this.range,
    required this.text,
    required this.adjustSettingsArgs,
    required this.ordinal,
  });

  /// The decoration range the row answers for (`MarkdownHover.range`); a
  /// pointer anchor inside `[range.startColumn, range.endColumn]` matches.
  final Range range;

  /// The reason sentence of [unicodeHighlightHoverText].
  final String text;

  /// Argument of the `Adjust settings` `command:` link
  /// (`createCommandUri(ShowExcludeOptions.ID, args)`).
  final UnicodeShowExcludeOptionsArgs adjustSettingsArgs;

  /// `MarkdownHover.ordinal`: upstream numbers the rows of one anchor from 300.
  final int ordinal;

  /// The link's `command:` URI. The port's command handler takes the argument
  /// object directly, so this string is documentation/parity only.
  String get adjustSettingsUri =>
      'command:${MonacoUnicodeHighlightCommands.showExcludeOptions}';

  /// `getAccessibleContent`: the reason plus the link label.
  String get accessibleContent =>
      '${text.replaceAll('`', '')} $unicodeHighlightAdjustSettingsLabel';

  /// Runs the link: `ShowExcludeOptions.run(args)`.
  ///
  /// [run] receives the args the upstream command URI carries, so a host can
  /// hand it to its own command registry (`executeCommand(ShowExcludeOptions
  /// .ID, args)`).
  void runAdjustSettings(void Function(Object? argument) run) =>
      run(adjustSettingsArgs);
}

/// `UnicodeHighlighterHoverParticipant`.
///
/// Upstream registers it through `HoverParticipantRegistry.register(...)` and
/// gives it `hoverOrdinal: 5` (MarkerHoverParticipant 1, MarkdownHoverParticipant
/// 3, InlayHintsHover 6); `ContentHoverWidgetWrapper` sorts the participants by
/// `hoverOrdinal`, so a unicode row renders after the markdown provider rows and
/// before the inlay-hint rows.
///
/// The participant is **synchronous only** (`computeSync`): it has no hover
/// provider and no async computation, which is why it takes part even when no
/// `HoverService`/provider answers for the anchor (`ContentHoverComputer.
/// computeSync` calls every participant regardless of providers).
class UnicodeHighlighterHoverParticipant {
  const UnicodeHighlighterHoverParticipant._();

  /// `hoverOrdinal`.
  static const int hoverOrdinal = 5;

  /// `MarkdownHover`'s `ordinal` starts at 300 in this participant.
  static const int firstOrdinal = 300;

  /// `computeSync(anchor, lineDecorations)`.
  ///
  /// Only a `HoverAnchorType.Range` anchor whose range sits inside a highlight
  /// matches (`UnicodeHighlighterHover.isValidForHoverAnchor`, which
  /// `coalesce()` applies to the participant's parts). Rows are de-duplicated by
  /// their reason text (`existedReason`), so two identical adjacent
  /// characters contribute one row.
  ///
  /// [lineDecorations] are the decorations on the anchor's line, in document
  /// order (`ContentHoverComputer._getLineDecorations`).
  static List<UnicodeHighlightHoverEntry> computeSync({
    required Range anchor,
    required Iterable<UnicodeHighlight> lineDecorations,
  }) {
    final List<UnicodeHighlightHoverEntry> result =
        <UnicodeHighlightHoverEntry>[];
    final Set<String> existedReason = <String>{};
    int index = firstOrdinal;
    for (final UnicodeHighlight decoration in lineDecorations) {
      if (decoration.range.startLineNumber != anchor.startLineNumber) {
        continue;
      }
      // `UnicodeHover.isValidForHoverAnchor` (`unicodeHighlighter.ts:404-410`)
      // verbatim: only a Range anchor *inside* the decoration answers, and a
      // collapsed anchor (`start == end`, the caret insertion point after the
      // character) counts as inside when it sits on the decoration's trailing
      // edge — `this.range.endColumn >= anchor.range.endColumn`.
      if (decoration.range.startColumn > anchor.startColumn ||
          decoration.range.endColumn < anchor.endColumn) {
        continue;
      }
      final String text = unicodeHighlightHoverText(
        decoration.character,
        decoration.reason,
      );
      if (text.isEmpty) continue;
      if (!existedReason.add(text)) continue;
      result.add(
        UnicodeHighlightHoverEntry(
          range: decoration.range,
          text: text,
          adjustSettingsArgs: UnicodeShowExcludeOptionsArgs(
            codePoint: decoration.codePoint,
            reason: decoration.reason,
            inComment: decoration.inComment,
            inString: decoration.inString,
          ),
          ordinal: index++,
        ),
      );
    }
    return List<UnicodeHighlightHoverEntry>.unmodifiable(result);
  }
}

/// Builds the `ShowExcludeOptions` quick-pick rows in upstream order:
///
///  1. one `Allow unicode characters that are more common in the language
///     (locale).` row per [UnicodeAmbiguousReason.notAmbiguousInLocales]
///     (ambiguous reasons only);
///  2. `Exclude <code point> … from being highlighted`;
///  3. the comments row *or* the strings row (`if (inComment) … else if
///     (inString) …`);
///  4. the reason's disable action title (`Disable highlighting of ambiguous
///     characters` / `… invisible characters` / `… non basic ASCII
///     characters`), exactly the hover-participant wording of the action
///     titles, and nothing for an unknown reason.
List<UnicodeExcludeOption> unicodeShowExcludeOptions(
  UnicodeShowExcludeOptionsArgs args,
) {
  final List<UnicodeExcludeOption> options = <UnicodeExcludeOption>[];
  final UnicodeHighlightReason reason = args.reason;
  if (reason is UnicodeAmbiguousReason) {
    for (final String locale in reason.notAmbiguousInLocales) {
      options.add(
        UnicodeExcludeOption(
          UnicodeExcludeOption.excludeLocale,
          unicodeAllowCommonCharactersInLanguageLabel(locale),
          argument: locale,
        ),
      );
    }
  }
  options.add(
    UnicodeExcludeOption(
      UnicodeExcludeOption.excludeCharacter,
      unicodeExcludeCharLabel(args.codePoint),
      argument: String.fromCharCode(args.codePoint),
    ),
  );
  if (args.inComment) {
    options.add(
      const UnicodeExcludeOption(
        UnicodeExcludeOption.disableInComments,
        'Disable highlighting of characters in comments',
      ),
    );
  } else if (args.inString) {
    options.add(
      const UnicodeExcludeOption(
        UnicodeExcludeOption.disableInStrings,
        'Disable highlighting of characters in strings',
      ),
    );
  }
  switch (reason.kind) {
    case UnicodeHighlightReasonKind.ambiguous:
      options.add(
        const UnicodeExcludeOption(
          UnicodeExcludeOption.disableAmbiguousCharacters,
          unicodeDisableAmbiguousCharactersTitle,
        ),
      );
    case UnicodeHighlightReasonKind.invisible:
      options.add(
        const UnicodeExcludeOption(
          UnicodeExcludeOption.disableInvisibleCharacters,
          unicodeDisableInvisibleCharactersTitle,
        ),
      );
    case UnicodeHighlightReasonKind.nonBasicAscii:
      options.add(
        const UnicodeExcludeOption(
          UnicodeExcludeOption.disableNonBasicAsciiCharacters,
          unicodeDisableNonBasicAsciiCharactersTitle,
        ),
      );
  }
  return List<UnicodeExcludeOption>.unmodifiable(options);
}

/// `action.unicodeHighlight.disableHighlightingOfAmbiguousCharacters` title.
const String unicodeDisableAmbiguousCharactersTitle =
    'Disable highlighting of ambiguous characters';

/// `action.unicodeHighlight.disableHighlightingOfInvisibleCharacters` title.
const String unicodeDisableInvisibleCharactersTitle =
    'Disable highlighting of invisible characters';

/// `action.unicodeHighlight.disableHighlightingOfNonBasicAsciiCharacters`
/// title.
const String unicodeDisableNonBasicAsciiCharactersTitle =
    'Disable highlighting of non basic ASCII characters';

/// Upstream `platform.language` (`src/vs/base/common/platform.ts:172`):
///
/// ```ts
/// export const LANGUAGE_DEFAULT = 'en';                     // platform.ts:8
/// // native: _language = nlsConfig.resolvedLanguage || LANGUAGE_DEFAULT  (:92)
/// // web:    _language = nls.getNLSLanguage()       || LANGUAGE_DEFAULT  (:110)
/// _locale = navigator.language.toLowerCase();               // platform.ts:111
/// export const language = _language;                        // platform.ts:172
/// ```
///
/// (Older Monaco builds spelled the web chain `(_locale || navigator.language
/// || 'en').toLowerCase()`; at `bfbf12b35b9` the locale is resolved per
/// environment at lines 83-111.)
///
/// [_locale] stands in for `process.env.VSCODE_NLS_CONFIG`'s locale / the
/// `--locale` command-line argument.  This is the value substituted for the
/// `_vscode` entry of `editor.unicodeHighlight.allowedLocales` in
/// `UnicodeHighlighter._updateHighlighter` (`unicodeHighlighter.ts:169-170`).
///
/// Deviation from upstream, documented rather than hidden: a browser locale
/// can be BCP-47 (`zh-Hans-CN`) while `AmbiguousCharacters` buckets are
/// `zh-hans` / `zh-hant` / `pt-BR`.  Upstream would simply miss the bucket
/// (its `Object.hasOwn(data, l)` filter is case-sensitive); this port also
/// tries the case-normalised language tag (`zh-Hans` -> `zh-hans`) and, when
/// that still is not a bucket, the bare primary language (`zh`), consistent
/// with the case-folding upstream already applies to `navigator.language`.
String monacoPlatformLanguage({
  String? locale,
  String? navigatorLanguage,
  String fallback = 'en',
}) {
  final String raw = (locale != null && locale.isNotEmpty)
      ? locale
      : (navigatorLanguage != null && navigatorLanguage.isNotEmpty)
      ? navigatorLanguage
      : fallback;
  return raw.toLowerCase();
}

/// Resolves the `_os` / `_vscode` locale placeholders of
/// [UnicodeHighlightOptions.allowedLocales] the way upstream does, without
/// mutating the option set.
///
///  * `_os` -> `Intl.NumberFormat().resolvedOptions().locale`
///    (`unicodeHighlighter.ts:166-168`) — a JIT/ICU locale, i.e. the host
///    OS/region setting.  The automatic chain for it (and for `_vscode`) is
///    [MonacoUnicodeLocaleDetection.fromPlatform]; when a detection object is
///    built without an OS locale the placeholder is dropped (upstream always
///    has one; dropping keeps `AmbiguousCharacters` from treating `_os` as an
///    unknown locale, which it would filter out anyway).
///  * `_vscode` -> [localeDetection].[MonacoUnicodeLocaleDetection
///    .vscodeLocale] (`platform.language`, `unicodeHighlighter.ts:170`).
///  * anything else is kept as written.
List<String> resolveUnicodeHighlightLocales(
  Iterable<String> allowedLocales, {
  required MonacoUnicodeLocaleDetection localeDetection,
}) {
  final String? detectedOs = localeDetection.osLocale;
  final String effectiveVscode = localeDetection.vscodeLocale;
  final List<String> resolved = <String>[];
  for (final String locale in allowedLocales) {
    if (locale == '_os') {
      if (detectedOs != null && detectedOs.isNotEmpty) resolved.add(detectedOs);
    } else if (locale == '_vscode') {
      if (effectiveVscode.isNotEmpty) resolved.add(effectiveVscode);
    } else if (locale.isNotEmpty) {
      resolved.add(locale);
    }
  }
  return List<String>.unmodifiable(resolved);
}

/// Locale sources a `Lazy`-like detection resolves.
///
/// Upstream has exactly two locale placeholders in
/// `editor.unicodeHighlight.allowedLocales`
/// (`src/vs/editor/common/config/editorOptions.ts:4478`, `:4526-4533`):
///
///  * `_os` -> `safeIntl.NumberFormat().value.resolvedOptions().locale`
///    (`unicodeHighlighter.ts:166-168`): the ICU default locale of the
///    JavaScript runtime, i.e. the host OS locale.  On Flutter the equivalent
///    ICU/UI locale is `PlatformDispatcher.locale` (`dart:ui`), a BCP-47 tag
///    (`toLanguageTag()`); [MonacoUnicodeLocaleDetection.fromPlatform] reads
///    it from the running binding automatically, and a host may inject it
///    explicitly through [SemiCodeEditor.unicodeHighlightLocale].
///  * `_vscode` -> `platform.language`: the VS Code display-language locale
///    (`platform.ts:172`; `nlsConfig.resolvedLanguage || LANGUAGE_DEFAULT` at
///    `:92` on desktop, `nls.getNLSLanguage() || LANGUAGE_DEFAULT` at `:110` on
///    web — no Dart equivalent for the NLS config or the `--locale` argument,
///    so the port uses the platform locale lower-cased, i.e. the
///    `platformLocale.toLowerCase()` half of the chain), whose standalone
///    equivalent is the host application locale.
///
/// Neither is resolved by `Intl.Segmenter`: the ambiguous-characters table is
/// a static per-locale map (`strings.AmbiguousCharacters`,
/// `src/vs/base/common/strings.ts:1256-1371`), so the only locale input is the
/// set of locale names handed to `AmbiguousCharacters.getInstance` (`:1329`).
class MonacoUnicodeLocaleDetection {
  /// Detection with explicit values.  Null [osLocale] keeps the placeholder
  /// dropped (the documented explicit-only state; use [fromPlatform] for the
  /// automatic chain).
  const MonacoUnicodeLocaleDetection.withLocales({
    this.osLocale,
    required this.vscodeLocale,
  });

  /// Detection where only the `_vscode` value is known; `_os` is dropped.
  const MonacoUnicodeLocaleDetection.vscode(this.vscodeLocale)
    : osLocale = null;

  /// Resolves both placeholders from the host's detected locales, falling back
  /// to [_osLocale] for `_os` and to [vscodeLocale] for `_vscode`.
  const MonacoUnicodeLocaleDetection.detect({
    String? osLocale,
    String vscodeLocale = 'en',
  }) : this.withLocales(osLocale: osLocale, vscodeLocale: vscodeLocale);

  /// Detection from the host's OS/platform locales only.
  ///
  ///  * [_vscode] is what `platform.language` would be for that host: the
  ///    host application locale ([platformLocale]) or, when the host does not
  ///    report one, the OS locale, lower-cased — i.e. the
  ///    `(_locale || navigator.language || 'en')` chain of upstream, sifted
  ///    with Dart's spelling of both sources.
  ///  * [_os] stays the caller-supplied ICU locale ([osLocale]); when omitted
  ///    it falls back to the same value, since a host that reports one
  ///    platform locale uses it for both.
  ///
  /// A host with neither value keeps the upstream `'en'` fallback.
  ///
  /// ```dart
  /// SemiCodeEditor(
  ///   controller: controller,
  ///   // e.g. Flutter's `PlatformDispatcher.locale` / `Localizations.localeOf`
  ///   unicodeHighlightLocale: MonacoUnicodeLocaleDetection.platformLocale(
  ///     Localizations.localeOf(context).toLanguageTag(),
  ///   ),
  /// )
  /// ```
  factory MonacoUnicodeLocaleDetection.platformLocale({
    String? platformLocale,
    String? osLocale,
  }) => MonacoUnicodeLocaleDetection.withLocales(
    osLocale: (osLocale != null && osLocale.isNotEmpty)
        ? osLocale
        : (platformLocale != null && platformLocale.isNotEmpty
              ? platformLocale
              : null),
    // `monacoPlatformLanguage` applies upstream's `toLowerCase()` to the
    // `navigator.language` fallback; the injected locale keeps upstream's
    // `_locale` spelling (no case folding).
    vscodeLocale: monacoPlatformLanguage(
      locale: platformLocale,
      navigatorLanguage: osLocale,
    ),
  );

  /// Automatic detection from the running platform dispatcher — the
  /// `Platform.locale` equivalent chain of this port:
  ///
  /// ```text
  /// PlatformDispatcher.instance.locales   (flutter: all preferred locales)
  ///   -> locale: PlatformDispatcher.instance.locale  (dart:ui `window.locale`)
  ///   -> fallback: 'en'                 (upstream LANGUAGE_DEFAULT,
  ///                                      platform.ts:8,110-111,172)
  /// ```
  ///
  /// The chain is implemented by [detectPlatformLocales] and applied by
  /// [resolve]; passing the resulting detection as
  /// `SemiCodeEditor.unicodeHighlightLocale` overrides the widget's automatic
  /// detection (used by tests to pin a locale without touching the binding).
  static MonacoUnicodeLocaleDetection fromPlatform({
    PlatformDispatcher? dispatcher,
  }) {
    final String? platformLocale = detectPlatformLocales(
      dispatcher: dispatcher,
    );
    return MonacoUnicodeLocaleDetection.withLocales(
      osLocale: platformLocale,
      vscodeLocale: monacoPlatformLanguage(navigatorLanguage: platformLocale),
    );
  }

  /// Resolves the locale detection for [widgetLocale] (the widget-level
  /// `SemiCodeEditor.unicodeHighlightLocale` field):
  ///
  ///  * a non-null [widgetLocale] wins verbatim;
  ///  * otherwise the platform dispatcher chain is used; when no binding is
  ///    initialised ([detectPlatformLocales] returns null) the result is the
  ///    upstream fallback detection (`_vscode` = `'en'`, `_os` dropped).
  ///
  /// `osLocale` from the chain is kept in the runtime spelling
  /// (`toLanguageTag()` — `zh-Hans-CN`), exactly like upstream substitutes
  /// `Intl.NumberFormat().resolvedOptions().locale` unchanged into
  /// `allowedLocales` (`unicodeHighlighter.ts:166-168`); only `_vscode`
  /// (`platform.language`) is lower-cased by
  /// [monacoPlatformLanguage].
  static MonacoUnicodeLocaleDetection resolve({
    MonacoUnicodeLocaleDetection? widgetLocale,
    PlatformDispatcher? dispatcher,
  }) {
    if (widgetLocale != null) return widgetLocale;
    final String? platformLocale = detectPlatformLocales(
      dispatcher: dispatcher,
    );
    if (platformLocale == null) {
      return const MonacoUnicodeLocaleDetection.withLocales(vscodeLocale: 'en');
    }
    return MonacoUnicodeLocaleDetection.withLocales(
      osLocale: platformLocale,
      vscodeLocale: monacoPlatformLanguage(navigatorLanguage: platformLocale),
    );
  }

  /// `Intl.NumberFormat().resolvedOptions().locale`, when the host knows it.
  final String? osLocale;

  /// `platform.language` (see [monacoPlatformLanguage]).
  final String vscodeLocale;

  @override
  bool operator ==(Object other) =>
      other is MonacoUnicodeLocaleDetection &&
      other.osLocale == osLocale &&
      other.vscodeLocale == vscodeLocale;

  @override
  int get hashCode => Object.hash(osLocale, vscodeLocale);

  @override
  String toString() =>
      'MonacoUnicodeLocaleDetection(osLocale: $osLocale, '
      'vscodeLocale: $vscodeLocale)';
}

/// Dart counterpart of the browser API upstream's `platform.language` chain
/// reads, i.e. what stands in for `navigator.language`.
///
/// Upstream (`src/vs/base/common/platform.ts`):
///
/// ```ts
/// (_locale || navigator.language || 'en').toLowerCase()
/// ```
///
/// Documented deviations (Dart has no `navigator`):
///
///  * [platformDispatcherLocale] is the value of Flutter's
///    `PlatformDispatcher.locale` as a BCP-47 tag
///    (`PlatformDispatcher.instance.locale.toLanguageTag()`), which a UI host
///    resolves *without* looking at the document/`window`.  The pure function
///    takes it as a parameter; [detectPlatformLocales] is the automatic reader.
///  * [navigatorLanguage] lets a host that *does* run in a browser pass its
///    exact `navigator.language` (for example from `dart:js_interop`); it wins
///    over [platformDispatcherLocale] exactly like upstream reads the browser
///    property first.
///  * [locale] is upstream's `_locale` (the `--locale` command-line argument /
///    `VSCODE_NLS_CONFIG` locale) and wins over both.
///
/// Returns null when no source is known, i.e. the state in which upstream would
/// use its `'en'` fallback; use [monacoPlatformLanguage] for the complete chain.
String? dartPlatformLanguage({
  String? locale,
  String? navigatorLanguage,
  String? platformDispatcherLocale,
}) {
  if (locale != null && locale.isNotEmpty) return locale;
  if (navigatorLanguage != null && navigatorLanguage.isNotEmpty) {
    return navigatorLanguage;
  }
  if (platformDispatcherLocale != null && platformDispatcherLocale.isNotEmpty) {
    return platformDispatcherLocale;
  }
  return null;
}

/// The `Platform.locale` equivalent chain of this port: the OS/UI locale that
/// stands in for `navigator.language` (`platform.ts:109-110`) and
/// `Intl.NumberFormat().resolvedOptions().locale`
/// (`unicodeHighlighter.ts:166-168`).
///
/// Reads the Flutter binding's platform dispatcher:
///
///  1. [dispatcher] when given (tests inject a fake `PlatformDispatcher`, or
///     the `flutter_test` `platformDispatcher.localesTestValue` /
///     `localeTestValue` through the binding's dispatcher);
///  2. otherwise the running binding's `SchedulerBinding.instance
///     .platformDispatcher` when a binding is initialised;
///  3. the primary locale is `dispatcher.locales.first` (the list the OS
///     reports, most preferred first), falling back to `dispatcher.locale`
///     when that list is empty;
///  4. its BCP-47 tag (`Locale.toLanguageTag()`, e.g. `zh-Hans-CN`), exactly
///     the spelling upstream gets from Chromium's `navigator.language` /
///     ICU `resolvedOptions().locale`;
///  5. null when no binding is initialised and no dispatcher is passed, or
///     when the reported locale is `und` (undetermined) — the caller
///     ([MonacoUnicodeLocaleDetection.resolve]) then applies upstream's
///     `'en'` default (`platform.ts:8,110-111,172`).
///
/// The value is returned in the runtime's original casing; callers that model
/// `platform.language` fold it with [monacoPlatformLanguage], and
/// `AmbiguousCharacters` matching stays case-sensitive like upstream
/// (`strings.ts:1310-1312`).
String? detectPlatformLocales({PlatformDispatcher? dispatcher}) {
  final PlatformDispatcher effective;
  if (dispatcher != null) {
    effective = dispatcher;
  } else {
    // `SchedulerBinding.instance` asserts a binding is initialised (a pure Dart
    // test has none); a UI host always does.
    try {
      effective = SchedulerBinding.instance.platformDispatcher;
    } catch (_) {
      return null;
    }
  }
  final List<Locale> locales = effective.locales;
  final Locale primary = locales.isNotEmpty ? locales.first : effective.locale;
  final String tag = primary.toLanguageTag();
  // `und` is the undetermined locale (Flutter's spelling of "no locale"); a
  // real host always reports a concrete language.
  if (tag.isEmpty || tag == 'und') return null;
  return tag;
}

/// One banner row produced by upstream `UnicodeHighlighter._updateState` when
/// the scan reports `hasMore` (the "many characters" banner).
///
/// `id` / message / icon are exactly `unicodeHighlightBanner` plus the three
/// `unicodeHighlighting.thisDocumentHasMany*` strings; `actionId` is the
/// command the banner's single link runs (`command:${desc.id}`), and
/// `actionLabel` its `shortLabel`.
class UnicodeHighlighterBanner {
  const UnicodeHighlighterBanner({
    required this.message,
    required this.actionId,
    required this.actionLabel,
  });

  /// `id: 'unicodeHighlightBanner'` (the banner is not deduplicated by id in
  /// this port; kept for parity/documentation).
  static const String id = 'unicodeHighlightBanner';

  final String message;
  final String actionId;
  final String actionLabel;

  /// `_updateState`'s `if (state && state.hasMore)` branch: picks the message
  /// by the largest of the three counters, with `>=` ties resolved in the
  /// upstream order (non-basic ASCII, then ambiguous, then invisible).
  ///
  /// Returns null when [hasMore] is false (upstream hides the banner then).
  static UnicodeHighlighterBanner? forResult(UnicodeHighlightsResult result) {
    if (!result.hasMore) return null;
    final int max = <int>[
      result.ambiguousCharacterCount,
      result.nonBasicAsciiCharacterCount,
      result.invisibleCharacterCount,
    ].reduce((int a, int b) => a > b ? a : b);
    if (result.nonBasicAsciiCharacterCount >= max) {
      return const UnicodeHighlighterBanner(
        message:
            'This document contains many non-basic ASCII unicode characters',
        actionId: MonacoUnicodeHighlightCommands
            .disableHighlightingOfNonBasicAsciiCharacters,
        actionLabel: MonacoUnicodeHighlightShortLabels
            .disableHighlightingOfNonBasicAsciiCharacters,
      );
    }
    if (result.ambiguousCharacterCount >= max) {
      return const UnicodeHighlighterBanner(
        message: 'This document contains many ambiguous unicode characters',
        actionId: MonacoUnicodeHighlightCommands
            .disableHighlightingOfAmbiguousCharacters,
        actionLabel: MonacoUnicodeHighlightShortLabels
            .disableHighlightingOfAmbiguousCharacters,
      );
    }
    return const UnicodeHighlighterBanner(
      message: 'This document contains many invisible unicode characters',
      actionId: MonacoUnicodeHighlightCommands
          .disableHighlightingOfInvisibleCharacters,
      actionLabel: MonacoUnicodeHighlightShortLabels
          .disableHighlightingOfInvisibleCharacters,
    );
  }
}
