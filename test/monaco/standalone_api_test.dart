import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';

void main() {
  test('standalone facade covers the 38 upstream export surface', () {
    final Monaco monaco = Monaco();
    addTearDown(monaco.dispose);

    // Events (standalone export names).
    final List<MonacoModel> createdModels = <MonacoModel>[];
    final List<MonacoEditorController> createdEditors =
        <MonacoEditorController>[];
    final List<MonacoDiffEditor> createdDiffs = <MonacoDiffEditor>[];
    final List<MonacoModel> disposedModels = <MonacoModel>[];
    final List<(MonacoModel, String)> languageChanges =
        <(MonacoModel, String)>[];
    final List<MonacoModel?> markerChanges = <MonacoModel?>[];
    final List<MonacoSubscription> subscriptions = <MonacoSubscription>[
      monaco.onDidCreateModel.listen(createdModels.add),
      monaco.onDidCreateEditor.listen(createdEditors.add),
      monaco.onDidCreateDiffEditor.listen(createdDiffs.add),
      monaco.onWillDisposeModel.listen(disposedModels.add),
      monaco.onDidChangeModelLanguage.listen(languageChanges.add),
      monaco.onDidChangeMarkers.listen(markerChanges.add),
    ];
    addTearDown(() {
      for (final MonacoSubscription subscription in subscriptions) {
        subscription.dispose();
      }
    });

    // Models + language + markers.
    final MonacoModel model = monaco.createModel(
      id: 'a.dart',
      text: 'void main() {}',
      languageId: 'dart',
    );
    expect(monaco.getModel('a.dart'), same(model));
    expect(monaco.getModels().toList(), contains(model));
    expect(createdModels, hasLength(1));
    monaco.setModelLanguage(model, 'javascript');
    expect(model.languageId, 'javascript');
    expect(languageChanges.single.$2, 'javascript');

    final List<MarkerData> diagnostics = <MarkerData>[
      MarkerData(
        range: Range(1, 1, 1, 4),
        severity: MarkerSeverity.warning,
        message: 'warn',
        source: 'test',
      ),
    ];
    monaco.setModelMarkers(model, 'test', diagnostics);
    expect(monaco.getModelMarkers(model, owner: 'test'), diagnostics);
    expect(markerChanges, isNotEmpty);
    monaco.removeAllMarkers(model: model, owner: 'test');
    expect(monaco.getModelMarkers(model), isEmpty);

    // Commands, actions, keybindings, editors.
    int commandCalls = 0;
    final MonacoSubscription command = monaco.addCommand(
      MonacoCommandDescriptor(
        id: 'custom.command',
        handler: (Object? argument) => commandCalls++,
      ),
    );
    monaco.addEditorAction(
      id: 'custom.action',
      handler: (Object? argument) => commandCalls++,
      keybindings: const <KeybindingRule>[
        KeybindingRule(
          EditorKeyChord(EditorKey.keyJ, ctrl: true),
          'custom.action',
        ),
      ],
    );
    monaco.addKeybindingRule(
      const KeybindingRule(
        EditorKeyChord(EditorKey.keyK, ctrl: true),
        'custom.command',
      ),
    );
    expect(monaco.keybindingRules, hasLength(2));

    final MonacoEditorController controller = monaco.createEditor(
      model: model.document,
      languageId: 'dart',
    );
    expect(createdEditors.single, same(controller));
    expect(monaco.getEditors(), contains(controller));
    expect(controller.executeCommand('custom.command'), isTrue);
    expect(controller.executeCommand('custom.action'), isTrue);
    expect(commandCalls, 2);
    command.dispose();
    controller.dispose();

    // Diff editors.
    final MonacoModel original = monaco.createModel(id: 'o.dart', text: 'a');
    final MonacoModel modified = monaco.createModel(id: 'm.dart', text: 'b');
    final MonacoDiffEditor diff = monaco.createDiffEditor(
      original: original,
      modified: modified,
    );
    expect(createdDiffs.single, same(diff));
    expect(monaco.getDiffEditors(), contains(diff));
    expect(diff.originalController.value, 'a');
    expect(diff.modifiedController.value, 'b');
    final MonacoMultiFileDiffEditor multi = monaco.createMultiFileDiffEditor(
      originalModels: <MonacoModel>[original],
      modifiedModels: <MonacoModel>[modified],
    );
    expect(multi.editors, hasLength(1));
    multi.dispose();
    diff.dispose();

    // Tokenize / colorize / themes.
    // `monaco.editor.tokenize` for a language without a registered tokenizer
    // goes through upstream `getSafeTokenizationSupport` -> `nullTokenize`
    // (`standaloneEditor.ts` / `nullTokenize.ts`): one `Other` token per line
    // covering the whole line (the port spells that `text`), never a regex
    // classification. `dart` has no built-in tokenizer in this port.
    final List<MonacoToken> nullTokens = monaco.tokenize(
      'var x = 1;',
      languageId: 'dart',
    );
    expect(nullTokens, hasLength(1));
    expect(nullTokens.single.type, 'text');
    expect(nullTokens.single.startIndex, 0);
    expect(nullTokens.single.endIndex, 'var x = 1;'.length);
    expect(monaco.colorize('a < b'), contains('&lt;'));
    // `colorizeModelLine` (upstream `Colorizer.colorizeModelLine` ->
    // `model.tokenization.getLineTokens().inflate()`) renders the model's
    // encoded metadata stream. The model is `javascript` here (the language
    // was switched above); in `vs` the keyword `void` is `mtk6` and the rest
    // of `void main() {}` collapses to one `mtk1` token (verified with the
    // `monaco-editor` 0.57 Node oracle).
    expect(
      monaco.colorizeModelLine(model, 1),
      '<span class="mtk6">void</span><span class="mtk1"> main() {}</span>',
    );
    final theme = monaco.defineTheme(
      id: 'custom-theme',
      base: 'vs',
      colors: const <String, Color>{'editor.background': Color(0xFFFFFFFF)},
    );
    expect(theme.id, 'custom-theme');
    monaco.setTheme('vs');
    monaco.remeasureFonts();

    // Openers + createMonacoEditorAPI.
    final List<String> openedLinks = <String>[];
    monaco.registerLinkOpener((String link) {
      openedLinks.add(link);
      return true;
    });
    expect(monaco.openLink('https://example.com'), isTrue);
    expect(openedLinks, <String>['https://example.com']);

    monaco.registerEditorOpener(
      (MonacoModel source, MonacoModel target, Range? selection) => true,
    );
    expect(monaco.openEditor(original, modified), isTrue);

    final MonacoEditorAPI api = monaco.createMonacoEditorAPI();
    final MonacoModel apiModel = api.createModel(id: 'api.dart', text: 'x');
    expect(monaco.getModel('api.dart'), same(apiModel));
    final MonacoEditorController apiEditor = api.create(
      model: apiModel.document,
    );
    expect(apiEditor.value, 'x');
    apiEditor.dispose();

    // Unsupported DOM/worker hooks fail loudly instead of silently.
    expect(() => monaco.createWebWorker(), throwsUnsupportedError);
    expect(() => monaco.colorizeElement(), throwsUnsupportedError);

    // Dispose removes models and notifies.
    monaco.disposeModel(original);
    expect(disposedModels, contains(original));
    expect(monaco.getModel('o.dart'), isNull);
  });
}
