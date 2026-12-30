// The signature trigger gate in `semi_code_editor.dart` must score its
// selectors like upstream's `providers.ordered(model)`.
//
// Upstream: VS Code `bfbf12b35b9`
//  * `src/vs/editor/contrib/parameterHints/browser/parameterHintsModel.ts:261`
//    — `for (const support of this.providers.ordered(model))` builds
//    `triggerChars` / `retriggerChars` (`:250-275`): the strict
//    trigger-on-type gate is fed by the *scored* provider list, so a glob /
//    relative-pattern / `scheme` selector decides whether a character
//    triggers and which characters are ignored (`:116` gates the model on
//    `providers.has(model)`).
//  * `provideSignatureHelp.ts:32` — the query itself walks
//    `registry.ordered(model)`.
//  * `languageFeatureRegistry.ts:134-136,171-203` (`ordered` /
//    `_updateScores`), `languageSelector.ts:66-68,78-86,108-126` (sync /
//    scheme / pattern scoring).
//
// Before this change `_scheduleSignatureHelp` built both sets with the
// language-id-only `triggerCharactersFor(languageId)` /
// `retriggerCharactersFor(languageId)`: a glob-scoped provider was invisible
// (the gate fell back to trigger-on-any-character) and a scheme-mismatched
// provider widened the set. Both tests are RED without the
// `semi_code_editor.dart` hunk.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/signature_help.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

import 'upstream_feature_support.dart';

const ValueKey<String> _overlayKey = ValueKey<String>('monaco-signature-help');
const String _matchingUri = 'file:///work/main.dart';

SignatureHelp _help(String label) => SignatureHelp(
  signatures: <SignatureInformation>[
    SignatureInformation(label: '$label(int a)'),
  ],
);

class _Sig
    implements
        SignatureHelpProvider,
        SignatureHelpContextProvider,
        SignatureHelpTriggerProvider {
  _Sig(this.name, {this.trigger = '('});

  final String name;
  final String trigger;
  final List<SignatureHelpContext> contexts = <SignatureHelpContext>[];

  @override
  List<String> get signatureHelpTriggerCharacters => <String>[trigger];

  @override
  List<String> get signatureHelpRetriggerCharacters => const <String>[','];

  @override
  Future<SignatureHelp?> provideSignatureHelp(
    Document model,
    Position position,
    CancellationToken token,
  ) => throw StateError('context provider expected');

  @override
  Future<SignatureHelp?> provideSignatureHelpWithContext(
    Document model,
    Position position,
    SignatureHelpContext context,
    CancellationToken token,
  ) async {
    contexts.add(context);
    return _help(name);
  }
}

Future<MonacoEditorController> _pump(
  WidgetTester tester, {
  required SignatureHelpService service,
  String documentUri = _matchingUri,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: '',
    documentUri: documentUri,
    options: MonacoEditorOptions(),
  );
  addTearDown(controller.dispose);
  final FocusNode focus = FocusNode();
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    featureHost(
      Column(
        children: <Widget>[
          Expanded(
            child: SemiCodeEditor(
              controller: controller,
              focusNode: focus,
              signatureHelpService: service,
            ),
          ),
        ],
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  return controller;
}

Future<void> _waitSignature(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 150));
  await tester.pump();
}

void main() {
  testWidgets('a glob-scoped provider makes the trigger gate strict', (
    WidgetTester tester,
  ) async {
    // RED-before (without the semi hunk): the legacy language-id gate
    // cannot see the glob registration, so the gate is *not* strict and
    // every typed character triggers a query — upstream would only trigger
    // on '(' once `providers.ordered(model)` scores the glob selector
    // (`parameterHintsModel.ts:261`).
    final _Sig glob = _Sig('glob');
    final SignatureHelpService service = SignatureHelpService();
    service.registry.register(
      selector: const LanguageSelector.globPattern('**/main.dart'),
      provider: glob,
    );
    await _pump(tester, service: service);

    typeText(tester, 'a', caret: 1);
    await tester.pump();
    await _waitSignature(tester);
    expect(
      find.byKey(_overlayKey),
      findsNothing,
      reason: "'a' is not a trigger character once the gate is strict",
    );
    expect(
      glob.contexts,
      isEmpty,
      reason: 'no query may be sent for a non-trigger character',
    );

    typeText(tester, 'a(', caret: 2);
    await tester.pump();
    await _waitSignature(tester);
    expect(find.byKey(_overlayKey), findsOneWidget);
    expect(glob.contexts, hasLength(1));
    expect(
      glob.contexts.single.triggerKind,
      SignatureHelpTriggerKind.triggerCharacter,
    );
    expect(glob.contexts.single.triggerCharacter, '(');
  });

  testWidgets('a scheme-mismatched provider cannot widen the trigger gate', (
    WidgetTester tester,
  ) async {
    // RED-before (without the semi hunk): the legacy gate matches on the
    // language id alone, so the untitled-scheme provider contributes its
    // '#' trigger and a query is sent — upstream scores its `scheme` filter
    // against `model.uri` (`languageSelector.ts:78-86`) and drops it from
    // `providers.ordered(model)` (`parameterHintsModel.ts:261`).
    final _Sig plain = _Sig('plain');
    final _Sig wrong = _Sig('wrong', trigger: '#');
    final SignatureHelpService service = SignatureHelpService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: plain,
    );
    service.registry.register(
      selector: const LanguageSelector.filter(
        language: 'plaintext',
        scheme: 'untitled',
      ),
      provider: wrong,
    );
    await _pump(tester, service: service);

    typeText(tester, 'a#', caret: 2);
    await tester.pump();
    await _waitSignature(tester);
    expect(
      find.byKey(_overlayKey),
      findsNothing,
      reason: 'the # trigger belongs to a provider the candidate excludes',
    );
    expect(wrong.contexts, isEmpty);

    typeText(tester, 'a#(', caret: 3);
    await tester.pump();
    await _waitSignature(tester);
    expect(find.byKey(_overlayKey), findsOneWidget);
    expect(plain.contexts, hasLength(1));
    expect(wrong.contexts, isEmpty);
  });
}
