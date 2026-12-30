// Candidate-driven provider selection on the signature-help production paths.
//
// Upstream: VS Code `bfbf12b35b9`
//  * `src/vs/editor/contrib/parameterHints/browser/provideSignatureHelp.ts:32`
//    — `const supports = registry.ordered(model);` then the loop asks each
//    support until one returns a result (errors isolated with
//    `onUnexpectedExternalError`).
//  * `src/vs/editor/contrib/parameterHints/browser/parameterHintsModel.ts:261`
//    — `for (const support of this.providers.ordered(model))` builds the
//    trigger / retrigger character sets (`:250-275`), and `:116` gates the
//    model on `this.providers.has(model)`.
//  * `languageFeatureRegistry.ts:92-94` (`has`), `:104-120` (`all`),
//    `:134-136` (`ordered`), `:171-203` (`_updateScores` with
//    `shouldSynchronizeModel(model)`), `:210-232` (`_compareByScoreAndTime`).
//  * `languageSelector.ts:66-68` (sync gate), `:78-86` (`scheme`),
//    `:108-126` (glob / `IRelativePattern`).
//
// Before this change `SignatureHelpService.provideSignatureHelp` selected
// with `registry.providersFor(controller.languageId)` and the trigger /
// retrigger sets with `registry.providersFor(languageId)`: neither scores a
// selector, so a glob / relative-pattern / scheme filter is invisible and the
// 50 MB synchronization gate never applies. The provide-walk tests marked
// "RED-before" fail on that baseline; the new candidate trigger-character API
// is covered by `signature_help_trigger_candidate_test.dart`, and its
// production wiring in `semi_code_editor.dart` is proven RED-without-hunk by
// `test/monaco/editor_view/signature_trigger_candidate_widget_test.dart`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/signature_help.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

const String _matchingUri = 'file:///work/lib/main.dart';
const String _documentUri = 'file:///work/main.dart';

SignatureHelp _help(String label) => SignatureHelp(
  signatures: <SignatureInformation>[
    SignatureInformation(label: '$label(int a)'),
  ],
);

class _Sig implements SignatureHelpProvider, SignatureHelpTriggerProvider {
  _Sig(this.name, {this.order});

  final String name;
  final List<String>? order;
  int calls = 0;

  @override
  List<String> get signatureHelpTriggerCharacters => const <String>['('];

  @override
  List<String> get signatureHelpRetriggerCharacters => const <String>[','];

  @override
  Future<SignatureHelp?> provideSignatureHelp(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    calls++;
    order?.add(name);
    return _help(name);
  }
}

MonacoEditorController _controller({String? documentUri}) =>
    MonacoEditorController(
      text: 'foo bar\nbaz qux',
      languageId: 'plaintext',
      documentUri: documentUri,
    );

Future<SignatureHelp?> _provide(
  SignatureHelpService service,
  MonacoEditorController controller,
) => service.provideSignatureHelp(
  controller: controller,
  position: const Position(1, 2),
);

void main() {
  group('glob / relative-pattern / scheme selectors score on the provide walk', () {
    test(
      'a glob-scoped provider answers when it matches the document URI',
      () async {
        // RED-before: `providersFor(languageId)` never selects a glob filter
        // (`matches` returns false for a `globPattern` with no language).
        final _Sig glob = _Sig('glob');
        final SignatureHelpService service = SignatureHelpService();
        service.registry.register(
          selector: const LanguageSelector.globPattern('**/main.dart'),
          provider: glob,
        );
        final MonacoEditorController controller = _controller(
          documentUri: _matchingUri,
        );
        final SignatureHelp? help = await _provide(service, controller);
        expect(glob.calls, 1);
        expect(help, isNotNull);
        controller.dispose();
      },
    );

    test(
      'a glob-scoped provider is not asked for a non-matching URI',
      () async {
        final _Sig glob = _Sig('glob');
        final SignatureHelpService service = SignatureHelpService();
        service.registry.register(
          selector: const LanguageSelector.globPattern('**/main.dart'),
          provider: glob,
        );
        final MonacoEditorController controller = _controller(
          documentUri: 'file:///work/test/other.dart',
        );
        expect(await _provide(service, controller), isNull);
        expect(glob.calls, 0);
        controller.dispose();
      },
    );

    test(
      'a relative-pattern provider answers only for its base directory',
      () async {
        final _Sig matching = _Sig('matching');
        final _Sig other = _Sig('other');
        final SignatureHelpService service = SignatureHelpService();
        service.registry.register(
          selector: LanguageSelector.relativePattern(
            base: '/work/lib',
            pattern: '*.dart',
          ),
          provider: matching,
        );
        service.registry.register(
          selector: LanguageSelector.relativePattern(
            base: '/work/test',
            pattern: '*.dart',
          ),
          provider: other,
        );
        final MonacoEditorController controller = _controller(
          documentUri: _matchingUri,
        );
        final SignatureHelp? help = await _provide(service, controller);
        expect(matching.calls, 1);
        expect(other.calls, 0);
        expect(help!.signatures.single.label, 'matching(int a)');
        controller.dispose();
      },
    );

    test(
      'a scheme filter that does not match the document is not asked',
      () async {
        // RED-before: the language-id-only `matches` reads only the `language`
        // field, so the wrong-scheme provider (registered later, hence first
        // on the legacy later-registration-first tie) still answered first.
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
        final SignatureHelp? help = await _provide(service, controller);
        expect(wrong.calls, 0, reason: 'scheme mismatch must score 0');
        expect(right.calls, 1);
        expect(help!.signatures.single.label, 'right(int a)');
        controller.dispose();
      },
    );

    test(
      'a scheme-only registration is selected by the candidate URI',
      () async {
        // RED-before: a filter with no `language` has nothing for `matches(id)`
        // to compare, so the legacy path dropped it entirely.
        final _Sig schemeOnly = _Sig('scheme-only');
        final SignatureHelpService service = SignatureHelpService();
        service.registry.register(
          selector: const LanguageSelector.filter(scheme: 'file'),
          provider: schemeOnly,
        );
        final MonacoEditorController controller = _controller(
          documentUri: _matchingUri,
        );
        final SignatureHelp? help = await _provide(service, controller);
        expect(schemeOnly.calls, 1);
        expect(help!.signatures.single.label, 'scheme-only(int a)');
        controller.dispose();
      },
    );
  });

  group('an unsynchronized model drops ordinary signature providers', () {
    test('provide walk (SignatureHelpService.provideSignatureHelp)', () async {
      // hasAccessToAllModels registered first: the legacy
      // later-registration-first tie asks the ordinary provider first, the
      // candidate path drops it on the oversized model instead.
      final _Sig allModels = _Sig('all-models');
      final _Sig ordinary = _Sig('ordinary');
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
      final Document tooLarge = Document.create('a' * (kModelSyncLimit + 1));
      final MonacoEditorController big = MonacoEditorController(
        model: tooLarge,
        languageId: 'plaintext',
        documentUri: _documentUri,
      );
      final SignatureHelp? bigHelp = await _provide(service, big);
      expect(
        ordinary.calls,
        0,
        reason: 'languageSelector.ts:66-68: score 0 without synchronization',
      );
      expect(
        allModels.calls,
        1,
        reason: 'hasAccessToAllModels escapes the gate',
      );
      expect(bigHelp!.signatures.single.label, 'all-models(int a)');
      big.dispose();
      tooLarge.dispose();

      // Control: the same registry on a small model asks the ordinary
      // provider, so the drop above is the size gate alone.
      final Document small = Document.create('ab');
      final MonacoEditorController normal = MonacoEditorController(
        model: small,
        languageId: 'plaintext',
        documentUri: _documentUri,
      );
      await _provide(service, normal);
      expect(ordinary.calls, 1, reason: 'control: an ordinary model is synced');
      normal.dispose();
      small.dispose();
    });
  });

  group('the first candidate-ordered provider wins', () {
    test('the exact language filter is asked before the wildcard', () async {
      // Registered exact-first: the legacy `providersFor` order is
      // later-registration-first on equal priorities (wildcard first), the
      // candidate order scores exact 10 before wildcard 5
      // (`languageSelector.ts:45-60`); the first non-null result wins
      // (`provideSignatureHelp.ts:34-42`).
      final List<String> order = <String>[];
      final _Sig exact = _Sig('exact', order: order);
      final _Sig wildcard = _Sig('wildcard', order: order);
      final SignatureHelpService service = SignatureHelpService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: exact,
      );
      service.registry.register(
        selector: const LanguageSelector.language('*'),
        provider: wildcard,
      );
      final MonacoEditorController controller = _controller(
        documentUri: _matchingUri,
      );
      final SignatureHelp? help = await _provide(service, controller);
      expect(order, <String>['exact']);
      expect(
        wildcard.calls,
        0,
        reason: 'the first result wins, so the walk stops',
      );
      expect(help!.signatures.single.label, 'exact(int a)');
      controller.dispose();
    });
  });

  group('the legacy trigger-character API is unchanged', () {
    test('triggerCharactersFor(languageId) still walks providersFor', () {
      final _Sig plain = _Sig('plain');
      final _Sig other = _Sig('other');
      final SignatureHelpService service = SignatureHelpService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: plain,
      );
      service.registry.register(
        selector: const LanguageSelector.language('json'),
        provider: other,
      );
      expect(service.triggerCharactersFor('plaintext'), <String>{'('});
      expect(service.retriggerCharactersFor('plaintext'), <String>{'(', ','});
      expect(service.triggerCharactersFor('json'), <String>{'('});
      expect(service.triggerCharactersFor('unknown'), isEmpty);
      expect(
        service.registry.providersFor('plaintext'),
        <SignatureHelpProvider>[plain],
      );
      expect(service.registry.hasProvidersFor('plaintext'), isTrue);
      expect(service.registry.hasProvidersFor('rust'), isFalse);
    });
  });

  group('plain-language registrations keep working', () {
    test('a plain language provider answers without a documentUri', () async {
      final _Sig plain = _Sig('plain');
      final SignatureHelpService service = SignatureHelpService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: plain,
      );
      final MonacoEditorController controller = _controller();
      final SignatureHelp? help = await _provide(service, controller);
      expect(plain.calls, 1);
      expect(help!.signatures.single.label, 'plain(int a)');
      controller.dispose();
    });
  });
}
