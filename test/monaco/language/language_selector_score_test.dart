// Upstream-derived tests for the LanguageSelector scoring model and the
// registry's exclusive-selector handling.
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/common/languageSelector.ts:10-27` — `LanguageFilter`
//     (`language?`, `scheme?`, `pattern?`, `notebookType?`,
//      `hasAccessToAllModels?`, `exclusive?`, `isBuiltin?`) and
//     `LanguageSelector = string | LanguageFilter | ReadonlyArray<...>`;
//   * `languageSelector.ts:29-133` — `score(selector, candidateUri,
//     candidateLanguage, candidateIsSynchronized, candidateNotebookUri,
//     candidateNotebookType)`: array → max individual (short-circuit on 10);
//     string: !synchronized → 0, `'*'` → 5, equal language → 10, else 0;
//     filter: !synchronized && !hasAccessToAllModels → 0; notebookType filter
//     uses the notebook URI; scheme equal → 10 / `'*'` → 5 / else 0; language
//     equal → 10 / `'*'` → max(ret, 5) / else 0; notebookType equal → 10 /
//     `'*'` && candidateNotebookType defined → max(ret, 5) / else 0; pattern
//     match fsPath → 10 / else 0; return ret;
//   * `languageSelector.ts:136-144` — `targetsNotebooks(selector)`;
//   * `languageSelector.ts:146-159` — `selectLanguageIds(selector, into)`;
//   * `languageFeatureRegistry.ts:19-27` — `isExclusive(selector)`: string
//     false, array `every(isExclusive)`, filter `Boolean(exclusive)`;
//   * `languageFeatureRegistry.ts:171-207` — `_updateScores`: each entry's
//     `_score = score(...)`; a matching exclusive selector (`isExclusive &&
//     _score > 0`) zeroes every other score and takes 1000;
//   * `languageFeatureRegistry.ts:112-120,162-166` — only `_score > 0` entries
//     are returned by `all(model)` / `ordered(model)`;
//   * `languageFeatureRegistry.ts:126-132` — `registeredLanguageIds`;
//   * `languageFeatureRegistry.ts:210-232` — `_compareByScoreAndTime`: higher
//     `_score` first, then non-builtin before builtin, then later `_time`
//     first;
//   * `src/vs/editor/common/model.ts:1629-1633` — `shouldSynchronizeModel`.
//
// The port's `LanguageSelector.score(...)` mirrors `score(...)` (candidate
// URI is the port's `Uri?`, pattern is a `RegExp` matched against the fs path,
// so glob patterns from upstream are modelled as regexes). The registry's
// candidate-aware `*ForCandidate` methods mirror `ordered(model)` /
// `orderedGroups(model)` / `has(model)` with the exclusive takeover; the legacy
// language-id-only methods (`providersFor(languageId)`, ...) keep the
// registration `priority` as score.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';

void main() {
  group('LanguageSelector.score — string / wildcard', () {
    // languageSelector.ts:20-33, 45-60, 86-99 (languageSelector.test.ts:20-33,
    // 86-99).
    test('star language and literal language', () {
      expect(
        const LanguageSelector.language('*').score(candidateLanguage: 'farboo'),
        5,
      );
      expect(
        const LanguageSelector.language('farboo')
            .score(candidateLanguage: 'farboo'),
        10,
      );
      expect(
        const LanguageSelector.language('farboo')
            .score(candidateLanguage: 'other'),
        0,
      );
      // `'*'` also scores 5 against any URI scheme.
      expect(
        const LanguageSelector.language('*').score(
          candidateLanguage: 'farboo',
          candidateUri: Uri.parse('foo:bar'),
        ),
        5,
      );
      expect(
        LanguageSelector.filter(language: '*')
            .score(candidateLanguage: 'farboo'),
        5,
      );
    });

    test('not synchronized scores 0 for string selectors', () {
      // languageSelector.test.ts:86-95: !candidateIsSynchronized → 0.
      expect(
        const LanguageSelector.language('javascript').score(
          candidateLanguage: 'javascript',
          candidateIsSynchronized: false,
        ),
        0,
      );
      expect(
        const LanguageSelector.language('*').score(
          candidateLanguage: 'javascript',
          candidateIsSynchronized: false,
        ),
        0,
      );
      expect(
        const LanguageSelector.language('fooLang').score(
          candidateLanguage: 'javascript',
          candidateIsSynchronized: false,
        ),
        0,
      );
    });

    test('empty / unspecified filter scores 0', () {
      // languageSelector.test.ts:20-25: `{}` and undefined/null/'' → 0.
      expect(
        const LanguageSelector.filter().score(candidateLanguage: 'farboo'),
        0,
      );
      expect(
        const LanguageSelector.any(<LanguageSelector>[])
            .score(candidateLanguage: 'farboo'),
        0,
      );
    });
  });

  group('LanguageSelector.score — filter fields', () {
    // languageSelector.test.ts:35-50 (default schemes), 52-72 (filters).
    test('scheme: equal → 10, wildcard → 5, mismatch → 0', () {
      const LanguageSelector defaultScheme = LanguageSelector.filter(
        language: 'farboo',
        scheme: 'git',
      );
      expect(
        defaultScheme.score(
          candidateLanguage: 'farboo',
          candidateUri: Uri.parse('git:foo/file.txt'),
        ),
        10,
      );
      expect(
        defaultScheme.score(
          candidateLanguage: 'farboo',
          candidateUri: Uri.parse('file:///foo/file.txt'),
        ),
        0,
      );
      const LanguageSelector wildcardScheme = LanguageSelector.filter(
        scheme: '*',
      );
      expect(
        wildcardScheme.score(
          candidateLanguage: 'farboo',
          candidateUri: Uri.parse('git:foo/file.txt'),
        ),
        5,
      );
      const LanguageSelector exactScheme = LanguageSelector.filter(
        scheme: 'git',
      );
      expect(
        exactScheme.score(
          candidateLanguage: 'farboo',
          candidateUri: Uri.parse('git:foo/file.txt'),
        ),
        10,
      );
      // A nil URI cannot satisfy a scheme filter.
      expect(defaultScheme.score(candidateLanguage: 'farboo'), 0);
      // An empty scheme string is falsy upstream, i.e. no scheme constraint
      // (`languageSelector.test.ts:42`: `{ language: 'farboo', scheme: '' }`
      // scores 10 on a `git:` URI).
      expect(
        const LanguageSelector.filter(language: 'farboo', scheme: '').score(
          candidateLanguage: 'farboo',
          candidateUri: Uri.parse('git:foo/file.txt'),
        ),
        10,
      );
    });

    test('language: equal → 10, wildcard → 5, mismatch → 0', () {
      const LanguageSelector match = LanguageSelector.filter(
        language: 'farboo',
        scheme: 'file',
      );
      expect(
        match.score(
          candidateLanguage: 'farboo',
          candidateUri: Uri.parse('file:///testbed/file.fb'),
        ),
        10,
      );
      const LanguageSelector fail = LanguageSelector.filter(
        language: 'farboo',
        scheme: 'http',
      );
      expect(
        fail.score(
          candidateLanguage: 'farboo',
          candidateUri: Uri.parse('file:///testbed/file.fb'),
        ),
        0,
      );
      expect(
        const LanguageSelector.filter(language: '*').score(
          candidateLanguage: 'farboo',
          candidateUri: Uri.parse('file:///testbed/file.fb'),
        ),
        5,
      );
    });

    test('hasAccessToAllModels bypasses the synchronized guard', () {
      // languageSelector.test.ts:86-99.
      const LanguageSelector plain = LanguageSelector.filter(
        language: 'javascript',
        scheme: 'file',
      );
      expect(
        plain.score(
          candidateLanguage: 'javascript',
          candidateUri: Uri.parse('file:///my/file.js'),
          candidateIsSynchronized: false,
        ),
        0,
      );
      const LanguageSelector allModels = LanguageSelector.filter(
        language: 'javascript',
        scheme: 'file',
        hasAccessToAllModels: true,
      );
      expect(
        allModels.score(
          candidateLanguage: 'javascript',
          candidateUri: Uri.parse('file:///my/file.js'),
          candidateIsSynchronized: false,
        ),
        10,
      );
      // Wildcard language with hasAccessToAllModels scores 5 while unsynced.
      expect(
        const LanguageSelector.filter(
          language: '*',
          hasAccessToAllModels: true,
        ).score(
          candidateLanguage: 'javascript',
          candidateIsSynchronized: false,
        ),
        5,
      );
    });

    test('notebookType: equal → 10, wildcard → 5, no notebook → 0', () {
      // languageSelector.test.ts:101-116, 158-175.
      final Uri cellUri = Uri.parse(
        'vscode-notebook-cell:///my/file.js#blabla',
      );
      final Uri notebookUri = Uri.parse('file:///my/file.js');
      const LanguageSelector notebookMatcher = LanguageSelector.filter(
        notebookType: 'fooBook',
      );
      expect(
        notebookMatcher.score(
          candidateLanguage: 'javascript',
          candidateUri: cellUri,
          candidateNotebookUri: notebookUri,
          candidateNotebookType: 'fooBook',
        ),
        10,
      );
      const LanguageSelector notebookAll = LanguageSelector.filter(
        notebookType: 'fooBook',
        language: 'javascript',
        scheme: 'file',
      );
      expect(
        notebookAll.score(
          candidateLanguage: 'javascript',
          candidateUri: cellUri,
          candidateNotebookUri: notebookUri,
          candidateNotebookType: 'fooBook',
        ),
        10,
      );
      expect(
        const LanguageSelector.filter(notebookType: '*', language: '*').score(
          candidateLanguage: 'javascript',
          candidateUri: cellUri,
          candidateNotebookUri: notebookUri,
          candidateNotebookType: 'fooBook',
        ),
        5,
      );
      expect(
        const LanguageSelector.filter(
          notebookType: '*',
          language: 'javascript',
        ).score(
          candidateLanguage: 'javascript',
          candidateUri: cellUri,
          candidateNotebookUri: notebookUri,
          candidateNotebookType: 'fooBook',
        ),
        10,
      );
      // Notebook type without a notebook candidate → 0.
      expect(
        const LanguageSelector.filter(language: 'bat', notebookType: '*').score(
          candidateLanguage: 'bat',
          candidateUri: Uri.parse('file:///my/file.bat'),
        ),
        0,
      );
    });

    test('pattern matches the candidate fs path (regex port of glob)', () {
      // languageSelector.test.ts:58-61, 137-156: **/*.fb on file.fb is 10,
      // on foo:bar is 0.
      final LanguageSelector fbPattern = LanguageSelector.filter(
        pattern: RegExp(r'\.fb$'),
      );
      expect(
        fbPattern.score(
          candidateLanguage: 'farboo',
          candidateUri: Uri.parse('file:///testbed/file.fb'),
        ),
        10,
      );
      expect(
        fbPattern.score(
          candidateLanguage: 'farboo',
          candidateUri: Uri.parse('foo:bar'),
        ),
        0,
      );
      // pattern + matching scheme still 10; pattern + wrong scheme 0.
      final LanguageSelector patternAndScheme = LanguageSelector.filter(
        pattern: RegExp(r'\.fb$'),
        scheme: 'file',
      );
      expect(
        patternAndScheme.score(
          candidateLanguage: 'farboo',
          candidateUri: Uri.parse('file:///testbed/file.fb'),
        ),
        10,
      );
      expect(
        patternAndScheme.score(
          candidateLanguage: 'farboo',
          candidateUri: Uri.parse('http://testbed/file.fb'),
        ),
        0,
      );
      // Issue #149363: scheme vscode-notebook-cell + pattern + language.
      final LanguageSelector snippetChoices = LanguageSelector.filter(
        scheme: 'vscode-notebook-cell',
        pattern: RegExp(RegExp.escape('/some/path/file.py')),
        language: 'python',
      );
      expect(
        snippetChoices.score(
          candidateLanguage: 'python',
          candidateUri: Uri.parse('vscode-notebook-cell:///some/path/file.py'),
          candidateNotebookUri: Uri.parse('file:///some/path/file.py'),
          candidateNotebookType: 'jupyter',
        ),
        10,
      );
      // Adding notebookType makes the pattern run against the notebook URI.
      final LanguageSelector snippetNotebook = LanguageSelector.filter(
        scheme: 'vscode-notebook-cell',
        pattern: RegExp(RegExp.escape('/some/path/file.py')),
        language: 'python',
        notebookType: 'jupyter',
      );
      expect(
        snippetNotebook.score(
          candidateLanguage: 'python',
          candidateUri: Uri.parse('vscode-notebook-cell:///some/path/file.py'),
          candidateNotebookUri: Uri.parse('file:///some/path/file.py'),
          candidateNotebookType: 'jupyter',
        ),
        0,
      );
    });

    test('windows drive path and UNC fsPath (uri.ts:636-661)', () {
      // languageSelector.test.ts:137-145, 147-156.
      expect(
        LanguageSelector.filter(pattern: RegExp(r'\.interface\.json$')).score(
          candidateLanguage: 'json',
          candidateUri: Uri.parse(
            'file:///C:/Users/zlhe/Desktop/test.interface.json',
          ),
        ),
        10,
      );
      expect(
        LanguageSelector.filter(pattern: RegExp(r'c:/Users/zlhe/.*')).score(
          candidateLanguage: 'json',
          candidateUri: Uri.parse(
            'file:///C:/Users/zlhe/Desktop/test.interface.json',
          ),
        ),
        10,
      );
    });
  });

  group('LanguageSelector.score — arrays', () {
    test('array score is max of filters, early return on 10', () {
      // languageSelector.test.ts:74-84.
      final LanguageSelector match = LanguageSelector.filter(
        language: 'farboo',
        scheme: 'file',
      );
      final LanguageSelector fail = LanguageSelector.filter(
        language: 'farboo',
        scheme: 'http',
      );
      final Uri uri = Uri.parse('file:///testbed/file.fb');
      expect(match.score(candidateLanguage: 'farboo', candidateUri: uri), 10);
      expect(fail.score(candidateLanguage: 'farboo', candidateUri: uri), 0);
      expect(
        LanguageSelector.any(<LanguageSelector>[match, fail])
            .score(candidateLanguage: 'farboo', candidateUri: uri),
        10,
      );
      expect(
        LanguageSelector.any(<LanguageSelector>[fail, fail])
            .score(candidateLanguage: 'farboo', candidateUri: uri),
        0,
      );
      expect(
        LanguageSelector.any(<LanguageSelector>[
          const LanguageSelector.language('farboo'),
          const LanguageSelector.language('*'),
        ]).score(candidateLanguage: 'farboo', candidateUri: uri),
        10,
      );
      expect(
        LanguageSelector.any(<LanguageSelector>[
          const LanguageSelector.language('*'),
          const LanguageSelector.language('farboo'),
        ]).score(candidateLanguage: 'farboo', candidateUri: uri),
        10,
      );
    });

    test('array with wildcard-only entries scores 5', () {
      // languageSelector.test.ts:63-71, 95-99.
      final Uri uri = Uri.parse('git:/my/file.js');
      expect(
        LanguageSelector.any(<LanguageSelector>[
          const LanguageSelector.language('fooLang'),
          const LanguageSelector.language('*'),
        ]).score(candidateLanguage: 'javascript', candidateUri: uri),
        5,
      );
      // Unsynced: string '*' is 0, a hasAccessToAllModels wildcard is 5.
      expect(
        LanguageSelector.any(<LanguageSelector>[
          const LanguageSelector.language('fooLang'),
          const LanguageSelector.language('*'),
          const LanguageSelector.language('*', hasAccessToAllModels: true),
        ]).score(
          candidateLanguage: 'javascript',
          candidateIsSynchronized: false,
        ),
        5,
      );
    });

    test('empty array scores 0 and is vacuously exclusive', () {
      const LanguageSelector empty = LanguageSelector.any(<LanguageSelector>[]);
      expect(empty.score(candidateLanguage: 'dart'), 0);
      // languageFeatureRegistry.ts:23-24: array every(isExclusive), vacuous.
      expect(empty.isExclusive, isTrue);
    });
  });

  group('targetsNotebooks / isExclusive / collectLanguageIds', () {
    test('targetsNotebooks: string false, filter notebookType, array some', () {
      // languageSelector.ts:136-144.
      expect(const LanguageSelector.language('dart').targetsNotebooks, isFalse);
      expect(
        const LanguageSelector.language(
          'dart',
          notebookType: 'jupyter',
        ).targetsNotebooks,
        isTrue,
      );
      expect(
        LanguageSelector.any(<LanguageSelector>[
          const LanguageSelector.language('dart'),
          const LanguageSelector.language('python', notebookType: 'jupyter'),
        ]).targetsNotebooks,
        isTrue,
      );
      expect(
        LanguageSelector.any(<LanguageSelector>[
          const LanguageSelector.language('dart'),
          const LanguageSelector.language('python'),
        ]).targetsNotebooks,
        isFalse,
      );
    });

    test('isExclusive: filter flag, array every', () {
      // languageFeatureRegistry.ts:19-27.
      expect(const LanguageSelector.language('dart').isExclusive, isFalse);
      expect(
        const LanguageSelector.language('dart', exclusive: true).isExclusive,
        isTrue,
      );
      expect(
        LanguageSelector.filter(language: 'dart', exclusive: true).isExclusive,
        isTrue,
      );
      expect(
        LanguageSelector.any(<LanguageSelector>[
          const LanguageSelector.language('dart', exclusive: true),
          const LanguageSelector.language('json', exclusive: true),
        ]).isExclusive,
        isTrue,
      );
      expect(
        LanguageSelector.any(<LanguageSelector>[
          const LanguageSelector.language('dart', exclusive: true),
          const LanguageSelector.language('json'),
        ]).isExclusive,
        isFalse,
      );
    });

    test('registeredLanguageIds mirrors selectLanguageIds', () {
      // languageSelector.ts:146-159, languageSelector.test.ts:177-198.
      final LanguageFeatureRegistry<String> registry =
          LanguageFeatureRegistry<String>();
      registry.register(
        selector: const LanguageSelector.language('typescript'),
        provider: 'ts',
      );
      registry.register(
        selector: const LanguageSelector.filter(
          language: 'python',
          scheme: 'file',
        ),
        provider: 'py',
      );
      registry.register(
        selector: LanguageSelector.filter(scheme: 'untitled'),
        provider: 'scheme-only',
      );
      registry.register(
        selector: LanguageSelector.any(<LanguageSelector>[
          const LanguageSelector.language('javascript'),
          const LanguageSelector.language('css'),
          LanguageSelector.filter(scheme: 'untitled'),
        ]),
        provider: 'array',
      );
      expect(registry.registeredLanguageIds, <String>{
        'typescript',
        'python',
        'javascript',
        'css',
      });
      expect(registry.registeredLanguageIds.contains('untitled'), isFalse);
      // A wildcard selector contributes the literal '*'.
      registry.register(
        selector: const LanguageSelector.language('*'),
        provider: 'star',
      );
      expect(registry.registeredLanguageIds.contains('*'), isTrue);
    });
  });

  group('LanguageFeatureRegistry candidate scoring', () {
    // languageFeatureRegistry.ts:171-207: _score = score(...), _compareByScoreAndTime.
    test('schema: exact language scores 10, wildcard 5, unsynced 0', () {
      final LanguageFeatureRegistry<String> registry =
          LanguageFeatureRegistry<String>();
      registry.register(
        selector: const LanguageSelector.language('farboo'),
        provider: 'exact',
      );
      registry.register(
        selector: const LanguageSelector.language('*'),
        provider: 'wildcard',
      );
      registry.register(
        selector: const LanguageSelector.language('other'),
        provider: 'mismatch',
      );
      const LanguageFeatureCandidate candidate = LanguageFeatureCandidate(
        languageId: 'farboo',
        uri: null,
      );
      expect(registry.providersForCandidate(candidate), <String>[
        'exact',
        'wildcard',
      ]);
      expect(
        registry
            .orderedEntriesForCandidate(candidate)
            .map((LanguageFeatureEntry<String> e) => e.score),
        <int?>[10, 5],
      );
      // Not synchronized → all language filters score 0.
      expect(
        registry.providersForCandidate(
          const LanguageFeatureCandidate(
            languageId: 'farboo',
            isSynchronized: false,
          ),
        ),
        isEmpty,
      );
    });

    test('scheme filters score per candidate URI scheme', () {
      final LanguageFeatureRegistry<String> registry =
          LanguageFeatureRegistry<String>();
      registry.register(
        selector: const LanguageSelector.filter(
          language: 'farboo',
          scheme: 'file',
        ),
        provider: 'file-scheme',
      );
      registry.register(
        selector: const LanguageSelector.language('farboo'),
        provider: 'no-scheme',
      );
      registry.register(
        selector: const LanguageSelector.filter(
          language: 'farboo',
          scheme: 'http',
        ),
        provider: 'http-scheme',
      );
      final LanguageFeatureCandidate fileCandidate = LanguageFeatureCandidate(
        languageId: 'farboo',
        uri: Uri.parse('file:///testbed/file.fb'),
      );
      // Both the exact-language filter and the file-scheme filter score 10;
      // equal scores sort later registration first (`_time` desc).
      expect(registry.providersForCandidate(fileCandidate), <String>[
        'no-scheme',
        'file-scheme',
      ]);
      expect(
        registry
            .orderedEntriesForCandidate(fileCandidate)
            .map((LanguageFeatureEntry<String> e) => e.provider),
        <String>['no-scheme', 'file-scheme'],
      );
      expect(
        registry
            .orderedEntriesForCandidate(fileCandidate)
            .map((LanguageFeatureEntry<String> e) => e.score),
        <int?>[10, 10],
      );
      // `http-scheme` was registered last; both `no-scheme` and `http-scheme`
      // score 10 for an http URI, so later registration first (`_time` desc).
      expect(
        registry.providersForCandidate(
          LanguageFeatureCandidate(
            languageId: 'farboo',
            uri: Uri.parse('http://host/file.fb'),
          ),
        ),
        <String>['http-scheme', 'no-scheme'],
      );
    });

    test('scheme wildcard scores 5, lower than an exact-language 10', () {
      final LanguageFeatureRegistry<String> registry =
          LanguageFeatureRegistry<String>();
      registry.register(
        selector: const LanguageSelector.filter(scheme: '*'),
        provider: 'scheme-wildcard',
      );
      registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: 'language',
      );
      registry.register(
        selector: const LanguageSelector.filter(language: '*'),
        provider: 'language-wildcard',
      );
      expect(
        registry.providersForCandidate(
          LanguageFeatureCandidate(
            languageId: 'dart',
            uri: Uri.parse('file:///a.dart'),
          ),
        ),
        <String>['language', 'language-wildcard', 'scheme-wildcard'],
      );
    });

    test('notebookType filters resolve the notebook via the candidate or '
        'the registry resolver', () {
      // languageFeatureRegistry.ts:171-179: _notebookInfoResolver(model.uri).
      final Uri cellUri = Uri.parse(
        'vscode-notebook-cell:///my/file.js#blabla',
      );
      final LanguageFeatureRegistry<String> registry =
          LanguageFeatureRegistry<String>(
            notebookInfoResolver: (Uri uri) =>
                uri.toString() == cellUri.toString()
                ? LanguageFeatureRegistryTestHooks.notebookInfo
                : null,
          );
      registry.register(
        selector: const LanguageSelector.filter(notebookType: 'fooBook'),
        provider: 'notebook',
      );
      registry.register(
        selector: const LanguageSelector.language('javascript'),
        provider: 'language',
      );
      // notebookType 'fooBook' scores 10 and language 'javascript' scores 10;
      // equal scores: later registration ('language') first.
      expect(
        registry.providersForCandidate(
          LanguageFeatureCandidate(languageId: 'javascript', uri: cellUri),
        ),
        <String>['language', 'notebook'],
      );
      // Without a notebook candidate (not a cell URI) the notebook filter is 0.
      expect(
        registry.providersForCandidate(
          LanguageFeatureCandidate(
            languageId: 'javascript',
            uri: Uri.parse('file:///my/file.js'),
          ),
        ),
        <String>['language'],
      );
    });

    test('hasAccessToAllModels matches an unsynchronized candidate', () {
      final LanguageFeatureRegistry<String> registry =
          LanguageFeatureRegistry<String>();
      registry.register(
        selector: const LanguageSelector.language('javascript'),
        provider: 'language',
      );
      registry.register(
        selector: const LanguageSelector.filter(
          language: 'javascript',
          hasAccessToAllModels: true,
        ),
        provider: 'all-models',
      );
      expect(
        registry.providersForCandidate(
          const LanguageFeatureCandidate(
            languageId: 'javascript',
            isSynchronized: false,
          ),
        ),
        <String>['all-models'],
      );
    });

    test('hasProvidersForCandidate and golden groups', () {
      final LanguageFeatureRegistry<String> registry =
          LanguageFeatureRegistry<String>();
      registry.register(
        selector: const LanguageSelector.filter(language: '*'),
        provider: 'low',
      );
      registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: 'high',
      );
      final LanguageFeatureCandidate candidate = LanguageFeatureCandidate(
        languageId: 'dart',
        uri: Uri.parse('file:///a.dart'),
      );
      expect(registry.hasProvidersForCandidate(candidate), isTrue);
      expect(registry.highestPriorityGroupForCandidate(candidate), <String>[
        'high',
      ]);
      expect(registry.topPriorityProvidersForCandidate(candidate), <String>[
        'high',
      ]);
      // The wildcard language filter scores 5 for any language, so `rust` also
      // has a provider (the `low` wildcard), scored 5.
      expect(
        registry.providersForCandidate(
          const LanguageFeatureCandidate(languageId: 'rust'),
        ),
        <String>['low'],
      );
    });

    test('exclusive selector zeroes every other entry and scores 1000', () {
      // languageFeatureRegistry.ts:191-203.
      final LanguageFeatureRegistry<String> registry =
          LanguageFeatureRegistry<String>();
      registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: 'normal-10',
      );
      registry.register(
        selector: const LanguageSelector.language('dart', exclusive: true),
        provider: 'exclusive',
      );
      registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: 'later-normal',
      );
      final LanguageFeatureCandidate candidate = LanguageFeatureCandidate(
        languageId: 'dart',
        uri: null,
      );
      expect(registry.providersForCandidate(candidate), <String>['exclusive']);
      expect(
        registry
            .orderedEntriesForCandidate(candidate)
            .map((LanguageFeatureEntry<String> e) => e.score),
        <int?>[1000],
      );
      // A non-matching exclusive selector does not take over.
      expect(
        registry.providersForCandidate(
          const LanguageFeatureCandidate(languageId: 'rust'),
        ),
        isEmpty,
      );
      // Exclusive but unsynchronized (no hasAccessToAllModels) → score 0, no takeover.
      expect(
        registry.providersForCandidate(
          const LanguageFeatureCandidate(
            languageId: 'dart',
            isSynchronized: false,
          ),
        ),
        isEmpty,
      );
    });

    test(
      'the first matching exclusive selector in registration order wins',
      () {
        // Upstream _updateScores visits _entries in registration order and
        // breaks after the first matching exclusive entry (`:191-203`); the
        // registry's _entries preserve registration order (`:75`), so the
        // earlier-registered exclusive selector takes 1000 and the second is
        // zeroed.
        final LanguageFeatureRegistry<String> registry =
            LanguageFeatureRegistry<String>();
        registry.register(
          selector: const LanguageSelector.language('dart', exclusive: true),
          provider: 'exclusive-first',
        );
        registry.register(
          selector: const LanguageSelector.language('dart', exclusive: true),
          provider: 'exclusive-second',
        );
        expect(
          registry.providersForCandidate(
            const LanguageFeatureCandidate(languageId: 'dart'),
          ),
          <String>['exclusive-first'],
        );
      },
    );

    test('builtin de-prioritisation still applies among equal scores', () {
      // languageFeatureRegistry.ts:217-223.
      final LanguageFeatureRegistry<String> registry =
          LanguageFeatureRegistry<String>();
      registry.register(
        selector: const LanguageSelector.language('dart', isBuiltin: true),
        provider: 'builtin',
      );
      registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: 'non-builtin',
      );
      expect(
        registry.providersForCandidate(
          const LanguageFeatureCandidate(languageId: 'dart'),
        ),
        <String>['non-builtin', 'builtin'],
      );
      expect(
        registry
            .orderedEntriesForCandidate(
              const LanguageFeatureCandidate(languageId: 'dart'),
            )
            .map((LanguageFeatureEntry<String> e) => e.isBuiltin),
        <bool>[false, true],
      );
    });

    test('legacy explicit priority stays as the score when matched', () {
      // The port's pre-scoring callers pass priority 100 (LSP) / -1 (default
      // color provider) / -1000 (textual highlight provider).
      final LanguageFeatureRegistry<String> registry =
          LanguageFeatureRegistry<String>();
      registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: 'lsp-p100',
        priority: 100,
      );
      registry.register(
        selector: const LanguageSelector.filter(
          language: 'dart',
          scheme: 'file',
        ),
        provider: 'file-p0',
      );
      registry.register(
        selector: const LanguageSelector.filter(language: '*'),
        provider: 'fallback-p-1000',
        priority: -1000,
      );
      registry.register(
        selector: const LanguageSelector.language('*'),
        provider: 'wildcard-p0',
      );
      final LanguageFeatureCandidate candidate = LanguageFeatureCandidate(
        languageId: 'dart',
        uri: Uri.parse('file:///a.dart'),
      );
      expect(registry.providersForCandidate(candidate), <String>[
        'lsp-p100',
        'file-p0',
        'wildcard-p0',
        'fallback-p-1000',
      ]);
      expect(
        registry
            .orderedEntriesForCandidate(candidate)
            .map((LanguageFeatureEntry<String> e) => e.score),
        <int?>[100, 10, 5, -1000],
      );
      // The wildcard entries match `rust` too (score 5 / -1000); the
      // dart-specific priorities do not.
      expect(
        registry
            .orderedEntriesForCandidate(
              const LanguageFeatureCandidate(languageId: 'rust'),
            )
            .map((LanguageFeatureEntry<String> e) => e.provider),
        <String>['wildcard-p0', 'fallback-p-1000'],
      );
      // A priority-registered selector that does not match is not included
      // when nothing else matches.
      final LanguageFeatureRegistry<String> dartOnly =
          LanguageFeatureRegistry<String>();
      dartOnly.register(
        selector: const LanguageSelector.language('dart'),
        provider: 'p100',
        priority: 100,
      );
      expect(
        dartOnly.providersForCandidate(
          const LanguageFeatureCandidate(languageId: 'rust'),
        ),
        isEmpty,
      );
    });
  });
}

/// Shared notebook info for the resolver test.
abstract final class LanguageFeatureRegistryTestHooks {
  static final LanguageFeatureNotebookInfo notebookInfo =
      LanguageFeatureNotebookInfo(
        uri: Uri.parse('file:///my/file.js'),
        type: 'fooBook',
      );
}
