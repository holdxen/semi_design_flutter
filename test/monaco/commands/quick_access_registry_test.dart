// Quick access provider registry + `?` help picks, MON-F-46.
//
// Derived from `src/vs/platform/quickinput/common/quickAccess.ts`
// (`QuickAccessRegistry`) and the providers Monaco standalone registers:
// `standaloneHelpQuickAccess.ts` (default provider, help entry "Show all Quick
// Access Providers"), `standaloneGotoLineQuickAccess.ts` (`:` and `::`),
// `standaloneGotoSymbolQuickAccess.ts` (`@`) and
// `standaloneCommandsQuickAccess.ts` (`>`).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';
import 'package:semi_design_flutter/src/monaco/commands/quick_access.dart';

const QuickAccessProviderDescriptor _testProvider =
    QuickAccessProviderDescriptor(
      prefix: 'ext',
      helpEntries: <QuickAccessProviderHelp>[
        QuickAccessProviderHelp(
          description: 'Extensions',
          commandId: 'test.extensions',
        ),
        QuickAccessProviderHelp(
          prefix: 'ext ',
          description: 'Install Extension',
        ),
      ],
    );

void main() {
  group('standalone providers', () {
    test('match the upstream prefixes and help descriptions', () {
      final List<QuickAccessProviderDescriptor> providers = QuickAccessRegistry
          .standalone
          .providers(
            ContextKeyService(<String, Object?>{
              'editorHasDocumentSymbolProvider': true,
            }),
          );
      // Upstream sorts providers by decreasing prefix length
      // (`registerQuickAccessProvider`), so `::` comes before `:`.
      expect(
        providers.map((QuickAccessProviderDescriptor p) => p.prefix).toList(),
        <String>['', '::', ':', '@', '>'],
      );
      final QuickAccessHelpPick commands = QuickAccessRegistry.standalone
          .helpPicks()
          .singleWhere((QuickAccessHelpPick p) => p.prefix == '>');
      expect(commands.description, '显示并运行命令');
      expect(commands.commandId, 'editor.action.quickCommand');
      expect(commands.label, '>');
      final QuickAccessHelpPick help = QuickAccessRegistry.standalone
          .helpPicks()
          .singleWhere((QuickAccessHelpPick p) => p.prefix == '');
      expect(help.description, '显示所有快速访问提供器');
      expect(help.label, '…');
      final QuickAccessHelpPick gotoLine = QuickAccessRegistry.standalone
          .helpPicks()
          .singleWhere((QuickAccessHelpPick p) => p.prefix == ':');
      expect(gotoLine.commandId, 'editor.action.gotoLine');
      // `standaloneGotoLineQuickAccess.ts` registers the same provider again
      // for `GO_TO_OFFSET_PREFIX` (`::`) with `GotoOffsetAction`.
      final QuickAccessHelpPick gotoOffset = QuickAccessRegistry.standalone
          .helpPicks()
          .singleWhere((QuickAccessHelpPick p) => p.prefix == '::');
      expect(gotoOffset.commandId, 'editor.action.gotoOffset');
      expect(gotoOffset.description, '转到偏移…');
      expect(gotoOffset.label, '::');
    });

    test('help picks are sorted by prefix (default first)', () {
      final List<QuickAccessHelpPick> picks = QuickAccessRegistry.standalone
          .helpPicks(
            ContextKeyService(<String, Object?>{
              'editorHasDocumentSymbolProvider': true,
            }),
          );
      final List<String> prefixes = <String>[
        for (final QuickAccessHelpPick pick in picks) pick.prefix,
      ];
      // `helpQuickAccess.ts` `getQuickAccessProviders` sorts with
      // `providerA.prefix.localeCompare(providerB.prefix)`. ICU puts `@`
      // before `>`, which is *not* the code-unit order Dart's `compareTo`
      // gives (':' < '>' < '@'); the port's [localeCompare] implements the ICU
      // order, so the picks match upstream.
      expect(prefixes, <String>['', ':', '::', '@', '>']);
    });

    test('the @ provider honours its when expression', () {
      final QuickAccessRegistry registry = QuickAccessRegistry.standalone;
      final ContextKeyService withoutSymbols = ContextKeyService(
        <String, Object?>{'editorHasDocumentSymbolProvider': false},
      );
      final ContextKeyService withSymbols = ContextKeyService(<String, Object?>{
        'editorHasDocumentSymbolProvider': true,
      });
      expect(
        registry
            .providers(withoutSymbols)
            .map((QuickAccessProviderDescriptor p) => p.prefix),
        <String>['', '::', ':', '>'],
      );
      expect(
        registry.providerForValue('@line', withoutSymbols)?.prefix,
        '',
        reason: 'unregistered provider falls back to the default provider',
      );
      expect(registry.providerForValue('@line', withSymbols)?.prefix, '@');
    });
  });

  group('providerForValue', () {
    test('resolves providers by the longest matching prefix', () {
      final QuickAccessRegistry registry = QuickAccessRegistry.standalone;
      expect(registry.providerForValue('')?.prefix, '');
      expect(registry.providerForValue('?whatever')?.prefix, '');
      expect(registry.providerForValue('>')?.prefix, '>');
      expect(registry.providerForValue('>undo')?.prefix, '>');
      expect(registry.providerForValue(':12:3')?.prefix, ':');
      expect(registry.providerForValue('::12')?.prefix, '::');
      expect(registry.providerForValue('::')?.prefix, '::');
      final ContextKeyService context = ContextKeyService(<String, Object?>{
        'editorHasDocumentSymbolProvider': true,
      });
      expect(registry.providerForValue('@symbol', context)?.prefix, '@');
    });

    test('register/unregister updates resolution and the help list', () {
      final QuickAccessRegistry registry = QuickAccessRegistry.standalone;
      registry.register(_testProvider);
      expect(registry.providerForValue('ext install')?.prefix, 'ext');
      expect(
        registry
            .helpPicks()
            .where((QuickAccessHelpPick p) => p.prefix == 'ext ')
            .length,
        1,
      );
      registry.unregister(_testProvider);
      expect(registry.providerForValue('ext install')?.prefix, '');
      expect(
        registry.helpPicks().any((QuickAccessHelpPick p) => p.prefix == 'ext'),
        isFalse,
      );
    });

    test('longest prefix wins when providers overlap', () {
      final QuickAccessRegistry registry = QuickAccessRegistry();
      registry.register(
        const QuickAccessProviderDescriptor(
          prefix: '?',
          helpEntries: <QuickAccessProviderHelp>[
            QuickAccessProviderHelp(description: 'short'),
          ],
        ),
      );
      registry.register(
        const QuickAccessProviderDescriptor(
          prefix: '?task',
          helpEntries: <QuickAccessProviderHelp>[
            QuickAccessProviderHelp(description: 'long'),
          ],
        ),
      );
      expect(registry.providerForValue('?task foo')?.prefix, '?task');
    });

    test('default provider is the fallback only when no prefix matches', () {
      final QuickAccessRegistry registry = QuickAccessRegistry();
      registry.register(
        const QuickAccessProviderDescriptor(
          prefix: '',
          helpEntries: <QuickAccessProviderHelp>[
            QuickAccessProviderHelp(description: 'default'),
          ],
        ),
      );
      registry.register(
        const QuickAccessProviderDescriptor(
          prefix: '>',
          helpEntries: <QuickAccessProviderHelp>[
            QuickAccessProviderHelp(description: 'commands'),
          ],
        ),
      );
      expect(registry.providerForValue('>')?.prefix, '>');
      expect(registry.providerForValue('nothing')?.prefix, '');
      expect(registry.hasDefaultProvider, isTrue);
    });
  });

  // Upstream `CommandsQuickAccessProvider.defaultFilterValue`
  // (`workbench/contrib/quickaccess/browser/commandsQuickAccess.ts`) returns
  // `DefaultQuickAccessFilterValue.LAST` when `workbench.commandPalette.
  // preserveInput` is true (`workbench/browser/workbench.contribution.ts`,
  // boolean, default false). The port reads the workbench key from
  // `MonacoEditorOptions.extraOptions`.
  group('commandPalette.preserveInput configuration', () {
    test(
      'reads the upstream key and the short alias; absent when non-bool',
      () {
        expect(configuredPreserveInput(const <String, Object?>{}), isNull);
        expect(
          configuredPreserveInput(<String, Object?>{
            'workbench.commandPalette.preserveInput': true,
          }),
          isTrue,
        );
        expect(
          configuredPreserveInput(<String, Object?>{
            'commandPalette.preserveInput': false,
          }),
          isFalse,
        );
        expect(
          configuredPreserveInput(<String, Object?>{
            'workbench.commandPalette.preserveInput': 'true',
          }),
          isNull,
        );
        // A non-bool short key falls through to the full upstream key.
        expect(
          configuredPreserveInput(<String, Object?>{
            'commandPalette.preserveInput': 'bad',
            'workbench.commandPalette.preserveInput': true,
          }),
          isTrue,
        );
      },
    );
  });

  // Upstream `AnythingQuickAccessProvider.defaultFilterValue` reads
  // `workbench.quickOpen.preserveInput` (`workbench/browser/
  // workbench.contribution.ts`, boolean, default false); the command palette's
  // `workbench.commandPalette.preserveInput` is a separate key. The port reads
  // the Quick Open key from `MonacoEditorOptions.extraOptions`.
  group('quickOpen.preserveInput configuration', () {
    test(
      'reads the upstream key and the short alias; absent when non-bool',
      () {
        expect(
          configuredQuickOpenPreserveInput(const <String, Object?>{}),
          isNull,
        );
        expect(
          configuredQuickOpenPreserveInput(<String, Object?>{
            'workbench.quickOpen.preserveInput': true,
          }),
          isTrue,
        );
        expect(
          configuredQuickOpenPreserveInput(<String, Object?>{
            'quickOpen.preserveInput': false,
          }),
          isFalse,
        );
        expect(
          configuredQuickOpenPreserveInput(<String, Object?>{
            'workbench.quickOpen.preserveInput': 'true',
          }),
          isNull,
        );
        // A non-bool short key falls through to the full upstream key.
        expect(
          configuredQuickOpenPreserveInput(<String, Object?>{
            'quickOpen.preserveInput': 'bad',
            'workbench.quickOpen.preserveInput': true,
          }),
          isTrue,
        );
        // Both booleans: the short alias wins, like `configuredPreserveInput`.
        expect(
          configuredQuickOpenPreserveInput(<String, Object?>{
            'quickOpen.preserveInput': false,
            'workbench.quickOpen.preserveInput': true,
          }),
          isFalse,
        );
      },
    );

    test('the command palette and Quick Open switches are independent', () {
      // Each helper ignores the other provider's key.
      expect(
        configuredPreserveInput(<String, Object?>{
          'workbench.quickOpen.preserveInput': true,
        }),
        isNull,
      );
      expect(
        configuredQuickOpenPreserveInput(<String, Object?>{
          'workbench.commandPalette.preserveInput': true,
        }),
        isNull,
      );
      expect(
        configuredPreserveInput(<String, Object?>{
          'workbench.commandPalette.preserveInput': true,
          'workbench.quickOpen.preserveInput': false,
        }),
        isTrue,
      );
      expect(
        configuredQuickOpenPreserveInput(<String, Object?>{
          'workbench.commandPalette.preserveInput': false,
          'workbench.quickOpen.preserveInput': true,
        }),
        isTrue,
      );
    });
  });
}
