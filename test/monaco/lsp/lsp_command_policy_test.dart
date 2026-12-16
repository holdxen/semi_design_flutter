// Unit tests for [LspCommandPolicy] and the `command:` URI guard, mirroring
// upstream monaco-lsp-client `LspCommandPolicy.ts` behaviour.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/lsp/lsp.dart';

void main() {
  group('LspCommandPolicy', () {
    test('defaults allow only the two safe local editor commands', () {
      final LspCommandPolicy policy = LspCommandPolicy();
      expect(policy.localCommands, <String>{
        'editor.action.triggerSuggest',
        'editor.action.triggerParameterHints',
      });
      expect(policy.serverCommands, isEmpty);
      expect(
        policy.classify('editor.action.triggerSuggest'),
        LspCommandKind.local,
      );
      expect(
        policy.classify('editor.action.triggerParameterHints'),
        LspCommandKind.local,
      );
      expect(policy.classify('type'), LspCommandKind.rejected);
      expect(
        policy.classify('workbench.action.files.save'),
        LspCommandKind.rejected,
      );
      expect(policy.classify(''), LspCommandKind.rejected);
    });

    test('server-advertised commands take precedence and are sent back', () {
      final LspCommandPolicy policy = LspCommandPolicy(
        serverCommands: const <String>[
          'tool.run',
          'editor.action.triggerSuggest',
        ],
      );
      expect(policy.classify('tool.run'), LspCommandKind.server);
      // Upstream resolves server commands before local ones.
      expect(
        policy.classify('editor.action.triggerSuggest'),
        LspCommandKind.server,
      );
      expect(policy.isServerCommand('tool.run'), isTrue);
      expect(policy.isLocalCommand('tool.run'), isFalse);
    });

    test('host allowlist extends local commands and ignores empty entries', () {
      final LspCommandPolicy policy = LspCommandPolicy(
        localCommands: const <String>['my.extension.command', ''],
      );
      expect(policy.classify('my.extension.command'), LspCommandKind.local);
      expect(policy.isLocalCommand(''), isFalse);
    });

    test('fromCapabilities reads executeCommandProvider.commands', () {
      final LspCommandPolicy policy = LspCommandPolicy.fromCapabilities(
        <String, Object?>{
          'executeCommandProvider': <String, Object?>{
            'commands': <Object?>['fix.apply', 42, '', 'tool.run'],
          },
        },
        localCommands: const <String>['host.cmd'],
      );
      expect(policy.serverCommands, <String>{'fix.apply', 'tool.run'});
      expect(policy.classify('fix.apply'), LspCommandKind.server);
      expect(policy.classify('host.cmd'), LspCommandKind.local);
      expect(LspCommandPolicy.fromCapabilities(null).serverCommands, isEmpty);
      expect(
        LspCommandPolicy.fromCapabilities(<String, Object?>{
          'executeCommandProvider': true,
        }).serverCommands,
        isEmpty,
      );
    });

    test(
      'resolve keeps arguments only for allowed commands and copies them',
      () {
        final LspCommandPolicy policy = LspCommandPolicy(
          serverCommands: const <String>['tool.run'],
        );
        final List<Object?> args = <Object?>[
          1,
          <String, Object?>{'a': 2},
        ];
        final LspResolvedCommand resolved = policy.resolve(
          'tool.run',
          arguments: args,
        );
        expect(resolved.kind, LspCommandKind.server);
        expect(resolved.command, 'tool.run');
        expect(resolved.arguments, args);
        expect(resolved.isAllowed, isTrue);
        args.add(3);
        expect(resolved.arguments, hasLength(2));

        final LspResolvedCommand rejected = policy.resolve(
          'nope',
          arguments: args,
        );
        expect(rejected.kind, LspCommandKind.rejected);
        expect(rejected.isAllowed, isFalse);
        expect(rejected.arguments, isEmpty);
      },
    );
  });

  group('isLspCommandUri', () {
    test(
      'detects command: URIs (case-insensitive, optional leading space)',
      () {
        expect(isLspCommandUri('command:editor.action.triggerSuggest'), isTrue);
        expect(isLspCommandUri('  COMMAND:foo'), isTrue);
        expect(isLspCommandUri('file:///a.dart'), isFalse);
        expect(isLspCommandUri('https://example.com/command:x'), isFalse);
      },
    );
  });
}
