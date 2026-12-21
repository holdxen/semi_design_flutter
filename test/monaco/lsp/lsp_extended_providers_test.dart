// End-to-end tests for the extended bridge providers against a real in-memory
// LSP server: request method/params, converted results, resolve round trips,
// refresh events, capability gating, empty/null/error/cancellation/staleness
// and shutdown behaviour.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/code_lens.dart';
import 'package:semi_design_flutter/src/monaco/language/color.dart';
import 'package:semi_design_flutter/src/monaco/language/document_link.dart';
import 'package:semi_design_flutter/src/monaco/language/inlay_hint.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/linked_editing.dart';
import 'package:semi_design_flutter/src/monaco/language/semantic_tokens.dart';
import 'package:semi_design_flutter/src/monaco/language/workspace_symbol.dart';
import 'package:semi_design_flutter/src/monaco/lsp/lsp.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

import 'support/lsp_language_test_support.dart';
import 'support/lsp_test_utils.dart';

CancellationToken liveToken() => CancellationTokenSource().token;

Map<String, Object?> pos(int line, int character) => <String, Object?>{
  'line': line,
  'character': character,
};

Map<String, Object?> range(int sl, int sc, int el, int ec) => <String, Object?>{
  'start': pos(sl, sc),
  'end': pos(el, ec),
};

List<ValidAnnotatedEditOperation> insertOp(int line, int column, String text) =>
    <ValidAnnotatedEditOperation>[
      ValidAnnotatedEditOperation(
        null,
        Range(line, column, line, column),
        text,
        false,
        false,
        false,
      ),
    ];

void main() {
  group('code lens', () {
    test('provide/resolve maps ranges, commands and data', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);
      final LspCodeLensProvider provider = f.features.codeLenses;
      expect(provider.supportsResolve, isTrue);

      final List<LspCodeLens>? detailed = await provider
          .provideCodeLensesDetailed(f.document, liveToken());
      expect(f.server.requestsFor('textDocument/codeLens'), hasLength(1));
      expect(f.singleParams('textDocument/codeLens'), <String, Object?>{
        'textDocument': <String, Object?>{'uri': bridgeUri},
      });
      expect(detailed, hasLength(2));
      expect(detailed![0].range, Range(1, 6, 1, 10));
      expect(detailed[0].command!.command, 'tool.run');
      expect(detailed[0].command!.title, 'Run main');
      expect(detailed[0].command!.arguments, <Object?>[1]);
      expect(detailed[0].data, <String, Object?>{'lens': 1});
      expect(detailed[1].range, Range(2, 3, 2, 8));
      expect(detailed[1].command, isNull);
      expect(detailed[1].data, <String, Object?>{'lens': 2});

      final List<MonacoCodeLens>? lenses = await provider.provideCodeLenses(
        f.document,
        liveToken(),
      );
      expect(lenses, hasLength(2));
      expect(lenses![0].command!.id, 'tool.run');
      expect(lenses[0].command!.title, 'Run main');
      expect(lenses[0].command!.arguments, <Object?>[1]);
      expect(lenses[1].command, isNull);

      // Resolve through the existing CodeLensResolveProvider interface: the
      // data from provideCodeLenses is echoed back.
      final MonacoCodeLens? resolved = await provider.resolveCodeLens(
        f.document,
        lenses[1],
        liveToken(),
      );
      expect(f.server.requestsFor('codeLens/resolve'), hasLength(1));
      expect(f.singleParams('codeLens/resolve'), <String, Object?>{
        'range': range(1, 2, 1, 7),
        'data': <String, Object?>{'lens': 2},
      });
      expect(resolved, isNotNull);
      expect(resolved!.range, Range(2, 3, 2, 8));
      expect(resolved.command!.id, 'tool.resolved');
      expect(resolved.command!.title, 'Resolved lens');
      expect(resolved.command!.arguments, <Object?>['lens', 2]);

      // Rich resolve keeps the lens data and command.
      final LspCodeLens? richResolved = await provider.resolveCodeLensDetailed(
        f.document,
        detailed[1],
        liveToken(),
      );
      expect(richResolved!.data, <String, Object?>{'lens': 2});
      expect(richResolved.command!.command, 'tool.resolved');
      expect(f.server.requestsFor('textDocument/codeLens'), hasLength(2));
    });

    test('capability gating: no provider / no resolveProvider', () async {
      final Map<String, Object?> noProvider = allFeatureCapabilities()
        ..remove('codeLensProvider');
      final BridgeFixture off = await startBridge(capabilities: noProvider);
      addTearDown(off.dispose);
      expect(off.features.supports(LspLanguageFeature.codeLens), isFalse);
      expect(off.features.codeLenses.supportsResolve, isFalse);
      expect(
        await off.features.codeLenses.provideCodeLensesDetailed(
          off.document,
          liveToken(),
        ),
        isNull,
      );
      expect(
        await off.features.codeLenses.provideCodeLenses(
          off.document,
          liveToken(),
        ),
        isNull,
      );
      expect(
        await off.features.codeLenses.resolveCodeLens(
          off.document,
          MonacoCodeLens(range: Range(1, 1, 1, 1)),
          liveToken(),
        ),
        isNull,
      );
      expect(off.server.requestsFor('textDocument/codeLens'), isEmpty);
      expect(off.server.requestsFor('codeLens/resolve'), isEmpty);

      final Map<String, Object?> noResolve = allFeatureCapabilities()
        ..['codeLensProvider'] = true;
      final BridgeFixture noResolveFixture = await startBridge(
        capabilities: noResolve,
      );
      addTearDown(noResolveFixture.dispose);
      expect(noResolveFixture.features.codeLenses.supportsResolve, isFalse);
      final List<MonacoCodeLens>? lenses = await noResolveFixture
          .features
          .codeLenses
          .provideCodeLenses(noResolveFixture.document, liveToken());
      expect(lenses, hasLength(2));
      expect(
        await noResolveFixture.features.codeLenses.resolveCodeLens(
          noResolveFixture.document,
          lenses![1],
          liveToken(),
        ),
        isNull,
      );
      expect(noResolveFixture.server.requestsFor('codeLens/resolve'), isEmpty);
    });

    test('empty, null, malformed and server-error outcomes', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);

      f.server.registerRequestHandler(
        'textDocument/codeLens',
        (JsonRpcRequest _) => <Object?>[],
      );
      final List<MonacoCodeLens>? empty = await f.features.codeLenses
          .provideCodeLenses(f.document, liveToken());
      expect(empty, isNotNull);
      expect(empty, isEmpty);

      f.server.registerRequestHandler(
        'textDocument/codeLens',
        (JsonRpcRequest _) => null,
      );
      expect(
        await f.features.codeLenses.provideCodeLensesDetailed(
          f.document,
          liveToken(),
        ),
        isNull,
      );

      f.server.registerRequestHandler(
        'textDocument/codeLens',
        (JsonRpcRequest _) => 'not-an-array',
      );
      Object? malformed = await captureThrown(
        f.features.codeLenses.provideCodeLenses(f.document, liveToken()),
      );
      expect(malformed, isA<LspFeatureException>());
      expect((malformed! as LspFeatureException).cause, isA<FormatException>());

      f.server.registerRequestHandler(
        'textDocument/codeLens',
        (JsonRpcRequest _) => throw const LspResponseError(-32603, 'boom'),
      );
      final Object? error = await captureThrown(
        f.features.codeLenses.provideCodeLenses(f.document, liveToken()),
      );
      expect(error, isA<LspFeatureException>());
      final LspFeatureException exception = error! as LspFeatureException;
      expect(exception.method, 'textDocument/codeLens');
      expect(exception.errorCode, -32603);
      expect((exception.cause as LspResponseError).message, 'boom');
    });
  });

  group('inlay hints', () {
    test(
      'provide maps range/padding/kind/label parts and resolve merges',
      () async {
        final BridgeFixture f = await startBridge();
        addTearDown(f.dispose);
        final LspInlayHintProvider provider = f.features.inlayHints;
        expect(provider.supportsResolve, isTrue);

        final List<LspInlayHint>? detailed = await provider
            .provideInlayHintsDetailed(
              f.document,
              Range(1, 1, 2, 1),
              liveToken(),
            );
        expect(f.server.requestsFor('textDocument/inlayHint'), hasLength(1));
        expect(f.singleParams('textDocument/inlayHint'), <String, Object?>{
          'textDocument': <String, Object?>{'uri': bridgeUri},
          'range': range(0, 0, 1, 0),
        });
        expect(detailed, hasLength(2));
        expect(detailed![0].position, const Position(1, 6));
        expect(detailed[0].label, 'int');
        expect(detailed[0].kind, InlayHintKind.type);
        expect(detailed[0].paddingLeft, isTrue);
        expect(detailed[0].paddingRight, isFalse);
        expect(detailed[0].data, <String, Object?>{'hint': 1});
        expect(detailed[1].position, const Position(2, 3));
        expect(detailed[1].label, 'name:');
        expect(detailed[1].kind, InlayHintKind.parameter);
        expect(detailed[1].paddingLeft, isFalse);
        expect(detailed[1].paddingRight, isFalse);
        expect(detailed[1].tooltip, '**name**');

        final List<MonacoInlayHint>? mapped = await provider.provideInlayHints(
          f.document,
          Range(1, 1, 2, 1),
          liveToken(),
        );
        expect(mapped, hasLength(2));
        expect(mapped![0].position, const Position(1, 6));
        expect(mapped[0].label, 'int');
        expect(mapped[0].kind, InlayHintKind.type);
        expect(mapped[0].paddingLeft, isTrue);
        expect(mapped[0].paddingRight, isFalse);
        expect(mapped[1].label, 'name:');
        expect(mapped[1].kind, InlayHintKind.parameter);

        final LspInlayHint? resolved = await provider.resolveInlayHint(
          f.document,
          detailed[1],
          liveToken(),
        );
        expect(f.server.requestsFor('inlayHint/resolve'), hasLength(1));
        expect(f.singleParams('inlayHint/resolve'), <String, Object?>{
          'position': pos(1, 2),
          'label': <Object?>[
            <String, Object?>{'value': 'name'},
            <String, Object?>{'value': ':'},
          ],
          'kind': 2,
          'tooltip': <String, Object?>{'kind': 'markdown', 'value': '**name**'},
          'data': <String, Object?>{'hint': 2},
        });
        expect(resolved!.label, 'name:');
        expect(resolved.tooltip, '**resolved**');
        expect(resolved.kind, InlayHintKind.parameter);
        expect(resolved.data, <String, Object?>{'hint': 2});

        // The other hint resolves its label/tooltip too.
        final LspInlayHint? firstResolved = await provider.resolveInlayHint(
          f.document,
          detailed[0],
          liveToken(),
        );
        expect(firstResolved!.label, 'resolved:int');
        expect(firstResolved.kind, InlayHintKind.type);
        expect(firstResolved.paddingLeft, isTrue);
        expect(firstResolved.data, <String, Object?>{'hint': 1});
      },
    );

    test('capability gating, empty/null and resolve gating', () async {
      final Map<String, Object?> noProvider = allFeatureCapabilities()
        ..remove('inlayHintProvider');
      final BridgeFixture off = await startBridge(capabilities: noProvider);
      addTearDown(off.dispose);
      expect(
        await off.features.inlayHints.provideInlayHints(
          off.document,
          Range(1, 1, 1, 1),
          liveToken(),
        ),
        isNull,
      );
      expect(
        await off.features.inlayHints.resolveInlayHint(
          off.document,
          const LspInlayHint(position: Position(1, 1), label: 'x'),
          liveToken(),
        ),
        isNull,
      );
      expect(off.server.requestsFor('textDocument/inlayHint'), isEmpty);
      expect(off.server.requestsFor('inlayHint/resolve'), isEmpty);

      final Map<String, Object?> noResolve = allFeatureCapabilities()
        ..['inlayHintProvider'] = true;
      final BridgeFixture noResolveFixture = await startBridge(
        capabilities: noResolve,
      );
      addTearDown(noResolveFixture.dispose);
      final List<MonacoInlayHint>? hints = await noResolveFixture
          .features
          .inlayHints
          .provideInlayHints(
            noResolveFixture.document,
            Range(1, 1, 2, 1),
            liveToken(),
          );
      expect(hints, hasLength(2));
      expect(
        await noResolveFixture.features.inlayHints.resolveInlayHint(
          noResolveFixture.document,
          const LspInlayHint(position: Position(1, 1), label: 'x'),
          liveToken(),
        ),
        isNull,
      );
      expect(noResolveFixture.server.requestsFor('inlayHint/resolve'), isEmpty);

      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);
      f.server.registerRequestHandler(
        'textDocument/inlayHint',
        (JsonRpcRequest _) => <Object?>[],
      );
      final List<MonacoInlayHint>? empty = await f.features.inlayHints
          .provideInlayHints(f.document, Range(1, 1, 1, 1), liveToken());
      expect(empty, isNotNull);
      expect(empty, isEmpty);
      f.server.registerRequestHandler(
        'textDocument/inlayHint',
        (JsonRpcRequest _) => null,
      );
      expect(
        await f.features.inlayHints.provideInlayHints(
          f.document,
          Range(1, 1, 1, 1),
          liveToken(),
        ),
        isNull,
      );
      f.server.registerRequestHandler(
        'textDocument/inlayHint',
        (JsonRpcRequest _) => throw const LspResponseError(-32602, 'bad'),
      );
      final Object? error = await captureThrown(
        f.features.inlayHints.provideInlayHints(
          f.document,
          Range(1, 1, 1, 1),
          liveToken(),
        ),
      );
      expect(error, isA<LspFeatureException>());
      expect((error! as LspFeatureException).method, 'textDocument/inlayHint');
      expect((error as LspFeatureException).errorCode, -32602);
    });
  });

  group('semantic tokens', () {
    test('full then delta then range with encoded coordinates', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);
      final LspSemanticTokensProvider provider = f.features.semanticTokens;
      expect(provider.supportsFull, isTrue);
      expect(provider.supportsDelta, isTrue);
      expect(provider.supportsRange, isTrue);
      expect(provider.legend.tokenTypes, semanticTokenTypes);
      expect(provider.legend.tokenModifiers, semanticTokenModifiers);

      final SemanticTokens? full = await provider.provideDocumentSemanticTokens(
        f.document,
        liveToken(),
      );
      expect(
        f.server.requestsFor('textDocument/semanticTokens/full'),
        hasLength(1),
      );
      expect(
        f.singleParams('textDocument/semanticTokens/full'),
        <String, Object?>{
          'textDocument': <String, Object?>{'uri': bridgeUri},
        },
      );
      expect(full!.data, hasLength(3));
      expect(full.data[0].line, 0);
      expect(full.data[0].character, 0);
      expect(full.data[0].length, 4);
      expect(full.data[0].tokenType, 'namespace');
      expect(full.data[1].line, 0);
      expect(full.data[1].character, 5);
      expect(full.data[1].tokenType, 'keyword');
      expect(full.data[1].tokenModifiers, <String>['declaration']);
      expect(full.data[2].line, 1);
      expect(full.data[2].character, 2);
      expect(full.data[2].tokenType, 'property');
      // Upstream `SemanticTokens` is `{ resultId?: string; data: Uint32Array }`
      // (`languages.ts:2542-2545`); the bridge projects both fields.
      expect(full.resultId, 'tokens-1');
      expect(full.rawData, <int>[0, 0, 4, 0, 0, 0, 5, 5, 4, 1, 1, 2, 2, 7, 0]);

      // Second request uses the cached resultId and sends a delta.
      final LspSemanticTokensResult? delta = await provider
          .provideSemanticTokensDetailed(f.document, liveToken());
      expect(
        f.server.requestsFor('textDocument/semanticTokens/full/delta'),
        hasLength(1),
      );
      expect(
        f.singleParams('textDocument/semanticTokens/full/delta'),
        <String, Object?>{
          'textDocument': <String, Object?>{'uri': bridgeUri},
          'previousResultId': 'tokens-1',
        },
      );
      expect(delta, isNotNull);
      expect(delta!.resultId, 'tokens-2');
      expect(delta.isDelta, isTrue);
      expect(delta.edits, hasLength(1));
      expect(delta.tokens, hasLength(3));
      expect(delta.tokens[2].line, 1);
      expect(delta.tokens[2].character, 2);
      expect(delta.tokens[2].length, 2);
      expect(delta.tokens[2].tokenType, 'number');
      final SemanticTokens projectedDelta = delta.toSemanticTokens();
      expect(projectedDelta.data, delta.tokens);
      expect(projectedDelta.resultId, 'tokens-2');
      expect(projectedDelta.rawData, <int>[
        0,
        0,
        4,
        0,
        0,
        0,
        5,
        5,
        4,
        1,
        1,
        2,
        2,
        9,
        0,
      ]);

      // Range request converts the 1-based range to 0-based.
      final SemanticTokens? rangeTokens = await provider
          .provideDocumentRangeSemanticTokens(
            f.document,
            Range(1, 1, 2, 1),
            liveToken(),
          );
      expect(
        f.server.requestsFor('textDocument/semanticTokens/range'),
        hasLength(1),
      );
      expect(
        f.singleParams('textDocument/semanticTokens/range'),
        <String, Object?>{
          'textDocument': <String, Object?>{'uri': bridgeUri},
          'range': range(0, 0, 1, 0),
        },
      );
      expect(rangeTokens!.data.single.tokenType, 'namespace');
      expect(rangeTokens.data.single.character, 0);
      expect(rangeTokens.resultId, isNull);
      expect(rangeTokens.rawData, <int>[0, 0, 4, 0, 0]);
    });

    test(
      'delta failure falls back to full; resetDeltaState forces full',
      () async {
        final BridgeFixture f = await startBridge();
        addTearDown(f.dispose);
        final LspSemanticTokensProvider provider = f.features.semanticTokens;

        await provider.provideDocumentSemanticTokens(f.document, liveToken());
        expect(
          f.server.requestsFor('textDocument/semanticTokens/full'),
          hasLength(1),
        );

        f.server.registerRequestHandler(
          'textDocument/semanticTokens/full/delta',
          (JsonRpcRequest _) =>
              throw const LspResponseError(-32602, 'unknown resultId'),
        );
        final SemanticTokens? fallback = await provider
            .provideDocumentSemanticTokens(f.document, liveToken());
        expect(
          f.server.requestsFor('textDocument/semanticTokens/full/delta'),
          hasLength(1),
        );
        // Full request again after the delta failure.
        expect(
          f.server.requestsFor('textDocument/semanticTokens/full'),
          hasLength(2),
        );
        expect(fallback!.data, hasLength(3));
        expect(fallback.data[2].tokenType, 'property');

        // Explicit refresh/reset forces another full request.
        f.server.registerRequestHandler(
          'textDocument/semanticTokens/full/delta',
          (JsonRpcRequest _) => <String, Object?>{
            'resultId': 'tokens-3',
            'edits': <Object?>[],
          },
        );
        provider.resetDeltaState();
        await provider.provideDocumentSemanticTokens(f.document, liveToken());
        expect(
          f.server.requestsFor('textDocument/semanticTokens/full'),
          hasLength(3),
        );
        expect(
          f.server.requestsFor('textDocument/semanticTokens/full/delta'),
          hasLength(1),
        );
      },
    );

    test('capability gating: no full / no delta / no range', () async {
      final Map<String, Object?> noProvider = allFeatureCapabilities()
        ..remove('semanticTokensProvider');
      final BridgeFixture off = await startBridge(capabilities: noProvider);
      addTearDown(off.dispose);
      expect(off.features.semanticTokens.supportsFull, isFalse);
      expect(off.features.semanticTokens.supportsDelta, isFalse);
      expect(off.features.semanticTokens.supportsRange, isFalse);
      expect(off.features.semanticTokens.legend.tokenTypes, isEmpty);
      expect(
        await off.features.semanticTokens.provideDocumentSemanticTokens(
          off.document,
          liveToken(),
        ),
        isNull,
      );
      expect(
        await off.features.semanticTokens.provideDocumentRangeSemanticTokens(
          off.document,
          Range(1, 1, 1, 1),
          liveToken(),
        ),
        isNull,
      );
      expect(
        off.server.requestsFor('textDocument/semanticTokens/full'),
        isEmpty,
      );
      expect(
        off.server.requestsFor('textDocument/semanticTokens/range'),
        isEmpty,
      );

      final Map<String, Object?> fullOnly = allFeatureCapabilities()
        ..['semanticTokensProvider'] = <String, Object?>{
          'legend': <String, Object?>{
            'tokenTypes': semanticTokenTypes,
            'tokenModifiers': semanticTokenModifiers,
          },
          'full': true,
        };
      final BridgeFixture fullOnlyFixture = await startBridge(
        capabilities: fullOnly,
      );
      addTearDown(fullOnlyFixture.dispose);
      expect(fullOnlyFixture.features.semanticTokens.supportsFull, isTrue);
      expect(fullOnlyFixture.features.semanticTokens.supportsDelta, isFalse);
      expect(fullOnlyFixture.features.semanticTokens.supportsRange, isFalse);
      await fullOnlyFixture.features.semanticTokens
          .provideDocumentSemanticTokens(fullOnlyFixture.document, liveToken());
      await fullOnlyFixture.features.semanticTokens
          .provideDocumentSemanticTokens(fullOnlyFixture.document, liveToken());
      // No delta request; both requests are full.
      expect(
        fullOnlyFixture.server.requestsFor('textDocument/semanticTokens/full'),
        hasLength(2),
      );
      expect(
        fullOnlyFixture.server.requestsFor(
          'textDocument/semanticTokens/full/delta',
        ),
        isEmpty,
      );
      expect(
        await fullOnlyFixture.features.semanticTokens
            .provideDocumentRangeSemanticTokens(
              fullOnlyFixture.document,
              Range(1, 1, 1, 1),
              liveToken(),
            ),
        isNull,
      );
      expect(
        fullOnlyFixture.server.requestsFor('textDocument/semanticTokens/range'),
        isEmpty,
      );
    });

    test('a full result without resultId projects null and disables the next delta', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);
      final LspSemanticTokensProvider provider = f.features.semanticTokens;
      // LSP `SemanticTokens.resultId` is optional
      // (`monaco-lsp-client/src/types.ts:1399-1411`); when the server omits
      // it, upstream cannot request a delta (`lastResultId` stays null and
      // `SemanticTokensEdits` only matches the same previous result).
      f.server.registerRequestHandler(
        'textDocument/semanticTokens/full',
        (JsonRpcRequest _) => <String, Object?>{
          'data': <int>[0, 0, 4, 0, 0],
        },
      );

      final SemanticTokens? tokens = await provider
          .provideDocumentSemanticTokens(f.document, liveToken());
      expect(tokens, isNotNull);
      expect(tokens!.resultId, isNull);
      expect(tokens.rawData, <int>[0, 0, 4, 0, 0]);
      expect(tokens.data.single.tokenType, 'namespace');

      // No cached resultId -> no `previousResultId` -> another full request.
      final SemanticTokens? second = await provider
          .provideDocumentSemanticTokens(f.document, liveToken());
      expect(second, isNotNull);
      expect(second!.resultId, isNull);
      expect(
        f.server.requestsFor('textDocument/semanticTokens/full'),
        hasLength(2),
      );
      expect(
        f.server.requestsFor('textDocument/semanticTokens/full/delta'),
        isEmpty,
      );
    });

    test(
      'empty/null/error plus cancellation and stale-version drops',
      () async {
        final BridgeFixture f = await startBridge();
        addTearDown(f.dispose);
        final LspSemanticTokensProvider provider = f.features.semanticTokens;

        f.server.registerRequestHandler(
          'textDocument/semanticTokens/full',
          (JsonRpcRequest _) => <String, Object?>{'data': <int>[]},
        );
        final SemanticTokens? empty = await provider
            .provideDocumentSemanticTokens(f.document, liveToken());
        expect(empty, isNotNull);
        expect(empty!.data, isEmpty);

        f.server.registerRequestHandler(
          'textDocument/semanticTokens/full',
          (JsonRpcRequest _) => null,
        );
        expect(
          await provider.provideDocumentSemanticTokens(f.document, liveToken()),
          isNull,
        );

        f.server.registerRequestHandler(
          'textDocument/semanticTokens/full',
          (JsonRpcRequest _) => throw const LspResponseError(-32603, 'boom'),
        );
        final Object? error = await captureThrown(
          provider.provideDocumentSemanticTokens(f.document, liveToken()),
        );
        expect(error, isA<LspFeatureException>());
        expect(
          (error! as LspFeatureException).method,
          'textDocument/semanticTokens/full',
        );
        expect((error as LspFeatureException).errorCode, -32603);

        // Malformed data: length not a multiple of 5.
        f.server.registerRequestHandler(
          'textDocument/semanticTokens/full',
          (JsonRpcRequest _) => <String, Object?>{
            'data': <int>[0, 0, 4],
          },
        );
        final Object? malformed = await captureThrown(
          provider.provideDocumentSemanticTokens(f.document, liveToken()),
        );
        expect(malformed, isA<LspFeatureException>());
        expect(
          (malformed! as LspFeatureException).cause,
          isA<FormatException>(),
        );

        // In-flight cancellation sends $/cancelRequest and resolves null.
        final Completer<Object?> never = Completer<Object?>();
        f.server.registerRequestHandler(
          'textDocument/semanticTokens/full',
          (JsonRpcRequest _) => never.future,
        );
        final int beforeCancel = f.server
            .requestsFor('textDocument/semanticTokens/full')
            .length;
        final CancellationTokenSource source = CancellationTokenSource();
        final Future<SemanticTokens?> pending = provider
            .provideDocumentSemanticTokens(f.document, source.token);
        await waitFor(
          () =>
              f.server.requestsFor('textDocument/semanticTokens/full').length >
              beforeCancel,
          description: 'semantic tokens request reaches the server',
        );
        final Object requestId = f.server
            .requestsFor('textDocument/semanticTokens/full')
            .last
            .id;
        source.cancel();
        expect(await pending, isNull);
        await waitFor(
          () => f.server.notificationsFor(r'$/cancelRequest').isNotEmpty,
          description: 'cancel notification reaches the server',
        );
        expect(
          f.server.notificationsFor(r'$/cancelRequest').last.paramsMap,
          <String, Object?>{'id': requestId},
        );

        // Stale response: document changes while the request is in flight.
        final Completer<Object?> stale = Completer<Object?>();
        f.server.registerRequestHandler(
          'textDocument/semanticTokens/full',
          (JsonRpcRequest _) => stale.future,
        );
        final int beforeStale = f.server
            .requestsFor('textDocument/semanticTokens/full')
            .length;
        final Future<SemanticTokens?> stalePending = provider
            .provideDocumentSemanticTokens(f.document, liveToken());
        await waitFor(
          () =>
              f.server.requestsFor('textDocument/semanticTokens/full').length >
              beforeStale,
          description: 'stale request reaches the server',
        );
        f.document.applyEdits(insertOp(1, 1, '// x\n'));
        await pumpLsp();
        stale.complete(<String, Object?>{
          'resultId': 'stale',
          'data': <int>[0, 0, 4, 0, 0],
        });
        expect(await stalePending, isNull);

        // The dropped result did not populate delta state: next call is full.
        f.server.registerRequestHandler(
          'textDocument/semanticTokens/full',
          (JsonRpcRequest _) => <String, Object?>{
            'resultId': 'fresh',
            'data': <int>[0, 0, 4, 0, 0],
          },
        );
        final SemanticTokens? fresh = await provider
            .provideDocumentSemanticTokens(f.document, liveToken());
        expect(fresh!.data.single.tokenType, 'namespace');
        expect(
          f.server.requestsFor('textDocument/semanticTokens/full/delta'),
          isEmpty,
        );
      },
    );
  });

  group('document color', () {
    test('colors and color presentations with converted params', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);
      final LspDocumentColorProvider provider = f.features.documentColors;
      expect(provider.supportsColor, isTrue);

      final List<MonacoColorInformation>? colors = await provider
          .provideDocumentColors(f.document, liveToken());
      expect(f.server.requestsFor('textDocument/documentColor'), hasLength(1));
      expect(f.singleParams('textDocument/documentColor'), <String, Object?>{
        'textDocument': <String, Object?>{'uri': bridgeUri},
      });
      expect(colors, hasLength(1));
      expect(colors!.single.range, Range(1, 1, 1, 8));
      expect(colors.single.color, const MonacoColor(0xFFFF8000));

      final List<LspColorPresentation>? presentations = await provider
          .provideColorPresentations(
            f.document,
            const MonacoColor(0xFFFF8000),
            Range(1, 1, 1, 8),
            liveToken(),
          );
      expect(
        f.server.requestsFor('textDocument/colorPresentation'),
        hasLength(1),
      );
      expect(
        f.singleParams('textDocument/colorPresentation'),
        <String, Object?>{
          'textDocument': <String, Object?>{'uri': bridgeUri},
          'color': <String, Object?>{
            'red': 1.0,
            'green': 128 / 255.0,
            'blue': 0.0,
            'alpha': 1.0,
          },
          'range': range(0, 0, 0, 7),
        },
      );
      expect(presentations, hasLength(1));
      expect(presentations!.single.label, '#FF8000');
      expect(presentations.single.textEdit!.newText, '#FF8000');
      expect(presentations.single.textEdit!.range, Range(1, 1, 1, 8));
      expect(
        presentations.single.additionalTextEdits.single.newText,
        '// color',
      );
    });

    test('capability gating, empty/null and error', () async {
      final Map<String, Object?> noProvider = allFeatureCapabilities()
        ..remove('colorProvider');
      final BridgeFixture off = await startBridge(capabilities: noProvider);
      addTearDown(off.dispose);
      expect(
        await off.features.documentColors.provideDocumentColors(
          off.document,
          liveToken(),
        ),
        isNull,
      );
      expect(
        await off.features.documentColors.provideColorPresentations(
          off.document,
          const MonacoColor(0xFFFF0000),
          Range(1, 1, 1, 2),
          liveToken(),
        ),
        isNull,
      );
      expect(off.server.requestsFor('textDocument/documentColor'), isEmpty);
      expect(off.server.requestsFor('textDocument/colorPresentation'), isEmpty);

      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);
      f.server.registerRequestHandler(
        'textDocument/documentColor',
        (JsonRpcRequest _) => <Object?>[],
      );
      final List<MonacoColorInformation>? empty = await f
          .features
          .documentColors
          .provideDocumentColors(f.document, liveToken());
      expect(empty, isNotNull);
      expect(empty, isEmpty);
      f.server.registerRequestHandler(
        'textDocument/documentColor',
        (JsonRpcRequest _) => null,
      );
      expect(
        await f.features.documentColors.provideDocumentColors(
          f.document,
          liveToken(),
        ),
        isNull,
      );
      f.server.registerRequestHandler(
        'textDocument/colorPresentation',
        (JsonRpcRequest _) => throw const LspResponseError(-32603, 'no color'),
      );
      final Object? error = await captureThrown(
        f.features.documentColors.provideColorPresentations(
          f.document,
          const MonacoColor(0xFFFF0000),
          Range(1, 1, 1, 2),
          liveToken(),
        ),
      );
      expect(error, isA<LspFeatureException>());
      expect(
        (error! as LspFeatureException).method,
        'textDocument/colorPresentation',
      );
    });
  });

  group('linked editing', () {
    test('ranges, wordPattern and capability gating', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);
      expect(f.features.linkedEditing.supportsLinkedEditing, isTrue);

      final LinkedEditingRanges? ranges = await f.features.linkedEditing
          .provideLinkedEditingRanges(
            f.document,
            const Position(1, 7),
            liveToken(),
          );
      expect(
        f.singleParams('textDocument/linkedEditingRange'),
        <String, Object?>{
          'textDocument': <String, Object?>{'uri': bridgeUri},
          'position': pos(0, 6),
        },
      );
      expect(ranges, isNotNull);
      expect(ranges!.ranges, <Range>[Range(1, 6, 1, 10), Range(2, 3, 2, 7)]);
      expect(ranges.wordPatternSource, '[A-Za-z]+');
      expect(ranges.wordPattern!.hasMatch('main'), isTrue);

      final Map<String, Object?> noProvider = allFeatureCapabilities()
        ..remove('linkedEditingRangeProvider');
      final BridgeFixture off = await startBridge(capabilities: noProvider);
      addTearDown(off.dispose);
      expect(
        await off.features.linkedEditing.provideLinkedEditingRanges(
          off.document,
          const Position(1, 7),
          liveToken(),
        ),
        isNull,
      );
      expect(
        off.server.requestsFor('textDocument/linkedEditingRange'),
        isEmpty,
      );

      f.server.registerRequestHandler(
        'textDocument/linkedEditingRange',
        (JsonRpcRequest _) => null,
      );
      expect(
        await f.features.linkedEditing.provideLinkedEditingRanges(
          f.document,
          const Position(1, 7),
          liveToken(),
        ),
        isNull,
      );

      f.server.registerRequestHandler(
        'textDocument/linkedEditingRange',
        (JsonRpcRequest _) => <Object?>[],
      );
      Object? malformed = await captureThrown(
        f.features.linkedEditing.provideLinkedEditingRanges(
          f.document,
          const Position(1, 7),
          liveToken(),
        ),
      );
      expect(malformed, isA<LspFeatureException>());
      expect((malformed! as LspFeatureException).cause, isA<FormatException>());
    });
  });

  group('workspace symbols', () {
    test(
      'query params, Location and uri-only locations, gating/errors',
      () async {
        final BridgeFixture f = await startBridge();
        addTearDown(f.dispose);

        final List<WorkspaceSymbol>? symbols = await f.features.workspaceSymbols
            .provideWorkspaceSymbols('main', liveToken());
        expect(f.server.requestsFor('workspace/symbol'), hasLength(1));
        expect(f.singleParams('workspace/symbol'), <String, Object?>{
          'query': 'main',
        });
        expect(symbols, hasLength(2));
        expect(symbols![0].name, 'main');
        expect(symbols[0].kind, 'function');
        expect(symbols[0].containerName, 'Main');
        expect(symbols[0].location.uri, bridgeUri);
        expect(symbols[0].location.range, Range(1, 6, 1, 10));
        expect(symbols[1].name, 'Other');
        expect(symbols[1].kind, 'class');
        expect(symbols[1].location.uri, bridgeOtherUri);
        // LSP 3.17 `{uri}`-only location: fallback 1:1 range (documented gap).
        expect(symbols[1].location.range, Range(1, 1, 1, 1));

        final Map<String, Object?> noProvider = allFeatureCapabilities()
          ..remove('workspaceSymbolProvider');
        final BridgeFixture off = await startBridge(capabilities: noProvider);
        addTearDown(off.dispose);
        expect(
          await off.features.workspaceSymbols.provideWorkspaceSymbols(
            'x',
            liveToken(),
          ),
          isNull,
        );
        expect(off.server.requestsFor('workspace/symbol'), isEmpty);

        f.server.registerRequestHandler(
          'workspace/symbol',
          (JsonRpcRequest _) => <Object?>[],
        );
        final List<WorkspaceSymbol>? empty = await f.features.workspaceSymbols
            .provideWorkspaceSymbols('none', liveToken());
        expect(empty, isNotNull);
        expect(empty, isEmpty);

        f.server.registerRequestHandler(
          'workspace/symbol',
          (JsonRpcRequest _) => null,
        );
        expect(
          await f.features.workspaceSymbols.provideWorkspaceSymbols(
            'none',
            liveToken(),
          ),
          isNull,
        );

        f.server.registerRequestHandler(
          'workspace/symbol',
          (JsonRpcRequest _) => throw const LspResponseError(-32603, 'boom'),
        );
        final Object? error = await captureThrown(
          f.features.workspaceSymbols.provideWorkspaceSymbols('x', liveToken()),
        );
        expect(error, isA<LspFeatureException>());
        expect((error! as LspFeatureException).method, 'workspace/symbol');

        // A pre-cancelled token sends nothing.
        final CancellationTokenSource cancelled = CancellationTokenSource()
          ..cancel();
        expect(
          await f.features.workspaceSymbols.provideWorkspaceSymbols(
            'x',
            cancelled.token,
          ),
          isNull,
        );
      },
    );
  });

  group('executeCommand', () {
    test('server command is sent back with arguments; local command runs '
        'through the host handler; unknown commands are rejected', () async {
      final List<List<Object?>> localCalls = <List<Object?>>[];
      final BridgeFixture f = await startBridge(
        options: LspLanguageFeatureOptions(
          localCommandHandler: (String command, List<Object?> arguments) async {
            localCalls.add(<Object?>[command, ...arguments]);
            return 'local-result';
          },
        ),
      );
      addTearDown(f.dispose);

      expect(f.features.commandPolicy.serverCommands, <String>{
        'fix.apply',
        'tool.run',
      });

      final LspCommandExecution server = await f.features.executeCommand(
        'tool.run',
        arguments: <Object?>[1, 'x'],
      );
      expect(server.kind, LspCommandKind.server);
      expect(server.executed, isTrue);
      expect(server.sentToServer, isTrue);
      expect(server.error, isNull);
      expect(f.server.requestsFor('workspace/executeCommand'), hasLength(1));
      expect(f.singleParams('workspace/executeCommand'), <String, Object?>{
        'command': 'tool.run',
        'arguments': <Object?>[1, 'x'],
      });
      expect(server.result, <String, Object?>{
        'ok': true,
        'command': 'tool.run',
        'arguments': <Object?>[1, 'x'],
      });

      // No arguments: the `arguments` key is omitted.
      final LspCommandExecution noArgs = await f.features.executeCommand(
        'fix.apply',
      );
      expect(noArgs.kind, LspCommandKind.server);
      expect(noArgs.executed, isTrue);
      expect(
        f.server.lastRequestParams('workspace/executeCommand'),
        <String, Object?>{'command': 'fix.apply'},
      );
      expect(f.server.requestsFor('workspace/executeCommand'), hasLength(2));

      // Default local allowlist commands go to the host, never the server.
      final LspCommandExecution local = await f.features.executeCommand(
        'editor.action.triggerSuggest',
        arguments: <Object?>['suggest'],
      );
      expect(local.kind, LspCommandKind.local);
      expect(local.executed, isTrue);
      expect(local.sentToServer, isFalse);
      expect(local.result, 'local-result');
      expect(localCalls, <List<Object?>>[
        <Object?>['editor.action.triggerSuggest', 'suggest'],
      ]);
      expect(f.server.requestsFor('workspace/executeCommand'), hasLength(2));

      // Unknown commands are rejected without a request or local call.
      final LspCommandExecution rejected = await f.features.executeCommand(
        'evil.command',
        arguments: <Object?>[1],
      );
      expect(rejected.kind, LspCommandKind.rejected);
      expect(rejected.executed, isFalse);
      expect(rejected.sentToServer, isFalse);
      expect(f.server.requestsFor('workspace/executeCommand'), hasLength(2));
      expect(localCalls, hasLength(1));

      // Pre-cancelled token: nothing runs.
      final CancellationTokenSource cancelled = CancellationTokenSource()
        ..cancel();
      final LspCommandExecution cancelledExecution = await f.features
          .executeCommand('tool.run', token: cancelled.token);
      expect(cancelledExecution.kind, LspCommandKind.rejected);
      expect(f.server.requestsFor('workspace/executeCommand'), hasLength(2));
    });

    test('extra local allowlist, server errors, capability gating and shutdown', () async {
      final List<String> calls = <String>[];
      final BridgeFixture f = await startBridge(
        options: LspLanguageFeatureOptions(
          allowedLocalCommands: const <String>{'host.custom'},
          localCommandHandler: (String command, List<Object?> arguments) {
            calls.add(command);
            if (command == 'host.fail') throw StateError('local boom');
            return 'ok';
          },
        ),
      );
      addTearDown(f.dispose);

      final LspCommandExecution custom = await f.features.executeCommand(
        'host.custom',
      );
      expect(custom.kind, LspCommandKind.local);
      expect(custom.result, 'ok');
      expect(calls, <String>['host.custom']);

      // Server error is reported on the execution, not thrown.
      f.server.registerRequestHandler(
        'workspace/executeCommand',
        (JsonRpcRequest _) =>
            throw const LspResponseError(-32603, 'server boom'),
      );
      final LspCommandExecution failed = await f.features.executeCommand(
        'tool.run',
      );
      expect(failed.kind, LspCommandKind.server);
      expect(failed.executed, isFalse);
      expect(failed.error, isA<LspFeatureException>());
      expect(failed.error!.method, 'workspace/executeCommand');
      expect(failed.error!.errorCode, -32603);

      // Local handler failure is also reported, not thrown.
      final BridgeFixture failing = await startBridge(
        options: LspLanguageFeatureOptions(
          allowedLocalCommands: const <String>{'host.fail'},
          localCommandHandler: (String command, List<Object?> arguments) {
            throw StateError('local boom');
          },
        ),
      );
      addTearDown(failing.dispose);
      final LspCommandExecution localFailed = await failing.features
          .executeCommand('host.fail');
      expect(localFailed.kind, LspCommandKind.local);
      expect(localFailed.executed, isFalse);
      expect(localFailed.error, isA<LspFeatureException>());
      expect(localFailed.error!.cause, isA<StateError>());

      // Capability without executeCommandProvider: nothing is a server command.
      final Map<String, Object?> noCommands = allFeatureCapabilities()
        ..remove('executeCommandProvider');
      final BridgeFixture off = await startBridge(capabilities: noCommands);
      addTearDown(off.dispose);
      final LspCommandExecution notDeclared = await off.features.executeCommand(
        'tool.run',
      );
      expect(notDeclared.kind, LspCommandKind.rejected);
      expect(off.server.requestsFor('workspace/executeCommand'), isEmpty);

      // After shutdown a server command is rejected without a request.
      await f.client.shutdown();
      await pumpLsp();
      final LspCommandExecution afterShutdown = await f.features.executeCommand(
        'tool.run',
      );
      expect(afterShutdown.kind, LspCommandKind.rejected);
      expect(f.server.requestsFor('workspace/executeCommand'), hasLength(1));
    });
  });

  group('pull diagnostics', () {
    test('full and unchanged reports with params, related documents and '
        'version/capability gating', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);

      final LspPullDiagnosticsResult? full = await f.features.pullDiagnostics(
        f.document,
        liveToken(),
      );
      expect(f.server.requestsFor('textDocument/diagnostic'), hasLength(1));
      expect(f.singleParams('textDocument/diagnostic'), <String, Object?>{
        'textDocument': <String, Object?>{'uri': bridgeUri},
      });
      expect(full, isNotNull);
      expect(full!.kind, LspDocumentDiagnosticReportKind.full);
      expect(full.resultId, 'diag-1');
      expect(full.items, hasLength(2));
      expect(full.items[0].message, 'bad main');
      expect(full.items[0].severity, LspDiagnosticSeverity.error);
      expect(full.items[0].toMarkerData().range, Range(1, 1, 1, 5));
      expect(full.items[0].toMarkerData().source, 'fake');
      expect(full.items[1].severity, LspDiagnosticSeverity.warning);
      expect(full.items[1].tags, <int>[1]);

      final LspPullDiagnosticsResult? unchanged = await f.features
          .pullDiagnostics(f.document, liveToken(), previousResultId: 'diag-1');
      expect(
        f.server.lastRequestParams('textDocument/diagnostic'),
        <String, Object?>{
          'textDocument': <String, Object?>{'uri': bridgeUri},
          'previousResultId': 'diag-1',
        },
      );
      expect(unchanged!.isUnchanged, isTrue);
      expect(unchanged.resultId, 'diag-1');
      expect(unchanged.items, isEmpty);

      f.server.registerRequestHandler(
        'textDocument/diagnostic',
        (JsonRpcRequest _) => <String, Object?>{
          'kind': 'full',
          'resultId': 'diag-2',
          'items': <Object?>[
            <String, Object?>{
              'range': range(0, 0, 0, 1),
              'severity': 3,
              'message': 'info',
            },
          ],
          'relatedDocuments': <String, Object?>{
            'file:///Related.dart': <String, Object?>{
              'kind': 'full',
              'resultId': 'related-1',
              'items': <Object?>[
                <String, Object?>{
                  'range': range(1, 0, 1, 2),
                  'severity': 2,
                  'message': 'related warn',
                },
              ],
            },
          },
        },
      );
      final LspPullDiagnosticsResult? related = await f.features
          .pullDiagnostics(f.document, liveToken());
      expect(related!.relatedDocuments.keys, <String>['file:///Related.dart']);
      expect(
        related.relatedDocuments['file:///Related.dart']!.items.single.message,
        'related warn',
      );

      // Capability gating: no diagnosticProvider -> no request.
      final Map<String, Object?> noProvider = allFeatureCapabilities()
        ..remove('diagnosticProvider');
      final BridgeFixture off = await startBridge(capabilities: noProvider);
      addTearDown(off.dispose);
      expect(off.features.supportsPullDiagnostics, isFalse);
      expect(
        await off.features.pullDiagnostics(off.document, liveToken()),
        isNull,
      );
      expect(off.server.requestsFor('textDocument/diagnostic'), isEmpty);
    });

    test('null/error/malformed and stale-version drops', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);

      f.server.registerRequestHandler(
        'textDocument/diagnostic',
        (JsonRpcRequest _) => null,
      );
      expect(await f.features.pullDiagnostics(f.document, liveToken()), isNull);

      f.server.registerRequestHandler(
        'textDocument/diagnostic',
        (JsonRpcRequest _) => <String, Object?>{'kind': 'full'},
      );
      final Object? malformed = await captureThrown(
        f.features.pullDiagnostics(f.document, liveToken()),
      );
      expect(malformed, isA<LspFeatureException>());
      expect(
        (malformed! as LspFeatureException).method,
        'textDocument/diagnostic',
      );
      expect((malformed as LspFeatureException).cause, isA<FormatException>());

      f.server.registerRequestHandler(
        'textDocument/diagnostic',
        (JsonRpcRequest _) => throw const LspResponseError(-32603, 'boom'),
      );
      final Object? error = await captureThrown(
        f.features.pullDiagnostics(f.document, liveToken()),
      );
      expect(error, isA<LspFeatureException>());
      expect((error! as LspFeatureException).errorCode, -32603);

      // Stale response: the report computed for the previous version is
      // dropped.
      final Completer<Object?> stale = Completer<Object?>();
      f.server.registerRequestHandler(
        'textDocument/diagnostic',
        (JsonRpcRequest _) => stale.future,
      );
      final int beforeStale = f.server
          .requestsFor('textDocument/diagnostic')
          .length;
      final Future<LspPullDiagnosticsResult?> pending = f.features
          .pullDiagnostics(f.document, liveToken());
      await waitFor(
        () =>
            f.server.requestsFor('textDocument/diagnostic').length >
            beforeStale,
        description: 'pull request reaches the server',
      );
      f.document.applyEdits(insertOp(1, 1, '// x\n'));
      await pumpLsp();
      stale.complete(<String, Object?>{
        'kind': 'full',
        'resultId': 'stale',
        'items': <Object?>[],
      });
      expect(await pending, isNull);
    });
  });

  group('document links (rich + resolve)', () {
    test('detailed links preserve data; resolve sends it back', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);
      final LspDocumentLinkProvider provider = f.features.documentLinks;
      expect(provider.supportsResolve, isTrue);

      final List<LspDocumentLink>? links = await provider
          .provideDocumentLinksDetailed(f.document, liveToken());
      expect(f.server.requestsFor('textDocument/documentLink'), hasLength(1));
      expect(f.singleParams('textDocument/documentLink'), <String, Object?>{
        'textDocument': <String, Object?>{'uri': bridgeUri},
      });
      expect(links, hasLength(1));
      expect(links!.single.range, Range(1, 6, 1, 10));
      expect(links.single.target, bridgeOtherUri);
      expect(links.single.tooltip, 'other');
      expect(links.single.data, <String, Object?>{'resolve': true});

      final LspDocumentLink? resolved = await provider.resolveDocumentLink(
        f.document,
        links.single,
        liveToken(),
      );
      expect(f.server.requestsFor('documentLink/resolve'), hasLength(1));
      expect(f.singleParams('documentLink/resolve'), <String, Object?>{
        'range': range(0, 5, 0, 9),
        'target': bridgeOtherUri,
        'tooltip': 'other',
        'data': <String, Object?>{'resolve': true},
      });
      expect(resolved!.tooltip, 'resolved tooltip');
      expect(resolved.target, bridgeOtherUri);
      expect(resolved.data, <String, Object?>{'resolve': true});

      // Existing projection still drops data.
      final List<MonacoDocumentLink>? plain = await provider
          .provideDocumentLinks(f.document, liveToken());
      expect(plain!.single.range, Range(1, 6, 1, 10));
      expect(plain.single.target, bridgeOtherUri);
    });

    test('resolve gating and capability gating', () async {
      final Map<String, Object?> noResolve = allFeatureCapabilities()
        ..['documentLinkProvider'] = true;
      final BridgeFixture noResolveFixture = await startBridge(
        capabilities: noResolve,
      );
      addTearDown(noResolveFixture.dispose);
      expect(noResolveFixture.features.documentLinks.supportsResolve, isFalse);
      final List<LspDocumentLink>? links = await noResolveFixture
          .features
          .documentLinks
          .provideDocumentLinksDetailed(noResolveFixture.document, liveToken());
      expect(links, hasLength(1));
      expect(
        await noResolveFixture.features.documentLinks.resolveDocumentLink(
          noResolveFixture.document,
          links!.single,
          liveToken(),
        ),
        isNull,
      );
      expect(
        noResolveFixture.server.requestsFor('documentLink/resolve'),
        isEmpty,
      );

      final Map<String, Object?> noProvider = allFeatureCapabilities()
        ..remove('documentLinkProvider');
      final BridgeFixture off = await startBridge(capabilities: noProvider);
      addTearDown(off.dispose);
      expect(
        await off.features.documentLinks.provideDocumentLinksDetailed(
          off.document,
          liveToken(),
        ),
        isNull,
      );
      expect(
        await off.features.documentLinks.resolveDocumentLink(
          off.document,
          LspDocumentLink(range: Range(1, 1, 1, 1)),
          liveToken(),
        ),
        isNull,
      );
      expect(off.server.requestsFor('textDocument/documentLink'), isEmpty);
      expect(off.server.requestsFor('documentLink/resolve'), isEmpty);
    });
  });

  group('shutdown', () {
    test(
      'new providers answer null and send no request after shutdown',
      () async {
        final BridgeFixture f = await startBridge();
        addTearDown(f.dispose);
        await f.client.shutdown();
        await pumpLsp();
        expect(f.client.state, LspClientState.stopped);

        final Map<String, int> before = <String, int>{
          for (final String engine in <String>[
            'textDocument/codeLens',
            'textDocument/inlayHint',
            'textDocument/semanticTokens/full',
            'textDocument/documentColor',
            'textDocument/linkedEditingRange',
            'workspace/symbol',
            'workspace/executeCommand',
            'textDocument/diagnostic',
          ])
            engine: f.server.requestsFor(engine).length,
        };

        expect(
          await f.features.codeLenses.provideCodeLensesDetailed(
            f.document,
            liveToken(),
          ),
          isNull,
        );
        expect(
          await f.features.inlayHints.provideInlayHintsDetailed(
            f.document,
            Range(1, 1, 2, 1),
            liveToken(),
          ),
          isNull,
        );
        expect(
          await f.features.semanticTokens.provideDocumentSemanticTokens(
            f.document,
            liveToken(),
          ),
          isNull,
        );
        expect(
          await f.features.documentColors.provideDocumentColors(
            f.document,
            liveToken(),
          ),
          isNull,
        );
        expect(
          await f.features.linkedEditing.provideLinkedEditingRanges(
            f.document,
            const Position(1, 7),
            liveToken(),
          ),
          isNull,
        );
        expect(
          await f.features.workspaceSymbols.provideWorkspaceSymbols(
            'x',
            liveToken(),
          ),
          isNull,
        );
        expect(
          await f.features.pullDiagnostics(f.document, liveToken()),
          isNull,
        );
        expect(
          (await f.features.executeCommand('tool.run')).kind,
          LspCommandKind.rejected,
        );

        for (final MapEntry<String, int> entry in before.entries) {
          expect(
            f.server.requestsFor(entry.key),
            hasLength(entry.value),
            reason: '${entry.key} must not be sent after shutdown',
          );
        }
      },
    );
  });
}
