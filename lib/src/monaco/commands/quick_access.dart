// Quick access provider registry and provider-level help.
//
// Port of the provider registry half of
// `src/vs/platform/quickinput/common/quickAccess.ts` (`QuickAccessRegistry`)
// plus the providers registered by Monaco standalone:
//
//  * `standaloneCommandsQuickAccess.ts`   prefix `>`  ("Show And Run Commands",
//    commandId `editor.action.quickCommand`, F1)
//  * `standaloneHelpQuickAccess.ts`       default provider (prefix ``) whose
//    help entry is "Show all Quick Access Providers"; the `?` typed into the
//    command palette selects this default provider
//  * `standaloneGotoLineQuickAccess.ts`   prefixes `:`  ("Go to Line/Column...",
//    commandId `editor.action.gotoLine`) and `::` ("Go to Offset...",
//    commandId `editor.action.gotoOffset`)
//  * `standaloneGotoSymbolQuickAccess.ts` prefix `@`  ("Go to Symbol...",
//    commandId `editor.action.quickOutline`; `@:` is "Go to Symbol by
//    Category...")
//
// plus one workbench contribution the mounted `SemiCodeEditor` wires in
// addition to the standalone set (see [symbolsQuickAccessProvider]):
//
//  * `workbench/contrib/search/browser/searchQuickAccess.contribution.ts`
//    prefix `#` ("Go to Symbol in Workspace", commandId
//    `workbench.action.showAllSymbols`, context key `inWorkspaceSymbolsPicker`)
//
// `HelpQuickAccessProvider` (`src/vs/platform/quickinput/browser/helpQuickAccess.ts`)
// lists the registered providers sorted by prefix, flattened over their
// `helpEntries`, with `label = helpEntry.prefix || provider.prefix || '…'`,
// `description = helpEntry.description` and the keybinding looked up by
// `helpEntry.commandId`. Accepting a pick reopens that provider
// (`quickAccess.show(item.prefix, { preserveValue: true })`). This file keeps
// exactly that resolution/ordering so quick help can render providers instead
// of commands.
//
// Port adaptations (documented, not silent):
//  * `@:` (symbols by category) is not registered because the editor has no
//    category symbol mode. Upstream reaches it through the `@` provider's
//    `filterValue` (`value.substring(GOTO_SYMBOL_PREFIX.length)`, so a `:`
//    leading the remainder selects "Go to Symbol by Category..."); the port's
//    symbol picker resolves the kind filter from `:query` instead
//    (`semi_code_editor.dart` `_visibleSymbols`), so the category provider has
//    no separate descriptor (documented deviation).
//  * The `@` provider is gated by `when` (`editorHasDocumentSymbolProvider`)
//    because the port's symbol picker needs a mounted `DocumentSymbolService`;
//    upstream standalone registers it unconditionally.
//  * Provider implementations themselves live in `SemiCodeEditor` (the widget
//    owns the overlays); the registry only resolves prefixes/help entries.
//  * Help picks are ordered by `localeCompare` ported to pure Dart
//    ([localeCompare]): `HelpQuickAccessProvider.getQuickAccessProviders` sorts
//    with `.sort((a, b) => a.prefix.localeCompare(b.prefix))`. Dart has no
//    `String.localeCompare`/ICU collation in the SDK and this package cannot
//    take an `intl` dependency (pure Dart, zero Flutter/package deps), so the
//    collator below implements the subset of the default (en-US) ICU order the
//    registered prefixes actually need — see [localeCompare] for the exact
//    rules and for where it knowingly diverges from ICU.
//
// Pure Dart: no Flutter dependency.

import 'context_key_service.dart';

/// Upstream `workbench.commandPalette.preserveInput` setting key
/// (`workbench/browser/workbench.contribution.ts`: type boolean, default
/// false).
const String commandPalettePreserveInputKey =
    'workbench.commandPalette.preserveInput';

/// Short port alias accepted alongside [commandPalettePreserveInputKey].
const String shortCommandPalettePreserveInputKey =
    'commandPalette.preserveInput';

/// Resolves the workbench command palette's `preserveInput` switch from the
/// configuration values carried in `MonacoEditorOptions.extraOptions`.
///
/// Upstream `CommandsQuickAccessProvider.defaultFilterValue`
/// (`workbench/contrib/quickaccess/browser/commandsQuickAccess.ts`) returns
/// `DefaultQuickAccessFilterValue.LAST` when `workbench.commandPalette.
/// preserveInput` is true and `undefined` otherwise. `QuickAccessController`
/// then restores `lastAcceptedPickerValues.get(descriptor)` when the provider
/// opens with its exact prefix (and the showing did not pass
/// `preserveValue: true`). The standalone editor has no configuration service,
/// so the port reads the same workbench key from
/// `MonacoEditorOptions.extraOptions` (the seam `experimental.
/// suggestCommands` already uses); the short `commandPalette.preserveInput`
/// alias is accepted too. Returns null when no boolean key is configured.
bool? configuredPreserveInput(Map<String, Object?> extraOptions) {
  for (final String key in const <String>[
    shortCommandPalettePreserveInputKey,
    commandPalettePreserveInputKey,
  ]) {
    final Object? value = extraOptions[key];
    if (value is bool) return value;
  }
  return null;
}

/// Upstream `workbench.quickOpen.preserveInput` setting key
/// (`workbench/browser/workbench.contribution.ts`: type boolean, default
/// false). It is the Quick Open (default provider, prefix `''`) counterpart of
/// [commandPalettePreserveInputKey]: upstream `AnythingQuickAccessProvider`
/// (`workbench/contrib/search/browser/anythingQuickAccess.ts`) returns
/// `DefaultQuickAccessFilterValue.LAST` from its `defaultFilterValue` when
/// `IWorkbenchQuickAccessConfiguration.workbench.quickOpen.preserveInput` is
/// true (`configuration` reads `configurationService.getValue().workbench?.
/// quickOpen`), and `QuickAccessController` then restores
/// `lastAcceptedPickerValues.get(descriptor)` for the default provider. The
/// command provider's LAST gate stays `workbench.commandPalette.preserveInput`;
/// the two settings are independent. Goto line/offset, help and goto symbol
/// providers expose no `defaultFilterValue`, so neither switch affects them.
const String quickOpenPreserveInputKey = 'workbench.quickOpen.preserveInput';

/// Short port alias accepted alongside [quickOpenPreserveInputKey].
const String shortQuickOpenPreserveInputKey = 'quickOpen.preserveInput';

/// Resolves the workbench Quick Open `preserveInput` switch from the
/// configuration values carried in `MonacoEditorOptions.extraOptions`.
///
/// Mirrors [configuredPreserveInput] for the separate Quick Open setting
/// (`workbench.quickOpen.preserveInput`, default false). Returns null when no
/// boolean key is configured; a non-bool short alias falls through to the full
/// upstream key.
bool? configuredQuickOpenPreserveInput(Map<String, Object?> extraOptions) {
  for (final String key in const <String>[
    shortQuickOpenPreserveInputKey,
    quickOpenPreserveInputKey,
  ]) {
    final Object? value = extraOptions[key];
    if (value is bool) return value;
  }
  return null;
}

/// `String.prototype.localeCompare` (`a.localeCompare(b) < 0` ⇒ `a` first),
/// ported to pure Dart because the SDK has no locale collation and this
/// package deliberately has no `intl` dependency.
///
/// Upstream call sites (see the file header) are
/// `helpQuickAccess.ts`'s
/// `.sort((providerA, providerB) => providerA.prefix.localeCompare(providerB.prefix))`,
/// `commandsQuickAccess.ts`'s `label.localeCompare(label)` ties and
/// `gotoSymbolQuickAccess.ts`'s `kindA.localeCompare(kindB)`.
///
/// The collation table below was read off the ICU (Node/V8) default collation
/// for the default locale, which is what `localeCompare` without a locales
/// argument uses. Its rules that matter for these call sites:
///  * **variables before regulars**: space and punctuation/symbols sort before
///    digits, which sort before Latin letters (code-unit order would put `@`
///    (U+0040) and `_` (U+005F) before `a`, but `…` (U+2026) after `z`);
///  * the variable order itself is ICU's, e.g.
///    `' ' < '-' < '–' < '—' < ',' < ';' < ':' < '!' < '?' < '.' < '…' <
///    "'" < '"' < '(' < ')' < '[' < ']' < '{' < '}' < '@' < '*' < '/' < '&' <
///    '#' < '%' < '`' < '^' < '+' < '<' < '=' < '>' < '|' < '~' < '$'`
///    (verified against `localeCompare`, so `'>' < '@'` — the reverse of the
///    code-unit order the port used before);
///  * **case is tertiary**: `'a' < 'B'`, and a case-only difference decides
///    only after the case-insensitive comparison ties, lowercase first;
///  * **accented Latin letters** share the base letter's primary weight and
///    sort right after it (`'a' < 'á' < 'b'`, `'Á' < 'z'`), instead of by
///    code unit (`'Á'` U+00C1 would land after `z`);
///  * **digits** sort numerically as digit runs (`'9' < '10'`).
///
/// Known deviations from ICU (documented rather than silent):
///  * a single implicit locale (the default/root collation) is implemented, so
///    host locales that reorder letters (`sv-SE`: `'ä'` after `'z'`; `cs-CZ`,
///    `tr-TR` dotted-i) are not reproduced;
///  * Han/Hiragana/Katakana (and other scripts) fall into one "other" bucket
///    ordered by code unit rather than by pinyin (Han) or kana (Japanese);
///  * combining marks are not re-ordered: decomposed (NFD) input compares by
///    its code points; no call site compares decomposed text;
///  * contractions and expansions (`'ch'` in `cs-CZ`, `'ß'` ↔ `'ss'`) are not
///    modelled;
///  * when all levels tie, the raw code-unit order breaks the tie
///    deterministically, where ICU would return `0` and keep the input order.
int localeCompare(String a, String b) {
  final List<int> pa = _primaryKeys(a);
  final List<int> pb = _primaryKeys(b);
  final int n = pa.length < pb.length ? pa.length : pb.length;
  for (int i = 0; i < n; i++) {
    if (pa[i] != pb[i]) return pa[i] < pb[i] ? -1 : 1;
  }
  if (pa.length != pb.length) return pa.length < pb.length ? -1 : 1;
  final int byCase = _compareCase(a, b);
  if (byCase != 0) return byCase;
  return a.compareTo(b);
}

/// Primary weights of [value]: one per character (accent as a secondary rank
/// right after the base letter, like ICU's accent-after-base).
List<int> _primaryKeys(String value) {
  final List<int> keys = <int>[];
  final String lower = value.toLowerCase();
  for (int i = 0; i < lower.length; i++) {
    final int unit = lower.codeUnitAt(i);
    final int base = _foldAccent(unit);
    keys
      ..add(_primaryWeight(base))
      ..add(base == unit ? 0 : 1);
  }
  return keys;
}

/// ICU primary weight for a (case- and accent-folded) [unit].
///
/// The four ICU classes form disjoint weight bands:
/// `space/punctuation/symbol` (variables) < `digit` < `latin letter` < other.
int _primaryWeight(int unit) {
  if (unit >= 0x61 && unit <= 0x7a) {
    return _letterBand + (unit - 0x61);
  }
  if (unit >= 0x30 && unit <= 0x39) {
    return _digitBand + (unit - 0x30);
  }
  final int variable = _variableTable.indexOf(unit);
  if (variable >= 0) return _variableBand + variable;
  // Everything else keeps its relative code-unit order after the Latin
  // letters (CJK, Greek, Cyrillic, ...).
  return _otherBand + unit;
}

const int _variableBand = 0;

/// The ICU variable (space/punctuation/symbol) order, from `localeCompare`.
const List<int> _variableTable = <int>[
  0x20,
  0x5f,
  0x2d,
  0x2013,
  0x2014,
  0x2c,
  0x3b,
  0x3a,
  0x21,
  0xa1,
  0x3f,
  0xbf,
  0x2e,
  0x2026,
  0xb7,
  0x27,
  0x22,
  0xab,
  0xbb,
  0x28,
  0x29,
  0x5b,
  0x5d,
  0x7b,
  0x7d,
  0xa7,
  0xb6,
  0x40,
  0x2a,
  0x2f,
  0x5c,
  0x26,
  0x23,
  0x25,
  0x60,
  0x5e,
  0xb0,
  0x2b,
  0xb1,
  0xf7,
  0xd7,
  0x3c,
  0x3d,
  0x3e,
  0x7c,
  0x7e,
  0x24,
  0xa3,
  0xa5,
  0x20ac,
];

/// Weight of the first digit (`'0'`).
const int _digitBand = 0x100;

/// Weight of the first letter (`'a'`).
const int _letterBand = 0x200;

/// Weight of the first "other" character (`U+0080` and up).
const int _otherBand = 0x4000;

/// Folds Latin-1 / Latin Extended-A lowercase letters to their ASCII base, so
/// accented letters share the base letter's primary weight. Other units are
/// returned unchanged.
int _foldAccent(int unit) {
  const Map<int, int> fold = <int, int>{
    0xe0: 0x61,
    0xe1: 0x61,
    0xe2: 0x61,
    0xe3: 0x61,
    0xe4: 0x61,
    0xe5: 0x61,
    0x101: 0x61,
    0x103: 0x61,
    0x105: 0x61,
    0x1e3: 0x61,
    0xe7: 0x63,
    0x107: 0x63,
    0x109: 0x63,
    0x10b: 0x63,
    0x10d: 0x63,
    0xf0: 0x64,
    0x10f: 0x64,
    0x11: 0x64,
    0xe8: 0x65,
    0xe9: 0x65,
    0xea: 0x65,
    0xeb: 0x65,
    0x113: 0x65,
    0x115: 0x65,
    0x117: 0x65,
    0x119: 0x65,
    0x11b: 0x65,
    0x11d: 0x67,
    0x11f: 0x67,
    0x121: 0x67,
    0x123: 0x67,
    0x125: 0x68,
    0x127: 0x68,
    0xec: 0x69,
    0xed: 0x69,
    0xee: 0x69,
    0xef: 0x69,
    0x12b: 0x69,
    0x12d: 0x69,
    0x12f: 0x69,
    0x131: 0x69,
    0x135: 0x6a,
    0x137: 0x6a,
    0x138: 0x6b,
    0x13a: 0x6c,
    0x13c: 0x6c,
    0x13e: 0x6c,
    0x140: 0x6c,
    0x142: 0x6c,
    0xf1: 0x6e,
    0x144: 0x6e,
    0x146: 0x6e,
    0x148: 0x6e,
    0x149: 0x6e,
    0xf2: 0x6f,
    0xf3: 0x6f,
    0xf4: 0x6f,
    0xf5: 0x6f,
    0xf6: 0x6f,
    0xf8: 0x6f,
    0x14d: 0x6f,
    0x14f: 0x6f,
    0x151: 0x6f,
    0x155: 0x72,
    0x157: 0x72,
    0x159: 0x73,
    0x15b: 0x73,
    0x15d: 0x73,
    0x15f: 0x73,
    0x161: 0x73,
    0x17f: 0x73,
    0x163: 0x74,
    0x165: 0x74,
    0x167: 0x74,
    0xf9: 0x75,
    0xfa: 0x75,
    0xfb: 0x75,
    0xfc: 0x75,
    0x169: 0x75,
    0x16b: 0x75,
    0x16d: 0x75,
    0x16f: 0x75,
    0x171: 0x75,
    0x173: 0x75,
    0x175: 0x77,
    0x177: 0x77,
    0xfd: 0x79,
    0xff: 0x79,
    0x179: 0x79,
    0x17b: 0x79,
    0x17d: 0x79,
  };
  return fold[unit] ?? unit;
}

/// Case tie-break, ICU tertiary order: lowercase before uppercase.
int _compareCase(String a, String b) {
  final int n = a.length < b.length ? a.length : b.length;
  for (int i = 0; i < n; i++) {
    final String ca = a[i];
    final String cb = b[i];
    if (ca == cb) continue;
    if (ca.toLowerCase() != cb.toLowerCase()) continue;
    final bool aUpper = ca != ca.toLowerCase();
    final bool bUpper = cb != cb.toLowerCase();
    if (aUpper == bUpper) continue;
    return aUpper ? 1 : -1;
  }
  return 0;
}

/// Port context key gating the `#` provider (see [symbolsQuickAccessProvider]).
///
/// Upstream has no such key: the workbench registers `SymbolsQuickAccess
/// Provider` unconditionally. The port's `#` picker needs a mounted
/// `WorkspaceSymbolService` with at least one registered provider — any
/// language, like upstream's selector-less registry — so the mounted editor
/// publishes this key and the descriptor, the command palette row and the
/// `CtrlCmd+T` rule all read it (the same shape of adaptation the `@`
/// descriptor makes with `editorHasDocumentSymbolProvider`).
const String hasWorkspaceSymbolProviderKey = 'hasWorkspaceSymbolProvider';

/// `workbench.action.showAllSymbols` (`searchActionsSymbol.ts:17`
/// `ShowAllSymbolsAction.ID`, `search/common/constants.ts:32`).
const String showAllSymbolsCommandId = 'workbench.action.showAllSymbols';

/// `workbench/contrib/search/browser/searchQuickAccess.contribution.ts:29-36`:
/// the `SymbolsQuickAccessProvider` registration — prefix `#`
/// (`SymbolsQuickAccessProvider.PREFIX`), placeholder
/// `symbolsQuickAccessPlaceholder` ("Type the name of a symbol to open."),
/// context key `inWorkspaceSymbolsPicker` (`SymbolsQuickAccessProvider
/// .contextKey`) and the help entry `symbolsQuickAccess` ("Go to Symbol in
/// Workspace", `commandId: 'workbench.action.showAllSymbols'`).
///
/// This is a workbench contribution, not a Monaco standalone provider: the
/// standalone set ([QuickAccessRegistry.standaloneQuickAccessProviders])
/// stays what `standalone*.ts` registers and the mounted editor resolves
/// through [QuickAccessRegistry.standaloneWithWorkbench]. The provider model
/// is `editor_view/symbols_quick_access.dart` (`SymbolsQuickAccessProvider`
/// re-exports the same strings); only the descriptor lives here. The picker
/// publishes `inWorkspaceSymbolsPicker` while it is visible (upstream
/// `picker.contextKey = descriptor?.contextKey`).
const QuickAccessProviderDescriptor symbolsQuickAccessProvider =
    QuickAccessProviderDescriptor(
      prefix: '#',
      placeholder: '键入要打开的符号的名称。',
      when: hasWorkspaceSymbolProviderKey,
      helpEntries: <QuickAccessProviderHelp>[
        QuickAccessProviderHelp(
          description: '转到工作区中的符号…',
          commandId: showAllSymbolsCommandId,
        ),
      ],
    );

/// One `helpEntries` element of a provider descriptor.
///
/// Mirrors upstream `IQuickAccessProviderHelp`: the prefix to display (defaults
/// to the provider prefix), the description shown in the help picker/build-in
/// entries and the command that opens the provider.
class QuickAccessProviderHelp {
  const QuickAccessProviderHelp({
    required this.description,
    this.prefix,
    this.commandId,
  });

  final String description;
  final String? prefix;
  final String? commandId;

  String labelFor(String providerPrefix) => prefix ?? providerPrefix;
}

/// Descriptor of one quick access provider.
///
/// Mirrors upstream `IQuickAccessProviderDescriptor` (without the ctor: the
/// widget supplies the overlay implementation).
class QuickAccessProviderDescriptor {
  const QuickAccessProviderDescriptor({
    required this.prefix,
    required this.helpEntries,
    this.when,
    this.placeholder,
  });

  /// Prefix typed into quick input; `''` registers the default provider.
  final String prefix;

  final List<QuickAccessProviderHelp> helpEntries;

  /// Monaco-style `when` expression; null means always registered.
  final String? when;

  /// Placeholder for the input box, mirroring upstream `placeholder`.
  final String? placeholder;
}

/// One row of the `?` help picker.
class QuickAccessHelpPick {
  const QuickAccessHelpPick({
    required this.prefix,
    required this.label,
    required this.description,
    this.commandId,
  });

  /// Provider prefix to open when this pick is accepted.
  final String prefix;

  /// Displayed label: the prefix, or `…` for the default provider.
  final String label;

  final String description;

  /// Command id whose keybinding is shown beside the entry, if any.
  final String? commandId;
}

/// Registry that resolves providers by prefix and lists them for `?` help.
class QuickAccessRegistry {
  QuickAccessRegistry();

  QuickAccessRegistry._builtIn([
    List<QuickAccessProviderDescriptor> extra =
        const <QuickAccessProviderDescriptor>[],
  ]) {
    for (final QuickAccessProviderDescriptor descriptor
        in <QuickAccessProviderDescriptor>[
          ...standaloneQuickAccessProviders,
          ...extra,
        ]) {
      register(descriptor);
    }
  }

  /// The provider set registered by Monaco standalone (see file header).
  static final QuickAccessRegistry standalone = QuickAccessRegistry._builtIn();

  /// The standalone set plus the workbench `#` provider the mounted editor
  /// wires ([symbolsQuickAccessProvider]). `SemiCodeEditor` resolves typed
  /// prefixes and lists the `?` help rows through this registry; the `#`
  /// descriptor's `when` still hides it without a workspace symbol provider.
  static final QuickAccessRegistry standaloneWithWorkbench =
      QuickAccessRegistry._builtIn(const <QuickAccessProviderDescriptor>[
        symbolsQuickAccessProvider,
      ]);

  final List<QuickAccessProviderDescriptor> _providers =
      <QuickAccessProviderDescriptor>[];
  QuickAccessProviderDescriptor? _defaultProvider;

  /// Registers [descriptor]; `prefix == ''` replaces the default provider.
  ///
  /// Providers are re-sorted by decreasing prefix length so the longest prefix
  /// wins (`>` vs `?:` style overlaps), matching upstream `registerQuickAccess
  /// Provider`.
  void register(QuickAccessProviderDescriptor descriptor) {
    if (descriptor.prefix.isEmpty) {
      _defaultProvider = descriptor;
      return;
    }
    _providers.add(descriptor);
    _providers.sort(
      (QuickAccessProviderDescriptor a, QuickAccessProviderDescriptor b) =>
          b.prefix.length.compareTo(a.prefix.length),
    );
  }

  /// Removes a previously registered provider.
  void unregister(QuickAccessProviderDescriptor descriptor) {
    if (descriptor.prefix.isEmpty) {
      if (_defaultProvider == descriptor) _defaultProvider = null;
      return;
    }
    _providers.remove(descriptor);
  }

  bool get hasDefaultProvider => _defaultProvider != null;

  /// Registered providers (default provider first), filtered by [context].
  ///
  /// Mirrors upstream `getQuickAccessProviders`.
  List<QuickAccessProviderDescriptor> providers([ContextKeyService? context]) {
    final List<QuickAccessProviderDescriptor> all =
        <QuickAccessProviderDescriptor>[?_defaultProvider, ..._providers];
    return <QuickAccessProviderDescriptor>[
      for (final QuickAccessProviderDescriptor descriptor in all)
        if (_whenMatches(descriptor, context)) descriptor,
    ];
  }

  /// Provider whose prefix matches [value], or the default provider.
  ///
  /// Mirrors upstream `getQuickAccessProvider`: a non-empty value resolves any
  /// provider that the value starts with (longest prefix first); empty values
  /// fall back to the default provider.
  QuickAccessProviderDescriptor? providerForValue(
    String value, [
    ContextKeyService? context,
  ]) {
    if (value.isNotEmpty) {
      for (final QuickAccessProviderDescriptor descriptor in _providers) {
        if (value.startsWith(descriptor.prefix) &&
            _whenMatches(descriptor, context)) {
          return descriptor;
        }
      }
    }
    final QuickAccessProviderDescriptor? defaultProvider = _defaultProvider;
    if (defaultProvider != null && _whenMatches(defaultProvider, context)) {
      return defaultProvider;
    }
    return null;
  }

  /// Rows of the `?` help picker.
  ///
  /// Providers are sorted by prefix with `localeCompare` ([localeCompare]) and
  /// flattened over their help entries; `label` is the help entry prefix, the
  /// provider prefix or `…` for the default provider. Upstream:
  /// `.sort((providerA, providerB) => providerA.prefix.localeCompare(providerB.prefix))`
  /// (`helpQuickAccess.ts` `getQuickAccessProviders`).
  List<QuickAccessHelpPick> helpPicks([ContextKeyService? context]) {
    final List<QuickAccessProviderDescriptor> sorted =
        <QuickAccessProviderDescriptor>[
          for (final QuickAccessProviderDescriptor descriptor in providers(
            context,
          ))
            descriptor,
        ];
    sorted.sort(
      (QuickAccessProviderDescriptor a, QuickAccessProviderDescriptor b) =>
          localeCompare(a.prefix, b.prefix),
    );
    final List<QuickAccessHelpPick> picks = <QuickAccessHelpPick>[];
    for (final QuickAccessProviderDescriptor descriptor in sorted) {
      for (final QuickAccessProviderHelp help in descriptor.helpEntries) {
        final String prefix = help.labelFor(descriptor.prefix);
        picks.add(
          QuickAccessHelpPick(
            prefix: prefix,
            label: prefix.isEmpty ? '\u2026' /* ... */ : prefix,
            description: help.description,
            commandId: help.commandId,
          ),
        );
      }
    }
    return picks;
  }

  /// Providers registered by Monaco standalone that this port implements.
  static const List<QuickAccessProviderDescriptor>
  standaloneQuickAccessProviders = <QuickAccessProviderDescriptor>[
    // `standaloneHelpQuickAccess.ts`: default provider whose single help entry
    // is "Show all Quick Access Providers". The `?` typed into the command
    // palette selects it (`'?'.startsWith('')` -> default provider).
    QuickAccessProviderDescriptor(
      prefix: '',
      helpEntries: <QuickAccessProviderHelp>[
        QuickAccessProviderHelp(description: '显示所有快速访问提供器'),
      ],
    ),
    // `standaloneGotoLineQuickAccess.ts`: prefix `:`, `GoToLineAction.ID`.
    QuickAccessProviderDescriptor(
      prefix: ':',
      helpEntries: <QuickAccessProviderHelp>[
        QuickAccessProviderHelp(
          description: '转到行/列…',
          commandId: 'editor.action.gotoLine',
        ),
      ],
    ),
    // `standaloneGotoLineQuickAccess.ts`: the same provider is registered a
    // second time for `GO_TO_OFFSET_PREFIX` (`::`), help entry
    // `GoToLineNLS.gotoOffsetActionLabel` and `GotoOffsetAction.ID`.
    QuickAccessProviderDescriptor(
      prefix: '::',
      helpEntries: <QuickAccessProviderHelp>[
        QuickAccessProviderHelp(
          description: '转到偏移…',
          commandId: 'editor.action.gotoOffset',
        ),
      ],
    ),
    // `standaloneGotoSymbolQuickAccess.ts`: prefix `@`, `GotoSymbolAction.ID`.
    QuickAccessProviderDescriptor(
      prefix: '@',
      when: 'editorHasDocumentSymbolProvider',
      helpEntries: <QuickAccessProviderHelp>[
        QuickAccessProviderHelp(
          description: '转到符号…',
          commandId: 'editor.action.quickOutline',
        ),
      ],
    ),
    // `standaloneCommandsQuickAccess.ts`: `StandaloneCommandsQuickAccess
    // Provider.PREFIX`, help entry `QuickCommandNLS.quickCommandHelp`.
    QuickAccessProviderDescriptor(
      prefix: '>',
      helpEntries: <QuickAccessProviderHelp>[
        QuickAccessProviderHelp(
          description: '显示并运行命令',
          commandId: 'editor.action.quickCommand',
        ),
      ],
    ),
  ];

  static bool _whenMatches(
    QuickAccessProviderDescriptor descriptor,
    ContextKeyService? context,
  ) {
    final String? when = descriptor.when;
    if (when == null || when.trim().isEmpty) return true;
    final ContextKeyService effective = context ?? ContextKeyService();
    try {
      return effective.evaluate(when);
    } on FormatException {
      return false;
    }
  }
}

// ---------------------------------------------------------------------------
// `QuickAccessController` state (`platform/quickinput/browser/quickAccess.ts`)
// ---------------------------------------------------------------------------

/// Upstream `DefaultQuickAccessFilterValue` (`platform/quickinput/common/
/// quickAccess.ts`), the subset `QuickAccessController.doShowOrPick` acts on.
///
/// [preserve] keeps the value passed to `show`; [last] restores
/// `lastAcceptedPickerValues.get(descriptor)`. A provider that defines no
/// `defaultFilterValue` behaves like [preserve] in `doShowOrPick` (upstream
/// leaves the value untouched). The standalone providers registered in this
/// file use [last] only through their settings: the command provider when
/// `workbench.commandPalette.preserveInput` is true
/// (`workbench/contrib/quickaccess/browser/commandsQuickAccess.ts:59-65`) and the port's default-prefix/help stand-in
/// when `workbench.quickOpen.preserveInput` is true (the upstream setting is
/// on `AnythingQuickAccessProvider`, `anythingQuickAccess.ts:124-130,231-239`;
/// `HelpQuickAccessProvider` defines no `defaultFilterValue`).
enum QuickAccessDefaultFilterValue { preserve, last }

/// Result of resolving one `QuickAccessController.show()` call
/// (`doShowOrPick`) into the port's filter-text coordinates.
class QuickAccessShowResolution {
  const QuickAccessShowResolution({
    required this.reusesVisiblePicker,
    required this.value,
    required this.selectionStart,
    required this.selectionEnd,
  });

  /// `true` when upstream `doShowOrPick` returns early because the visible
  /// picker already belongs to the same provider descriptor: the picker is
  /// not re-created, and only its value (when a more specific value was
  /// passed without `preserveValue`) and selection are adjusted.
  final bool reusesVisiblePicker;

  /// Filter text the picker holds after the call.
  ///
  /// The port's overlays keep the provider prefix outside the editable filter
  /// text (`>` for the command provider, `?` for help, `@` for symbols, the
  /// single `:` for go-to-line); `::` is the exception, because the offset
  /// text keeps the double prefix.
  final String value;

  /// Upstream `adjustValueSelection`: without `preserveValue` the prefix is
  /// left unselected (`[descriptor.prefix.length, picker.value.length]`), so
  /// in port filter-text coordinates the whole filter is selected; with
  /// `preserveValue` the cursor is placed at the end. A caller whose filter
  /// text still contains the provider prefix (`::` offset mode) can add the
  /// prefix length to both offsets.
  final int selectionStart;
  final int selectionEnd;
}

/// Applies `QuickAccessController.doShowOrPick`'s value and selection rules
/// (`src/vs/platform/quickinput/browser/quickAccess.ts:56-146`).
///
/// The parameter names describe the port's providers:
///  * [provider] is the provider key the `show()` resolves to (`>` command,
///    `?` default-prefix/help, `:` go-to-line, `::` go-to-offset, `@` symbols).
///  * [visibleProvider] is the provider whose picker is currently visible, or
///    `null` when there is none — **including while an accepted item's handler
///    runs**: `PickerQuickAccessProvider` hides the picker before calling
///    `item.accept()` (`pickerQuickAccess.ts:339-362`), and the hide clears
///    `visibleQuickAccess` synchronously (`quickInput.ts:366-378`,
///    `quickInputController.ts:911-951`). Upstream `show('>')` from the
///    accepted `editor.action.quickCommand` row therefore takes the fresh
///    picker path, not the same-provider early return.
///  * [requestedValue] is the filter text passed to `show()`; `null` or `''`
///    means the call passed only the provider prefix (`show('>')`,
///    `show(':')`). On the same-provider path upstream only rewrites the
///    value when it is "more specific than the prefix":
///    `if (value !== descriptor.prefix && !options?.preserveValue)
///    visibleQuickAccess.picker.value = value`.
///  * [carriedValue] is the filter text for [provider] produced by the
///    cross-provider rewrite from a visible *other* provider's remainder
///    (the port computes it in `_crossProviderCarry`). It beats the
///    `defaultFilterValue` restore.
///  * [lastAcceptedValue] is the remembered filter text for [provider]
///    ([QuickAccessMemory]); only read when [defaultFilterValue] is
///    [QuickAccessDefaultFilterValue.last].
///
/// The rewrite rules below deliberately ignore the visible picker when a
/// fresh picker is created with `preserveValue: true` (help rows and typed
/// prefix switches pass `{ preserveValue: true }` upstream): no carry and no
/// LAST restore.
QuickAccessShowResolution resolveQuickAccessShow({
  required String provider,
  String? visibleProvider,
  String visibleValue = '',
  String? requestedValue,
  String? carriedValue,
  bool preserveValue = false,
  QuickAccessDefaultFilterValue? defaultFilterValue,
  String? lastAcceptedValue,
}) {
  final bool sameProvider =
      visibleProvider != null && visibleProvider == provider;
  if (sameProvider) {
    // Upstream early return: `show('>')` while the command picker is open
    // passes the provider prefix itself (`value === descriptor.prefix`), so
    // the typed value stays. `preserveValue: true` also never rewrites.
    final bool rewrite =
        requestedValue != null &&
        requestedValue.isNotEmpty &&
        !preserveValue;
    final String value = rewrite ? requestedValue : visibleValue;
    return QuickAccessShowResolution(
      reusesVisiblePicker: true,
      value: value,
      selectionStart: preserveValue ? value.length : 0,
      selectionEnd: value.length,
    );
  }

  String value = requestedValue ?? '';
  if (!preserveValue) {
    // Upstream rewrite rules, in order:
    //  1. a visible picker of a different provider with a non-empty value
    //     remainder is re-prefixed for the requested provider (beats LAST);
    //  2. otherwise `defaultFilterValue == LAST` restores the last accepted
    //     value for this descriptor (undefined leaves `value` as passed);
    //  3. otherwise the value passed to `show()` is kept.
    if (visibleProvider != null &&
        visibleProvider != provider &&
        carriedValue != null &&
        carriedValue.isNotEmpty) {
      value = carriedValue;
    } else if (defaultFilterValue == QuickAccessDefaultFilterValue.last &&
        lastAcceptedValue != null) {
      value = lastAcceptedValue;
    }
  }
  return QuickAccessShowResolution(
    reusesVisiblePicker: false,
    value: value,
    selectionStart: preserveValue ? value.length : 0,
    selectionEnd: value.length,
  );
}

/// Accepted-input memory behind `QuickAccessController.
/// lastAcceptedPickerValues` (`quickAccess.ts:21,233`).
///
/// Upstream the map lives on the workbench-wide `IQuickAccessController`
/// service and is keyed by provider descriptor; the port keys it by provider
/// prefix (`>` command, `?` help, `:` go-to-line, `::` go-to-offset, `@`
/// symbols) and stores the picker's filter text (after the provider prefix).
///
/// `registerPickerListeners`' `picker.onDidAccept` writes the accepted picker
/// value for **every** quick-access accept, independently of any
/// `preserveInput` setting, before the accepted item's own accept handler
/// runs; it is only read when a provider opens fresh with its exact prefix,
/// without `preserveValue`, with `defaultFilterValue == LAST`.
///
/// [shared] is the default instance, so every editor in the isolate observes
/// the same memory like upstream's single workbench service. A host that wants
/// isolated editors can inject its own [QuickAccessMemory] through
/// `SemiCodeEditor.quickAccessMemory`.
class QuickAccessMemory {
  QuickAccessMemory();

  /// Workbench-wide default, mirroring upstream's single
  /// `QuickAccessController` service.
  static final QuickAccessMemory shared = QuickAccessMemory();

  final Map<String, String> _lastAccepted = <String, String>{};

  /// Filter text last accepted from [provider], or `null` when none.
  String? operator [](String provider) => _lastAccepted[provider];

  /// Records one accept (`picker.onDidAccept` in `registerPickerListeners`).
  void recordAccepted(String provider, String value) {
    _lastAccepted[provider] = value;
  }

  /// Forgets every provider's remembered filter.
  ///
  /// Upstream never clears the map at runtime; exposed for tests and hosts
  /// that reset their workbench state.
  void clear() => _lastAccepted.clear();

  /// Read-only view of the remembered filter texts (for assertions).
  Map<String, String> get values =>
      Map<String, String>.unmodifiable(_lastAccepted);
}

/// Whether accepting a palette row runs upstream `AbstractCommandsQuickAccess
/// Provider.toCommandPick.accept`'s MRU push (`commandsQuickAccess.ts:
/// 303-307`).
///
/// Command-provider rows are `toCommandPick`s and push their `commandId` into
/// `CommandsHistory`. The port's unicode-highlight exclude rows are
/// `IQuickInputService.pick` items shown in the same overlay; upstream
/// `QuickInputController.pick()` resolves the row and hides the picker without
/// ever reaching `toCommandPick.accept`, so the temporary row ids (port
/// `...showExcludeOptions.apply.<index>`) must never enter `_commandHistory`.
bool quickAccessAcceptPushesCommandHistory({required bool commandProviderRow}) =>
    commandProviderRow;

/// Upstream `CommandsQuickAccessProvider.updateOptions`
/// (`src/vs/workbench/contrib/quickaccess/browser/commandsQuickAccess.ts:
/// 102-115`):
/// `config.experimental.suggestCommands && productService.
/// commandPaletteSuggestedCommandIds?.length ? new Set(...) : undefined`.
///
/// The setting defaults to `false` (`workbench.contribution.ts:549-554`), so
/// an absent gate disables the "commonly used" group even when the host
/// supplied a product list of suggested ids; an empty list behaves like no
/// list. [widgetGate] is the explicit `SemiCodeEditor.suggestCommands`
/// override and wins over [configuredGate], the
/// `workbench.commandPalette.experimental.suggestCommands` value read from
/// `extraOptions` (`null` when absent).
Set<String>? resolveSuggestedCommandIds({
  required Set<String>? productIds,
  bool? widgetGate,
  bool? configuredGate,
}) {
  if (productIds == null || productIds.isEmpty) return null;
  final bool enabled = widgetGate ?? configuredGate ?? false;
  return enabled ? productIds : null;
}
