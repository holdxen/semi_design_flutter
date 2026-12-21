// `completionItem/resolve` and `codeAction/resolve` end-to-end: the original
// item/action JSON (including `data`) is echoed back, the response is overlaid
// on it, resolve is gated on `resolveProvider`, and errors/empty/null/cancel/
// untracked documents follow the bridge contract.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/lsp/lsp.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

import 'support/lsp_language_test_support.dart';
import 'support/lsp_test_utils.dart';

CancellationToken liveToken() => CancellationTokenSource().token;

void main() {
  group('completionItem/resolve', () {
    test(
      'sends the original item JSON with data and merges the response',
      () async {
        final BridgeFixture f = await startBridge();
        addTearDown(f.dispose);

        final LspCompletionResult? completion = await f.features.completion
            .provideCompletion(f.document, const Position(1, 7), liveToken());
        final LspCompletionItem log = completion!.items[0];
        expect(f.features.completion.supportsResolve, isTrue);
        expect(log.raw, isNotNull);
        expect(log.data, <String, Object?>{'item': 'log'});

        final LspCompletionItem? resolved = await f.features.completion
            .resolveCompletionItemDetailed(f.document, log, liveToken());
        expect(f.server.requestsFor('completionItem/resolve'), hasLength(1));
        final Map<String, Object?> params = f.singleParams(
          'completionItem/resolve',
        );
        // The exact original item is echoed back (label, snippet, data, …).
        expect(params['label'], 'log');
        expect(params['kind'], 3);
        expect(params['insertText'], r'log(${1:msg})$0');
        expect(params['insertTextFormat'], 2);
        expect(params['data'], <String, Object?>{'item': 'log'});
        expect(params['preselect'], isTrue);
        expect(params['command'], <String, Object?>{
          'title': 'Run log',
          'command': 'log.run',
          'arguments': <Object?>[1],
        });

        expect(resolved, isNotNull);
        expect(resolved!.label, 'log');
        expect(resolved.detail, 'resolved detail');
        expect(resolved.documentation, '**resolved** doc');
        expect(resolved.isSnippet, isTrue);
        expect(resolved.insertText, r'log(${1:msg})$0');
        expect(
          resolved.toCompletionItem().insertTextRules,
          CompletionItemInsertTextRule.insertAsSnippet,
        );
        expect(resolved.additionalTextEdits.single.newText, '// resolved');
        expect(resolved.additionalTextEdits.single.range, Range(3, 1, 3, 1));
        expect(resolved.data, <String, Object?>{'item': 'log'});
        expect(resolved.raw, isNotNull);
      },
    );

    test(
      'resolve gating (no resolveProvider / no completionProvider)',
      () async {
        final Map<String, Object?> noResolve = allFeatureCapabilities()
          ..['completionProvider'] = <String, Object?>{
            'triggerCharacters': <String>['.'],
          };
        final BridgeFixture noResolveFixture = await startBridge(
          capabilities: noResolve,
        );
        addTearDown(noResolveFixture.dispose);
        expect(noResolveFixture.features.completion.supportsResolve, isFalse);
        final LspCompletionResult? result = await noResolveFixture
            .features
            .completion
            .provideCompletion(
              noResolveFixture.document,
              const Position(1, 7),
              liveToken(),
            );
        expect(
          await noResolveFixture.features.completion
              .resolveCompletionItemDetailed(
                noResolveFixture.document,
                result!.items.first,
                liveToken(),
              ),
          isNull,
        );
        expect(
          noResolveFixture.server.requestsFor('completionItem/resolve'),
          isEmpty,
        );

        final Map<String, Object?> noProvider = allFeatureCapabilities()
          ..remove('completionProvider');
        final BridgeFixture off = await startBridge(capabilities: noProvider);
        addTearDown(off.dispose);
        expect(off.features.completion.supportsResolve, isFalse);
        expect(
          await off.features.completion.resolveCompletionItemDetailed(
            off.document,
            const LspCompletionItem(label: 'x', insertText: 'x'),
            liveToken(),
          ),
          isNull,
        );
        expect(off.server.requestsFor('completionItem/resolve'), isEmpty);
      },
    );

    test(
      'untracked document, cancellation, null, malformed and server error',
      () async {
        final BridgeFixture f = await startBridge();
        addTearDown(f.dispose);
        const LspCompletionItem item = LspCompletionItem(
          label: 'x',
          insertText: 'x',
          data: <String, Object?>{'k': 1},
        );

        final Document untracked = Document.create('void main() {}');
        expect(
          await f.features.completion.resolveCompletionItemDetailed(
            untracked,
            item,
            liveToken(),
          ),
          isNull,
        );
        expect(f.server.requestsFor('completionItem/resolve'), isEmpty);

        final CancellationTokenSource cancelled = CancellationTokenSource()
          ..cancel();
        expect(
          await f.features.completion.resolveCompletionItemDetailed(
            f.document,
            item,
            cancelled.token,
          ),
          isNull,
        );
        expect(f.server.requestsFor('completionItem/resolve'), isEmpty);

        f.server.registerRequestHandler(
          'completionItem/resolve',
          (JsonRpcRequest _) => null,
        );
        expect(
          await f.features.completion.resolveCompletionItemDetailed(
            f.document,
            item,
            liveToken(),
          ),
          isNull,
        );

        f.server.registerRequestHandler(
          'completionItem/resolve',
          (JsonRpcRequest _) => 'not-an-item',
        );
        Object? malformed = await captureThrown(
          f.features.completion.resolveCompletionItemDetailed(
            f.document,
            item,
            liveToken(),
          ),
        );
        expect(malformed, isA<LspFeatureException>());
        expect(
          (malformed! as LspFeatureException).method,
          'completionItem/resolve',
        );
        expect(
          (malformed as LspFeatureException).cause,
          isA<FormatException>(),
        );

        f.server.registerRequestHandler(
          'completionItem/resolve',
          (JsonRpcRequest _) => throw const LspResponseError(-32603, 'boom'),
        );
        final Object? error = await captureThrown(
          f.features.completion.resolveCompletionItemDetailed(
            f.document,
            item,
            liveToken(),
          ),
        );
        expect(error, isA<LspFeatureException>());
        expect(
          (error! as LspFeatureException).method,
          'completionItem/resolve',
        );
        expect((error as LspFeatureException).errorCode, -32603);
      },
    );
  });

  group('codeAction/resolve', () {
    test(
      'sends the original action JSON with data and merges the resolved edit',
      () async {
        final BridgeFixture f = await startBridge();
        addTearDown(f.dispose);
        expect(f.features.codeActions.supportsResolve, isTrue);

        final List<LspCodeAction>? actions = await f.features.codeActions
            .provideCodeActionsDetailed(
              f.document,
              Range(1, 1, 2, 1),
              liveToken(),
            );
        expect(actions, hasLength(2));
        final LspCodeAction fix = actions![0];
        expect(fix.data, <String, Object?>{'action': 'fix'});
        expect(fix.edit, isNotNull);
        expect(fix.command!.command, 'fix.apply');
        expect(fix.isPreferred, isTrue);

        final LspCodeAction? resolved = await f.features.codeActions
            .resolveCodeAction(f.document, fix, liveToken());
        expect(f.server.requestsFor('codeAction/resolve'), hasLength(1));
        final Map<String, Object?> params = f.singleParams(
          'codeAction/resolve',
        );
        expect(params['title'], 'Fix it');
        expect(params['kind'], 'quickfix');
        expect(params['data'], <String, Object?>{'action': 'fix'});
        expect(
          (params['edit']! as Map<String, Object?>)['changes'],
          containsPair(bridgeUri, isA<List<Object?>>()),
        );
        expect(params['command'], <String, Object?>{
          'title': 'Apply fix',
          'command': 'fix.apply',
          'arguments': <Object?>[
            <String, Object?>{'id': 1},
          ],
        });
        expect(params['disabled'], <String, Object?>{'reason': 'not yet'});
        expect(params['isPreferred'], isTrue);

        expect(resolved, isNotNull);
        expect(resolved!.title, 'Fix it');
        expect(resolved.kind, 'quickfix');
        expect(resolved.edit, isNotNull);
        expect(
          resolved.edit!.editsForUri(bridgeUri).single.newText,
          'resolved',
        );
        expect(resolved.command!.command, 'fix.apply');
        expect(resolved.command!.arguments, <Object?>['resolved']);
        expect(resolved.isPreferred, isTrue);
        expect(resolved.data, <String, Object?>{'action': 'fix'});
        // The existing projection keeps working.
        expect(
          resolved.toCodeAction(bridgeUri).edit.single.newText,
          'resolved',
        );
      },
    );

    test('resolve gating, untracked/cancel/null/error outcomes', () async {
      final Map<String, Object?> noResolve = allFeatureCapabilities()
        ..['codeActionProvider'] = true;
      final BridgeFixture noResolveFixture = await startBridge(
        capabilities: noResolve,
      );
      addTearDown(noResolveFixture.dispose);
      expect(noResolveFixture.features.codeActions.supportsResolve, isFalse);
      final List<LspCodeAction>? actions = await noResolveFixture
          .features
          .codeActions
          .provideCodeActionsDetailed(
            noResolveFixture.document,
            Range(1, 1, 2, 1),
            liveToken(),
          );
      expect(actions, hasLength(2));
      expect(
        await noResolveFixture.features.codeActions.resolveCodeAction(
          noResolveFixture.document,
          actions!.first,
          liveToken(),
        ),
        isNull,
      );
      expect(
        noResolveFixture.server.requestsFor('codeAction/resolve'),
        isEmpty,
      );

      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);
      const LspCodeAction action = LspCodeAction(
        title: 'Host action',
        data: <String, Object?>{'k': 1},
      );

      final Document untracked = Document.create('void main() {}');
      expect(
        await f.features.codeActions.resolveCodeAction(
          untracked,
          action,
          liveToken(),
        ),
        isNull,
      );
      expect(f.server.requestsFor('codeAction/resolve'), isEmpty);

      final CancellationTokenSource cancelled = CancellationTokenSource()
        ..cancel();
      expect(
        await f.features.codeActions.resolveCodeAction(
          f.document,
          action,
          cancelled.token,
        ),
        isNull,
      );
      expect(f.server.requestsFor('codeAction/resolve'), isEmpty);

      f.server.registerRequestHandler(
        'codeAction/resolve',
        (JsonRpcRequest _) => null,
      );
      expect(
        await f.features.codeActions.resolveCodeAction(
          f.document,
          action,
          liveToken(),
        ),
        isNull,
      );

      f.server.registerRequestHandler(
        'codeAction/resolve',
        (JsonRpcRequest _) => throw const LspResponseError(-32603, 'boom'),
      );
      final Object? error = await captureThrown(
        f.features.codeActions.resolveCodeAction(
          f.document,
          action,
          liveToken(),
        ),
      );
      expect(error, isA<LspFeatureException>());
      expect((error! as LspFeatureException).method, 'codeAction/resolve');
      expect((error as LspFeatureException).errorCode, -32603);

      // After shutdown resolve returns null and sends nothing.
      final int before = f.server.requestsFor('codeAction/resolve').length;
      await f.client.shutdown();
      await pumpLsp();
      expect(
        await f.features.codeActions.resolveCodeAction(
          f.document,
          action,
          liveToken(),
        ),
        isNull,
      );
      expect(f.server.requestsFor('codeAction/resolve'), hasLength(before));
    });
  });
}
