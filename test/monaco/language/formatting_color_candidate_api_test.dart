// Candidate-parameter surface of the formatting services — MON-F-52 residual.
//
// These two cases drive the *candidate* the production lookups receive rather
// than a `MonacoEditorController`, because the port's controller always
// measures a real buffer (it can never report an unsynchronized model) and
// `formatActions.ts:79` reads `providers[0]` without a controller in the
// standalone editor. They therefore pin the additive
// `documentFormattersFor(..., candidate:)` / `triggerCharactersFor(...,
// candidate:)` parameters; the production rewiring itself is covered by
// `formatting_color_candidate_wiring_test.dart`.
//
// Upstream evidence:
//  * `languageSelector.ts:66-68` — `!candidateIsSynchronized &&
//    !hasAccessToAllModels` -> 0, so `ordered(model)` / `all(model)` never
//    list the provider for a too-large model;
//  * `contrib/format/browser/formatActions.ts:79` —
//    `const [support] = …onTypeFormattingEditProvider.ordered(model)`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/on_type_formatting.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

class _Formatter implements DocumentFormattingProvider {
  @override
  Future<List<MonacoTextEdit>?> provideDocumentFormattingEdits(
    Document model,
    CancellationToken token,
  ) async => <MonacoTextEdit>[
    MonacoTextEdit(range: Range(1, 1, 1, 4), newText: 'plain'),
  ];
}

class _OnTypeProvider implements OnTypeFormattingEditProvider {
  @override
  List<String> get autoFormatTriggerCharacters => <String>[';', '}'];

  @override
  Future<List<MonacoTextEdit>?> provideOnTypeFormattingEdits(
    Document model,
    Position position,
    String ch,
    MonacoFormattingOptions options,
    CancellationToken token,
  ) async => <MonacoTextEdit>[
    MonacoTextEdit(range: Range(1, 1, 1, 4), newText: 'ontype'),
  ];
}

void main() {
  test('an unsynchronized model drops a plain-language formatter', () async {
    // `languageSelector.ts:66-68`: `!candidateIsSynchronized &&
    // !hasAccessToAllModels` -> 0, so `ordered(model)` / `all(model)` never
    // list the provider. The port's controller always measures a real buffer,
    // so the gating is driven through the candidate the production lookup
    // receives (`documentFormattersFor(..., candidate:)`).
    final DocumentFormattingService service = DocumentFormattingService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _Formatter(),
    );
    final DocumentFormattingService allModels = DocumentFormattingService();
    allModels.registry.register(
      selector: const LanguageSelector.language(
        'dart',
        hasAccessToAllModels: true,
      ),
      provider: _Formatter(),
    );

    LanguageFeatureCandidate unsynchronized(String languageId) =>
        LanguageFeatureCandidate(
          languageId: languageId,
          uri: Uri.parse('file:///work/main.dart'),
          isSynchronized: false,
        );

    expect(
      service.documentFormattersFor('dart', candidate: unsynchronized('dart')),
      isEmpty,
      reason: 'a too-large model scores 0 for a plain filter',
    );
    expect(
      allModels.documentFormattersFor(
        'dart',
        candidate: unsynchronized('dart'),
      ),
      hasLength(1),
      reason:
          '`hasAccessToAllModels` opts a filter out of the synchronization '
          'gate (`languageSelector.ts:66-68`)',
    );
    // The legacy language-id-only walk is unchanged for existing callers.
    expect(service.documentFormattersFor('dart'), hasLength(1));
  });

  test('triggerCharactersFor reads providers[0] of the candidate walk', () async {
    // `formatActions.ts:79`: `const [support] =
    // onTypeFormattingEditProvider.ordered(model)`.
    final OnTypeFormattingService service = OnTypeFormattingService();
    service.registry.register(
      selector: const LanguageSelector.filter(scheme: 'file'),
      provider: _OnTypeProvider(),
    );
    final LanguageFeatureCandidate candidate = LanguageFeatureCandidate(
      languageId: 'dart',
      uri: Uri.parse('file:///work/main.dart'),
    );
    expect(
      service.triggerCharactersFor('dart', candidate: candidate),
      <String>[';', '}'],
    );
    expect(
      service.triggerCharactersFor('dart'),
      isEmpty,
      reason:
          'the legacy language-id-only walk cannot see a filter with no '
          '`language` — existing callers keep their behaviour',
    );
    expect(
      service.triggerCharactersFor(
        'dart',
        candidate: LanguageFeatureCandidate(
          languageId: 'dart',
          uri: Uri.parse('untitled:Untitled-1'),
        ),
      ),
      isEmpty,
    );
  });
}
