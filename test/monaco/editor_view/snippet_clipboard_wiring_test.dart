// Wave132: SemiCodeEditor host identity for the owned controller and the
// asynchronous clipboard pre-read for snippet completion accept.
// Wave136 (below, "editor.action.insertSnippet command ..." tests): the
// command and active-session-merge pre-read. Upstream
// `workbench/api/browser/mainThreadEditor.ts:512-550` awaits
// `clipboardService.readText()` only when
// `SnippetParser.guessNeedsClipboard(template)`, validates the captured
// `EditorState(Value | Position)` and the model version, and hands the
// snapshot to `SnippetController2.apply` / `merge`
// (`snippetController2.ts:36,47,100-118,132-160`,
// `snippetSession.ts:554-575,636-650`). The port routes that through
// `MonacoEditorController.insertSnippetAsync`; a null/empty/read-error
// snapshot shadows `readClipboardText`, and no read happens without the
// `$CLIPBOARD` token.
//
// Reference: VS Code `src/vs/editor` (checkout bfbf12b35b9 = 1.148.0):
//   * `contrib/suggest/browser/suggestModel.ts:600-602` — when
//     `completions.needsClipboard`, `SuggestModel` awaits
//     `clipboardService.readText()` before installing the completion model;
//   * `contrib/suggest/browser/suggest.ts:233,254-255` — `needsClipboard` is
//     `SnippetParser.guessNeedsClipboard(item.insertText)` for snippet items;
//   * `contrib/suggest/browser/suggestController.ts:450` — `_insertSuggestion`
//     passes `clipboardText: event.model.clipboardText` into
//     `SnippetController2.insert`;
//   * `contrib/snippet/browser/snippetController2.ts:36,47` and
//     `contrib/snippet/browser/snippetSession.ts:505-523,589-647` — the
//     awaited snapshot is the synchronous `readClipboardText` of every
//     `ClipboardBasedVariableResolver` built for the accept;
//   * `contrib/snippet/browser/snippetVariables.ts:212-244` — null/empty
//     clipboard text leaves `CLIPBOARD` unresolved (`undefined`), so
//     `${CLIPBOARD:fallback}` uses the default and `$CLIPBOARD` expands to
//     nothing; `CLIPBOARD` is case-sensitive;
//   * `test/browser/snippetVariables.test.ts:266-291` ("Add variable to insert
//     value from clipboard to a snippet #40153") — the unresolved / value /
//     case-sensitivity oracle.
//
// `SemiCodeEditor._createOwnedController` now forwards optional host identity
// (`documentName`/`documentUri`/`workspaceFolder`/`workspaceName`/
// `timezoneName`/`readClipboardText`) so a widget-owned controller resolves the
// same snippet path/workspace/timezone/clipboard inputs as a runtime-created
// one. Snippet accept pre-reads the controller's `MonacoClipboard` through the
// async `readText()` seam (mirroring upstream's `IClipboardService`).
import 'dart:async';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/clipboard.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart'
    show MonacoTextEdit;
import 'package:semi_design_flutter/src/monaco/language/language_features.dart'
    show CancellationToken, LanguageSelector;
import 'package:semi_design_flutter/src/monaco/language/snippet.dart'
    show MapSnippetVariableResolver, SnippetVariableResolver;
import 'package:semi_design_flutter/src/monaco/language/snippet_session.dart'
    show SnippetSession;
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 760, height: 320, child: child),
    ),
  ),
);

class _TestClipboard implements MonacoClipboard {
  _TestClipboard({this.text, this.gate});

  String? text;

  /// When set, [readText] waits on this completer (an async clipboard read in
  /// flight).
  final Completer<String?>? gate;
  int readCount = 0;
  int writeCount = 0;

  @override
  Future<String?> readText() {
    readCount++;
    final Completer<String?>? pending = gate;
    if (pending != null) return pending.future;
    return Future<String?>.value(text);
  }

  @override
  Future<void> writeText(String text) async {
    writeCount++;
    this.text = text;
  }
}

class _ItemsProvider implements CompletionProvider {
  _ItemsProvider(this.items);

  final List<CompletionItem> items;

  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async => CompletionList(items: items);
}

CompletionItem _clipboardItem(String insertText) => CompletionItem(
  label: 'foo',
  insertText: insertText,
  kind: CompletionItemKind.function,
  range: Range(1, 1, 1, 4),
  insertTextRules: CompletionItemInsertTextRule.insertAsSnippet,
);

MonacoEditorController _suggestionController({
  String text = 'foo',
  MonacoClipboard? clipboard,
  String? Function()? readClipboardText,
  Position selection = const Position(1, 4),
}) {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    clipboard: clipboard,
    readClipboardText: readClipboardText,
    options: MonacoEditorOptions(
      wordBasedSuggestions: MonacoWordBasedSuggestions.off,
      readOnly: false,
    ),
  );
  controller.setSelections(<Selection>[Selection.collapsed(selection)]);
  return controller;
}

Future<void> _mountCompletion(
  WidgetTester tester, {
  required MonacoEditorController controller,
  required List<CompletionItem> items,
  SnippetVariableResolver? snippetVariableResolver,
}) async {
  final CompletionService service = CompletionService();
  service.registry.register(
    selector: const LanguageSelector.language('plaintext'),
    provider: _ItemsProvider(items),
  );
  final FocusNode focus = FocusNode();
  addTearDown(focus.dispose);
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        focusNode: focus,
        completionService: service,
        snippetVariableResolver: snippetVariableResolver,
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
}

Future<void> _triggerSuggest(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.space);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}

Future<void> _accept(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await tester.pump();
}

Future<FocusNode> _mountEditor(
  WidgetTester tester, {
  required MonacoEditorController controller,
}) async {
  final FocusNode focus = FocusNode();
  addTearDown(focus.dispose);
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    _host(SemiCodeEditor(controller: controller, focusNode: focus)),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  return focus;
}

SemiCodeEditorStateOf _state(WidgetTester tester) =>
    tester.state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor));

void main() {
  testWidgets('the widget-owned controller forwards documentName/documentUri/'
      'workspaceFolder/workspaceName/timezoneName/readClipboardText', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const SemiCodeEditor(
          text: '',
          languageId: 'dart',
          documentName: 'ignored.dart',
          documentUri: 'file:///work/lib/main.dart',
          workspaceFolder: '/work',
          workspaceName: 'my-workspace',
          timezoneName: 'Asia/Shanghai',
          readClipboardText: _ownedClipboardText,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();

    final MonacoEditorController controller = _state(tester).controllerForTest;
    // `documentName` is the base-name fallback, `documentUri` wins for the
    // path variables (`TM_DIRECTORY`/`TM_FILEPATH`/`RELATIVE_FILEPATH`).
    expect(controller.documentBaseName, 'ignored.dart');
    expect(controller.documentUri, 'file:///work/lib/main.dart');
    expect(controller.documentPath, '/work/lib/main.dart');
    expect(controller.workspaceFolder, '/work');
    expect(controller.workspaceName, 'my-workspace');
    expect(controller.timezoneName, 'Asia/Shanghai');
    expect(controller.readClipboardText, isNotNull);
    expect(controller.readClipboardText!(), 'owned-clip');

    // The same inputs drive the built-in snippet variables through the
    // controller's synchronous `insertSnippet` path (including the
    // synchronous `readClipboardText` seam). The `editor.action.insertSnippet`
    // command itself awaits the async clipboard service when present (see the
    // wave136 command tests below).
    controller.insertSnippet(
      r'$TM_FILENAME|$TM_DIRECTORY|$WORKSPACE_NAME|$WORKSPACE_FOLDER|'
      r'$CLIPBOARD|$CURRENT_TIMEZONE_NAME',
    );
    expect(
      controller.value,
      'main.dart|/work/lib|my-workspace|/work|owned-clip|Asia/Shanghai',
    );
  });

  testWidgets(
    'snippet completion awaits the async clipboard pre-read before the list '
    'is installed, then resolves \$CLIPBOARD on accept',
    (WidgetTester tester) async {
      final Completer<String?> gate = Completer<String?>();
      final _TestClipboard clipboard = _TestClipboard(gate: gate);
      final MonacoEditorController controller = _suggestionController(
        clipboard: clipboard,
      );
      await _mountCompletion(
        tester,
        controller: controller,
        items: <CompletionItem>[_clipboardItem(r'$CLIPBOARD')],
      );

      await _triggerSuggest(tester);
      // `suggestModel.ts:600-602`: the provider result arrived, but the
      // completion model is not installed until `readText()` completes.
      expect(clipboard.readCount, 1);
      expect(find.text('foo'), findsNothing);

      gate.complete('from-clipboard');
      await tester.pump();
      await tester.pump();
      expect(find.text('foo'), findsOneWidget);

      await _accept(tester);
      // The accept read the already-awaited snapshot synchronously
      // (`suggestController.ts:450` -> `snippetSession.ts:516`).
      expect(controller.value, 'from-clipboard');
      expect(clipboard.readCount, 1);
    },
  );

  testWidgets(
    'snippet completion with additionalTextEdits resolves \$CLIPBOARD through '
    'the applyEdits resolver factory',
    (WidgetTester tester) async {
      final _TestClipboard clipboard = _TestClipboard(text: 'edits-clip');
      final MonacoEditorController controller = _suggestionController(
        text: 'a\nfoo',
        clipboard: clipboard,
        selection: const Position(2, 4),
      );
      await _mountCompletion(
        tester,
        controller: controller,
        items: <CompletionItem>[
          CompletionItem(
            label: 'foo',
            insertText: r'$CLIPBOARD',
            kind: CompletionItemKind.function,
            range: Range(2, 1, 2, 4),
            insertTextRules: CompletionItemInsertTextRule.insertAsSnippet,
            additionalTextEdits: <MonacoTextEdit>[
              MonacoTextEdit(range: Range(1, 2, 1, 2), newText: '!'),
            ],
          ),
        ],
      );

      await _triggerSuggest(tester);
      expect(find.text('foo'), findsOneWidget);
      await _accept(tester);
      expect(controller.value, 'a!\nedits-clip');
      expect(clipboard.readCount, 1);
    },
  );

  testWidgets(
    'empty clipboard text leaves \$CLIPBOARD unresolved (default fallback)',
    (WidgetTester tester) async {
      // `snippetVariables.test.ts:266-276`: undefined/null/'' resolve to
      // undefined; `SnippetParser` then uses the variable's default.
      final _TestClipboard clipboard = _TestClipboard(text: '');
      final MonacoEditorController controller = _suggestionController(
        clipboard: clipboard,
      );
      await _mountCompletion(
        tester,
        controller: controller,
        items: <CompletionItem>[
          _clipboardItem(r'A${CLIPBOARD:fallback}B$CLIPBOARD'),
        ],
      );

      await _triggerSuggest(tester);
      expect(find.text('foo'), findsOneWidget);
      await _accept(tester);
      expect(controller.value, 'AfallbackB');
      expect(clipboard.readCount, 1);
    },
  );

  testWidgets(
    'without a clipboard service \$CLIPBOARD stays unresolved; the optional '
    'host snippet resolver fills the gap after built-ins',
    (WidgetTester tester) async {
      final MonacoEditorController controller = _suggestionController();
      await _mountCompletion(
        tester,
        controller: controller,
        items: <CompletionItem>[
          _clipboardItem(r'A${CLIPBOARD:fallback}B$CLIPBOARD'),
        ],
      );
      await _triggerSuggest(tester);
      await _accept(tester);
      expect(controller.value, 'AfallbackB');
    },
  );

  testWidgets(
    'the host snippet resolver is consulted after the built-ins when no '
    'clipboard snapshot exists',
    (WidgetTester tester) async {
      final MonacoEditorController controller = _suggestionController();
      await _mountCompletion(
        tester,
        controller: controller,
        items: <CompletionItem>[_clipboardItem(r'$CLIPBOARD|$HOST_ONLY')],
        snippetVariableResolver: const MapSnippetVariableResolver(
          <String, String>{'CLIPBOARD': 'host-clip', 'HOST_ONLY': 'host-only'},
        ),
      );
      await _triggerSuggest(tester);
      await _accept(tester);
      expect(controller.value, 'host-clip|host-only');
    },
  );

  testWidgets(
    'the pre-read snapshot wins over the controller readClipboardText seam '
    'and the host resolver (built-ins first, host resolver fills only gaps)',
    (WidgetTester tester) async {
      final _TestClipboard clipboard = _TestClipboard(text: 'async-clip');
      final MonacoEditorController controller = _suggestionController(
        clipboard: clipboard,
        readClipboardText: () => 'sync-seam',
      );
      await _mountCompletion(
        tester,
        controller: controller,
        items: <CompletionItem>[_clipboardItem(r'$CLIPBOARD|$HOST_ONLY')],
        snippetVariableResolver: const MapSnippetVariableResolver(
          <String, String>{'CLIPBOARD': 'host-clip', 'HOST_ONLY': 'host-only'},
        ),
      );
      await _triggerSuggest(tester);
      await _accept(tester);
      expect(controller.value, 'async-clip|host-only');
      expect(clipboard.readCount, 1);
    },
  );

  testWidgets(
    'without a clipboard service the controller readClipboardText seam is '
    'used and still beats the host resolver',
    (WidgetTester tester) async {
      final MonacoEditorController controller = _suggestionController(
        readClipboardText: () => 'sync-seam',
      );
      await _mountCompletion(
        tester,
        controller: controller,
        items: <CompletionItem>[_clipboardItem(r'$CLIPBOARD|$HOST_ONLY')],
        snippetVariableResolver: const MapSnippetVariableResolver(
          <String, String>{'CLIPBOARD': 'host-clip', 'HOST_ONLY': 'host-only'},
        ),
      );
      await _triggerSuggest(tester);
      await _accept(tester);
      expect(controller.value, 'sync-seam|host-only');
    },
  );

  testWidgets(
    'a null async clipboard snapshot overrides the controller seam; the host '
    'resolver can still supply the fallback value',
    (WidgetTester tester) async {
      final _TestClipboard clipboard = _TestClipboard(text: null);
      final MonacoEditorController controller = _suggestionController(
        clipboard: clipboard,
        readClipboardText: () => 'sync-seam',
      );
      await _mountCompletion(
        tester,
        controller: controller,
        items: <CompletionItem>[_clipboardItem(r'$CLIPBOARD|$HOST_ONLY')],
        snippetVariableResolver: const MapSnippetVariableResolver(
          <String, String>{'CLIPBOARD': 'host-clip', 'HOST_ONLY': 'host-only'},
        ),
      );
      await _triggerSuggest(tester);
      await _accept(tester);
      expect(controller.value, 'host-clip|host-only');
      expect(clipboard.readCount, 1);
    },
  );

  testWidgets(
    'a completion that does not reference \$CLIPBOARD does not read the '
    'clipboard',
    (WidgetTester tester) async {
      final _TestClipboard clipboard = _TestClipboard(text: 'unused');
      final MonacoEditorController controller = _suggestionController(
        clipboard: clipboard,
      );
      await _mountCompletion(
        tester,
        controller: controller,
        items: <CompletionItem>[_clipboardItem(r'$CURSOR_INDEX')],
      );
      await _triggerSuggest(tester);
      expect(find.text('foo'), findsOneWidget);
      expect(clipboard.readCount, 0);
      await _accept(tester);
      expect(controller.value, '0');
      expect(clipboard.readCount, 0);
    },
  );

  // -------------------------------------------------------------------------
  // Wave136: `editor.action.insertSnippet` / active-session merge async
  // pre-read (upstream `mainThreadEditor.ts:512-550`,
  // `snippetController2.ts:36,47,100-118,132-160`,
  // `snippetSession.ts:554-575,636-650`).
  // -------------------------------------------------------------------------

  testWidgets(
    'editor.action.insertSnippet command awaits the async clipboard before '
    'inserting the template and starts the session from that snapshot',
    (WidgetTester tester) async {
      final Completer<String?> gate = Completer<String?>();
      final _TestClipboard clipboard = _TestClipboard(gate: gate);
      final MonacoEditorController controller = MonacoEditorController(
        clipboard: clipboard,
        options: MonacoEditorOptions(readOnly: false),
      );
      await _mountEditor(tester, controller: controller);

      expect(
        controller.executeCommand(
          'editor.action.insertSnippet',
          <String, Object?>{'snippet': r'${1:$CLIPBOARD}'},
        ),
        isTrue,
      );
      // The read is in flight: no insertion yet, no session yet.
      expect(clipboard.readCount, 1);
      expect(controller.value, '');
      expect(controller.activeSnippetSession, isNull);

      gate.complete('from-clipboard');
      await tester.pump();
      await tester.pump();
      expect(controller.value, 'from-clipboard');
      final SnippetSession? session = controller.activeSnippetSession;
      expect(session, isNotNull);
      expect(session!.modeState.inSnippetMode, isTrue);
      expect(controller.selections, <Selection>[Selection(1, 1, 1, 15)]);
      expect(clipboard.readCount, 1);
    },
  );

  testWidgets('editor.action.insertSnippet command pre-reads before merging '
      '\$CLIPBOARD into the active snippet session', (
    WidgetTester tester,
  ) async {
    final Completer<String?> gate = Completer<String?>();
    final _TestClipboard clipboard = _TestClipboard(gate: gate);
    final MonacoEditorController controller = MonacoEditorController(
      clipboard: clipboard,
      options: MonacoEditorOptions(readOnly: false),
    );
    await _mountEditor(tester, controller: controller);

    expect(
      controller.executeCommand(
        'editor.action.insertSnippet',
        <String, Object?>{'snippet': r'(${1:x})'},
      ),
      isTrue,
    );
    expect(controller.value, '(x)');
    expect(clipboard.readCount, 0);
    final SnippetSession? first = controller.activeSnippetSession;
    expect(first, isNotNull);

    expect(
      controller.executeCommand(
        'editor.action.insertSnippet',
        <String, Object?>{'snippet': r'${1:$CLIPBOARD}'},
      ),
      isTrue,
    );
    // The nested template's read is in flight: the old snippet is intact.
    expect(clipboard.readCount, 1);
    expect(controller.value, '(x)');

    gate.complete('merged');
    await tester.pump();
    await tester.pump();
    expect(controller.value, '(merged)');
    expect(controller.activeSnippetSession, same(first));
    expect(first!.modeState.inSnippetMode, isTrue);
    expect(clipboard.readCount, 1);
  });

  testWidgets('editor.action.insertSnippet command without \$CLIPBOARD inserts '
      'synchronously and does not read the clipboard', (
    WidgetTester tester,
  ) async {
    final _TestClipboard clipboard = _TestClipboard(text: 'unused');
    final MonacoEditorController controller = MonacoEditorController(
      clipboard: clipboard,
      options: MonacoEditorOptions(readOnly: false),
    );
    await _mountEditor(tester, controller: controller);

    expect(
      controller.executeCommand(
        'editor.action.insertSnippet',
        <String, Object?>{'snippet': r'plain ${1:x}$0'},
      ),
      isTrue,
    );
    // No await point: the insertion is visible without pumping.
    expect(clipboard.readCount, 0);
    expect(controller.value, 'plain x');
    expect(controller.activeSnippetSession, isNotNull);
  });

  testWidgets(
    'a null awaited snapshot shadows the controller readClipboardText seam; '
    'the default still applies to a command template',
    (WidgetTester tester) async {
      final _TestClipboard clipboard = _TestClipboard(text: null);
      final MonacoEditorController controller = MonacoEditorController(
        clipboard: clipboard,
        readClipboardText: () => 'sync-seam',
        options: MonacoEditorOptions(readOnly: false),
      );
      await _mountEditor(tester, controller: controller);

      expect(
        controller.executeCommand(
          'editor.action.insertSnippet',
          <String, Object?>{'snippet': r'A${CLIPBOARD:fallback}B$CLIPBOARD'},
        ),
        isTrue,
      );
      expect(clipboard.readCount, 1);
      await tester.pump();
      await tester.pump();
      expect(controller.value, 'AfallbackB');
    },
  );
}

String? _ownedClipboardText() => 'owned-clip';
