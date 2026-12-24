// Upstream-derived concurrency tests for JSON Schema handle loading:
// cross-call / cross-resolver in-flight dedupe and reset-during-load safety.
//
// Upstream: `vscode-json-languageservice@5.3.11`
// `JSONSchemaService.schemasById` / `SchemaHandle.getUnresolvedSchema` /
// `getResolvedSchema` / `clearSchema` / `onResourceChange` /
// `clearExternalSchemas` (`lib/esm/services/jsonSchemaService.js`).
//
//   * One `SchemaHandle` exists per normalized id; `getUnresolvedSchema()`
//     memoizes `loadSchema(uri)` in `unresolvedSchema`, so two concurrent
//     validations (same resource, same `$schema` on different resources, a
//     combined fileMatch branch, or a nested `$ref` target reached from two
//     different roots) share one host request. After completion the resolved
//     handle keeps serving that content until `resetSchema`/clear.
//   * `clearSchema()` returns `!!this.unresolvedSchema`, so `resetSchema` on a
//     pending load returns `true` once then `false`; it drops the promise and
//     the old completion does not repopulate the handle. Callers already
//     awaiting the old promise still receive the old result; the next
//     `getUnresolvedSchema()` starts a fresh request. The same holds for a
//     pending handle replaced by `configure()` -> `clearExternalSchemas()`.
//   * Resetting one handle leaves unrelated pending/cached handles alone, and
//     independent language services have independent handle maps.
//   * `getResolvedSchema()` memoizes the fully `$ref`-resolved schema promise
//     per handle: after a handle resolved, a later resolution reuses that
//     schema without re-running `resolveSchemaContent` or requesting a target
//     again; concurrent calls share the pending future. `resetSchema`/
//     `clearSchema` drop the memo of every cleared handle, `clearExternalSchemas`
//     drops all memos, and `getSchemaForResource`'s `cachedSchemaForResource`
//     reuses the last non-`$schema` resource's resolved future until any
//     `onResourceChange`, a new inline registration (`registerExternalSchema`),
//     or `clearExternalSchemas`.
//   * Because `resolveExternalLink` records `parentHandle.dependencies.add
//     (target)` only after the target's `unresolvedSchema` promise resolves,
//     resetting an in-flight nested `$ref` target does NOT clear a pending
//     parent handle: the old target completion finishes the parent with the
//     old content and caches its resolved schema, so the retry reuses the old
//     resolved parent without requesting the invalidated target. Once the
//     parent settled, the late dependency edge makes the next target reset
//     clear the parent too (both an inline `fileMatch` parent and a
//     host-loaded `$schema` parent are captured). A multi-`fileMatch` combined
//     handle is replaced on the retry (`addSchemaHandle`) and re-resolves its
//     branches, like the pending-branch reset scenario. Wave140 additionally
//     captures the combined nested in-flight reset (inline branch whose
//     `properties.x` `$ref` target is reset while pending, plus a remote branch):
//     upstream `resolveSchemaContent` mutates handles' `unresolvedSchema.schema`
//     in place, so the recreated combined handle re-resolves the already-mutated
//     inline branch (no `$ref` left -> no target reload, old content), while a
//     later reset of the settled target clears the branch and combined handle
//     and reloads both. The port matches via private per-handle working copies.
//   * (wave141) `configure(settings)` always calls `clearExternalSchemas()`
//     first (`jsonSchemaService.js:240-250`), then registers the new `schemas`
//     via `registerExternalSchema` (`228-237`): every external handle (cached
//     and pending loads, resolved memos, synthetic combined handles,
//     dependency edges and inline registrations) is replaced, the bundled
//     contributions are restored and only the new settings' inline bodies are
//     registered. The `configure` step op replays a settings change with a new
//     `schemas` list: a changed inline body whose remote `$schema` `$ref`
//     dependent reloads and resolves against the new content, an unrelated
//     external `fileMatch` handle is cleared and requested again, and a
//     multi-`fileMatch` combined handle plus its remote branch and resolved
//     memo are cleared even when the inline body is unchanged. The port treats
//     a changed inline body detected on per-call registration as this same
//     configure, while re-registering unchanged bodies stays incremental.
//   * (wave148) upstream `JSONValidation.configure` writes both switches on
//     every configure (`jsonValidation.js:14-19`: `validationEnabled =
//     raw.validate !== false`, `commentSeverity = raw.allowComments ?
//     undefined : Error`; Monaco `jsonDefaults` uses `validate: true,
//     allowComments: true`). `JsonLanguageService.configure(diagnostics:
//     null)` / omitted therefore resets `validate` and `allowComments` to
//     `true` instead of keeping a prior override, while the other persisted
//     diagnostics options stay as configured. The service sync methods keep
//     the stateless local path: passing the per-service cache conflicts with
//     two existing sync-local tests (`json_schema_loading_test` publisher sync
//     expects the no-service error after an async load; `json_schema_bundled_test`
//     sync validate keeps the bundled body after resetSchema + a failed async
//     retry). Direct `JsonSchemaResolver.resolve(cache:)` still reuses
//     completed memos only.
//
// Expected step transcripts (requests after every step, reset booleans,
// diagnostics) are captured from upstream by
// `tools/capture_schema_concurrency.mjs` into
// `reference/upstream_json_schema_concurrency_reference.json`. The reference
// replay below pins them against `JsonLanguageService`. The direct tests then
// assert the port's cache-level observables (`schemaCache.contains/length`),
// shared-cache vs independent-cache resolver behavior, per-resolver-session
// dedupe, a shared-cache caller with no request service joining a pending
// handle load, in-flight error/clear invalidation, the json-schema.org request
// URL rewrite, and (wave139) resolved-schema memoization: nested in-flight
// target reset parity, `cachedSchemaForResource` reuse/invalidation, new
// association registration replacing/re-resolving handles, and
// `resetSchemas` dropping completed memos, plus (wave140) the combined nested
// in-flight reset, changed inline association bodies replacing their handle
// (resolved memo/load dropped), and sync `JsonSchemaResolver.resolve` consulting
// completed memos only when an explicit cache is passed. The mixed inline/remote
// request order stays the wave137 LIFO / handle-promise order
// (`json_schema_interleaving_test.dart`); the concurrent replay scenario
// asserts it is unchanged by dedupe.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json.dart';

const String _project = 'file:///work/project';
const String _itemUri = '$_project/item.json';
const String _remoteUri = '$_project/remote.json';

Map<String, dynamic> _loadReference() {
  final File file = File(
    'test/monaco/languages/json/reference/'
    'upstream_json_schema_concurrency_reference.json',
  );
  return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
}

List<String> _messages(List<JsonDiagnostic> diagnostics) =>
    diagnostics.map((JsonDiagnostic d) => d.message).toList();

Future<void> _flush() async {
  // Timers run after the current microtask queue has drained, so every
  // promise reaction / nested load scheduled by the step has run by the second
  // timer.
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

/// Deferred host callback: records each request synchronously, returns a
/// promise settled only by an explicit [take] + complete/error.
class _DeferredHost {
  final List<String> calls = <String>[];
  final List<_PendingRequest> pending = <_PendingRequest>[];

  Future<String?> call(String uri) {
    calls.add(uri);
    final _PendingRequest request = _PendingRequest(uri);
    pending.add(request);
    return request.completer.future;
  }

  _PendingRequest take(String uri) {
    for (final _PendingRequest request in pending) {
      if (!request.settled && request.uri == uri) {
        request.settled = true;
        return request;
      }
    }
    throw StateError('no pending request for $uri');
  }
}

class _PendingRequest {
  _PendingRequest(this.uri);

  final String uri;
  final Completer<String?> completer = Completer<String?>();
  bool settled = false;
}

JsonLanguageService _service(
  List<Map<String, Object?>> associations,
  JsonSchemaRequestService? requestService, {
  JsonSchemaCache? cache,
}) {
  return JsonLanguageService(
    languageId: 'json',
    diagnostics: JsonDiagnosticsOptions.json.copyWith(
      schemaRequestService: requestService,
    ),
    schemas: <JsonSchemaAssociation>[
      for (final Map<String, Object?> entry in associations)
        JsonSchemaAssociation(
          uri: entry['uri'] as String,
          fileMatch:
              ((entry['fileMatch'] as List<dynamic>?) ?? const <dynamic>[])
                  .cast<String>(),
          schema: entry['schema'] == null
              ? null
              : Map<String, Object?>.from(entry['schema'] as Map),
        ),
    ],
    schemaCache: cache,
  );
}

Map<String, Object?> _remoteAssociation([String uri = _remoteUri]) {
  return <String, Object?>{
    'uri': uri,
    'fileMatch': <String>['*.json'],
  };
}

Map<String, Object?> _stringSchema([String property = 'a']) {
  return <String, Object?>{
    'type': 'object',
    'properties': <String, Object?>{
      property: <String, Object?>{'type': 'string'},
    },
  };
}

String _json(Object? value) => jsonEncode(value);

void main() {
  group('upstream concurrency reference', () {
    final Map<String, dynamic> reference = _loadReference();
    final List<Map<String, dynamic>> scenarios =
        (reference['scenarios'] as List<dynamic>).cast<Map<String, dynamic>>();

    test('capture has the expected scenarios and request observations', () {
      expect(scenarios, isNotEmpty);
      expect(
        scenarios.map((Map<String, dynamic> s) => s['name']),
        containsAll(<String>[
          'concurrent_same_service_same_filematch_remote_one_request',
          'concurrent_same_service_dollar_schema_different_resources_one_request',
          'concurrent_mixed_inline_remote_interleaving_preserved',
          'concurrent_two_root_schemas_shared_nested_target_one_load',
          'reset_during_pending_old_completion_ignored_then_retry_reloads',
          'reset_during_pending_retry_started_before_old_completion',
          'reset_pending_branch_keeps_other_branch_and_retry_reloads_only_it',
          'error_in_flight_reset_then_retry_succeeds',
          'clear_schemas_during_pending_old_completion_ignored_then_retry_reloads',
          'independent_services_have_independent_caches',
          'nested_inflight_target_reset_inline_parent_reuses_old_resolved',
          'nested_inflight_target_reset_remote_parent_reuses_old_resolved',
          'combined_nested_inflight_target_reset_reuses_mutated_inline_branch',
          'configure_changed_inline_body_reloads_dependent_remote_dollar_schema',
          'configure_clears_unrelated_external_filematch_handle',
          'configure_clears_combined_filematch_handles_and_resolved_memo',
        ]),
      );
    });

    for (final Map<String, dynamic> scenario in scenarios) {
      test('replays ${scenario['name']}', () async {
        final List<dynamic> rawServices = scenario['services'] as List<dynamic>;
        final List<_DeferredHost> hosts = <_DeferredHost>[
          for (final dynamic _ in rawServices) _DeferredHost(),
        ];
        final List<JsonLanguageService> services = <JsonLanguageService>[
          for (int i = 0; i < rawServices.length; i++)
            _service(
              (rawServices[i] as List<dynamic>)
                  .cast<Map<String, dynamic>>()
                  .map(
                    (Map<String, dynamic> entry) => <String, Object?>{
                      'uri': entry['uri'] as String,
                      'fileMatch':
                          ((entry['fileMatch'] as List<dynamic>?) ??
                                  const <dynamic>[])
                              .cast<String>(),
                      'schema': entry['schema'] == null
                          ? null
                          : Map<String, Object?>.from(entry['schema'] as Map),
                    },
                  )
                  .toList(),
              hosts[i].call,
            ),
        ];
        final List<int> lastCalls = List<int>.filled(hosts.length, 0);
        final Map<String, Future<List<JsonDiagnostic>>> handles =
            <String, Future<List<JsonDiagnostic>>>{};

        List<Map<String, Object?>> takeRequests() {
          final List<Map<String, Object?>> out = <Map<String, Object?>>[];
          for (int i = 0; i < hosts.length; i++) {
            final List<String> fresh = hosts[i].calls.sublist(lastCalls[i]);
            lastCalls[i] = hosts[i].calls.length;
            for (final String uri in fresh) {
              out.add(<String, Object?>{'service': i, 'uri': uri});
            }
          }
          return out;
        }

        for (final dynamic rawStep
            in (scenario['steps'] as List<dynamic>)
                .cast<Map<String, dynamic>>()) {
          final Map<String, dynamic> step = rawStep;
          final String op = step['op'] as String;
          final int serviceIndex = step['service'] as int? ?? 0;
          final _DeferredHost host = hosts[serviceIndex];
          final JsonLanguageService service = services[serviceIndex];
          final String reason = 'step ${_json(step)}';
          if (op == 'startValidate') {
            final String id = step['id'] as String;
            expect(handles.containsKey(id), isFalse, reason: reason);
            handles[id] = service.validateAsync(
              step['text'] as String,
              uri: step['uri'] as String,
            );
            await _flush();
            expect(takeRequests(), step['requests'], reason: reason);
          } else if (op == 'awaitValidate') {
            final String id = step['id'] as String;
            final Future<List<JsonDiagnostic>>? handle = handles.remove(id);
            expect(handle, isNotNull, reason: 'unknown validation id $id');
            final List<String> diagnostics = _messages(await handle!);
            await _flush();
            expect(diagnostics, step['diagnostics'], reason: reason);
            expect(takeRequests(), step['requests'], reason: reason);
          } else if (op == 'resetSchema') {
            final bool result = service.resetSchema(step['uri'] as String);
            await _flush();
            expect(result, step['result'], reason: reason);
            expect(takeRequests(), step['requests'], reason: reason);
          } else if (op == 'clearSchemas') {
            service.resetSchemas();
            await _flush();
            expect(takeRequests(), step['requests'], reason: reason);
          } else if (op == 'configure') {
            service.configure(
              schemas: <JsonSchemaAssociation>[
                for (final dynamic entry
                    in (step['schemas'] as List<dynamic>? ?? const <dynamic>[]))
                  JsonSchemaAssociation(
                    uri: (entry as Map<String, dynamic>)['uri'] as String,
                    fileMatch:
                        ((entry['fileMatch'] as List<dynamic>?) ??
                                const <dynamic>[])
                            .cast<String>(),
                    schema: entry['schema'] == null
                        ? null
                        : Map<String, Object?>.from(entry['schema'] as Map),
                  ),
              ],
            );
            await _flush();
            expect(takeRequests(), step['requests'], reason: reason);
          } else if (op == 'completeRequest' || op == 'failRequest') {
            final _PendingRequest request = host.take(step['uri'] as String);
            if (op == 'completeRequest') {
              request.completer.complete(step['content'] as String);
            } else {
              request.completer.completeError(
                Exception(step['error'] as String? ?? 'HTTP 500'),
              );
            }
            await _flush();
            expect(takeRequests(), step['requests'], reason: reason);
          } else {
            fail('unknown step op $op');
          }
        }
        expect(handles, isEmpty);
        for (final _DeferredHost host in hosts) {
          expect(
            host.pending.where((_PendingRequest r) => !r.settled),
            isEmpty,
          );
        }
      });
    }
  });

  group('cache-level in-flight dedupe', () {
    test('two concurrent validateAsync calls on one service share one request and the completion is cached', () async {
      final _DeferredHost host = _DeferredHost();
      final JsonLanguageService service = _service(<Map<String, Object?>>[
        _remoteAssociation(),
      ], host.call);
      final Future<List<JsonDiagnostic>> first = service.validateAsync(
        '{"a":1}',
        uri: _itemUri,
      );
      final Future<List<JsonDiagnostic>> second = service.validateAsync(
        '{"a":2}',
        uri: _itemUri,
      );
      await _flush();
      expect(host.calls, <String>[_remoteUri]);
      expect(
        host.pending.where((_PendingRequest r) => !r.settled),
        hasLength(1),
      );
      host.take(_remoteUri).completer.complete(_json(_stringSchema()));
      expect(_messages(await first), <String>[
        'Incorrect type. Expected "string".',
      ]);
      expect(_messages(await second), <String>[
        'Incorrect type. Expected "string".',
      ]);
      expect(service.schemaCache.contains(_remoteUri), isTrue);
      expect(service.schemaCache.length, 1);

      // The resolved handle is reused by a later call (no request).
      final List<JsonDiagnostic> third = await service.validateAsync(
        '{"a":3}',
        uri: _itemUri,
      );
      await _flush();
      expect(_messages(third), <String>['Incorrect type. Expected "string".']);
      expect(host.calls, <String>[_remoteUri]);
    });

    test(
      'two services sharing one JsonSchemaCache dedupe one remote load',
      () async {
        final JsonSchemaCache cache = JsonSchemaCache();
        final _DeferredHost host = _DeferredHost();
        final JsonLanguageService first = _service(
          <Map<String, Object?>>[_remoteAssociation()],
          host.call,
          cache: cache,
        );
        final JsonLanguageService second = _service(
          <Map<String, Object?>>[_remoteAssociation()],
          host.call,
          cache: cache,
        );
        final Future<List<JsonDiagnostic>> f1 = first.validateAsync(
          '{"a":1}',
          uri: _itemUri,
        );
        final Future<List<JsonDiagnostic>> f2 = second.validateAsync(
          '{"a":1}',
          uri: _itemUri,
        );
        await _flush();
        expect(host.calls, <String>[_remoteUri]);
        expect(
          host.pending.where((_PendingRequest r) => !r.settled),
          hasLength(1),
        );
        host.take(_remoteUri).completer.complete(_json(_stringSchema()));
        expect(_messages(await f1), <String>[
          'Incorrect type. Expected "string".',
        ]);
        expect(_messages(await f2), <String>[
          'Incorrect type. Expected "string".',
        ]);
        expect(cache.length, 1);
        expect(cache.contains(_remoteUri), isTrue);
      },
    );

    test('independent services have independent caches', () async {
      final _DeferredHost host1 = _DeferredHost();
      final _DeferredHost host2 = _DeferredHost();
      final JsonLanguageService service1 = _service(<Map<String, Object?>>[
        _remoteAssociation(),
      ], host1.call);
      final JsonLanguageService service2 = _service(<Map<String, Object?>>[
        _remoteAssociation(),
      ], host2.call);
      final Future<List<JsonDiagnostic>> f1 = service1.validateAsync(
        '{"a":1}',
        uri: _itemUri,
      );
      final Future<List<JsonDiagnostic>> f2 = service2.validateAsync(
        '{"a":1}',
        uri: _itemUri,
      );
      await _flush();
      expect(host1.calls, <String>[_remoteUri]);
      expect(host2.calls, <String>[_remoteUri]);
      host1.take(_remoteUri).completer.complete(_json(_stringSchema()));
      host2.take(_remoteUri).completer.complete(_json(_stringSchema()));
      expect(_messages(await f1), <String>[
        'Incorrect type. Expected "string".',
      ]);
      expect(_messages(await f2), <String>[
        'Incorrect type. Expected "string".',
      ]);
      expect(service1.schemaCache.length, 1);
      expect(service2.schemaCache.length, 1);
      // Resetting one service's cache does not invalidate the other's.
      expect(service1.resetSchema(_remoteUri), isTrue);
      expect(service1.schemaCache.contains(_remoteUri), isFalse);
      expect(service2.schemaCache.contains(_remoteUri), isTrue);
      final Future<List<JsonDiagnostic>> f3 = service2.validateAsync(
        '{"a":1}',
        uri: _itemUri,
      );
      await _flush();
      expect(_messages(await f3), <String>[
        'Incorrect type. Expected "string".',
      ]);
      expect(host2.calls, <String>[_remoteUri]);
    });

    test('concurrent JsonSchemaResolver.resolveAsync calls share an in-flight load only with a shared cache', () async {
      const String docText = '{"\$schema":"$_project/remote.json","a":1}';
      final _DeferredHost host = _DeferredHost();
      final JsonSchemaCache sharedCache = JsonSchemaCache();
      final Future<JsonSchemaResolution> shared1 =
          JsonSchemaResolver.resolveAsync(
            document: parseJson(docText),
            uri: '$_project/doc1.json',
            requestService: host.call,
            cache: sharedCache,
          );
      final Future<JsonSchemaResolution> shared2 =
          JsonSchemaResolver.resolveAsync(
            document: parseJson(docText),
            uri: '$_project/doc2.json',
            requestService: host.call,
            cache: sharedCache,
          );
      await _flush();
      expect(host.calls, <String>[_remoteUri]);
      expect(
        host.pending.where((_PendingRequest r) => !r.settled),
        hasLength(1),
      );
      host.take(_remoteUri).completer.complete(_json(_stringSchema()));
      final List<JsonSchemaResolution> shared = await Future.wait(
        <Future<JsonSchemaResolution>>[shared1, shared2],
      );
      expect(
        shared.map((JsonSchemaResolution r) => r.resolveErrors),
        everyElement(isEmpty),
      );
      expect(
        shared.map((JsonSchemaResolution r) => r.schemas),
        everyElement(hasLength(1)),
      );
      expect(sharedCache.length, 1);

      // Without a shared cache each call gets its own cache: two requests,
      // both started before either is settled (no serialization).
      final _DeferredHost independentHost = _DeferredHost();
      final Future<JsonSchemaResolution> independent1 =
          JsonSchemaResolver.resolveAsync(
            document: parseJson(docText),
            uri: '$_project/doc1.json',
            requestService: independentHost.call,
          );
      final Future<JsonSchemaResolution> independent2 =
          JsonSchemaResolver.resolveAsync(
            document: parseJson(docText),
            uri: '$_project/doc2.json',
            requestService: independentHost.call,
          );
      await _flush();
      expect(independentHost.calls, <String>[_remoteUri, _remoteUri]);
      expect(
        independentHost.pending.where((_PendingRequest r) => !r.settled),
        hasLength(2),
      );
      independentHost
          .take(_remoteUri)
          .completer
          .complete(_json(_stringSchema()));
      independentHost
          .take(_remoteUri)
          .completer
          .complete(_json(_stringSchema()));
      await Future.wait(<Future<JsonSchemaResolution>>[
        independent1,
        independent2,
      ]);
    });

    test('JsonSchemaRefResolver.resolveAsync dedupes per session; separate sessions request again', () async {
      const String shared = '$_project/shared.json';
      final List<String> calls = <String>[];
      Future<JsonSchemaRefLoad> loader(String uri) async {
        calls.add(uri);
        return const JsonSchemaRefLoad(
          schema: <String, Object?>{'type': 'string'},
        );
      }

      // One session: two refs to the same target share the session's
      // `_pendingAsyncHandles` entry.
      final JsonSchemaRefResolution sameSession =
          await JsonSchemaRefResolver.resolveAsync(
            <String, Object?>{
              'allOf': <Object?>[
                <String, Object?>{r'$ref': shared},
                <String, Object?>{r'$ref': shared},
              ],
            },
            schemaUri: 'schemaservice://combinedSchema/item',
            loadSchema: loader,
          );
      expect(sameSession.errors, isEmpty);
      expect(calls, <String>[shared]);
      calls.clear();

      // Two separate resolver sessions have no shared cache: each session
      // dedupes only its own pending handles, so the loader runs twice.
      await JsonSchemaRefResolver.resolveAsync(
        <String, Object?>{r'$ref': shared},
        schemaUri: '$_project/root.json',
        loadSchema: loader,
      );
      await JsonSchemaRefResolver.resolveAsync(
        <String, Object?>{r'$ref': shared},
        schemaUri: '$_project/root.json',
        loadSchema: loader,
      );
      expect(calls, <String>[shared, shared]);
    });

    test('concurrent loads of different remote schemas start without serialization and settle independently', () async {
      final _DeferredHost host = _DeferredHost();
      final JsonLanguageService service = _service(
        const <Map<String, Object?>>[],
        host.call,
      );
      final Future<List<JsonDiagnostic>> a = service.validateAsync(
        '{"\$schema":"$_project/a.json","a":1}',
        uri: '$_project/doc-a.json',
      );
      final Future<List<JsonDiagnostic>> b = service.validateAsync(
        '{"\$schema":"$_project/b.json","b":2}',
        uri: '$_project/doc-b.json',
      );
      await _flush();
      expect(host.calls, <String>['$_project/a.json', '$_project/b.json']);
      expect(
        host.pending.where((_PendingRequest r) => !r.settled),
        hasLength(2),
      );

      bool aDone = false;
      final Future<List<JsonDiagnostic>> trackedA = a.then((
        List<JsonDiagnostic> diagnostics,
      ) {
        aDone = true;
        return diagnostics;
      });
      host
          .take('$_project/a.json')
          .completer
          .complete(_json(_stringSchema('a')));
      await _flush();
      expect(aDone, isTrue);
      expect(host.calls, <String>['$_project/a.json', '$_project/b.json']);
      expect(
        host.pending.where((_PendingRequest r) => !r.settled).single.uri,
        '$_project/b.json',
      );
      host
          .take('$_project/b.json')
          .completer
          .complete(_json(_stringSchema('b')));
      expect(_messages(await trackedA), <String>[
        'Incorrect type. Expected "string".',
      ]);
      expect(_messages(await b), <String>[
        'Incorrect type. Expected "string".',
      ]);
      expect(service.schemaCache.length, 2);
    });

    test('a shared-cache caller without a request service awaits the pending host load', () async {
      final JsonSchemaCache cache = JsonSchemaCache();
      final _DeferredHost host = _DeferredHost();
      final JsonLanguageService hostService = _service(
        <Map<String, Object?>>[_remoteAssociation()],
        host.call,
        cache: cache,
      );
      final JsonLanguageService localService = _service(
        <Map<String, Object?>>[_remoteAssociation()],
        null,
        cache: cache,
      );
      final Future<List<JsonDiagnostic>> hosted = hostService.validateAsync(
        '{"a":1}',
        uri: _itemUri,
      );
      await _flush();
      expect(host.calls, <String>[_remoteUri]);

      // The second service has no request service of its own, but shares the
      // cache whose handle for this URI is already pending: upstream
      // `getOrAddSchemaHandle(id).getUnresolvedSchema()` would hand it the
      // existing promise rather than materializing a no-service error.
      final Future<List<JsonDiagnostic>> local = localService.validateAsync(
        '{"a":1}',
        uri: _itemUri,
      );
      await _flush();
      expect(host.calls, <String>[_remoteUri]);
      expect(cache.contains(_remoteUri), isFalse);
      host.take(_remoteUri).completer.complete(_json(_stringSchema()));
      expect(_messages(await hosted), <String>[
        'Incorrect type. Expected "string".',
      ]);
      expect(_messages(await local), <String>[
        'Incorrect type. Expected "string".',
      ]);
      expect(cache.contains(_remoteUri), isTrue);
      expect(cache.length, 1);
    });

    test('a shared-cache resolver without a request service awaits a pending nested target load', () async {
      const String bUri = '$_project/b.json';
      final JsonSchemaCache cache = JsonSchemaCache();
      final _DeferredHost host = _DeferredHost();
      final JsonLanguageService hostService = _service(
        const <Map<String, Object?>>[],
        host.call,
        cache: cache,
      );
      final JsonLanguageService localService = _service(
        <Map<String, Object?>>[
          <String, Object?>{
            'uri': '$_project/a.json',
            'fileMatch': <String>['*.json'],
            'schema': <String, Object?>{
              'type': 'object',
              'properties': <String, Object?>{
                'a': <String, Object?>{r'$ref': bUri},
              },
            },
          },
        ],
        null,
        cache: cache,
      );
      final Future<List<JsonDiagnostic>> hosted = hostService.validateAsync(
        '{"\$schema":"$bUri","a":1}',
        uri: '$_project/doc.json',
      );
      await _flush();
      expect(host.calls, <String>[bUri]);

      final Future<List<JsonDiagnostic>> local = localService.validateAsync(
        '{"a":1}',
        uri: _itemUri,
      );
      await _flush();
      // The inline `$ref` target joins the in-flight load instead of
      // reporting "No schema request service available".
      expect(host.calls, <String>[bUri]);
      host
          .take(bUri)
          .completer
          .complete(_json(<String, Object?>{'type': 'string'}));
      expect(_messages(await hosted), <String>[
        'Incorrect type. Expected "string".',
      ]);
      expect(_messages(await local), <String>[
        'Incorrect type. Expected "string".',
      ]);
      expect(cache.contains(bUri), isTrue);
      expect(cache.length, 1);
    });
  });

  group('reset during in-flight load', () {
    test('reset while pending: old completion is ignored by the cache and the retry reloads', () async {
      final _DeferredHost host = _DeferredHost();
      final JsonLanguageService service = _service(<Map<String, Object?>>[
        _remoteAssociation(),
      ], host.call);
      final Future<List<JsonDiagnostic>> first = service.validateAsync(
        '{"a":1}',
        uri: _itemUri,
      );
      await _flush();
      expect(host.calls, <String>[_remoteUri]);
      expect(service.schemaCache.contains(_remoteUri), isFalse);

      // Upstream `clearSchema()` returns `!!unresolvedSchema`: true for the
      // pending promise, false once it has been dropped.
      expect(service.resetSchema(_remoteUri), isTrue);
      expect(service.resetSchema(_remoteUri), isFalse);

      host.take(_remoteUri).completer.complete(_json(_stringSchema()));
      // The caller that already awaited the old promise keeps the old
      // result...
      expect(_messages(await first), <String>[
        'Incorrect type. Expected "string".',
      ]);
      // ...but the stale completion did not repopulate the cache.
      expect(service.schemaCache.contains(_remoteUri), isFalse);
      expect(service.schemaCache.length, 0);

      // Retry: a fresh request, and this one is cached.
      final Future<List<JsonDiagnostic>> second = service.validateAsync(
        '{"a":1}',
        uri: _itemUri,
      );
      await _flush();
      expect(host.calls, <String>[_remoteUri, _remoteUri]);
      host
          .take(_remoteUri)
          .completer
          .complete(
            _json(<String, Object?>{
              'type': 'object',
              'properties': <String, Object?>{
                'a': <String, Object?>{'type': 'number'},
              },
            }),
          );
      expect(_messages(await second), isEmpty);
      expect(service.schemaCache.contains(_remoteUri), isTrue);
      expect(service.schemaCache.length, 1);
    });

    test('reset while pending starts a second request immediately for a retry begun before the old completion', () async {
      final _DeferredHost host = _DeferredHost();
      final JsonLanguageService service = _service(<Map<String, Object?>>[
        _remoteAssociation(),
      ], host.call);
      final Future<List<JsonDiagnostic>> first = service.validateAsync(
        '{"a":1}',
        uri: _itemUri,
      );
      await _flush();
      expect(service.resetSchema(_remoteUri), isTrue);
      final Future<List<JsonDiagnostic>> second = service.validateAsync(
        '{"a":"x"}',
        uri: _itemUri,
      );
      await _flush();
      expect(host.calls, <String>[_remoteUri, _remoteUri]);
      expect(
        host.pending.where((_PendingRequest r) => !r.settled),
        hasLength(2),
      );

      // Complete the OLD request first: the old caller gets the old schema.
      host.take(_remoteUri).completer.complete(_json(_stringSchema()));
      expect(_messages(await first), <String>[
        'Incorrect type. Expected "string".',
      ]);
      // The new request is still pending (the old completion did not satisfy
      // or invalidate it).
      expect(service.schemaCache.contains(_remoteUri), isFalse);
      host
          .take(_remoteUri)
          .completer
          .complete(
            _json(<String, Object?>{
              'type': 'object',
              'properties': <String, Object?>{
                'a': <String, Object?>{'type': 'number'},
              },
            }),
          );
      expect(_messages(await second), <String>[
        'Incorrect type. Expected "number".',
      ]);
      expect(service.schemaCache.contains(_remoteUri), isTrue);
    });

    test('resetting one pending branch keeps the other branch cached and reloads only the reset one', () async {
      const String aUri = '$_project/a.json';
      const String bUri = '$_project/b.json';
      final _DeferredHost host = _DeferredHost();
      final JsonLanguageService service = _service(<Map<String, Object?>>[
        <String, Object?>{
          'uri': aUri,
          'fileMatch': <String>['*.json'],
        },
        <String, Object?>{
          'uri': bUri,
          'fileMatch': <String>['*.json'],
        },
      ], host.call);
      final Future<List<JsonDiagnostic>> first = service.validateAsync(
        '{"a":1,"b":2}',
        uri: _itemUri,
      );
      await _flush();
      // Combined branches start LIFO: b then a.
      expect(host.calls, <String>[bUri, aUri]);
      expect(service.resetSchema(aUri), isTrue);
      expect(service.resetSchema(aUri), isFalse);

      host.take(bUri).completer.complete(_json(_stringSchema('b')));
      host.take(aUri).completer.complete(_json(_stringSchema('a')));
      expect(_messages(await first), <String>[
        'Incorrect type. Expected "string".',
        'Incorrect type. Expected "string".',
      ]);
      expect(service.schemaCache.contains(aUri), isFalse);
      expect(service.schemaCache.contains(bUri), isTrue);

      final Future<List<JsonDiagnostic>> second = service.validateAsync(
        '{"a":1,"b":2}',
        uri: _itemUri,
      );
      await _flush();
      expect(host.calls, <String>[bUri, aUri, aUri]);
      host
          .take(aUri)
          .completer
          .complete(
            _json(<String, Object?>{
              'type': 'object',
              'properties': <String, Object?>{
                'a': <String, Object?>{'type': 'number'},
              },
            }),
          );
      expect(_messages(await second), <String>[
        'Incorrect type. Expected "string".',
      ]);
      expect(service.schemaCache.contains(aUri), isTrue);
      expect(service.schemaCache.contains(bUri), isTrue);
    });

    test('in-flight error after reset is not cached and the retry loads successfully', () async {
      final _DeferredHost host = _DeferredHost();
      final JsonLanguageService service = _service(<Map<String, Object?>>[
        _remoteAssociation(),
      ], host.call);
      final Future<List<JsonDiagnostic>> first = service.validateAsync(
        '{"a":1}',
        uri: _itemUri,
      );
      await _flush();
      expect(service.resetSchema(_remoteUri), isTrue);
      host.take(_remoteUri).completer.completeError(Exception('HTTP 500'));
      expect(_messages(await first), <String>[
        "Unable to load schema from '/work/project/remote.json': HTTP 500.",
      ]);
      expect(service.schemaCache.contains(_remoteUri), isFalse);
      expect(service.schemaCache.length, 0);

      final Future<List<JsonDiagnostic>> second = service.validateAsync(
        '{"a":1}',
        uri: _itemUri,
      );
      await _flush();
      expect(host.calls, <String>[_remoteUri, _remoteUri]);
      host.take(_remoteUri).completer.complete(_json(_stringSchema()));
      expect(_messages(await second), <String>[
        'Incorrect type. Expected "string".',
      ]);
      expect(service.schemaCache.contains(_remoteUri), isTrue);
    });

    test('resetSchemas while pending invalidates the late result and the retry reloads', () async {
      final _DeferredHost host = _DeferredHost();
      final JsonLanguageService service = _service(<Map<String, Object?>>[
        _remoteAssociation(),
      ], host.call);
      final Future<List<JsonDiagnostic>> first = service.validateAsync(
        '{"a":1}',
        uri: _itemUri,
      );
      await _flush();
      service.resetSchemas();
      host.take(_remoteUri).completer.complete(_json(_stringSchema()));
      expect(_messages(await first), <String>[
        'Incorrect type. Expected "string".',
      ]);
      expect(service.schemaCache.contains(_remoteUri), isFalse);
      expect(service.schemaCache.length, 0);

      final Future<List<JsonDiagnostic>> second = service.validateAsync(
        '{"a":1}',
        uri: _itemUri,
      );
      await _flush();
      expect(host.calls, <String>[_remoteUri, _remoteUri]);
      host
          .take(_remoteUri)
          .completer
          .complete(
            _json(<String, Object?>{
              'type': 'object',
              'properties': <String, Object?>{
                'a': <String, Object?>{'type': 'number'},
              },
            }),
          );
      expect(_messages(await second), isEmpty);
      expect(service.schemaCache.contains(_remoteUri), isTrue);
    });

    test('JsonSchemaCache.clear while pending invalidates the late result and the retry reloads', () async {
      final JsonSchemaCache cache = JsonSchemaCache();
      final _DeferredHost host = _DeferredHost();
      final JsonLanguageService service = _service(
        <Map<String, Object?>>[_remoteAssociation()],
        host.call,
        cache: cache,
      );
      final Future<List<JsonDiagnostic>> first = service.validateAsync(
        '{"a":1}',
        uri: _itemUri,
      );
      await _flush();
      cache.clear();
      host.take(_remoteUri).completer.complete(_json(_stringSchema()));
      expect(_messages(await first), <String>[
        'Incorrect type. Expected "string".',
      ]);
      expect(cache.contains(_remoteUri), isFalse);
      expect(cache.length, 0);

      final Future<List<JsonDiagnostic>> second = service.validateAsync(
        '{"a":1}',
        uri: _itemUri,
      );
      await _flush();
      expect(host.calls, <String>[_remoteUri, _remoteUri]);
      host.take(_remoteUri).completer.complete(_json(_stringSchema()));
      expect(_messages(await second), <String>[
        'Incorrect type. Expected "string".',
      ]);
      expect(cache.contains(_remoteUri), isTrue);
    });

    test('in-flight dedupe and reset use the rewritten json-schema.org request URL', () async {
      const String httpUri = 'http://json-schema.org/custom-schema.json';
      const String httpsUri = 'https://json-schema.org/custom-schema.json';
      final _DeferredHost host = _DeferredHost();
      final JsonLanguageService service = _service(<Map<String, Object?>>[
        <String, Object?>{
          'uri': httpUri,
          'fileMatch': <String>['*.json'],
        },
      ], host.call);
      final Future<List<JsonDiagnostic>> first = service.validateAsync(
        '{"a":1}',
        uri: _itemUri,
      );
      final Future<List<JsonDiagnostic>> second = service.validateAsync(
        '{"a":1}',
        uri: _itemUri,
      );
      await _flush();
      expect(host.calls, <String>[httpsUri]);
      // Resetting the normalized http handle clears the https load.
      expect(service.resetSchema(httpUri), isTrue);
      expect(service.resetSchema(httpsUri), isFalse);
      host.take(httpsUri).completer.complete(_json(_stringSchema()));
      expect(_messages(await first), <String>[
        'Incorrect type. Expected "string".',
      ]);
      expect(_messages(await second), <String>[
        'Incorrect type. Expected "string".',
      ]);
      expect(service.schemaCache.contains(httpUri), isFalse);

      final Future<List<JsonDiagnostic>> third = service.validateAsync(
        '{"a":1}',
        uri: _itemUri,
      );
      await _flush();
      expect(host.calls, <String>[httpsUri, httpsUri]);
      host
          .take(httpsUri)
          .completer
          .complete(
            _json(<String, Object?>{
              'type': 'object',
              'properties': <String, Object?>{
                'a': <String, Object?>{'type': 'number'},
              },
            }),
          );
      expect(_messages(await third), isEmpty);
      expect(service.schemaCache.contains(httpUri), isTrue);
    });
  });

  group('resolved-schema memoization (SchemaHandle.getResolvedSchema)', () {
    const String parentUri = '$_project/parent.json';
    const String targetUri = '$_project/target.json';

    Map<String, Object?> parentSchema() => <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'x': <String, Object?>{r'$ref': targetUri},
      },
    };

    test('in-flight nested target reset keeps the pending inline parent resolved schema; the retry reuses it without a target request', () async {
      final _DeferredHost host = _DeferredHost();
      final JsonLanguageService service = _service(<Map<String, Object?>>[
        <String, Object?>{
          'uri': parentUri,
          'fileMatch': <String>['*.json'],
          'schema': parentSchema(),
        },
      ], host.call);
      final Future<List<JsonDiagnostic>> first = service.validateAsync(
        '{"x":1}',
        uri: _itemUri,
      );
      await _flush();
      expect(host.calls, <String>[targetUri]);

      // `resolveExternalLink` adds `parent.dependencies.add(target)` only
      // after the target's unresolvedSchema promise resolves, so while the
      // target load is pending the inline parent is not a dependent yet:
      // resetting the target clears only the target handle (true once).
      expect(service.resetSchema(targetUri), isTrue);
      expect(service.resetSchema(targetUri), isFalse);
      host
          .take(targetUri)
          .completer
          .complete(_json(<String, Object?>{'type': 'string'}));
      expect(_messages(await first), <String>[
        'Incorrect type. Expected "string".',
      ]);
      // The old completion finished the parent resolution and cached its
      // resolved schema, but its stale load result is not cached.
      expect(service.schemaCache.contains(targetUri), isFalse);

      // The retry after `onResourceChange` cleared
      // `cachedSchemaForResource` goes through `getOrAddSchemaHandle(parent)
      // .getResolvedSchema()` again, which reuses the parent's old resolved
      // schema: the invalidated nested target is NOT requested again.
      final Future<List<JsonDiagnostic>> retry = service.validateAsync(
        '{"x":"s"}',
        uri: _itemUri,
      );
      await _flush();
      expect(host.calls, <String>[targetUri]);
      expect(_messages(await retry), isEmpty);
      expect(service.schemaCache.contains(targetUri), isFalse);

      // The out-of-band dependency edge was recorded once the old target
      // promise resolved: resetting the target now clears the inline parent
      // (its inline `unresolvedSchema` is content for `clearSchema()`), so
      // the next resolution loads the parent and the target from the host.
      expect(service.resetSchema(targetUri), isTrue);
      expect(service.resetSchema(targetUri), isFalse);
      final Future<List<JsonDiagnostic>> reloaded = service.validateAsync(
        '{"x":"s"}',
        uri: _itemUri,
      );
      await _flush();
      expect(host.calls, <String>[targetUri, parentUri]);
      host.take(parentUri).completer.complete(_json(parentSchema()));
      await _flush();
      expect(host.calls, <String>[targetUri, parentUri, targetUri]);
      host
          .take(targetUri)
          .completer
          .complete(_json(<String, Object?>{'type': 'number'}));
      expect(_messages(await reloaded), <String>[
        'Incorrect type. Expected "number".',
      ]);
      expect(service.schemaCache.contains(parentUri), isTrue);
      expect(service.schemaCache.contains(targetUri), isTrue);
    });

    test('a host-loaded \$schema parent reuses its resolved schema after an in-flight nested target reset', () async {
      final _DeferredHost host = _DeferredHost();
      final JsonLanguageService service = _service(
        const <Map<String, Object?>>[],
        host.call,
      );
      const String doc = '{"\$schema":"$parentUri","x":1}';
      final Future<List<JsonDiagnostic>> first = service.validateAsync(
        doc,
        uri: '$_project/doc1.json',
      );
      await _flush();
      expect(host.calls, <String>[parentUri]);
      host.take(parentUri).completer.complete(_json(parentSchema()));
      await _flush();
      expect(host.calls, <String>[parentUri, targetUri]);

      // Reset the pending target only: the parent's resolvedSchema promise
      // is pending and its dependencies do not contain the target yet.
      expect(service.resetSchema(targetUri), isTrue);
      expect(service.resetSchema(targetUri), isFalse);
      host
          .take(targetUri)
          .completer
          .complete(_json(<String, Object?>{'type': 'string'}));
      expect(_messages(await first), <String>[
        'Incorrect type. Expected "string".',
      ]);
      expect(service.schemaCache.contains(targetUri), isFalse);

      // `getSchemaForResource` takes the `$schema` handle directly (no
      // cachedSchemaForResource): getResolvedSchema() returns the parent's
      // cached old resolved schema without a new target request.
      final Future<List<JsonDiagnostic>> second = service.validateAsync(
        doc,
        uri: '$_project/doc2.json',
      );
      await _flush();
      expect(host.calls, <String>[parentUri, targetUri]);
      expect(_messages(await second), <String>[
        'Incorrect type. Expected "string".',
      ]);

      // After the parent settled, the late dependency edge exists: the next
      // target reset clears the parent too, and the retry reloads both.
      expect(service.resetSchema(targetUri), isTrue);
      expect(service.resetSchema(targetUri), isFalse);
      final Future<List<JsonDiagnostic>> third = service.validateAsync(
        '{"\$schema":"$parentUri","x":"s"}',
        uri: '$_project/doc3.json',
      );
      await _flush();
      expect(host.calls, <String>[parentUri, targetUri, parentUri]);
      host.take(parentUri).completer.complete(_json(parentSchema()));
      await _flush();
      expect(host.calls, <String>[parentUri, targetUri, parentUri, targetUri]);
      host
          .take(targetUri)
          .completer
          .complete(_json(<String, Object?>{'type': 'number'}));
      expect(_messages(await third), <String>[
        'Incorrect type. Expected "number".',
      ]);
      expect(host.calls, <String>[parentUri, targetUri, parentUri, targetUri]);
    });

    test('registering a new inline association invalidates cachedSchemaForResource for a multi-fileMatch resource', () async {
      const String aUri = '$_project/a.json';
      const String bUri = '$_project/b.json';
      const String cUri = '$_project/c.json';
      final _DeferredHost host = _DeferredHost();
      final JsonSchemaCache cache = JsonSchemaCache();
      final List<JsonSchemaAssociation> firstSchemas = <JsonSchemaAssociation>[
        const JsonSchemaAssociation(uri: aUri, fileMatch: <String>['*.json']),
        const JsonSchemaAssociation(uri: bUri, fileMatch: <String>['*.json']),
      ];
      final JsonDocument document = parseJson('{"a":1,"b":2,"c":"x"}');
      final Future<JsonSchemaResolution> first =
          JsonSchemaResolver.resolveAsync(
            document: document,
            uri: _itemUri,
            schemas: firstSchemas,
            requestService: host.call,
            cache: cache,
          );
      await _flush();
      expect(host.calls, <String>[bUri, aUri]);
      host.take(bUri).completer.complete(_json(_stringSchema('b')));
      host.take(aUri).completer.complete(_json(_stringSchema('a')));
      final JsonSchemaResolution firstResolution = await first;
      expect(firstResolution.schemas, hasLength(2));
      expect(firstResolution.resolveErrors, isEmpty);

      // Same associations on the same resource reuse the cached
      // `cachedSchemaForResource` resolved future: no new requests.
      final JsonSchemaResolution repeated =
          await JsonSchemaResolver.resolveAsync(
            document: document,
            uri: _itemUri,
            schemas: firstSchemas,
            requestService: host.call,
            cache: cache,
          );
      expect(repeated.schemas, hasLength(2));
      expect(host.calls, <String>[bUri, aUri]);

      // A newly registered inline association is upstream
      // `registerExternalSchema` (which clears cachedSchemaForResource): the
      // combined handle is recreated/resolved again, now with the third
      // branch; the loaded A/B handles stay cached (no host requests).
      final JsonSchemaResolution withThird =
          await JsonSchemaResolver.resolveAsync(
            document: document,
            uri: _itemUri,
            schemas: <JsonSchemaAssociation>[
              ...firstSchemas,
              JsonSchemaAssociation(
                uri: cUri,
                fileMatch: const <String>['*.json'],
                schema: <String, Object?>{
                  'type': 'object',
                  'properties': <String, Object?>{
                    'c': <String, Object?>{'type': 'number'},
                  },
                },
              ),
            ],
            requestService: host.call,
            cache: cache,
          );
      expect(host.calls, <String>[bUri, aUri]);
      expect(withThird.resolveErrors, isEmpty);
      expect(withThird.schemas, hasLength(3));
      expect(
        ((withThird.schemas[2]['properties']! as Map<Object?, Object?>)['c']
            as Map<Object?, Object?>)['type'],
        'number',
      );
    });

    test('resetSchemas drops completed resolved-schema memos and re-resolves the inline parent refs', () async {
      final _DeferredHost host = _DeferredHost();
      final JsonLanguageService service = _service(<Map<String, Object?>>[
        <String, Object?>{
          'uri': parentUri,
          'fileMatch': <String>['*.json'],
          'schema': parentSchema(),
        },
      ], host.call);
      final Future<List<JsonDiagnostic>> first = service.validateAsync(
        '{"x":1}',
        uri: _itemUri,
      );
      await _flush();
      expect(host.calls, <String>[targetUri]);
      host
          .take(targetUri)
          .completer
          .complete(_json(<String, Object?>{'type': 'string'}));
      expect(_messages(await first), <String>[
        'Incorrect type. Expected "string".',
      ]);

      // A second call reuses the completed parent resolved schema.
      expect(
        _messages(await service.validateAsync('{"x":1}', uri: _itemUri)),
        <String>['Incorrect type. Expected "string".'],
      );
      await _flush();
      expect(host.calls, <String>[targetUri]);

      // clearExternalSchemas (configure) replaces every handle: the parent's
      // resolved-schema memo is gone, its inline content is re-registered,
      // and the next resolution re-runs the `$ref` resolution and reloads
      // the (cleared) nested target.
      service.resetSchemas();
      final Future<List<JsonDiagnostic>> after = service.validateAsync(
        '{"x":1}',
        uri: _itemUri,
      );
      await _flush();
      expect(host.calls, <String>[targetUri, targetUri]);
      host
          .take(targetUri)
          .completer
          .complete(_json(<String, Object?>{'type': 'number'}));
      expect(_messages(await after), isEmpty);
    });

    test('adding a remote fileMatch association re-resolves the resource instead of replaying the cached single-handle promise', () async {
      const String aUri = '$_project/a.json';
      const String bUri = '$_project/b.json';
      final _DeferredHost host = _DeferredHost();
      final JsonSchemaCache cache = JsonSchemaCache();
      final JsonDocument document = parseJson('{"a":1,"b":2}');
      final List<JsonSchemaAssociation> single = <JsonSchemaAssociation>[
        const JsonSchemaAssociation(uri: aUri, fileMatch: <String>['*.json']),
      ];
      final Future<JsonSchemaResolution> firstFuture =
          JsonSchemaResolver.resolveAsync(
            document: document,
            uri: _itemUri,
            schemas: single,
            requestService: host.call,
            cache: cache,
          );
      await _flush();
      expect(host.calls, <String>[aUri]);
      host.take(aUri).completer.complete(_json(_stringSchema('a')));
      final JsonSchemaResolution first = await firstFuture;
      expect(first.schemas, hasLength(1));
      expect(first.resolveErrors, isEmpty);

      // Same associations + resource: cachedSchemaForResource hits, no
      // request and the same single-handle resolution shape.
      final JsonSchemaResolution repeated =
          await JsonSchemaResolver.resolveAsync(
            document: document,
            uri: _itemUri,
            schemas: single,
            requestService: host.call,
            cache: cache,
          );
      expect(host.calls, <String>[aUri]);
      expect(repeated.schemas, hasLength(1));

      // A new remote `fileMatch` association changes the matched id list for
      // the same resource from [a] to [a, b] (upstream configure ->
      // clearExternalSchemas): the cached single-handle resource promise is
      // not replayed; the combined handle is created instead, B is requested
      // (LIFO first), and A's already-loaded handle is reused.
      final Future<JsonSchemaResolution> second =
          JsonSchemaResolver.resolveAsync(
            document: document,
            uri: _itemUri,
            schemas: <JsonSchemaAssociation>[
              ...single,
              const JsonSchemaAssociation(
                uri: bUri,
                fileMatch: <String>['*.json'],
              ),
            ],
            requestService: host.call,
            cache: cache,
          );
      await _flush();
      expect(host.calls, <String>[aUri, bUri]);
      host.take(bUri).completer.complete(_json(_stringSchema('b')));
      final JsonSchemaResolution combined = await second;
      expect(combined.schemas, hasLength(2));
      expect(combined.resolveErrors, isEmpty);
      expect(
        ((combined.schemas[0]['properties']! as Map<Object?, Object?>)['a']
            as Map<Object?, Object?>)['type'],
        'string',
      );
      expect(
        ((combined.schemas[1]['properties']! as Map<Object?, Object?>)['b']
            as Map<Object?, Object?>)['type'],
        'string',
      );
    });

    test('a newly registered inline body replaces a previously loaded remote handle under the same id', () async {
      const String sharedUri = '$_project/shared.json';
      final _DeferredHost host = _DeferredHost();
      final JsonSchemaCache cache = JsonSchemaCache();
      const String text = '{"\$schema":"$sharedUri","a":"x"}';
      final Future<JsonSchemaResolution> remoteFuture =
          JsonSchemaResolver.resolveAsync(
            document: parseJson(text),
            uri: _itemUri,
            requestService: host.call,
            cache: cache,
          );
      await _flush();
      expect(host.calls, <String>[sharedUri]);
      host.take(sharedUri).completer.complete(_json(_stringSchema('a')));
      final JsonSchemaResolution remote = await remoteFuture;
      expect(remote.resolveErrors, isEmpty);
      expect(remote.schemas.single.containsKey('required'), isFalse);

      // Registering an inline body for the same id is upstream
      // `registerExternalSchema` -> `addSchemaHandle(id, schema)`, replacing
      // the loaded handle: the old remote resolved schema/load is dropped and
      // the inline body resolves locally (no host request).
      final JsonSchemaResolution inline = await JsonSchemaResolver.resolveAsync(
        document: parseJson(text),
        uri: _itemUri,
        schemas: <JsonSchemaAssociation>[
          JsonSchemaAssociation(
            uri: sharedUri,
            schema: const <String, Object?>{
              'type': 'object',
              'required': <Object?>['b'],
            },
          ),
        ],
        requestService: host.call,
        cache: cache,
      );
      expect(host.calls, <String>[sharedUri]);
      expect(inline.resolveErrors, isEmpty);
      expect(inline.schemas.single['required'], <Object?>['b']);
      expect(inline.schemas.single.containsKey('properties'), isFalse);
    });
  });

  group('combined in-place handle mutation (wave140)', () {
    const String aUri = '$_project/a.json';
    const String bUri = '$_project/b.json';
    const String targetUri = '$_project/target.json';

    test('a recreated combined handle re-resolves the already-mutated inline branch: the in-flight-reset target is not reloaded and old content persists', () async {
      final _DeferredHost host = _DeferredHost();
      final Map<String, Object?> inlineBody = <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'x': <String, Object?>{r'$ref': targetUri},
        },
      };
      final JsonLanguageService service = _service(<Map<String, Object?>>[
        <String, Object?>{
          'uri': aUri,
          'fileMatch': <String>['*.json'],
          'schema': inlineBody,
        },
        <String, Object?>{
          'uri': bUri,
          'fileMatch': <String>['*.json'],
        },
      ], host.call);

      final Future<List<JsonDiagnostic>> first = service.validateAsync(
        '{"x":1}',
        uri: _itemUri,
      );
      await _flush();
      // Combined branches resolve LIFO: the b root, then the inline a branch's
      // nested target.
      expect(host.calls, <String>[bUri, targetUri]);

      // Reset the pending target: only the target handle has content; the
      // combined -> a and a -> target dependency edges do not exist yet.
      expect(service.resetSchema(targetUri), isTrue);
      expect(service.resetSchema(targetUri), isFalse);
      host
          .take(targetUri)
          .completer
          .complete(_json(<String, Object?>{'type': 'string'}));
      host.take(bUri).completer.complete(_json(_stringSchema('b')));
      expect(_messages(await first), <String>[
        'Incorrect type. Expected "string".',
      ]);

      // Caller-owned association content is untouched: the port mutates only
      // its private per-handle working copy.
      final Map<Object?, Object?> x =
          (inlineBody['properties']! as Map<Object?, Object?>)['x']!
              as Map<Object?, Object?>;
      expect(x[r'$ref'], targetUri);
      // The stored unresolved combined content stays {allOf: [$ref]} even
      // though the working copy was mutated in place like upstream.
      expect(
        service.schemaCache.combinedSchemaContent(_itemUri),
        <String, Object?>{
          'allOf': <Object?>[
            <String, Object?>{r'$ref': aUri},
            <String, Object?>{r'$ref': bUri},
          ],
        },
      );

      // Retry after onResourceChange cleared cachedSchemaForResource: the
      // combined handle is recreated (`addSchemaHandle`) and re-resolves its
      // branches. The inline branch's working copy already replaced
      // properties.x's `$ref` with the old target content, so the invalidated
      // target is NOT requested and the old string content is observed.
      final Future<List<JsonDiagnostic>> retry = service.validateAsync(
        '{"x":1}',
        uri: _itemUri,
      );
      await _flush();
      expect(host.calls, <String>[bUri, targetUri]);
      expect(_messages(await retry), <String>[
        'Incorrect type. Expected "string".',
      ]);
      // x="s" is valid under the old (string) target content.
      expect(
        _messages(await service.validateAsync('{"x":"s"}', uri: _itemUri)),
        isEmpty,
      );
      await _flush();
      expect(host.calls, <String>[bUri, targetUri]);

      // Now the late dependency edge a -> target exists: resetting the target
      // clears the inline branch (its inline content counts) and the combined
      // handle (a dependent of a); the cached b branch handle stays.
      expect(service.resetSchema(targetUri), isTrue);
      expect(service.resetSchema(targetUri), isFalse);
      final Future<List<JsonDiagnostic>> reloaded = service.validateAsync(
        '{"x":"s"}',
        uri: _itemUri,
      );
      await _flush();
      expect(host.calls, <String>[bUri, targetUri, aUri]);
      host.take(aUri).completer.complete(_json(inlineBody));
      await _flush();
      expect(host.calls, <String>[bUri, targetUri, aUri, targetUri]);
      host
          .take(targetUri)
          .completer
          .complete(_json(<String, Object?>{'type': 'number'}));
      expect(_messages(await reloaded), <String>[
        'Incorrect type. Expected "number".',
      ]);
      expect(
        _messages(await service.validateAsync('{"x":1}', uri: _itemUri)),
        isEmpty,
      );
    });
  });

  group('changed inline association bodies (wave140)', () {
    const String schemaUri = '$_project/changed.json';

    Map<String, Object?> stringA() => <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'a': <String, Object?>{'type': 'string'},
      },
    };
    Map<String, Object?> numberA() => <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'a': <String, Object?>{'type': 'number'},
      },
    };

    test('a changed body for an already-registered id replaces the handle and drops its resolved memo', () async {
      final JsonSchemaCache cache = JsonSchemaCache();
      final JsonDocument doc = parseJson('{"a":1}');
      Future<JsonSchemaResolution> resolve(Map<String, Object?> body) =>
          JsonSchemaResolver.resolveAsync(
            document: doc,
            uri: _itemUri,
            schemas: <JsonSchemaAssociation>[
              JsonSchemaAssociation(
                uri: schemaUri,
                fileMatch: const <String>['*.json'],
                schema: body,
              ),
            ],
            cache: cache,
          );
      String typeOf(JsonSchemaResolution resolution) =>
          ((resolution.schemas.single['properties']!
                      as Map<Object?, Object?>)['a']!
                  as Map<Object?, Object?>)['type']!
              as String;

      final JsonSchemaResolution first = await resolve(stringA());
      expect(first.resolveErrors, isEmpty);
      expect(typeOf(first), 'string');

      // Re-registering the same associations is a no-op: register returns
      // false and the same resolved outcome is reused.
      expect(
        cache.registerInlineSchemaAssociations(<JsonSchemaAssociation>[
          JsonSchemaAssociation(
            uri: schemaUri,
            fileMatch: const <String>['*.json'],
            schema: stringA(),
          ),
        ]),
        isFalse,
      );
      final JsonSchemaResolution same = await resolve(stringA());
      expect(identical(same.schemas.single, first.schemas.single), isTrue);

      // A changed body is upstream configure (clearExternalSchemas +
      // registerExternalSchema, wave141): registration returns true, drops the
      // resolved memo and resolves the new content.
      expect(
        cache.registerInlineSchemaAssociations(<JsonSchemaAssociation>[
          JsonSchemaAssociation(
            uri: schemaUri,
            fileMatch: const <String>['*.json'],
            schema: numberA(),
          ),
        ]),
        isTrue,
      );
      final JsonSchemaResolution changed = await resolve(numberA());
      expect(identical(changed.schemas.single, first.schemas.single), isFalse);
      expect(typeOf(changed), 'number');

      // The body is snapshotted: an in-place mutation of the same caller map
      // between calls is detected as a changed body too.
      final Map<String, Object?> mutableBody = stringA();
      final JsonSchemaResolution beforeMutation = await resolve(mutableBody);
      expect(typeOf(beforeMutation), 'string');
      (mutableBody['properties']! as Map<String, Object?>)['a'] =
          <String, Object?>{'type': 'number'};
      final JsonSchemaResolution afterMutation = await resolve(mutableBody);
      expect(typeOf(afterMutation), 'number');

      // Idempotent registration does not accumulate stale bodies.
      expect(
        cache.registerInlineSchemaAssociations(<JsonSchemaAssociation>[
          JsonSchemaAssociation(
            uri: schemaUri,
            fileMatch: const <String>['*.json'],
            schema: mutableBody,
          ),
        ]),
        isFalse,
      );
    });

    test('a changed body replaces a previously loaded remote handle (and its resolved memo) under the same id', () async {
      const String sharedUri = '$_project/shared-change.json';
      final _DeferredHost host = _DeferredHost();
      final JsonSchemaCache cache = JsonSchemaCache();
      final JsonDocument doc = parseJson('{"\$schema":"$sharedUri","a":1}');
      final Future<JsonSchemaResolution> remoteFuture =
          JsonSchemaResolver.resolveAsync(
            document: doc,
            uri: _itemUri,
            requestService: host.call,
            cache: cache,
          );
      await _flush();
      expect(host.calls, <String>[sharedUri]);
      host.take(sharedUri).completer.complete(_json(_stringSchema('a')));
      final JsonSchemaResolution remote = await remoteFuture;
      expect(host.calls, <String>[sharedUri]);
      expect(
        ((remote.schemas.single['properties']! as Map<Object?, Object?>)['a']!
            as Map<Object?, Object?>)['type'],
        'string',
      );

      Future<JsonSchemaResolution> resolveInline(List<String> required) =>
          JsonSchemaResolver.resolveAsync(
            document: doc,
            uri: _itemUri,
            schemas: <JsonSchemaAssociation>[
              JsonSchemaAssociation(
                uri: sharedUri,
                schema: <String, Object?>{
                  'type': 'object',
                  'required': <Object?>[...required],
                },
              ),
            ],
            requestService: host.call,
            cache: cache,
          );

      // First inline body replaces the loaded remote handle.
      final JsonSchemaResolution inline1 = await resolveInline(<String>['b1']);
      expect(inline1.resolveErrors, isEmpty);
      expect(inline1.schemas.single['required'], <Object?>['b1']);
      // A changed second inline body replaces that inline handle too.
      final JsonSchemaResolution inline2 = await resolveInline(<String>['b2']);
      expect(inline2.resolveErrors, isEmpty);
      expect(inline2.schemas.single['required'], <Object?>['b2']);
      expect(
        identical(inline1.schemas.single, inline2.schemas.single),
        isFalse,
      );
      expect(host.calls, <String>[sharedUri]);
    });

    test('a changed body after resetSchema restores the handle as new configuration content', () async {
      final JsonSchemaCache cache = JsonSchemaCache();
      final JsonDocument doc = parseJson('{"a":1}');
      Future<JsonSchemaResolution> resolve(Map<String, Object?> body) =>
          JsonSchemaResolver.resolveAsync(
            document: doc,
            uri: _itemUri,
            schemas: <JsonSchemaAssociation>[
              JsonSchemaAssociation(
                uri: schemaUri,
                fileMatch: const <String>['*.json'],
                schema: body,
              ),
            ],
            cache: cache,
          );

      final JsonSchemaResolution first = await resolve(stringA());
      expect(first.resolveErrors, isEmpty);
      expect(cache.resetSchema(schemaUri), isTrue);
      expect(cache.resetSchema(schemaUri), isFalse);

      // Same body after resetSchema stays cleared (idempotent per clear): the
      // next resolution falls through to loadSchema; without a request service
      // the materialized no-service error is reported.
      final JsonSchemaResolution cleared = await resolve(stringA());
      expect(cleared.schemas, isEmpty);
      expect(cleared.resolveErrors, hasLength(1));
      expect(
        cleared.resolveErrors.single,
        contains('No schema request service available'),
      );

      // A changed body is a fresh registration (upstream `configure` with new
      // settings): the handle is replaced/activated and resolves inline again.
      final JsonSchemaResolution changed = await resolve(numberA());
      expect(changed.resolveErrors, isEmpty);
      expect(
        ((changed.schemas.single['properties']! as Map<Object?, Object?>)['a']!
            as Map<Object?, Object?>)['type'],
        'number',
      );
    });

    test('a changed inline branch body re-resolves a multi-fileMatch combined handle', () async {
      const String aUri = '$_project/combined-a.json';
      const String bUri = '$_project/combined-b.json';
      final JsonSchemaCache cache = JsonSchemaCache();
      final JsonDocument doc = parseJson('{"a":1,"b":"x"}');
      List<JsonSchemaAssociation> associations(Map<String, Object?> aBody) =>
          <JsonSchemaAssociation>[
            JsonSchemaAssociation(
              uri: aUri,
              fileMatch: const <String>['*.json'],
              schema: aBody,
            ),
            JsonSchemaAssociation(
              uri: bUri,
              fileMatch: const <String>['*.json'],
              schema: <String, Object?>{
                'type': 'object',
                'properties': <String, Object?>{
                  'b': <String, Object?>{'type': 'string'},
                },
              },
            ),
          ];
      Future<JsonSchemaResolution> resolve(Map<String, Object?> aBody) =>
          JsonSchemaResolver.resolveAsync(
            document: doc,
            uri: _itemUri,
            schemas: associations(aBody),
            cache: cache,
          );

      final JsonSchemaResolution first = await resolve(stringA());
      expect(first.resolveErrors, isEmpty);
      expect(first.schemas, hasLength(2));
      expect(
        ((first.schemas[0]['properties']! as Map<Object?, Object?>)['a']!
            as Map<Object?, Object?>)['type'],
        'string',
      );

      final JsonSchemaResolution changed = await resolve(numberA());
      expect(changed.resolveErrors, isEmpty);
      expect(changed.schemas, hasLength(2));
      expect(identical(changed.schemas[0], first.schemas[0]), isFalse);
      expect(
        ((changed.schemas[0]['properties']! as Map<Object?, Object?>)['a']!
            as Map<Object?, Object?>)['type'],
        'number',
      );
      // The untouched second branch still contributes its own content.
      expect(
        ((changed.schemas[1]['properties']! as Map<Object?, Object?>)['b']!
            as Map<Object?, Object?>)['type'],
        'string',
      );
    });

    test('changing an inline body under a bundled contribution id replaces the override handle', () async {
      const String d07 = 'http://json-schema.org/draft-07/schema';
      final JsonSchemaCache cache = JsonSchemaCache();
      final JsonDocument doc = parseJson('{"\$schema":"$d07#","x":1}');
      Future<JsonSchemaResolution> resolve(List<String> required) =>
          JsonSchemaResolver.resolveAsync(
            document: doc,
            uri: _itemUri,
            schemas: <JsonSchemaAssociation>[
              JsonSchemaAssociation(
                uri: d07,
                schema: <String, Object?>{
                  'type': 'object',
                  'required': <Object?>[...required],
                },
              ),
            ],
            cache: cache,
          );

      final JsonSchemaResolution first = await resolve(<String>['fa']);
      expect(first.resolveErrors, isEmpty);
      expect(first.schemas.single['required'], <Object?>['fa']);
      final JsonSchemaResolution second = await resolve(<String>['fb']);
      expect(second.resolveErrors, isEmpty);
      expect(second.schemas.single['required'], <Object?>['fb']);
      expect(identical(first.schemas.single, second.schemas.single), isFalse);
    });
  });

  group('synchronous resolve with a cache (wave140)', () {
    const String remoteUri = '$_project/sync-remote.json';

    test('consults a completed resolved memo when a cache is passed, and stays stateless without one', () async {
      final JsonSchemaCache cache = JsonSchemaCache();
      final JsonDocument doc = parseJson('{"\$schema":"$remoteUri","a":1}');
      Future<String?> request(String uri) async =>
          uri == remoteUri ? _json(_stringSchema('a')) : null;
      final JsonSchemaResolution asyncResult =
          await JsonSchemaResolver.resolveAsync(
            document: doc,
            uri: _itemUri,
            requestService: request,
            cache: cache,
          );
      expect(asyncResult.resolveErrors, isEmpty);

      final JsonSchemaResolution syncCached = JsonSchemaResolver.resolve(
        document: doc,
        uri: _itemUri,
        cache: cache,
      );
      expect(syncCached.resolveErrors, isEmpty);
      expect(syncCached.schemas, hasLength(1));
      expect(
        identical(syncCached.schemas.single, asyncResult.schemas.single),
        isTrue,
      );

      // Without the cache the sync path stays the stateless local subset.
      final JsonSchemaResolution stateless = JsonSchemaResolver.resolve(
        document: doc,
        uri: _itemUri,
      );
      expect(stateless.schemas, isEmpty);
      expect(stateless.resolveErrors, hasLength(1));
      expect(
        stateless.resolveErrors.single,
        contains('No schema request service available'),
      );

      // After resetSchema the completed memo is gone: the sync path falls back
      // to the local subset (it cannot await a host reload).
      expect(cache.resetSchema(remoteUri), isTrue);
      final JsonSchemaResolution afterReset = JsonSchemaResolver.resolve(
        document: doc,
        uri: _itemUri,
        cache: cache,
      );
      expect(afterReset.schemas, isEmpty);
      expect(
        afterReset.resolveErrors.single,
        contains('No schema request service available'),
      );
    });

    test('consults a completed multi-fileMatch combined memo only while the matched ids still match it', () async {
      const String aUri = '$_project/sync-a.json';
      const String bUri = '$_project/sync-b.json';
      const String cUri = '$_project/sync-c.json';
      final JsonSchemaCache cache = JsonSchemaCache();
      final JsonDocument doc = parseJson('{"a":1,"b":2,"c":3}');
      List<JsonSchemaAssociation> entries({bool includeC = false}) =>
          <JsonSchemaAssociation>[
            JsonSchemaAssociation(
              uri: aUri,
              fileMatch: const <String>['*.json'],
              schema: <String, Object?>{
                'type': 'object',
                'properties': <String, Object?>{
                  'a': <String, Object?>{'type': 'string'},
                },
              },
            ),
            JsonSchemaAssociation(
              uri: bUri,
              fileMatch: const <String>['*.json'],
              schema: <String, Object?>{
                'type': 'object',
                'properties': <String, Object?>{
                  'b': <String, Object?>{'type': 'string'},
                },
              },
            ),
            if (includeC)
              JsonSchemaAssociation(
                uri: cUri,
                fileMatch: const <String>['*.json'],
                schema: <String, Object?>{
                  'type': 'object',
                  'properties': <String, Object?>{
                    'c': <String, Object?>{'type': 'string'},
                  },
                },
              ),
          ];

      final JsonSchemaResolution asyncResult =
          await JsonSchemaResolver.resolveAsync(
            document: doc,
            uri: _itemUri,
            schemas: entries(),
            cache: cache,
          );
      expect(asyncResult.schemas, hasLength(2));

      final JsonSchemaResolution syncCached = JsonSchemaResolver.resolve(
        document: doc,
        uri: _itemUri,
        schemas: entries(),
        cache: cache,
      );
      expect(syncCached.schemas, hasLength(2));
      expect(identical(syncCached.schemas, asyncResult.schemas), isTrue);

      // A different matched id list does not replay the old combined memo:
      // the stateless local subset builds the new three-branch combined root
      // instead of returning the stale two-branch outcome.
      final JsonSchemaResolution withC = JsonSchemaResolver.resolve(
        document: doc,
        uri: _itemUri,
        schemas: entries(includeC: true),
        cache: cache,
      );
      expect(withC.schemas, hasLength(3));
      expect(
        ((withC.schemas[2]['properties']! as Map<Object?, Object?>)['c']!
            as Map<Object?, Object?>)['type'],
        'string',
      );
    });

    test('does not await a pending async resolution: the local subset is used until it completes', () async {
      final Completer<String?> hostCompleter = Completer<String?>();
      Future<String?> request(String uri) => hostCompleter.future;
      final JsonSchemaCache cache = JsonSchemaCache();
      final JsonDocument doc = parseJson('{"a":1}');
      final List<JsonSchemaAssociation> schemas = <JsonSchemaAssociation>[
        JsonSchemaAssociation(
          uri: remoteUri,
          fileMatch: const <String>['*.json'],
        ),
      ];
      final Future<JsonSchemaResolution> pending =
          JsonSchemaResolver.resolveAsync(
            document: doc,
            uri: _itemUri,
            schemas: schemas,
            requestService: request,
            cache: cache,
          );
      await _flush();
      // The resolveAsync call is pending on the host load; the sync entry
      // point cannot await it and stays on the local subset (no content).
      final JsonSchemaResolution syncWhilePending = JsonSchemaResolver.resolve(
        document: doc,
        uri: _itemUri,
        schemas: schemas,
        cache: cache,
      );
      expect(syncWhilePending.schemas, isEmpty);
      expect(syncWhilePending.hasAssociatedSchema, isTrue);
      expect(
        syncWhilePending.resolveErrors.single,
        contains('No schema request service available'),
      );

      hostCompleter.complete(_json(_stringSchema('a')));
      final JsonSchemaResolution asyncResult = await pending;
      expect(asyncResult.resolveErrors, isEmpty);
      final JsonSchemaResolution afterCompletion = JsonSchemaResolver.resolve(
        document: doc,
        uri: _itemUri,
        schemas: schemas,
        cache: cache,
      );
      expect(afterCompletion.resolveErrors, isEmpty);
      expect(afterCompletion.schemas, hasLength(1));
    });

    test('an inline body change is detected from sync resolve with a cache and drops the old memo', () async {
      final JsonSchemaCache cache = JsonSchemaCache();
      final JsonDocument doc = parseJson('{"\$schema":"$remoteUri","a":1}');
      final JsonSchemaResolution asyncResult =
          await JsonSchemaResolver.resolveAsync(
            document: doc,
            uri: _itemUri,
            schemas: <JsonSchemaAssociation>[
              JsonSchemaAssociation(
                uri: remoteUri,
                schema: <String, Object?>{
                  'type': 'object',
                  'required': <Object?>['first'],
                },
              ),
            ],
            cache: cache,
          );
      expect(asyncResult.schemas.single['required'], <Object?>['first']);
      final JsonSchemaResolution syncSame = JsonSchemaResolver.resolve(
        document: doc,
        uri: _itemUri,
        schemas: <JsonSchemaAssociation>[
          JsonSchemaAssociation(
            uri: remoteUri,
            schema: <String, Object?>{
              'type': 'object',
              'required': <Object?>['first'],
            },
          ),
        ],
        cache: cache,
      );
      expect(
        identical(syncSame.schemas.single, asyncResult.schemas.single),
        isTrue,
      );

      // Passing a changed body registers a fresh handle (drops the completed
      // memo); the sync local subset resolves the new inline content.
      final JsonSchemaResolution syncChanged = JsonSchemaResolver.resolve(
        document: doc,
        uri: _itemUri,
        schemas: <JsonSchemaAssociation>[
          JsonSchemaAssociation(
            uri: remoteUri,
            schema: <String, Object?>{
              'type': 'object',
              'required': <Object?>['second'],
            },
          ),
        ],
        cache: cache,
      );
      expect(syncChanged.resolveErrors, isEmpty);
      expect(syncChanged.schemas.single['required'], <Object?>['second']);
    });
  });

  group('configure semantics (wave141)', () {
    const String inlineUri = '$_project/configure-inline.json';
    const String dependentUri = '$_project/configure-dependent.json';
    const String unrelatedUri = '$_project/configure-unrelated.json';
    const String parentUri = '$_project/configure-parent.json';
    const String targetUri = '$_project/configure-target.json';

    Map<String, Object?> inlineBody(String type) => <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'a': <String, Object?>{'type': type},
      },
    };
    Map<String, Object?> dependentBody() => <String, Object?>{
      r'$ref': inlineUri,
    };
    Map<String, Object?> parentBody() => <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'x': <String, Object?>{r'$ref': targetUri},
      },
    };
    String propertyType(JsonSchemaResolution resolution, String property) {
      final Map<Object?, Object?> properties =
          resolution.schemas.single['properties']! as Map<Object?, Object?>;
      return (properties[property]! as Map<Object?, Object?>)['type']!
          as String;
    }

    test('JsonLanguageService.configure replaces every handle and reloads a remote \$schema dependent against the changed inline body', () async {
      final _DeferredHost host = _DeferredHost();
      final JsonLanguageService service = _service(<Map<String, Object?>>[
        <String, Object?>{'uri': inlineUri, 'schema': inlineBody('string')},
      ], host.call);
      const String text = '{"\$schema":"$dependentUri","a":1}';
      final Future<List<JsonDiagnostic>> first = service.validateAsync(
        text,
        uri: _itemUri,
      );
      await _flush();
      expect(host.calls, <String>[dependentUri]);
      host.take(dependentUri).completer.complete(_json(dependentBody()));
      expect(_messages(await first), <String>[
        'Incorrect type. Expected "string".',
      ]);
      expect(service.schemaCache.contains(dependentUri), isTrue);

      // Upstream configure -> clearExternalSchemas + registerExternalSchema:
      // even though only the inline body changed, the remote dependent handle
      // and its resolved memo are gone, and the new inline body is registered
      // as a fresh handle.
      service.configure(
        schemas: <JsonSchemaAssociation>[
          JsonSchemaAssociation(uri: inlineUri, schema: inlineBody('number')),
        ],
      );
      expect(service.schemaCache.contains(dependentUri), isFalse);
      // The cleared remote handle has no content to reset any more.
      expect(service.resetSchema(dependentUri), isFalse);

      final Future<List<JsonDiagnostic>> second = service.validateAsync(
        text,
        uri: _itemUri,
      );
      await _flush();
      expect(host.calls, <String>[dependentUri, dependentUri]);
      host.take(dependentUri).completer.complete(_json(dependentBody()));
      expect(_messages(await second), isEmpty);
      expect(service.schemaCache.contains(dependentUri), isTrue);

      // The reloaded dependent resolved against the new inline number schema:
      // no new requests and a string value is a type error.
      final List<JsonDiagnostic> third = await service.validateAsync(
        '{"\$schema":"$dependentUri","a":"s"}',
        uri: _itemUri,
      );
      await _flush();
      expect(_messages(third), <String>['Incorrect type. Expected "number".']);
      expect(host.calls, <String>[dependentUri, dependentUri]);
    });

    test('a changed inline body detected on registration clears resolved dependents and unrelated external handles', () async {
      final _DeferredHost host = _DeferredHost();
      final JsonSchemaCache cache = JsonSchemaCache();
      final JsonDocument dependentDoc = parseJson(
        '{"\$schema":"$dependentUri","a":1}',
      );
      List<JsonSchemaAssociation> associations(String type) =>
          <JsonSchemaAssociation>[
            JsonSchemaAssociation(uri: inlineUri, schema: inlineBody(type)),
          ];
      Future<JsonSchemaResolution> resolveDependent(String type) =>
          JsonSchemaResolver.resolveAsync(
            document: dependentDoc,
            uri: _itemUri,
            schemas: associations(type),
            requestService: host.call,
            cache: cache,
          );
      Future<JsonSchemaResolution> resolveUnrelated() =>
          JsonSchemaResolver.resolveAsync(
            document: parseJson('{"\$schema":"$unrelatedUri","k":1}'),
            uri: _itemUri,
            schemas: associations('string'),
            requestService: host.call,
            cache: cache,
          );

      final Future<JsonSchemaResolution> first = resolveDependent('string');
      await _flush();
      expect(host.calls, <String>[dependentUri]);
      host.take(dependentUri).completer.complete(_json(dependentBody()));
      final JsonSchemaResolution firstResolved = await first;
      expect(firstResolved.resolveErrors, isEmpty);
      expect(propertyType(firstResolved, 'a'), 'string');

      // An unrelated remote handle loaded under the same configuration.
      final Future<JsonSchemaResolution> unrelated = resolveUnrelated();
      await _flush();
      expect(host.calls, <String>[dependentUri, unrelatedUri]);
      host
          .take(unrelatedUri)
          .completer
          .complete(
            _json(<String, Object?>{
              'type': 'object',
              'required': <Object?>['k'],
            }),
          );
      final JsonSchemaResolution unrelatedResolved = await unrelated;
      expect(unrelatedResolved.resolveErrors, isEmpty);
      expect(cache.contains(dependentUri), isTrue);
      expect(cache.contains(unrelatedUri), isTrue);

      // Registering unchanged bodies is incremental: nothing is cleared and
      // the completed dependent memo is reused.
      expect(
        cache.registerInlineSchemaAssociations(associations('string')),
        isFalse,
      );
      expect(cache.contains(dependentUri), isTrue);
      expect(cache.contains(unrelatedUri), isTrue);
      final JsonSchemaResolution sameDependent =
          await JsonSchemaResolver.resolveAsync(
            document: dependentDoc,
            uri: _itemUri,
            schemas: associations('string'),
            requestService: host.call,
            cache: cache,
          );
      expect(
        identical(sameDependent.schemas.single, firstResolved.schemas.single),
        isTrue,
      );
      expect(host.calls, <String>[dependentUri, unrelatedUri]);

      // A changed inline body is the registration-time equivalent of upstream
      // configure: every external handle is dropped, so the already-resolved
      // dependent and the unrelated host handle both reload.
      expect(
        cache.registerInlineSchemaAssociations(associations('number')),
        isTrue,
      );
      expect(cache.contains(dependentUri), isFalse);
      expect(cache.contains(unrelatedUri), isFalse);

      // The new inline body is active again: the reloaded dependent resolves
      // its `$ref` locally to the number schema (only the remote dependent is
      // requested).
      final Future<JsonSchemaResolution> reloadedDependent = resolveDependent(
        'number',
      );
      await _flush();
      expect(host.calls, <String>[dependentUri, unrelatedUri, dependentUri]);
      host.take(dependentUri).completer.complete(_json(dependentBody()));
      final JsonSchemaResolution dependentNew = await reloadedDependent;
      expect(dependentNew.resolveErrors, isEmpty);
      expect(propertyType(dependentNew, 'a'), 'number');

      final Future<JsonSchemaResolution> reloadedUnrelated = resolveUnrelated();
      await _flush();
      expect(host.calls, <String>[
        dependentUri,
        unrelatedUri,
        dependentUri,
        unrelatedUri,
      ]);
      host
          .take(unrelatedUri)
          .completer
          .complete(
            _json(<String, Object?>{
              'type': 'object',
              'required': <Object?>['k'],
            }),
          );
      final JsonSchemaResolution unrelatedNew = await reloadedUnrelated;
      expect(unrelatedNew.resolveErrors, isEmpty);
      expect(unrelatedNew.schemas.single['required'], <Object?>['k']);
    });

    test('explicit configure always clears even for unchanged inline bodies, while unchanged incremental registration is idempotent', () async {
      final _DeferredHost host = _DeferredHost();
      final JsonLanguageService service = _service(<Map<String, Object?>>[
        <String, Object?>{
          'uri': parentUri,
          'fileMatch': <String>['*.json'],
          'schema': parentBody(),
        },
      ], host.call);

      final Future<JsonSchemaResolution> first = service.resolveSchemaAsync(
        '{"x":1}',
        uri: _itemUri,
      );
      await _flush();
      expect(host.calls, <String>[targetUri]);
      host
          .take(targetUri)
          .completer
          .complete(_json(<String, Object?>{'type': 'string'}));
      final JsonSchemaResolution firstResolved = await first;
      expect(firstResolved.resolveErrors, isEmpty);
      expect(
        ((firstResolved.schemas.single['properties']!
                as Map<Object?, Object?>)['x']!
            as Map<Object?, Object?>)['type'],
        'string',
      );

      // Re-registering the same inline body is a no-op: no clear, memo reused.
      expect(
        service.schemaCache.registerInlineSchemaAssociations(
          <JsonSchemaAssociation>[
            JsonSchemaAssociation(uri: parentUri, schema: parentBody()),
          ],
        ),
        isFalse,
      );
      final JsonSchemaResolution same = await service.resolveSchemaAsync(
        '{"x":1}',
        uri: _itemUri,
      );
      expect(
        identical(same.schemas.single, firstResolved.schemas.single),
        isTrue,
      );
      await _flush();
      expect(host.calls, <String>[targetUri]);

      // Upstream configure always calls clearExternalSchemas first, even when
      // the new settings have the same body: the parent handle, its resolved
      // memo, the target load and the mutated working copy are all replaced.
      service.configure(
        schemas: <JsonSchemaAssociation>[
          JsonSchemaAssociation(
            uri: parentUri,
            fileMatch: const <String>['*.json'],
            schema: parentBody(),
          ),
        ],
      );
      expect(service.schemaCache.contains(targetUri), isFalse);

      final Future<JsonSchemaResolution> after = service.resolveSchemaAsync(
        '{"x":1}',
        uri: _itemUri,
      );
      await _flush();
      expect(host.calls, <String>[targetUri, targetUri]);
      host
          .take(targetUri)
          .completer
          .complete(_json(<String, Object?>{'type': 'number'}));
      final JsonSchemaResolution reloaded = await after;
      expect(reloaded.resolveErrors, isEmpty);
      expect(
        ((reloaded.schemas.single['properties']! as Map<Object?, Object?>)['x']!
            as Map<Object?, Object?>)['type'],
        'number',
      );
    });

    test('configure without schemas clears every external handle and the inline content', () async {
      final JsonLanguageService service = JsonLanguageService(
        languageId: 'json',
        schemas: <JsonSchemaAssociation>[
          JsonSchemaAssociation(uri: inlineUri, schema: inlineBody('string')),
        ],
      );
      const String text = '{"\$schema":"$inlineUri","a":1}';
      expect(
        _messages(await service.validateAsync(text, uri: _itemUri)),
        <String>['Incorrect type. Expected "string".'],
      );

      // Upstream `configure(settings)` with no `schemas` clears the external
      // handles and registers nothing; the bundled contributions remain.
      service.configure();
      expect(service.schemas, isEmpty);
      expect(service.schemaCache.contains(inlineUri), isFalse);
      expect(service.resetSchema(inlineUri), isFalse);
      expect(
        service.resetSchema('http://json-schema.org/draft-07/schema'),
        isTrue,
      );

      final List<JsonDiagnostic> cleared = await service.validateAsync(
        text,
        uri: _itemUri,
      );
      expect(_messages(cleared), hasLength(1));
      expect(
        _messages(cleared).single,
        contains('No schema request service available'),
      );
    });

    test(
      'configure replaces the validation defaults when diagnostics is provided',
      () {
        final JsonLanguageService service = JsonLanguageService(
          languageId: 'json',
          diagnostics: JsonDiagnosticsOptions.json,
        );
        expect(service.validate('{'), isNotEmpty);
        service.configure(
          diagnostics: JsonDiagnosticsOptions.json.copyWith(validate: false),
        );
        expect(service.validate('{'), isEmpty);
        service.configure(diagnostics: JsonDiagnosticsOptions.json);
        expect(service.validate('{'), isNotEmpty);
      },
    );

    test('configure without diagnostics resets validate/allowComments to upstream defaults (wave148)', () {
      // Upstream `JSONValidation.configure` writes both switches on every
      // configure: `validate !== false` (default true) and `allowComments`
      // (Monaco jsonDefaults / JSONValidation field default true). A null or
      // omitted `diagnostics` must therefore not keep a previous
      // `validate: false` / `allowComments: false`.
      final JsonLanguageService service = JsonLanguageService(
        languageId: 'json',
        diagnostics: const JsonDiagnosticsOptions(
          validate: false,
          allowComments: false,
          comments: null,
          trailingCommas: null,
          schemaValidation: JsonSeverity.ignore,
          schemaRequest: JsonSeverity.ignore,
        ),
      );
      const String commentText = '// comment\n{"a": 1}';
      expect(service.validate('{'), isEmpty);
      // `validate: false` suppresses every diagnostic, comments included.
      expect(service.validate(commentText), isEmpty);

      // Omitted argument.
      service.configure();
      expect(service.diagnosticsOptions.validate, isTrue);
      expect(service.diagnosticsOptions.allowComments, isTrue);
      // The remaining persisted options stay as configured (upstream
      // JSONValidation.configure only writes validationEnabled/commentSeverity).
      expect(service.diagnosticsOptions.schemaValidation, JsonSeverity.ignore);
      expect(service.diagnosticsOptions.schemaRequest, JsonSeverity.ignore);
      expect(service.validate('{'), isNotEmpty);
      // With `comments` unset and allowComments reset to true, comments are
      // tolerated again.
      expect(service.validate(commentText), isEmpty);

      // Explicit `allowComments: false` with validation enabled reports
      // comments as errors; `diagnostics: null` resets that too.
      service.configure(
        diagnostics: const JsonDiagnosticsOptions(
          validate: true,
          allowComments: false,
        ),
      );
      expect(service.validate('{'), isNotEmpty);
      expect(service.validate(commentText), hasLength(1));
      service.configure(diagnostics: null);
      expect(service.diagnosticsOptions.validate, isTrue);
      expect(service.diagnosticsOptions.allowComments, isTrue);
      expect(service.validate(commentText), isEmpty);

      // Explicit null also resets a previous `validate: false`.
      service.configure(
        diagnostics: const JsonDiagnosticsOptions(validate: false),
      );
      expect(service.validate('{'), isEmpty);
      service.configure(diagnostics: null);
      expect(service.diagnosticsOptions.validate, isTrue);
      expect(service.validate('{'), isNotEmpty);
    });

    test('configure without diagnostics keeps the language jsonc defaults for other options', () {
      final JsonLanguageService service = JsonLanguageService(
        languageId: 'jsonc',
        diagnostics: JsonDiagnosticsOptions.jsonc,
      );
      const String text = '// comment\n{"a": 1,}';
      service.configure(
        diagnostics: JsonDiagnosticsOptions.jsonc.copyWith(
          validate: false,
          allowComments: false,
        ),
      );
      expect(service.validate(text), isEmpty);
      service.configure();
      expect(service.diagnosticsOptions.validate, isTrue);
      expect(service.diagnosticsOptions.allowComments, isTrue);
      // An explicit `comments: ignore` still overrides allowComments, and
      // the jsonc trailing-comma warning default is preserved.
      expect(service.diagnosticsOptions.comments, JsonSeverity.ignore);
      final List<JsonDiagnostic> diagnostics = service.validate(text);
      expect(diagnostics, hasLength(1));
      expect(diagnostics.single.code, JsonErrorCode.trailingComma);
      expect(diagnostics.single.severity, MarkerSeverity.warning);
    });
  });
}
