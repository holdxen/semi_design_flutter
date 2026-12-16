// LSP client lifecycle: initialize → initialized → document sync/diagnostics →
// shutdown → exit, with timeout/cancel/error handling and crash reconnection.
//
// Scope: one language server connection, document open/change/close sync, push
// diagnostics bound to [MarkerService], requests with cancellation/timeouts,
// server → client `workspace/*/refresh` requests (exposed through
// [onServerRefresh]), and automatic restart with backoff on an unexpected
// server exit. Language-provider features (completion, hover, …) live in
// `features/lsp_language_features.dart`; pull diagnostics
// (`textDocument/diagnostic`) is a bridge method on `LspLanguageFeatures`.
//
// Reconnect behaviour (design §5.5):
//  * `onExit` / transport close fails every pending request with
//    `LspServerExited` / `LspConnectionClosed`, clears this client's markers
//    and stops document sync;
//  * restart delays default to `[0.5, 1, 2, 4, 8]s`; after the last failed
//    attempt the state becomes `failed` and only `restart()`/`start()` recovers;
//  * a successful reconnect sends `initialize`/`initialized` again and replays
//    `didOpen` for every still-tracked document at its current version;
//  * while a reconnect is in progress the state is `restarting` (the design's
//    intermediate `starting` state is skipped for restarts so `start()` remains
//    the only entry point that resolves the startup future).

import 'dart:async';

import '../language/marker_service.dart';
import '../textbuffer/document.dart';
import 'diagnostics/lsp_diagnostics.dart';
import 'diagnostics/lsp_diagnostics_binding.dart';
import 'document_sync/text_document_synchronizer.dart';
import 'features/lsp_diagnostics_feature.dart';
import 'json_rpc/json_rpc_connection.dart';
import 'json_rpc/json_rpc_messages.dart';
import 'lsp_cancellation.dart';
import 'lsp_capabilities.dart';
import 'lsp_disposable.dart';
import 'lsp_errors.dart';
import 'lsp_refresh.dart';
import 'text_document_registry.dart';
import 'transport/lsp_transport.dart';

/// Client-side options sent with `initialize`.
class LspClientOptions {
  const LspClientOptions({
    this.rootUri,
    this.initializationOptions,
    this.clientName = 'semi_design_flutter',
    this.clientVersion,
  });

  /// Workspace root; `null` is sent as `rootUri: null` (upstream default).
  final Uri? rootUri;

  /// Opaque `initializationOptions`; omitted when `null`.
  final Object? initializationOptions;
  final String clientName;
  final String? clientVersion;
}

/// Builds the `initialize` request params.
///
/// Shape follows upstream monaco-lsp-client `_init()` (`processId: null`,
/// `capabilities`, `rootUri`) plus `clientInfo` and optional
/// `initializationOptions`. No `workspaceFolders` are sent (capability is
/// advertised as false).
Map<String, Object?> buildInitializeParams(LspClientOptions options) =>
    <String, Object?>{
      'processId': null,
      'clientInfo': <String, Object?>{
        'name': options.clientName,
        if (options.clientVersion != null) 'version': options.clientVersion,
      },
      'rootUri': options.rootUri?.toString(),
      'capabilities': buildLspClientCapabilities(),
      if (options.initializationOptions != null)
        'initializationOptions': options.initializationOptions,
    };

/// Client lifecycle state.
enum LspClientState { stopped, starting, running, restarting, stopping, failed }

/// Backoff policy for automatic reconnect after an unexpected disconnect.
class LspRestartPolicy {
  const LspRestartPolicy({
    this.delays = const <Duration>[
      Duration(milliseconds: 500),
      Duration(seconds: 1),
      Duration(seconds: 2),
      Duration(seconds: 4),
      Duration(seconds: 8),
    ],
    this.enabled = true,
  });

  /// Disables automatic reconnect; a disconnect moves straight to `failed`.
  const LspRestartPolicy.disabled()
    : delays = const <Duration>[],
      enabled = false;

  /// Delay before each restart attempt. The number of entries caps the number
  /// of attempts (default 5).
  final List<Duration> delays;
  final bool enabled;

  int get maxAttempts => enabled ? delays.length : 0;
}

/// A `window/showMessage` notification from the server.
class LspShowMessage {
  const LspShowMessage({required this.type, required this.message});

  static const int error = 1;
  static const int warning = 2;
  static const int info = 3;
  static const int log = 4;

  final int type;
  final String message;

  @override
  String toString() => 'LspShowMessage($type, $message)';
}

/// One LSP client session bound to a server transport factory.
///
/// [createTransport] is called for every connection attempt (initial start and
/// each restart), so a crashed stdio server can be respawned or a new
/// in-memory fake server attached.
class LspClient {
  LspClient({
    required this.id,
    required this.createTransport,
    this.options = const LspClientOptions(),
    this.restartPolicy = const LspRestartPolicy(),
    TextDocumentRegistry? documents,
    MarkerService? markerService,
    this.initializeTimeout = const Duration(seconds: 15),
    this.shutdownTimeout = const Duration(seconds: 2),
    this.defaultRequestTimeout = const Duration(seconds: 10),
    this.logger,
    this.onDiagnostics,
    this.onShowMessage,
    this.configurationProvider,
  }) : assert(id.isNotEmpty, 'LspClient id must not be empty'),
       documents = documents ?? TextDocumentRegistry() {
    if (markerService != null) {
      _diagnosticsBinding = LspDiagnosticsBinding(
        markerService: markerService,
        documents: this.documents,
        owner: markerOwner,
      );
      _removeDocumentCloseListener = this.documents.addCloseListener(
        _onDocumentClosed,
      );
    }
  }

  /// Stable client id; also used for the marker owner (`lsp:<id>`).
  final String id;

  final LspClientOptions options;

  /// Restart/backoff policy used after an unexpected server exit.
  final LspRestartPolicy restartPolicy;

  /// Documents visible to this client. Track them with [trackDocument] or pass
  /// a shared registry.
  final TextDocumentRegistry documents;

  final Duration initializeTimeout;
  final Duration shutdownTimeout;
  final Duration defaultRequestTimeout;

  final void Function(String message)? logger;

  /// Called for every parsed `publishDiagnostics`, after marker binding.
  final void Function(LspDocumentDiagnostics diagnostics)? onDiagnostics;

  /// Called for `window/showMessage` notifications from the server.
  final void Function(LspShowMessage message)? onShowMessage;

  /// Resolves a `workspace/configuration` section. Defaults to `null` per item.
  final Object? Function(String? section)? configurationProvider;

  /// Factory for a fresh transport; called on start and on every restart.
  final Future<LspTransport> Function() createTransport;

  final StreamController<LspClientState> _stateController =
      StreamController<LspClientState>.broadcast();
  final StreamController<LspServerRefreshKind> _refreshController =
      StreamController<LspServerRefreshKind>.broadcast();

  LspDiagnosticsBinding? _diagnosticsBinding;
  LspDisposable? _removeDocumentCloseListener;
  JsonRpcConnection? _connection;
  TextDocumentSynchronizer? _synchronizer;
  LspDiagnosticsFeature? _activeDiagnosticsFeature;
  LspServerCapabilities? _serverCapabilities;
  LspClientState _state = LspClientState.stopped;
  Object? _lastError;
  Future<void>? _startFuture;
  Future<void>? _shutdownFuture;
  Timer? _restartTimer;
  int _restartAttempt = 0;
  int _generation = 0;

  // In-flight connect handles, so shutdown/abort can interrupt startup.
  LspTransport? _connectingTransport;
  JsonRpcConnection? _connectingConnection;

  /// Marker owner used for published diagnostics: `lsp:<id>`.
  String get markerOwner => 'lsp:$id';

  /// Current lifecycle state.
  LspClientState get state => _state;

  /// Broadcast stream of state transitions.
  Stream<LspClientState> get onStateChanged => _stateController.stream;

  /// Broadcast stream of server → client refresh requests
  /// (`workspace/codeLens/refresh`, `workspace/inlayHint/refresh`,
  /// `workspace/semanticTokens/refresh`, `workspace/diagnostic/refresh`).
  ///
  /// The client always answers such a request with `null`; the event tells
  /// the host to re-query the affected provider. [LspLanguageFeatures]
  /// exposes friendlier per-feature streams.
  Stream<LspServerRefreshKind> get onServerRefresh => _refreshController.stream;

  /// Whether the client is connected and initialized.
  bool get isRunning => _state == LspClientState.running;

  /// Last error that moved the client to `failed`/`restarting` (or `null`).
  Object? get lastError => _lastError;

  /// Number of successful connections so far (increments on every reconnect).
  int get generation => _generation;

  /// Server capabilities from the last successful `initialize`.
  LspServerCapabilities? get serverCapabilities => _serverCapabilities;

  /// Active JSON-RPC connection, or `null` when not running.
  JsonRpcConnection? get connection => _connection;

  // ---------------------------------------------------------------------------
  // Lifecycle
  // ---------------------------------------------------------------------------

  /// Starts the client: transport → `initialize` → `initialized` → document
  /// sync. Throws when the server fails/times out/cannot be reached; the state
  /// then becomes `failed` and is not retried automatically.
  Future<void> start() {
    if (_state == LspClientState.running) return Future<void>.value();
    if (_state == LspClientState.starting) {
      return _startFuture ?? Future<void>.value();
    }
    if (_state == LspClientState.stopping) {
      return Future<void>.error(
        StateError('LSP client "$id" is stopping; await shutdown() first'),
      );
    }

    _restartTimer?.cancel();
    _restartTimer = null;
    _restartAttempt = 0;
    _setState(LspClientState.starting);
    final Future<void> future = _runStart();
    _startFuture = future;
    return future;
  }

  Future<void> _runStart() async {
    try {
      final JsonRpcConnection connection = await _connectOnce();
      if (!identical(_connection, connection) || connection.isClosed) {
        throw const LspConnectionClosed('LSP connection closed during startup');
      }
      _restartAttempt = 0;
      _lastError = null;
      if (_state == LspClientState.starting) {
        _setState(LspClientState.running);
      }
    } catch (error) {
      await _disposeActiveConnection(clearMarkers: true);
      _serverCapabilities = null;
      if (_state == LspClientState.starting) {
        _setState(LspClientState.failed, error: error);
      }
      rethrow;
    } finally {
      _startFuture = null;
    }
  }

  /// Sends `shutdown` (2s default), then `exit`, closes the transport, clears
  /// this client's markers and moves to `stopped`. Idempotent and safe to call
  /// from any state (a dead/failed client just tears down local state).
  Future<void> shutdown() async {
    if (_state == LspClientState.stopped) return;
    if (_state == LspClientState.stopping) {
      await (_shutdownFuture ?? Future<void>.value());
      return;
    }
    final Future<void>? inFlightStart = _startFuture;
    _restartTimer?.cancel();
    _restartTimer = null;
    _setState(LspClientState.stopping);
    final Future<void> future = _performShutdown(inFlightStart);
    _shutdownFuture = future;
    try {
      await future;
    } finally {
      if (identical(_shutdownFuture, future)) _shutdownFuture = null;
    }
  }

  Future<void> _performShutdown(Future<void>? inFlightStart) async {
    try {
      // Abort any startup/reconnect that is waiting on the transport or
      // `initialize`; otherwise a reconnect attempt could commit a fresh
      // connection after shutdown has already moved the client to `stopped`.
      await _abortConnecting();
      if (inFlightStart != null) {
        try {
          await inFlightStart;
        } catch (_) {
          // The aborted startup already moved state to failed; continue.
        }
      }
      final JsonRpcConnection? connection = _connection;
      if (connection != null && !connection.isClosed) {
        try {
          await connection.request('shutdown', timeout: shutdownTimeout);
        } catch (error) {
          _log('shutdown request failed: $error');
        }
        if (!connection.isClosed) {
          try {
            connection.notify('exit');
          } catch (error) {
            _log('Failed to send exit notification: $error');
          }
        }
      }
    } finally {
      await _disposeActiveConnection(clearMarkers: true);
      _serverCapabilities = null;
      _restartAttempt = 0;
      _lastError = null;
      _setState(LspClientState.stopped);
    }
  }

  /// Stops (if needed) and starts again, resetting the restart backoff.
  ///
  /// Useful after the restart policy is exhausted (`failed`) or when a host
  /// wants to force a fresh server process.
  Future<void> restart() async {
    if (_state == LspClientState.starting) {
      try {
        await _startFuture;
      } catch (_) {
        // Fall through: a failed start is cleaned up below.
      }
    }
    if (_state == LspClientState.stopping) {
      await (_shutdownFuture ?? Future<void>.value());
    }
    if (_state == LspClientState.running) {
      await shutdown();
    } else if (_state != LspClientState.stopped) {
      _restartTimer?.cancel();
      _restartTimer = null;
      await _disposeActiveConnection(clearMarkers: true);
      _serverCapabilities = null;
      _setState(LspClientState.stopped);
    }
    _restartAttempt = 0;
    await start();
  }

  /// Shuts the client down and closes its state stream.
  Future<void> dispose() async {
    await shutdown();
    _restartTimer?.cancel();
    _restartTimer = null;
    _removeDocumentCloseListener?.call();
    _removeDocumentCloseListener = null;
    if (!_stateController.isClosed) await _stateController.close();
    if (!_refreshController.isClosed) await _refreshController.close();
  }

  // ---------------------------------------------------------------------------
  // Documents
  // ---------------------------------------------------------------------------

  /// Starts tracking [document] under [uri]/[languageId].
  ///
  /// If the client is already running, the document is opened on the server
  /// right away; otherwise it is opened after the next `initialize`.
  TextDocumentEntry trackDocument(
    String uri,
    String languageId,
    Document document,
  ) => documents.track(uri, languageId, document);

  /// Stops tracking [uri]; sends `didClose` when connected and clears this
  /// client's markers for the document.
  bool untrackDocument(String uri) => documents.untrack(uri);

  // ---------------------------------------------------------------------------
  // Requests / notifications
  // ---------------------------------------------------------------------------

  /// Sends an LSP request on the active connection.
  ///
  /// Throws [LspConnectionClosed] when the client is not `running`.
  Future<Object?> request(
    String method, {
    Object? params,
    Duration? timeout,
    LspCancellationToken? cancellationToken,
  }) {
    final JsonRpcConnection? connection = _connection;
    if (_state != LspClientState.running ||
        connection == null ||
        connection.isClosed) {
      return Future<Object?>.error(
        LspConnectionClosed(
          'LSP client "$id" is not running (state: ${_state.name})',
        ),
      );
    }
    return connection.request(
      method,
      params: params,
      timeout: timeout,
      cancellationToken: cancellationToken,
    );
  }

  /// Sends an LSP notification on the active connection.
  ///
  /// Throws [LspConnectionClosed] when the client is not `running`.
  void notify(String method, {Object? params}) {
    final JsonRpcConnection? connection = _connection;
    if (_state != LspClientState.running ||
        connection == null ||
        connection.isClosed) {
      throw LspConnectionClosed(
        'LSP client "$id" is not running (state: ${_state.name})',
      );
    }
    connection.notify(method, params: params);
  }

  // ---------------------------------------------------------------------------
  // Connection setup / teardown
  // ---------------------------------------------------------------------------

  Future<JsonRpcConnection> _connectOnce() async {
    final LspTransport transport = await createTransport();
    _connectingTransport = transport;
    JsonRpcConnection? connection;
    TextDocumentSynchronizer? synchronizer;
    LspDiagnosticsFeature? feature;
    try {
      await transport.start();
      connection = JsonRpcConnection(
        transport,
        defaultRequestTimeout: defaultRequestTimeout,
        logger: logger,
      );
      _connectingConnection = connection;
      _wireServerRequests(connection);
      feature = LspDiagnosticsFeature(
        onDiagnostics: _handleDiagnostics,
        logger: logger,
      );
      feature.attach(connection);

      final Object? initializeResult = await connection.request(
        'initialize',
        params: buildInitializeParams(options),
        timeout: initializeTimeout,
      );
      final LspServerCapabilities capabilities = _parseServerCapabilities(
        initializeResult,
      );
      connection.notify('initialized', params: <String, Object?>{});

      synchronizer = TextDocumentSynchronizer(
        documents: documents,
        sendNotification: (String method, Object? params) =>
            connection!.notify(method, params: params),
        logger: logger,
      );
      synchronizer.start(capabilities.textDocumentSync);

      // Commit the session atomically (no awaits below this point).
      final JsonRpcConnection active = connection;
      _connection = active;
      _connectingConnection = null;
      _synchronizer = synchronizer;
      synchronizer = null;
      _activeDiagnosticsFeature = feature;
      feature = null;
      _serverCapabilities = capabilities;
      _generation++;
      unawaited(
        active.onClosed.then(
          (LspException error) => _onActiveConnectionClosed(active, error),
        ),
      );
      return active;
    } catch (error) {
      synchronizer?.stop();
      feature?.detach();
      if (connection != null) {
        try {
          await connection.close(reason: 'Connection failed during startup');
        } catch (_) {
          // Already closed / transport gone; nothing more to release.
        }
      } else {
        try {
          await transport.close();
        } catch (_) {
          // Already closed / transport never started.
        }
      }
      rethrow;
    } finally {
      if (identical(_connectingTransport, transport)) {
        _connectingTransport = null;
      }
      if (identical(_connectingConnection, connection)) {
        _connectingConnection = null;
      }
    }
  }

  Future<void> _abortConnecting() async {
    final JsonRpcConnection? connection = _connectingConnection;
    final LspTransport? transport = _connectingTransport;
    if (connection != null) {
      try {
        await connection.close(reason: 'Client stopped while starting');
      } catch (_) {
        // Best effort; the startup path cleans up too.
      }
    } else if (transport != null) {
      try {
        await transport.close();
      } catch (_) {
        // Best effort.
      }
    }
  }

  Future<void> _disposeActiveConnection({bool clearMarkers = false}) async {
    final JsonRpcConnection? connection = _connection;
    _connection = null;
    final TextDocumentSynchronizer? synchronizer = _synchronizer;
    _synchronizer = null;
    final LspDiagnosticsFeature? feature = _activeDiagnosticsFeature;
    _activeDiagnosticsFeature = null;

    synchronizer?.stop();
    feature?.detach();
    if (clearMarkers) _diagnosticsBinding?.clearAll();
    if (connection != null) {
      try {
        await connection.close();
      } catch (error) {
        _log('Failed to close connection: $error');
      }
    }
  }

  LspServerCapabilities _parseServerCapabilities(Object? initializeResult) {
    if (initializeResult is Map) {
      final Object? capabilities = initializeResult['capabilities'];
      if (capabilities is Map) {
        return LspServerCapabilities.fromJson(
          Map<String, Object?>.from(capabilities),
        );
      }
    }
    return LspServerCapabilities.empty;
  }

  // ---------------------------------------------------------------------------
  // Unexpected close / reconnect
  // ---------------------------------------------------------------------------

  void _onActiveConnectionClosed(
    JsonRpcConnection connection,
    LspException error,
  ) {
    if (!identical(_connection, connection)) return;
    _handleUnexpectedClose(error);
  }

  void _handleUnexpectedClose(LspException error) {
    if (_state == LspClientState.stopping || _state == LspClientState.stopped) {
      return;
    }
    _lastError = error;
    _log('Connection closed unexpectedly: $error');
    unawaited(_handleDisconnect(error));
  }

  Future<void> _handleDisconnect(LspException error) async {
    await _disposeActiveConnection(clearMarkers: true);
    _serverCapabilities = null;
    if (_state == LspClientState.stopping || _state == LspClientState.stopped) {
      return;
    }
    if (restartPolicy.enabled &&
        _restartAttempt < restartPolicy.delays.length) {
      _setState(LspClientState.restarting, error: error);
      _scheduleRestart();
    } else {
      _setState(LspClientState.failed, error: error);
    }
  }

  void _scheduleRestart() {
    final Duration delay = restartPolicy.delays[_restartAttempt];
    _restartAttempt++;
    _restartTimer?.cancel();
    _restartTimer = Timer(delay, () {
      _restartTimer = null;
      unawaited(_attemptRestart());
    });
  }

  Future<void> _attemptRestart() async {
    if (_state != LspClientState.restarting) return;
    try {
      final JsonRpcConnection connection = await _connectOnce();
      if (!identical(_connection, connection) || connection.isClosed) {
        throw const LspConnectionClosed('LSP connection closed during restart');
      }
      _restartAttempt = 0;
      _lastError = null;
      if (_state == LspClientState.restarting) {
        _setState(LspClientState.running);
      }
    } catch (error) {
      _lastError = error;
      await _disposeActiveConnection(clearMarkers: true);
      _serverCapabilities = null;
      _log('Restart attempt $_restartAttempt failed: $error');
      if (_state != LspClientState.restarting) return;
      if (restartPolicy.enabled &&
          _restartAttempt < restartPolicy.delays.length) {
        _scheduleRestart();
      } else {
        _setState(LspClientState.failed, error: error);
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Server → client requests/notifications and diagnostics
  // ---------------------------------------------------------------------------

  void _wireServerRequests(JsonRpcConnection connection) {
    // Server refresh requests: answer `null` and notify the host. Registering
    // them as requests (not notifications) matches LSP 3.17; a server waiting
    // for the response never hangs.
    for (final LspServerRefreshKind kind in LspServerRefreshKind.values) {
      connection.onRequest(kind.method, (JsonRpcRequest request) {
        _log('Server requested ${kind.method}');
        if (!_refreshController.isClosed) _refreshController.add(kind);
        return null;
      });
    }
    // Dynamic registration is advertised as unsupported. Answer `null` so a
    // server that registers anyway does not hang waiting for a response.
    connection.onRequest('client/registerCapability', (JsonRpcRequest request) {
      _log('Ignoring client/registerCapability: ${request.params}');
      return null;
    });
    connection.onRequest('client/unregisterCapability', (
      JsonRpcRequest request,
    ) {
      _log('Ignoring client/unregisterCapability: ${request.params}');
      return null;
    });
    connection.onRequest('workspace/configuration', (JsonRpcRequest request) {
      final Object? items = request.paramsMap?['items'];
      if (items is! List) return <Object?>[];
      return <Object?>[
        for (final Object? item in items)
          configurationProvider?.call(
            item is Map ? item['section'] as String? : null,
          ),
      ];
    });
    connection.onRequest('workspace/applyEdit', (JsonRpcRequest request) {
      return <String, Object?>{
        'applied': false,
        'failureReason': 'not supported',
      };
    });
    connection.onNotification('window/showMessage', (
      JsonRpcNotification notification,
    ) {
      final Map<String, Object?>? params = notification.paramsMap;
      final Object? message = params?['message'];
      if (message is! String) return;
      final Object? rawType = params?['type'];
      final int type = rawType is num ? rawType.toInt() : LspShowMessage.log;
      final LspShowMessage showMessage = LspShowMessage(
        type: type,
        message: message,
      );
      onShowMessage?.call(showMessage);
      _log('window/showMessage($type): $message');
    });
    connection.onNotification('window/logMessage', (
      JsonRpcNotification notification,
    ) {
      final Object? message = notification.paramsMap?['message'];
      if (message is String) _log('server: $message');
    });
  }

  void _handleDiagnostics(LspDocumentDiagnostics diagnostics) {
    _diagnosticsBinding?.apply(diagnostics);
    onDiagnostics?.call(diagnostics);
  }

  void _onDocumentClosed(TextDocumentEntry entry) {
    _diagnosticsBinding?.clearForDocument(entry.document);
  }

  void _setState(LspClientState next, {Object? error}) {
    if (error != null) _lastError = error;
    if (_state == next) return;
    _state = next;
    if (!_stateController.isClosed) _stateController.add(next);
  }

  void _log(String message) => logger?.call(message);
}
