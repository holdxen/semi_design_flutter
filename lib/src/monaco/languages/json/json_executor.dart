// Lightweight request/executor layer for the JSON language features.
//
// The JSON core (`json_language_service.dart` + the `Json*` feature modules) is
// pure Dart. Most feature methods are synchronous; validation, colors,
// completion and hover also have `*Async` entry points so a host
// `JsonSchemaRequestService` can load relative/remote `$schema` values and
// external `fileMatch` schemas, including transitive remote `$ref` targets.
// This file wraps every worker-shaped capability
// in a plain-data request and dispatches it through a small executor interface:
//
//   JsonLanguageRequest<T>              one request per worker method
//   JsonLanguageExecutor                `Future<T> execute<T>(request)`
//   SynchronousJsonLanguageExecutor     default: runs in the caller's isolate
//   CallbackJsonLanguageExecutor        injectable async executor (tests /
//                                       future worker or isolate bridge)
//   JsonLanguageExecutorRunner          cancellation, timeout and error policy
//   JsonExecutorPolicy                  timeout + cancellation poll interval
//
// What this is NOT: a real isolate/worker transport. `dart:isolate` is not
// used here, no message framing or serialization is implemented, and the
// `compute` closures of the synchronous path stay in this isolate. The request
// objects carry `languageId`, `text` and `documentVersion` plus plain method
// parameters so a future `IsolateJsonLanguageExecutor` can translate them to a
// message protocol without changing the provider/mode API. The exception is
// `JsonValidateRequest.options`: a `JsonDiagnosticsOptions` may carry the
// `schemaRequestService` / `relativePathResolver` closures, so a request that
// uses per-request host hooks is not serializable; a worker transport should
// configure those on the worker-side service instead. Results are typed
// `Json*` value objects and would need JSON (de)serialization at that boundary.
// Completion contributions (upstream `JSONWorkerContribution`) are closures
// too and are likewise not carried by [JsonCompletionRequest]: configure them
// on the service (`JsonLanguageService.completionContributions`) or the mode
// (`JsonLanguageModeConfig.completionContributions`); the completion request
// runs `JsonLanguageService.completeAsync`, which awaits their futures.
//
// Upstream comparison: the JSON worker (`jsonWorker.ts`) exposes
// `doValidation`, `format`, `findDocumentSymbols`, `getFoldingRanges`,
// `getSelectionRanges`, `findDocumentColors`, `doComplete` and `doHover`; each
// request below mirrors one of those calls plus the document version that the
// main isolate saw when it captured the text (the diagnostics adapter discards
// stale results). Upstream's worker awaits `doValidation`/`doComplete`/`doHover`
// and `findDocumentColors` so host schema requests settle before the result is
// returned; the default [SynchronousJsonLanguageExecutor] mirrors that by
// awaiting the service's async methods.
//
// Note on cancellation: the package's existing [CancellationToken] is
// poll-only (no listener hook). [JsonLanguageExecutorRunner] therefore polls
// `token.isCancelled` at [JsonExecutorPolicy.cancellationPollInterval] while a
// request is in flight, so a cancelled request completes with
// [JsonRequestCancelledException] without waiting for an executor that never
// settles. Executors also receive the token and may stop work earlier.

import 'dart:async';

import '../../language/language_features.dart';
import '../../textbuffer/document.dart';
import '../../textbuffer/position.dart';
import '../../textbuffer/range.dart';
import 'json_colors.dart';
import 'json_completion.dart';
import 'json_diagnostics.dart';
import 'json_document_symbols.dart';
import 'json_folding.dart';
import 'json_formatter.dart';
import 'json_hover.dart';
import 'json_language_service.dart';
import 'json_selection_ranges.dart';

/// Worker-shaped JSON capabilities, named after the upstream worker methods.
enum JsonLanguageMethod {
  validate,
  format,
  formatRange,
  documentSymbols,
  foldingRanges,
  selectionRanges,
  documentColors,
  completion,
  hover,
}

/// Base class for one JSON language request.
///
/// Requests are plain data: [languageId], [text], [documentVersion] and the
/// method-specific parameters. They hold no closures, so a future worker
/// transport can serialize them.
sealed class JsonLanguageRequest<T> {
  const JsonLanguageRequest({
    required this.method,
    required this.languageId,
    required this.text,
    required this.documentVersion,
  });

  final JsonLanguageMethod method;

  /// Language id the request was captured for (`json` or `jsonc`).
  final String languageId;

  /// Document text at the time the request was created.
  final String text;

  /// `Document.getVersionId()` at the time the request was created.
  final int documentVersion;

  /// Short identifier used in errors: `validate@json#v3`.
  String get label => '${method.name}@$languageId#v$documentVersion';
}

/// Validates [text] (`JSONWorker.doValidation`), returning schema and
/// syntax/policy diagnostics.
final class JsonValidateRequest
    extends JsonLanguageRequest<List<JsonDiagnostic>> {
  const JsonValidateRequest({
    required super.languageId,
    required super.text,
    required super.documentVersion,
    this.options,
    this.uri,
  }) : super(method: JsonLanguageMethod.validate);

  /// Captures [model]'s current text and version.
  factory JsonValidateRequest.fromDocument(
    Document model, {
    required String languageId,
    JsonDiagnosticsOptions? options,
    String? uri,
  }) {
    return JsonValidateRequest(
      languageId: languageId,
      text: model.getValue(),
      documentVersion: model.getVersionId(),
      options: options,
      uri: uri,
    );
  }

  /// Per-request diagnostics options; `null` falls back to the language
  /// service's defaults when executed in-process.
  final JsonDiagnosticsOptions? options;

  /// Document URI used to select `fileMatch` schema associations; `null`
  /// leaves only a root `$schema` able to select a schema.
  final String? uri;
}

/// Formats the whole document (`JSONWorker.format(uri, null, options)`).
final class JsonFormattingRequest
    extends JsonLanguageRequest<List<JsonTextEdit>> {
  const JsonFormattingRequest({
    required super.languageId,
    required super.text,
    required super.documentVersion,
    this.options,
  }) : super(method: JsonLanguageMethod.format);

  factory JsonFormattingRequest.fromDocument(
    Document model, {
    required String languageId,
    JsonFormattingOptions? options,
  }) {
    return JsonFormattingRequest(
      languageId: languageId,
      text: model.getValue(),
      documentVersion: model.getVersionId(),
      options: options,
    );
  }

  final JsonFormattingOptions? options;
}

/// Formats the lines touched by [range] (`JSONWorker.format(uri, range, ...)`).
final class JsonFormatRangeRequest
    extends JsonLanguageRequest<List<JsonTextEdit>> {
  const JsonFormatRangeRequest({
    required super.languageId,
    required super.text,
    required super.documentVersion,
    required this.range,
    this.options,
  }) : super(method: JsonLanguageMethod.formatRange);

  factory JsonFormatRangeRequest.fromDocument(
    Document model, {
    required String languageId,
    required Range range,
    JsonFormattingOptions? options,
  }) {
    return JsonFormatRangeRequest(
      languageId: languageId,
      text: model.getValue(),
      documentVersion: model.getVersionId(),
      range: range,
      options: options,
    );
  }

  /// 1-based range in document coordinates.
  final Range range;
  final JsonFormattingOptions? options;
}

/// Hierarchical document symbols (`JSONWorker.findDocumentSymbols`).
final class JsonDocumentSymbolsRequest
    extends JsonLanguageRequest<List<JsonDocumentSymbol>> {
  const JsonDocumentSymbolsRequest({
    required super.languageId,
    required super.text,
    required super.documentVersion,
    this.resultLimit,
  }) : super(method: JsonLanguageMethod.documentSymbols);

  factory JsonDocumentSymbolsRequest.fromDocument(
    Document model, {
    required String languageId,
    int? resultLimit,
  }) {
    return JsonDocumentSymbolsRequest(
      languageId: languageId,
      text: model.getValue(),
      documentVersion: model.getVersionId(),
      resultLimit: resultLimit,
    );
  }

  /// Upstream `context.resultLimit`; `null`/`0` means unlimited.
  final int? resultLimit;
}

/// Folding ranges (`JSONWorker.getFoldingRanges`).
final class JsonFoldingRangesRequest
    extends JsonLanguageRequest<List<JsonFoldingRange>> {
  const JsonFoldingRangesRequest({
    required super.languageId,
    required super.text,
    required super.documentVersion,
    this.rangeLimit,
  }) : super(method: JsonLanguageMethod.foldingRanges);

  factory JsonFoldingRangesRequest.fromDocument(
    Document model, {
    required String languageId,
    int? rangeLimit,
  }) {
    return JsonFoldingRangesRequest(
      languageId: languageId,
      text: model.getValue(),
      documentVersion: model.getVersionId(),
      rangeLimit: rangeLimit,
    );
  }

  /// Upstream `context.rangeLimit`.
  final int? rangeLimit;
}

/// Selection-range chains (`JSONWorker.getSelectionRanges`), one per position.
final class JsonSelectionRangesRequest
    extends JsonLanguageRequest<List<JsonSelectionRange>> {
  const JsonSelectionRangesRequest({
    required super.languageId,
    required super.text,
    required super.documentVersion,
    required this.positions,
  }) : super(method: JsonLanguageMethod.selectionRanges);

  factory JsonSelectionRangesRequest.fromDocument(
    Document model, {
    required String languageId,
    required List<Position> positions,
  }) {
    return JsonSelectionRangesRequest(
      languageId: languageId,
      text: model.getValue(),
      documentVersion: model.getVersionId(),
      positions: positions,
    );
  }

  /// 1-based query positions, in the order results must be returned.
  final List<Position> positions;
}

/// Schema-matched document colors (`JSONWorker.findDocumentColors`).
final class JsonDocumentColorsRequest
    extends JsonLanguageRequest<List<JsonColorInformation>> {
  const JsonDocumentColorsRequest({
    required super.languageId,
    required super.text,
    required super.documentVersion,
    this.uri,
  }) : super(method: JsonLanguageMethod.documentColors);

  factory JsonDocumentColorsRequest.fromDocument(
    Document model, {
    required String languageId,
    String? uri,
  }) {
    return JsonDocumentColorsRequest(
      languageId: languageId,
      text: model.getValue(),
      documentVersion: model.getVersionId(),
      uri: uri,
    );
  }

  /// Document URI used for `fileMatch` schema resolution; `$schema` works
  /// without a URI. `null` when the caller has no URI (like `Document`, which
  /// carries none).
  final String? uri;
}

/// Completion list (`JSONWorker.doComplete`).
final class JsonCompletionRequest
    extends JsonLanguageRequest<JsonCompletionList> {
  const JsonCompletionRequest({
    required super.languageId,
    required super.text,
    required super.documentVersion,
    required this.position,
    this.uri,
    this.includeValueTemplates = true,
    this.includeColorHexTemplates = true,
    this.supportsCommitCharacters = false,
  }) : super(method: JsonLanguageMethod.completion);

  factory JsonCompletionRequest.fromDocument(
    Document model, {
    required String languageId,
    required Position position,
    String? uri,
    bool includeValueTemplates = true,
    bool includeColorHexTemplates = true,
    bool supportsCommitCharacters = false,
  }) {
    return JsonCompletionRequest(
      languageId: languageId,
      text: model.getValue(),
      documentVersion: model.getVersionId(),
      position: position,
      uri: uri,
      includeValueTemplates: includeValueTemplates,
      includeColorHexTemplates: includeColorHexTemplates,
      supportsCommitCharacters: supportsCommitCharacters,
    );
  }

  /// 1-based completion position.
  final Position position;

  /// Document URI used for `fileMatch` schema resolution; `$schema` works
  /// without one.
  final String? uri;

  /// Extension switch: schema-less literal value templates.
  final bool includeValueTemplates;

  /// Extension switch: color hex value templates.
  final bool includeColorHexTemplates;

  /// Enables upstream's commit-character definitions (off by default because
  /// 5.3.11 hardcodes the corresponding capability flag off).
  final bool supportsCommitCharacters;
}

/// Hover result (`JSONWorker.doHover`), `null` when there is no hover.
final class JsonHoverRequest extends JsonLanguageRequest<JsonHover?> {
  const JsonHoverRequest({
    required super.languageId,
    required super.text,
    required super.documentVersion,
    required this.position,
    this.uri,
  }) : super(method: JsonLanguageMethod.hover);

  factory JsonHoverRequest.fromDocument(
    Document model, {
    required String languageId,
    required Position position,
    String? uri,
  }) {
    return JsonHoverRequest(
      languageId: languageId,
      text: model.getValue(),
      documentVersion: model.getVersionId(),
      position: position,
      uri: uri,
    );
  }

  /// 1-based hover position.
  final Position position;

  /// Document URI used for `fileMatch` schema resolution; `$schema` works
  /// without one.
  final String? uri;
}

/// Runs one [JsonLanguageRequest] and returns the matching `Json*` result.
///
/// The synchronous default runs in the caller's isolate. An async executor can
/// wrap a future worker/isolate transport: it receives the plain-data request
/// plus the cancellation token, and must return the result type `T` matching
/// the request (e.g. `List<JsonDiagnostic>` for [JsonValidateRequest]).
abstract interface class JsonLanguageExecutor {
  Future<T> execute<T>(
    JsonLanguageRequest<T> request, {
    CancellationToken? token,
  });
}

/// Default in-process executor: calls [JsonLanguageService] in the caller's
/// isolate. Requests that may load schemas (validation, document colors,
/// completion, hover) await the service's async entry points so a configured
/// host `JsonSchemaRequestService` participates; the other methods stay
/// synchronous. Everything completes in this isolate (no worker/isolate
/// transport), and a request that needs no schema load settles without I/O.
///
/// No isolate, worker, debounce or I/O is involved. Requests whose
/// [JsonLanguageRequest.languageId] does not match [service]'s language id are
/// rejected with [JsonLanguageMismatchException] rather than silently running
/// under the wrong defaults.
class SynchronousJsonLanguageExecutor implements JsonLanguageExecutor {
  SynchronousJsonLanguageExecutor(this.service);

  final JsonLanguageService service;

  @override
  Future<T> execute<T>(
    JsonLanguageRequest<T> request, {
    CancellationToken? token,
  }) async {
    if (token?.isCancelled ?? false) {
      throw _cancelled(request);
    }
    if (request.languageId != service.languageId) {
      throw JsonLanguageMismatchException(
        method: request.method,
        requestLanguageId: request.languageId,
        serviceLanguageId: service.languageId,
      );
    }
    final Object? result = switch (request) {
      JsonValidateRequest r => await service.validateAsync(
        r.text,
        options: r.options,
        uri: r.uri,
      ),
      JsonFormattingRequest r => service.format(r.text, options: r.options),
      JsonFormatRangeRequest r => service.formatRange(
        r.text,
        r.range,
        options: r.options,
      ),
      JsonDocumentSymbolsRequest r => service.documentSymbols(
        r.text,
        resultLimit: r.resultLimit,
      ),
      JsonFoldingRangesRequest r => service.foldingRanges(
        r.text,
        rangeLimit: r.rangeLimit,
      ),
      JsonSelectionRangesRequest r => service.selectionRanges(
        r.text,
        r.positions,
      ),
      JsonDocumentColorsRequest r => await service.documentColorsAsync(
        r.text,
        uri: r.uri,
      ),
      JsonCompletionRequest r => await service.completeAsync(
        r.text,
        r.position,
        uri: r.uri,
        includeValueTemplates: r.includeValueTemplates,
        includeColorHexTemplates: r.includeColorHexTemplates,
        supportsCommitCharacters: r.supportsCommitCharacters,
      ),
      JsonHoverRequest r => await service.hoverAsync(
        r.text,
        r.position,
        uri: r.uri,
      ),
    };
    if (token?.isCancelled ?? false) {
      throw _cancelled(request);
    }
    if (result is! T) {
      throw StateError(
        'SynchronousJsonLanguageExecutor produced ${result.runtimeType} for '
        '${request.label}, expected $T',
      );
    }
    return result;
  }

  static JsonRequestCancelledException _cancelled(
    JsonLanguageRequest<Object?> request,
  ) {
    return JsonRequestCancelledException(
      method: request.method,
      languageId: request.languageId,
      documentVersion: request.documentVersion,
    );
  }
}

/// Signature of an injected asynchronous executor callback.
///
/// The callback receives the request (use `request is JsonValidateRequest`,
/// ... to branch on [JsonLanguageRequest.method]) and the cancellation token.
/// It must return the result type matching the request; returning a different
/// type makes [CallbackJsonLanguageExecutor.execute] throw a [TypeError].
typedef JsonLanguageExecutorCallback = Future<Object?> Function(
  JsonLanguageRequest<Object?> request,
  CancellationToken? token,
);

/// Adapts an injected async callback to [JsonLanguageExecutor].
///
/// This is the seam for a future isolate/worker client and the way tests
/// control completion order, failures and cancellation. It performs no work
/// itself and does not enforce timeouts: wrap the request in
/// [JsonLanguageExecutorRunner] (which providers and [JsonLanguageMode] do) to
/// get cancellation/timeout/error policy.
class CallbackJsonLanguageExecutor implements JsonLanguageExecutor {
  CallbackJsonLanguageExecutor(this.callback);

  final JsonLanguageExecutorCallback callback;

  @override
  Future<T> execute<T>(
    JsonLanguageRequest<T> request, {
    CancellationToken? token,
  }) async {
    final Object? result = await callback(request, token);
    if (result is T) return result;
    return result as T;
  }
}

/// Timeout and cancellation-polling policy applied by
/// [JsonLanguageExecutorRunner].
class JsonExecutorPolicy {
  const JsonExecutorPolicy({
    this.timeout,
    this.cancellationPollInterval = const Duration(milliseconds: 5),
  });

  /// Maximum time to wait for an executor result. `null` (default) disables the
  /// timeout, matching the synchronous path where work cannot hang.
  final Duration? timeout;

  /// How often the runner polls `CancellationToken.isCancelled` while an async
  /// request is in flight. The package token is poll-only, so this is what lets
  /// a cancelled request settle before the executor finishes.
  final Duration cancellationPollInterval;
}

/// Applies [JsonExecutorPolicy] around a [JsonLanguageExecutor].
///
/// Semantics:
///   * A token cancelled before dispatch rejects with
///     [JsonRequestCancelledException] without calling the executor.
///   * While an async request is in flight, cancellation and timeout race the
///     executor future; whichever settles first wins and later executor results
///     are ignored (no unhandled errors, no stale values).
///   * Cancellation takes effect even if the executor never observes the token.
///   * Executor errors are propagated unchanged; cancellation/timeout use the
///     typed exceptions in this file.
///   * If the token is cancelled by the time a result arrives, the result is
///     discarded and [JsonRequestCancelledException] is reported.
class JsonLanguageExecutorRunner {
  JsonLanguageExecutorRunner({
    required this.executor,
    this.policy = const JsonExecutorPolicy(),
  }) {
    if (policy.cancellationPollInterval <= Duration.zero) {
      throw ArgumentError.value(
        policy.cancellationPollInterval,
        'policy.cancellationPollInterval',
        'must be greater than zero',
      );
    }
    final Duration? timeout = policy.timeout;
    if (timeout != null && timeout <= Duration.zero) {
      throw ArgumentError.value(
        timeout,
        'policy.timeout',
        'must be greater than zero when set',
      );
    }
  }

  final JsonLanguageExecutor executor;
  final JsonExecutorPolicy policy;

  /// Runs [request] with the runner's timeout and cancellation policy.
  Future<T> run<T>(JsonLanguageRequest<T> request, {CancellationToken? token}) {
    if (token?.isCancelled ?? false) {
      return Future<T>.error(_cancelled(request));
    }

    final Completer<T> completer = Completer<T>();
    Timer? cancelTimer;
    Timer? timeoutTimer;

    void stopTimers() {
      cancelTimer?.cancel();
      cancelTimer = null;
      timeoutTimer?.cancel();
      timeoutTimer = null;
    }

    void completeError(Object error, [StackTrace? stackTrace]) {
      if (completer.isCompleted) return;
      stopTimers();
      completer.completeError(error, stackTrace);
    }

    void completeValue(T value) {
      if (completer.isCompleted) return;
      stopTimers();
      if (token?.isCancelled ?? false) {
        completer.completeError(_cancelled(request));
      } else {
        completer.complete(value);
      }
    }

    if (token != null) {
      cancelTimer = Timer.periodic(policy.cancellationPollInterval, (_) {
        if (token.isCancelled) completeError(_cancelled(request));
      });
    }
    final Duration? timeout = policy.timeout;
    if (timeout != null) {
      timeoutTimer = Timer(timeout, () {
        completeError(
          JsonRequestTimeoutException(
            method: request.method,
            languageId: request.languageId,
            documentVersion: request.documentVersion,
            timeout: timeout,
          ),
        );
      });
    }

    Future<T> execution;
    try {
      execution = executor.execute<T>(request, token: token);
    } catch (error, stackTrace) {
      // An executor that throws synchronously is treated like a failed future.
      stopTimers();
      return Future<T>.error(error, stackTrace);
    }
    execution.then(
      (T value) => completeValue(value),
      onError: (Object error, StackTrace stackTrace) =>
          completeError(error, stackTrace),
    );
    return completer.future;
  }

  static JsonRequestCancelledException _cancelled(
    JsonLanguageRequest<Object?> request,
  ) {
    return JsonRequestCancelledException(
      method: request.method,
      languageId: request.languageId,
      documentVersion: request.documentVersion,
    );
  }
}

/// The request was cancelled through its [CancellationToken].
class JsonRequestCancelledException implements Exception {
  const JsonRequestCancelledException({
    required this.method,
    required this.languageId,
    required this.documentVersion,
  });

  final JsonLanguageMethod method;
  final String languageId;
  final int documentVersion;

  @override
  String toString() =>
      'JsonRequestCancelledException(${method.name}@$languageId#v$documentVersion)';
}

/// The request did not settle within the configured executor timeout.
class JsonRequestTimeoutException implements Exception {
  const JsonRequestTimeoutException({
    required this.method,
    required this.languageId,
    required this.documentVersion,
    required this.timeout,
  });

  final JsonLanguageMethod method;
  final String languageId;
  final int documentVersion;
  final Duration timeout;

  @override
  String toString() =>
      'JsonRequestTimeoutException(${method.name}@$languageId#v$documentVersion '
      'after ${timeout.inMilliseconds}ms)';
}

/// The document changed after the request captured its text, so its result no
/// longer describes the current document and must not be used.
class JsonRequestStaleException implements Exception {
  const JsonRequestStaleException({
    required this.method,
    required this.languageId,
    required this.requestedVersion,
    required this.currentVersion,
  });

  final JsonLanguageMethod method;
  final String languageId;
  final int requestedVersion;
  final int currentVersion;

  @override
  String toString() =>
      'JsonRequestStaleException(${method.name}@$languageId: requested '
      'v$requestedVersion, current v$currentVersion)';
}

/// A request was dispatched to a [SynchronousJsonLanguageExecutor] whose
/// [JsonLanguageService] serves a different language id.
class JsonLanguageMismatchException implements Exception {
  const JsonLanguageMismatchException({
    required this.method,
    required this.requestLanguageId,
    required this.serviceLanguageId,
  });

  final JsonLanguageMethod method;
  final String requestLanguageId;
  final String serviceLanguageId;

  @override
  String toString() =>
      'JsonLanguageMismatchException(${method.name}: request language '
      '"$requestLanguageId" cannot run on a service for '
      '"$serviceLanguageId")';
}
