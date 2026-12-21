// JsonLanguageMode diagnostics + async executor tests:
//   * MarkerService publication/clearing, custom owner isolation;
//   * document-version staleness and request supersession;
//   * language-id resolver handling;
//   * injectable async executor success/failure/timeout/cancellation;
//   * debounced `bindDiagnostics` (immediate validation, rapid-edit coalescing,
//     clear/cancel, dispose cleanup, rebinding);
//   * provider-level async behaviour: stale discard, cancellation -> null,
//     timeout/error propagation and isolation by the existing feature services.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/document_symbol.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json_bindings.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

import 'json_mode_test_support.dart';
import 'json_test_support.dart';

/// Executor that either answers immediately from [compute] or holds each call
/// on a [Completer] so tests can control completion order.
class _ControlledExecutor implements JsonLanguageExecutor {
  _ControlledExecutor({this.hold = true, this.compute});

  final bool hold;
  final Object? Function(JsonLanguageRequest<Object?> request)? compute;
  final List<Completer<Object?>> gates = <Completer<Object?>>[];
  final List<JsonLanguageRequest<Object?>> requests =
      <JsonLanguageRequest<Object?>>[];
  int calls = 0;

  @override
  Future<T> execute<T>(
    JsonLanguageRequest<T> request, {
    CancellationToken? token,
  }) {
    calls++;
    requests.add(request);
    if (!hold) {
      final Object? value = compute?.call(request);
      return Future<T>.value(value as T);
    }
    final Completer<Object?> gate = Completer<Object?>();
    gates.add(gate);
    return gate.future.then((Object? value) => value as T);
  }

  /// Completes the oldest pending gate.
  void completeNext(Object? value) => gates.removeAt(0).complete(value);

  /// Fails the oldest pending gate.
  void failNext(Object error, [StackTrace? stackTrace]) =>
      gates.removeAt(0).completeError(error, stackTrace);
}

/// Computes the in-process result for a request, simulating a worker that
/// produces the same values as the synchronous JSON service.
Object? _computeResult(
  JsonLanguageRequest<Object?> request,
  JsonLanguageService reference,
) {
  return switch (request) {
    JsonValidateRequest r => reference.validate(
      r.text,
      options: r.options,
      uri: r.uri,
    ),
    JsonFormattingRequest r => reference.format(r.text, options: r.options),
    JsonFormatRangeRequest r => reference.formatRange(
      r.text,
      r.range,
      options: r.options,
    ),
    JsonDocumentSymbolsRequest r => reference.documentSymbols(
      r.text,
      resultLimit: r.resultLimit,
    ),
    JsonFoldingRangesRequest r => reference.foldingRanges(
      r.text,
      rangeLimit: r.rangeLimit,
    ),
    JsonSelectionRangesRequest r => reference.selectionRanges(
      r.text,
      r.positions,
    ),
    JsonDocumentColorsRequest r => reference.documentColors(r.text, uri: r.uri),
    JsonCompletionRequest r => reference.complete(
      r.text,
      r.position,
      uri: r.uri,
      includeValueTemplates: r.includeValueTemplates,
      includeColorHexTemplates: r.includeColorHexTemplates,
    ),
    JsonHoverRequest r => reference.hover(r.text, r.position, uri: r.uri),
  };
}

/// Replaces the whole document text through a normal edit (bumps the version).
void _replaceText(Document model, String text) {
  model.applyEdits(<ValidAnnotatedEditOperation>[
    ValidAnnotatedEditOperation(
      null,
      model.getFullModelRange(),
      text,
      false,
      false,
      false,
    ),
  ]);
}

void main() {
  group('diagnostics publication', () {
    test(
      'publishes markers, clears on valid document, clearDiagnostics clears',
      () async {
        final MarkerService markers = MarkerService();
        final JsonLanguageMode mode = JsonLanguageMode(markers: markers);
        final Document model = Document.create('{"a": 1,}');

        JsonDiagnosticsPublishResult result = await mode.publishDiagnostics(
          model,
        );
        expect(result.status, JsonDiagnosticsPublishStatus.published);
        expect(result.published, isTrue);
        expect(result.documentVersion, 0);
        expect(result.error, isNull);
        expect(result.markers, hasLength(1));
        final MarkerData marker = result.markers.single;
        expect(marker.message, 'Trailing comma');
        expect(marker.code, '519');
        expect(marker.source, 'json');
        expect(marker.severity, MarkerSeverity.error);
        expect(marker.range, Range(1, 8, 1, 9));
        expect(
          markers.markersFor(model, owner: 'builtin:json').map(markerToJson),
          result.markers.map(markerToJson),
        );
        expect(markers.ownersFor(model), <String>['builtin:json']);

        // Fixing the document replaces and removes the owner's markers.
        _replaceText(model, '{"a": 1}');
        expect(model.getVersionId(), 1);
        result = await mode.publishDiagnostics(model);
        expect(result.status, JsonDiagnosticsPublishStatus.published);
        expect(result.documentVersion, 1);
        expect(result.markers, isEmpty);
        expect(markers.markersFor(model), isEmpty);
        expect(markers.ownersFor(model), isEmpty);

        // Invalid again, then explicit clear.
        _replaceText(model, '{"a": 1,}');
        result = await mode.publishDiagnostics(model);
        expect(result.markers, hasLength(1));
        expect(markers.markersFor(model), hasLength(1));
        mode.clearDiagnostics(model);
        expect(markers.markersFor(model), isEmpty);
        expect(markers.ownersFor(model), isEmpty);
        mode.dispose();
      },
    );

    test(
      'custom marker owner isolates markers from the default owner',
      () async {
        final MarkerService markers = MarkerService();
        final JsonLanguageMode custom = JsonLanguageMode(
          config: const JsonLanguageModeConfig(markerOwner: 'custom:json'),
          markers: markers,
        );
        final JsonLanguageMode builtin = JsonLanguageMode(markers: markers);
        expect(custom.markerOwner, 'custom:json');
        expect(builtin.markerOwner, 'builtin:json');

        final Document model = Document.create('{"a": 1,}');
        await custom.publishDiagnostics(model);
        await builtin.publishDiagnostics(model);
        expect(markers.ownersFor(model).toSet(), <String>{
          'custom:json',
          'builtin:json',
        });
        expect(markers.markersFor(model, owner: 'custom:json'), hasLength(1));
        expect(markers.markersFor(model, owner: 'builtin:json'), hasLength(1));

        // Clearing one owner leaves the other intact.
        custom.clearDiagnostics(model);
        expect(markers.markersFor(model, owner: 'custom:json'), isEmpty);
        expect(markers.markersFor(model, owner: 'builtin:json'), hasLength(1));

        // Publishing an empty result only removes the publishing owner.
        _replaceText(model, '{"a": 1}');
        final JsonDiagnosticsPublishResult cleared = await builtin
            .publishDiagnostics(model);
        expect(cleared.published, isTrue);
        expect(cleared.markers, isEmpty);
        expect(markers.markersFor(model), isEmpty);

        custom.dispose();
        builtin.dispose();
      },
    );

    test('stale result for an older document version is dropped', () async {
      final MarkerService markers = MarkerService();
      final JsonLanguageMode syncMode = JsonLanguageMode(markers: markers);
      final Document model = Document.create('{"a": 1,}');
      // Seed markers from the invalid version 0.
      final JsonDiagnosticsPublishResult seed = await syncMode
          .publishDiagnostics(model);
      expect(seed.published, isTrue);
      expect(markers.markersFor(model, owner: 'builtin:json'), hasLength(1));

      _replaceText(model, '{"a": 1}'); // version 1
      final _ControlledExecutor executor = _ControlledExecutor();
      final JsonLanguageMode asyncMode = JsonLanguageMode(
        config: const JsonLanguageModeConfig(policy: fastPolicy),
        executor: executor,
        markers: markers,
      );
      final Future<JsonDiagnosticsPublishResult> future = asyncMode
          .publishDiagnostics(model);
      expect(executor.requests, hasLength(1));
      expect(executor.requests.single.documentVersion, 1);

      // The document changes again before the async result arrives.
      _replaceText(model, '{"a": 1, "b": [1, 2]}'); // version 2
      executor.completeNext(<JsonDiagnostic>[]); // would clear markers if used
      final JsonDiagnosticsPublishResult result = await future;
      expect(result.status, JsonDiagnosticsPublishStatus.stale);
      expect(result.published, isFalse);
      expect(result.documentVersion, 1);
      expect(result.markers, isEmpty);
      // Version 0's markers are untouched; the stale result was not written.
      expect(markers.markersFor(model, owner: 'builtin:json'), hasLength(1));
      expect(
        markers.markersFor(model, owner: 'builtin:json').single.code,
        '519',
      );

      syncMode.dispose();
      asyncMode.dispose();
    });

    test('a newer request supersedes an older one for the same version', () async {
      final MarkerService markers = MarkerService();
      final _ControlledExecutor executor = _ControlledExecutor();
      final JsonLanguageMode mode = JsonLanguageMode(
        config: const JsonLanguageModeConfig(policy: fastPolicy),
        executor: executor,
        markers: markers,
      );
      final JsonLanguageService reference = JsonLanguageService();
      final Document model = Document.create('{"a": 1,}');

      final Future<JsonDiagnosticsPublishResult> first = mode
          .publishDiagnostics(model);
      final Future<JsonDiagnosticsPublishResult> second = mode
          .publishDiagnostics(model);
      expect(executor.calls, 2);
      expect(executor.gates, hasLength(2));
      // Requests carry the same captured version; the second is the latest.
      expect(executor.requests[0].documentVersion, 0);
      expect(executor.requests[1].documentVersion, 0);

      // Complete the newer request first: it publishes the trailing-comma error.
      executor.gates[1].complete(reference.validate('{"a": 1,}'));
      final JsonDiagnosticsPublishResult secondResult = await second;
      expect(secondResult.status, JsonDiagnosticsPublishStatus.published);
      expect(secondResult.markers, hasLength(1));
      expect(markers.markersFor(model, owner: 'builtin:json'), hasLength(1));

      // The older request completes later with a valid (empty) result; it must
      // be treated as stale and must not clear the newer markers.
      executor.gates[0].complete(<JsonDiagnostic>[]);
      final JsonDiagnosticsPublishResult firstResult = await first;
      expect(firstResult.status, JsonDiagnosticsPublishStatus.stale);
      expect(firstResult.published, isFalse);
      expect(firstResult.markers, isEmpty);
      expect(markers.markersFor(model, owner: 'builtin:json'), hasLength(1));

      mode.dispose();
    });

    test(
      'async executor success publishes markers and direct calls match',
      () async {
        final JsonLanguageService reference = JsonLanguageService();
        final _ControlledExecutor executor = _ControlledExecutor(
          hold: false,
          compute: (JsonLanguageRequest<Object?> request) =>
              _computeResult(request, reference),
        );
        final MarkerService markers = MarkerService();
        final JsonLanguageMode mode = JsonLanguageMode(
          config: const JsonLanguageModeConfig(policy: fastPolicy),
          executor: executor,
          markers: markers,
        );
        final Document model = Document.create('// c\n{"a": }');
        final JsonDiagnosticsPublishResult result = await mode
            .publishDiagnostics(model);
        expect(executor.calls, 1);
        expect(executor.requests.single.method, JsonLanguageMethod.validate);
        expect(result.status, JsonDiagnosticsPublishStatus.published);
        expect(result.documentVersion, 0);
        expect(result.markers, hasLength(2));
        expect(result.markers.map((MarkerData m) => m.code), <String?>[
          '516',
          '521',
        ]);
        expect(
          markers.markersFor(model, owner: 'builtin:json').map(markerToJson),
          result.markers.map(markerToJson),
        );

        final List<JsonDiagnostic> diagnostics = await mode.validate(model);
        expect(executor.calls, 2);
        expect(
          diagnostics.map(diagnosticToJson).toList(),
          <Map<String, dynamic>>[
            <String, dynamic>{
              'range': <int>[2, 7, 2, 8],
              'severity': 'error',
              'message': 'Value expected',
              'code': 516,
              'source': 'json',
            },
            <String, dynamic>{
              'range': <int>[1, 1, 1, 5],
              'severity': 'error',
              'message': 'Comments are not permitted in JSON.',
              'code': 521,
              'source': null,
            },
          ],
        );
        mode.dispose();
      },
    );

    test(
      'executor failure is reported and direct calls throw the error',
      () async {
        final MarkerService markers = MarkerService();
        final JsonLanguageMode syncMode = JsonLanguageMode(markers: markers);
        final Document model = Document.create('{"a": 1,}');
        await syncMode.publishDiagnostics(model);
        expect(markers.markersFor(model, owner: 'builtin:json'), hasLength(1));

        final _ControlledExecutor failing = _ControlledExecutor(
          hold: false,
          compute: (JsonLanguageRequest<Object?> request) =>
              throw StateError('worker exploded'),
        );
        final JsonLanguageMode mode = JsonLanguageMode(
          config: const JsonLanguageModeConfig(policy: fastPolicy),
          executor: failing,
          markers: markers,
        );
        final JsonDiagnosticsPublishResult result = await mode
            .publishDiagnostics(model);
        expect(result.status, JsonDiagnosticsPublishStatus.failed);
        expect(result.published, isFalse);
        expect(result.error, isA<StateError>());
        expect((result.error! as StateError).message, 'worker exploded');
        expect(result.markers, isEmpty);
        // Existing markers are left untouched on failure.
        expect(markers.markersFor(model, owner: 'builtin:json'), hasLength(1));

        await expectLater(
          mode.validate(model),
          throwsA(
            isA<StateError>().having(
              (StateError e) => e.message,
              'message',
              'worker exploded',
            ),
          ),
        );
        expect(failing.calls, 2);
        syncMode.dispose();
        mode.dispose();
      },
    );

    test('timeout is reported as timedOut and direct calls throw', () async {
      final MarkerService markers = MarkerService();
      final JsonLanguageMode syncMode = JsonLanguageMode(markers: markers);
      final Document model = Document.create('{"a": 1,}');
      await syncMode.publishDiagnostics(model);
      expect(markers.markersFor(model, owner: 'builtin:json'), hasLength(1));

      final _ControlledExecutor hanging = _ControlledExecutor();
      const JsonExecutorPolicy policy = JsonExecutorPolicy(
        timeout: Duration(milliseconds: 15),
        cancellationPollInterval: Duration(milliseconds: 1),
      );
      final JsonLanguageMode mode = JsonLanguageMode(
        config: const JsonLanguageModeConfig(policy: policy),
        executor: hanging,
        markers: markers,
      );
      final JsonDiagnosticsPublishResult result = await mode.publishDiagnostics(
        model,
      );
      expect(result.status, JsonDiagnosticsPublishStatus.timedOut);
      expect(result.published, isFalse);
      expect(result.error, isA<JsonRequestTimeoutException>());
      expect(result.markers, isEmpty);
      expect(markers.markersFor(model, owner: 'builtin:json'), hasLength(1));

      await expectLater(
        mode.validate(model),
        throwsA(isA<JsonRequestTimeoutException>()),
      );
      expect(hanging.calls, 2);
      syncMode.dispose();
      mode.dispose();
    });

    test(
      'cancellation is reported as cancelled and direct calls throw',
      () async {
        final MarkerService markers = MarkerService();
        final JsonLanguageMode syncMode = JsonLanguageMode(markers: markers);
        final Document model = Document.create('{"a": 1,}');
        await syncMode.publishDiagnostics(model);
        expect(markers.markersFor(model, owner: 'builtin:json'), hasLength(1));

        final _ControlledExecutor hanging = _ControlledExecutor();
        final JsonLanguageMode mode = JsonLanguageMode(
          config: const JsonLanguageModeConfig(policy: fastPolicy),
          executor: hanging,
          markers: markers,
        );

        // Pre-cancelled token: executor is never called.
        final CancellationTokenSource preCancelled = CancellationTokenSource()
          ..cancel();
        final JsonDiagnosticsPublishResult preResult = await mode
            .publishDiagnostics(model, token: preCancelled.token);
        expect(preResult.status, JsonDiagnosticsPublishStatus.cancelled);
        expect(preResult.published, isFalse);
        expect(preResult.error, isA<JsonRequestCancelledException>());
        expect(hanging.calls, 0);
        expect(markers.markersFor(model, owner: 'builtin:json'), hasLength(1));

        // In-flight cancellation settles without waiting for the executor.
        final CancellationTokenSource inFlight = CancellationTokenSource();
        final Future<JsonDiagnosticsPublishResult> future = mode
            .publishDiagnostics(model, token: inFlight.token);
        await Future<void>.delayed(Duration.zero);
        expect(hanging.calls, 1);
        inFlight.cancel();
        final JsonDiagnosticsPublishResult result = await future;
        expect(result.status, JsonDiagnosticsPublishStatus.cancelled);
        expect(result.published, isFalse);
        expect(result.error, isA<JsonRequestCancelledException>());
        expect(result.markers, isEmpty);
        expect(markers.markersFor(model, owner: 'builtin:json'), hasLength(1));

        // Direct method throws the typed cancellation error.
        await expectLater(
          mode.validate(model, token: preCancelled.token),
          throwsA(isA<JsonRequestCancelledException>()),
        );
        expect(hanging.calls, 1);
        syncMode.dispose();
        mode.dispose();
      },
    );

    test('languageIdResolver skips documents that switched language', () async {
      String currentLanguage = 'json';
      final JsonLanguageService reference = JsonLanguageService();
      final _ControlledExecutor executor = _ControlledExecutor(
        hold: false,
        compute: (JsonLanguageRequest<Object?> request) =>
            _computeResult(request, reference),
      );
      final MarkerService markers = MarkerService();
      final JsonLanguageMode mode = JsonLanguageMode(
        config: JsonLanguageModeConfig(
          policy: fastPolicy,
          languageIdResolver: (Document model) => currentLanguage,
        ),
        executor: executor,
        markers: markers,
      );
      final Document model = Document.create('{"a": 1,}');

      final JsonDiagnosticsPublishResult published = await mode
          .publishDiagnostics(model);
      expect(published.published, isTrue);
      expect(executor.calls, 1);
      expect(markers.markersFor(model, owner: 'builtin:json'), hasLength(1));

      // The document is now a JSONC document: no validation runs and the old
      // JSON markers are cleared (upstream removes markers on language change).
      currentLanguage = 'jsonc';
      final JsonDiagnosticsPublishResult mismatch = await mode
          .publishDiagnostics(model);
      expect(mismatch.status, JsonDiagnosticsPublishStatus.languageMismatch);
      expect(mismatch.published, isFalse);
      expect(mismatch.error, isNull);
      expect(executor.calls, 1);
      expect(markers.markersFor(model), isEmpty);
      expect(markers.ownersFor(model), isEmpty);

      // Switching back resumes publication.
      currentLanguage = 'json';
      final JsonDiagnosticsPublishResult republished = await mode
          .publishDiagnostics(model);
      expect(republished.published, isTrue);
      expect(executor.calls, 2);
      expect(markers.markersFor(model, owner: 'builtin:json'), hasLength(1));
      mode.dispose();
    });

    test(
      'language switch while a validation is in flight discards it',
      () async {
        String currentLanguage = 'json';
        final JsonLanguageService reference = JsonLanguageService();
        final _ControlledExecutor executor = _ControlledExecutor();
        final MarkerService markers = MarkerService();
        final JsonLanguageMode mode = JsonLanguageMode(
          config: JsonLanguageModeConfig(
            policy: fastPolicy,
            languageIdResolver: (Document model) => currentLanguage,
          ),
          executor: executor,
          markers: markers,
        );
        final Document model = Document.create('{"a": 1,}');
        final Future<JsonDiagnosticsPublishResult> future = mode
            .publishDiagnostics(model);
        await Future<void>.delayed(Duration.zero);
        expect(executor.calls, 1);

        currentLanguage = 'jsonc';
        executor.completeNext(reference.validate('{"a": 1,}'));
        final JsonDiagnosticsPublishResult result = await future;
        expect(result.status, JsonDiagnosticsPublishStatus.languageMismatch);
        expect(result.published, isFalse);
        expect(markers.markersFor(model), isEmpty);
        expect(executor.calls, 1);
        mode.dispose();
      },
    );
  });

  group('bindDiagnostics', () {
    test('validates on bind, debounces/coalesces edits and cleans up on dispose', () async {
      final JsonLanguageService reference = JsonLanguageService();
      final _ControlledExecutor executor = _ControlledExecutor(
        hold: false,
        compute: (JsonLanguageRequest<Object?> request) =>
            _computeResult(request, reference),
      );
      final MarkerService markers = MarkerService();
      final JsonLanguageMode mode = JsonLanguageMode(
        config: const JsonLanguageModeConfig(policy: fastPolicy),
        executor: executor,
        markers: markers,
      );
      final Document model = Document.create('{"a": 1,}');
      final JsonDocumentDiagnosticsHandle handle = mode.bindDiagnostics(
        model,
        debounce: const Duration(milliseconds: 10),
      );
      expect(handle.isDisposed, isFalse);

      // Upstream validates immediately when a model is added.
      final JsonDiagnosticsPublishResult initial =
          await handle.initialValidation;
      expect(initial.status, JsonDiagnosticsPublishStatus.published);
      expect(initial.documentVersion, 0);
      expect(initial.markers, hasLength(1));
      expect(executor.calls, 1);
      expect(markers.markersFor(model, owner: 'builtin:json'), hasLength(1));

      // Rapid edits before the debounce fires coalesce into one validation of
      // the final text.
      _replaceText(model, '{"a": 1}');
      _replaceText(model, '{"a": 2,}');
      _replaceText(model, '{"a": 3,}');
      expect(executor.calls, 1);
      await waitFor(
        () => executor.calls == 2,
        reason: 'debounced validation after rapid edits',
      );
      expect(executor.calls, 2);
      expect(executor.requests.last.text, '{"a": 3,}');
      expect(executor.requests.last.documentVersion, model.getVersionId());
      expect(markers.markersFor(model, owner: 'builtin:json'), hasLength(1));

      // Fixing the document clears the markers.
      _replaceText(model, '{"a": 3}');
      await waitFor(
        () => markers.markersFor(model).isEmpty,
        reason: 'valid document should clear markers',
      );
      expect(executor.calls, 3);
      expect(markers.ownersFor(model), isEmpty);

      // Dispose removes the listener, cancels pending work and clears markers.
      handle.dispose();
      expect(handle.isDisposed, isTrue);
      expect(markers.markersFor(model), isEmpty);
      _replaceText(model, '{"a": 4,}');
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(executor.calls, 3);
      expect(markers.markersFor(model), isEmpty);
      await expectLater(handle.validateNow(), throwsStateError);
      handle.dispose(); // idempotent
      mode.dispose();
    });

    test(
      'clearOnDispose=false keeps markers; clearDiagnostics still clears',
      () async {
        final MarkerService markers = MarkerService();
        final JsonLanguageMode mode = JsonLanguageMode(markers: markers);
        final Document model = Document.create('{"a": 1,}');
        final JsonDocumentDiagnosticsHandle handle = mode.bindDiagnostics(
          model,
          debounce: const Duration(milliseconds: 5),
          clearOnDispose: false,
        );
        final JsonDiagnosticsPublishResult initial =
            await handle.initialValidation;
        expect(initial.published, isTrue);
        expect(markers.markersFor(model, owner: 'builtin:json'), hasLength(1));

        handle.dispose();
        expect(handle.isDisposed, isTrue);
        expect(markers.markersFor(model, owner: 'builtin:json'), hasLength(1));
        mode.clearDiagnostics(model);
        expect(markers.markersFor(model), isEmpty);
        mode.dispose();
      },
    );

    test(
      'validateNow cancels the pending debounce and validates immediately',
      () async {
        final JsonLanguageService reference = JsonLanguageService();
        final _ControlledExecutor executor = _ControlledExecutor(
          hold: false,
          compute: (JsonLanguageRequest<Object?> request) =>
              _computeResult(request, reference),
        );
        final MarkerService markers = MarkerService();
        final JsonLanguageMode mode = JsonLanguageMode(
          config: const JsonLanguageModeConfig(policy: fastPolicy),
          executor: executor,
          markers: markers,
        );
        final Document model = Document.create('{"a": 1,}');
        final JsonDocumentDiagnosticsHandle handle = mode.bindDiagnostics(
          model,
          debounce: const Duration(milliseconds: 60),
        );
        await handle.initialValidation;
        expect(executor.calls, 1);
        expect(markers.markersFor(model), hasLength(1));

        _replaceText(model, '{"a": 1}'); // schedules a 60 ms debounce
        final JsonDiagnosticsPublishResult result = await handle.validateNow();
        expect(result.status, JsonDiagnosticsPublishStatus.published);
        expect(result.markers, isEmpty);
        expect(executor.calls, 2);
        expect(markers.markersFor(model), isEmpty);

        // The cancelled debounce must not run a third validation.
        await Future<void>.delayed(const Duration(milliseconds: 90));
        expect(executor.calls, 2);
        expect(markers.markersFor(model), isEmpty);
        handle.dispose();
        mode.dispose();
      },
    );

    test('clearDiagnostics cancels a pending debounced validation', () async {
      final JsonLanguageService reference = JsonLanguageService();
      final _ControlledExecutor executor = _ControlledExecutor(
        hold: false,
        compute: (JsonLanguageRequest<Object?> request) =>
            _computeResult(request, reference),
      );
      final MarkerService markers = MarkerService();
      final JsonLanguageMode mode = JsonLanguageMode(
        config: const JsonLanguageModeConfig(policy: fastPolicy),
        executor: executor,
        markers: markers,
      );
      final Document model = Document.create('{"a": 1}');
      final JsonDocumentDiagnosticsHandle handle = mode.bindDiagnostics(
        model,
        debounce: const Duration(milliseconds: 30),
      );
      await handle.initialValidation;
      expect(executor.calls, 1);

      _replaceText(model, '{"a": 1,}');
      mode.clearDiagnostics(model);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(executor.calls, 1);
      expect(markers.markersFor(model), isEmpty);
      handle.dispose();
      mode.dispose();
    });

    test(
      'language mismatch at bind clears markers and reports the status',
      () async {
        String currentLanguage = 'json';
        final MarkerService markers = MarkerService();
        final JsonLanguageMode syncMode = JsonLanguageMode(
          config: JsonLanguageModeConfig(
            markerOwner: 'builtin:json',
            languageIdResolver: (Document model) => currentLanguage,
          ),
          markers: markers,
        );
        final Document model = Document.create('{"a": 1,}');
        final JsonDiagnosticsPublishResult seed = await syncMode
            .publishDiagnostics(model);
        expect(seed.published, isTrue);
        expect(markers.markersFor(model, owner: 'builtin:json'), hasLength(1));

        currentLanguage = 'jsonc';
        final JsonDocumentDiagnosticsHandle handle = syncMode.bindDiagnostics(
          model,
          debounce: const Duration(milliseconds: 5),
        );
        final JsonDiagnosticsPublishResult initial =
            await handle.initialValidation;
        expect(initial.status, JsonDiagnosticsPublishStatus.languageMismatch);
        expect(initial.published, isFalse);
        expect(markers.markersFor(model), isEmpty);
        handle.dispose();
        syncMode.dispose();
      },
    );

    test('rebinding a document replaces the previous binding', () async {
      final JsonLanguageService reference = JsonLanguageService();
      final _ControlledExecutor executor = _ControlledExecutor(
        hold: false,
        compute: (JsonLanguageRequest<Object?> request) =>
            _computeResult(request, reference),
      );
      final MarkerService markers = MarkerService();
      final JsonLanguageMode mode = JsonLanguageMode(
        config: const JsonLanguageModeConfig(policy: fastPolicy),
        executor: executor,
        markers: markers,
      );
      final Document model = Document.create('{"a": 1,}');
      final JsonDocumentDiagnosticsHandle first = mode.bindDiagnostics(
        model,
        debounce: const Duration(milliseconds: 5),
      );
      await first.initialValidation;
      expect(executor.calls, 1);

      final JsonDocumentDiagnosticsHandle second = mode.bindDiagnostics(
        model,
        debounce: const Duration(milliseconds: 5),
      );
      expect(first.isDisposed, isTrue);
      expect(second.isDisposed, isFalse);
      final JsonDiagnosticsPublishResult initial =
          await second.initialValidation;
      expect(initial.published, isTrue);
      expect(executor.calls, 2);

      _replaceText(model, '{"a": 2,}');
      await waitFor(
        () => executor.calls >= 3,
        reason: 'one validation for the bound document',
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      // Only the second binding is listening: one validation per edit.
      expect(executor.calls, 3);
      expect(markers.markersFor(model, owner: 'builtin:json'), hasLength(1));
      second.dispose();
      mode.dispose();
    });

    test('mode.dispose disposes bindings and clears their markers', () async {
      final MarkerService markers = MarkerService();
      final JsonLanguageMode mode = JsonLanguageMode(markers: markers);
      final Document model = Document.create('{"a": 1,}');
      final JsonDocumentDiagnosticsHandle handle = mode.bindDiagnostics(
        model,
        debounce: const Duration(milliseconds: 5),
      );
      await handle.initialValidation;
      expect(markers.markersFor(model, owner: 'builtin:json'), hasLength(1));

      mode.dispose();
      expect(handle.isDisposed, isTrue);
      expect(mode.isDisposed, isTrue);
      expect(markers.markersFor(model), isEmpty);
      expect(markers.ownersFor(model), isEmpty);
    });
  });

  group('provider async behaviour', () {
    test('async provider success drives DocumentSymbolService', () async {
      final JsonLanguageService reference = JsonLanguageService();
      final _ControlledExecutor executor = _ControlledExecutor(
        hold: false,
        compute: (JsonLanguageRequest<Object?> request) =>
            _computeResult(request, reference),
      );
      final JsonLanguageMode mode = JsonLanguageMode(
        config: const JsonLanguageModeConfig(policy: fastPolicy),
        executor: executor,
        markers: MarkerService(),
      );
      final DocumentSymbolService symbols = DocumentSymbolService();
      mode.register(documentSymbols: symbols);
      final MonacoEditorController controller = MonacoEditorController(
        text: '{"a": {"b": 1}}',
        languageId: 'json',
      );
      final List<DocumentSymbol> result = await symbols.provideSymbols(
        controller: controller,
      );
      expect(executor.calls, 1);
      expect(
        executor.requests.single.method,
        JsonLanguageMethod.documentSymbols,
      );
      expect(result, hasLength(1));
      expect(result.single.name, 'a');
      expect(result.single.children.single.name, 'b');
      expect(result.single.children.single.detail, '1');
      controller.dispose();
      mode.dispose();
    });

    test('stale provider result throws and services ignore it', () async {
      final JsonLanguageService reference = JsonLanguageService();
      final _ControlledExecutor executor = _ControlledExecutor();
      final JsonLanguageMode mode = JsonLanguageMode(
        config: const JsonLanguageModeConfig(policy: fastPolicy),
        executor: executor,
        markers: MarkerService(),
      );
      final DocumentSymbolService symbols = DocumentSymbolService();
      mode.register(documentSymbols: symbols);
      final MonacoEditorController controller = MonacoEditorController(
        text: '{"a": 1}',
        languageId: 'json',
      );

      final Future<List<DocumentSymbol>> serviceFuture = symbols.provideSymbols(
        controller: controller,
      );
      expect(executor.calls, 1);
      expect(executor.requests.single.documentVersion, 0);
      _replaceText(controller.model, '{"b": 2}');
      expect(controller.model.getVersionId(), 1);
      // Complete with the symbols computed for the old (version 0) text.
      executor.completeNext(reference.documentSymbols('{"a": 1}'));
      final List<DocumentSymbol> result = await serviceFuture;
      // The provider threw JsonRequestStaleException; DocumentSymbolService
      // caught it and returned no stale symbols.
      expect(result, isEmpty);
      expect(executor.calls, 1);

      // Direct provider call exposes the typed stale error.
      final _ControlledExecutor directExecutor = _ControlledExecutor();
      final JsonLanguageMode directMode = JsonLanguageMode(
        config: const JsonLanguageModeConfig(policy: fastPolicy),
        executor: directExecutor,
        markers: MarkerService(),
      );
      final Document model = Document.create('{"a": 1}');
      final Future<List<DocumentSymbol>?> directFuture = directMode
          .documentSymbolProvider
          .provideDocumentSymbols(model, activeToken());
      _replaceText(model, '{"b": 2}');
      directExecutor.completeNext(reference.documentSymbols('{"a": 1}'));
      await expectLater(
        directFuture,
        throwsA(
          isA<JsonRequestStaleException>()
              .having(
                (JsonRequestStaleException e) => e.requestedVersion,
                'requestedVersion',
                0,
              )
              .having(
                (JsonRequestStaleException e) => e.currentVersion,
                'currentVersion',
                1,
              )
              .having(
                (JsonRequestStaleException e) => e.method,
                'method',
                JsonLanguageMethod.documentSymbols,
              ),
        ),
      );
      controller.dispose();
      mode.dispose();
      directMode.dispose();
    });

    test(
      'provider cancellation returns null; errors propagate to the service',
      () async {
        final _ControlledExecutor hanging = _ControlledExecutor();
        final JsonLanguageMode hangingMode = JsonLanguageMode(
          config: const JsonLanguageModeConfig(policy: fastPolicy),
          executor: hanging,
          markers: MarkerService(),
        );
        final Document model = Document.create('{"a": 1}');
        // Pre-cancelled: null, executor not called.
        final CancellationTokenSource preCancelled = CancellationTokenSource()
          ..cancel();
        expect(
          await hangingMode.documentSymbolProvider.provideDocumentSymbols(
            model,
            preCancelled.token,
          ),
          isNull,
        );
        expect(hanging.calls, 0);

        // In-flight cancellation: null, executor result ignored.
        final CancellationTokenSource inFlight = CancellationTokenSource();
        final Future<List<DocumentSymbol>?> future = hangingMode
            .documentSymbolProvider
            .provideDocumentSymbols(model, inFlight.token);
        await Future<void>.delayed(Duration.zero);
        expect(hanging.calls, 1);
        inFlight.cancel();
        expect(await future, isNull);

        // Executor failure propagates from the provider directly...
        final _ControlledExecutor failing = _ControlledExecutor(
          hold: false,
          compute: (JsonLanguageRequest<Object?> request) =>
              throw StateError('executor down'),
        );
        final JsonLanguageMode failingMode = JsonLanguageMode(
          config: const JsonLanguageModeConfig(policy: fastPolicy),
          executor: failing,
          markers: MarkerService(),
        );
        await expectLater(
          failingMode.documentSymbolProvider.provideDocumentSymbols(
            model,
            activeToken(),
          ),
          throwsA(isA<StateError>()),
        );

        // ...and the existing service isolates it (no symbols, no throw).
        final DocumentSymbolService symbols = DocumentSymbolService();
        failingMode.register(documentSymbols: symbols);
        final MonacoEditorController controller = MonacoEditorController(
          text: '{"a": 1}',
          languageId: 'json',
        );
        final List<DocumentSymbol> result = await symbols.provideSymbols(
          controller: controller,
        );
        expect(result, isEmpty);
        expect(failing.calls, 2);
        controller.dispose();
        hangingMode.dispose();
        failingMode.dispose();
      },
    );

    test('provider timeout throws and the service isolates it', () async {
      final _ControlledExecutor hanging = _ControlledExecutor();
      final JsonLanguageMode mode = JsonLanguageMode(
        config: const JsonLanguageModeConfig(
          policy: JsonExecutorPolicy(
            timeout: Duration(milliseconds: 10),
            cancellationPollInterval: Duration(milliseconds: 1),
          ),
        ),
        executor: hanging,
        markers: MarkerService(),
      );
      final Document model = Document.create('{"a": 1}');
      await expectLater(
        mode.documentSymbolProvider.provideDocumentSymbols(
          model,
          activeToken(),
        ),
        throwsA(isA<JsonRequestTimeoutException>()),
      );

      final DocumentSymbolService symbols = DocumentSymbolService();
      mode.register(documentSymbols: symbols);
      final MonacoEditorController controller = MonacoEditorController(
        text: '{"a": 1}',
        languageId: 'json',
      );
      final List<DocumentSymbol> result = await symbols.provideSymbols(
        controller: controller,
      );
      expect(result, isEmpty);
      expect(hanging.calls, 2);
      controller.dispose();
      mode.dispose();
    });
  });
}
