// Executor layer tests: synchronous default, injectable async executor,
// request metadata, cancellation, timeout and error propagation.
//
// No real isolate is involved; `CallbackJsonLanguageExecutor` stands in for a
// future worker/isolate bridge and lets tests control completion order.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json_bindings.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

import 'json_mode_test_support.dart';
import 'json_test_support.dart';

/// Executor whose `execute` throws synchronously (not as a failed future).
class _SynchronousThrowExecutor implements JsonLanguageExecutor {
  int calls = 0;

  @override
  Future<T> execute<T>(
    JsonLanguageRequest<T> request, {
    CancellationToken? token,
  }) {
    calls++;
    throw StateError('synchronous executor failure');
  }
}

/// Executor that records calls and never settles.
class _NeverExecutor implements JsonLanguageExecutor {
  int calls = 0;
  final Completer<Object?> gate = Completer<Object?>();

  @override
  Future<T> execute<T>(
    JsonLanguageRequest<T> request, {
    CancellationToken? token,
  }) {
    calls++;
    return gate.future.then((Object? value) => value as T);
  }
}

void main() {
  group('request metadata', () {
    test('each request mirrors a worker method and captures the document', () {
      final Document model = Document.create('{"a": 1,}');
      final JsonValidateRequest validate = JsonValidateRequest.fromDocument(
        model,
        languageId: 'json',
      );
      expect(validate.method, JsonLanguageMethod.validate);
      expect(validate.languageId, 'json');
      expect(validate.text, '{"a": 1,}');
      expect(validate.documentVersion, 0);
      expect(validate.label, 'validate@json#v0');

      model.applyEdits(<ValidAnnotatedEditOperation>[
        ValidAnnotatedEditOperation(
          null,
          Range(1, 8, 1, 9),
          '',
          false,
          false,
          false,
        ),
      ]);
      expect(model.getVersionId(), 1);
      final JsonFormattingRequest format = JsonFormattingRequest.fromDocument(
        model,
        languageId: 'jsonc',
        options: const JsonFormattingOptions(tabSize: 2),
      );
      expect(format.method, JsonLanguageMethod.format);
      expect(format.languageId, 'jsonc');
      expect(format.text, '{"a": 1}');
      expect(format.documentVersion, 1);
      expect(format.options!.tabSize, 2);

      final List<JsonLanguageRequest<Object?>> all =
          <JsonLanguageRequest<Object?>>[
            JsonFormatRangeRequest(
              languageId: 'json',
              text: '{"a": 1}',
              documentVersion: 3,
              range: Range(1, 1, 1, 2),
            ),
            JsonDocumentSymbolsRequest(
              languageId: 'json',
              text: '{}',
              documentVersion: 0,
            ),
            JsonFoldingRangesRequest(
              languageId: 'json',
              text: '{}',
              documentVersion: 0,
            ),
            JsonSelectionRangesRequest(
              languageId: 'json',
              text: '{}',
              documentVersion: 0,
              positions: const <Position>[Position(1, 1)],
            ),
            JsonDocumentColorsRequest(
              languageId: 'json',
              text: '{}',
              documentVersion: 0,
              uri: 'file:///a.json',
            ),
          ];
      expect(
        all.map((JsonLanguageRequest<Object?> r) => r.method),
        <JsonLanguageMethod>[
          JsonLanguageMethod.formatRange,
          JsonLanguageMethod.documentSymbols,
          JsonLanguageMethod.foldingRanges,
          JsonLanguageMethod.selectionRanges,
          JsonLanguageMethod.documentColors,
        ],
      );
      // Requests are plain data: they expose no Document or service reference.
      expect(validate.text, isA<String>());
      expect(validate.languageId, isA<String>());
    });
  });

  group('SynchronousJsonLanguageExecutor', () {
    late JsonLanguageService service;
    late SynchronousJsonLanguageExecutor executor;
    final CancellationToken token = activeToken();

    setUp(() {
      service = JsonLanguageService();
      executor = SynchronousJsonLanguageExecutor(service);
    });

    test(
      'runs every request in-process and matches JsonLanguageService',
      () async {
        const String text = '{\n"a":1,\n"b":[2,3]\n}';
        final Document model = Document.create(text);

        final List<JsonDiagnostic> diagnostics = await executor.execute(
          JsonValidateRequest.fromDocument(model, languageId: 'json'),
          token: token,
        );
        expect(
          diagnostics.map(diagnosticToJson).toList(),
          service.validate(text).map(diagnosticToJson).toList(),
        );
        // '{"a":1,...}' is valid; no diagnostics.
        expect(diagnostics, isEmpty);

        final List<JsonTextEdit> edits = await executor.execute(
          JsonFormattingRequest.fromDocument(
            model,
            languageId: 'json',
            options: const JsonFormattingOptions(tabSize: 2),
          ),
          token: token,
        );
        expect(
          jsonEditsToJson(edits),
          jsonEditsToJson(
            service.format(
              text,
              options: const JsonFormattingOptions(tabSize: 2),
            ),
          ),
        );
        expect(
          JsonFormatter.applyEdits(text, edits),
          '{\n  "a": 1,\n  "b": [\n    2,\n    3\n  ]\n}',
        );

        final Range range = Range(2, 1, 2, 6);
        final List<JsonTextEdit> rangeEdits = await executor.execute(
          JsonFormatRangeRequest.fromDocument(
            model,
            languageId: 'json',
            range: range,
            options: const JsonFormattingOptions(tabSize: 2),
          ),
          token: token,
        );
        expect(
          jsonEditsToJson(rangeEdits),
          jsonEditsToJson(
            service.formatRange(
              text,
              range,
              options: const JsonFormattingOptions(tabSize: 2),
            ),
          ),
        );

        final List<JsonDocumentSymbol> symbols = await executor.execute(
          JsonDocumentSymbolsRequest.fromDocument(model, languageId: 'json'),
          token: token,
        );
        expect(
          symbols.map(symbolToJson).toList(),
          service.documentSymbols(text).map(symbolToJson).toList(),
        );
        expect(symbols.map((JsonDocumentSymbol s) => s.name), <String>[
          'a',
          'b',
        ]);

        final List<JsonFoldingRange> folding = await executor.execute(
          JsonFoldingRangesRequest.fromDocument(model, languageId: 'json'),
          token: token,
        );
        expect(
          folding.map(foldingRangeToJson).toList(),
          service.foldingRanges(text).map(foldingRangeToJson).toList(),
        );
        expect(folding, hasLength(1));
        expect(folding.single.startLine, 1);
        expect(folding.single.endLine, 3);

        final List<JsonSelectionRange> selection = await executor.execute(
          JsonSelectionRangesRequest.fromDocument(
            model,
            languageId: 'json',
            positions: const <Position>[Position(2, 4)],
          ),
          token: token,
        );
        expect(
          selection.map(selectionChainToJson).toList(),
          service
              .selectionRanges(text, const <Position>[Position(2, 4)])
              .map(selectionChainToJson)
              .toList(),
        );
        expect(selection, hasLength(1));
      },
    );

    test(
      'document colors use the request URI and the service schemas',
      () async {
        final Map<String, Object?> schema = <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'c': <String, Object?>{'type': 'string', 'format': 'color'},
          },
        };
        final JsonLanguageService colored = JsonLanguageService(
          schemas: <JsonSchemaAssociation>[
            JsonSchemaAssociation(
              uri: 'http://example.com/schema.json',
              fileMatch: const <String>['*.json'],
              schema: schema,
            ),
          ],
        );
        final SynchronousJsonLanguageExecutor coloredExecutor =
            SynchronousJsonLanguageExecutor(colored);
        final Document model = Document.create('{"c": "#fff"}');
        final List<JsonColorInformation> colors = await coloredExecutor.execute(
          JsonDocumentColorsRequest.fromDocument(
            model,
            languageId: 'json',
            uri: 'file:///test.json',
          ),
          token: token,
        );
        expect(colors, hasLength(1));
        expect(colors.single.range, Range(1, 7, 1, 13));
        expect(colors.single.color.red256, 0xFF);
        // Without a URI (and no $schema) fileMatch cannot resolve.
        final List<JsonColorInformation> noUri = await coloredExecutor.execute(
          JsonDocumentColorsRequest.fromDocument(model, languageId: 'json'),
          token: token,
        );
        expect(noUri, isEmpty);
      },
    );

    test(
      'respects resultLimit / rangeLimit options carried by the request',
      () async {
        final Document model = Document.create('{"a": 1, "b": 2}');
        final List<JsonDocumentSymbol> limited = await executor.execute(
          JsonDocumentSymbolsRequest.fromDocument(
            model,
            languageId: 'json',
            resultLimit: 1,
          ),
          token: token,
        );
        expect(limited.map((JsonDocumentSymbol s) => s.name), <String>['a']);

        final Document nested = Document.create(
          '{\n  "a": [\n    1\n  ],\n  "b": {\n    "c": 2\n  }\n}',
        );
        final List<JsonFoldingRange> limitedFolding = await executor.execute(
          JsonFoldingRangesRequest.fromDocument(
            nested,
            languageId: 'json',
            rangeLimit: 1,
          ),
          token: token,
        );
        expect(limitedFolding, hasLength(1));
        expect(limitedFolding.single.startLine, 1);
      },
    );

    test(
      'rejects a language mismatch instead of using the wrong defaults',
      () async {
        final Document model = Document.create('{"a": 1,}');
        final Future<List<JsonFoldingRange>> future = executor.execute(
          JsonFoldingRangesRequest.fromDocument(model, languageId: 'jsonc'),
          token: token,
        );
        await expectLater(
          future,
          throwsA(
            isA<JsonLanguageMismatchException>()
                .having(
                  (JsonLanguageMismatchException e) => e.method,
                  'method',
                  JsonLanguageMethod.foldingRanges,
                )
                .having(
                  (JsonLanguageMismatchException e) => e.requestLanguageId,
                  'requestLanguageId',
                  'jsonc',
                )
                .having(
                  (JsonLanguageMismatchException e) => e.serviceLanguageId,
                  'serviceLanguageId',
                  'json',
                ),
          ),
        );
      },
    );

    test('pre-cancelled token rejects without running the service', () async {
      final Document model = Document.create('{"a": 1}');
      final CancellationTokenSource source = CancellationTokenSource()
        ..cancel();
      final Future<List<JsonDiagnostic>> future = executor.execute(
        JsonValidateRequest.fromDocument(model, languageId: 'json'),
        token: source.token,
      );
      await expectLater(
        future,
        throwsA(
          isA<JsonRequestCancelledException>()
              .having(
                (JsonRequestCancelledException e) => e.method,
                'method',
                JsonLanguageMethod.validate,
              )
              .having(
                (JsonRequestCancelledException e) => e.languageId,
                'languageId',
                'json',
              )
              .having(
                (JsonRequestCancelledException e) => e.documentVersion,
                'documentVersion',
                0,
              ),
        ),
      );
    });
  });

  group('CallbackJsonLanguageExecutor', () {
    test(
      'passes request and token to the callback and returns its value',
      () async {
        final CancellationTokenSource source = CancellationTokenSource();
        JsonLanguageRequest<Object?>? seenRequest;
        CancellationToken? seenToken;
        final CallbackJsonLanguageExecutor executor =
            CallbackJsonLanguageExecutor((
              JsonLanguageRequest<Object?> request,
              CancellationToken? token,
            ) async {
              seenRequest = request;
              seenToken = token;
              return <JsonDiagnostic>[
                JsonDiagnostic(
                  range: Range(1, 1, 1, 2),
                  severity: MarkerSeverity.warning,
                  message: 'from async',
                  code: 1,
                  source: 'json',
                ),
              ];
            });
        final JsonValidateRequest request = JsonValidateRequest(
          languageId: 'json',
          text: '{}',
          documentVersion: 7,
        );
        final List<JsonDiagnostic> result = await executor.execute(
          request,
          token: source.token,
        );
        expect(identical(seenRequest, request), isTrue);
        expect(identical(seenToken, source.token), isTrue);
        expect(result.single.message, 'from async');
        expect(result.single.code, 1);
      },
    );

    test('wrong result type raises a TypeError', () async {
      final CallbackJsonLanguageExecutor executor =
          CallbackJsonLanguageExecutor(
            (
              JsonLanguageRequest<Object?> request,
              CancellationToken? token,
            ) async => 'not a list of diagnostics',
          );
      await expectLater(
        executor.execute(
          JsonValidateRequest(
            languageId: 'json',
            text: '{}',
            documentVersion: 0,
          ),
        ),
        throwsA(isA<TypeError>()),
      );
    });
  });

  group('JsonLanguageExecutorRunner', () {
    JsonValidateRequest request() =>
        JsonValidateRequest(languageId: 'json', text: '{}', documentVersion: 2);

    test('returns an async executor result', () async {
      final CallbackJsonLanguageExecutor executor =
          CallbackJsonLanguageExecutor((
            JsonLanguageRequest<Object?> request,
            CancellationToken? token,
          ) async {
            await Future<void>.delayed(const Duration(milliseconds: 2));
            return <JsonDiagnostic>[];
          });
      final JsonLanguageExecutorRunner runner = JsonLanguageExecutorRunner(
        executor: executor,
        policy: fastPolicy,
      );
      expect(await runner.run(request(), token: activeToken()), isEmpty);
    });

    test('propagates executor errors unchanged', () async {
      final JsonLanguageExecutorRunner runner = JsonLanguageExecutorRunner(
        executor: CallbackJsonLanguageExecutor((
          JsonLanguageRequest<Object?> request,
          CancellationToken? token,
        ) async {
          throw StateError('executor failed');
        }),
        policy: fastPolicy,
      );
      await expectLater(
        runner.run(request(), token: activeToken()),
        throwsA(
          isA<StateError>().having(
            (StateError e) => e.message,
            'message',
            'executor failed',
          ),
        ),
      );
    });

    test('propagates a synchronous throw from execute', () async {
      final _SynchronousThrowExecutor executor = _SynchronousThrowExecutor();
      final JsonLanguageExecutorRunner runner = JsonLanguageExecutorRunner(
        executor: executor,
        policy: fastPolicy,
      );
      await expectLater(
        runner.run(request(), token: activeToken()),
        throwsA(isA<StateError>()),
      );
      expect(executor.calls, 1);
    });

    test('a pre-cancelled token never calls the executor', () async {
      final _NeverExecutor executor = _NeverExecutor();
      final JsonLanguageExecutorRunner runner = JsonLanguageExecutorRunner(
        executor: executor,
        policy: fastPolicy,
      );
      final CancellationTokenSource source = CancellationTokenSource()
        ..cancel();
      await expectLater(
        runner.run(request(), token: source.token),
        throwsA(isA<JsonRequestCancelledException>()),
      );
      expect(executor.calls, 0);
    });

    test('in-flight cancellation settles before the executor completes', () async {
      final _NeverExecutor executor = _NeverExecutor();
      final JsonLanguageExecutorRunner runner = JsonLanguageExecutorRunner(
        executor: executor,
        policy: fastPolicy,
      );
      final CancellationTokenSource source = CancellationTokenSource();
      final Future<List<JsonDiagnostic>> future = runner.run(
        request(),
        token: source.token,
      );
      // Give the executor a turn so the request is truly in flight.
      await Future<void>.delayed(Duration.zero);
      expect(executor.calls, 1);
      expect(source.isCancelled, isFalse);
      source.cancel();
      await expectLater(
        future,
        throwsA(
          isA<JsonRequestCancelledException>()
              .having(
                (JsonRequestCancelledException e) => e.method,
                'method',
                JsonLanguageMethod.validate,
              )
              .having(
                (JsonRequestCancelledException e) => e.documentVersion,
                'documentVersion',
                2,
              ),
        ),
      );
      // A late executor completion is ignored and must not become an unhandled
      // error.
      executor.gate.complete(<JsonDiagnostic>[]);
      await Future<void>.delayed(const Duration(milliseconds: 5));
    });

    test(
      'cancellation wins even when the executor completes immediately after',
      () async {
        final _NeverExecutor executor = _NeverExecutor();
        final JsonLanguageExecutorRunner runner = JsonLanguageExecutorRunner(
          executor: executor,
          policy: fastPolicy,
        );
        final CancellationTokenSource source = CancellationTokenSource();
        final Future<List<JsonDiagnostic>> future = runner.run(
          request(),
          token: source.token,
        );
        source.cancel();
        // Complete before the 1 ms cancellation poll can fire; the runner's
        // post-completion token check must still discard the value.
        executor.gate.complete(<JsonDiagnostic>[]);
        await expectLater(
          future,
          throwsA(isA<JsonRequestCancelledException>()),
        );
      },
    );

    test(
      'times out a never-settling executor with a typed exception',
      () async {
        final _NeverExecutor executor = _NeverExecutor();
        final JsonLanguageExecutorRunner runner = JsonLanguageExecutorRunner(
          executor: executor,
          policy: const JsonExecutorPolicy(
            timeout: Duration(milliseconds: 10),
            cancellationPollInterval: Duration(milliseconds: 1),
          ),
        );
        await expectLater(
          runner.run(request(), token: activeToken()),
          throwsA(
            isA<JsonRequestTimeoutException>()
                .having(
                  (JsonRequestTimeoutException e) => e.method,
                  'method',
                  JsonLanguageMethod.validate,
                )
                .having(
                  (JsonRequestTimeoutException e) => e.languageId,
                  'languageId',
                  'json',
                )
                .having(
                  (JsonRequestTimeoutException e) => e.documentVersion,
                  'documentVersion',
                  2,
                )
                .having(
                  (JsonRequestTimeoutException e) => e.timeout,
                  'timeout',
                  const Duration(milliseconds: 10),
                ),
          ),
        );
        expect(executor.calls, 1);
        // Late completion after a timeout is ignored.
        executor.gate.complete(<JsonDiagnostic>[]);
        await Future<void>.delayed(const Duration(milliseconds: 5));
      },
    );

    test('sync executor through the runner with an active token', () async {
      final JsonLanguageService service = JsonLanguageService();
      final JsonLanguageExecutorRunner runner = JsonLanguageExecutorRunner(
        executor: SynchronousJsonLanguageExecutor(service),
        policy: fastPolicy,
      );
      final Document model = Document.create('{"a": 1,}');
      final List<JsonDiagnostic> diagnostics = await runner.run(
        JsonValidateRequest.fromDocument(model, languageId: 'json'),
        token: activeToken(),
      );
      expect(diagnostics.single.message, 'Trailing comma');
    });

    test('rejects non-positive policy durations', () {
      expect(
        () => JsonLanguageExecutorRunner(
          executor: _NeverExecutor(),
          policy: const JsonExecutorPolicy(
            cancellationPollInterval: Duration.zero,
          ),
        ),
        throwsArgumentError,
      );
      expect(
        () => JsonLanguageExecutorRunner(
          executor: _NeverExecutor(),
          policy: const JsonExecutorPolicy(timeout: Duration.zero),
        ),
        throwsArgumentError,
      );
    });
  });
}
