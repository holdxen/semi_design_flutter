// Stdio transport for desktop language servers (`dart:io` only).
//
// Not exported from `lsp.dart` so the core barrel stays web-safe; VM/desktop
// hosts import this file explicitly.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'lsp_transport.dart';

/// Runs a language server process and exchanges bytes over stdin/stdout.
///
/// Stderr is decoded line-by-line and forwarded to [logger] so server logs do
/// not corrupt the protocol stream.
class StdioLspTransport implements LspTransport {
  StdioLspTransport({
    required this.executable,
    this.arguments = const <String>[],
    this.workingDirectory,
    this.environment,
    this.logger,
  });

  final String executable;
  final List<String> arguments;
  final String? workingDirectory;
  final Map<String, String>? environment;
  final void Function(String message)? logger;

  final StreamController<List<int>> _incoming = StreamController<List<int>>();
  final Completer<void> _exit = Completer<void>();

  Process? _process;
  StreamSubscription<String>? _stderrSubscription;
  bool _closed = false;
  bool _hasExited = false;
  int? _exitCode;

  @override
  Stream<List<int>> get incoming => _incoming.stream;

  @override
  Future<void> get onExit => _exit.future;

  @override
  bool get hasExited => _hasExited;

  @override
  int? get exitCode => _exitCode;

  @override
  Future<void> start() async {
    if (_process != null) return;
    final Process process = await Process.start(
      executable,
      arguments,
      workingDirectory: workingDirectory,
      environment: environment,
    );
    _process = process;

    process.stdout.listen(
      (List<int> chunk) {
        if (!_incoming.isClosed) _incoming.add(chunk);
      },
      onError: (Object error, StackTrace stackTrace) {
        logger?.call('LSP server stdout error: $error');
      },
      onDone: () {
        // The process exit future normally completes right after stdout
        // closes; mark exited so the connection can report `LspServerExited`.
        if (!_incoming.isClosed) unawaited(_incoming.close());
      },
      cancelOnError: false,
    );

    _stderrSubscription = process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((String line) {
          logger?.call('[lsp stderr] $line');
        });

    unawaited(
      process.exitCode.then((int code) {
        _exitCode = code;
        _hasExited = true;
        if (!_exit.isCompleted) _exit.complete();
        if (!_incoming.isClosed) unawaited(_incoming.close());
      }),
    );
  }

  @override
  void send(List<int> bytes) {
    final Process? process = _process;
    if (_closed || _hasExited || process == null) {
      throw StateError('StdioLspTransport is closed');
    }
    process.stdin.add(bytes);
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    final Process? process = _process;
    if (process != null) {
      try {
        await process.stdin.close();
      } catch (error) {
        logger?.call('Failed to close LSP server stdin: $error');
      }
      try {
        await process.exitCode.timeout(const Duration(milliseconds: 500));
      } catch (_) {
        // Server ignored exit/EOF; force it down so no process leaks.
        process.kill();
      }
    }
    await _stderrSubscription?.cancel();
    _stderrSubscription = null;
    if (!_incoming.isClosed) await _incoming.close();
  }
}
