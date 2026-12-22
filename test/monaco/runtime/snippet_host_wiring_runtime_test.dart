// Wave132: MonacoLanguageRuntime forwards the resolved model URI and workspace
// root plus optional snippet host inputs into MonacoEditorController.
//
// Reference: VS Code `src/vs/editor` (checkout bfbf12b35b9 = 1.148.0):
//   * `contrib/snippet/browser/snippetVariables.ts:79-393` —
//     `ModelBasedVariableResolver` (`model.uri.fsPath`), `WorkspaceBasedVariableResolver`
//     (`WORKSPACE_NAME`/`WORKSPACE_FOLDER` from the workspace folders),
//     `ClipboardBasedVariableResolver` (the awaited `clipboardText` snapshot),
//     `TimeBasedVariableResolver` (`CURRENT_*` from the host clock/timezone),
//     `RandomBasedVariableResolver` (`RANDOM`/`RANDOM_HEX`/`UUID`);
//   * `workbench/contrib/snippets/browser/commands/insertSnippet.ts:143-148` and
//     `contrib/suggest/browser/suggestModel.ts:600-602` — asynchronous
//     clipboard pre-read passed to `SnippetController2.insert/apply`;
//   * `contrib/snippet/browser/snippetSession.ts:554-575,636-647` — one
//     resolver per selection/edit built from model/workspace/clipboard state.
//
// The runtime already resolved a URI for every attached model (`registerModel`,
// explicit `uri`, `options.uriResolver`, workspace root + `documentName`, or
// `inmemory://model/<n>`) and owned the workspace root; wave131 added the
// controller's optional `documentUri`/`workspaceFolder`/`workspaceName`/
// `timezoneName`/`clock`/`random`/`readClipboardText` inputs. These tests prove
// `createController` forwards the same resolved URI/workspace (and the host
// inputs) so snippet variables match the URIs JSON schemas/LSP navigation use.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/marker_navigation.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/runtime/runtime.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

MarkerData _marker(int line, String message) => MarkerData(
  range: Range(line, 1, line, 2),
  severity: MarkerSeverity.error,
  message: message,
);

void main() {
  group('runtime snippet host inputs', () {
    test(
      'createController forwards the resolved documentUri/documentPath and '
      'workspaceFolder into the controller (snippet path variables)',
      () async {
        final MonacoLanguageRuntime runtime = MonacoLanguageRuntime(
          options: const MonacoLanguageRuntimeOptions(
            workspaceRoot: '/workspace/project',
          ),
        );
        final MonacoEditorController controller = runtime.createController(
          text: '',
          languageId: 'dart',
          documentName: 'lib/main.dart',
        );
        addTearDown(() async {
          await runtime.dispose();
          controller.dispose();
        });

        // The same URI the runtime binding exposes (`attachTo`'s resolved URI).
        expect(
          controller.documentUri,
          'file:///workspace/project/lib/main.dart',
        );
        expect(
          runtime.uriForController(controller),
          'file:///workspace/project/lib/main.dart',
        );
        expect(controller.documentPath, '/workspace/project/lib/main.dart');
        expect(
          runtime.workspaceRootUri.toString(),
          'file:///workspace/project/',
        );
        expect(controller.workspaceFolder, 'file:///workspace/project/');

        controller.insertSnippet(
          r'$TM_FILENAME|$TM_FILENAME_BASE|$TM_DIRECTORY|$TM_DIRECTORY_BASE|'
          r'$TM_FILEPATH|$RELATIVE_FILEPATH|$WORKSPACE_NAME|$WORKSPACE_FOLDER',
        );
        expect(
          controller.value,
          'main.dart|main|/workspace/project/lib|lib|'
          '/workspace/project/lib/main.dart|lib/main.dart|'
          'project|/workspace/project',
        );
      },
    );

    test('explicit uri wins over documentName and is the controller identity; '
        'an absolute documentName is resolved to a file URI', () async {
      final MonacoLanguageRuntime runtime = MonacoLanguageRuntime(
        options: const MonacoLanguageRuntimeOptions(
          workspaceRoot: '/workspace/project',
        ),
      );
      final MonacoEditorController explicit = runtime.createController(
        text: '',
        languageId: 'dart',
        documentName: 'ignored.dart',
        uri: 'file:///explicit/src/app.dart',
      );
      final MonacoEditorController absolute = runtime.createController(
        text: '',
        languageId: 'dart',
        documentName: '/other/place/abs.dart',
      );
      addTearDown(() async {
        await runtime.dispose();
        explicit.dispose();
        absolute.dispose();
      });

      expect(explicit.documentUri, 'file:///explicit/src/app.dart');
      expect(explicit.documentPath, '/explicit/src/app.dart');
      expect(explicit.workspaceFolder, 'file:///workspace/project/');
      expect(runtime.uriForController(explicit), explicit.documentUri);
      expect(absolute.documentUri, 'file:///other/place/abs.dart');
      expect(absolute.documentPath, '/other/place/abs.dart');
      expect(runtime.uriForController(absolute), absolute.documentUri);

      // The workspace-relative path is relative to the *workspace* only when
      // the file lives inside it; the explicit URI is outside it.
      explicit.insertSnippet(
        r'$RELATIVE_FILEPATH|$TM_FILENAME|$WORKSPACE_NAME',
      );
      expect(explicit.value, '/explicit/src/app.dart|app.dart|project');
      absolute.insertSnippet(r'$RELATIVE_FILEPATH|$WORKSPACE_NAME');
      expect(absolute.value, '/other/place/abs.dart|project');
    });

    test(
      'createController forwards optional workspaceName, timezoneName, clock, '
      'random and readClipboardText to the controller snippet resolver',
      () async {
        DateTime clock() => DateTime.utc(2024, 3, 5, 7, 9, 11, 42);
        final MonacoLanguageRuntime runtime = MonacoLanguageRuntime(
          options: const MonacoLanguageRuntimeOptions(
            workspaceRoot: '/workspace/project',
          ),
        );
        final MonacoEditorController controller = runtime.createController(
          text: '',
          languageId: 'dart',
          documentName: 'lib/main.dart',
          workspaceName: 'multi-root',
          timezoneName: 'Europe/Berlin',
          clock: clock,
          random: math.Random(5),
          readClipboardText: () => 'runtime-clip',
        );
        addTearDown(() async {
          await runtime.dispose();
          controller.dispose();
        });

        expect(controller.workspaceName, 'multi-root');
        expect(controller.timezoneName, 'Europe/Berlin');
        expect(controller.clock!(), DateTime.utc(2024, 3, 5, 7, 9, 11, 42));
        expect(controller.random, isNotNull);
        expect(controller.readClipboardText, isNotNull);
        expect(controller.readClipboardText!(), 'runtime-clip');

        controller.insertSnippet(
          r'$WORKSPACE_NAME|$CURRENT_YEAR|$CURRENT_MONTH|'
          r'$CURRENT_TIMEZONE_NAME|$CLIPBOARD|$RANDOM',
        );
        expect(
          controller.value,
          matches(
            RegExp(
              r'^multi-root\|2024\|03\|Europe/Berlin\|runtime-clip\|\d{6}$',
            ),
          ),
        );
      },
    );

    test(
      'without a workspace root the controller keeps the resolved in-memory '
      'URI and no workspaceFolder; workspace variables stay unresolved',
      () async {
        final MonacoLanguageRuntime runtime = MonacoLanguageRuntime();
        final MonacoEditorController controller = runtime.createController(
          text: '',
          languageId: 'dart',
          documentName: 'lib/main.dart',
        );
        addTearDown(() async {
          await runtime.dispose();
          controller.dispose();
        });

        expect(controller.documentUri, 'inmemory://model/lib/main.dart');
        expect(controller.documentPath, '/lib/main.dart');
        expect(controller.workspaceFolder, isNull);
        expect(controller.workspaceName, isNull);
        expect(runtime.uriForController(controller), controller.documentUri);

        controller.insertSnippet(
          r'$TM_FILEPATH|$RELATIVE_FILEPATH|$WORKSPACE_NAME|'
          r'$WORKSPACE_FOLDER|${WORKSPACE_NAME:fallback}',
        );
        expect(controller.value, '/lib/main.dart|/lib/main.dart|||fallback');
      },
    );

    test('createController(model:) calls uriResolver with the real model and '
        'keeps its URI on the controller', () async {
      final Document model = Document.create('');
      final List<Document> seen = <Document>[];
      final MonacoLanguageRuntime runtime = MonacoLanguageRuntime(
        options: MonacoLanguageRuntimeOptions(
          workspaceRoot: '/workspace/project',
          uriResolver: (Document candidate, String? documentName) {
            seen.add(candidate);
            return identical(candidate, model)
                ? 'file:///workspace/project/lib/from-model.dart'
                : null;
          },
        ),
      );
      final MonacoEditorController controller = runtime.createController(
        model: model,
        languageId: 'dart',
      );
      addTearDown(() async {
        await runtime.dispose();
        controller.dispose();
      });

      expect(seen, <Document>[model]);
      expect(
        controller.documentUri,
        'file:///workspace/project/lib/from-model.dart',
      );
      expect(controller.documentPath, '/workspace/project/lib/from-model.dart');
      expect(controller.workspaceFolder, 'file:///workspace/project/');
      expect(runtime.uriForController(controller), controller.documentUri);

      controller.insertSnippet(r'$TM_FILEPATH|$RELATIVE_FILEPATH');
      expect(
        controller.value,
        '/workspace/project/lib/from-model.dart|lib/from-model.dart',
      );
      // The caller-supplied model stays caller-owned.
      expect(model.isDisposed, isFalse);
    });

    test('createController(text:) still feeds options.uriResolver (identical '
        'resolved binding URI and controller.documentUri)', () async {
      final List<String?> names = <String?>[];
      final MonacoLanguageRuntime runtime = MonacoLanguageRuntime(
        options: MonacoLanguageRuntimeOptions(
          workspaceRoot: '/workspace/project',
          uriResolver: (Document model, String? documentName) {
            names.add(documentName);
            return documentName == null
                ? null
                : 'file:///custom/${documentName.toLowerCase()}';
          },
        ),
      );
      final MonacoEditorController controller = runtime.createController(
        text: '',
        languageId: 'json',
        documentName: 'Settings.JSON',
      );
      addTearDown(() async {
        await runtime.dispose();
        controller.dispose();
      });

      expect(names, <String?>['Settings.JSON']);
      expect(controller.documentUri, 'file:///custom/settings.json');
      expect(
        runtime.uriForController(controller),
        'file:///custom/settings.json',
      );
      expect(controller.workspaceFolder, 'file:///workspace/project/');
    });

    test('attachTo resolves the binding URI without rewriting an existing '
        "controller's constructor-time host identity", () async {
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
        languageId: 'dart',
        documentUri: 'file:///elsewhere/kept.dart',
        workspaceFolder: '/elsewhere',
        workspaceName: 'kept-workspace',
        timezoneName: 'UTC',
        readClipboardText: () => 'kept-clip',
      );
      final MonacoLanguageRuntime runtime = MonacoLanguageRuntime(
        options: const MonacoLanguageRuntimeOptions(
          workspaceRoot: '/workspace/project',
        ),
      );
      addTearDown(() async {
        await runtime.dispose();
        controller.dispose();
      });

      final binding = runtime.attachTo(
        controller,
        documentName: 'lib/other.dart',
      );
      expect(binding.uri, 'file:///workspace/project/lib/other.dart');
      expect(runtime.uriForController(controller), binding.uri);
      // Host inputs are fixed at controller construction (the runtime's
      // `attachTo` only resolves the binding URI); `createController` is the
      // path that mirrors the runtime-resolved identity into the controller.
      expect(controller.documentUri, 'file:///elsewhere/kept.dart');
      expect(controller.workspaceFolder, '/elsewhere');
      expect(controller.workspaceName, 'kept-workspace');
      expect(controller.timezoneName, 'UTC');
      expect(controller.readClipboardText!(), 'kept-clip');
    });

    test(
      'the default marker opener creates a controller whose host identity is '
      'the registered model URI and the runtime workspace',
      () async {
        final List<MonacoEditorController> opened = <MonacoEditorController>[];
        final MonacoLanguageRuntime runtime = MonacoLanguageRuntime(
          options: MonacoLanguageRuntimeOptions(
            workspaceRoot: '/workspace/project',
            onMarkerControllerOpened: (
              MonacoEditorController controller,
              MarkerData marker,
            ) => opened.add(controller),
          ),
        );
        final Document other = Document.create('xxx\nyyy\nzzz\n');
        final MonacoEditorController source = runtime.createController(
          text: 'aaaa\nbbbb\ncccc\n',
          languageId: 'dart',
          documentName: 'a.dart',
        );
        addTearDown(() async {
          final List<MonacoEditorController> controllers =
              List<MonacoEditorController>.of(runtime.attachedControllers);
          await runtime.dispose();
          for (final MonacoEditorController c in controllers) {
            c.dispose();
          }
        });

        const String registeredUri = 'file:///workspace/project/lib/other.dart';
        expect(
          runtime.registerModel(
            other,
            uri: registeredUri,
            documentName: 'lib/other.dart',
            languageId: 'dart',
          ),
          registeredUri,
        );
        runtime.markerService.setMarkers(source.model, 'test', <MarkerData>[
          _marker(1, 'source'),
        ]);
        runtime.markerService.setMarkers(other, 'test', <MarkerData>[
          _marker(2, 'other'),
        ]);
        source.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 1)),
        ]);

        expect(
          source.navigateMarker(next: true, multiFile: true)!.marker.message,
          'source',
        );
        final MarkerCoordinate? selected = source.navigateMarker(
          next: true,
          multiFile: true,
        );
        expect(selected!.marker.message, 'other');
        expect(selected.model, same(other));

        // `_createMarkerOpenerController` goes through `createController`, so
        // the opened headless controller gets the registration URI and the
        // runtime workspace (not only the URI on the binding).
        expect(opened, hasLength(1));
        final MonacoEditorController b = opened.single;
        expect(b.model, same(other));
        expect(b.documentUri, registeredUri);
        expect(b.documentPath, '/workspace/project/lib/other.dart');
        expect(b.workspaceFolder, 'file:///workspace/project/');
        expect(runtime.uriForController(b), registeredUri);
        expect(b.languageId, 'dart');
        b.insertSnippet(r'$TM_FILEPATH|$RELATIVE_FILEPATH|$WORKSPACE_NAME');
        expect(
          b.value,
          'xxx\n'
          '/workspace/project/lib/other.dart|lib/other.dart|project'
          'yyy\nzzz\n',
        );
      },
    );
  });
}
