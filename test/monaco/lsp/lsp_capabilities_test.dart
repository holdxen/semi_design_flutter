import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/lsp/lsp.dart';

void main() {
  group('buildLspClientCapabilities', () {
    test('advertises static sync and publish-diagnostics capabilities', () {
      final Map<String, Object?> capabilities = buildLspClientCapabilities();
      final Map<String, Object?> textDocument =
          capabilities['textDocument']! as Map<String, Object?>;
      expect(textDocument['synchronization'], <String, Object?>{
        'dynamicRegistration': false,
        'willSave': false,
        'willSaveWaitUntil': false,
        'didSave': false,
      });
      expect(textDocument['publishDiagnostics'], <String, Object?>{
        'relatedInformation': true,
        'tagSupport': <String, Object?>{
          'valueSet': <int>[1, 2],
        },
        'versionSupport': true,
        'codeDescriptionSupport': false,
        'dataSupport': true,
      });
      final Map<String, Object?> workspace =
          capabilities['workspace']! as Map<String, Object?>;
      expect(workspace['applyEdit'], isFalse);
      expect(workspace['configuration'], isFalse);
      expect(workspace['workspaceFolders'], isFalse);
    });
  });

  group('buildInitializeParams', () {
    test('uses the upstream-shaped params with null rootUri by default', () {
      final Map<String, Object?> params = buildInitializeParams(
        const LspClientOptions(),
      );
      expect(params['processId'], isNull);
      expect(params.containsKey('processId'), isTrue);
      expect(params['rootUri'], isNull);
      expect(params['clientInfo'], <String, Object?>{
        'name': 'semi_design_flutter',
      });
      expect(params['capabilities'], buildLspClientCapabilities());
      expect(params.containsKey('initializationOptions'), isFalse);
      expect(params.containsKey('workspaceFolders'), isFalse);
    });

    test('forwards rootUri, client info and initializationOptions', () {
      final Map<String, Object?> params = buildInitializeParams(
        LspClientOptions(
          rootUri: Uri.parse('file:///workspace/project'),
          initializationOptions: <String, Object?>{'lint': true},
          clientName: 'host',
          clientVersion: '2.0.0',
        ),
      );
      expect(params['rootUri'], 'file:///workspace/project');
      expect(params['clientInfo'], <String, Object?>{
        'name': 'host',
        'version': '2.0.0',
      });
      expect(params['initializationOptions'], <String, Object?>{'lint': true});
    });
  });

  group('LspTextDocumentSync.fromJson', () {
    test('null and 0 disable sync', () {
      expect(LspTextDocumentSync.fromJson(null).isEnabled, isFalse);
      expect(LspTextDocumentSync.fromJson(0).isEnabled, isFalse);
      expect(
        LspTextDocumentSync.fromJson(0).kind,
        LspTextDocumentSyncKind.none,
      );
    });

    test('numeric kinds map to full/incremental with openClose enabled', () {
      final LspTextDocumentSync full = LspTextDocumentSync.fromJson(1);
      expect(full.kind, LspTextDocumentSyncKind.full);
      expect(full.openClose, isTrue);
      expect(full.sendsChanges, isTrue);

      final LspTextDocumentSync incremental = LspTextDocumentSync.fromJson(2);
      expect(incremental.kind, LspTextDocumentSyncKind.incremental);
      expect(incremental.openClose, isTrue);

      final LspTextDocumentSync unknown = LspTextDocumentSync.fromJson(9);
      expect(unknown.kind, LspTextDocumentSyncKind.none);
      expect(unknown.openClose, isFalse);
    });

    test('options object carries openClose and change', () {
      final LspTextDocumentSync sync = LspTextDocumentSync.fromJson(
        <String, Object?>{'openClose': true, 'change': 2},
      );
      expect(sync.kind, LspTextDocumentSyncKind.incremental);
      expect(sync.openClose, isTrue);

      final LspTextDocumentSync openCloseOnly = LspTextDocumentSync.fromJson(
        <String, Object?>{'openClose': true},
      );
      expect(openCloseOnly.kind, LspTextDocumentSyncKind.none);
      expect(openCloseOnly.openClose, isTrue);
      expect(openCloseOnly.sendsChanges, isFalse);
      expect(openCloseOnly.isEnabled, isTrue);
    });

    test(
      'openClose defaults to true when change is non-zero, explicit false wins',
      () {
        expect(
          LspTextDocumentSync.fromJson(<String, Object?>{'change': 2})
              .openClose,
          isTrue,
        );
        expect(
          LspTextDocumentSync.fromJson(<String, Object?>{
            'openClose': false,
            'change': 2,
          }).openClose,
          isFalse,
        );
      },
    );

    test('invalid shapes fall back to none', () {
      expect(LspTextDocumentSync.fromJson('2').isEnabled, isFalse);
      expect(LspTextDocumentSync.fromJson(<Object?>[]).isEnabled, isFalse);
    });
  });

  group('LspServerCapabilities.fromJson', () {
    test('parses sync and pull-diagnostic capability, keeping raw', () {
      final LspServerCapabilities capabilities = LspServerCapabilities.fromJson(
        <String, Object?>{
          'textDocumentSync': 2,
          'diagnosticProvider': <String, Object?>{
            'interFileDependencies': true,
          },
          'hoverProvider': true,
        },
      );
      expect(
        capabilities.textDocumentSync.kind,
        LspTextDocumentSyncKind.incremental,
      );
      expect(capabilities.hasDiagnosticProvider, isTrue);
      expect(capabilities.raw['hoverProvider'], isTrue);
      expect(
        () => capabilities.raw['hoverProvider'] = false,
        throwsUnsupportedError,
      );
    });

    test('missing capabilities are empty', () {
      final LspServerCapabilities capabilities = LspServerCapabilities.fromJson(
        <String, Object?>{},
      );
      expect(capabilities.textDocumentSync.isEnabled, isFalse);
      expect(capabilities.hasDiagnosticProvider, isFalse);
      expect(capabilities.raw, isEmpty);
    });
  });
}
