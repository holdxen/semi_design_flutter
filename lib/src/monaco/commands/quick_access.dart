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
//    category symbol mode.
//  * The `@` provider is gated by `when` (`editorHasDocumentSymbolProvider`)
//    because the port's symbol picker needs a mounted `DocumentSymbolService`;
//    upstream standalone registers it unconditionally.
//  * Provider implementations themselves live in `SemiCodeEditor` (the widget
//    owns the overlays); the registry only resolves prefixes/help entries.
//  * Help picks are ordered by Dart code-unit comparison instead of
//    `String.localeCompare` (ICU collation), which orders the registered
//    prefixes as `` < `:` < `>` < `@` rather than `` < `:` < `@` < `>`.
//
// Pure Dart: no Flutter dependency.

import 'context_key_service.dart';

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

  QuickAccessRegistry._builtIn() {
    for (final QuickAccessProviderDescriptor descriptor
        in standaloneQuickAccessProviders) {
      register(descriptor);
    }
  }

  /// The provider set registered by Monaco standalone (see file header).
  static final QuickAccessRegistry standalone = QuickAccessRegistry._builtIn();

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
  /// Providers are sorted by prefix with `localeCompare` semantics and flattened
  /// over their help entries; `label` is the help entry prefix, the provider
  /// prefix or `…` for the default provider.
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
          a.prefix.compareTo(b.prefix),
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
