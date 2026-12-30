// `InlayHintService.listenForChanges` selects the providers it watches with
// the candidate, mirroring `InlayHintsController._update`.
//
// Upstream: VS Code `bfbf12b35b9`
//  * `src/vs/editor/contrib/inlayHints/browser/inlayHintsController.ts:189` —
//    `if (!model || !this._languageFeaturesService.inlayHintsProvider.has(model))
//    return;` runs *before* the session subscriptions;
//  * `:250-260` — `if (typeof provider.onDidChangeInlayHints === 'function' &&
//    !watchedProviders.has(provider)) { store.add(provider.onDidChangeInlayHints
//    (…)) }`, so only the providers the gate let through are watched;
//  * `:161` — `inlayHintsProvider.onDidChange(() => this._update())` is
//    registered independently of that gate, which is why the port still
//    establishes its registry-level subscription when the gate says no.
//
// Before wave179 the port selected with `registry.providersFor(languageId)`,
// which cannot see a `pattern` / `globPattern` / `scheme` constraint, so a
// non-matching provider's change event still woke the scheduler.
//
// These tests exercise the optional [InlayHintService.listenForChanges]
// `candidate:` parameter, so they cannot compile against the pre-wave
// baseline (they are compile-RED there); the selection tests that do not need
// the new API live in `inlay_hint_candidate_selector_test.dart`.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/inlay_hint.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const String _matchingUri = 'file:///work/lib/main.dart';

class _ChangingProvider implements InlayHintProvider, InlayHintChangeProvider {
  _ChangingProvider(this.name);

  final String name;
  final StreamController<void> _changes = StreamController<void>.broadcast();

  @override
  Future<List<MonacoInlayHint>?> provideInlayHints(
    Document model,
    Range range,
    CancellationToken token,
  ) async => <MonacoInlayHint>[
    MonacoInlayHint(position: const Position(1, 1), label: name),
  ];

  @override
  Stream<void> get onDidChangeInlayHints => _changes.stream;

  void fire() => _changes.add(null);
}

void main() {
  group('listenForChanges watches only the candidate-matched providers', () {
    test(
      'a non-matching provider change event never reaches the listener',
      () async {
        // RED-before: `listenForChanges(languageId)` selected by language id
        // alone, so the glob provider was watched and its event woke the
        // scheduler even though upstream's `_update` gate (`:189`) would
        // never have let it through (`:250-260`).
        final _ChangingProvider glob = _ChangingProvider('glob');
        final _ChangingProvider language = _ChangingProvider('language');
        final InlayHintService service = InlayHintService();
        service.registry.register(
          selector: const LanguageSelector.globPattern('**/main.dart'),
          provider: glob,
        );
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: language,
        );
        int wakes = 0;
        final MonacoDisposable stop = service.listenForChanges(
          languageId: 'dart',
          candidate: LanguageFeatureCandidate.forDocument(
            languageId: 'dart',
            documentUri: 'file:///work/lib/other.txt',
          ),
          listener: () => wakes++,
        );
        glob.fire();
        await Future<void>.delayed(Duration.zero);
        expect(wakes, 0, reason: 'the glob provider does not match the URI');
        language.fire();
        await Future<void>.delayed(Duration.zero);
        expect(wakes, 1, reason: 'the language provider does match');
        stop();
        language.fire();
        await Future<void>.delayed(Duration.zero);
        expect(wakes, 1, reason: 'the subscription is disposed');
      },
    );

    test(
      'omitting the candidate keeps the legacy language-id-only selection',
      () async {
        final _ChangingProvider language = _ChangingProvider('language');
        final InlayHintService service = InlayHintService();
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: language,
        );
        int wakes = 0;
        final MonacoDisposable stop = service.listenForChanges(
          languageId: 'dart',
          listener: () => wakes++,
        );
        language.fire();
        await Future<void>.delayed(Duration.zero);
        expect(wakes, 1);
        stop();
      },
    );

    test('the editor passes its own candidate so only matched providers are '
        'watched', () async {
      final _ChangingProvider glob = _ChangingProvider('glob');
      final _ChangingProvider language = _ChangingProvider('language');
      final InlayHintService service = InlayHintService();
      service.registry.register(
        selector: const LanguageSelector.globPattern('**/main.dart'),
        provider: glob,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: language,
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a\nb\n',
        languageId: 'dart',
        documentUri: _matchingUri,
      );
      addTearDown(controller.dispose);
      int wakes = 0;
      final MonacoDisposable stop = service.listenForChanges(
        languageId: 'dart',
        candidate: controller.languageFeatureCandidate,
        listener: () => wakes++,
      );
      glob.fire();
      await Future<void>.delayed(Duration.zero);
      expect(wakes, 1, reason: 'the URI matches this document');
      stop();
    });
  });
}
