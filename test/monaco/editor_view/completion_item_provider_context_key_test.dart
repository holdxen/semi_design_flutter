// `hasCompletionItemProvider` / `editorHasCompletionItemProvider` — the
// candidate-scored provider lookup behind the context key (audit entry
// MON-F-52).
//
// REQUIRES the wave178 `semi_code_editor.dart` hunks (saved as
// `/tmp/wave178-ca-semi.diff` and listed in `wave178_report.md`): the key is
// computed with `completionService.registry.hasProvidersForCandidate(
// controller.languageFeatureCandidate)` and read back through the new
// `SemiCodeEditorStateOf.completionProviderContextKeysForTest` hook. Without
// those hunks the glob-scoped cases below fail — the language-id-only
// `hasProvidersFor` answers from `LanguageSelector.matches`, which only knows
// the language id and therefore ignores a `pattern` / `globPattern` /
// `scheme` constraint (`language_features.dart:421-427`), while upstream's
// `has(model)` scores every constraint (`language_features.dart:485-613`).
//
// Upstream (VS Code `bfbf12b35b9`):
//  * `src/vs/editor/browser/widget/codeEditor/codeEditorWidget.ts:2399-2415`
//    — `_update()` sets
//      `this._hasCompletionItemProvider.set(
//         this._languageFeaturesService.completionProvider.has(model))`
//      inside `_contextKeyService.bufferChangeEvents(...)` together with
//      `this._langId.set(model.getLanguageId())`;
//  * `:2346-2368` — `const update = () => this._update()` is registered on
//    `_editor.onDidChangeModel`, `_editor.onDidChangeModelLanguage` and every
//    registry's `onDidChange` (for `hasCompletionItemProvider` that is
//    `_languageFeaturesService.completionProvider.onDidChange(update)`), and
//    `update()` runs once at the end of the constructor; `reset()` (`:2377`)
//    clears the key when the editor has no model;
//  * `src/vs/editor/common/languageFeatureRegistry.ts:92-94` —
//    `has(model) { return this.all(model).length > 0; }`, and `all` runs
//    `_updateScores(model, false)` (`:171-189`) which builds
//    `new MatchCandidate(model.uri, model.getLanguageId(), …)` and scores
//    every selector against it (plus the exclusive takeover at `:191-203`).
//
// The port rebuilds its key context per evaluation (`_keyContext()` ->
// `_buildKeyContext`), so a model change, a language change and a provider
// registry change are all observed on the next read — the same three triggers
// upstream's `update` registration gives. The tests below pin both the value
// and the re-read.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

/// The host-supplied URI the candidate scores `pattern` / `globPattern`
/// filters against (`MonacoEditorController.documentUri`, the port's
/// `model.uri`).
const String _documentUri = 'file:///work/lib/main.dart';

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 600, height: 260, child: child),
    ),
  ),
);

/// A minimal completion provider: the key only reads the registry, so the
/// answer is never requested.
class _Provider implements CompletionProvider {
  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async =>
      CompletionList(items: <CompletionItem>[CompletionItem(label: 'alpha')]);
}

typedef _Harness = ({
  MonacoEditorController controller,
  SemiCodeEditorStateOf state,
});

Future<_Harness> _pumpEditor(
  WidgetTester tester, {
  required CompletionService service,
  String languageId = 'plaintext',
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: '',
    languageId: languageId,
    documentUri: _documentUri,
  );
  addTearDown(controller.dispose);
  final FocusNode focus = FocusNode();
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        focusNode: focus,
        completionService: service,
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  return (
    controller: controller,
    state: tester.state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor)),
  );
}

/// The two published spellings of the key, read back from the widget's
/// applied `ContextKeyService` (the map `_buildKeyContext` builds for the
/// keybinding resolver).
({Object? editorKey, Object? widgetKey}) _keys(SemiCodeEditorStateOf state) {
  final Map<String, Object?> keys = state
      .completionProviderContextKeysForTest();
  return (
    editorKey: keys['editorHasCompletionItemProvider'],
    widgetKey: keys['hasCompletionItemProvider'],
  );
}

CompletionService _serviceWith(LanguageSelector selector) {
  final CompletionService service = CompletionService();
  service.registry.register(selector: selector, provider: _Provider());
  return service;
}

void main() {
  testWidgets('no completion provider keeps the key false', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _pumpEditor(
      tester,
      service: CompletionService(),
    );

    expect(_keys(harness.state).editorKey, isFalse);
    expect(_keys(harness.state).widgetKey, isFalse);
  });

  testWidgets('a plain language-id provider opens the key', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _pumpEditor(
      tester,
      service: _serviceWith(const LanguageSelector.language('plaintext')),
    );

    expect(_keys(harness.state).editorKey, isTrue);
    expect(_keys(harness.state).widgetKey, isTrue);
  });

  testWidgets(
    'a glob-scoped provider that does NOT match this document keeps the key '
    'false (upstream completionProvider.has(model))',
    (WidgetTester tester) async {
      // `LanguageSelector.matches` only knows the language id, so the legacy
      // language-id lookup answers `true` for this registration even though
      // its `globPattern` excludes `file:///work/lib/main.dart`; upstream's
      // score zeroes the whole filter when the pattern fails
      // (`languageSelector.ts:124` -> `language_features.dart:609-611`).
      final _Harness harness = await _pumpEditor(
        tester,
        service: _serviceWith(
          const LanguageSelector.filter(
            language: 'plaintext',
            globPattern: '**/other.dart',
          ),
        ),
      );

      expect(_keys(harness.state).widgetKey, isFalse);
      expect(_keys(harness.state).editorKey, isFalse);
    },
  );

  testWidgets(
    'a glob-scoped provider that matches this document opens the key',
    (WidgetTester tester) async {
      // No `language` arm at all: the legacy `matches` cannot see this
      // registration (it has neither a language id nor a RegExp `pattern`),
      // while the candidate score matches the glob against the document's fs
      // path (`/work/lib/main.dart`).
      final _Harness harness = await _pumpEditor(
        tester,
        service: _serviceWith(
          const LanguageSelector.globPattern('**/main.dart'),
        ),
      );

      expect(_keys(harness.state).widgetKey, isTrue);
      expect(_keys(harness.state).editorKey, isTrue);
    },
  );

  testWidgets('the key re-evaluates on a model language change', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _pumpEditor(
      tester,
      service: _serviceWith(
        const LanguageSelector.filter(
          language: 'dart',
          globPattern: '**/other.dart',
        ),
      ),
    );
    // Before the change neither path matches: the language differs and the
    // glob excludes the document.
    expect(_keys(harness.state).widgetKey, isFalse);

    harness.controller.languageId = 'dart';
    await tester.pump();

    // After the language change the language id matches, but the glob still
    // excludes this document, so the candidate score stays 0. The language-id
    // lookup would flip to `true` here and ignore the pattern constraint.
    expect(_keys(harness.state).widgetKey, isFalse);
    expect(_keys(harness.state).editorKey, isFalse);
  });

  testWidgets('the key re-evaluates on a model change (setModel)', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _pumpEditor(
      tester,
      service: _serviceWith(
        const LanguageSelector.filter(
          language: 'dart',
          globPattern: '**/other.dart',
        ),
      ),
    );
    expect(_keys(harness.state).widgetKey, isFalse);

    // `setModel` is the port's `onDidChangeModel`; the optional `languageId`
    // is its `onDidChangeModelLanguage`. The controller does not take
    // ownership of a host-supplied document (`_ownsDocument = false`), so the
    // test disposes it.
    final Document replacement = Document.create('replacement');
    addTearDown(() {
      // Controller first (idempotent `_disposed` guard), then the document it
      // no longer owns — so `controller.dispose()` never sees a dead model.
      harness.controller.dispose();
      replacement.dispose();
    });
    harness.controller.setModel(replacement, languageId: 'dart');
    await tester.pump();

    expect(_keys(harness.state).widgetKey, isFalse);
    expect(_keys(harness.state).editorKey, isFalse);
  });

  testWidgets('both published spellings carry the same candidate value', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _pumpEditor(
      tester,
      service: _serviceWith(
        const LanguageSelector.filter(
          language: 'plaintext',
          globPattern: '**/other.dart',
        ),
      ),
    );

    expect(_keys(harness.state).editorKey, _keys(harness.state).widgetKey);
  });
}
