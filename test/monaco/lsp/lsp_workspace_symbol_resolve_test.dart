// Upstream-derived tests for the LSP workspace-symbol resolve bridge (F-49).
//
// References:
//  * LSP 3.17 `workspace/symbol.md`: `WorkspaceSymbol` (`tags`, `data`,
//    `location: Location | {uri}`), `WorkspaceSymbolOptions.resolveProvider`,
//    and the resolve request method `workspaceSymbol/resolve` (not
//    `workspace/symbol/resolve`).
//  * vscode-languageclient `client/src/common/workspaceSymbol.ts`: a
//    `resolveWorkspaceSymbol` is only registered when
//    `options.resolveProvider === true`.
//  * vscode-languageclient `protocolWorkspaceSymbol.ts` / `codeConverter.ts`
//    `asWorkspaceSymbol`: `data` and `hasRange` survive the round trip; a
//    uri-only location is re-encoded as `{uri}` only.
//  * VS Code `extHostLanguageFeatures.ts:824-880` (`NavigateTypeAdapter`) and
//    `mainThreadLanguageFeatures.ts:499-519`: the resolve uses the cached
//    original symbol and merges the resolved fields over it.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/document_symbol.dart'
    show documentSymbolTagDeprecated;
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/navigation.dart';
import 'package:semi_design_flutter/src/monaco/language/workspace_symbol.dart';
import 'package:semi_design_flutter/src/monaco/lsp/lsp.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

import 'support/lsp_language_test_support.dart';
import 'support/lsp_test_utils.dart';

CancellationToken liveToken() => CancellationTokenSource().token;

Map<String, Object?> _pos(int line, int character) => <String, Object?>{
  'line': line,
  'character': character,
};

Map<String, Object?> _range(
  int startLine,
  int startCharacter,
  int endLine,
  int endCharacter,
) => <String, Object?>{
  'start': _pos(startLine, startCharacter),
  'end': _pos(endLine, endCharacter),
};

Map<String, Object?> _rangedSymbol({
  String name = 'before',
  int kind = 12,
  List<Object?> tags = const <Object?>[1],
  String containerName = 'Old',
  String uri = bridgeUri,
  Map<String, Object?> range = const <String, Object?>{},
  Object? data,
}) => <String, Object?>{
  'name': name,
  'kind': kind,
  'tags': tags,
  'containerName': containerName,
  'location': <String, Object?>{
    'uri': uri,
    'range': range.isEmpty ? _range(0, 5, 0, 9) : range,
  },
  'data': ?data,
};

Map<String, Object?> _resolvedSymbol({
  String name = 'after',
  int kind = 5,
  List<Object?>? tags = const <Object?>[1],
  String? containerName = 'New',
  String uri = bridgeOtherUri,
  Map<String, Object?>? range,
}) => <String, Object?>{
  'name': name,
  'kind': kind,
  'tags': ?tags,
  'containerName': ?containerName,
  'location': <String, Object?>{
    'uri': uri,
    'range': range ?? _range(3, 2, 3, 8),
  },
};

WorkspaceSymbol _hostSymbol({
  String name = 'direct',
  String? kind = 'function',
  String? containerName,
  String uri = bridgeUri,
  Range? range,
  Set<String> tags = const <String>{},
  Object? data,
  bool hasRange = true,
}) => WorkspaceSymbol(
  name: name,
  kind: kind,
  containerName: containerName,
  location: MonacoLocation(uri: uri, range: range ?? Range(1, 6, 1, 10)),
  tags: tags,
  data: data,
  hasRange: hasRange,
);

class _WorkspaceSymbolBinding {
  _WorkspaceSymbolBinding(this.fixture, {bool requireServerCapability = true}) {
    binding = LspLanguageFeatureBinding(
      features: fixture.features,
      services: LspLanguageServiceSet(workspaceSymbols: service),
      requireServerCapability: requireServerCapability,
    );
    binding.attach();
  }

  final BridgeFixture fixture;
  final WorkspaceSymbolService service = WorkspaceSymbolService();
  late final LspLanguageFeatureBinding binding;

  Future<void> dispose() async {
    binding.detach();
    await fixture.dispose();
  }
}

MonacoEditorController _controllerFor(BridgeFixture fixture) =>
    MonacoEditorController(model: fixture.document, languageId: 'dart');

void main() {
  group('workspace symbol converters (LSP 3.17 fields)', () {
    test('fromJson preserves tags, data and a ranged location; toJson '
        'round-trips the same object', () {
      final Map<String, Object?> raw = <String, Object?>{
        'name': 'main',
        'kind': 12,
        'tags': <Object?>[1],
        'containerName': 'Main',
        'location': <String, Object?>{
          'uri': bridgeUri,
          'range': _range(0, 5, 0, 9),
        },
        'data': <String, Object?>{
          'token': 7,
          'nested': <Object?>['a', 2],
        },
      };
      final WorkspaceSymbol symbol = lspWorkspaceSymbolFromJson(raw);

      expect(symbol.name, 'main');
      expect(symbol.kind, 'function');
      expect(symbol.containerName, 'Main');
      expect(symbol.location.uri, bridgeUri);
      expect(symbol.location.range, Range(1, 6, 1, 10));
      expect(symbol.tags, <String>{documentSymbolTagDeprecated});
      expect(symbol.isDeprecated, isTrue);
      expect(symbol.data, <String, Object?>{
        'token': 7,
        'nested': <Object?>['a', 2],
      });
      expect(symbol.hasRange, isTrue);
      expect(lspWorkspaceSymbolToJson(symbol), raw);
    });

    test('uri-only location keeps the fallback range, hasRange=false, and '
        're-encodes as {uri} only', () {
      final WorkspaceSymbol symbol = lspWorkspaceSymbolFromJson(
        <String, Object?>{
          'name': 'Other',
          'kind': 5,
          'location': <String, Object?>{'uri': bridgeOtherUri},
          'data': 'opaque-1',
        },
      );

      expect(symbol.kind, 'class');
      expect(symbol.hasRange, isFalse);
      // Documented gap: MonacoLocation always has a range.
      expect(symbol.location.range, Range(1, 1, 1, 1));
      expect(symbol.data, 'opaque-1');
      expect(lspWorkspaceSymbolToJson(symbol), <String, Object?>{
        'name': 'Other',
        'kind': 5,
        'location': <String, Object?>{'uri': bridgeOtherUri},
        'data': 'opaque-1',
      });
    });

    test('tags map 1 to deprecated, unknown tags are ignored and empty '
        'containerName is omitted on re-encoding', () {
      final WorkspaceSymbol symbol = lspWorkspaceSymbolFromJson(
        <String, Object?>{
          'name': 'x',
          'kind': 12,
          'tags': <Object?>[1, 99, 'unknown'],
          'containerName': '',
          'location': <String, Object?>{
            'uri': bridgeUri,
            'range': _range(0, 0, 0, 1),
          },
        },
      );

      expect(symbol.tags, <String>{documentSymbolTagDeprecated});
      expect(symbol.isDeprecated, isTrue);
      final Map<String, Object?> encoded = lspWorkspaceSymbolToJson(symbol);
      expect(encoded['tags'], <Object?>[1]);
      expect(encoded.containsKey('containerName'), isFalse);
      expect(encoded.containsKey('data'), isFalse);
      expect(encoded['location'], <String, Object?>{
        'uri': bridgeUri,
        'range': _range(0, 0, 0, 1),
      });
    });

    test(
      'a malformed tags value is a FormatException; absent tags are empty',
      () {
        expect(
          () => lspWorkspaceSymbolFromJson(<String, Object?>{
            'name': 'x',
            'kind': 5,
            'location': <String, Object?>{'uri': bridgeUri},
            'tags': 'deprecated',
          }),
          throwsFormatException,
        );
        final WorkspaceSymbol plain = lspWorkspaceSymbolFromJson(
          <String, Object?>{
            'name': 'x',
            'kind': 5,
            'location': <String, Object?>{'uri': bridgeUri},
          },
        );
        expect(plain.tags, isEmpty);
        expect(plain.isDeprecated, isFalse);
        expect(plain.data, isNull);
      },
    );

    test('kind names round-trip through every LSP code; null/unknown falls '
        'back to Property (7)', () {
      for (int code = 1; code <= 26; code++) {
        final String name = lspSymbolKindToName(code)!;
        expect(lspSymbolKindFromName(name), code, reason: 'kind=$name');
      }
      expect(lspSymbolKindFromName('enumMember'), 22);
      expect(lspSymbolKindFromName('typeParameter'), 26);
      expect(lspSymbolKindFromName(null), 7);
      expect(lspSymbolKindFromName('no-such-kind'), 7);
      expect(lspWorkspaceSymbolToJson(_hostSymbol(kind: null))['kind'], 7);
    });
  });

  group('LspWorkspaceSymbolProvider.resolveWorkspaceSymbol', () {
    test('sends workspaceSymbol/resolve with data/tags/location and converts '
        'the resolved location, range, containerName and kind', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);
      final Map<String, Object?> data = <String, Object?>{
        'id': 41,
        'kind': 'symbol',
      };
      f.server.registerRequestHandler(
        'workspace/symbol',
        (JsonRpcRequest _) => <Object?>[_rangedSymbol(data: data)],
      );
      f.server.registerRequestHandler(
        'workspaceSymbol/resolve',
        (JsonRpcRequest _) => _resolvedSymbol(),
      );

      expect(f.features.supportsWorkspaceSymbolResolve, isTrue);
      expect(f.features.workspaceSymbols.supportsResolve, isTrue);
      expect(
        f.features.workspaceSymbols.supportsWorkspaceSymbolResolve,
        isTrue,
      );

      final List<WorkspaceSymbol>? symbols = await f.features.workspaceSymbols
          .provideWorkspaceSymbols('main', liveToken());
      expect(symbols, hasLength(1));
      final WorkspaceSymbol unresolved = symbols!.single;
      expect(unresolved.data, data);
      expect(unresolved.tags, <String>{documentSymbolTagDeprecated});

      final WorkspaceSymbol? resolved = await f.features.workspaceSymbols
          .resolveWorkspaceSymbol(unresolved, liveToken());

      // LSP 3.17 request method is camelCase `workspaceSymbol/resolve`.
      expect(f.server.requestsFor('workspaceSymbol/resolve'), hasLength(1));
      expect(f.server.requestsFor('workspace/symbol/resolve'), isEmpty);
      expect(f.singleParams('workspaceSymbol/resolve'), <String, Object?>{
        'name': 'before',
        'kind': 12,
        'tags': <Object?>[1],
        'containerName': 'Old',
        'location': <String, Object?>{
          'uri': bridgeUri,
          'range': _range(0, 5, 0, 9),
        },
        'data': <String, Object?>{'id': 41, 'kind': 'symbol'},
      });

      expect(resolved, isNotNull);
      expect(resolved!.name, 'after');
      expect(resolved.kind, 'class');
      expect(resolved.containerName, 'New');
      expect(resolved.location.uri, bridgeOtherUri);
      expect(resolved.location.range, Range(4, 3, 4, 9));
      expect(resolved.hasRange, isTrue);
      expect(resolved.tags, <String>{documentSymbolTagDeprecated});
      expect(resolved.isDeprecated, isTrue);
      // The server omitted `data`: the request's opaque data survives.
      expect(resolved.data, data);
    });

    test('a uri-only unresolved symbol sends {uri} only; resolved fields are '
        'converted and the opaque data/tags survive', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);
      f.server.registerRequestHandler(
        'workspace/symbol',
        (JsonRpcRequest _) => <Object?>[
          <String, Object?>{
            'name': 'Other',
            'kind': 5,
            'tags': <Object?>[1],
            'location': <String, Object?>{'uri': bridgeOtherUri},
            'data': 'opaque-1',
          },
        ],
      );
      f.server.registerRequestHandler(
        'workspaceSymbol/resolve',
        (JsonRpcRequest _) => <String, Object?>{
          'name': 'OtherResolved',
          'kind': 12,
          'containerName': 'Resolved',
          'location': <String, Object?>{
            'uri': bridgeOtherUri,
            'range': _range(6, 1, 6, 5),
          },
        },
      );

      final List<WorkspaceSymbol>? symbols = await f.features.workspaceSymbols
          .provideWorkspaceSymbols('other', liveToken());
      final WorkspaceSymbol unresolved = symbols!.single;
      expect(unresolved.hasRange, isFalse);

      final WorkspaceSymbol? resolved = await f.features.workspaceSymbols
          .resolveWorkspaceSymbol(unresolved, liveToken());

      expect(f.singleParams('workspaceSymbol/resolve'), <String, Object?>{
        'name': 'Other',
        'kind': 5,
        'tags': <Object?>[1],
        // No synthesized range is sent for a uri-only location.
        'location': <String, Object?>{'uri': bridgeOtherUri},
        'data': 'opaque-1',
      });
      expect(resolved, isNotNull);
      expect(resolved!.name, 'OtherResolved');
      expect(resolved.kind, 'function');
      expect(resolved.containerName, 'Resolved');
      expect(resolved.location.uri, bridgeOtherUri);
      expect(resolved.location.range, Range(7, 2, 7, 6));
      expect(resolved.hasRange, isTrue);
      expect(resolved.tags, <String>{documentSymbolTagDeprecated});
      expect(resolved.data, 'opaque-1');
    });

    test('omitted tags/containerName/data are overlaid from the request; '
        'resolved ones overwrite', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);
      f.server.registerRequestHandler(
        'workspace/symbol',
        (JsonRpcRequest _) => <Object?>[
          _rangedSymbol(
            name: 'keep',
            containerName: 'KeepContainer',
            data: <String, Object?>{'keep': true},
          ),
        ],
      );
      f.server.registerRequestHandler(
        'workspaceSymbol/resolve',
        (JsonRpcRequest _) => <String, Object?>{
          'name': 'renamed',
          'kind': 13,
          'location': <String, Object?>{
            'uri': bridgeUri,
            'range': _range(1, 2, 1, 8),
          },
        },
      );

      final WorkspaceSymbol unresolved =
          (await f.features.workspaceSymbols.provideWorkspaceSymbols(
            'q',
            liveToken(),
          ))!.single;
      final WorkspaceSymbol resolved = (await f.features.workspaceSymbols
          .resolveWorkspaceSymbol(unresolved, liveToken()))!;

      expect(resolved.name, 'renamed');
      expect(resolved.kind, 'variable');
      // Omitted in the response → still from the request object.
      expect(resolved.containerName, 'KeepContainer');
      expect(resolved.tags, <String>{documentSymbolTagDeprecated});
      expect(resolved.data, <String, Object?>{'keep': true});
      expect(resolved.location.range, Range(2, 3, 2, 9));

      // Explicit resolved values overwrite the request's.
      f.server.registerRequestHandler(
        'workspaceSymbol/resolve',
        (JsonRpcRequest _) =>
            _resolvedSymbol(tags: <Object?>[1], containerName: 'Winner'),
      );
      final WorkspaceSymbol winner = (await f.features.workspaceSymbols
          .resolveWorkspaceSymbol(unresolved, liveToken()))!;
      expect(winner.containerName, 'Winner');
      expect(winner.kind, 'class');
    });

    test(
      'a null resolve result (or the server returning null) yields null',
      () async {
        final BridgeFixture f = await startBridge();
        addTearDown(f.dispose);
        final WorkspaceSymbol symbol =
            (await f.features.workspaceSymbols.provideWorkspaceSymbols(
              'q',
              liveToken(),
            ))!.first;

        f.server.registerRequestHandler(
          'workspaceSymbol/resolve',
          (JsonRpcRequest _) => null,
        );
        expect(
          await f.features.workspaceSymbols.resolveWorkspaceSymbol(
            symbol,
            liveToken(),
          ),
          isNull,
        );
        expect(f.server.requestsFor('workspaceSymbol/resolve'), hasLength(1));
      },
    );
  });

  group('workspace symbol resolve capability detection', () {
    test('workspaceSymbolProvider.resolveProvider === true is required; no '
        'request is sent otherwise', () async {
      final BridgeFixture on = await startBridge();
      addTearDown(on.dispose);
      expect(on.features.supportsWorkspaceSymbolResolve, isTrue);
      expect(on.features.workspaceSymbols.supportsResolve, isTrue);

      final List<Object?> disabledCapabilities = <Object?>[
        // A boolean capability advertises `workspace/symbol` only.
        true,
        <String, Object?>{'resolveProvider': false},
        <String, Object?>{'workDoneProgress': true},
        <String, Object?>{'resolveProvider': 'yes'},
        null,
      ];
      for (final Object? capability in disabledCapabilities) {
        final Map<String, Object?> caps = allFeatureCapabilities();
        if (capability == null) {
          caps.remove('workspaceSymbolProvider');
        } else {
          caps['workspaceSymbolProvider'] = capability;
        }
        final BridgeFixture f = await startBridge(capabilities: caps);
        addTearDown(f.dispose);

        expect(
          f.features.supportsWorkspaceSymbolResolve,
          isFalse,
          reason: 'workspaceSymbolProvider=$capability',
        );
        expect(
          f.features.workspaceSymbols.supportsResolve,
          isFalse,
          reason: 'workspaceSymbolProvider=$capability',
        );
        expect(
          f.features.workspaceSymbols.supportsWorkspaceSymbolResolve,
          isFalse,
          reason: 'workspaceSymbolProvider=$capability',
        );

        final WorkspaceSymbol symbol = _hostSymbol(data: 'd');
        expect(
          await f.features.workspaceSymbols.resolveWorkspaceSymbol(
            symbol,
            liveToken(),
          ),
          isNull,
          reason: 'workspaceSymbolProvider=$capability',
        );
        expect(
          f.server.requestsFor('workspaceSymbol/resolve'),
          isEmpty,
          reason: 'workspaceSymbolProvider=$capability',
        );

        if (capability == null) {
          // The provider feature itself is absent as well.
          expect(f.features.workspaceSymbols.supportsWorkspaceSymbols, isFalse);
          expect(
            await f.features.workspaceSymbols.provideWorkspaceSymbols(
              'q',
              liveToken(),
            ),
            isNull,
          );
          expect(f.server.requestsFor('workspace/symbol'), isEmpty);
        }
      }
    });

    test('shutdown disables resolve and sends no request', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);
      final WorkspaceSymbol symbol =
          (await f.features.workspaceSymbols.provideWorkspaceSymbols(
            'q',
            liveToken(),
          ))!.first;
      await f.client.shutdown();
      await pumpLsp();

      expect(f.features.supportsWorkspaceSymbolResolve, isFalse);
      expect(f.features.workspaceSymbols.supportsResolve, isFalse);
      expect(
        await f.features.workspaceSymbols.resolveWorkspaceSymbol(
          symbol,
          liveToken(),
        ),
        isNull,
      );
      expect(f.server.requestsFor('workspaceSymbol/resolve'), isEmpty);
    });
  });

  group('workspace symbol resolve errors and cancellation', () {
    test('server error and malformed response throw LspFeatureException with '
        'the workspaceSymbol/resolve method', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);
      final WorkspaceSymbol symbol =
          (await f.features.workspaceSymbols.provideWorkspaceSymbols(
            'q',
            liveToken(),
          ))!.first;

      f.server.registerRequestHandler(
        'workspaceSymbol/resolve',
        (JsonRpcRequest _) =>
            throw const LspResponseError(-32603, 'resolve failed'),
      );
      final Object? rawError = await captureThrown(
        f.features.workspaceSymbols.resolveWorkspaceSymbol(symbol, liveToken()),
      );
      expect(rawError, isA<LspFeatureException>());
      final LspFeatureException error = rawError! as LspFeatureException;
      expect(error.method, 'workspaceSymbol/resolve');
      expect(error.errorCode, -32603);
      expect(error.cause, isA<LspResponseError>());

      f.server.registerRequestHandler(
        'workspaceSymbol/resolve',
        (JsonRpcRequest _) => <Object?>['not-an-object'],
      );
      final Object? rawMalformed = await captureThrown(
        f.features.workspaceSymbols.resolveWorkspaceSymbol(symbol, liveToken()),
      );
      expect(rawMalformed, isA<LspFeatureException>());
      final LspFeatureException malformed =
          rawMalformed! as LspFeatureException;
      expect(malformed.method, 'workspaceSymbol/resolve');
      expect(malformed.cause, isA<FormatException>());

      // Response object with a malformed location range is malformed too.
      f.server.registerRequestHandler(
        'workspaceSymbol/resolve',
        (JsonRpcRequest _) => <String, Object?>{
          'name': 'broken',
          'kind': 5,
          'location': <String, Object?>{
            'uri': bridgeUri,
            'range': <String, Object?>{'start': 3},
          },
        },
      );
      final Object? badRange = await captureThrown(
        f.features.workspaceSymbols.resolveWorkspaceSymbol(symbol, liveToken()),
      );
      expect(badRange, isA<LspFeatureException>());
      expect((badRange! as LspFeatureException).cause, isA<FormatException>());
    });

    test('server -32800 cancel maps to null, not an error', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);
      final WorkspaceSymbol symbol =
          (await f.features.workspaceSymbols.provideWorkspaceSymbols(
            'q',
            liveToken(),
          ))!.first;
      f.server.registerRequestHandler(
        'workspaceSymbol/resolve',
        (JsonRpcRequest _) =>
            throw const LspRequestCancelled('server cancelled'),
      );
      expect(
        await f.features.workspaceSymbols.resolveWorkspaceSymbol(
          symbol,
          liveToken(),
        ),
        isNull,
      );
    });

    test('a pre-cancelled token sends nothing; in-flight cancellation sends '
        r'$/cancelRequest and resolves null', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);
      final WorkspaceSymbol symbol =
          (await f.features.workspaceSymbols.provideWorkspaceSymbols(
            'q',
            liveToken(),
          ))!.first;

      final CancellationTokenSource pre = CancellationTokenSource()..cancel();
      expect(
        await f.features.workspaceSymbols.resolveWorkspaceSymbol(
          symbol,
          pre.token,
        ),
        isNull,
      );
      expect(f.server.requestsFor('workspaceSymbol/resolve'), isEmpty);

      final Completer<Object?> never = Completer<Object?>();
      f.server.registerRequestHandler(
        'workspaceSymbol/resolve',
        (JsonRpcRequest _) => never.future,
      );
      final CancellationTokenSource source = CancellationTokenSource();
      final Future<WorkspaceSymbol?> pending = f.features.workspaceSymbols
          .resolveWorkspaceSymbol(symbol, source.token);
      await waitFor(
        () => f.server.requestsFor('workspaceSymbol/resolve').isNotEmpty,
        description: 'workspaceSymbol/resolve request reaches the server',
      );
      final Object requestId = f.server
          .requestsFor('workspaceSymbol/resolve')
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
    });
  });

  group('workspace symbol resolve through the cache/service', () {
    test('WorkspaceSymbolAdapter caches tags/data/hasRange and resolves the '
        'cached original symbol', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);
      final Map<String, Object?> data = <String, Object?>{'id': 'cached'};
      f.server.registerRequestHandler(
        'workspace/symbol',
        (JsonRpcRequest _) => <Object?>[
          _rangedSymbol(name: 'alpha', data: data),
          <String, Object?>{
            'name': 'beta',
            'kind': 5,
            'location': <String, Object?>{'uri': bridgeOtherUri},
            'data': 'beta-data',
          },
        ],
      );
      f.server.registerRequestHandler(
        'workspaceSymbol/resolve',
        (JsonRpcRequest _) => _resolvedSymbol(name: 'alphaResolved'),
      );

      final WorkspaceSymbolAdapter adapter = WorkspaceSymbolAdapter(
        f.features.workspaceSymbols,
      );
      final WorkspaceSymbolsDto dto = await adapter.provideWorkspaceSymbols(
        'q',
        liveToken(),
      );
      expect(dto.cacheId, 1);
      expect(dto.symbols, hasLength(2));
      // The cached/revived symbols keep the transport fields.
      expect(dto.symbols[0].tags, <String>{documentSymbolTagDeprecated});
      expect(dto.symbols[0].data, data);
      expect(dto.symbols[0].hasRange, isTrue);
      expect(dto.symbols[0].cacheId, <int>[1, 0]);
      expect(dto.symbols[1].data, 'beta-data');
      expect(dto.symbols[1].hasRange, isFalse);
      expect(dto.symbols[1].cacheId, <int>[1, 1]);

      // A caller copy with the same cache id but different data: the adapter
      // must resolve the cached original's data, not the caller's copy.
      final WorkspaceSymbol tampered = WorkspaceSymbol(
        name: 'alpha',
        kind: 'function',
        containerName: 'Old',
        location: dto.symbols[0].location,
        cacheId: const <int>[1, 0],
        data: 'caller-copy',
      );
      final WorkspaceSymbol? resolved = await adapter.resolveWorkspaceSymbol(
        tampered,
        liveToken(),
      );
      expect(f.singleParams('workspaceSymbol/resolve')['data'], data);
      expect(resolved, isNotNull);
      expect(resolved!.name, 'alphaResolved');
      expect(resolved.kind, 'class');
      expect(resolved.cacheId, <int>[1, 0]);
      expect(resolved.data, data);
      expect(resolved.tags, <String>{documentSymbolTagDeprecated});
      expect(resolved.hasRange, isTrue);

      // Releasing the session makes the next resolve a cache miss: null and
      // no request.
      adapter.releaseWorkspaceSymbols(1);
      expect(adapter.cache.sessionCount, 0);
      expect(
        await adapter.resolveWorkspaceSymbol(dto.symbols[0], liveToken()),
        isNull,
      );
      expect(f.server.requestsFor('workspaceSymbol/resolve'), hasLength(1));
    });

    test('WorkspaceSymbolService integration: capability, cache id, merge, '
        'data-keyed cache and single live session', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);
      final List<Map<String, Object?>> resolveParams = <Map<String, Object?>>[];
      final Map<String, Object?> alphaData = <String, Object?>{
        'id': 'alpha',
        'n': 1,
      };
      f.server.registerRequestHandler(
        'workspace/symbol',
        (JsonRpcRequest _) => <Object?>[
          _rangedSymbol(
            name: 'alpha',
            kind: 12,
            containerName: 'Alpha',
            data: alphaData,
          ),
          <String, Object?>{
            'name': 'beta',
            'kind': 5,
            'location': <String, Object?>{'uri': bridgeOtherUri},
            'data': 'beta-data',
          },
        ],
      );
      f.server.registerRequestHandler('workspaceSymbol/resolve', (
        JsonRpcRequest request,
      ) {
        final Map<String, Object?> params =
            request.paramsMap ?? const <String, Object?>{};
        resolveParams.add(params);
        final Object? data = params['data'];
        return <String, Object?>{
          'name': '${params['name']}Resolved',
          'kind': data is Map ? 5 : 12,
          'containerName': 'Resolved',
          'location': <String, Object?>{
            'uri': bridgeOtherUri,
            'range': _range(4, 0, 4, 4),
          },
        };
      });

      final _WorkspaceSymbolBinding m = _WorkspaceSymbolBinding(f);
      addTearDown(m.dispose);
      final MonacoEditorController controller = _controllerFor(f);
      addTearDown(controller.dispose);

      final List<WorkspaceSymbolItem> items = await m.service
          .provideWorkspaceSymbols(controller: controller, query: 'q');
      expect(items.map((WorkspaceSymbolItem i) => i.symbol.name), <String>[
        'alpha',
        'beta',
      ]);
      expect(items.every((WorkspaceSymbolItem i) => i.canResolve), isTrue);
      final WorkspaceSymbolItem alpha = items[0];
      final WorkspaceSymbolItem beta = items[1];
      // Provider order is [alpha, beta]; the cache id follows that order.
      expect(alpha.symbol.cacheId, <int>[1, 0]);
      expect(beta.symbol.cacheId, <int>[1, 1]);
      expect(alpha.symbol.data, alphaData);
      expect(alpha.symbol.tags, <String>{documentSymbolTagDeprecated});
      expect(alpha.symbol.hasRange, isTrue);
      expect(beta.symbol.hasRange, isFalse);
      expect(beta.symbol.data, 'beta-data');

      final WorkspaceSymbolCachedProvider wrapper =
          alpha.provider as WorkspaceSymbolCachedProvider;
      expect(wrapper, isA<WorkspaceSymbolResolveProvider>());
      expect(wrapper.lastResultId, 1);
      expect(wrapper.adapter.cache.sessionCount, 1);

      // Resolve alpha through the service's resolver wrapper. Passing a copy
      // with the same cache id but other data proves the cache (keyed by
      // [sessionId, itemIndex]) supplies the original `data`.
      final WorkspaceSymbolResolveProvider resolver =
          alpha.provider as WorkspaceSymbolResolveProvider;
      final WorkspaceSymbol resolvedAlpha = (await resolver
          .resolveWorkspaceSymbol(
            WorkspaceSymbol(
              name: alpha.symbol.name,
              kind: alpha.symbol.kind,
              containerName: alpha.symbol.containerName,
              location: alpha.symbol.location,
              cacheId: alpha.symbol.cacheId,
              data: 'caller-copy',
            ),
            liveToken(),
          ))!;
      expect(resolveParams, hasLength(1));
      expect(resolveParams.single['data'], alphaData);
      expect(resolveParams.single['tags'], <Object?>[1]);
      expect(resolveParams.single['containerName'], 'Alpha');
      expect(resolveParams.single['location'], <String, Object?>{
        'uri': bridgeUri,
        'range': _range(0, 5, 0, 9),
      });
      expect(resolvedAlpha.name, 'alphaResolved');
      expect(resolvedAlpha.kind, 'class');
      expect(resolvedAlpha.containerName, 'Resolved');
      expect(resolvedAlpha.location.uri, bridgeOtherUri);
      expect(resolvedAlpha.location.range, Range(5, 1, 5, 5));
      expect(resolvedAlpha.cacheId, <int>[1, 0]);
      expect(resolvedAlpha.data, alphaData);
      expect(resolvedAlpha.tags, <String>{documentSymbolTagDeprecated});

      // Resolve beta (uri-only): the request sends {uri} only and its string
      // data, and the merged result keeps the data.
      final WorkspaceSymbol resolvedBeta = (await resolver
          .resolveWorkspaceSymbol(beta.symbol, liveToken()))!;
      expect(resolveParams, hasLength(2));
      expect(resolveParams.last['data'], 'beta-data');
      expect(resolveParams.last['location'], <String, Object?>{
        'uri': bridgeOtherUri,
      });
      expect(resolvedBeta.name, 'betaResolved');
      expect(resolvedBeta.kind, 'function');
      expect(resolvedBeta.data, 'beta-data');
      expect(resolvedBeta.hasRange, isTrue);
      expect(resolvedBeta.cacheId, <int>[1, 1]);

      // A new query replaces the single cached session.
      final List<WorkspaceSymbolItem> second = await m.service
          .provideWorkspaceSymbols(controller: controller, query: 'q');
      expect(wrapper.lastResultId, 2);
      expect(wrapper.adapter.cache.sessionCount, 1);
      expect(second[0].symbol.cacheId, <int>[2, 0]);
      expect(
        await resolver.resolveWorkspaceSymbol(alpha.symbol, liveToken()),
        isNull,
      );
      expect(resolveParams, hasLength(2));

      final WorkspaceSymbol freshBeta = (await resolver.resolveWorkspaceSymbol(
        second[1].symbol,
        liveToken(),
      ))!;
      expect(resolveParams, hasLength(3));
      expect(resolveParams.last['data'], 'beta-data');
      expect(freshBeta.name, 'betaResolved');
      expect(freshBeta.cacheId, <int>[2, 1]);
    });

    test(
      'without resolveProvider the cached provider reports canResolve '
      'false and resolve returns the symbol unchanged without a request',
      () async {
        final Map<String, Object?> caps = allFeatureCapabilities()
          ..['workspaceSymbolProvider'] = <String, Object?>{
            'resolveProvider': false,
          };
        final BridgeFixture f = await startBridge(capabilities: caps);
        addTearDown(f.dispose);
        final _WorkspaceSymbolBinding m = _WorkspaceSymbolBinding(f);
        addTearDown(m.dispose);
        final MonacoEditorController controller = _controllerFor(f);
        addTearDown(controller.dispose);

        final List<WorkspaceSymbolItem> items = await m.service
            .provideWorkspaceSymbols(controller: controller, query: 'q');
        expect(items, isNotEmpty);
        for (final WorkspaceSymbolItem item in items) {
          expect(item.canResolve, isFalse);
        }
        final WorkspaceSymbolItem item = items.first;
        final WorkspaceSymbol? resolved =
            await (item.provider as WorkspaceSymbolResolveProvider)
                .resolveWorkspaceSymbol(item.symbol, liveToken());
        // Upstream NavigateTypeAdapter returns the symbol unchanged when the
        // provider has no resolve method; no request is sent.
        expect(resolved, same(item.symbol));
        expect(f.server.requestsFor('workspaceSymbol/resolve'), isEmpty);
      },
    );

    test('requireServerCapability:false still gates resolve at the provider '
        'level and reports canResolve false', () async {
      final BridgeFixture f = await startBridge(
        capabilities: <String, Object?>{'textDocumentSync': 2},
        registerHandlers: false,
      );
      addTearDown(f.dispose);
      final _WorkspaceSymbolBinding m = _WorkspaceSymbolBinding(
        f,
        requireServerCapability: false,
      );
      addTearDown(m.dispose);
      final MonacoEditorController controller = _controllerFor(f);
      addTearDown(controller.dispose);

      expect(m.binding.registrationCount, 1);
      final List<WorkspaceSymbolItem> items = await m.service
          .provideWorkspaceSymbols(controller: controller, query: 'q');
      expect(items, isEmpty);
      expect(f.server.requestsFor('workspace/symbol'), isEmpty);
      expect(
        m.service.registry.providersFor('dart').single,
        isA<LspWorkspaceSymbolProvider>(),
      );
      expect(
        await f.features.workspaceSymbols.resolveWorkspaceSymbol(
          _hostSymbol(data: 'd'),
          liveToken(),
        ),
        isNull,
      );
      expect(f.server.requestsFor('workspaceSymbol/resolve'), isEmpty);
    });
  });
}
