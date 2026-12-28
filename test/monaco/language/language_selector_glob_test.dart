// Upstream-derived tests for LanguageSelector glob / IRelativePattern scoring
// and the VS Code glob matcher (`glob.match`).
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/common/languageSelector.ts:13, 107-126` — `LanguageFilter
//     .pattern?: string | IRelativePattern`; `if (pattern)` JS truthiness;
//     string `normalizedPattern = pattern` vs `{ ...pattern, base: normalize(
//     pattern.base) }`; `normalizedPattern === candidateUri.fsPath ||
//     matchGlobPattern(normalizedPattern, candidateUri.fsPath)` → `ret = 10`,
//     else `return 0`;
//   * `src/vs/editor/test/common/modes/languageSelector.test.ts` — suite
//     `LanguageSelector` (`:58-61`, `:118-156`);
//   * `src/vs/base/common/glob.ts:15-30, 44-557` — `IRelativePattern`,
//     `splitGlobAware`, `parseRegExp`, `parsePattern` (T1–T5, `wrapRelativePattern`,
//     `toRegExp`), `match`;
//   * `src/vs/base/test/common/glob.test.ts` — suite `Glob` (quoted test names
//     in each test's comment).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';

void main() {
  group('LanguageSelector glob pattern (languageSelector.test.ts)', () {
    final Uri modelUri = Uri.parse('file:///testbed/file.fb');

    // suite('LanguageSelector') test('score, filter', ...) lines 58-61.
    test('score, filter — **/*.fb string glob', () {
      expect(
        LanguageSelector.filter(globPattern: '**/*.fb')
            .score(candidateLanguage: 'farboo', candidateUri: modelUri),
        10,
      );
      expect(
        LanguageSelector.filter(
          globPattern: '**/*.fb',
          scheme: 'file',
        ).score(candidateLanguage: 'farboo', candidateUri: modelUri),
        10,
      );
      expect(
        LanguageSelector.filter(globPattern: '**/*.fb').score(
          candidateLanguage: 'farboo',
          candidateUri: Uri.parse('foo:bar'),
        ),
        0,
      );
      expect(
        LanguageSelector.filter(globPattern: '**/*.fb', scheme: 'foo').score(
          candidateLanguage: 'farboo',
          candidateUri: Uri.parse('foo:bar'),
        ),
        0,
      );
      // Convenience single-purpose constructor.
      expect(
        const LanguageSelector.globPattern('**/*.fb')
            .score(candidateLanguage: 'farboo', candidateUri: modelUri),
        10,
      );
    });

    // test('Snippet choices lost #149363') lines 118-135.
    test('Snippet choices lost #149363', () {
      final Uri model = Uri.parse('vscode-notebook-cell:///some/path/file.py');
      final Uri nbUri = Uri.parse('file:///some/path/file.py');
      expect(
        const LanguageSelector.filter(
          scheme: 'vscode-notebook-cell',
          globPattern: '/some/path/file.py',
          language: 'python',
        ).score(
          candidateLanguage: 'python',
          candidateUri: model,
          candidateNotebookUri: nbUri,
          candidateNotebookType: 'jupyter',
        ),
        10,
      );
      // Adding notebookType switches pattern matching to the notebook URI
      // (`languageSelector.ts:72-74`), so the cell scheme + file pattern fails.
      expect(
        const LanguageSelector.filter(
          scheme: 'vscode-notebook-cell',
          globPattern: '/some/path/file.py',
          language: 'python',
          notebookType: 'jupyter',
        ).score(
          candidateLanguage: 'python',
          candidateUri: model,
          candidateNotebookUri: nbUri,
          candidateNotebookType: 'jupyter',
        ),
        0,
      );
    });

    // test('Document selector match - unexpected result value #60232') :137-145.
    test('Document selector match - unexpected result value #60232', () {
      expect(
        const LanguageSelector.filter(
          language: 'json',
          scheme: 'file',
          globPattern: '**/*.interface.json',
        ).score(
          candidateLanguage: 'json',
          candidateUri: Uri.parse(
            'file:///C:/Users/zlhe/Desktop/test.interface.json',
          ),
        ),
        10,
      );
    });

    // test('Document selector match - platform paths #99938') :147-156.
    test('Document selector match - platform paths #99938', () {
      final LanguageSelector selector = LanguageSelector.filter(
        globPattern: const RelativePattern(
          base: '/home/user/Desktop',
          pattern: '*.json',
        ),
      );
      expect(
        selector.score(
          candidateLanguage: 'json',
          candidateUri: Uri.parse('file:///home/user/Desktop/test.json'),
        ),
        10,
      );
      // Files outside `base` do not match even with the same glob name.
      expect(
        selector.score(
          candidateLanguage: 'json',
          candidateUri: Uri.parse('file:///home/user/Documents/test.json'),
        ),
        0,
      );
      // Subdirectories are not matched by single-star `*.json`.
      expect(
        selector.score(
          candidateLanguage: 'json',
          candidateUri: Uri.parse('file:///home/user/Desktop/sub/test.json'),
        ),
        0,
      );

      // `LanguageSelector.relativePattern` convenience constructor.
      final LanguageSelector viaCtor = LanguageSelector.relativePattern(
        base: '/home/user/Desktop',
        pattern: '*.json',
      );
      expect(
        viaCtor.score(
          candidateLanguage: 'json',
          candidateUri: Uri.parse('file:///home/user/Desktop/test.json'),
        ),
        10,
      );
    });
  });

  group('languageSelector.ts:107-126 exact pattern-arm semantics', () {
    test('empty string glob is falsy and skips the pattern check (:108)', () {
      // `{ language: 'farboo', pattern: '' }` → language scores 10, pattern skipped.
      expect(
        const LanguageSelector.filter(
          language: 'farboo',
          globPattern: '',
        ).score(
          candidateLanguage: 'farboo',
          candidateUri: Uri.parse('file:///any/path.txt'),
        ),
        10,
      );
      // `{ pattern: '' }` alone returns ret = 0 (`:128`).
      expect(
        const LanguageSelector.filter(globPattern: '').score(
          candidateLanguage: 'farboo',
          candidateUri: Uri.parse('file:///any/path.fb'),
        ),
        0,
      );
      expect(
        const LanguageSelector.globPattern('').score(
          candidateLanguage: 'farboo',
          candidateUri: Uri.parse('file:///any/path.fb'),
        ),
        0,
      );
    });

    test('IRelativePattern object is truthy even with empty inner pattern', () {
      const RelativePattern rp = RelativePattern(
        base: '/home/user',
        pattern: '',
      );
      // Object truthiness (`if (pattern)` true): relative path `''` only
      // matches `''` (`/^$/` after trim), so `path == base` matches.
      expect(matchGlobPattern(rp, '/home/user'), isTrue);
      expect(matchGlobPattern(rp, '/home/user/file.json'), isFalse);
      expect(
        LanguageSelector.filter(globPattern: rp).score(
          candidateLanguage: 'json',
          candidateUri: Uri.parse('file:///home/user/file.json'),
        ),
        0,
      );
    });

    test('pattern mismatch returns 0 for whole filter, not max (:123-125)', () {
      // Even though language matches (ret=10), a failing pattern returns 0.
      expect(
        const LanguageSelector.filter(
          language: 'dart',
          scheme: 'file',
          globPattern: '**/*.ts',
        ).score(
          candidateLanguage: 'dart',
          candidateUri: Uri.parse('file:///lib/main.dart'),
        ),
        0,
      );
      // `ret = 10` overwrites (not max): language `'*'` alone is 5, with a
      // matching pattern it becomes 10.
      expect(
        const LanguageSelector.filter(
          language: '*',
          globPattern: '**/*.dart',
        ).score(
          candidateLanguage: 'dart',
          candidateUri: Uri.parse('file:///lib/main.dart'),
        ),
        10,
      );
    });

    test('string exact fsPath equality is checked before glob (:121)', () {
      // `[special]` as a glob would be a character class matching one char;
      // exact string equality `normalizedPattern === fsPath` still matches.
      const String exact = '/testbed/[special].txt';
      expect(matchGlobPattern(exact, exact), isFalse);
      expect(
        const LanguageSelector.globPattern(exact).score(
          candidateLanguage: 'text',
          candidatePath: '/testbed/[special].txt',
        ),
        10,
      );
      // Exact equality is case-sensitive and only applies to string patterns:
      // for IRelativePattern, object === string is false in JS.
      expect(
        matchGlobPattern(
          const RelativePattern(base: '/testbed', pattern: '[abc].txt'),
          '/testbed/[abc].txt',
        ),
        isFalse,
      );
    });

    test('IRelativePattern base is normalized before matching (:118)', () {
      // posix normalize('/home/user/./Desktop/') === '/home/user/Desktop/'
      // (trailing slash preserved, #162498 ltrim handles it).
      expect(
        const LanguageSelector.filter(
          globPattern: RelativePattern(
            base: '/home/user/foo/../Desktop/',
            pattern: '*.json',
          ),
        ).score(
          candidateLanguage: 'json',
          candidateUri: Uri.parse('file:///home/user/Desktop/a.json'),
        ),
        10,
      );
      // Relative segments inside base that resolve above root.
      expect(
        const LanguageSelector.filter(
          globPattern: RelativePattern(
            base: '/../../home/user/Desktop',
            pattern: '*.json',
          ),
        ).score(
          candidateLanguage: 'json',
          candidateUri: Uri.parse('file:///home/user/Desktop/a.json'),
        ),
        10,
      );
    });

    test('RelativePattern accepts a Uri base (fsPath conversion)', () {
      final LanguageSelector selector = LanguageSelector.relativePattern(
        base: Uri.parse('file:///home/user/Desktop'),
        pattern: '*.{js,ts}',
      );
      expect(
        selector.score(
          candidateLanguage: 'javascript',
          candidateUri: Uri.parse('file:///home/user/Desktop/app.ts'),
        ),
        10,
      );
      // Case sensitivity of the inner glob pattern is false by default on all
      // platforms (`glob.ts:353`), even when base is case-insensitive on macOS.
      expect(
        LanguageSelector.relativePattern(
          base: '/Users/alice',
          pattern: '*.JSON',
        ).score(
          candidateLanguage: 'json',
          candidateUri: Uri.parse('file:///users/alice/data.json'),
        ),
        0,
      );
    });

    test('sync guard, null URI, and candidatePath override', () {
      const LanguageSelector selector = LanguageSelector.globPattern('**/*.fb');
      final Uri uri = Uri.parse('file:///testbed/file.fb');
      expect(
        selector.score(
          candidateLanguage: 'farboo',
          candidateUri: uri,
          candidateIsSynchronized: false,
        ),
        0,
      );
      expect(
        const LanguageSelector.filter(
          globPattern: '**/*.fb',
          hasAccessToAllModels: true,
        ).score(
          candidateLanguage: 'farboo',
          candidateUri: uri,
          candidateIsSynchronized: false,
        ),
        10,
      );
      // Port delta: null candidateUri with no candidatePath scores 0.
      expect(selector.score(candidateLanguage: 'farboo'), 0);
      // Explicit candidatePath lets hosts pass fsPath directly.
      expect(
        selector.score(candidateLanguage: 'farboo', candidatePath: '/a/b.fb'),
        10,
      );
    });

    test('legacy RegExp pattern arm preserved and mutually exclusive', () {
      final LanguageSelector legacy = LanguageSelector.filter(
        pattern: RegExp(r'\.fb$'),
      );
      expect(
        legacy.score(
          candidateLanguage: 'farboo',
          candidateUri: Uri.parse('file:///testbed/file.fb'),
        ),
        10,
      );
      expect(
        legacy.score(
          candidateLanguage: 'farboo',
          candidateUri: Uri.parse('file:///testbed/file.txt'),
        ),
        0,
      );
      expect(
        () => LanguageSelector.filter(
          pattern: RegExp(r'\.fb$'),
          globPattern: '**/*.fb',
        ),
        throwsA(isA<AssertionError>()),
      );
      expect(
        () => LanguageSelector.filter(globPattern: 123),
        throwsA(isA<AssertionError>()),
      );
    });

    test('selectLanguageIds ignores pattern; arrays and registry work', () {
      // `selectLanguageIds` (`languageSelector.ts:146-159`) only reads `language`.
      final Set<String> ids = <String>{};
      const LanguageSelector.globPattern('**/*.fb').collectLanguageIds(ids);
      expect(ids, isEmpty);
      LanguageSelector.filter(
        language: 'farboo',
        globPattern: '**/*.fb',
      ).collectLanguageIds(ids);
      expect(ids, <String>{'farboo'});

      // Array score (`:31-43`).
      final LanguageSelector arr = LanguageSelector.any(<LanguageSelector>[
        const LanguageSelector.language('other'),
        const LanguageSelector.globPattern('**/*.fb'),
      ]);
      expect(
        arr.score(
          candidateLanguage: 'farboo',
          candidateUri: Uri.parse('file:///a/file.fb'),
        ),
        10,
      );
      expect(
        arr.score(
          candidateLanguage: 'farboo',
          candidateUri: Uri.parse('file:///a/file.txt'),
        ),
        0,
      );

      // Candidate-aware registry scoring and exclusive takeover.
      final LanguageSelector byGlob = LanguageSelector.filter(
        language: 'farboo',
        globPattern: '**/*.fb',
      );
      expect(byGlob.matches('other'), isFalse);
      final LanguageFeatureRegistry<String> registry =
          LanguageFeatureRegistry<String>();
      registry.register(selector: byGlob, provider: 'glob-fb');
      registry.register(
        selector: const LanguageSelector.language('farboo'),
        provider: 'lang-only',
      );
      expect(
        registry.providersForCandidate(
          LanguageFeatureCandidate(
            languageId: 'farboo',
            uri: Uri.parse('file:///testbed/file.fb'),
          ),
        ),
        <String>['lang-only', 'glob-fb'],
      );
      expect(
        registry.providersForCandidate(
          LanguageFeatureCandidate(
            languageId: 'farboo',
            uri: Uri.parse('file:///testbed/file.txt'),
          ),
        ),
        <String>['lang-only'],
      );

      final LanguageFeatureRegistry<String> exclusiveRegistry =
          LanguageFeatureRegistry<String>();
      exclusiveRegistry.register(
        selector: const LanguageSelector.language('farboo'),
        provider: 'plain',
      );
      exclusiveRegistry.register(
        selector: LanguageSelector.filter(
          globPattern: '**/*.fb',
          exclusive: true,
        ),
        provider: 'exclusive-glob',
      );
      expect(
        exclusiveRegistry.providersForCandidate(
          LanguageFeatureCandidate(
            languageId: 'farboo',
            uri: Uri.parse('file:///testbed/file.fb'),
          ),
        ),
        <String>['exclusive-glob'],
      );
    });
  });

  // Suite 'Glob' from `src/vs/base/test/common/glob.test.ts`.
  group('glob.test.ts — Glob string patterns', () {
    void assertGlobMatch(Object? pattern, String input, {bool? ignoreCase}) {
      expect(
        matchGlobPattern(pattern, input, ignoreCase: ignoreCase),
        isTrue,
        reason: '$pattern should match $input',
      );
    }

    void assertNoGlobMatch(Object? pattern, String input, {bool? ignoreCase}) {
      expect(
        matchGlobPattern(pattern, input, ignoreCase: ignoreCase),
        isFalse,
        reason: '$pattern should not match $input',
      );
    }

    // test('simple') :77-113.
    test('simple', () {
      expect(matchGlobPattern('node_modules', 'node_modules'), isTrue);
      expect(matchGlobPattern('node_modules', 'node_module'), isFalse);
      expect(matchGlobPattern('node_modules', '/node_modules'), isFalse);
      expect(matchGlobPattern('node_modules', 'test/node_modules'), isFalse);

      assertGlobMatch('test.txt', 'test.txt');
      assertNoGlobMatch('test.txt', 'test?txt');
      assertNoGlobMatch('test.txt', '/text.txt');
      assertNoGlobMatch('test.txt', 'test/test.txt');

      assertGlobMatch('test(.txt', 'test(.txt');
      assertNoGlobMatch('test(.txt', 'test?txt');

      assertGlobMatch('qunit', 'qunit');
      assertNoGlobMatch('qunit', 'qunit.css');
      assertNoGlobMatch('qunit', 'test/qunit');

      assertGlobMatch('/DNXConsoleApp/**/*.cs', '/DNXConsoleApp/Program.cs');
      assertGlobMatch(
        '/DNXConsoleApp/**/*.cs',
        '/DNXConsoleApp/foo/Program.cs',
      );
      assertGlobMatch(
        'C:/DNXConsoleApp/**/*.cs',
        r'C:\DNXConsoleApp\Program.cs',
      );
      assertGlobMatch(
        'C:/DNXConsoleApp/**/*.cs',
        r'C:\DNXConsoleApp\foo\Program.cs',
      );

      assertGlobMatch('*', '');
    });

    // test('dot hidden') :115-158 — upstream `*` matches leading dots.
    test('dot hidden', () {
      assertGlobMatch('.*', '.git');
      assertGlobMatch('.*', '.hidden.txt');
      assertNoGlobMatch('.*', 'git');
      assertNoGlobMatch('.*', 'path/.git');
      assertGlobMatch('**/.*', '.git');
      assertGlobMatch('**/.*', '/.git');
      assertGlobMatch('**/.*', 'path/.git');
      assertGlobMatch('**/.*', r'\path\.git');
      assertNoGlobMatch('**/.*', 'pat.h/hidden.txt');
      assertGlobMatch('._*', '._git');
      assertNoGlobMatch('._*', 'path/._git');
      assertGlobMatch('**/._*', 'path/._git');
      assertGlobMatch('**/._*', '/path/._git');
    });

    // test('file pattern') :160-187 and test('star') :189-204.
    test('file pattern and star', () {
      assertGlobMatch('*.js', 'foo.js');
      assertNoGlobMatch('*.js', 'folder/foo.js');
      assertNoGlobMatch('*.js', '/node_modules/foo.js');
      assertNoGlobMatch('*.js', 'foo.jss');
      assertNoGlobMatch('*.js', 'some.js/test');

      assertGlobMatch('html.*', 'html.js');
      assertGlobMatch('html.*', 'html.txt');
      assertNoGlobMatch('html.*', 'htm.txt');

      assertGlobMatch('*.*', 'html.js');
      assertNoGlobMatch('*.*', 'folder/foo.js');

      assertGlobMatch('node_modules/test/*.js', 'node_modules/test/foo.js');
      assertNoGlobMatch('node_modules/test/*.js', 'folder/foo.js');
      assertNoGlobMatch('node_modules/test/*.js', '/node_module/test/foo.js');

      assertGlobMatch('node*modules', 'node_modules');
      assertGlobMatch('node*modules', 'node_super_modules');
      assertNoGlobMatch('node*modules', 'node_module');
      assertNoGlobMatch('node*modules', '/node_modules');
      assertGlobMatch('*', 'html.js');
      assertNoGlobMatch('*', '/node_modules/foo.js');
    });

    // test('file / folder match') :206-222 and test('questionmark') :224-239.
    test('file / folder match and questionmark', () {
      const String p = '**/node_modules/**';
      for (final String path in <String>[
        'node_modules',
        'node_modules/',
        'a/node_modules',
        'a/node_modules/',
        'node_modules/foo',
        'foo/node_modules/foo/bar',
        '/node_modules',
        '/node_modules/',
        '/a/node_modules',
        '/foo/node_modules/foo/bar',
      ]) {
        assertGlobMatch(p, path);
      }

      assertGlobMatch('node?modules', 'node_modules');
      assertNoGlobMatch('node?modules', 'node_super_modules');
      assertNoGlobMatch('node?modules', 'node_module');
      assertNoGlobMatch('node?modules', '/node_modules');
      assertGlobMatch('?', 'h');
      assertNoGlobMatch('?', 'html.txt');
      assertNoGlobMatch('?', 'folder/foo.js');
    });

    // test('globstar') :241-353.
    test('globstar', () {
      assertGlobMatch('**/*.js', 'foo.js');
      assertGlobMatch('**/*.js', '/foo.js');
      assertGlobMatch('**/*.js', 'folder/foo.js');
      assertGlobMatch('**/*.js', '/node_modules/foo.js');
      assertNoGlobMatch('**/*.js', 'foo.jss');
      assertNoGlobMatch('**/*.js', 'some.js/test');
      assertNoGlobMatch('**/*.js', r'\some.js\test');

      assertGlobMatch('**/project.json', 'project.json');
      assertGlobMatch('**/project.json', '/project.json');
      assertGlobMatch('**/project.json', 'some/folder/project.json');
      assertNoGlobMatch('**/project.json', 'some/folder/file_project.json');
      assertNoGlobMatch('**/project.json', r'some\rrproject.json');

      assertGlobMatch('test/**', 'test');
      assertGlobMatch('test/**', 'test/foo');
      assertGlobMatch('test/**', 'test/foo/');
      assertGlobMatch('test/**', 'test/other/foo.js');
      assertNoGlobMatch('test/**', 'est/other/foo.js');

      assertGlobMatch('**', '/');
      assertGlobMatch('**', 'foo.js');
      assertGlobMatch('**', 'folder/foo/');

      assertGlobMatch('test/**/*.js', 'test/foo.js');
      assertGlobMatch('test/**/*.js', 'test/other/more/foo.js');
      assertNoGlobMatch('test/**/*.js', 'test/foo.ts');

      assertGlobMatch('**/**/*.js', 'foo.js');
      assertGlobMatch('**/**/*.js', 'folder/foo.js');
      assertNoGlobMatch('**/**/*.js', 'some.js/test');

      assertNoGlobMatch('**/node_modules/**/*.js', 'foo.js');
      assertGlobMatch('**/node_modules/**/*.js', 'node_modules/foo.js');
      assertGlobMatch(
        '**/node_modules/**/*.js',
        '/node_modules/some/folder/foo.js',
      );
      assertNoGlobMatch(
        '**/node_modules/**/*.js',
        'node_modules/some/folder/foo.ts',
      );

      const String braces =
          '{**/node_modules/**,**/.git/**,**/bower_components/**}';
      for (final String path in <String>[
        'node_modules',
        '/node_modules',
        '/node_modules/more',
        r'some\test\node_modules',
        r'\some\test\node_modules',
        r'C:\\some\test\node_modules\more',
        'bower_components',
        'bower_components/more',
        r'C:\bower_components\more',
        '.git',
        'some/test/.git',
        r'some\test\.git',
      ]) {
        assertGlobMatch(braces, path);
      }
      assertNoGlobMatch(braces, 'tempting');
      assertNoGlobMatch(braces, 'some/test/tempting');
      assertNoGlobMatch(braces, r'C:\tempting');

      assertGlobMatch('{**/package.json,**/project.json}', 'package.json');
      assertGlobMatch('{**/package.json,**/project.json}', '/package.json');
      assertNoGlobMatch('{**/package.json,**/project.json}', 'xpackage.json');
    });

    // test('issue 41724') :355-369.
    test('issue 41724', () {
      assertGlobMatch('some/**/*.js', 'some/foo.js');
      assertGlobMatch('some/**/*.js', 'some/folder/foo.js');
      assertNoGlobMatch('some/**/*.js', 'something/foo.js');
      assertNoGlobMatch('some/**/*.js', 'something/folder/foo.js');

      assertGlobMatch('some/**/*', 'some/foo.js');
      assertGlobMatch('some/**/*', 'some/folder/foo.js');
      assertNoGlobMatch('some/**/*', 'something/foo.js');
    });

    // test('brace expansion') :371-470 (upstream braces do not nest, glob.ts:699).
    test('brace expansion', () {
      assertGlobMatch('*.{html,js}', 'foo.js');
      assertGlobMatch('*.{html,js}', 'foo.html');
      assertNoGlobMatch('*.{html,js}', 'folder/foo.js');
      assertNoGlobMatch('*.{html,js}', 'foo.jss');

      assertGlobMatch('*.{html}', 'foo.html');
      assertNoGlobMatch('*.{html}', 'foo.js');

      assertGlobMatch('{node_modules,testing}', 'node_modules');
      assertGlobMatch('{node_modules,testing}', 'testing');
      assertNoGlobMatch('{node_modules,testing}', 'node_module');

      for (final String path in <String>[
        'foo',
        'bar',
        'test/foo',
        'other/more/bar',
        '/foo',
        '/other/more/bar',
      ]) {
        assertGlobMatch('**/{foo,bar}', path);
      }
      assertNoGlobMatch('**/{foo,bar}', 'test/baz');

      for (final String path in <String>[
        'foo',
        'bar',
        'bar/',
        'foo/test',
        'bar/other/more/',
      ]) {
        assertGlobMatch('{foo,bar}/**', path);
      }
      assertNoGlobMatch('{foo,bar}/**', 'baz/foo');

      for (final String path in <String>[
        'foo.js',
        'testing/foo.js',
        r'testing\foo.js',
        r'\testing\foo.js',
        r'C:\testing\foo.js',
        'foo.d.ts',
        r'C:\testing\foo.d.ts',
      ]) {
        assertGlobMatch('{**/*.d.ts,**/*.js}', path);
      }
      assertNoGlobMatch('{**/*.d.ts,**/*.js}', 'foo.d');
      assertNoGlobMatch('{**/*.d.ts,**/*.js}', r'C:\testing\foo.d');

      assertGlobMatch('{**/*.d.ts,**/*.js,path/simple.jgs}', 'path/simple.jgs');
      assertNoGlobMatch(
        '{**/*.d.ts,**/*.js,path/simple.jgs}',
        '/path/simple.jgs',
      );

      assertGlobMatch('{**/*.d.ts,**/*.js,foo.[0-9]}', 'foo.5');
      assertNoGlobMatch('{**/*.d.ts,**/*.js,foo.[0-9]}', 'bar.5');
      assertNoGlobMatch('{**/*.d.ts,**/*.js,foo.[0-9]}', 'foo.f');

      assertGlobMatch('prefix/{**/*.d.ts,**/*.js,foo.[0-9]}', 'prefix/foo.5');
      assertGlobMatch(
        'prefix/{**/*.d.ts,**/*.js,foo.[0-9]}',
        'prefix/a/b/foo.d.ts',
      );
      assertNoGlobMatch(
        'prefix/{**/*.d.ts,**/*.js,foo.[0-9]}',
        '/prefix/foo.5',
      );
    });

    // test('brackets') :529-583.
    test('brackets', () {
      assertGlobMatch('foo.[0-9]', 'foo.5');
      assertGlobMatch('foo.[0-9]', 'foo.8');
      assertNoGlobMatch('foo.[0-9]', 'bar.5');
      assertNoGlobMatch('foo.[0-9]', 'foo.f');

      assertNoGlobMatch('foo.[^0-9]', 'foo.5');
      assertGlobMatch('foo.[^0-9]', 'foo.f');

      assertNoGlobMatch('foo.[!0-9]', 'foo.5');
      assertNoGlobMatch('foo.[!0-9]', 'foo.8');
      assertGlobMatch('foo.[!0-9]', 'foo.f');

      assertNoGlobMatch('foo.[0!^*?]', 'foo.5');
      for (final String ch in <String>['0', '!', '^', '*', '?']) {
        assertGlobMatch('foo.[0!^*?]', 'foo.$ch');
      }

      assertNoGlobMatch('foo[/]bar', 'foo/bar');
      assertGlobMatch('foo.[[]', 'foo.[');
      assertGlobMatch('foo.[]]', 'foo.]');
      assertGlobMatch('foo.[][!]', 'foo.]');
      assertGlobMatch('foo.[][!]', 'foo.[');
      assertGlobMatch('foo.[][!]', 'foo.!');
      assertGlobMatch('foo.[]-]', 'foo.]');
      assertGlobMatch('foo.[]-]', 'foo.-');
    });

    // test('full path') :585, test('ending path') :589, test('prefix agnostic') :593.
    test('full path, ending path, prefix agnostic', () {
      assertGlobMatch('testing/this/foo.txt', 'testing/this/foo.txt');
      assertGlobMatch(
        '**/testing/this/foo.txt',
        'some/path/testing/this/foo.txt',
      );

      for (final String path in <String>[
        'foo.js',
        '/foo.js',
        r'\foo.js',
        'testing/foo.js',
        r'testing\foo.js',
        r'C:\testing\foo.js',
      ]) {
        assertGlobMatch('**/*.js', path);
      }
      assertGlobMatch('**/foo.js', 'foo.js');
      assertGlobMatch('**/foo.js', '/foo.js');
      assertGlobMatch('**/foo.js', r'\foo.js');
      assertGlobMatch('**/foo.js', 'testing/foo.js');
      assertGlobMatch('**/foo.js', r'testing\foo.js');
      assertGlobMatch('**/foo.js', r'C:\testing\foo.js');
      assertNoGlobMatch('**/foo.js', 'C:/testing/foo.ts');
      assertNoGlobMatch('**/foo.js', 'testing.js/foo');
      assertNoGlobMatch('**/foo.js', r'testing.js\foo');
    });

    // test('invalid glob') :697-701, test('falsy expression/pattern') :850-855,
    // test('falsy path') :857-870.
    test('invalid glob and falsy pattern/path', () {
      assertNoGlobMatch('**/*(.js', 'foo.js');
      assertGlobMatch('**/*(.js', 'foo(.js');
      assertNoGlobMatch('', 'foo');
      assertNoGlobMatch(null, 'foo');
      assertNoGlobMatch('foo', '');
      assertNoGlobMatch('**/*.j?', '');
      assertNoGlobMatch('**/foo', '');
      assertNoGlobMatch('{**/baz,**/foo}', '');
      assertNoGlobMatch('{**/*.baz,**/*.foo}', '');
    });

    // test('expression with non-trivia glob (issue 144458)') :731-754.
    test('expression with non-trivia glob (issue 144458)', () {
      const String pattern = '**/p*';
      for (final String path in <String>[
        'foo/barp',
        'foo/bar/ap',
        'ap',
        'foo/barp1',
        'foo/bar/ap1',
        '/foo/barp',
        '/foo/bar/ap1',
      ]) {
        assertNoGlobMatch(pattern, path);
      }
      for (final String path in <String>[
        'foo/pbar',
        '/foo/pbar',
        'foo/bar/pa',
        '/p',
      ]) {
        assertGlobMatch(pattern, path);
      }
    });

    // test('trailing slash') :949-961 (match without basename argument).
    test('trailing slash', () {
      assertGlobMatch('**/foo/', 'bar/foo');
      assertNoGlobMatch('**/foo/', 'bar/baz');
      assertGlobMatch('**/*.foo/', 'bar/file.foo');
      assertNoGlobMatch('**/*.foo/', 'bar/file.baz');
      assertGlobMatch('{**/foo/,**/abc/}', 'bar/foo');
      assertGlobMatch('{**/foo/,**/abc/}', 'bar/abc');
      assertNoGlobMatch('{**/foo/,**/abc/}', 'bar/baz');
    });

    // test('caseInsensitiveMatch') :1208-1233.
    test('caseInsensitiveMatch', () {
      assertNoGlobMatch('PATH/FOO.js', 'path/foo.js');
      assertGlobMatch('PATH/FOO.js', 'path/foo.js', ignoreCase: true);
      // T1
      assertNoGlobMatch('**/*.JS', 'bar/foo.js');
      assertGlobMatch('**/*.JS', 'bar/foo.js', ignoreCase: true);
      // T2
      assertNoGlobMatch('**/package', 'bar/Package');
      assertGlobMatch('**/package', 'bar/Package', ignoreCase: true);
      // T3
      assertNoGlobMatch('{**/*.JS,**/*.TS}', 'bar/foo.ts');
      assertGlobMatch('{**/*.JS,**/*.TS}', 'bar/foo.ts', ignoreCase: true);
      assertNoGlobMatch('{**/BAR,**/BAZ}', 'bar');
      assertGlobMatch('{**/BAR,**/BAZ}', 'bar', ignoreCase: true);
      // T4
      assertNoGlobMatch('**/FOO/Bar', 'bar/foo/bar');
      assertGlobMatch('**/FOO/Bar', 'bar/foo/bar', ignoreCase: true);
      // T5
      assertNoGlobMatch('FOO/Bar', 'foo/bar');
      assertGlobMatch('FOO/Bar', 'foo/bar', ignoreCase: true);
      // Non-trivia regexp
      assertNoGlobMatch(
        'some/*/Random/*/Path.FILE',
        'some/very/random/unusual/path.file',
      );
      assertGlobMatch(
        'some/*/Random/*/Path.FILE',
        'some/very/random/unusual/path.file',
        ignoreCase: true,
      );
    });

    // test('URI match') :1164-1167.
    test('URI match', () {
      final String uriString = Uri.parse(
        'scheme://super/duper/long/some/file.md',
      ).toString();
      assertGlobMatch('scheme:/**/*.md', uriString);
    });
  });

  // Relative-pattern cases from `glob.test.ts` (lines 1059-1162).
  group('glob.test.ts — relative patterns', () {
    test('relative pattern - glob star (:1059-1075)', () {
      const RelativePattern p = RelativePattern(
        base: '/DNXConsoleApp/foo',
        pattern: '**/*.cs',
      );
      expect(matchGlobPattern(p, '/DNXConsoleApp/foo/Program.cs'), isTrue);
      expect(matchGlobPattern(p, '/DNXConsoleApp/foo/bar/Program.cs'), isTrue);
      expect(matchGlobPattern(p, '/DNXConsoleApp/foo/Program.ts'), isFalse);
      expect(matchGlobPattern(p, '/DNXConsoleApp/Program.cs'), isFalse);
      expect(
        matchGlobPattern(p, '/other/DNXConsoleApp/foo/Program.cs'),
        isFalse,
      );
    });

    test('relative pattern - single star (:1077-1093)', () {
      const RelativePattern p = RelativePattern(
        base: '/DNXConsoleApp/foo',
        pattern: '*.cs',
      );
      expect(matchGlobPattern(p, '/DNXConsoleApp/foo/Program.cs'), isTrue);
      expect(matchGlobPattern(p, '/DNXConsoleApp/foo/bar/Program.cs'), isFalse);
      expect(matchGlobPattern(p, '/DNXConsoleApp/foo/Program.ts'), isFalse);
      expect(matchGlobPattern(p, '/DNXConsoleApp/Program.cs'), isFalse);
      expect(
        matchGlobPattern(p, '/other/DNXConsoleApp/foo/Program.cs'),
        isFalse,
      );
    });

    test('relative pattern - single star with path (:1095-1105)', () {
      const RelativePattern p = RelativePattern(
        base: '/DNXConsoleApp/foo',
        pattern: 'something/*.cs',
      );
      expect(
        matchGlobPattern(p, '/DNXConsoleApp/foo/something/Program.cs'),
        isTrue,
      );
      expect(matchGlobPattern(p, '/DNXConsoleApp/foo/Program.cs'), isFalse);
    });

    test('relative pattern - single star alone (:1107-1117)', () {
      const RelativePattern p = RelativePattern(
        base: '/DNXConsoleApp/foo/something/Program.cs',
        pattern: '*',
      );
      expect(
        matchGlobPattern(p, '/DNXConsoleApp/foo/something/Program.cs'),
        isTrue,
      );
      expect(matchGlobPattern(p, '/DNXConsoleApp/foo/Program.cs'), isFalse);
    });

    test('relative pattern - ignores case on macOS/Windows (:1119-1130)', () {
      const RelativePattern p = RelativePattern(
        base: '/DNXConsoleApp/foo',
        pattern: 'something/*.cs',
      );
      // macOS / Windows (`isLinux: false`, `ignoreCase` unset → `!isLinux`):
      expect(
        matchGlobPattern(
          p,
          '/dnxconsoleapp/foo/something/program.cs',
          isLinux: false,
        ),
        isTrue,
      );
      // Linux (`isLinux: true` → case-sensitive `isEqualOrParent`):
      expect(
        matchGlobPattern(
          p,
          '/dnxconsoleapp/foo/something/program.cs',
          isLinux: true,
        ),
        isFalse,
      );
      // Explicit `ignoreCase: true` also makes the pattern chars case-insensitive.
      const RelativePattern upperPattern = RelativePattern(
        base: '/DNXConsoleApp/foo',
        pattern: 'SOMETHING/*.CS',
      );
      expect(
        matchGlobPattern(upperPattern, '/dnxconsoleapp/foo/something/a.cs'),
        isFalse,
      );
      expect(
        matchGlobPattern(
          upperPattern,
          '/dnxconsoleapp/foo/something/a.cs',
          ignoreCase: true,
        ),
        isTrue,
      );
      // Sibling directory with a common string prefix (`foobar` vs `foo`) is
      // not a parent directory (`extpath.ts:260-265` separator check).
      expect(
        matchGlobPattern(p, '/DNXConsoleApp/foobar/something/a.cs'),
        isFalse,
      );
    });

    test(
      'relative pattern - trailing slash / backslash (#162498, :1132-1146)',
      () {
        expect(
          matchGlobPattern(
            const RelativePattern(base: '/', pattern: 'foo.cs'),
            '/foo.cs',
          ),
          isTrue,
        );
        expect(
          matchGlobPattern(
            const RelativePattern(base: '/bar/', pattern: 'foo.cs'),
            '/bar/foo.cs',
          ),
          isTrue,
        );
        // Windows separator override.
        expect(
          matchGlobPattern(
            const RelativePattern(base: r'C:\bar\', pattern: 'foo.cs'),
            r'C:\bar\foo.cs',
            separator: r'\',
          ),
          isTrue,
        );
        expect(
          matchGlobPattern(
            const RelativePattern(
              base: r'C:\DNXConsoleApp\foo',
              pattern: '**/*.cs',
            ),
            r'C:\DNXConsoleApp\foo\bar\Program.cs',
            separator: r'\',
          ),
          isTrue,
        );
      },
    );

    test('relative pattern - #57475 (:1152-1162)', () {
      const RelativePattern p = RelativePattern(
        base: '/DNXConsoleApp/foo',
        pattern: 'styles/style.css',
      );
      expect(
        matchGlobPattern(p, '/DNXConsoleApp/foo/styles/style.css'),
        isTrue,
      );
      expect(matchGlobPattern(p, '/DNXConsoleApp/foo/Program.cs'), isFalse);
      expect(
        matchGlobPattern(p, '/DNXConsoleApp/foo/x/styles/style.css'),
        isFalse,
      );
    });

    test(
      'RelativePattern value equality and whitespace trim (glob.ts:351)',
      () {
        expect(
          const RelativePattern(base: '/a', pattern: '*.js'),
          const RelativePattern(base: '/a', pattern: '*.js'),
        );
        expect(
          const RelativePattern(base: '/a', pattern: '*.js'),
          isNot(const RelativePattern(base: '/a', pattern: '*.ts')),
        );
        expect(matchGlobPattern('  **/*.fb  ', '/x/a.fb'), isTrue);
        expect(matchGlobPattern('   ', '/x/a.fb'), isFalse);
        expect(matchGlobPattern('   ', ''), isTrue);
      },
    );
  });
}
