// Upstream-derived tests for the standalone language-argument mapping gaps
// left after wave120's `createModel` language inference (MON-CORE-01).
//
// References (VS Code HEAD bfbf12b35b9 = 1.148.0):
//   * `src/vs/editor/standalone/browser/standaloneEditor.ts:240-244`
//     `setModelLanguage(model, mimeTypeOrLanguageId)`:
//     `languageId = languageService.getLanguageIdByMimeType(mimeTypeOrLanguageId)
//     || mimeTypeOrLanguageId || PLAINTEXT_LANGUAGE_ID;`
//     then `model.setLanguage(languageService.createById(languageId))`.
//   * `src/vs/editor/standalone/browser/standaloneEditor.ts:224-235`
//     `createModel`: `getLanguageIdByMimeType(language) || language`.
//   * `src/vs/editor/standalone/browser/standaloneCodeEditor.ts:473-481`
//     `createEditor` (no `options.model`): the language of the model it owns is
//     `languageService.getLanguageIdByMimeType(options.language)
//     || options.language || PLAINTEXT_LANGUAGE_ID`; attaching an existing
//     model keeps that model's language.
//   * `src/vs/editor/standalone/browser/standaloneCodeEditor.ts:600-616`
//     `createTextModel`: explicit language -> `languageService.createById`.
//   * `src/vs/editor/common/services/languageService.ts:104-131`
//     `createById` -> `_createAndGetLanguageIdentifier`: unknown or missing id
//     falls back to `PLAINTEXT_LANGUAGE_ID`.
//   * `src/vs/editor/common/services/languagesRegistry.ts:351-360`
//     `getLanguageIdByMimeType`: exact, case-sensitive mime map lookup built
//     from the language contributions (see the wave120 registry tests in
//     `create_model_language_inference_upstream_test.dart`).
//
// Audit correction recorded with this wave: the wave120 notes also listed
// "colorize/tokenize mime mapping" as a gap, but upstream does NOT map mime
// types at those two public entry points:
//   * `standaloneEditor.ts:353-357` `colorize(text, languageId, options)` passes
//     `languageId` straight to `Colorizer.colorize`.
//   * `standalone/browser/colorizer.ts:52-73` `Colorizer.colorize` only checks
//     `languageService.isRegisteredLanguageId(languageId)` and
//     `TokenizationRegistry.getOrCreate(languageId)`; a mime type is
//     unregistered and takes `_fakeColorize` (the port's null-tokenization
//     fallback).
//   * `colorizer.ts:34-39` `getLanguageIdByMimeType(mimeType) || mimeType` is
//     only in `Colorizer.colorizeElement`, which reads `options.mimeType` /
//     the DOM `lang`/`data-lang` attributes and is DOM-only (the port's
//     `Monaco.colorizeElement()` throws UnsupportedError).
//   * `standaloneEditor.ts:386-390` `tokenize(text, languageId)` calls
//     `TokenizationRegistry.getOrCreate(languageId)` and
//     `getSafeTokenizationSupport(languageId)` (`standaloneEditor.ts:372-380`),
//     with no `getLanguageIdByMimeType` lookup, so a mime type gets the null
//     tokenization fallback there as well.
// The regression tests at the bottom pin that unregistered-mime fallback, so
// the port matches upstream instead of adding a new deviation.
//
// Port deviation pinned below (shared with wave120 `createModel`, where an
// explicit unknown language id is kept verbatim, e.g. `dart`, instead of
// upstream `createById`'s plaintext fallback): `setModelLanguage` and an
// explicit `createEditor(languageId:)` keep a non-empty value that is neither
// a contributed mime type nor a registered language id verbatim, so custom
// tokenizer languages keep working across the standalone facade. An empty
// argument still selects `plaintext`, and a model attached to `createEditor`
// without an explicit `languageId` keeps its own language (existing tests
// depend on the custom `dart` id surviving that path).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/standalone/monaco.dart';

void main() {
  // Mime types contributed by the built-in language metadata registry and the
  // language ids they select (upstream `getLanguageIdByMimeType`).
  const Map<String, String> mimeToId = <String, String>{
    'application/json': 'json',
    'text/css': 'css',
    'text/typescript': 'typescript',
    'text/html': 'html',
    'text/javascript': 'javascript',
  };

  late Monaco monaco;
  int nextModel = 0;

  setUp(() {
    monaco = Monaco();
    nextModel = 0;
  });

  tearDown(() => monaco.dispose());

  MonacoModel modelWith({String languageId = 'plaintext', String text = ''}) =>
      monaco.createModel(
        id: 'file:///model-${nextModel++}.txt',
        text: text,
        languageId: languageId,
      );

  group('MonacoLanguageRegistry.resolveLanguageIdOrMimeType', () {
    test('maps contributed mime types to their language ids', () {
      for (final MapEntry<String, String> entry in mimeToId.entries) {
        expect(
          monaco.languages.resolveLanguageIdOrMimeType(entry.key),
          entry.value,
          reason: entry.key,
        );
      }
      expect(
        monaco.languages.resolveLanguageIdOrMimeType(
          'application/manifest+json',
        ),
        'json',
      );
      expect(
        monaco.languages.resolveLanguageIdOrMimeType('text/x-jshtm'),
        'html',
      );
      expect(monaco.languages.resolveLanguageIdOrMimeType('text'), 'plaintext');
      // Exact, case-sensitive lookup (`languagesRegistry.ts:351-360`).
      expect(
        monaco.languages.resolveLanguageIdOrMimeType('TEXT/CSS'),
        'TEXT/CSS',
      );
    });

    test('returns explicit language ids unchanged', () {
      for (final String id in <String>[
        'json',
        'jsonc',
        'javascript',
        'typescript',
        'css',
        'html',
        'plaintext',
        'dart',
      ]) {
        expect(
          monaco.languages.resolveLanguageIdOrMimeType(id),
          id,
          reason: id,
        );
      }
    });

    test(
      'null/empty return null; unknown mime/id stay verbatim (deviation)',
      () {
        expect(monaco.languages.resolveLanguageIdOrMimeType(null), isNull);
        expect(monaco.languages.resolveLanguageIdOrMimeType(''), isNull);
        // Port deviation: upstream createById would turn these into plaintext.
        expect(
          monaco.languages.resolveLanguageIdOrMimeType('application/x-unknown'),
          'application/x-unknown',
        );
        expect(monaco.languages.resolveLanguageIdOrMimeType('dart'), 'dart');
      },
    );
  });

  group('Monaco.setModelLanguage mime mapping', () {
    test('maps mime types to ids and fires model language events', () {
      final MonacoModel model = modelWith();
      final List<(MonacoModel, String)> changes = <(MonacoModel, String)>[];
      final MonacoSubscription subscription = monaco.onDidChangeModelLanguage
          .listen(changes.add);
      addTearDown(subscription.dispose);

      int expectedEvents = 0;
      for (final MapEntry<String, String> entry in mimeToId.entries) {
        monaco.setModelLanguage(model, entry.key);
        expect(model.languageId, entry.value, reason: entry.key);
        expectedEvents++;
        expect(changes, hasLength(expectedEvents));
        expect(changes.last, (model, entry.value));
      }
    });

    test('accepts explicit language ids unchanged', () {
      final MonacoModel model = modelWith();
      final List<String> changes = <String>[];
      final MonacoSubscription subscription = monaco.onDidChangeModelLanguage
          .listen(((MonacoModel, String) change) => changes.add(change.$2));
      addTearDown(subscription.dispose);

      monaco.setModelLanguage(model, 'jsonc');
      expect(model.languageId, 'jsonc');
      monaco.setModelLanguage(model, 'typescript');
      expect(model.languageId, 'typescript');
      monaco.setModelLanguage(model, 'plaintext');
      expect(model.languageId, 'plaintext');
      expect(changes, <String>['jsonc', 'typescript', 'plaintext']);
    });

    test('a mime type resolving to the current language is a no-op', () {
      final MonacoModel model = modelWith(languageId: 'json');
      final List<(MonacoModel, String)> changes = <(MonacoModel, String)>[];
      final MonacoSubscription subscription = monaco.onDidChangeModelLanguage
          .listen(changes.add);
      addTearDown(subscription.dispose);

      // `application/json` maps to `json`, so `ITextModel.setLanguage` sees a
      // same-language write: no event (`standaloneEditor.ts:240-244`).
      monaco.setModelLanguage(model, 'application/json');
      expect(model.languageId, 'json');
      expect(changes, isEmpty);
      monaco.setModelLanguage(model, 'json');
      expect(changes, isEmpty);
    });

    test(
      'empty maps to plaintext; unknown mime/id stay verbatim (deviation)',
      () {
        final MonacoModel model = modelWith(languageId: 'json');
        monaco.setModelLanguage(model, '');
        expect(model.languageId, 'plaintext');

        // Port deviation: upstream createById would select plaintext; the port
        // keeps the explicit custom id so custom languages keep working.
        monaco.setModelLanguage(model, 'application/x-not-a-mime');
        expect(model.languageId, 'application/x-not-a-mime');
        monaco.setModelLanguage(model, 'dart');
        expect(model.languageId, 'dart');
      },
    );

    test('propagates the mapped language to editors attached to the model', () {
      final MonacoModel model = modelWith(languageId: 'dart');
      final MonacoEditorController controller = monaco.createEditor(
        model: model.document,
      );
      expect(controller.languageId, 'dart');

      monaco.setModelLanguage(model, 'text/css');
      expect(model.languageId, 'css');
      expect(controller.languageId, 'css');
    });

    test('MonacoEditorAPI.setModelLanguage delegates through the mapping', () {
      final MonacoEditorAPI api = monaco.createMonacoEditorAPI();
      final MonacoModel model = api.createModel(
        id: 'file:///api.json',
        text: '{}',
        languageId: 'plaintext',
      );
      api.setModelLanguage(model, 'application/json');
      expect(model.languageId, 'json');
    });

    test(
      'MonacoModelService.setModelLanguage keeps the raw value (layering)',
      () {
        final MonacoModelService service = MonacoModelService();
        addTearDown(service.dispose);
        final MonacoModel model = service.createModel(
          id: 'file:///service.txt',
          languageId: 'plaintext',
        );
        // The service receives an already-selected language id, like upstream
        // `model.setLanguage(languageService.createById(...))`; only the
        // standalone `Monaco` facade performs the mime lookup.
        service.setModelLanguage(model, 'application/json');
        expect(model.languageId, 'application/json');
      },
    );
  });

  group('Monaco.createEditor languageId mime mapping', () {
    test('maps mime types to language ids for a new editor model', () {
      for (final MapEntry<String, String> entry in mimeToId.entries) {
        final MonacoEditorController controller = monaco.createEditor(
          text: 'x',
          languageId: entry.key,
        );
        expect(controller.languageId, entry.value, reason: entry.key);
      }
    });

    test('accepts explicit language ids unchanged', () {
      for (final String id in <String>[
        'json',
        'jsonc',
        'javascript',
        'typescript',
        'css',
        'html',
        'plaintext',
      ]) {
        expect(
          monaco.createEditor(text: 'x', languageId: id).languageId,
          id,
          reason: id,
        );
      }
    });

    test('keeps explicit custom ids verbatim (port deviation)', () {
      expect(
        monaco.createEditor(text: 'x', languageId: 'dart').languageId,
        'dart',
      );
      expect(
        monaco
            .createEditor(text: 'x', languageId: 'application/x-unknown')
            .languageId,
        'application/x-unknown',
      );
    });

    test('omitted or empty language with no model selects plaintext', () {
      expect(monaco.createEditor(text: 'x').languageId, 'plaintext');
      expect(
        monaco.createEditor(text: 'x', languageId: '').languageId,
        'plaintext',
      );
    });

    test('attaching a model keeps its language when languageId is omitted', () {
      final MonacoModel custom = monaco.createModel(
        id: 'file:///a.dart',
        text: 'void main() {}',
        languageId: 'dart',
      );
      expect(monaco.createEditor(model: custom.document).languageId, 'dart');

      final MonacoModel mapped = monaco.createModel(
        id: 'file:///a.json',
        text: '{}',
        languageId: 'application/json',
      );
      expect(mapped.languageId, 'json');
      expect(monaco.createEditor(model: mapped.document).languageId, 'json');
    });

    test('an explicit mime languageId wins over the attached model', () {
      final MonacoModel model = monaco.createModel(
        id: 'file:///b.dart',
        text: 'x',
        languageId: 'dart',
      );
      final MonacoEditorController controller = monaco.createEditor(
        model: model.document,
        languageId: 'application/json',
      );
      expect(controller.languageId, 'json');
      expect(model.languageId, 'dart');
    });

    test('MonacoEditorAPI.create delegates through the mapping', () {
      final MonacoEditorAPI api = monaco.createMonacoEditorAPI();
      expect(
        api.create(text: 'x', languageId: 'text/javascript').languageId,
        'javascript',
      );
    });
  });

  group('colorize/tokenize are not mime-mapped (upstream behavior)', () {
    test('tokenize/tokenizeResult treat mime types as unregistered -> null tokenization', () {
      for (final String mime in mimeToId.keys) {
        final MonacoTokenizationResult result = monaco.tokenizeResult(
          'const x = 1;',
          languageId: mime,
        );
        expect(result.languageId, mime);
        expect(
          result.source,
          MonacoTokenizationSource.nullTokenization,
          reason: mime,
        );
        expect(result.usedFallback, isTrue);
        expect(result.tokens, hasLength(1));
        expect(result.tokens.single.isFallback, isTrue);
        expect(result.tokens.single.type, 'text');
        expect(result.tokens.single.text, 'const x = 1;');

        final List<MonacoToken> tokens = monaco.tokenize(
          'const x = 1;',
          languageId: mime,
        );
        expect(tokens, hasLength(1));
        expect(tokens.single.isFallback, isTrue);
      }

      // The same text with the resolved language id uses the real tokenizer.
      final MonacoTokenizationResult explicit = monaco.tokenizeResult(
        'const x = 1;',
        languageId: 'javascript',
      );
      expect(explicit.source, MonacoTokenizationSource.languageTokenizer);
      expect(
        explicit.tokens.any((MonacoToken t) => t.type == 'keyword'),
        isTrue,
      );
    });

    test('colorize treats mime types as unregistered (upstream _fakeColorize '
        'mtk1 spans)', () {
      // An unregistered language is upstream `Colorizer._fakeColorize`
      // (`colorizer.ts:111-167`): default metadata renders as `mtk1` (verified
      // with the `monaco-editor` 0.57 Node oracle), not a port fallback marker.
      expect(
        monaco.colorize('const x = 1;', languageId: 'text/javascript'),
        '<span class="mtk1">const x = 1;</span>',
      );
      expect(
        monaco.colorize('const x = 1;', languageId: 'application/json'),
        '<span class="mtk1">const x = 1;</span>',
      );
      expect(
        monaco.colorize('{"a": 1}', languageId: 'application/json'),
        '<span class="mtk1">{&quot;a&quot;: 1}</span>',
      );
      expect(
        monaco.colorize('{"a": 1}', languageId: 'text/css'),
        '<span class="mtk1">{&quot;a&quot;: 1}</span>',
      );

      // Explicit ids keep the real encoded colorizer output: `vs` renders
      // the TypeScript keyword `const` as `mtk6` and JSON keys as `mtk20`.
      final String javascript = monaco.colorize(
        'const x = 1;',
        languageId: 'javascript',
      );
      expect(javascript, contains('<span class="mtk6">const</span>'));
      expect(javascript, isNot(contains('mtk1">const')));
      expect(
        monaco.colorize('{"a": 1}', languageId: 'json'),
        contains('<span class="mtk20">&quot;a&quot;</span>'),
      );
    });
  });
}
