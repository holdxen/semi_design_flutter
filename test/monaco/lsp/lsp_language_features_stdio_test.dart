// Optional real-process end-to-end test for the language-feature bridge:
// StdioLspTransport → Dart fake stdio server, with hover/completion/definition
// going through LspLanguageFeatures and the real framing/JSON-RPC client.
//
// Skipped (not silently passed) when no Dart executable is available. Run via
// `flutter test test/monaco/lsp/lsp_language_features_stdio_test.dart`.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/hover.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/navigation.dart';
import 'package:semi_design_flutter/src/monaco/lsp/lsp.dart';
import 'package:semi_design_flutter/src/monaco/lsp/transport/stdio_lsp_transport.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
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

  group('stdio bridge end to end', () {
    test(
      'hover, completion and definition cross a real child-process pipe',
      () async {
        final List<String> logs = <String>[];
        StdioLspTransport? lastTransport;
        final LspClient client = LspClient(
          id: 'stdio-bridge',
          createTransport: () async {
            final StdioLspTransport transport = StdioLspTransport(
              executable: dart!,
              arguments: <String>['run', scriptPath],
              logger: logs.add,
            );
            lastTransport = transport;
            return transport;
          },
          restartPolicy: const LspRestartPolicy.disabled(),
          initializeTimeout: const Duration(seconds: 30),
          defaultRequestTimeout: const Duration(seconds: 20),
          logger: logs.add,
        );
        final Document document = Document.create(
          'void main() {\n  print("hi");\n}\n',
        );
        client.trackDocument(uri, 'dart', document);
        await client.start();
        expect(client.state, LspClientState.running);

        final LspLanguageFeatures features = LspLanguageFeatures(
          client: client,
        );
        final CancellationToken token = CancellationTokenSource().token;

        // Hover: 1-based (1, 4) → LSP (0, 3); server echoes the position.
        final MonacoHover? hover = await features.hover.provideHover(
          document,
          const Position(1, 4),
          token,
        );
        expect(hover, isNotNull);
        expect(hover!.contents, '**stdio hover**');
        expect(hover.range, Range(1, 4, 1, 8));

        // Completion: the snippet template stays raw with the InsertAsSnippet
        // rule; request position is echoed back in filterText to prove the
        // params crossed the pipe.
        final CompletionList? list = await features.completion
            .provideCompletionItems(document, const Position(1, 8), token);
        expect(list, isNotNull);
        expect(list!.isIncomplete, isFalse);
        expect(list.items.single.label, 'stdioLog');
        expect(list.items.single.insertText, r'stdioLog(${1:x})');
        expect(
          list.items.single.insertTextRules,
          CompletionItemInsertTextRule.insertAsSnippet,
        );
        expect(list.items.single.filterText, 'stdioLog@0:7');
        expect(features.completion.triggerCharacters, <String>{'.'});

        // Definition: the server returns the URI from the request params.
        final List<MonacoLocation>? definitions = await features.definition
            .provideDefinition(document, const Position(1, 4), token);
        expect(definitions, hasLength(1));
        expect(definitions!.single.uri, uri);
        expect(definitions.single.range, Range(1, 6, 1, 10));

        await client.shutdown();
        await waitFor(
          () => lastTransport!.hasExited,
          timeout: const Duration(seconds: 5),
          description: 'stdio server process exited',
        );
        expect(client.state, LspClientState.stopped);
        await client.dispose();
      },
      skip: skipReason,
    );
  });
}
