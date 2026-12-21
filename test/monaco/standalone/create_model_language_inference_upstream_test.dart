// Upstream-derived tests for the MON-CORE-01 gap `createModel 从 mimeType/URI
// 推断语言`: before wave120 `Monaco.createModel` defaulted `languageId` to
// `'plaintext'`, with no upstream `getLanguageIdByMimeType(language) ||
// language` mapping and no `createByFilepathOrFirstLine(uri, firstLine)`
// language selection.
//
// References (VS Code HEAD bfbf12b35b9 = 1.148.0):
//   * `src/vs/editor/standalone/browser/standaloneEditor.ts:224-235`
//     `createModel(value, language?, uri?)`: resolves
//     `languageService.getLanguageIdByMimeType(language) || language`, then
//     calls `createTextModel(...)`.
//   * `src/vs/editor/standalone/browser/standaloneCodeEditor.ts:600-616`
//     `createTextModel`: when `languageId` is falsy, takes the value up to
//     the first `\n` as `firstLine` and uses
//     `languageService.createByFilepathOrFirstLine(uri || null, firstLine)`;
//     otherwise `languageService.createById(languageId)`.
//   * `src/vs/editor/common/services/languageService.ts:95-130`
//     `getLanguageIdByMimeType`, `createById` / `createByFilepathOrFirstLine`
//     (unknown → `PLAINTEXT_LANGUAGE_ID`), and
//     `guessLanguageIdByFilepathOrFirstLine`.
//   * `src/vs/editor/common/services/languagesRegistry.ts:176-236,351-384`
//     merge by id, synthetic `text/x-<id>` mime, name/mime maps, `firstLine`
//     regex `^` anchoring, `getLanguageIdByMimeType` exact lookup.
//   * `src/vs/editor/common/services/languagesAssociations.ts:81-270`
//     path derivation per URI scheme, filename > filenamePattern > longest
//     extension, reverse registration order, first line only after path
//     lookup and only when a path exists, BOM stripping, firstline `^`
//     anchoring.
//   * `src/vs/editor/common/languages/modesRegistry.ts:54-63` (`plaintext`
//     with `.txt` and `text`).
//   * Contributions: the port's existing JSON/JSONC/CSS/HTML metadata
//     (`languages/*/*_language_metadata.dart`, themselves sourced from Monaco
//     0.57 `languages/.../register.ts` + VS Code extension `package.json`),
//     VS Code `extensions/typescript-basics/package.json` (json/jsonc
//     filenames/patterns, `.tsbuildinfo`, typescript `.cts`/`.mts` + first
//     line, `.tsbuildinfo`), VS Code
//     `extensions/javascript/package.json` (`.pac`, node first line,
//     `jakefile`), and Monaco `languages/definitions/javascript/register.ts`
//     / `typescript/register.ts` (`.jsx`/`.tsx`, `text/javascript`,
//     `text/typescript`).
//
// Port deviations that are pinned below:
//   * an explicit unknown language id is kept verbatim (e.g. `dart`) instead
//     of upstream's plaintext fallback, so custom tokenizer languages work;
//   * `.tsx` → `typescript` / `.jsx` → `javascript` follow Monaco's
//     definitions (VS Code HEAD has typescriptreact/javascriptreact ids that
//     the port does not implement).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/standalone/monaco.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

void main() {
  late Monaco monaco;
  int nextModel = 0;

  setUp(() {
    monaco = Monaco();
    nextModel = 0;
  });

  tearDown(() => monaco.dispose());

  MonacoModel create({
    String? uri,
    String? languageId,
    String text = '',
    Document? document,
  }) {
    return monaco.createModel(
      id: uri ?? 'file:///model-${nextModel++}',
      text: text,
      languageId: languageId,
      document: document,
    );
  }

  String languageOf({String? uri, String? languageId, String text = ''}) {
    // Dispose the model right away so tests can reuse the same URI with a
    // different explicit language (ModelService rejects duplicate URIs).
    final MonacoModel model = create(
      uri: uri,
      languageId: languageId,
      text: text,
    );
    final String resolved = model.languageId;
    model.dispose();
    return resolved;
  }

  group('built-in language metadata registry', () {
    test('registers exactly the built-in languages in metadata order', () {
      expect(monaco.languages.getRegisteredLanguageIds(), <String>[
        'plaintext',
        'json',
        'jsonc',
        'javascript',
        'typescript',
        'css',
        'html',
      ]);
      expect(
        builtinLanguageMetadata.map((MonacoLanguageMetadata m) => m.id).toSet(),
        <String>{
          'plaintext',
          'json',
          'jsonc',
          'javascript',
          'typescript',
          'css',
          'html',
        },
      );
      for (final String id in monaco.languages.getRegisteredLanguageIds()) {
        expect(monaco.languages.isRegisteredLanguageId(id), isTrue);
      }
      expect(monaco.languages.isRegisteredLanguageId('dart'), isFalse);
      expect(monaco.languages.isRegisteredLanguageId(null), isFalse);
    });

    test('mime types map to language ids (exact, case-sensitive)', () {
      expect(
        monaco.languages.getLanguageIdByMimeType('application/json'),
        'json',
      );
      expect(
        monaco.languages.getLanguageIdByMimeType('application/manifest+json'),
        'json',
      );
      expect(monaco.languages.getLanguageIdByMimeType('text/css'), 'css');
      expect(monaco.languages.getLanguageIdByMimeType('text/html'), 'html');
      expect(monaco.languages.getLanguageIdByMimeType('text/x-jshtm'), 'html');
      expect(monaco.languages.getLanguageIdByMimeType('text/template'), 'html');
      expect(
        monaco.languages.getLanguageIdByMimeType('text/ng-template'),
        'html',
      );
      expect(
        monaco.languages.getLanguageIdByMimeType('text/javascript'),
        'javascript',
      );
      expect(
        monaco.languages.getLanguageIdByMimeType('text/typescript'),
        'typescript',
      );
      expect(monaco.languages.getLanguageIdByMimeType('text'), 'plaintext');
      // `languagesRegistry.ts:351-360`: no normalisation, exact key lookup.
      expect(monaco.languages.getLanguageIdByMimeType('TEXT/CSS'), isNull);
      expect(monaco.languages.getLanguageIdByMimeType('text/plain'), isNull);
      expect(monaco.languages.getLanguageIdByMimeType(null), isNull);
      expect(monaco.languages.getLanguageIdByMimeType(''), isNull);
    });

    test('languages without contributed mime types get text/x-<id>', () {
      // `languagesRegistry.ts:188-191`: the primary mime defaults to
      // `text/x-${langId}` and is registered in the mime map.
      expect(monaco.languages.getLanguageIdByMimeType('text/x-jsonc'), 'jsonc');
      expect(monaco.languages.getMimeType('jsonc'), 'text/x-jsonc');
      // Merging the typescript-basics `json` contribution (extensions only)
      // adds the synthetic `text/x-json` mime to the already-present JSON
      // mimes; the first/primary mime stays Monaco's `application/json`.
      expect(monaco.languages.getLanguageIdByMimeType('text/x-json'), 'json');
      expect(monaco.languages.getMimeType('json'), 'application/json');
      expect(monaco.languages.getMimeType('typescript'), 'text/typescript');
      expect(monaco.languages.getMimeType('plaintext'), 'text');
      expect(monaco.languages.getMimeType('html'), 'text/html');
      expect(monaco.languages.getMimeType('jsx'), isNull);
      expect(monaco.languages.getMimeType('unknown'), isNull);
    });

    test('exposes extension, filename and pattern metadata per language', () {
      expect(monaco.languages.getExtensions('javascript'), <String>[
        '.js',
        '.es6',
        '.jsx',
        '.mjs',
        '.cjs',
        '.pac',
      ]);
      expect(monaco.languages.getFilenames('javascript'), <String>['jakefile']);
      expect(monaco.languages.getExtensions('typescript'), <String>[
        '.ts',
        '.tsx',
        '.cts',
        '.mts',
      ]);
      expect(monaco.languages.getFilenames('json'), <String>[
        'composer.lock',
        '.watchmanconfig',
      ]);
      expect(
        monaco.languages.getExtensions('jsonc'),
        containsAll(<String>['.jsonc', '.eslintrc', '.babelrc']),
      );
      expect(
        monaco.languages.getFilenames('jsonc'),
        containsAll(<String>[
          'babel.config.json',
          'bun.lock',
          'typedoc.json',
          'tsconfig.json',
          'jsconfig.json',
        ]),
      );
      expect(
        monaco.languages.getFilenamePatterns('jsonc'),
        containsAll(<String>[
          '**/.github/hooks/*.json',
          'tsconfig.*.json',
          'jsconfig.*.json',
          'tsconfig-*.json',
          'jsconfig-*.json',
        ]),
      );
      expect(monaco.languages.getExtensions('json'), contains('.tsbuildinfo'));
      expect(monaco.languages.getExtensions('plaintext'), <String>['.txt']);
      expect(monaco.languages.getExtensions('css'), <String>['.css']);
      expect(
        monaco.languages.getExtensions('html'),
        containsAll(<String>['.html', '.htm', '.xhtml', '.jshtm']),
      );
      expect(monaco.languages.getExtensions('unknown'), isEmpty);
      expect(monaco.languages.getFilenames('unknown'), isEmpty);
      expect(monaco.languages.getFilenamePatterns('unknown'), isEmpty);
    });

    test('language names and aliases match upstream lowercased lookup', () {
      expect(monaco.languages.getLanguageIdByLanguageName('json'), 'json');
      expect(monaco.languages.getLanguageIdByLanguageName('JSON'), 'json');
      expect(
        monaco.languages.getLanguageIdByLanguageName('json with comments'),
        'jsonc',
      );
      expect(
        monaco.languages.getLanguageIdByLanguageName('Typescript'),
        'typescript',
      );
      expect(
        monaco.languages.getLanguageIdByLanguageName('plain text'),
        'plaintext',
      );
      expect(
        monaco.languages.getLanguageIdByLanguageName('JavaScript'),
        'javascript',
      );
      expect(
        monaco.languages.getLanguageIdByLanguageName('not-a-language'),
        isNull,
      );
      // `languagesRegistry.ts:259-262`: the first contributed alias names the
      // language; the id is the fallback when a contribution has no aliases.
      expect(monaco.languages.getLanguageName('json'), 'JSON');
      expect(monaco.languages.getLanguageName('jsonc'), 'JSON with Comments');
      expect(monaco.languages.getLanguageName('plaintext'), 'Plain Text');
      expect(monaco.languages.getLanguageName('unknown'), isNull);
    });
  });

  group('createModel explicit language', () {
    test('an explicit language id wins over URI/first-line inference', () {
      expect(languageOf(uri: 'file:///a.json', languageId: 'css'), 'css');
      expect(languageOf(uri: 'file:///a.ts', languageId: 'jsonc'), 'jsonc');
      expect(
        languageOf(uri: 'file:///a.ts', languageId: 'plaintext'),
        'plaintext',
      );
      expect(
        languageOf(
          uri: 'file:///repo/script',
          text: '#!/usr/bin/env node',
          languageId: 'plaintext',
        ),
        'plaintext',
      );
    });

    test('an explicit mime type is mapped to its language id and wins', () {
      expect(languageOf(uri: 'file:///a.ts', languageId: 'text/css'), 'css');
      expect(
        languageOf(uri: 'file:///a.ts', languageId: 'application/json'),
        'json',
      );
      expect(
        languageOf(uri: 'file:///a.css', languageId: 'text/javascript'),
        'javascript',
      );
      expect(
        languageOf(uri: 'file:///a.json', languageId: 'text/typescript'),
        'typescript',
      );
      expect(
        languageOf(uri: 'file:///a.json', languageId: 'text/html'),
        'html',
      );
      expect(
        languageOf(uri: 'file:///a.ts', languageId: 'text/x-jshtm'),
        'html',
      );
      expect(languageOf(uri: 'file:///a.ts', languageId: 'text'), 'plaintext');
      expect(
        languageOf(uri: 'file:///a.json', languageId: 'text/x-jsonc'),
        'jsonc',
      );
      expect(
        languageOf(
          uri: 'file:///a.json',
          languageId: 'application/manifest+json',
        ),
        'json',
      );
    });

    test(
      'port deviation: an explicit unknown language id is kept verbatim',
      () {
        // Upstream `createById` would resolve an unregistered id to plaintext
        // (`languageService.ts:119-130`); the port keeps it so custom tokenizer
        // languages (existing Dart API contract) continue to work.
        expect(languageOf(uri: 'file:///a.json', languageId: 'dart'), 'dart');
        expect(
          languageOf(uri: 'file:///a.ts', languageId: 'my-custom-language'),
          'my-custom-language',
        );
      },
    );

    test('an empty language string behaves like an omitted language', () {
      expect(languageOf(uri: 'file:///a.css', languageId: ''), 'css');
      expect(
        languageOf(
          uri: 'file:///repo/script',
          languageId: '',
          text: '#!/usr/bin/env node',
        ),
        'javascript',
      );
    });
  });

  group('createModel URI inference', () {
    test('infers from a URI extension, case-insensitively', () {
      const Map<String, String> cases = <String, String>{
        'file:///a.json': 'json',
        'file:///a.jsonc': 'jsonc',
        'file:///a.css': 'css',
        'file:///a.html': 'html',
        'file:///a.htm': 'html',
        'file:///a.xhtml': 'html',
        'file:///a.shtml': 'html',
        'file:///a.mdoc': 'html',
        'file:///a.jsp': 'html',
        'file:///a.asp': 'html',
        'file:///a.aspx': 'html',
        'file:///a.jshtm': 'html',
        'file:///a.ts': 'typescript',
        // Monaco's typescript definition keeps `.tsx` on `typescript`.
        'file:///a.tsx': 'typescript',
        'file:///a.cts': 'typescript',
        'file:///a.mts': 'typescript',
        'file:///a.js': 'javascript',
        'file:///a.es6': 'javascript',
        // Monaco's javascript definition keeps `.jsx` on `javascript`.
        'file:///a.jsx': 'javascript',
        'file:///a.mjs': 'javascript',
        'file:///a.cjs': 'javascript',
        'file:///a.pac': 'javascript',
        'file:///a.txt': 'plaintext',
        'file:///a.tsbuildinfo': 'json',
        'file:///a.js.map': 'json',
        'file:///a.ts.map': 'json',
        'file:///a.jsonld': 'json',
        'file:///a.webmanifest': 'json',
        'file:///a.ipynb': 'json',
        'file:///a.vuerc': 'json',
        'file:///a.toolset.jsonc': 'jsonc',
        'file:///a.JSON': 'json',
        'file:///a.Ts': 'typescript',
        'file:///a.CSS': 'css',
        'file:///a.TXT': 'plaintext',
        'file:///a.json5': 'plaintext',
        'file:///a.txt.bak': 'plaintext',
        'file:///a': 'plaintext',
      };
      cases.forEach((String uri, String expected) {
        expect(languageOf(uri: uri), expected, reason: uri);
      });
    });

    test('longest extension wins and shared extensions go to the later language', () {
      // json and jsonc share `.eslintrc`, `.jshintrc` and `.babelrc`; jsonc is
      // contributed after json, so upstream's reverse scan selects jsonc.
      expect(languageOf(uri: 'file:///repo/.eslintrc'), 'jsonc');
      expect(languageOf(uri: 'file:///repo/.jshintrc'), 'jsonc');
      expect(languageOf(uri: 'file:///repo/.babelrc'), 'jsonc');
      // Extensions only json contributes.
      expect(languageOf(uri: 'file:///repo/.jscsrc'), 'json');
      expect(languageOf(uri: 'file:///repo/.har'), 'json');
      // Longest extension match: jsonc's `.eslintrc.json` (13) beats `.json`.
      expect(languageOf(uri: 'file:///repo/a.eslintrc.json'), 'jsonc');
      // A jsonc-only extension still resolves to jsonc when a longer `.css`
      // suffix is not present.
      expect(languageOf(uri: 'file:///repo/a.eslintrc.css'), 'css');
    });

    test('infers from exact filenames and filename patterns', () {
      const Map<String, String> cases = <String, String>{
        'file:///repo/composer.lock': 'json',
        'file:///repo/COMPOSER.LOCK': 'json',
        'file:///repo/.watchmanconfig': 'json',
        'file:///repo/.babelrc.json': 'jsonc',
        'file:///repo/babel.config.json': 'jsonc',
        'file:///repo/bun.lock': 'jsonc',
        'file:///repo/.ember-cli': 'jsonc',
        'file:///repo/typedoc.json': 'jsonc',
        'file:///repo/jakefile': 'javascript',
        'file:///repo/Jakefile': 'javascript',
        // VS Code typescript-basics jsonc contribution: filenames beat the
        // plain `.json` extension.
        'file:///repo/tsconfig.json': 'jsonc',
        'file:///repo/jsconfig.json': 'jsonc',
        // ... and its filename patterns beat the plain `.json` extension.
        'file:///repo/tsconfig.app.json': 'jsonc',
        'file:///repo/jsconfig.test.json': 'jsonc',
        'file:///repo/tsconfig-build.json': 'jsonc',
        // The pattern is anchored: a `.json` file whose name merely contains
        // `tsconfig` still resolves through the extension.
        'file:///repo/foo.tsconfig.json': 'json',
        // JSONC's `**/.github/hooks/*.json` path pattern (it contains `/`, so
        // it is matched against the whole path, not the basename).
        'file:///repo/.github/hooks/pre-commit.json': 'jsonc',
        'file:///repo/nested/.github/hooks/check.json': 'jsonc',
        'file:///.github/hooks/root.json': 'jsonc',
        // `*` does not cross `/`, and other directories do not match.
        'file:///repo/.github/hooks/nested/check.json': 'json',
        'file:///repo/.github/other/check.json': 'json',
      };
      cases.forEach((String uri, String expected) {
        expect(languageOf(uri: uri), expected, reason: uri);
      });
    });

    test('derives the path from the URI like upstream getAssociations', () {
      // Query and fragment do not participate in matching.
      expect(languageOf(uri: 'file:///a.json?query=1#frag'), 'json');
      // Non-file schemes use the URI path (upstream default switch branch).
      expect(languageOf(uri: 'inmemory://model/1/foo.css'), 'css');
      expect(languageOf(uri: 'untitled:Untitled-1.ts'), 'typescript');
      // Percent-encoded paths are decoded before matching.
      expect(languageOf(uri: 'file:///my%20file.CSS'), 'css');
      expect(languageOf(uri: 'file:///C:/project/App.TSX'), 'typescript');
      // A relative id is a path; the query suffix is not part of it.
      expect(languageOf(uri: 'a/b/c.ts'), 'typescript');
      expect(
        languageOf(
          uri: 'file:///repo/script?name=a.css',
          text: '#!/usr/bin/env node',
        ),
        'javascript',
      );
      // data: URIs use the upstream `label:` metadata as their path.
      expect(
        languageOf(uri: 'data:text/plain;label:config.json;base64,e30='),
        'json',
      );
      expect(
        languageOf(uri: 'data:text/plain;label:notes.ts;base64,YQ=='),
        'typescript',
      );
      expect(languageOf(uri: 'data:text/plain;base64,YQ=='), 'plaintext');
      // vscode-notebook-cell has no path for language detection
      // (`languagesAssociations.ts:151-154`), so no extension matches.
      expect(
        languageOf(uri: 'vscode-notebook-cell:/repo/notebook.ipynb#cell-1.ts'),
        'plaintext',
      );
    });
  });

  group('createModel first-line inference', () {
    test('a node shebang selects javascript for an extension-less URI', () {
      expect(
        languageOf(
          uri: 'file:///repo/script',
          text: '#!/usr/bin/env node\nconsole.log(1);',
        ),
        'javascript',
      );
      expect(
        languageOf(uri: 'file:///repo/script', text: '#!/usr/bin/node'),
        'javascript',
      );
      // CRLF: the first line ends at `\n`, leaving the `\r` in firstLine,
      // which the unanchored-at-the-end regex still matches.
      expect(
        languageOf(
          uri: 'file:///repo/script',
          text: '#!/usr/bin/env node\r\nconsole.log(1);',
        ),
        'javascript',
      );
    });

    test('a leading UTF-8 BOM is stripped before first-line matching', () {
      expect(
        languageOf(
          uri: 'file:///repo/script',
          text: '\uFEFF#!/usr/bin/env node\nconsole.log(1);',
        ),
        'javascript',
      );
    });

    test('typescript shebangs (deno/bun/ts-node) select typescript', () {
      expect(
        languageOf(uri: 'file:///repo/script', text: '#!/usr/bin/env deno\n'),
        'typescript',
      );
      expect(
        languageOf(uri: 'file:///repo/script', text: '#!/usr/bin/env bun\n'),
        'typescript',
      );
      // Also matches javascript's `\bnode`; typescript is registered after
      // javascript, so upstream's reverse scan picks typescript.
      expect(
        languageOf(
          uri: 'file:///repo/script',
          text: '#!/usr/bin/env ts-node\n',
        ),
        'typescript',
      );
    });

    test('only the first line is inspected', () {
      expect(
        languageOf(
          uri: 'file:///repo/script',
          text: 'console.log(1);\n#!/usr/bin/env node',
        ),
        'plaintext',
      );
    });

    test('an unmatched shebang falls back to plaintext', () {
      expect(
        languageOf(
          uri: 'file:///repo/script',
          text: '#!/usr/bin/env python3\n',
        ),
        'plaintext',
      );
    });

    test('path associations win over the first line', () {
      expect(
        languageOf(uri: 'file:///repo/file.txt', text: '#!/usr/bin/env node'),
        'plaintext',
      );
      expect(
        languageOf(uri: 'file:///repo/file.js', text: '#!/usr/bin/env deno'),
        'javascript',
      );
      expect(
        languageOf(uri: 'file:///repo/app.ts', text: '#!/usr/bin/env node'),
        'typescript',
      );
    });

    test('a URI without a path never consults the first line', () {
      // Upstream `getAssociations` returns `unknown` as soon as the path is
      // empty (`languagesAssociations.ts:160-162`), before the first line is
      // considered.
      expect(languageOf(uri: '', text: '#!/usr/bin/env node'), 'plaintext');
      expect(
        languageOf(uri: 'untitled:', text: '#!/usr/bin/env node'),
        'plaintext',
      );
      expect(
        languageOf(
          uri: 'vscode-notebook-cell:/repo/notebook.ipynb#cell',
          text: '#!/usr/bin/env node',
        ),
        'plaintext',
      );
    });

    test('the first line comes from the Document when one is passed', () {
      final Document document = Document.create(
        '#!/usr/bin/env node\nconsole.log(1);',
      );
      addTearDown(document.dispose);
      final MonacoModel model = create(
        uri: 'file:///repo/script',
        document: document,
      );
      expect(model.languageId, 'javascript');
      expect(model.document, same(document));
    });

    test('onDidCreateModel reports the inferred language', () {
      final List<MonacoModel> created = <MonacoModel>[];
      final MonacoSubscription subscription = monaco.onDidCreateModel.listen(
        created.add,
      );
      addTearDown(subscription.dispose);
      final MonacoModel model = create(uri: 'file:///repo/style.css');
      expect(created.single, same(model));
      expect(created.single.languageId, 'css');
    });
  });

  group('language selection and layering', () {
    test('language inference belongs to the standalone facade', () {
      // Upstream `ModelService.createModel(value, languageSelection, uri)`
      // receives an already-selected language; only standalone `createModel`
      // / `createTextModel` performs the mime/URI/first-line inference.
      final MonacoModel model = monaco.models.createModel(
        id: 'file:///repo/style.css',
        text: 'a {}',
      );
      expect(model.languageId, 'plaintext');
      expect(
        monaco.languages.guessLanguageIdByFilepathOrFirstLine(
          'file:///repo/style.css',
          null,
        ),
        'css',
      );
    });

    test('resolveCreateModelLanguageId applies the upstream pipeline', () {
      // getLanguageIdByMimeType(language) || language
      expect(
        monaco.languages.resolveCreateModelLanguageId(
          language: 'text/css',
          uri: 'file:///a.json',
        ),
        'css',
      );
      // explicit language id wins over URI inference
      expect(
        monaco.languages.resolveCreateModelLanguageId(
          language: 'jsonc',
          uri: 'file:///a.css',
        ),
        'jsonc',
      );
      // omitted language: URI path, then first line, then plaintext
      expect(
        monaco.languages.resolveCreateModelLanguageId(
          language: null,
          uri: 'file:///a.json',
        ),
        'json',
      );
      expect(
        monaco.languages.resolveCreateModelLanguageId(
          language: '',
          uri: 'file:///repo/script',
          firstLine: '#!/usr/bin/env node',
        ),
        'javascript',
      );
      expect(
        monaco.languages.resolveCreateModelLanguageId(
          language: null,
          uri: 'file:///repo/x.unknown',
        ),
        'plaintext',
      );
    });

    test('guessLanguageIdByFilepathOrFirstLine returns null for no match', () {
      expect(
        monaco.languages.guessLanguageIdByFilepathOrFirstLine(
          'file:///a.unknown',
          null,
        ),
        isNull,
      );
      expect(
        monaco.languages.guessLanguageIdByFilepathOrFirstLine(null, null),
        isNull,
      );
      expect(
        monaco.languages.guessLanguageIdByFilepathOrFirstLine(
          'file:///script',
          '#!/bin/bash',
        ),
        isNull,
      );
    });
  });

  group('MonacoLanguageRegistry matching rules (languagesAssociations.ts)', () {
    test(
      'filename beats filenamePattern beats extension regardless of order',
      () {
        final MonacoLanguageRegistry registry = MonacoLanguageRegistry(
          const <MonacoLanguageMetadata>[
            // Filename is registered first, yet it has the highest priority.
            MonacoLanguageMetadata(
              id: 'filename',
              filenames: <String>['special.one.json'],
            ),
            MonacoLanguageMetadata(
              id: 'pattern',
              filenamePatterns: <String>['special.*.json'],
            ),
            MonacoLanguageMetadata(
              id: 'extension',
              extensions: <String>['.json'],
            ),
          ],
        );
        expect(
          registry.guessLanguageIdByFilepathOrFirstLine(
            'file:///x/special.one.json',
            null,
          ),
          'filename',
        );
        expect(
          registry.guessLanguageIdByFilepathOrFirstLine(
            'file:///x/special.two.json',
            null,
          ),
          'pattern',
        );
        expect(
          registry.guessLanguageIdByFilepathOrFirstLine(
            'file:///x/other.json',
            null,
          ),
          'extension',
        );
        // Filenames match the basename only, not a directory name.
        expect(
          registry.guessLanguageIdByFilepathOrFirstLine(
            'file:///special.one.json/file.txt',
            null,
          ),
          isNull,
        );
      },
    );

    test('the longest matching extension wins, not the last registered', () {
      for (final List<MonacoLanguageMetadata> definitions
          in <List<MonacoLanguageMetadata>>[
            const <MonacoLanguageMetadata>[
              MonacoLanguageMetadata(
                id: 'long',
                extensions: <String>['.eslintrc.json'],
              ),
              MonacoLanguageMetadata(
                id: 'short',
                extensions: <String>['.json'],
              ),
            ],
            const <MonacoLanguageMetadata>[
              MonacoLanguageMetadata(
                id: 'short',
                extensions: <String>['.json'],
              ),
              MonacoLanguageMetadata(
                id: 'long',
                extensions: <String>['.eslintrc.json'],
              ),
            ],
          ]) {
        final MonacoLanguageRegistry registry = MonacoLanguageRegistry(
          definitions,
        );
        expect(
          registry.guessLanguageIdByFilepathOrFirstLine(
            'file:///a.eslintrc.json',
            null,
          ),
          'long',
        );
        expect(
          registry.guessLanguageIdByFilepathOrFirstLine('file:///a.json', null),
          'short',
        );
      }
    });

    test(
      'the last registered association wins filename and extension ties',
      () {
        final MonacoLanguageRegistry registry = MonacoLanguageRegistry(
          const <MonacoLanguageMetadata>[
            MonacoLanguageMetadata(
              id: 'first',
              extensions: <String>['.dup'],
              filenames: <String>['Dup'],
            ),
            MonacoLanguageMetadata(
              id: 'second',
              extensions: <String>['.dup'],
              filenames: <String>['dup'],
            ),
          ],
        );
        expect(
          registry.guessLanguageIdByFilepathOrFirstLine('file:///a.dup', null),
          'second',
        );
        expect(
          registry.guessLanguageIdByFilepathOrFirstLine('file:///x/DUP', null),
          'second',
        );
      },
    );

    test('firstLine regexes are anchored with ^ when omitted and last wins', () {
      final MonacoLanguageRegistry registry = MonacoLanguageRegistry(
        const <MonacoLanguageMetadata>[
          MonacoLanguageMetadata(id: 'first', firstLine: '#!/bin/foo'),
          MonacoLanguageMetadata(id: 'second', firstLine: '#!/bin/f'),
        ],
      );
      // Missing `^` is added by the registry (`languagesRegistry.ts:218-220`):
      // a match later in the first line does not count.
      expect(
        registry.guessLanguageIdByFilepathOrFirstLine(
          'file:///script',
          'echo; #!/bin/foo',
        ),
        isNull,
      );
      expect(
        registry.guessLanguageIdByFilepathOrFirstLine(
          'file:///script',
          '#!/bin/foo',
        ),
        'second',
      );
      // The first line is consulted only when the URI has a path.
      expect(
        registry.guessLanguageIdByFilepathOrFirstLine(null, '#!/bin/foo'),
        isNull,
      );
    });

    test('a BOM is stripped from the first line; wildcard stops at /', () {
      final MonacoLanguageRegistry registry = MonacoLanguageRegistry(
        const <MonacoLanguageMetadata>[
          MonacoLanguageMetadata(
            id: 'hooks',
            filenamePatterns: <String>['**/hooks/*.json'],
          ),
          MonacoLanguageMetadata(id: 'json', extensions: <String>['.json']),
          MonacoLanguageMetadata(id: 'shell', firstLine: '#!/bin/sh'),
        ],
      );
      expect(
        registry.guessLanguageIdByFilepathOrFirstLine(
          'file:///x/hooks/a.json',
          null,
        ),
        'hooks',
      );
      expect(
        registry.guessLanguageIdByFilepathOrFirstLine(
          'file:///x/y/hooks/a.json',
          null,
        ),
        'hooks',
      );
      // `**/` also matches zero leading segments.
      expect(
        registry.guessLanguageIdByFilepathOrFirstLine(
          'file:///hooks/a.json',
          null,
        ),
        'hooks',
      );
      // `*` does not cross `/`, so the pattern misses and `.json` wins.
      expect(
        registry.guessLanguageIdByFilepathOrFirstLine(
          'file:///x/hooks/sub/a.json',
          null,
        ),
        'json',
      );
      expect(
        registry.guessLanguageIdByFilepathOrFirstLine(
          'file:///script',
          '\uFEFF#!/bin/sh',
        ),
        'shell',
      );
    });

    test('definitions with the same id merge like _mergeLanguage', () {
      final MonacoLanguageRegistry registry = MonacoLanguageRegistry(
        const <MonacoLanguageMetadata>[
          MonacoLanguageMetadata(
            id: 'lang',
            aliases: <String>['Lang'],
            extensions: <String>['.a'],
            mimetypes: <String>['text/a'],
          ),
          MonacoLanguageMetadata(
            id: 'lang',
            aliases: <String>['Lang Two'],
            extensions: <String>['.b'],
            filenames: <String>['langfile'],
          ),
        ],
      );
      expect(registry.getExtensions('lang'), <String>['.a', '.b']);
      expect(registry.getFilenames('lang'), <String>['langfile']);
      expect(registry.getMimeType('lang'), 'text/a');
      expect(registry.getLanguageIdByMimeType('text/a'), 'lang');
      // The second contribution has no mime types, so it adds the synthetic
      // primary mime (`languagesRegistry.ts:188-191`).
      expect(registry.getLanguageIdByMimeType('text/x-lang'), 'lang');
      expect(registry.getLanguageIdByLanguageName('lang two'), 'lang');
      expect(registry.getLanguageIdByLanguageName('Lang'), 'lang');
      for (final String uri in <String>[
        'file:///x/file.a',
        'file:///x/file.b',
        'file:///x/langfile',
      ]) {
        expect(
          registry.guessLanguageIdByFilepathOrFirstLine(uri, null),
          'lang',
          reason: uri,
        );
      }
    });

    test('an empty language id is rejected', () {
      expect(
        () => MonacoLanguageRegistry(const <MonacoLanguageMetadata>[
          MonacoLanguageMetadata(id: ''),
        ]),
        throwsArgumentError,
      );
    });
  });
}
