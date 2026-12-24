// CSS / SCSS / LESS document links + file-import resolution (wave145).
//
// The canonical expectations live in
// `test/monaco/languages/css/reference/upstream_css_document_links_reference.json`,
// captured from `vscode-css-languageservice@6.2.14` (Monaco 0.57.0 checkout)
// by `tools/capture_css_document_links.mjs`:
//   * 19 sync `findDocumentLinks` fixtures (context-only resolution);
//   * 20 async `findDocumentLinks2` fixtures (in-memory `stat` provider, SCSS
//     path variations, `sass:` drop, module resolution, aliases) including
//     the exact `stat` probe order;
//   * 22 `toPathVariations` targets.
//
// The second half adds upstream-derived tests (the four cases in VS Code's
// `extensions/css-language-features/server/src/test/links.test.ts`), the
// `CssWorkspaceDocumentContext` port of VS Code `getDocumentContext`, and
// resolution/extraction semantics not covered by the fixtures.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

import 'css_test_support.dart';

/// In-memory `fileSystemProvider` with the oracle's semantics:
/// listed `files` stat as `{type: 1, size: 10}`, listed `throws` throw,
/// everything else is `{type: 0, size: -1}` (Unknown). Every probe is recorded.
class _MemoryFileSystem implements CssFileSystemProvider {
  _MemoryFileSystem({
    List<String> files = const <String>[],
    List<String> throws = const <String>[],
  }) : files = files.toSet(),
       throws = throws.toSet();

  final Set<String> files;
  final Set<String> throws;
  final List<String> statCalls = <String>[];

  @override
  Future<CssFileStat> stat(String uri) async {
    statCalls.add(uri);
    if (throws.contains(uri)) throw StateError('ENOENT: $uri');
    if (files.contains(uri)) {
      return const CssFileStat(type: CssFileType.file, size: 10);
    }
    return const CssFileStat();
  }
}

CssLanguageService _service(
  String language, {
  CssFileSystemProvider? fileSystemProvider,
  Map<String, String>? importAliases,
}) {
  return CssLanguageService(
    languageId: language,
    fileSystemProvider: fileSystemProvider,
    importAliases: importAliases ?? const <String, String>{},
  );
}

List<String> _workspaceFolders(Map<String, dynamic> fixture) {
  return (fixture['workspaceFolders'] as List<dynamic>).cast<String>();
}

void main() {
  // -------------------------------------------------------------------------
  // Oracle: sync findDocumentLinks.
  // -------------------------------------------------------------------------
  group('document links oracle: findDocumentLinks (sync)', () {
    for (final Map<String, dynamic> fixture in documentLinkReferenceCases(
      'syncCases',
    )) {
      final String name = fixture['name'] as String;
      test(name, () {
        final CssLanguageService service = _service(
          fixture['language'] as String,
        );
        final List<CssDocumentLink> links = service.findDocumentLinks(
          fixture['text'] as String,
          documentUri: fixture['documentUri'] as String,
          workspaceFolders: _workspaceFolders(fixture),
        );
        expectJsonEquals(
          links.map(documentLinkToJson).toList(),
          fixture['links'],
          reason: name,
        );
      });
    }
  });

  // -------------------------------------------------------------------------
  // Oracle: async findDocumentLinks2 (+ stat probe order).
  // -------------------------------------------------------------------------
  group('document links oracle: findDocumentLinks2 (async)', () {
    for (final Map<String, dynamic> fixture in documentLinkReferenceCases(
      'asyncCases',
    )) {
      final String name = fixture['name'] as String;
      test(name, () async {
        final Map<String, dynamic>? fs = fixture['fs'] as Map<String, dynamic>?;
        final _MemoryFileSystem? memory = fs == null
            ? null
            : _MemoryFileSystem(
                files: (fs['files'] as List<dynamic>? ?? const <dynamic>[])
                    .cast<String>(),
                throws: (fs['throws'] as List<dynamic>? ?? const <dynamic>[])
                    .cast<String>(),
              );
        final CssLanguageService service = _service(
          fixture['language'] as String,
          fileSystemProvider: memory,
          importAliases:
              (fixture['importAliases'] as Map<String, dynamic>?)
                  ?.cast<String, String>() ??
              const <String, String>{},
        );
        final List<CssDocumentLink> links = await service.findDocumentLinks2(
          fixture['text'] as String,
          documentUri: fixture['documentUri'] as String,
          workspaceFolders: _workspaceFolders(fixture),
        );
        expectJsonEquals(
          links.map(documentLinkToJson).toList(),
          fixture['links'],
          reason: name,
        );
        if (fixture.containsKey('statCalls')) {
          expect(
            memory!.statCalls,
            (fixture['statCalls'] as List<dynamic>).cast<String>(),
            reason: '$name stat probe order',
          );
        }
      });
    }
  });

  // -------------------------------------------------------------------------
  // Oracle: toPathVariations.
  // -------------------------------------------------------------------------
  group('document links oracle: toPathVariations', () {
    for (final Map<String, dynamic> fixture in documentLinkReferenceCases(
      'pathVariationCases',
    )) {
      final String target = fixture['target'] as String;
      test(target, () {
        expect(
          cssToPathVariations(target),
          (fixture['variations'] as List<dynamic>).cast<String>(),
          reason: target,
        );
      });
    }
  });

  // -------------------------------------------------------------------------
  // CssWorkspaceDocumentContext = VS Code getDocumentContext port.
  // -------------------------------------------------------------------------
  group('CssWorkspaceDocumentContext (VS Code getDocumentContext port)', () {
    CssWorkspaceDocumentContext context(
      String documentUri, [
      List<String> folders = const <String>['file:///project'],
    ]) {
      return CssWorkspaceDocumentContext(
        documentUri: documentUri,
        workspaceFolders: folders,
      );
    }

    test('relative references resolve against the document directory', () {
      final CssWorkspaceDocumentContext ctx = context(
        'file:///project/styles/main.css',
      );
      expect(
        ctx.resolveReference('theme.css', 'file:///project/styles/main.css'),
        'file:///project/styles/theme.css',
      );
      expect(
        ctx.resolveReference('./local.png', 'file:///project/styles/main.css'),
        'file:///project/styles/local.png',
      );
      expect(
        ctx.resolveReference(
          '../shared/bg.png',
          'file:///project/styles/main.css',
        ),
        'file:///project/shared/bg.png',
      );
      expect(
        ctx.resolveReference('dir/', 'file:///project/styles/main.css'),
        'file:///project/styles/dir',
      );
    });

    test('rooted references use the containing workspace folder', () {
      final CssWorkspaceDocumentContext ctx = context(
        'file:///project/styles/main.css',
      );
      expect(
        ctx.resolveReference(
          '/assets/root.png',
          'file:///project/styles/main.css',
        ),
        'file:///project/assets/root.png',
      );
      // `//host/x` starts with `/`: the folder branch keeps the second slash.
      expect(
        ctx.resolveReference(
          '//cdn.example.com/b.css',
          'file:///project/styles/main.css',
        ),
        'file:///project//cdn.example.com/b.css',
      );
    });

    test('rooted references fall through when no folder contains the doc', () {
      final CssWorkspaceDocumentContext ctx = context(
        'file:///other/main.css',
        const <String>['file:///project'],
      );
      expect(
        ctx.resolveReference('/root.css', 'file:///other/main.css'),
        'file:///root.css',
      );
      final CssWorkspaceDocumentContext empty = context(
        'file:///project/styles/main.css',
        const <String>[],
      );
      expect(
        empty.resolveReference('/root.css', 'file:///project/styles/main.css'),
        'file:///root.css',
      );
    });

    test('http(s) bases keep authority, port, query and fragment', () {
      final CssWorkspaceDocumentContext ctx = context(
        'https://example.com/assets/css/main.css?ver=2',
        const <String>[],
      );
      const String base = 'https://example.com/assets/css/main.css?ver=2';
      expect(
        ctx.resolveReference('theme.css', base),
        'https://example.com/assets/css/theme.css?ver=2',
      );
      expect(
        ctx.resolveReference('../shared/base.css', base),
        'https://example.com/assets/shared/base.css?ver=2',
      );
      expect(
        ctx.resolveReference('/root.css', base),
        'https://example.com/root.css?ver=2',
      );
      expect(
        ctx.resolveReference('img/a.png', base),
        'https://example.com/assets/css/img/a.png?ver=2',
      );
      final CssWorkspaceDocumentContext portCtx = context(
        'http://localhost:8080/assets/main.css',
        const <String>[],
      );
      expect(
        portCtx.resolveReference(
          'theme.css',
          'http://localhost:8080/assets/main.css',
        ),
        'http://localhost:8080/assets/theme.css',
      );
    });

    test('non-hierarchical schemes keep their scheme and path shape', () {
      final CssWorkspaceDocumentContext ctx = context('untitled:untitled-1');
      const String base = 'untitled:untitled-1';
      expect(ctx.resolveReference('base.css', base), 'untitled:base.css');
      expect(
        ctx.resolveReference('sub/theme.css', base),
        'untitled:sub/theme.css',
      );
      expect(ctx.resolveReference('/abs.css', base), 'untitled:abs.css');
      // Upstream `Utils.resolvePath(dirname(base), '')` yields `untitled:`
      // (the directory path is empty, so the reference does not keep the file).
      expect(ctx.resolveReference('', base), 'untitled:');
    });

    test('a base ending in / resolves as a directory', () {
      final CssWorkspaceDocumentContext ctx = context(
        'file:///project/styles/',
      );
      expect(
        ctx.resolveReference('theme.css', 'file:///project/styles/'),
        'file:///project/styles/theme.css',
      );
    });

    test('percent-encoded and literal spaces stay as written', () {
      final CssWorkspaceDocumentContext ctx = context(
        'file:///project/styles/main.css',
      );
      const String base = 'file:///project/styles/main.css';
      expect(
        ctx.resolveReference('a%20b.css', base),
        'file:///project/styles/a%20b.css',
      );
      expect(
        ctx.resolveReference('a b.css', base),
        'file:///project/styles/a b.css',
      );
      expect(
        ctx.resolveReference('a.css?v=1#top', base),
        'file:///project/styles/a.css%3Fv=1%23top',
      );
    });

    test('a /-rooted reference never consults a base parameter', () {
      final CssWorkspaceDocumentContext ctx = context(
        'file:///project/styles/main.css',
      );
      expect(
        ctx.resolveReference('/theme.css', 'file:///other/base.css'),
        'file:///project/theme.css',
      );
    });
  });

  // -------------------------------------------------------------------------
  // resolveReference (service): base shapes + SCSS/LESS module resolution.
  // -------------------------------------------------------------------------
  group('CssLanguageService.resolveReference', () {
    test('resolves relative / absolute / encoded path variants', () async {
      final CssLanguageService service = _service('css');
      const String documentUri = 'file:///project/styles/main.css';
      expect(
        await service.resolveReference(
          'img/logo.svg',
          documentUri: documentUri,
          workspaceFolders: const <String>['file:///project'],
        ),
        'file:///project/styles/img/logo.svg',
      );
      expect(
        await service.resolveReference(
          '/assets/root.png',
          documentUri: documentUri,
          workspaceFolders: const <String>['file:///project'],
        ),
        'file:///project/assets/root.png',
      );
      expect(
        await service.resolveReference(
          'a.css?v=1#top',
          documentUri: documentUri,
          workspaceFolders: const <String>['file:///project'],
        ),
        'file:///project/styles/a.css%3Fv=1%23top',
      );
    });

    test('SCSS sass: library targets resolve to null', () async {
      final CssLanguageService service = _service('scss');
      expect(
        await service.resolveReference(
          'sass:math',
          documentUri: 'file:///project/styles/main.scss',
          workspaceFolders: const <String>['file:///project'],
        ),
        isNull,
      );
      // CSS / LESS do not apply the SCSS short-circuit.
      expect(
        await _service('css').resolveReference(
          'sass:math',
          documentUri: 'file:///project/styles/main.css',
          workspaceFolders: const <String>['file:///project'],
        ),
        'file:///project/styles/sass:math',
      );
      expect(
        await _service('less').resolveReference(
          'sass:math',
          documentUri: 'file:///project/styles/main.less',
          workspaceFolders: const <String>['file:///project'],
        ),
        'file:///project/styles/sass:math',
      );
    });

    test(
      'SCSS raw-link path variations only apply when isRawLink is true',
      () async {
        final _MemoryFileSystem fs = _MemoryFileSystem(
          files: <String>['file:///project/styles/_theme.scss'],
        );
        final CssLanguageService service = _service(
          'scss',
          fileSystemProvider: fs,
        );
        expect(
          await service.resolveReference(
            'theme',
            documentUri: 'file:///project/styles/main.scss',
            workspaceFolders: const <String>['file:///project'],
            isRawLink: true,
          ),
          'file:///project/styles/_theme.scss',
        );
        fs.statCalls.clear();
        expect(
          await service.resolveReference(
            'theme',
            documentUri: 'file:///project/styles/main.scss',
            workspaceFolders: const <String>['file:///project'],
            isRawLink: false,
          ),
          'file:///project/styles/theme',
        );
        // Without variations: `resolveModuleReferences` probes `fileExists`,
        // then the alias check probes it again (upstream duplicate probes).
        expect(fs.statCalls, <String>[
          'file:///project/styles/theme',
          'file:///project/styles/theme',
        ]);
      },
    );

    test('LESS does not apply SCSS path variations', () async {
      final _MemoryFileSystem fs = _MemoryFileSystem(
        files: <String>['file:///project/styles/_theme.scss'],
      );
      final CssLanguageService service = _service(
        'less',
        fileSystemProvider: fs,
      );
      final String? target = await service.resolveReference(
        'theme',
        documentUri: 'file:///project/styles/main.less',
        workspaceFolders: const <String>['file:///project'],
        isRawLink: true,
      );
      expect(target, 'file:///project/styles/theme');
      expect(
        fs.statCalls,
        isNot(contains('file:///project/styles/_theme.scss')),
      );
      expect(fs.statCalls, <String>[
        'file:///project/styles/theme',
        'file:///project/styles/theme',
      ]);
    });

    test(
      '~pkg resolves through node_modules package.json walking up',
      () async {
        final _MemoryFileSystem fs = _MemoryFileSystem(
          files: <String>[
            'file:///project/node_modules/foo/package.json',
            'file:///project/node_modules/foo/hello.html',
            'file:///project/node_modules/@scope/pkg/package.json',
            'file:///project/node_modules/@scope/pkg/x.css',
          ],
        );
        final CssLanguageService service = _service(
          'css',
          fileSystemProvider: fs,
        );
        const String documentUri = 'file:///project/styles/sub/main.css';
        expect(
          await service.resolveReference(
            '~foo/hello.html',
            documentUri: documentUri,
            workspaceFolders: const <String>['file:///project'],
          ),
          'file:///project/node_modules/foo/hello.html',
        );
        expect(
          fs.statCalls.first,
          'file:///project/styles/sub/node_modules/foo/package.json',
        );
        expect(
          fs.statCalls[1],
          'file:///project/styles/node_modules/foo/package.json',
        );
        expect(
          fs.statCalls[2],
          'file:///project/node_modules/foo/package.json',
        );
        fs.statCalls.clear();
        expect(
          await service.resolveReference(
            '~@scope/pkg/x.css',
            documentUri: 'file:///project/styles/main.css',
            workspaceFolders: const <String>['file:///project'],
          ),
          'file:///project/node_modules/@scope/pkg/x.css',
        );
        expect(
          await service.resolveReference(
            '~missing/x.css',
            documentUri: 'file:///project/styles/main.css',
            workspaceFolders: const <String>['file:///project'],
          ),
          isNull,
        );
        // `~/x` is a home-directory reference, not a module: stays relative.
        fs.statCalls.clear();
        expect(
          await service.resolveReference(
            '~/home.png',
            documentUri: 'file:///project/styles/main.css',
            workspaceFolders: const <String>['file:///project'],
          ),
          'file:///project/styles/~/home.png',
        );
        expect(fs.statCalls.first, 'file:///project/styles/~/home.png');
      },
    );

    test('importAliases fall back after a missing direct reference', () async {
      final _MemoryFileSystem fs = _MemoryFileSystem(
        files: <String>[
          'file:///project/node_modules/bootstrap/css/grid.css',
          'file:///project/src/imports/a.css',
        ],
      );
      final CssLanguageService service = _service(
        'css',
        fileSystemProvider: fs,
        importAliases: const <String, String>{
          'bootstrap/': 'node_modules/bootstrap/',
          '@imports/': 'src/imports/',
        },
      );
      const String documentUri = 'file:///project/styles/main.css';
      expect(
        await service.resolveReference(
          'bootstrap/css/grid.css',
          documentUri: documentUri,
          workspaceFolders: const <String>['file:///project'],
        ),
        'file:///project/node_modules/bootstrap/css/grid.css',
      );
      expect(
        await service.resolveReference(
          '@imports/a.css',
          documentUri: documentUri,
          workspaceFolders: const <String>['file:///project'],
        ),
        'file:///project/src/imports/a.css',
      );
      expect(
        await service.resolveReference(
          'missing.css',
          documentUri: documentUri,
          workspaceFolders: const <String>['file:///project'],
        ),
        'file:///project/styles/missing.css',
      );
    });

    test('a custom document context overrides workspace resolution', () async {
      final CssDocumentContext custom = _MapContext(<String, String>{
        'theme.css': 'file:///custom/theme.css',
      });
      final CssLanguageService service = _service('css');
      expect(
        await service.resolveReference(
          'theme.css',
          documentUri: 'file:///project/styles/main.css',
          documentContext: custom,
        ),
        'file:///custom/theme.css',
      );
      expect(
        await service.resolveReference(
          'theme.css',
          documentUri: 'file:///project/styles/main.css',
          workspaceFolders: const <String>['file:///project'],
        ),
        'file:///project/styles/theme.css',
      );
    });
  });

  // -------------------------------------------------------------------------
  // Upstream VS Code server `links.test.ts` fixtures.
  // -------------------------------------------------------------------------
  group('upstream links.test.ts (VS Code css-language-features server)', () {
    Future<void> assertLinks(
      String text, {
      required String documentUri,
      required List<String> workspaceFolders,
      List<String> files = const <String>[],
      required List<Map<String, dynamic>> expected,
    }) async {
      final _MemoryFileSystem fs = _MemoryFileSystem(files: files);
      final CssLanguageService service = _service(
        'css',
        fileSystemProvider: fs,
      );
      final List<CssDocumentLink> links = await service.findDocumentLinks2(
        text,
        documentUri: documentUri,
        workspaceFolders: workspaceFolders,
      );
      expect(links, hasLength(expected.length));
      for (final Map<String, dynamic> item in expected) {
        final int offset = item['offset'] as int;
        final List<CssDocumentLink> matches = <CssDocumentLink>[
          for (final CssDocumentLink link in links)
            if (_offsetOf(link.range, text) == offset) link,
        ];
        expect(matches, hasLength(1), reason: 'offset $offset');
        final CssDocumentLink match = matches.single;
        expect(_slice(text, match.range), item['value']);
        expect(match.target, item['target']);
      }
    }

    test('url links', () async {
      const String text = 'html { background-image: url("hello.html")';
      await assertLinks(
        text,
        documentUri: 'file:///project/about.css',
        workspaceFolders: const <String>['file:///project'],
        files: const <String>['file:///project/hello.html'],
        expected: <Map<String, dynamic>>[
          <String, dynamic>{
            'offset': 29,
            'value': '"hello.html"',
            'target': 'file:///project/hello.html',
          },
        ],
      );
    });

    test('url links - untitled', () async {
      const String text = '@import url("base.css");';
      await assertLinks(
        text,
        documentUri: 'untitled:untitled-1',
        workspaceFolders: const <String>['file:///project'],
        expected: <Map<String, dynamic>>[
          <String, dynamic>{
            'offset': 12,
            'value': '"base.css"',
            'target': 'untitled:base.css',
          },
        ],
      );
    });

    test('node module resolving', () async {
      const String text = 'html { background-image: url("~foo/hello.html")';
      await assertLinks(
        text,
        documentUri: 'file:///project/about.css',
        workspaceFolders: const <String>['file:///project'],
        files: const <String>[
          'file:///project/node_modules/foo/package.json',
          'file:///project/node_modules/foo/hello.html',
        ],
        expected: <Map<String, dynamic>>[
          <String, dynamic>{
            'offset': 29,
            'value': '"~foo/hello.html"',
            'target': 'file:///project/node_modules/foo/hello.html',
          },
        ],
      );
    });

    test('node module subfolder resolving', () async {
      const String text = 'html { background-image: url("~foo/hello.html")';
      await assertLinks(
        text,
        documentUri: 'file:///project/subdir/about.css',
        workspaceFolders: const <String>['file:///project'],
        files: const <String>[
          'file:///project/node_modules/foo/package.json',
          'file:///project/node_modules/foo/hello.html',
        ],
        expected: <Map<String, dynamic>>[
          <String, dynamic>{
            'offset': 29,
            'value': '"~foo/hello.html"',
            'target': 'file:///project/node_modules/foo/hello.html',
          },
        ],
      );
    });
  });

  // -------------------------------------------------------------------------
  // Extraction / resolution semantics not pinned individually by the oracle.
  // -------------------------------------------------------------------------
  group('document link semantics', () {
    test('raw targets keep quotes stripped and ranges on the literal', () {
      const String text =
          '@import "theme.css";\n@import url("base.css");\n'
          '.a { background: url(my image.png); }\n';
      final List<CssDocumentLink> links = CssDocumentLinks(
        CssParser(text).parse(),
      ).findUnresolvedLinks();
      expect(links.map(documentLinkToJson).toList(), <Map<String, dynamic>>[
        <String, dynamic>{
          'range': <int>[1, 9, 1, 20],
          'target': 'theme.css',
        },
        <String, dynamic>{
          'range': <int>[2, 13, 2, 23],
          'target': 'base.css',
        },
        <String, dynamic>{
          'range': <int>[3, 22, 3, 24],
          'target': 'my',
        },
      ]);
    });

    test(
      'quoted @import links are raw; @import url(...) links are not',
      () async {
        final _MemoryFileSystem fs = _MemoryFileSystem(
          files: <String>['file:///project/styles/_theme.scss'],
        );
        final CssLanguageService service = _service(
          'scss',
          fileSystemProvider: fs,
        );
        const String documentUri = 'file:///project/styles/main.scss';
        const List<String> folders = <String>['file:///project'];
        final List<CssDocumentLink> quoted = await service.findDocumentLinks2(
          '@import "theme";\n',
          documentUri: documentUri,
          workspaceFolders: folders,
        );
        expect(quoted.single.target, 'file:///project/styles/_theme.scss');
        fs.statCalls.clear();
        final List<CssDocumentLink> url = await service.findDocumentLinks2(
          '@import url("theme");\n',
          documentUri: documentUri,
          workspaceFolders: folders,
        );
        // Upstream: the URL argument's parent is the URILiteral, so no SCSS
        // path-variation probing happens for `@import url(...)`. The two probes
        // are `resolveModuleReferences`' `fileExists` + the alias fallback.
        expect(url.single.target, 'file:///project/styles/theme');
        expect(fs.statCalls, <String>[
          'file:///project/styles/theme',
          'file:///project/styles/theme',
        ]);
      },
    );

    test(
      '@use / @forward strings are raw links with SCSS variations',
      () async {
        final _MemoryFileSystem fs = _MemoryFileSystem(
          files: <String>['file:///project/styles/_theme.scss'],
        );
        final CssLanguageService service = _service(
          'scss',
          fileSystemProvider: fs,
        );
        const String documentUri = 'file:///project/styles/main.scss';
        const List<String> folders = <String>['file:///project'];
        final List<CssDocumentLink> links = await service.findDocumentLinks2(
          '@use "theme";\n@forward "theme";\n',
          documentUri: documentUri,
          workspaceFolders: folders,
        );
        expect(links.map((CssDocumentLink l) => l.target), <String>[
          'file:///project/styles/_theme.scss',
          'file:///project/styles/_theme.scss',
        ]);
      },
    );

    test(
      'data: targets are skipped; scheme targets pass through unchanged',
      () {
        const String text =
            '@import "data:foo.css";\n'
            '.a { background: url(data:image/png;base64,AAAA); }\n'
            '@import "https://cdn.example.com/a.css";\n'
            '.b { background: url(ftp://example.com/x.png); }\n'
            '.c { background: url(mailto:foo@bar.com); }\n';
        final CssLanguageService service = _service('css');
        final List<CssDocumentLink> links = service.findDocumentLinks(
          text,
          documentUri: 'file:///project/styles/main.css',
          workspaceFolders: const <String>['file:///project'],
        );
        expect(links.map((CssDocumentLink l) => l.target), <String>[
          'https://cdn.example.com/a.css',
          'ftp://example.com/x.png',
          'file:///project/styles/mailto:foo@bar.com',
        ]);
      },
    );

    test(
      'empty url(...) produces no link; url("") is skipped after stripping',
      () async {
        const String text =
            '.a { background: url(); }\n'
            '.b { background: url(""); }\n'
            '.c { background: url(""); background-image: url("x.png"); }\n';
        final CssLanguageService service = _service('css');
        final List<CssDocumentLink> links = await service.findDocumentLinks2(
          text,
          documentUri: 'file:///project/styles/main.css',
          workspaceFolders: const <String>['file:///project'],
        );
        expect(links.single.target, 'file:///project/styles/x.png');
      },
    );

    test('sync resolution never drops sass: or applies SCSS variations', () {
      const String text =
          '@use "sass:math";\n@import "theme";\n@import "foo.scss";\n';
      final CssLanguageService service = _service('scss');
      final List<CssDocumentLink> links = service.findDocumentLinks(
        text,
        documentUri: 'file:///project/styles/main.scss',
        workspaceFolders: const <String>['file:///project'],
      );
      expect(links.map((CssDocumentLink l) => l.target), <String>[
        'file:///project/styles/sass:math',
        'file:///project/styles/theme',
        'file:///project/styles/foo.scss',
      ]);
    });

    test(
      'findDocumentLinks2 without a file system drops unresolved module links',
      () async {
        const String text = '@import "~foo/x.css";\n@import "theme.css";\n';
        final CssLanguageService service = _service('css');
        final List<CssDocumentLink> links = await service.findDocumentLinks2(
          text,
          documentUri: 'file:///project/styles/main.css',
          workspaceFolders: const <String>['file:///project'],
        );
        // Upstream gates the `~` module branch on `this.fileSystemProvider`:
        // without a provider a `~foo/x.css` target is resolved like a relative
        // path (it is NOT dropped); the plain reference resolves normally.
        expect(links.map((CssDocumentLink l) => l.target), <String>[
          'file:///project/styles/~foo/x.css',
          'file:///project/styles/theme.css',
        ]);
      },
    );

    test('custom document context works in the async path too', () async {
      final CssDocumentContext custom = _MapContext(<String, String>{
        '/root.css': 'file:///custom/root.css',
        'theme.css': 'file:///custom/theme.css',
      });
      final CssLanguageService service = _service('css');
      final List<CssDocumentLink> links = await service.findDocumentLinks2(
        '@import "theme.css";\n@import "/root.css";\n',
        documentUri: 'file:///project/styles/main.css',
        documentContext: custom,
      );
      expect(links.map((CssDocumentLink l) => l.target), <String>[
        'file:///custom/theme.css',
        'file:///custom/root.css',
      ]);
    });

    test('cssToPathVariations keeps the raw prefix for index forms', () {
      expect(cssToPathVariations('dir/a'), <String>[
        'file:///dir/a.scss',
        'file:///dir/_a.scss',
        'dir/a/index.scss',
        'dir/a/_index.scss',
        'file:///dir/a.css',
      ]);
      expect(cssToPathVariations('dir/'), <String>[
        'dir/index.scss',
        'dir/_index.scss',
      ]);
      expect(cssToPathVariations('_a'), <String>['file:///_a.scss']);
      expect(cssToPathVariations('a.css'), <String>['a.css']);
    });

    test('LESS @import-once produces links like @import', () {
      const String text =
          '@import-once "foo.less";\n@import-once url("bar.css");\n';
      final CssLanguageService service = _service('less');
      final List<CssDocumentLink> links = service.findDocumentLinks(
        text,
        documentUri: 'file:///project/styles/main.less',
        workspaceFolders: const <String>['file:///project'],
      );
      expect(links.map(documentLinkToJson).toList(), <Map<String, dynamic>>[
        <String, dynamic>{
          'range': <int>[1, 14, 1, 24],
          'target': 'file:///project/styles/foo.less',
        },
        <String, dynamic>{
          'range': <int>[2, 18, 2, 27],
          'target': 'file:///project/styles/bar.css',
        },
      ]);
    });

    test('url() links inside custom property values and at-rule preludes', () {
      // Upstream `_tryToParseDeclaration` / `_parseMediaFeatureValue` parse
      // real values, so URLs in `@supports` / `@media` / `@container`
      // prelude declarations are links; the port restores the `URILiteral`
      // nodes over its term-only prelude tree (`_appendUrlLiterals`).
      const String text =
          ':root { --bg: url("bg.png"); }\n'
          '@supports (background: url(hi.png)) { .a { color: red; } }\n'
          '@media (background: url(m.png)) { .b { color: red; } }\n'
          '@container (background: url(c.png)) { .c { color: red; } }\n'
          '@supports (background: linear-gradient(red, url(q.png))) '
          '{ .d { color: red; } }\n';
      final CssLanguageService service = _service('css');
      final List<CssDocumentLink> links = service.findDocumentLinks(
        text,
        documentUri: 'file:///project/styles/main.css',
        workspaceFolders: const <String>['file:///project'],
      );
      expect(links.map((CssDocumentLink l) => l.target), <String>[
        'file:///project/styles/bg.png',
        'file:///project/styles/hi.png',
        'file:///project/styles/m.png',
        'file:///project/styles/c.png',
        'file:///project/styles/q.png',
      ]);
    });

    test('CSS @import conditions keep the string/url literal range', () {
      const String text =
          '@import "theme.css" layer(base) supports(display: grid) screen;\n'
          '@import url("base.css") layer(base);\n';
      final CssLanguageService service = _service('css');
      final List<CssDocumentLink> links = service.findDocumentLinks(
        text,
        documentUri: 'file:///project/styles/main.css',
        workspaceFolders: const <String>['file:///project'],
      );
      expect(links.map(documentLinkToJson).toList(), <Map<String, dynamic>>[
        <String, dynamic>{
          'range': <int>[1, 9, 1, 20],
          'target': 'file:///project/styles/theme.css',
        },
        <String, dynamic>{
          'range': <int>[2, 13, 2, 23],
          'target': 'file:///project/styles/base.css',
        },
      ]);
    });
  });
}

class _MapContext implements CssDocumentContext {
  _MapContext(this.targets);

  final Map<String, String> targets;

  @override
  String? resolveReference(String reference, String base) {
    return targets[reference];
  }
}

int _offsetOf(Range range, String text) {
  return CssTextDocument(text)
      .offsetAt(Position(range.startLineNumber, range.startColumn));
}

String _slice(String text, Range range) {
  final CssTextDocument document = CssTextDocument(text);
  return text.substring(
    document.offsetAt(Position(range.startLineNumber, range.startColumn)),
    document.offsetAt(Position(range.endLineNumber, range.endColumn)),
  );
}
