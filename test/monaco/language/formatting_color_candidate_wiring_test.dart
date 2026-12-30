// Candidate-scored provider lookups for the formatting (document / range /
// onType) and color production services — MON-F-52 residual.
//
// Upstream evidence (VS Code `src/vs/editor/`):
//  * `contrib/format/browser/format.ts:44`
//      `documentFormattingEditProvider.ordered(model)`
//  * `contrib/format/browser/format.ts:53`
//      `documentRangeFormattingEditProvider.ordered(model)`
//  * `contrib/format/browser/format.ts:393`
//      `languageFeaturesService.documentRangeFormattingEditProvider.ordered(model)`
//  * `contrib/format/browser/format.ts:448`
//      `languageFeaturesService.onTypeFormattingEditProvider.ordered(model)`
//  * `contrib/format/browser/formatActions.ts:79`
//      `const [support] = …onTypeFormattingEditProvider.ordered(model)`
//  * `contrib/colorPicker/browser/color.ts:80`
//      `const documentColorProviders = colorProviderRegistry.ordered(model)`
//      (inside `_findColorData`, reached from `getColors`, `color.ts:19-25`)
//  * `contrib/colorPicker/browser/colorDetector.ts:136`
//      `if (!model || …colorProvider.has(model))`
//
// `ordered(model)` / `has(model)` are candidate-scored
// (`languageFeatureRegistry.ts:104-120,171-203`), so a registration whose
// `scheme` / `pattern` / `globPattern` / synchronization constraint matches
// (or fails) the model is selected (or dropped) even when its language id
// says otherwise. The language-id-only `providersFor(languageId)` cannot see
// any of that.
//
// The `'*'` cases pin the `color.dart` fallback registration: upstream
// registers the default provider with the string `'*'`
// (`colorProvider.register('*', new DefaultDocumentColorProvider(...))`), the
// same registration `textualHighlightProvider.ts:86` uses. The port used
// `LanguageSelector.pattern(RegExp('.*'))`, which matched the legacy
// language-id-only `matches` but scored 0 on the candidate path whenever the
// port had no `documentUri` for the document (a `pattern` filter scores
// against the candidate fs path, `languageSelector.ts:108-126`), dropping the
// default provider from `ordered(model)`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/color.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/on_type_formatting.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

final List<MonacoColorInformation> _colors = <MonacoColorInformation>[
  MonacoColorInformation(range: Range(1, 1, 1, 4), color: MonacoColor(0xFFFF0000)),
];

class _Formatter implements DocumentFormattingProvider {
  _Formatter(this.label);

  final String label;

  @override
  String toString() => label;

  @override
  Future<List<MonacoTextEdit>?> provideDocumentFormattingEdits(
    Document model,
    CancellationToken token,
  ) async => <MonacoTextEdit>[
    MonacoTextEdit(range: Range(1, 1, 1, 4), newText: label),
  ];
}

class _RangeFormatter implements DocumentRangeFormattingProvider {
  _RangeFormatter(this.label);

  final String label;

  @override
  String toString() => label;

  @override
  Future<List<MonacoTextEdit>?> provideDocumentRangeFormattingEdits(
    Document model,
    Range range,
    CancellationToken token,
  ) async => <MonacoTextEdit>[
    MonacoTextEdit(range: Range(1, 1, 1, 4), newText: label),
  ];
}

class _OnTypeProvider implements OnTypeFormattingEditProvider {
  _OnTypeProvider(this.label);

  final String label;

  @override
  String toString() => label;

  @override
  List<String> get autoFormatTriggerCharacters => const <String>[';'];

  @override
  Future<List<MonacoTextEdit>?> provideOnTypeFormattingEdits(
    Document model,
    Position position,
    String ch,
    MonacoFormattingOptions options,
    CancellationToken token,
  ) async => <MonacoTextEdit>[
    MonacoTextEdit(range: Range(1, 1, 1, 4), newText: label),
  ];
}

class _ColorProvider implements DocumentColorProvider {
  _ColorProvider(this.label);

  final String label;

  @override
  String toString() => label;

  @override
  Future<List<MonacoColorInformation>?> provideDocumentColors(
    Document model,
    CancellationToken token,
  ) async => _colors;
}

MonacoEditorController _controller({
  String text = 'foo',
  String languageId = 'dart',
  String? documentUri,
}) => MonacoEditorController(
  text: text,
  languageId: languageId,
  documentUri: documentUri,
);

void main() {
  group('document formatting candidate path (format.ts:44,53)', () {
    test('a scheme-scoped formatter is selected through provideFormatting', () async {
      final DocumentFormattingService service = DocumentFormattingService();
      service.registry.register(
        selector: const LanguageSelector.filter(scheme: 'file'),
        provider: _Formatter('scheme'),
      );
      final MonacoEditorController controller = _controller(
        documentUri: 'file:///work/main.dart',
      );
      final List<MonacoTextEdit>? edits = await service.provideFormatting(
        controller: controller,
      );
      expect(edits, isNotNull);
      expect(edits!.single.newText, 'scheme');
      controller.dispose();
    });

    test('a scheme mismatch leaves no formatter (complementary exclusion)', () async {
      final DocumentFormattingService service = DocumentFormattingService();
      service.registry.register(
        selector: const LanguageSelector.filter(scheme: 'file'),
        provider: _Formatter('scheme'),
      );
      final MonacoEditorController controller = _controller(
        documentUri: 'untitled:Untitled-1',
      );
      expect(
        await service.provideFormatting(controller: controller),
        isNull,
        reason:
            '`ordered(model)` scores `{scheme:"file"}` 0 against an `untitled:` '
            'URI (languageSelector.ts:78-86), so the provider must not run',
      );
      controller.dispose();
    });

    test('a globPattern formatter matches the document fs path', () async {
      final DocumentFormattingService dartGlobs = DocumentFormattingService();
      dartGlobs.registry.register(
        selector: const LanguageSelector.globPattern('**/*.dart'),
        provider: _Formatter('glob'),
      );
      final MonacoEditorController dart = _controller(
        documentUri: 'file:///work/main.dart',
      );
      expect(
        (await dartGlobs.provideFormatting(controller: dart))!.single.newText,
        'glob',
      );
      dart.dispose();

      final DocumentFormattingService jsGlobs = DocumentFormattingService();
      jsGlobs.registry.register(
        selector: const LanguageSelector.globPattern('**/*.js'),
        provider: _Formatter('glob'),
      );
      final MonacoEditorController js = _controller(
        documentUri: 'file:///work/main.dart',
      );
      expect(
        await jsGlobs.provideFormatting(controller: js),
        isNull,
        reason:
            'a `pattern` filter zeroes the whole filter score when the path '
            'does not match (`languageSelector.ts:124`)',
      );
      js.dispose();
    });

    test('a relativePattern formatter matches the document fs path', () async {
      final DocumentFormattingService service = DocumentFormattingService();
      service.registry.register(
        selector: LanguageSelector.relativePattern(
          base: Uri.parse('file:///work'),
          pattern: '**/*.dart',
        ),
        provider: _Formatter('relative'),
      );
      final MonacoEditorController match = _controller(
        documentUri: 'file:///work/lib/main.dart',
      );
      expect(
        (await service.provideFormatting(controller: match))!.single.newText,
        'relative',
      );
      match.dispose();

      final MonacoEditorController miss = _controller(
        documentUri: 'file:///elsewhere/main.dart',
      );
      expect(await service.provideFormatting(controller: miss), isNull);
      miss.dispose();
    });

    test('ordering is score then registration order, as ordered(model)', () async {
      final DocumentFormattingService service = DocumentFormattingService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _Formatter('plain-first'),
      );
      service.registry.register(
        selector: const LanguageSelector.language('*'),
        provider: _Formatter('wildcard'),
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _Formatter('plain-second'),
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _Formatter('lsp-p100'),
        priority: 100,
      );
      final MonacoEditorController controller = _controller(
        documentUri: 'file:///work/main.dart',
      );
      final LanguageFeatureCandidate candidate =
          controller.languageFeatureCandidate;

      expect(
        <String>[
          for (final DocumentFormattingProvider provider
              in service.registry.providersForCandidate(candidate))
            '$provider',
        ],
        <String>[
          // 100 (explicit legacy priority) > 10 (exact language match) —
          // twice, later registration first — then the `'*'` wildcard at 5.
          'lsp-p100',
          'plain-second',
          'plain-first',
          'wildcard',
        ],
      );

      // Production `provideFormatting` hands that same ordered list to
      // `FormattingConflicts.select` (upstream `FormattingConflicts.select`,
      // `format.ts`).
      List<String>? handedOver;
      final MonacoDisposable disposeSelector = FormattingConflicts
          .setFormatterSelector((
            List<Object> formatters,
            Document document,
            FormattingMode mode,
            FormattingKind kind,
          ) async {
            handedOver = <String>[
              for (final Object f in formatters) '$f',
            ];
            return null;
          });
      addTearDown(disposeSelector);
      expect(
        await service.provideFormatting(controller: controller),
        isNull,
        reason: 'the recording selector cancels',
      );
      expect(handedOver, <String>[
        'lsp-p100',
        'plain-second',
        'plain-first',
        'wildcard',
      ]);
      controller.dispose();
    });

    test('a plain language-id formatter still formats without a documentUri', () async {
      final DocumentFormattingService service = DocumentFormattingService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _Formatter('plain'),
      );
      final MonacoEditorController controller = _controller();
      expect(
        (await service.provideFormatting(controller: controller))!
            .single
            .newText,
        'plain',
      );
      controller.dispose();
    });
  });

  group('range formatting candidate path (format.ts:53,393)', () {
    test('a scheme-scoped range formatter is selected', () async {
      final DocumentRangeFormattingService service =
          DocumentRangeFormattingService();
      service.registry.register(
        selector: const LanguageSelector.filter(scheme: 'file'),
        provider: _RangeFormatter('scheme-range'),
      );
      final MonacoEditorController controller = _controller(
        documentUri: 'file:///work/main.dart',
      );
      final List<MonacoTextEdit>? edits = await service.provideFormatting(
        controller: controller,
        range: Range(1, 1, 1, 4),
      );
      expect(edits!.single.newText, 'scheme-range');

      final MonacoEditorController miss = _controller(
        documentUri: 'untitled:Untitled-1',
      );
      expect(
        await service.provideFormatting(
          controller: miss,
          range: Range(1, 1, 1, 4),
        ),
        isNull,
      );
      controller.dispose();
      miss.dispose();
    });

    test('range formatters become synthetic document formatters on the candidate path', () async {
      // `format.ts:53` walks `documentRangeFormattingEditProvider.ordered(model)`
      // inside `getRealAndSyntheticDocumentFormattersOrdered`, so a range
      // provider the language-id-only walk cannot see must still reach
      // `formatDocument`.
      final DocumentRangeFormattingService rangeService =
          DocumentRangeFormattingService();
      rangeService.registry.register(
        selector: const LanguageSelector.filter(scheme: 'file'),
        provider: _RangeFormatter('scheme-range'),
      );
      final DocumentFormattingService service = DocumentFormattingService(
        null,
        rangeService,
      );
      final MonacoEditorController controller = _controller(
        documentUri: 'file:///work/main.dart',
      );
      final List<MonacoTextEdit>? edits = await service.provideFormatting(
        controller: controller,
      );
      expect(edits!.single.newText, 'scheme-range');
      controller.dispose();
    });
  });

  group('onType formatting candidate path (format.ts:448, formatActions.ts:79)', () {
    test('a scheme-scoped onType formatter is selected', () async {
      final OnTypeFormattingService service = OnTypeFormattingService();
      service.registry.register(
        selector: const LanguageSelector.filter(scheme: 'file'),
        provider: _OnTypeProvider('scheme-ontype'),
      );
      final MonacoEditorController controller = _controller(
        documentUri: 'file:///work/main.dart',
      );
      final List<MonacoTextEdit>? edits = await service.provideFormatting(
        controller: controller,
        position: const Position(1, 4),
        ch: ';',
      );
      expect(edits!.single.newText, 'scheme-ontype');

      final MonacoEditorController miss = _controller(
        documentUri: 'untitled:Untitled-1',
      );
      expect(
        await service.provideFormatting(
          controller: miss,
          position: const Position(1, 4),
          ch: ';',
        ),
        isNull,
      );
      controller.dispose();
      miss.dispose();
    });

  });

  group('color candidate path (color.ts:80, colorDetector.ts:136)', () {
    test('a scheme-scoped color provider contributes colors', () async {
      final DocumentColorService service = DocumentColorService();
      service.registry.register(
        selector: const LanguageSelector.filter(scheme: 'file'),
        provider: _ColorProvider('scheme-color'),
      );
      final MonacoEditorController controller = _controller(
        documentUri: 'file:///work/main.dart',
      );
      expect(
        await service.provideColors(controller: controller),
        hasLength(1),
      );

      final MonacoEditorController miss = _controller(
        documentUri: 'untitled:Untitled-1',
      );
      expect(await service.provideColors(controller: miss), isEmpty);
      controller.dispose();
      miss.dispose();
    });

    test('the default provider is selected for every language without a documentUri', () async {
      // The `color.dart` `pattern('.*')` regression: with no `documentUri`
      // the candidate URI is null, a `pattern` filter scores against the
      // candidate fs path (`languageSelector.ts:108-126`) and returns 0, so
      // the default provider was dropped from `ordered(model)` entirely.
      // Upstream registers it with the string `'*'`, which scores 5 for any
      // candidate language (`languageSelector.ts:54-56`).
      for (final String languageId in <String>['dart', 'rust', 'plaintext']) {
        final DocumentColorService service = DocumentColorService();
        final MonacoDisposable disposeDefault =
            service.registerDefaultDocumentColorProvider();
        addTearDown(disposeDefault);
        final MonacoEditorController controller = _controller(
          text: '#ff0000',
          languageId: languageId,
        );
        expect(
          await service.provideColors(
            controller: controller,
            defaultColorDecorators: MonacoDefaultColorDecorators.always,
          ),
          hasLength(1),
          reason: "the `'*'` default provider must score for `$languageId` "
              'even though the port has no documentUri',
        );
        expect(
          service.registry.providersForCandidate(
            LanguageFeatureCandidate(languageId: languageId),
          ),
          hasLength(1),
        );
        // Legacy language-id-only walk unchanged.
        expect(service.registry.providersFor(languageId), hasLength(1));
        controller.dispose();
      }
    });

    test("a '*'-registered provider matches every language under the candidate path", () async {
      final DocumentColorService service = DocumentColorService();
      service.registry.register(
        selector: const LanguageSelector.language('*'),
        provider: _ColorProvider('wildcard'),
      );
      for (final String languageId in <String>['dart', 'rust', 'plaintext']) {
        for (final Uri? uri in <Uri?>[null, Uri.parse('file:///work/a.txt')]) {
          final LanguageFeatureCandidate candidate = LanguageFeatureCandidate(
            languageId: languageId,
            uri: uri,
          );
          expect(
            service.registry.providersForCandidate(candidate),
            hasLength(1),
            reason: "a `'*'` registration must match `$languageId` with "
                'documentUri=${uri ?? 'null'}',
          );
          // The wave178 `LanguageSelector.matches` wildcard semantics.
          expect(service.registry.hasProvidersFor(languageId), isTrue);
        }
      }
      expect(
        await service.provideColors(
          controller: _controller(languageId: 'rust'),
          defaultColorDecorators: MonacoDefaultColorDecorators.always,
        ),
        hasLength(1),
      );
    });

    test('ordering keeps the default provider last (reversed _findColorData loop)', () async {
      final DocumentColorService service = DocumentColorService();
      final MonacoDisposable disposeDefault =
          service.registerDefaultDocumentColorProvider();
      addTearDown(disposeDefault);
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _ColorProvider('language'),
      );
      final LanguageFeatureCandidate candidate = LanguageFeatureCandidate(
        languageId: 'dart',
        uri: Uri.parse('file:///work/main.dart'),
      );
      expect(
        service.registry
            .orderedEntriesForCandidate(candidate)
            .map((LanguageFeatureEntry<DocumentColorProvider> e) => e.score),
        <int?>[
          10, // exact language match
          -1, // the default provider's "fallback last" priority
        ],
        reason:
            'the reversed `ordered(model)` loop (color.ts:80-83) must reach '
            'the default provider last',
      );

      // Plain-language regression: an exact match still wins over `'*'`.
      final DocumentColorService plain = DocumentColorService();
      plain.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _ColorProvider('language'),
      );
      plain.registry.register(
        selector: const LanguageSelector.language('*'),
        provider: _ColorProvider('wildcard'),
      );
      expect(
        <String>[
          for (final DocumentColorProvider provider
              in plain.registry.providersForCandidate(candidate))
            '$provider',
        ],
        <String>['language', 'wildcard'],
      );
    });
  });
}
