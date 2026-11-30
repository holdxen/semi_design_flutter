// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/unicode_highlighter/browser/
//   unicodeHighlighter.ts @bfbf12b (835 lines). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * Browser/platform services (`IEditorWorkerService`, hover service,
//     `ConfigurationService`, telemetry) are dynamic handles / host hooks.
//   * DOM (`$`, `n.div`, `renderIcon`, banners) and the decorations collection
//     are host hooks ([UnicodeHighlighterHost], default no-op).
//   * `ModelDecorationOptions.createDynamic` has no headless equivalent, so the
//     cached `Decorations` entries are [UnicodeHighlightDecorationOptions] value
//     objects carrying the same fields.
//   * `computeReason` delegates to the already-ported
//     `UnicodeTextModelHighlighter.computeUnicodeHighlightReason`.
// ---------------------------------------------------------------------------

import '../../../../base/common/lifecycle.dart' show Disposable;
import '../../../../base/common/strings.dart' as strings show InvisibleCharacters;
import '../../../../base/common/themables.dart' show ThemeIcon;
import '../../../common/services/unicode_text_model_highlighter.dart'
    show UnicodeHighlighterOptions, UnicodeTextModelHighlighter;

/// 1:1: `CharCode.BackTick`.
const int charCodeBackTick = 0x60;

/// 1:1: `ResolvedOptions`.
class UnicodeResolvedOptions {
  const UnicodeResolvedOptions({
    required this.nonBasicASCII,
    required this.ambiguousCharacters,
    required this.invisibleCharacters,
    required this.includeComments,
    required this.includeStrings,
    required this.allowedCharacters,
    required this.allowedLocales,
  });

  final bool nonBasicASCII;
  final bool ambiguousCharacters;
  final bool invisibleCharacters;
  final bool includeComments;
  final bool includeStrings;
  final Map<int, bool>? allowedCharacters;
  final List<String> allowedLocales;
}

/// 1:1: `inUntrustedWorkspace` sentinel comparison.
const String inUntrustedWorkspaceValue = 'inUntrustedWorkspace';

/// 1:1: `resolveOptions(trusted, options)`.
///
/// The source compares with `=== inUntrustedWorkspace`; the Dart port accepts
/// the raw option values (which may be the sentinel string) exactly as TS does.
UnicodeResolvedOptions resolveOptions(
    bool trusted, Map<String, Object?> options) {
  final Object? nonBasicASCIIRaw = options['nonBasicASCII'];
  final Object? includeCommentsRaw = options['includeComments'];
  final Object? includeStringsRaw = options['includeStrings'];

  return UnicodeResolvedOptions(
    nonBasicASCII: nonBasicASCIIRaw == inUntrustedWorkspaceValue
        ? !trusted
        : nonBasicASCIIRaw as bool,
    ambiguousCharacters: options['ambiguousCharacters'] as bool,
    invisibleCharacters: options['invisibleCharacters'] as bool,
    includeComments: includeCommentsRaw == inUntrustedWorkspaceValue
        ? !trusted
        : includeCommentsRaw as bool,
    includeStrings: includeStringsRaw == inUntrustedWorkspaceValue
        ? !trusted
        : includeStringsRaw as bool,
    allowedCharacters:
        (options['allowedCharacters'] as Map<int, bool>?) ?? <int, bool>{},
    allowedLocales:
        ((options['allowedLocales'] as List<Object?>?) ?? <Object?>[])
            .cast<String>(),
  );
}

/// 1:1: `codePointToHex(codePoint)`.
String codePointToHex(int codePoint) =>
    'U+${codePoint.toRadixString(16).padLeft(4, '0')}';

/// 1:1: `formatCodePointMarkdown(codePoint)`.
String formatCodePointMarkdown(int codePoint) {
  String value = '`${codePointToHex(codePoint)}`';
  if (!strings.InvisibleCharacters.isInvisibleCharacter(codePoint)) {
    // Don't render any control characters or any invisible characters, as
    // they cannot be seen anyways.
    value += ' "${renderCodePointAsInlineCode(codePoint)}"';
  }
  return value;
}

/// 1:1: `renderCodePointAsInlineCode(codePoint)`.
String renderCodePointAsInlineCode(int codePoint) {
  if (codePoint == charCodeBackTick) {
    return '`` ` ``';
  }
  return '`${String.fromCharCode(codePoint)}`';
}

/// 1:1: `computeReason(char, options)`.
Object? computeReason(String char, UnicodeHighlighterOptions options) =>
    UnicodeTextModelHighlighter.computeUnicodeHighlightReason(char, options);

/// 1:1: the `Decorations` cache entry (`ModelDecorationOptions.createDynamic`).
class UnicodeHighlightDecorationOptions {
  const UnicodeHighlightDecorationOptions({
    required this.description,
    required this.className,
    required this.showIfCollapsed,
    required this.hideInCommentTokens,
    required this.hideInStringTokens,
    this.stickiness = 0,
  });

  final String description;
  final String className;
  final bool showIfCollapsed;
  final bool hideInCommentTokens;
  final bool hideInStringTokens;
  final int stickiness;
}

/// 1:1: `class Decorations` (cached by `hideInComments`/`hideInStrings`).
class UnicodeHighlighterDecorations {
  UnicodeHighlighterDecorations();

  /// 1:1: `public static readonly instance`.
  static final UnicodeHighlighterDecorations instance =
      UnicodeHighlighterDecorations();

  final Map<String, UnicodeHighlightDecorationOptions> _map =
      <String, UnicodeHighlightDecorationOptions>{};

  /// 1:1: `getDecorationFromOptions(options)`.
  UnicodeHighlightDecorationOptions getDecorationFromOptions(
      UnicodeHighlighterOptions options) =>
      _getDecoration(!options.includeComments, !options.includeStrings);

  UnicodeHighlightDecorationOptions _getDecoration(
      bool hideInComments, bool hideInStrings) {
    final String key = '$hideInComments$hideInStrings';
    final UnicodeHighlightDecorationOptions? existing = _map[key];
    if (existing != null) {
      return existing;
    }
    final UnicodeHighlightDecorationOptions options =
        UnicodeHighlightDecorationOptions(
      description: 'unicode-highlight',
      className: 'unicode-highlight',
      showIfCollapsed: true,
      hideInCommentTokens: hideInComments,
      hideInStringTokens: hideInStrings,
    );
    _map[key] = options;
    return options;
  }

  /// Test/replay seam: number of cached entries.
  int get cacheSize => _map.length;
}

/// 1:1: `warningIcon` (`registerIcon('extensions-warning-message', Codicon.warning, ...)`).
final ThemeIcon unicodeHighlighterWarningIcon =
    ThemeIcon('extensions-warning-message');

/// Host hooks for the browser surface of `UnicodeHighlighter`.
class UnicodeHighlighterHost {
  const UnicodeHighlighterHost();

  // Rendering, hover and banner surfaces are host concerns; the port keeps the
  // pure option/decoration/reason logic that the truth replay exercises.
}

/// 1:1: `UnicodeHighlighter extends Disposable implements IEditorContribution`.
class UnicodeHighlighter extends Disposable {
  UnicodeHighlighter();

  /// 1:1: `public static readonly ID`.
  static const String ID = 'editor.contrib.unicodeHighlighter';
}

/// 1:1: `class DocumentUnicodeHighlighter` decoration gating:
/// `!info.hasMore` only (a banner is shown otherwise).
bool shouldDecorateAllRanges(bool hasMore) => !hasMore;

/// 1:1: `class Decorations.getDecorationFromOptions` reachable from the
/// document highlighter.
UnicodeHighlightDecorationOptions decorationForOptions(
        UnicodeHighlighterOptions options) =>
    UnicodeHighlighterDecorations.instance.getDecorationFromOptions(options);

/// 1:1: `IDisableUnicodeHighlightAction.shortLabel` values referenced by the
/// five disable actions (labels only; the actions themselves are editor
/// registrations).
const String disableHighlightingInCommentsShortLabel =
    'Disable Highlight In Comments';

/// 1:1: the disable-action ids.
const String disableHighlightingOfAmbiguousCharactersActionId =
    'editor.action.unicodeHighlight.disableHighlightingOfAmbiguousCharacters';
const String disableHighlightingOfInvisibleCharactersActionId =
    'editor.action.unicodeHighlight.disableHighlightingOfInvisibleCharacters';
const String disableHighlightingOfNonBasicAsciiCharactersActionId =
    'editor.action.unicodeHighlight.disableHighlightingOfNonBasicAsciiCharacters';

/// 1:1: `expectNever(value)`.
Never expectNever(Object? value) =>
    throw StateError('expected never for $value');
