// Upstream-derived tests for the wave123 MON-CORE-01 gap:
// `monaco.languages.register` / `getLanguages` / `onLanguage` dynamic
// metadata registration (wave120's `Monaco.languages` registry was read-only
// built-in metadata).
//
// References (VS Code HEAD bfbf12b35b9 = 1.148.0):
//   * `src/vs/editor/standalone/browser/standaloneLanguages.ts:30-46`
//     `register(language)` → `ModesRegistry.registerLanguage(language)` (void,
//     no validation), `getLanguages()` → `ModesRegistry.getLanguages()`
//     concatenated into a fresh array.
//   * `src/vs/editor/standalone/browser/standaloneLanguages.ts:60-76`
//     `onLanguage(languageId, callback)` subscribes to
//     `languageService.onDidRequestRichLanguageFeatures`, calls back once when
//     the id is encountered, and disposes its listener *before* invoking the
//     callback (single-shot, never fires for an id already requested).
//   * `src/vs/editor/common/languages/modesRegistry.ts:31-53`
//     `EditorModesRegistry.registerLanguage` pushes the definition and returns
//     an `IDisposable` that removes the first identical definition (no
//     `onDidChangeLanguages` fire on disposal); `getLanguages` returns the raw
//     contribution array.
//   * `src/vs/editor/common/services/languagesRegistry.ts:111-168`
//     `_initializeFromRegistry`/`_registerLanguages`: each registration change
//     rebuilds everything from `ModesRegistry.getLanguages()` (merged by id,
//     all maps rebuilt, `onDidChange`); `registerLanguage` delegates to
//     `ModesRegistry` (`:122-124`); `onDidChange` (`:70-71`).
//   * `src/vs/editor/common/services/languagesRegistry.ts:154-272,343-366`
//     `_registerLanguage`/`_mergeLanguage` duplicate-id merge: extensions,
//     filenames, filename patterns, mimetypes accumulate; the first mimetype
//     wins (`getMimeType` stays the first contribution's primary mime or the
//     synthetic `text/x-<id>`); a contribution without mimetypes adds the
//     synthetic mime; a later non-empty alias list renames the language while
//     old aliases keep resolving; `aliases: []` is the "no name" sentinel
//     (`[null]`) that leaves an existing name alone; the id is always an
//     alias; invalid `firstLine` regexes are skipped; `filenamePatterns`
//     become associations; `getLanguageIdByMimeType` is exact/case-sensitive
//     and `getLanguageIdByLanguageName` is lowercased.
//   * `src/vs/editor/common/services/languageService.ts:95-150`
//     `getLanguageIdByMimeType`, `createById` (unknown → plaintext, the port
//     keeps explicit unknown ids verbatim), `requestRichLanguageFeatures`
//     (first request per id fires `onDidRequestRichLanguageFeatures`).
//   * `src/vs/editor/common/model/textModel.ts:406,2101`
//     `requestRichLanguageFeatures` on model construction and
//     `setLanguage`/`_setLanguage`.
//   * Upstream unit tests: `src/vs/editor/test/common/services/languagesRegistry.test.ts`
//     ("mimetypes are generated if necessary", "first mimetype wins",
//     "first mimetype wins 2", "aliases", "empty aliases array means no
//     alias", "extensions", "filenames", "bug #4360", "issue #5278") and
//     "the last registered association wins filename and extension ties"
//     already pinned for wave120.
//
// Port deviations pinned below:
//   * upstream `monaco.languages.register` returns `void`; the port returns a
//     [MonacoSubscription] whose `dispose` removes exactly that contribution
//     and rebuilds the resolved registry immediately. Upstream's
//     `ModesRegistry` disposable removes the definition without firing
//     `onDidChangeLanguages`, so the language service stays stale until the
//     next registration change.
//   * `getLanguages()` returns `List<MonacoLanguageMetadata>` (the port's
//     existing metadata shape, raw contributions in registration order,
//     unmodifiable) rather than TypeScript `ILanguageExtensionPoint[]`.
//     `configuration`/`icon` are not part of the port's metadata subset.
//   * Upstream's internal `LanguagesRegistry.onDidChange: Event<void>` is
//     exposed as `MonacoEvent<int>` carrying an incrementing revision.
//   * `onLanguage` is driven by model creation / `setModelLanguage` only
//     (and `createEditor`, which upstream serves by creating a text model).
//     `onLanguageEncountered` is now covered by
//     `on_language_encountered_upstream_test.dart`; the embedded-language
//     tokenization trigger is still not wired to the port's tokenizers. The
//     port requests rich features for the model's actual language id even
//     when it is an unregistered id kept verbatim (e.g. `dart`), whereas
//     upstream `createById` would have turned an unknown id into `plaintext`
//     first.
//   * Explicit unknown language ids remain verbatim (wave120 deviation); a
//     dynamically registered id/mime resolves through the registry exactly
//     like a built-in one. Aliases are still not language ids.
//   * `filenamePatterns` keeps the documented glob subset (`*`, `**`, `**/`,
//     `?`); `{a,b}` / `[...]` are not supported.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/standalone/monaco.dart';

void main() {
  late Monaco monaco;
  int nextModel = 0;

  setUp(() {
    monaco = Monaco();
    nextModel = 0;
  });

  tearDown(() => monaco.dispose());

  MonacoModel create({String? uri, String? languageId, String text = ''}) {
    return monaco.createModel(
      id: uri ?? 'file:///model-${nextModel++}',
      text: text,
      languageId: languageId,
    );
  }

  String languageOf({String? uri, String? languageId, String text = ''}) {
    final MonacoModel model = create(
      uri: uri,
      languageId: languageId,
      text: text,
    );
    final String resolved = model.languageId;
    model.dispose();
    return resolved;
  }

  group('Monaco.languages.register / getLanguages (raw contributions)', () {
    test('getLanguages returns the raw built-in contributions in order', () {
      final List<MonacoLanguageMetadata> languages = monaco.languages
          .getLanguages();
      // Upstream `ModesRegistry.getLanguages()` is the raw contribution array:
      // the port's built-ins have two contributions each for json/jsonc (the
      // TS package extras appended last), so the raw list is longer than the
      // merged id list.
      expect(languages.length, builtinLanguageMetadata.length);
      expect(languages, containsAll(builtinLanguageMetadata));
      expect(
        languages.map((MonacoLanguageMetadata m) => m.id).toList(),
        <String>[
          'plaintext',
          'json',
          'jsonc',
          'javascript',
          'typescript',
          'css',
          'html',
          'jsonc',
          'json',
        ],
      );
      expect(
        languages.where((MonacoLanguageMetadata m) => m.id == 'jsonc').length,
        2,
      );
      expect(
        languages.where((MonacoLanguageMetadata m) => m.id == 'json').length,
        2,
      );
      // The merged per-id view is unchanged by wave123.
      expect(monaco.languages.getRegisteredLanguageIds(), <String>[
        'plaintext',
        'json',
        'jsonc',
        'javascript',
        'typescript',
        'css',
        'html',
      ]);
      // `standaloneLanguages.ts:43-45` concatenates into a fresh array, so the
      // caller cannot mutate the registry through it.
      expect(
        () => languages.add(const MonacoLanguageMetadata(id: 'mutated')),
        throwsUnsupportedError,
      );
    });

    test(
      'register appends a custom language entry visible in getLanguages',
      () {
        final MonacoLanguageMetadata metadata = MonacoLanguageMetadata(
          id: 'mylang',
          aliases: <String>['My Lang', 'ml'],
          extensions: <String>['.mylang'],
          filenames: <String>['Myfile'],
          filenamePatterns: <String>['mylang-*.conf'],
          mimetypes: <String>['text/x-mylang', 'application/x-mylang'],
          firstLine: r'^#!.*\bmylang\b',
        );
        final MonacoSubscription subscription = monaco.languages.register(
          metadata,
        );
        expect(subscription, isA<MonacoSubscription>());
        // `modesRegistry.ts:32-35` pushes the contribution object itself.
        expect(monaco.languages.getLanguages().last, same(metadata));
        expect(
          monaco.languages
              .getLanguages()
              .where((MonacoLanguageMetadata m) => m.id == 'mylang')
              .single,
          same(metadata),
        );
        expect(monaco.languages.getRegisteredLanguageIds().last, 'mylang');
        expect(monaco.languages.isRegisteredLanguageId('mylang'), isTrue);
        expect(monaco.languages.getMimeType('mylang'), 'text/x-mylang');
        expect(
          monaco.languages.getLanguageIdByMimeType('application/x-mylang'),
          'mylang',
        );
        expect(monaco.languages.getExtensions('mylang'), <String>['.mylang']);
        expect(monaco.languages.getFilenames('mylang'), <String>['Myfile']);
        expect(monaco.languages.getFilenamePatterns('mylang'), <String>[
          'mylang-*.conf',
        ]);
        expect(monaco.languages.getLanguageName('mylang'), 'My Lang');
        subscription.dispose();
      },
    );

    test('a language without mimetypes gets the synthetic text/x-<id>', () {
      final MonacoSubscription subscription = monaco.languages.register(
        const MonacoLanguageMetadata(id: 'nomime'),
      );
      // `languagesRegistry.ts:188-191`: `text/x-${langId}` is pushed as the
      // primary mime when the contribution declares none.
      expect(monaco.languages.getMimeType('nomime'), 'text/x-nomime');
      expect(
        monaco.languages.getLanguageIdByMimeType('text/x-nomime'),
        'nomime',
      );
      // No aliases declared: the id is the fallback name.
      expect(monaco.languages.getLanguageName('nomime'), 'nomime');
      subscription.dispose();
    });

    test(
      'registering an empty id throws and leaves the registry untouched',
      () {
        final List<int> changes = <int>[];
        final MonacoSubscription listener = monaco.languages.onDidChange.listen(
          changes.add,
        );
        expect(
          () => monaco.languages.register(const MonacoLanguageMetadata(id: '')),
          throwsArgumentError,
        );
        expect(changes, isEmpty);
        expect(
          monaco.languages.getLanguages().length,
          builtinLanguageMetadata.length,
        );
        expect(monaco.languages.getRegisteredLanguageIds().length, 7);
        listener.dispose();
      },
    );

    test(
      'disposing the registration removes the contribution and its metadata',
      () {
        final MonacoSubscription subscription = monaco.languages.register(
          const MonacoLanguageMetadata(
            id: 'mylang',
            aliases: <String>['My Lang'],
            extensions: <String>['.mylang'],
            filenames: <String>['Myfile'],
            filenamePatterns: <String>['mylang-*.conf'],
            mimetypes: <String>['text/x-mylang'],
            firstLine: r'^#!.*\bmylang\b',
          ),
        );
        expect(languageOf(uri: 'file:///a.mylang'), 'mylang');
        expect(languageOf(uri: 'file:///x/Myfile'), 'mylang');
        expect(languageOf(uri: 'file:///x/mylang-a.conf'), 'mylang');
        expect(
          languageOf(uri: 'file:///script', text: '#!/usr/bin/env mylang'),
          'mylang',
        );

        subscription.dispose();
        expect(
          monaco.languages.getLanguages().where(
            (MonacoLanguageMetadata m) => m.id == 'mylang',
          ),
          isEmpty,
        );
        expect(monaco.languages.isRegisteredLanguageId('mylang'), isFalse);
        expect(monaco.languages.getMimeType('mylang'), isNull);
        expect(monaco.languages.getLanguageName('mylang'), isNull);
        expect(monaco.languages.getExtensions('mylang'), isEmpty);
        expect(monaco.languages.getFilenames('mylang'), isEmpty);
        expect(monaco.languages.getFilenamePatterns('mylang'), isEmpty);
        expect(
          monaco.languages.getLanguageIdByMimeType('text/x-mylang'),
          isNull,
        );
        expect(monaco.languages.getLanguageIdByLanguageName('my lang'), isNull);
        // All associations contributed by the registration are gone (the
        // registry is rebuilt from the remaining contributions).
        expect(languageOf(uri: 'file:///a.mylang'), 'plaintext');
        expect(languageOf(uri: 'file:///x/Myfile'), 'plaintext');
        expect(languageOf(uri: 'file:///x/mylang-a.conf'), 'plaintext');
        expect(
          languageOf(uri: 'file:///script', text: '#!/usr/bin/env mylang'),
          'plaintext',
        );
        // `MonacoSubscription.dispose` is idempotent: a second call does not
        // remove another contribution or fire another change event.
        final List<int> changes = <int>[];
        final MonacoSubscription listener = monaco.languages.onDidChange.listen(
          changes.add,
        );
        subscription.dispose();
        expect(changes, isEmpty);
        listener.dispose();
      },
    );

    test('a standalone MonacoLanguageRegistry supports the same lifecycle', () {
      final MonacoLanguageRegistry registry = MonacoLanguageRegistry(
        const <MonacoLanguageMetadata>[
          MonacoLanguageMetadata(id: 'base', extensions: <String>['.base']),
        ],
      );
      expect(
        registry.getLanguages().map((MonacoLanguageMetadata m) => m.id),
        <String>['base'],
      );
      expect(
        registry.guessLanguageIdByFilepathOrFirstLine('file:///a.base', null),
        'base',
      );
      final MonacoSubscription subscription = registry.register(
        const MonacoLanguageMetadata(
          id: 'added',
          extensions: <String>['.added'],
        ),
      );
      expect(registry.getRegisteredLanguageIds(), <String>['base', 'added']);
      expect(
        registry.guessLanguageIdByFilepathOrFirstLine('file:///a.added', null),
        'added',
      );
      subscription.dispose();
      expect(registry.getRegisteredLanguageIds(), <String>['base']);
      expect(
        registry.guessLanguageIdByFilepathOrFirstLine('file:///a.added', null),
        isNull,
      );
    });

    test('dynamic registrations are per Monaco instance', () {
      final Monaco other = Monaco();
      addTearDown(other.dispose);
      final MonacoSubscription subscription = monaco.languages.register(
        const MonacoLanguageMetadata(
          id: 'only-this',
          extensions: <String>['.onlythis'],
        ),
      );
      expect(monaco.languages.isRegisteredLanguageId('only-this'), isTrue);
      expect(other.languages.isRegisteredLanguageId('only-this'), isFalse);
      expect(
        other.languages.getLanguages().length,
        builtinLanguageMetadata.length,
      );
      final MonacoModel otherModel = other.createModel(
        id: 'file:///a.onlythis',
        text: '',
      );
      expect(otherModel.languageId, 'plaintext');
      otherModel.dispose();
      subscription.dispose();
    });
  });

  group('createModel / setModelLanguage use dynamic metadata', () {
    test('infers from dynamic extension, filename, pattern and firstLine', () {
      final MonacoSubscription subscription = monaco.languages.register(
        const MonacoLanguageMetadata(
          id: 'mylang',
          extensions: <String>['.mylang'],
          filenames: <String>['MyFile'],
          filenamePatterns: <String>['mylang-*.conf'],
          mimetypes: <String>['text/x-mylang', 'application/x-mylang'],
          // Upstream anchors the regex with `^` when it is missing
          // (`languagesRegistry.ts:218-220`).
          firstLine: r'#!.*\bmylang\b',
        ),
      );
      // Extension (case-insensitive), via `createByFilepathOrFirstLine`.
      expect(languageOf(uri: 'file:///a.mylang'), 'mylang');
      expect(languageOf(uri: 'file:///dir/A.MYLANG'), 'mylang');
      // Exact filename (case-insensitive), longer filename than extension.
      expect(languageOf(uri: 'file:///x/MyFile'), 'mylang');
      expect(languageOf(uri: 'file:///x/myfile'), 'mylang');
      // Filename pattern: a pattern without `/` matches the basename at any
      // directory depth (upstream `languagesAssociations.ts` matches
      // basename-only patterns against the basename).
      expect(languageOf(uri: 'file:///x/mylang-a.conf'), 'mylang');
      expect(languageOf(uri: 'file:///x/sub/mylang-a.conf'), 'mylang');
      // First line: only consulted when the URI has a path but no path
      // association matched; matching is anchored at the start.
      expect(
        languageOf(uri: 'file:///script', text: '#!/usr/bin/env mylang'),
        'mylang',
      );
      expect(
        languageOf(uri: 'file:///script', text: 'echo; #!/usr/bin/env mylang'),
        'plaintext',
      );
      // No match still falls back to plaintext.
      expect(languageOf(uri: 'file:///x/unknown.zzz'), 'plaintext');
      // Direct `guessLanguageIdByFilepathOrFirstLine` sees the dynamic
      // contribution too.
      expect(
        monaco.languages.guessLanguageIdByFilepathOrFirstLine(
          'file:///a.mylang',
          null,
        ),
        'mylang',
      );
      subscription.dispose();
    });

    test('dynamic mimes map through createModel, createEditor and setModelLanguage', () {
      final MonacoSubscription subscription = monaco.languages.register(
        const MonacoLanguageMetadata(
          id: 'mylang',
          extensions: <String>['.mylang'],
          mimetypes: <String>['text/x-mylang', 'application/x-mylang'],
        ),
      );
      // Explicit mime: `getLanguageIdByMimeType(language) || language`.
      expect(
        languageOf(languageId: 'text/x-mylang', uri: 'file:///a.unknown'),
        'mylang',
      );
      expect(
        languageOf(languageId: 'application/x-mylang', uri: 'file:///a.json'),
        'mylang',
      );
      // Explicit dynamic id, plus mime case-sensitivity (exact lookup).
      expect(languageOf(languageId: 'mylang', uri: 'file:///a.json'), 'mylang');
      expect(
        languageOf(languageId: 'TEXT/X-MYLANG', uri: 'file:///a.unknown'),
        'TEXT/X-MYLANG',
      );

      final MonacoModel model = create(uri: 'file:///a.txt');
      expect(model.languageId, 'plaintext');
      monaco.setModelLanguage(model, 'text/x-mylang');
      expect(model.languageId, 'mylang');
      monaco.setModelLanguage(model, 'application/x-mylang');
      expect(model.languageId, 'mylang');
      model.dispose();

      final MonacoEditorController editor = monaco.createEditor(
        text: 'x',
        languageId: 'text/x-mylang',
      );
      expect(editor.languageId, 'mylang');
      editor.dispose();
      subscription.dispose();
    });

    test('disposing a dynamic language makes its associations fall back', () {
      final MonacoSubscription subscription = monaco.languages.register(
        const MonacoLanguageMetadata(
          id: 'mylang',
          extensions: <String>['.mylang'],
          mimetypes: <String>['text/x-mylang'],
        ),
      );
      expect(languageOf(uri: 'file:///a.mylang'), 'mylang');
      expect(languageOf(languageId: 'text/x-mylang'), 'mylang');
      subscription.dispose();
      expect(languageOf(uri: 'file:///a.mylang'), 'plaintext');
      // Port deviation: after removal the mime is unknown, and an explicit
      // unknown value is returned verbatim like any other unknown id.
      expect(languageOf(languageId: 'text/x-mylang'), 'text/x-mylang');
    });

    test('an invalid dynamic firstLine regex is skipped, not rejected', () {
      final MonacoSubscription subscription = monaco.languages.register(
        const MonacoLanguageMetadata(
          id: 'bad-regex',
          extensions: <String>['.badre'],
          firstLine: '^(',
        ),
      );
      // `languagesRegistry.ts:218-232`: the contribution is still registered
      // and its valid metadata still works; only the bad regex is skipped.
      expect(monaco.languages.isRegisteredLanguageId('bad-regex'), isTrue);
      expect(languageOf(uri: 'file:///a.badre'), 'bad-regex');
      expect(
        languageOf(uri: 'file:///script', text: '#!/usr/bin/env bad'),
        'plaintext',
      );
      subscription.dispose();
    });
  });

  group('duplicate-id registration merges like _mergeLanguage', () {
    test('contributions accumulate and disposal restores the earlier view', () {
      final MonacoSubscription first = monaco.languages.register(
        const MonacoLanguageMetadata(
          id: 'dup',
          aliases: <String>['Dup One'],
          extensions: <String>['.dupa'],
          filenames: <String>['dupfile'],
          filenamePatterns: <String>['dup-*.xt'],
          mimetypes: <String>['text/x-dup'],
        ),
      );
      final MonacoSubscription second = monaco.languages.register(
        const MonacoLanguageMetadata(
          id: 'dup',
          extensions: <String>['.dupb'],
          filenames: <String>['dupfile2'],
          filenamePatterns: <String>['dup2-*.xt'],
        ),
      );
      expect(
        monaco.languages
            .getLanguages()
            .where((MonacoLanguageMetadata m) => m.id == 'dup')
            .length,
        2,
      );
      expect(
        monaco.languages.getRegisteredLanguageIds().where((String id) {
          return id == 'dup';
        }).length,
        1,
      );
      // Extensions/filenames/patterns append in contribution order.
      expect(monaco.languages.getExtensions('dup'), <String>['.dupa', '.dupb']);
      expect(monaco.languages.getFilenames('dup'), <String>[
        'dupfile',
        'dupfile2',
      ]);
      expect(monaco.languages.getFilenamePatterns('dup'), <String>[
        'dup-*.xt',
        'dup2-*.xt',
      ]);
      // The first mimetype wins and stays the primary; the second contribution
      // declares no mimetypes so it also adds the synthetic text/x-dup.
      expect(monaco.languages.getMimeType('dup'), 'text/x-dup');
      expect(monaco.languages.getLanguageIdByMimeType('text/x-dup'), 'dup');
      // The second contribution declared no aliases, so the name from the
      // first contribution is kept (`bug #4360` semantics).
      expect(monaco.languages.getLanguageName('dup'), 'Dup One');
      expect(monaco.languages.getLanguageIdByLanguageName('dup one'), 'dup');
      expect(monaco.languages.getLanguageIdByLanguageName('dup'), 'dup');
      for (final String uri in <String>[
        'file:///a.dupa',
        'file:///a.dupb',
        'file:///x/dupfile',
        'file:///x/dupfile2',
        'file:///x/dup-a.xt',
        'file:///x/dup2-a.xt',
      ]) {
        expect(languageOf(uri: uri), 'dup', reason: uri);
      }

      // Disposing the second contribution rebuilds from just the first.
      second.dispose();
      expect(monaco.languages.getExtensions('dup'), <String>['.dupa']);
      expect(monaco.languages.getFilenames('dup'), <String>['dupfile']);
      expect(monaco.languages.getFilenamePatterns('dup'), <String>['dup-*.xt']);
      expect(monaco.languages.getMimeType('dup'), 'text/x-dup');
      expect(monaco.languages.getLanguageIdByMimeType('text/x-dup'), 'dup');
      expect(monaco.languages.getLanguageName('dup'), 'Dup One');
      expect(languageOf(uri: 'file:///a.dupa'), 'dup');
      expect(languageOf(uri: 'file:///x/dupfile'), 'dup');
      expect(languageOf(uri: 'file:///x/dup-a.xt'), 'dup');
      expect(languageOf(uri: 'file:///a.dupb'), 'plaintext');
      expect(languageOf(uri: 'file:///x/dupfile2'), 'plaintext');
      expect(languageOf(uri: 'file:///x/dup2-a.xt'), 'plaintext');
      expect(
        monaco.languages
            .getLanguages()
            .where((MonacoLanguageMetadata m) => m.id == 'dup')
            .length,
        1,
      );

      first.dispose();
      expect(monaco.languages.isRegisteredLanguageId('dup'), isFalse);
      expect(monaco.languages.getMimeType('dup'), isNull);
      expect(monaco.languages.getLanguageName('dup'), isNull);
      expect(
        monaco.languages.getLanguages().where(
          (MonacoLanguageMetadata m) => m.id == 'dup',
        ),
        isEmpty,
      );
      expect(languageOf(uri: 'file:///a.dupa'), 'plaintext');
    });

    test('a later non-empty alias list renames; old aliases still resolve', () {
      final MonacoSubscription first = monaco.languages.register(
        const MonacoLanguageMetadata(
          id: 'ren',
          aliases: <String>['First Name'],
          extensions: <String>['.rena'],
        ),
      );
      final MonacoSubscription second = monaco.languages.register(
        const MonacoLanguageMetadata(
          id: 'ren',
          aliases: <String>['Better Name', 'bn'],
          extensions: <String>['.renb'],
        ),
      );
      // `languagesRegistry.test.ts` "issue #5278": a later contribution with
      // aliases overrides the display name.
      expect(monaco.languages.getLanguageName('ren'), 'Better Name');
      expect(monaco.languages.getLanguageIdByLanguageName('first name'), 'ren');
      expect(
        monaco.languages.getLanguageIdByLanguageName('better name'),
        'ren',
      );
      expect(monaco.languages.getLanguageIdByLanguageName('bn'), 'ren');
      expect(monaco.languages.getLanguageIdByLanguageName('ren'), 'ren');

      second.dispose();
      expect(monaco.languages.getLanguageName('ren'), 'First Name');
      expect(monaco.languages.getLanguageIdByLanguageName('first name'), 'ren');
      expect(
        monaco.languages.getLanguageIdByLanguageName('better name'),
        isNull,
      );
      expect(monaco.languages.getLanguageIdByLanguageName('bn'), isNull);
      expect(languageOf(uri: 'file:///a.rena'), 'ren');
      expect(languageOf(uri: 'file:///a.renb'), 'plaintext');
      first.dispose();
    });

    test('aliases absent fall back to id; aliases: [] means no name', () {
      final MonacoSubscription fallback = monaco.languages.register(
        const MonacoLanguageMetadata(id: 'fallback'),
      );
      expect(monaco.languages.getLanguageName('fallback'), 'fallback');
      expect(
        monaco.languages.getLanguageIdByLanguageName('fallback'),
        'fallback',
      );

      // `languagesRegistry.test.ts` "empty aliases array means no alias":
      // the id is still an alias, but the language gets no display name.
      final MonacoSubscription nameless = monaco.languages.register(
        const MonacoLanguageMetadata(id: 'nameless', aliases: <String>[]),
      );
      expect(monaco.languages.getLanguageName('nameless'), isNull);
      expect(
        monaco.languages.getLanguageIdByLanguageName('nameless'),
        'nameless',
      );
      expect(monaco.languages.getMimeType('nameless'), 'text/x-nameless');

      // An empty alias list on an already named language leaves its name
      // alone, while a non-empty list renames it.
      final MonacoSubscription named = monaco.languages.register(
        const MonacoLanguageMetadata(
          id: 'maybe-named',
          aliases: <String>['Named'],
        ),
      );
      final MonacoSubscription emptyAliases = monaco.languages.register(
        const MonacoLanguageMetadata(id: 'maybe-named', aliases: <String>[]),
      );
      expect(monaco.languages.getLanguageName('maybe-named'), 'Named');
      emptyAliases.dispose();
      expect(monaco.languages.getLanguageName('maybe-named'), 'Named');
      // Dropping every contribution removes the language from the registry
      // (the port rebuilds on disposal; upstream would keep the stale view).
      named.dispose();
      expect(monaco.languages.isRegisteredLanguageId('maybe-named'), isFalse);
      expect(monaco.languages.getLanguageName('maybe-named'), isNull);
      // Re-registering with an empty alias list removes the display name.
      final MonacoSubscription onlyEmpty = monaco.languages.register(
        const MonacoLanguageMetadata(id: 'maybe-named', aliases: <String>[]),
      );
      expect(monaco.languages.getLanguageName('maybe-named'), isNull);
      expect(
        monaco.languages.getLanguageIdByLanguageName('maybe-named'),
        'maybe-named',
      );
      onlyEmpty.dispose();
      named.dispose(); // idempotent: named was already disposed above
      emptyAliases.dispose();
      nameless.dispose();
      fallback.dispose();
    });

    test(
      'registering the same metadata object twice yields two registrations',
      () {
        const MonacoLanguageMetadata metadata = MonacoLanguageMetadata(
          id: 'twice',
          extensions: <String>['.twice'],
        );
        final MonacoSubscription first = monaco.languages.register(metadata);
        final MonacoSubscription second = monaco.languages.register(metadata);
        expect(
          monaco.languages
              .getLanguages()
              .where((MonacoLanguageMetadata m) => m.id == 'twice')
              .length,
          2,
        );
        expect(monaco.languages.getExtensions('twice'), <String>[
          '.twice',
          '.twice',
        ]);
        // Disposing either subscription removes one contribution.
        first.dispose();
        expect(
          monaco.languages
              .getLanguages()
              .where((MonacoLanguageMetadata m) => m.id == 'twice')
              .length,
          1,
        );
        expect(monaco.languages.getExtensions('twice'), <String>['.twice']);
        expect(languageOf(uri: 'file:///a.twice'), 'twice');
        second.dispose();
        expect(monaco.languages.isRegisteredLanguageId('twice'), isFalse);
        expect(languageOf(uri: 'file:///a.twice'), 'plaintext');
      },
    );

    test('dynamic aliases are case-insensitive; aliases are not language ids', () {
      final MonacoSubscription subscription = monaco.languages.register(
        const MonacoLanguageMetadata(
          id: 'aliased',
          aliases: <String>['My Language', 'ml'],
        ),
      );
      expect(monaco.languages.getLanguageName('aliased'), 'My Language');
      expect(
        monaco.languages.getLanguageIdByLanguageName('MY LANGUAGE'),
        'aliased',
      );
      expect(monaco.languages.getLanguageIdByLanguageName('Ml'), 'aliased');
      expect(
        monaco.languages.getLanguageIdByLanguageName('aliased'),
        'aliased',
      );
      expect(
        monaco.languages.getLanguageIdByLanguageName('My Language!'),
        isNull,
      );
      // Upstream `getLanguageName` only accepts ids; `createById` only accepts
      // registered ids. Neither resolves an alias (the port returns unknown
      // explicit values verbatim rather than plaintext).
      expect(monaco.languages.getLanguageName('My Language'), isNull);
      expect(monaco.languages.isRegisteredLanguageId('My Language'), isFalse);
      expect(
        monaco.languages.resolveLanguageIdOrMimeType('My Language'),
        'My Language',
      );
      subscription.dispose();
    });
  });

  group('built-in override and association precedence', () {
    test('registering a built-in id merges with the built-in contribution', () {
      final MonacoSubscription subscription = monaco.languages.register(
        const MonacoLanguageMetadata(
          id: 'json',
          aliases: <String>['Custom JSON'],
          extensions: <String>['.jsonx'],
          filenames: <String>['custom.json'],
        ),
      );
      // A later non-empty alias list renames the built-in; the old aliases
      // and the id keep resolving (`issue #5278`).
      expect(monaco.languages.getLanguageName('json'), 'Custom JSON');
      expect(monaco.languages.getLanguageIdByLanguageName('JSON'), 'json');
      expect(monaco.languages.getLanguageIdByLanguageName('json'), 'json');
      expect(
        monaco.languages.getLanguageIdByLanguageName('custom json'),
        'json',
      );
      expect(
        monaco.languages.getExtensions('json'),
        containsAll(<String>['.json', '.jsonx']),
      );
      expect(monaco.languages.getFilenames('json'), contains('custom.json'));
      expect(languageOf(uri: 'file:///a.json'), 'json');
      expect(languageOf(uri: 'file:///a.jsonx'), 'json');
      expect(languageOf(uri: 'file:///x/custom.json'), 'json');
      // Built-in filename associations still beat the extension, including a
      // dynamic filename contribution for the same id.
      expect(languageOf(uri: 'file:///tsconfig.json'), 'jsonc');

      subscription.dispose();
      expect(monaco.languages.getLanguageName('json'), 'JSON');
      expect(monaco.languages.getExtensions('json'), isNot(contains('.jsonx')));
      expect(
        monaco.languages.getFilenames('json'),
        isNot(contains('custom.json')),
      );
      expect(languageOf(uri: 'file:///a.jsonx'), 'plaintext');
      expect(languageOf(uri: 'file:///x/custom.json'), 'json');
      expect(languageOf(uri: 'file:///tsconfig.json'), 'jsonc');
    });

    test('a later dynamic extension wins the extension tie, not filenames', () {
      final MonacoSubscription subscription = monaco.languages.register(
        const MonacoLanguageMetadata(id: 'late', extensions: <String>['.json']),
      );
      // Same extension as built-in json, registered later: last association
      // wins (`languagesAssociations.ts:198-202`).
      expect(languageOf(uri: 'file:///a.json'), 'late');
      // Filename > filenamePattern > longest extension regardless of order.
      expect(languageOf(uri: 'file:///tsconfig.json'), 'jsonc');
      expect(languageOf(uri: 'file:///tsconfig.foo.json'), 'jsonc');
      expect(languageOf(uri: 'file:///a.tsbuildinfo'), 'json');
      expect(languageOf(uri: 'file:///a.unknown'), 'plaintext');
      subscription.dispose();
      expect(languageOf(uri: 'file:///a.json'), 'json');
      expect(languageOf(uri: 'file:///tsconfig.json'), 'jsonc');
    });

    test('a later dynamic firstLine regex wins firstLine ties', () {
      final MonacoSubscription subscription = monaco.languages.register(
        const MonacoLanguageMetadata(
          id: 'custom-node',
          firstLine: r'^#!.*\bnode',
        ),
      );
      // Same firstLine as built-in javascript, registered later: last wins.
      expect(
        languageOf(uri: 'file:///script', text: '#!/usr/bin/env node'),
        'custom-node',
      );
      subscription.dispose();
      expect(
        languageOf(uri: 'file:///script', text: '#!/usr/bin/env node'),
        'javascript',
      );
    });

    test('a later dynamic mimetype overrides the mime map entry', () {
      final MonacoSubscription subscription = monaco.languages.register(
        const MonacoLanguageMetadata(
          id: 'custom-json',
          mimetypes: <String>['application/json'],
        ),
      );
      // `languagesRegistry.ts:141-148` rebuilds the mime map from the merged
      // languages in language insertion order, so the later language wins for
      // a shared mimetype.
      expect(
        monaco.languages.getLanguageIdByMimeType('application/json'),
        'custom-json',
      );
      expect(languageOf(languageId: 'application/json'), 'custom-json');
      // URI associations for the built-in are unaffected.
      expect(languageOf(uri: 'file:///a.json'), 'json');
      subscription.dispose();
      expect(
        monaco.languages.getLanguageIdByMimeType('application/json'),
        'json',
      );
      expect(languageOf(languageId: 'application/json'), 'json');
    });
  });

  group('onLanguage (first rich-language request)', () {
    test('fires once on the first model with that language, then detaches', () {
      final List<String> calls = <String>[];
      final MonacoSubscription subscription = monaco.languages.onLanguage(
        'mylang',
        () => calls.add('mylang'),
      );
      final MonacoSubscription registration = monaco.languages.register(
        const MonacoLanguageMetadata(
          id: 'mylang',
          extensions: <String>['.mylang'],
        ),
      );
      // Registration itself does not request rich language features.
      expect(calls, isEmpty);

      final MonacoModel first = create(uri: 'file:///a.mylang');
      expect(first.languageId, 'mylang');
      expect(calls, <String>['mylang']);

      // Subsequent models/requests for the same language are not re-requested.
      final MonacoModel second = create(uri: 'file:///b.mylang');
      expect(second.languageId, 'mylang');
      expect(calls, <String>['mylang']);
      // The subscription disposed itself before invoking the callback.
      subscription.dispose();
      first.dispose();
      second.dispose();
      create(uri: 'file:///c.mylang').dispose();
      expect(calls, <String>['mylang']);
      registration.dispose();
    });

    test('all listeners for the id fire once in registration order', () {
      final List<int> calls = <int>[];
      final MonacoSubscription first = monaco.languages.onLanguage(
        'multi',
        () => calls.add(1),
      );
      final MonacoSubscription second = monaco.languages.onLanguage(
        'multi',
        () => calls.add(2),
      );
      final MonacoSubscription otherLanguage = monaco.languages.onLanguage(
        'other',
        () => calls.add(9),
      );
      create(languageId: 'multi').dispose();
      expect(calls, <int>[1, 2]);
      create(languageId: 'multi').dispose();
      expect(calls, <int>[1, 2]);
      first.dispose();
      second.dispose();
      otherLanguage.dispose();
    });

    test('a subscription disposed before the request never fires', () {
      final List<int> calls = <int>[];
      final MonacoSubscription disposed = monaco.languages.onLanguage(
        'pre',
        () => calls.add(1),
      );
      disposed.dispose();
      final MonacoSubscription kept = monaco.languages.onLanguage(
        'pre',
        () => calls.add(2),
      );
      create(languageId: 'pre').dispose();
      expect(calls, <int>[2]);
      kept.dispose();
    });

    test(
      'subscribing after the language was already requested never fires',
      () {
        create(languageId: 'already').dispose();
        final List<int> calls = <int>[];
        final MonacoSubscription subscription = monaco.languages.onLanguage(
          'already',
          () => calls.add(1),
        );
        create(languageId: 'already').dispose();
        expect(calls, isEmpty);
        subscription.dispose();
      },
    );

    test('setModelLanguage requests rich features for the new language', () {
      final List<String> calls = <String>[];
      final MonacoSubscription subscription = monaco.languages.onLanguage(
        'switch-target',
        () => calls.add('target'),
      );
      final MonacoModel model = create(uri: 'file:///x.txt');
      expect(model.languageId, 'plaintext');
      expect(calls, isEmpty);

      monaco.setModelLanguage(model, 'switch-target');
      expect(model.languageId, 'switch-target');
      expect(calls, <String>['target']);

      // Moving away and back does not request the language a second time, so
      // a listener added after the first request never fires.
      monaco.setModelLanguage(model, 'json');
      final List<String> late = <String>[];
      final MonacoSubscription lateSubscription = monaco.languages.onLanguage(
        'switch-target',
        () => late.add('late'),
      );
      monaco.setModelLanguage(model, 'switch-target');
      expect(late, isEmpty);
      lateSubscription.dispose();
      model.dispose();
      subscription.dispose();
    });

    test('a model inferred with a built-in language fires its listeners', () {
      final List<String> calls = <String>[];
      final MonacoSubscription jsonSubscription = monaco.languages.onLanguage(
        'json',
        () => calls.add('json'),
      );
      final MonacoSubscription plaintextSubscription = monaco.languages
          .onLanguage('plaintext', () => calls.add('plaintext'));
      create(uri: 'file:///data.json').dispose();
      expect(calls, <String>['json']);
      // The plaintext language was not requested by a `.json` model.
      expect(calls, isNot(contains('plaintext')));
      create(uri: 'file:///readme.unknown').dispose();
      expect(calls, <String>['json', 'plaintext']);
      jsonSubscription.dispose();
      plaintextSubscription.dispose();
    });

    test('createEditor requests rich features for its resolved language', () {
      final MonacoSubscription registration = monaco.languages.register(
        const MonacoLanguageMetadata(
          id: 'mylang',
          mimetypes: <String>['text/x-mylang'],
        ),
      );
      final List<String> calls = <String>[];
      final MonacoSubscription mylangListener = monaco.languages.onLanguage(
        'mylang',
        () => calls.add('mylang'),
      );
      final MonacoSubscription plaintextListener = monaco.languages.onLanguage(
        'plaintext',
        () => calls.add('plaintext'),
      );
      // Upstream `createEditor` without a model creates a text model
      // (`standaloneCodeEditor.ts:473-476`), so its TextModel requests rich
      // features for the resolved language (mime mapped first).
      final MonacoEditorController first = monaco.createEditor(
        text: 'x',
        languageId: 'text/x-mylang',
      );
      expect(first.languageId, 'mylang');
      expect(calls, <String>['mylang']);
      first.dispose();
      final MonacoEditorController second = monaco.createEditor(
        text: 'y',
        languageId: 'mylang',
      );
      expect(second.languageId, 'mylang');
      expect(calls, <String>['mylang']);
      second.dispose();
      final MonacoEditorController plainEditor = monaco.createEditor(text: 'z');
      expect(plainEditor.languageId, 'plaintext');
      expect(calls, <String>['mylang', 'plaintext']);
      plainEditor.dispose();
      mylangListener.dispose();
      plaintextListener.dispose();
      registration.dispose();
    });

    test('a self-disposing callback does not break the request', () {
      int calls = 0;
      late MonacoSubscription subscription;
      subscription = monaco.languages.onLanguage('self', () {
        calls += 1;
        subscription.dispose();
      });
      create(languageId: 'self').dispose();
      expect(calls, 1);
      subscription.dispose();
      create(languageId: 'self').dispose();
      expect(calls, 1);
    });

    test('onLanguage accepts an unregistered explicit id kept verbatim', () {
      // Port deviation: `dart` is kept verbatim by createModel instead of
      // upstream's plaintext fallback, so its rich request carries `dart`.
      final List<String> calls = <String>[];
      final MonacoSubscription subscription = monaco.languages.onLanguage(
        'dart',
        () => calls.add('dart'),
      );
      create(languageId: 'dart').dispose();
      expect(calls, <String>['dart']);
      subscription.dispose();
      // The request is keyed by the actual model language id, not aliases.
      final List<String> aliasCalls = <String>[];
      final MonacoSubscription aliasSubscription = monaco.languages.onLanguage(
        'JSON',
        () => aliasCalls.add('JSON'),
      );
      create(uri: 'file:///data2.json').dispose();
      expect(aliasCalls, isEmpty);
      aliasSubscription.dispose();
    });
  });

  group('onDidChange (registry rebuild notifications)', () {
    test('fires after register and after a subscription is disposed', () {
      final List<int> revisions = <int>[];
      final List<int> languageCounts = <int>[];
      final MonacoSubscription listener = monaco.languages.onDidChange.listen((
        int revision,
      ) {
        revisions.add(revision);
        languageCounts.add(monaco.languages.getLanguages().length);
      });

      final MonacoSubscription first = monaco.languages.register(
        const MonacoLanguageMetadata(id: 'a'),
      );
      expect(revisions, hasLength(1));
      expect(languageCounts, <int>[builtinLanguageMetadata.length + 1]);
      final MonacoSubscription second = monaco.languages.register(
        const MonacoLanguageMetadata(id: 'a', extensions: <String>['.aa']),
      );
      expect(revisions, hasLength(2));
      expect(revisions[1], greaterThan(revisions[0]));
      expect(languageCounts.last, builtinLanguageMetadata.length + 2);

      second.dispose();
      expect(revisions, hasLength(3));
      expect(languageCounts.last, builtinLanguageMetadata.length + 1);
      second.dispose(); // idempotent: no third rebuild / event
      expect(revisions, hasLength(3));
      // A rejected registration does not fire.
      expect(
        () => monaco.languages.register(const MonacoLanguageMetadata(id: '')),
        throwsArgumentError,
      );
      expect(revisions, hasLength(3));

      first.dispose();
      expect(revisions, hasLength(4));
      expect(languageCounts.last, builtinLanguageMetadata.length);
      // Disposing the listener stops notifications.
      listener.dispose();
      monaco.languages
          .register(const MonacoLanguageMetadata(id: 'b'))
          .dispose();
      expect(revisions, hasLength(4));
    });
  });
}
