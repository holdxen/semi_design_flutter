// Optional real-process end-to-end test: StdioLspTransport → Dart fake server.
//
// Skipped (not silently passed) when no Dart executable is available. Run via
// `flutter test test/monaco/lsp/lsp_client_stdio_test.dart`.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/lsp/lsp.dart';
import 'package:semi_design_flutter/src/monaco/lsp/transport/stdio_lsp_transport.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

import 'support/lsp_test_utils.dart';

const String uri = 'file:///stdio/Main.dart';

String? _findDart() {
  final Map<String, String> env = Platform.environment;
  final List<String> candidates = <String>[
    if (env['FLUTTER_ROOT'] != null) '${env['FLUTTER_ROOT']}/bin/dart',
    if (env['DART_SDK'] != null) '${env['DART_SDK']}/bin/dart',
    'dart',
  ];
  for (final String candidate in candidates) {
    if (candidate == 'dart') {
      try {
        final ProcessResult result = Process.runSync(candidate, <String>[
          '--version',
        ]);
        if (result.exitCode == 0) return candidate;
      } catch (_) {
        // Not on PATH; try next candidate.
      }
    } else if (File(candidate).existsSync()) {
      return candidate;
    }
  }
  return null;
}

void main() {
  final String? dart = _findDart();
  final String scriptPath =
      '${Directory.current.path}/test/monaco/lsp/support/fake_stdio_server.dart';
  final String? skipReason = dart == null
      ? 'No Dart executable available for the stdio server process'
      : (!File(scriptPath).existsSync()
            ? 'Fake stdio server script not found at $scriptPath'
            : null);

  group('stdio transport end to end', () {
    test('initializes a real child process, syncs documents, receives '
        'diagnostics and shuts down cleanly', () async {
      final MarkerService markers = MarkerService();
      final List<String> logs = <String>[];
      StdioLspTransport? lastTransport;
      final LspClient client = LspClient(
        id: 'stdio',
        createTransport: () async {
          final StdioLspTransport transport = StdioLspTransport(
            executable: dart!,
            arguments: <String>['run', scriptPath],
            logger: logs.add,
          );
          lastTransport = transport;
          return transport;
        },
        markerService: markers,
        restartPolicy: const LspRestartPolicy.disabled(),
        initializeTimeout: const Duration(seconds: 30),
        defaultRequestTimeout: const Duration(seconds: 20),
        logger: logs.add,
      );
      final Document document = Document.create(
        '// TODO fix\nvoid main() {}\n',
      );
      client.trackDocument(uri, 'dart', document);

      await client.start();
      expect(client.state, LspClientState.running);
      expect(client.generation, 1);
      expect(lastTransport, isNotNull);
      expect(lastTransport!.hasExited, isFalse);

      // didOpen triggers a publishDiagnostics from the child process.
      await waitFor(
        () => markers.markersFor(document, owner: 'lsp:stdio').isNotEmpty,
        timeout: const Duration(seconds: 20),
        description: 'initial stdio diagnostics',
      );
      final MarkerData first = markers
          .markersFor(document, owner: 'lsp:stdio')
          .single;
      expect(first.message, 'TODO found');
      expect(first.source, 'fake-stdio');
      expect(first.code, 'todo');
      expect(first.severity, MarkerSeverity.warning);
      expect(first.range.startLineNumber, 1);
      expect(first.range.startColumn, 4); // TODO starts at 0-based char 3
      expect(first.range.endColumn, 8);

      // Incremental didChange replaces TODO with DONE; markers are cleared.
      document.applyEdits(<ValidAnnotatedEditOperation>[
        ValidAnnotatedEditOperation(
          null,
          Range(1, 4, 1, 8),
          'DONE',
          false,
          false,
          false,
        ),
      ]);
      await waitFor(
        () => markers.markersFor(document, owner: 'lsp:stdio').isEmpty,
        timeout: const Duration(seconds: 10),
        description: 'diagnostics cleared after didChange',
      );

      // Request/response and error response over the real pipe.
      expect(await client.request('test/ping'), 'pong');
      final Object? error = await _captureError(client.request('test/error'));
      expect(error, isA<LspResponseError>());
      final LspResponseError responseError = error! as LspResponseError;
      expect(responseError.code, -32001);
      expect(responseError.message, 'stdio error');
      expect(responseError.data, <String, Object?>{'from': 'stdio'});
      final Object? notFound = await _captureError(
        client.request('test/unknown'),
      );
      expect(notFound, isA<LspResponseError>());
      expect(
        (notFound! as LspResponseError).code,
        JsonRpcErrorCodes.methodNotFound,
      );

      // Graceful shutdown: exit notification, child exits, transport closes.
      await client.shutdown();
      await waitFor(
        () => lastTransport!.hasExited,
        timeout: const Duration(seconds: 5),
        description: 'stdio server process exited',
      );
      expect(client.state, LspClientState.stopped);
      expect(markers.markersFor(document, owner: 'lsp:stdio'), isEmpty);
      await client.dispose();
      markers.dispose();
    }, skip: skipReason);
  });
}

Future<Object?> _captureError(Future<Object?> future) async {
  try {
    return await future;
  } catch (error) {
    return error;
  }
}
