// batch963 — replay of tool/ts2dart/_batch963_truth.json, recorded from the
// real `standaloneEditor.ts` pure logic.
//
// The Dart side drives the **real port** and compares every value.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/uri.dart' show URI;
import 'package:semi_design_flutter/src/monaco/editor/common/languages.dart'
    show TokenizationRegistry;
import 'package:semi_design_flutter/src/monaco/editor/standalone/browser/standalone_editor.dart';

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch963_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

/// A tokenization support that emits one token per non-empty line and threads
/// the running character count through the state (mirrors the truth harness).
class _CountingSupport {
  Object? getInitialState() => <String, int>{'count': 0};
  Object? tokenize(String line, bool hasEOL, Object? state) {
    final int count = (state! as Map<String, int>)['count']! + line.length;
    return SafeTokenizationResult(
      line.isEmpty
          ? <Object?>[]
          : <Object?>[
              <String, Object?>{
                'startIndex': 0,
                'type': 'tok',
                'language': 'x',
                'stateCount': count,
              },
            ],
      <String, int>{'count': count},
    );
  }
}

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
  });

  group('batch963 standaloneEditor (truth replay)', () {
    test('tokenize threads state line by line', () {
      // Register the counting support for a dedicated language.
      const String language = 'batch963-lang';
      TokenizationRegistry.register(language, _CountingSupport());

      for (final Object? raw in truth['tokenize']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final String text = switch (name) {
          'single-line' => 'abc',
          'two-lines' => 'ab\ncd',
          'empty-lines' => 'a\n\nb',
          'empty' => '',
          'crlf' => 'ab\r\ncd',
          _ => '',
        };

        final List<List<Object?>> actual = tokenize(text, language);
        expect(actual.length, c['lines'],
            reason: '$name line count');

        final List<Object?> expected = c['result']! as List<Object?>;
        for (int i = 0; i < expected.length; i++) {
          final List<Object?> expectedTokens = expected[i]! as List<Object?>;
          expect(actual[i].length, expectedTokens.length,
              reason: '$name line $i token count');
          for (int j = 0; j < expectedTokens.length; j++) {
            final Map<String, Object?> e =
                expectedTokens[j]! as Map<String, Object?>;
            final Map<String, Object?> a =
                actual[i][j]! as Map<String, Object?>;
            expect(a['type'], e['type'], reason: '$name $i/$j type');
            expect(a['stateCount'], e['stateCount'],
                reason: '$name $i/$j stateCount');
          }
        }
      }
    });

    test('getSafeTokenizationSupport falls back to null tokenize', () {
      final Map<String, Object?> fallback =
          truth['fallback']! as Map<String, Object?>;

      final ISafeTokenizationSupport support =
          getSafeTokenizationSupport('batch963-unregistered');
      final Object? initialState = support.getInitialState();
      expect(initialState, isNotNull);
      expect('$initialState', contains('NullState'));

      // The fallback emits the single null-tokenize token for a line.
      final Object? result =
          support.tokenize('x', true, initialState);
      expect(result, isA<Object>());
      final dynamic typed = result;
      final List<Object?> tokens = typed.tokens as List<Object?>;
      expect(tokens, isNotEmpty);
      final dynamic token = tokens.first;
      expect(token.type, '');
      expect(token.language, 'batch963-unregistered');

      // The truth row agrees on the shape: one token, empty type.
      expect(fallback['state'], 'NullState');
      final Map<String, Object?> oneLine =
          fallback['oneLine']! as Map<String, Object?>;
      final List<Object?> expectedTokens =
          oneLine['tokens']! as List<Object?>;
      expect(tokens.length, expectedTokens.length);
      expect(
        (expectedTokens.first! as Map<String, Object?>)['type'],
        '',
      );
    });

    test('keybinding rules get when: null and the EditorContrib weight', () {
      const int editorContribWeight = 1000;
      for (final Object? raw in truth['keybinding']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final Map<String, Object?> expected =
            c['result']! as Map<String, Object?>;
        final Object keybinding = expected['keybinding']!;
        final String? command = expected['command'] as String?;
        final Object? commandArgs = expected['commandArgs'];
        final String? when = expected['when'] as String?;

        final Map<String, Object?> payload = keybindingRulePayload(
          IKeybindingRule(
            keybinding: keybinding,
            command: command,
            commandArgs: commandArgs,
            when: when,
          ),
          editorContribWeight: editorContribWeight,
        );
        expect(payload['keybinding'], expected['keybinding']);
        expect(payload['command'], expected['command']);
        expect(payload['when'], expected['when']);
        expect(payload['weight'], expected['weight']);
      }

      final List<Map<String, Object?>> many = keybindingRulesPayload(
        <IKeybindingRule>[
          IKeybindingRule(keybinding: 1, command: 'a'),
          IKeybindingRule(keybinding: 2, command: 'b', when: 'w'),
        ],
        editorContribWeight: editorContribWeight,
      );
      expect(many.length, 2);
      expect(many[0]['weight'], editorContribWeight);
      expect(many[1]['when'], 'w');
    });

    test('createModel defaults the language to plaintext', () {
      for (final Object? raw in truth['createModel']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String? language = c['language'] as String?;
        final ({String value, String language, URI? uri}) resolved =
            resolveCreateModelArguments('v', language);
        expect(resolved.language, c['resolved'],
            reason: 'language=$language');
        expect(resolved.value, 'v');
      }
    });

    test('editor action payload keeps optional context-menu fields', () {
      final Map<String, Object?> withMenu = editorActionRegistryPayload(
        IActionDescriptor(
          id: 'a',
          label: 'A',
          keybindings: <Object>[1, 2],
          contextMenuGroupId: 'g',
          contextMenuOrder: 5,
          run: (Object? accessor, Object? editor, List<Object?> args) => null,
        ),
      );
      expect(withMenu['contextMenuGroupId'], 'g');
      expect(withMenu['contextMenuOrder'], 5);
      expect(withMenu['f1'], isTrue);
      expect(withMenu['keybindings'], <Object>[1, 2]);

      final Map<String, Object?> withoutMenu = editorActionRegistryPayload(
        IActionDescriptor(
          id: 'b',
          label: 'B',
          run: (Object? accessor, Object? editor, List<Object?> args) => null,
        ),
      );
      expect(withoutMenu.containsKey('contextMenuGroupId'), isFalse);
      expect(withoutMenu.containsKey('contextMenuOrder'), isFalse);
      expect(withoutMenu['f1'], isTrue);
    });

    test('command payload exposes id and handler', () {
      String? seenId;
      final Map<String, Object?> payload = <String, Object?>{
        'id': commandRegistryPayload(ICommandDescriptor(
          id: 'cmd.one',
          handler: (Object? accessor, List<Object?> args) {
            seenId = 'cmd.one';
            return args;
          },
        )).id,
      };
      expect(payload['id'], 'cmd.one');
      final Object? handlerResult = commandRegistryPayload(
        ICommandDescriptor(
          id: 'cmd.one',
          handler: (Object? accessor, List<Object?> args) {
            seenId = 'cmd.one';
            return args;
          },
        ),
      ).handler(null, <Object?>[1, 2]);
      expect(seenId, 'cmd.one');
      expect(handlerResult, <Object?>[1, 2]);
    });
  });
}
