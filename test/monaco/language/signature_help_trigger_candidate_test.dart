// Candidate-scored trigger / retrigger character sets on the signature-help
// production path.
//
// Upstream: VS Code `bfbf12b35b9`
//  * `src/vs/editor/contrib/parameterHints/browser/parameterHintsModel.ts:261`
//    — `for (const support of this.providers.ordered(model))` builds
//    `triggerChars` / `retriggerChars` (`:250-275`: every trigger character
//    is also a retrigger character); `:116` gates the model on
//    `this.providers.has(model)`.
//  * `languageFeatureRegistry.ts:92-94` (`has`), `:134-136` (`ordered`),
//    `:171-203` (`_updateScores` with `shouldSynchronizeModel(model)`).
//  * `languageSelector.ts:66-68` (sync gate), `:78-86` (`scheme`),
//    :108-126 (glob / `IRelativePattern`).
//
// The port gained `triggerCharactersForCandidate` /
// `retriggerCharactersForCandidate` alongside the legacy language-id-only
// `triggerCharactersFor` / `retriggerCharactersFor` (kept unchanged for
// existing callers and tests), because the production gate
// (`semi_code_editor.dart` `_scheduleSignatureHelp`) must score its
// selectors the way `providers.ordered(model)` does. These tests exercise the
// new API, so they cannot run before the conversion; the behavioural
// RED-without-hunk proof for the production wiring is
// `test/monaco/editor_view/signature_trigger_candidate_widget_test.dart`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/signature_help.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

const String _matchingUri = 'file:///work/lib/main.dart';

class _Sig implements SignatureHelpProvider, SignatureHelpTriggerProvider {
  _Sig(this.name, {this.trigger = '('});

  final String name;

  /// Distinct trigger character per provider so a selection change is
  /// observable in the produced set.
  final String trigger;
  int calls = 0;

  @override
  List<String> get signatureHelpTriggerCharacters => <String>[trigger];

  @override
  List<String> get signatureHelpRetriggerCharacters => const <String>[','];

  @override
  Future<SignatureHelp?> provideSignatureHelp(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    calls++;
    return SignatureHelp(
      signatures: <SignatureInformation>[
        SignatureInformation(label: '$name(int a)'),
      ],
    );
  }
}

MonacoEditorController _controller({String? documentUri}) =>
    MonacoEditorController(
      text: 'foo bar\nbaz qux',
      languageId: 'plaintext',
      documentUri: documentUri,
    );

void main() {
  group('trigger / retrigger character sets score selectors', () {
    test('a matching glob provider contributes its trigger characters', () {
      // `parameterHintsModel.ts:261` builds the sets from
      // `providers.ordered(model)`; the candidate API is the port's scoring
      // counterpart.
      final _Sig glob = _Sig('glob');
      final SignatureHelpService service = SignatureHelpService();
      service.registry.register(
        selector: const LanguageSelector.globPattern('**/main.dart'),
        provider: glob,
      );
      final MonacoEditorController controller = _controller(
        documentUri: _matchingUri,
      );
      expect(
        service.triggerCharactersForCandidate(
          controller.languageFeatureCandidate,
        ),
        <String>{'('},
      );
      expect(
        service.retriggerCharactersForCandidate(
          controller.languageFeatureCandidate,
        ),
        <String>{'(', ','},
      );
      // The legacy language-id-only API cannot see the glob registration.
      expect(service.triggerCharactersFor('plaintext'), isEmpty);
      controller.dispose();
    });

    test('a non-matching glob provider contributes nothing', () {
      final _Sig glob = _Sig('glob');
      final SignatureHelpService service = SignatureHelpService();
      service.registry.register(
        selector: const LanguageSelector.globPattern('**/main.dart'),
        provider: glob,
      );
      final MonacoEditorController controller = _controller(
        documentUri: 'file:///work/test/other.dart',
      );
      expect(
        service.triggerCharactersForCandidate(
          controller.languageFeatureCandidate,
        ),
        isEmpty,
      );
      expect(
        service.retriggerCharactersForCandidate(
          controller.languageFeatureCandidate,
        ),
        isEmpty,
      );
      controller.dispose();
    });

    test('a scheme-mismatched provider contributes nothing', () {
      final _Sig right = _Sig('right');
      final _Sig wrong = _Sig('wrong');
      final SignatureHelpService service = SignatureHelpService();
      service.registry.register(
        selector: const LanguageSelector.filter(
          language: 'plaintext',
          scheme: 'file',
        ),
        provider: right,
      );
      service.registry.register(
        selector: const LanguageSelector.filter(
          language: 'plaintext',
          scheme: 'untitled',
        ),
        provider: wrong,
      );
      final MonacoEditorController controller = _controller(
        documentUri: _matchingUri,
      );
      expect(
        service.triggerCharactersForCandidate(
          controller.languageFeatureCandidate,
        ),
        <String>{'('},
        reason: 'only the file-scheme provider scores > 0',
      );
      expect(
        service.retriggerCharactersForCandidate(
          controller.languageFeatureCandidate,
        ),
        <String>{'(', ','},
      );
      controller.dispose();
    });

    test('an unsynchronized model drops the ordinary provider set', () {
      final _Sig allModels = _Sig('all-models', trigger: '(');
      final _Sig ordinary = _Sig('ordinary', trigger: '#');
      final SignatureHelpService service = SignatureHelpService();
      service.registry.register(
        selector: const LanguageSelector.language(
          'plaintext',
          hasAccessToAllModels: true,
        ),
        provider: allModels,
      );
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: ordinary,
      );
      final String bigUri = 'file:///work/big.dart';
      // The candidate is built the way the production controller builds it
      // (`MonacoEditorController.languageFeatureCandidate`), from the model's
      // buffer length; here the oversized model is modelled directly on the
      // candidate so the 50 MB gate (`languageSelector.ts:66-68`) applies.
      final LanguageFeatureCandidate big = LanguageFeatureCandidate.forDocument(
        languageId: 'plaintext',
        documentUri: bigUri,
        modelValueLength: kModelSyncLimit + 1,
      );
      expect(service.triggerCharactersForCandidate(big), <String>{
        '(',
      }, reason: 'hasAccessToAllModels escapes the gate');
      expect(service.retriggerCharactersForCandidate(big), <String>{'(', ','});
      final LanguageFeatureCandidate normal =
          LanguageFeatureCandidate.forDocument(
            languageId: 'plaintext',
            documentUri: bigUri,
            modelValueLength: 10,
          );
      expect(service.triggerCharactersForCandidate(normal), <String>{
        '(',
        '#',
      }, reason: 'control: an ordinary model is synced');
      expect(service.triggerCharactersFor('plaintext'), <String>{
        '(',
        '#',
      }, reason: 'legacy language-id-only API unchanged');
    });
  });
}
