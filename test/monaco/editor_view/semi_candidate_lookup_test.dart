// Widget tests for the wave176 candidate-API lookup in
// `SemiCodeEditor._isSuggestTriggerChar` (the `providersFor` ->
// `providersForCandidate` hunk).
//
// REQUIRES the wave176 `semi_code_editor.dart` hunks (saved as
// `/tmp/wave176-bk-semi.diff` and listed in `wave176_report.md`): the trigger
// gate only scores against the controller's `languageFeatureCandidate` (which
// reads `MonacoEditorController.documentUri`) once that hunk is applied.
// Without it the second test fails — the language-id-only `providersFor` never
// matches a path-scoped selector, so a provider that scopes itself to a file
// path cannot contribute its trigger characters.
//
// Upstream (VS Code `bfbf12b35b9`):
//  * `src/vs/editor/contrib/suggest/browser/suggestModel.ts:231` —
//    `for (const support of this._languageFeaturesService.completionProvider
//    .all(this._editor.getModel()))`, and
//    `src/vs/editor/contrib/suggest/browser/suggestInlineCompletions.ts:232`
//    — `for (const provider of this._languageFeatureService.completionProvider
//    .all(model))`: both read the provider set from `all(model)`, the
//    candidate-scored registry, never a language-id-only lookup;
//  * `src/vs/editor/common/languageFeatureRegistry.ts:171-189` — the
//    candidate is `new MatchCandidate(model.uri, model.getLanguageId(), …)`
//    scored with `score(selector, candidate.uri, …)`.
//
// The second test splits the two roles upstream keeps in one registry:
//   * the *answering* provider is registered with a plain language selector
//     (the regression guard: plain language-id providers keep running, and
//     `CompletionService` — still a language-id lookup, a documented MON-F-52
//     residual — can still reach it);
//   * the *trigger* provider is registered with a path-scoped glob selector
//     and owns the `.` trigger character, so only the candidate-aware gate can
//     see it.
//
// Dart target: `lib/src/monaco/editor_view/semi_code_editor.dart`
// (`_isSuggestTriggerChar`).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

/// The host-supplied URI the candidate scores `pattern`/`globPattern` filters
/// against (`MonacoEditorController.documentUri`, the port's `model.uri`).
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

void _input(WidgetTester tester, String text, {int? caret}) {
  tester.testTextInput.updateEditingValue(
    TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: caret ?? text.length),
      composing: TextRange.empty,
    ),
  );
}

Finder get _suggestWidget =>
    find.byKey(const ValueKey<String>('monaco-suggest'));

class _Provider
    implements CompletionProvider, CompletionTriggerCharacterProvider {
  _Provider(this.label, {this.triggerCharacters = const <String>{}});

  final String label;

  @override
  final Set<String> triggerCharacters;

  int calls = 0;

  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    calls++;
    return CompletionList(
      items: <CompletionItem>[CompletionItem(label: label)],
    );
  }
}

/// Mounts a `SemiCodeEditor` whose completion registry holds the plain
/// language-id [answerer] and, when given, the path-scoped [trigger] provider,
/// on a controller that carries a host `documentUri`.
Future<
  ({MonacoEditorController controller, _Provider answerer, _Provider? trigger})
>
_mount(
  WidgetTester tester, {
  required _Provider answerer,
  _Provider? trigger,
}) async {
  final CompletionService service = CompletionService();
  service.registry.register(
    selector: const LanguageSelector.language('plaintext'),
    provider: answerer,
  );
  final _Provider? pathScoped = trigger;
  if (pathScoped != null) {
    service.registry.register(
      selector: const LanguageSelector.globPattern('**/main.dart'),
      provider: pathScoped,
    );
  }
  final MonacoEditorController controller = MonacoEditorController(
    text: '',
    languageId: 'plaintext',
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
  return (controller: controller, answerer: answerer, trigger: trigger);
}

/// Types `.` and lets the debounced suggest request land.
Future<void> _typeTriggerChar(WidgetTester tester) async {
  _input(tester, '.', caret: 1);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pump();
}

void main() {
  testWidgets(
    'regression: a plain language-id provider still answers the production '
    'suggest path',
    (WidgetTester tester) async {
      final ({
        MonacoEditorController controller,
        _Provider answerer,
        _Provider? trigger,
      })
      mounted = await _mount(
        tester,
        answerer: _Provider('alpha', triggerCharacters: const <String>{'.'}),
      );

      await _typeTriggerChar(tester);

      expect(
        mounted.answerer.calls,
        greaterThan(0),
        reason:
            'the language-id path must keep running after the switch to '
            'the candidate API',
      );
      expect(_suggestWidget, findsOneWidget);
      expect(find.text('alpha'), findsOneWidget);
    },
  );

  testWidgets(
    'a path-scoped provider contributes its trigger character once the '
    'candidate carries documentUri (upstream `completionProvider.all(model)`)',
    (WidgetTester tester) async {
      final ({
        MonacoEditorController controller,
        _Provider answerer,
        _Provider? trigger,
      })
      mounted = await _mount(
        tester,
        answerer: _Provider('alpha'),
        trigger: _Provider('member', triggerCharacters: const <String>{'.'}),
      );
      expect(
        mounted.controller.documentUri,
        _documentUri,
        reason: 'the candidate URI comes from the host documentUri',
      );

      await _typeTriggerChar(tester);

      expect(
        mounted.answerer.calls,
        greaterThan(0),
        reason:
            'only the path-scoped provider declares `.` as a trigger '
            'character; the language-id-only `providersFor` never matched its '
            'glob selector, so no trigger-character request was issued at all',
      );
      expect(_suggestWidget, findsOneWidget);
      expect(find.text('alpha'), findsOneWidget);
    },
  );
}
