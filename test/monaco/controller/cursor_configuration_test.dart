// Upstream-derived tests for the cached cursor configuration (wave129,
// MON-F-51 residual `cursor config/indent guides cached state`).
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/common/cursorCommon.ts:51-248` — `CursorConfiguration`:
//     option fields (`:122-146`), model `tabSize`/`indentSize`/`insertSpaces`
//     (`:123-125`), `shouldAutoCloseBefore` (`:151-155,203-219`), and the
//     resolved language configuration read through
//     `ILanguageConfigurationService.getLanguageConfiguration(languageId)`
//     (`:157-167`): auto-closing pairs, surrounding pairs, block comment start
//     token.
//   * `src/vs/editor/common/viewModel/viewModelImpl.ts:88,313-316,528-558` —
//     the snapshot is created once and recreated when
//     `CursorConfiguration.shouldRecreate(e)` or the model language / options /
//     language configuration changes; repeated field reads never re-resolve.
//   * `src/vs/editor/common/languages/languageConfigurationRegistry.ts:49-55,
//     59-121` — `LanguageConfigurationServiceChangeEvent.affects`: global
//     (`undefined`, port null/empty) affects every language; language-scoped
//     events only the named one.
//   * `src/vs/editor/common/languages/supports/characterPair.ts:10-12,34-46` —
//     `getAutoCloseBeforeSet(forQuotes)` / default auto-close-before sets.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart'
    show MonacoDisposable;
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

/// Counts resolved-configuration lookups through the registry so tests can
/// prove the cursor snapshot reuses its cached language data.
class _CountingRegistry extends LanguageConfigurationRegistry {
  int getCalls = 0;

  @override
  LanguageConfiguration? get(String languageId) {
    getCalls++;
    return super.get(languageId);
  }
}

/// Counts service resolutions (the upstream `getLanguageConfiguration` cache
/// lookup itself), distinct from the registry lookups behind a service miss.
class _CountingService extends LanguageConfigurationService {
  _CountingService({super.registry});

  int getCalls = 0;

  @override
  ResolvedLanguageConfiguration getLanguageConfiguration(String languageId) {
    getCalls++;
    return super.getLanguageConfiguration(languageId);
  }
}

/// A service whose `onDidChange` stream can be driven with an arbitrary event,
/// including the empty-language-id global form the public setters never emit
/// (`affects` treats both null and '' as global). Returned configurations come
/// from [configuration], so tests can tell whether an event triggered a
/// resolution.
class _EmittingService extends LanguageConfigurationService {
  _EmittingService({super.registry});

  final List<void Function(LanguageConfigurationServiceChangeEvent)>
  _listeners = <void Function(LanguageConfigurationServiceChangeEvent)>[];
  int getCalls = 0;
  LanguageConfiguration configuration = const LanguageConfiguration();

  @override
  MonacoDisposable onDidChange(
    void Function(LanguageConfigurationServiceChangeEvent event) listener,
  ) {
    _listeners.add(listener);
    bool disposed = false;
    return () {
      if (disposed) return;
      disposed = true;
      _listeners.remove(listener);
    };
  }

  @override
  ResolvedLanguageConfiguration getLanguageConfiguration(String languageId) {
    getCalls++;
    return ResolvedLanguageConfiguration(languageId, configuration);
  }

  void emit(LanguageConfigurationServiceChangeEvent event) {
    for (final void Function(LanguageConfigurationServiceChangeEvent) listener
        in List<void Function(LanguageConfigurationServiceChangeEvent)>.of(
          _listeners,
        )) {
      listener(event);
    }
  }

  bool get hasListeners => _listeners.isNotEmpty;

  @override
  void dispose() {
    super.dispose();
    _listeners.clear();
  }
}

const LanguageConfiguration _richConfig = LanguageConfiguration(
  comments: CommentRule(
    lineComment: '//',
    blockComment: BlockCommentConfig(start: '/*', end: '*/'),
  ),
  brackets: <CharacterPair>[CharacterPair('{', '}'), CharacterPair('[', ']')],
  autoClosingPairs: <CharacterPair>[
    CharacterPair('(', ')', notIn: <String>['string']),
    CharacterPair('"', '"', beforeText: r'\w'),
  ],
  surroundingPairs: <CharacterPair>[CharacterPair('<', '>')],
  indentationRules: IndentationRules(
    increaseIndentPattern: r'\{$',
    decreaseIndentPattern: r'^\}',
  ),
  onEnterRules: <OnEnterRule>[
    OnEnterRule(
      afterPattern: r'^\s*//',
      beforePattern: r'$',
      action: OnEnterAction.none,
      appendText: '// ',
    ),
  ],
  wordPattern: r'[A-Za-z_]+',
  foldingRules: FoldingRules(offSide: true),
  autoCloseBefore: 'xyz',
);

/// No explicit `autoClosingPairs` / `surroundingPairs`: both are derived from
/// `brackets` (the `CharacterPairSupport` fallback), so a brackets override is
/// visible in all three fields.
const LanguageConfiguration _bracketConfig = LanguageConfiguration(
  brackets: <CharacterPair>[CharacterPair('(', ')'), CharacterPair('{', '}')],
  wordPattern: r'[a-z]+',
);

const LanguageConfiguration _otherConfig = LanguageConfiguration(
  brackets: <CharacterPair>[CharacterPair('<', '>')],
  wordPattern: r'[A-Z]+',
  comments: CommentRule(lineComment: '#'),
);

const LanguageConfiguration _autoCloseBeforeConfig = LanguageConfiguration(
  brackets: <CharacterPair>[CharacterPair('(', ')')],
  autoCloseBefore: 'xy',
);

MonacoEditorOptions _fullOptions() => MonacoEditorOptions(
  detectIndentation: false,
  readOnly: true,
  tabSize: 3,
  insertSpaces: false,
  autoIndent: MonacoAutoIndent.full,
  autoClosingBrackets: MonacoAutoClosingBehavior.always,
  autoClosingQuotes: MonacoAutoClosingBehavior.beforeWhitespace,
  autoClosingOvertype: MonacoAutoClosingOvertype.never,
  autoSurround: MonacoAutoSurround.brackets,
  wordSeparators: 'xyz',
  emptySelectionClipboard: false,
  multiCursorPaste: MonacoMultiCursorPaste.full,
  extraOptions: const <String, Object?>{
    'stickyTabStops': true,
    'useTabStops': false,
    'trimWhitespaceOnDelete': true,
    'copyWithSyntaxHighlighting': false,
    'multiCursorMergeOverlapping': false,
    'multiCursorLimit': 123,
    'autoClosingComments': 'always',
    'autoClosingDelete': 'always',
    'wordSegmenterLocales': <String>['en', 'de'],
    'overtypeOnPaste': false,
  },
);

List<String> _opens(Iterable<CharacterPair> pairs) => <String>[
  for (final CharacterPair pair in pairs) pair.open,
];

List<String> _closes(Iterable<CharacterPair> pairs) => <String>[
  for (final CharacterPair pair in pairs) pair.close,
];

void main() {
  group('CursorConfiguration snapshot fields', () {
    test('maps every cursor-relevant option and resolved language field', () {
      final _CountingRegistry registry = _CountingRegistry()
        ..register('mylang', _richConfig);
      final _CountingService service = _CountingService(registry: registry);
      addTearDown(service.dispose);

      final MonacoEditorOptions options = _fullOptions();
      final CursorConfiguration configuration = CursorConfiguration(
        languageId: 'mylang',
        languageConfigurationService: service,
        options: options,
      );
      addTearDown(configuration.dispose);

      expect(configuration.languageId, 'mylang');
      expect(configuration.languageConfigurationService, same(service));
      expect(configuration.resolvedLanguageConfiguration, same(_richConfig));

      // `cursorCommon.ts:122-146`: option-derived fields.
      expect(configuration.readOnly, isTrue);
      expect(configuration.tabSize, 3);
      expect(configuration.indentSize, 3);
      expect(configuration.insertSpaces, isFalse);
      expect(configuration.stickyTabStops, isTrue);
      expect(configuration.useTabStops, isFalse);
      expect(configuration.trimWhitespaceOnDelete, isTrue);
      expect(configuration.wordSeparators, 'xyz');
      expect(configuration.emptySelectionClipboard, isFalse);
      expect(configuration.copyWithSyntaxHighlighting, isFalse);
      expect(configuration.multiCursorMergeOverlapping, isFalse);
      expect(configuration.multiCursorPaste, MonacoMultiCursorPaste.full);
      expect(configuration.multiCursorLimit, 123);
      expect(
        configuration.autoClosingBrackets,
        MonacoAutoClosingBehavior.always,
      );
      expect(
        configuration.autoClosingComments,
        MonacoAutoClosingBehavior.always,
      );
      expect(
        configuration.autoClosingQuotes,
        MonacoAutoClosingBehavior.beforeWhitespace,
      );
      expect(configuration.autoClosingDelete, 'always');
      expect(
        configuration.autoClosingOvertype,
        MonacoAutoClosingOvertype.never,
      );
      expect(configuration.autoSurround, MonacoAutoSurround.brackets);
      expect(configuration.autoIndent, MonacoAutoIndent.full);
      expect(configuration.wordSegmenterLocales, <String>['en', 'de']);
      expect(configuration.overtypeOnPaste, isFalse);
      // `cursorCommon.ts:183-185`: `InputMode.getInputMode()`; the port's
      // option is `MonacoEditorOptions.overtype` (default insert).
      expect(configuration.inputMode, 'insert');

      // `:157`: `getAutoClosingPairs()` — the explicitly configured pairs,
      // preserving the conditional `notIn` / `beforeText` payload.
      expect(_opens(configuration.autoClosingPairs), <String>['(', '"']);
      expect(_closes(configuration.autoClosingPairs), <String>[')', '"']);
      expect(configuration.autoClosingPairs[0].notIn, <String>['string']);
      expect(configuration.autoClosingPairs[0].beforeText, isNull);
      expect(configuration.autoClosingPairs[1].beforeText, r'\w');

      // `:159-164`: surrounding pairs become an `open -> close` map.
      expect(configuration.surroundingPairs, <String, String>{'<': '>'});

      // `:166-167`: `comments?.blockCommentStartToken ?? null`.
      expect(configuration.blockCommentStartToken, '/*');

      // Resolved-configuration snapshot fields read from the same cached
      // service resolution.
      expect(configuration.comments, same(_richConfig.comments));
      expect(_opens(configuration.brackets), <String>['{', '[']);
      expect(
        configuration.indentationRules,
        same(_richConfig.indentationRules),
      );
      expect(configuration.onEnterRules, hasLength(1));
      expect(configuration.onEnterRules.single.appendText, '// ');
      expect(configuration.wordPattern, r'[A-Za-z_]+');
      expect(configuration.foldingRules, same(_richConfig.foldingRules));
      expect(configuration.autoCloseBefore, 'xyz');

      // `:151-155`: this option set selects `always` / `beforeWhitespace`
      // strategies, so the `autoCloseBefore` set is not consulted.
      expect(configuration.shouldAutoCloseBefore.bracket('x'), isTrue);
      expect(configuration.shouldAutoCloseBefore.bracket('\n'), isTrue);
      expect(configuration.shouldAutoCloseBefore.comment('q'), isTrue);
      expect(configuration.shouldAutoCloseBefore.quote(' '), isTrue);
      expect(configuration.shouldAutoCloseBefore.quote('\t'), isTrue);
      expect(configuration.shouldAutoCloseBefore.quote('x'), isFalse);

      // All of those reads came from the single cached snapshot.
      expect(service.getCalls, 1);
      expect(registry.getCalls, 1);
    });

    test('multiCursorLimit is clamped to 1..100000 at the read site '
        '(editorOptions.ts:1320-1322)', () {
      // `EditorIntOption.validate` (`editorOptions.ts:1320-1322`) runs
      // `clampedInt` (`editorOptions.ts:1286-1297`) with the bounds from
      // the option registration (`editorOptions.ts:6662-6663`,
      // `10000, 1, 100000`), so upstream's cursor layer never sees a value
      // outside `1..100000`. The port clamps where it reads the option
      // (`_CursorOptionValues.from`), keeping the shared `_intOption`
      // helper untouched for the other int options.
      final _CountingRegistry registry = _CountingRegistry();
      final _CountingService service = _CountingService(registry: registry);
      addTearDown(service.dispose);

      CursorConfiguration configurationFor(int limit) {
        final CursorConfiguration configuration = CursorConfiguration(
          languageId: 'unknown',
          languageConfigurationService: service,
          options: MonacoEditorOptions(
            extraOptions: <String, Object?>{'multiCursorLimit': limit},
          ),
        );
        addTearDown(configuration.dispose);
        return configuration;
      }

      expect(configurationFor(0).multiCursorLimit, 1);
      expect(configurationFor(-5).multiCursorLimit, 1);
      expect(configurationFor(1000001).multiCursorLimit, 100000);
      expect(configurationFor(500).multiCursorLimit, 500);
      // The in-range bounds and the default round-trip untouched.
      expect(configurationFor(1).multiCursorLimit, 1);
      expect(configurationFor(100000).multiCursorLimit, 100000);
      expect(configurationFor(10000).multiCursorLimit, 10000);
    });

    test('defaults to an empty resolved config for an unregistered language '
        'and to option defaults', () {
      final _CountingRegistry registry = _CountingRegistry();
      final _CountingService service = _CountingService(registry: registry);
      addTearDown(service.dispose);

      final CursorConfiguration configuration = CursorConfiguration(
        languageId: 'unknown',
        languageConfigurationService: service,
        options: MonacoEditorOptions(detectIndentation: false),
      );
      addTearDown(configuration.dispose);

      expect(configuration.readOnly, isFalse);
      expect(configuration.tabSize, 4);
      expect(configuration.indentSize, 4);
      expect(configuration.insertSpaces, isTrue);
      expect(configuration.stickyTabStops, isFalse);
      expect(configuration.useTabStops, isTrue);
      expect(configuration.trimWhitespaceOnDelete, isFalse);
      expect(configuration.emptySelectionClipboard, isTrue);
      expect(configuration.copyWithSyntaxHighlighting, isTrue);
      expect(configuration.multiCursorMergeOverlapping, isTrue);
      expect(configuration.multiCursorPaste, MonacoMultiCursorPaste.spread);
      expect(configuration.multiCursorLimit, 10000);
      expect(
        configuration.autoClosingBrackets,
        MonacoAutoClosingBehavior.languageDefined,
      );
      expect(
        configuration.autoClosingComments,
        MonacoAutoClosingBehavior.languageDefined,
      );
      expect(
        configuration.autoClosingQuotes,
        MonacoAutoClosingBehavior.languageDefined,
      );
      expect(configuration.autoClosingDelete, 'auto');
      expect(configuration.autoClosingOvertype, MonacoAutoClosingOvertype.auto);
      expect(configuration.autoSurround, MonacoAutoSurround.languageDefined);
      expect(configuration.autoIndent, MonacoAutoIndent.advanced);
      expect(configuration.wordSegmenterLocales, isEmpty);
      expect(configuration.overtypeOnPaste, isTrue);
      expect(configuration.inputMode, 'insert');

      expect(configuration.autoClosingPairs, isEmpty);
      expect(configuration.surroundingPairs, isEmpty);
      expect(configuration.blockCommentStartToken, isNull);
      expect(configuration.comments, isNull);
      expect(configuration.brackets, isEmpty);
      expect(configuration.indentationRules, isNull);
      expect(configuration.onEnterRules, isEmpty);
      expect(configuration.wordPattern, isNull);
      expect(configuration.foldingRules, isNull);
      expect(configuration.autoCloseBefore, isNull);

      // `languageConfigurationRegistry.ts:131-136`: the service resolves an
      // unregistered language to an empty config; `languageDefined` uses the
      // built-in default sets in that case.
      expect(configuration.shouldAutoCloseBefore.quote('"'), isFalse);
      expect(configuration.shouldAutoCloseBefore.quote("'"), isFalse);
      expect(configuration.shouldAutoCloseBefore.quote(';'), isTrue);
      expect(configuration.shouldAutoCloseBefore.bracket('"'), isTrue);
      expect(configuration.shouldAutoCloseBefore.bracket("'"), isTrue);
      expect(configuration.shouldAutoCloseBefore.bracket('x'), isFalse);
      expect(configuration.shouldAutoCloseBefore.comment('"'), isTrue);
      expect(configuration.shouldAutoCloseBefore.comment('x'), isFalse);

      expect(service.getCalls, 1);
      expect(registry.getCalls, 1);
    });

    test('languageDefined uses the configured / built-in autoCloseBefore set '
        'and the config value overrides both defaults', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()
            ..register('mylang', _bracketConfig)
            ..register('auto', _autoCloseBeforeConfig);
      final LanguageConfigurationService service = LanguageConfigurationService(
        registry: registry,
      );
      addTearDown(service.dispose);

      final MonacoEditorOptions options = MonacoEditorOptions(
        detectIndentation: false,
      );
      final CursorConfiguration configuration = CursorConfiguration(
        languageId: 'mylang',
        languageConfigurationService: service,
        options: options,
      );
      addTearDown(configuration.dispose);

      // Built-in defaults differ for quotes vs brackets/comments
      // (`characterPair.ts:10-12`).
      expect(configuration.shouldAutoCloseBefore.quote('"'), isFalse);
      expect(configuration.shouldAutoCloseBefore.quote("'"), isFalse);
      expect(configuration.shouldAutoCloseBefore.quote(';'), isTrue);
      expect(configuration.shouldAutoCloseBefore.quote(' '), isTrue);
      expect(configuration.shouldAutoCloseBefore.quote('\t'), isTrue);
      expect(configuration.shouldAutoCloseBefore.quote('\n'), isTrue);
      expect(configuration.shouldAutoCloseBefore.bracket('"'), isTrue);
      expect(configuration.shouldAutoCloseBefore.bracket("'"), isTrue);
      expect(configuration.shouldAutoCloseBefore.bracket(';'), isTrue);
      expect(configuration.shouldAutoCloseBefore.bracket('x'), isFalse);
      expect(configuration.shouldAutoCloseBefore.comment('"'), isTrue);
      expect(configuration.shouldAutoCloseBefore.comment('x'), isFalse);

      // A configured `autoCloseBefore` replaces both default sets
      // (`characterPair.ts:34-35,44-46`).
      expect(
        configuration.update(
          languageId: 'auto',
          options: options,
          tabSize: 4,
          insertSpaces: true,
        ),
        isTrue,
      );
      expect(configuration.languageId, 'auto');
      expect(configuration.autoCloseBefore, 'xy');
      expect(configuration.shouldAutoCloseBefore.quote('x'), isTrue);
      expect(configuration.shouldAutoCloseBefore.quote('y'), isTrue);
      expect(configuration.shouldAutoCloseBefore.quote('q'), isFalse);
      expect(configuration.shouldAutoCloseBefore.quote(' '), isFalse);
      expect(configuration.shouldAutoCloseBefore.bracket('x'), isTrue);
      expect(configuration.shouldAutoCloseBefore.bracket('q'), isFalse);
      expect(configuration.shouldAutoCloseBefore.comment('y'), isTrue);
      expect(configuration.shouldAutoCloseBefore.comment('q'), isFalse);
    });

    test('always / never / beforeWhitespace strategies are applied', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()..register('mylang', _bracketConfig);
      final LanguageConfigurationService service = LanguageConfigurationService(
        registry: registry,
      );
      addTearDown(service.dispose);

      final MonacoEditorOptions base = MonacoEditorOptions(
        detectIndentation: false,
      );
      final CursorConfiguration configuration = CursorConfiguration(
        languageId: 'mylang',
        languageConfigurationService: service,
        options: base,
      );
      addTearDown(configuration.dispose);

      // `beforeWhitespace` is upstream's `' '` / `'\t'` predicate, not the
      // default auto-close-before set.
      final MonacoEditorOptions beforeWhitespace = base.copyWith(
        autoClosingBrackets: MonacoAutoClosingBehavior.beforeWhitespace,
        autoClosingQuotes: MonacoAutoClosingBehavior.beforeWhitespace,
        extraOptions: const <String, Object?>{
          'autoClosingComments': 'beforeWhitespace',
        },
      );
      expect(
        configuration.update(
          options: beforeWhitespace,
          tabSize: 4,
          insertSpaces: true,
        ),
        isTrue,
      );
      expect(
        configuration.autoClosingBrackets,
        MonacoAutoClosingBehavior.beforeWhitespace,
      );
      expect(
        configuration.autoClosingQuotes,
        MonacoAutoClosingBehavior.beforeWhitespace,
      );
      expect(
        configuration.autoClosingComments,
        MonacoAutoClosingBehavior.beforeWhitespace,
      );
      for (final bool Function(String) predicate in <bool Function(String)>[
        configuration.shouldAutoCloseBefore.bracket,
        configuration.shouldAutoCloseBefore.quote,
        configuration.shouldAutoCloseBefore.comment,
      ]) {
        expect(predicate(' '), isTrue);
        expect(predicate('\t'), isTrue);
        expect(predicate('\n'), isFalse);
        expect(predicate('x'), isFalse);
      }

      final MonacoEditorOptions never = base.copyWith(
        autoClosingBrackets: MonacoAutoClosingBehavior.never,
        autoClosingQuotes: MonacoAutoClosingBehavior.never,
        extraOptions: const <String, Object?>{'autoClosingComments': 'never'},
      );
      expect(
        configuration.update(options: never, tabSize: 4, insertSpaces: true),
        isTrue,
      );
      expect(configuration.shouldAutoCloseBefore.bracket(' '), isFalse);
      expect(configuration.shouldAutoCloseBefore.quote('x'), isFalse);
      expect(configuration.shouldAutoCloseBefore.comment('x'), isFalse);

      final MonacoEditorOptions always = base.copyWith(
        autoClosingBrackets: MonacoAutoClosingBehavior.always,
        autoClosingQuotes: MonacoAutoClosingBehavior.always,
        extraOptions: const <String, Object?>{'autoClosingComments': 'always'},
      );
      expect(
        configuration.update(options: always, tabSize: 4, insertSpaces: true),
        isTrue,
      );
      expect(configuration.shouldAutoCloseBefore.bracket('x'), isTrue);
      expect(configuration.shouldAutoCloseBefore.quote('x'), isTrue);
      expect(configuration.shouldAutoCloseBefore.comment('x'), isTrue);
    });

    test('model option overrides drive tabSize/insertSpaces/indentSize and '
        'normalizeIndentation', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()
            ..register('mylang', _bracketConfig)
            ..register('other', _otherConfig);
      final LanguageConfigurationService service = LanguageConfigurationService(
        registry: registry,
      );
      addTearDown(service.dispose);

      final MonacoEditorOptions options = MonacoEditorOptions(
        detectIndentation: false,
      );
      final CursorConfiguration configuration = CursorConfiguration(
        languageId: 'mylang',
        languageConfigurationService: service,
        options: options,
        tabSize: 8,
        insertSpaces: false,
        indentSize: 2,
      );
      addTearDown(configuration.dispose);

      expect(configuration.tabSize, 8);
      expect(configuration.insertSpaces, isFalse);
      expect(configuration.indentSize, 2);
      // `cursorCommon.ts:199-201`: normalizeIndentation(indentSize,
      // insertSpaces).
      expect(configuration.normalizeIndentation('\t  x'), '\t\tx');

      // A language-only switch keeps the explicit model overrides.
      expect(configuration.update(languageId: 'other'), isTrue);
      expect(configuration.languageId, 'other');
      expect(configuration.tabSize, 8);
      expect(configuration.insertSpaces, isFalse);
      expect(configuration.indentSize, 2);
      expect(_opens(configuration.brackets), <String>['<']);

      // A tabSize change without an explicit indentSize makes indentSize
      // track the new tab size, matching the model's default
      // `indentSize: 'tabSize'`.
      expect(configuration.update(tabSize: 4, insertSpaces: true), isTrue);
      expect(configuration.tabSize, 4);
      expect(configuration.indentSize, 4);
      expect(configuration.insertSpaces, isTrue);
      expect(configuration.normalizeIndentation('\t x'), '     x');

      // Model sizes default to the new option values when only options are
      // passed.
      final MonacoEditorOptions tab2 = options.copyWith(tabSize: 2);
      expect(configuration.update(options: tab2), isTrue);
      expect(configuration.tabSize, 2);
      expect(configuration.indentSize, 2);
      expect(configuration.insertSpaces, isTrue);

      // Sizes clamp at 1 like `TextModelResolvedOptions`.
      expect(
        configuration.update(
          options: tab2,
          tabSize: 0,
          insertSpaces: false,
          indentSize: 0,
        ),
        isTrue,
      );
      expect(configuration.tabSize, 1);
      expect(configuration.indentSize, 1);
    });
  });

  group('CursorConfiguration cache invalidation', () {
    test('repeated reads and cache hits avoid the service; unrelated options '
        'are ignored; relevant options rebuild without re-resolving', () {
      final _CountingRegistry registry = _CountingRegistry()
        ..register('mylang', _bracketConfig);
      final _CountingService service = _CountingService(registry: registry);
      addTearDown(service.dispose);

      final MonacoEditorOptions options = MonacoEditorOptions(
        detectIndentation: false,
      );
      final CursorConfiguration configuration = CursorConfiguration(
        languageId: 'mylang',
        languageConfigurationService: service,
        options: options,
        tabSize: 4,
        insertSpaces: true,
      );
      addTearDown(configuration.dispose);
      expect(service.getCalls, 1);
      expect(registry.getCalls, 1);

      for (int i = 0; i < 3; i++) {
        expect(_opens(configuration.autoClosingPairs), <String>['(', '{']);
        expect(configuration.surroundingPairs, <String, String>{
          '(': ')',
          '{': '}',
        });
        expect(configuration.wordPattern, r'[a-z]+');
        expect(configuration.brackets, hasLength(2));
      }
      expect(service.getCalls, 1);
      expect(registry.getCalls, 1);

      // A same-value update is a cache hit.
      expect(
        configuration.update(
          languageId: 'mylang',
          options: options,
          tabSize: 4,
          insertSpaces: true,
        ),
        isFalse,
      );
      expect(service.getCalls, 1);
      expect(registry.getCalls, 1);

      // A non-cursor option change (fontSize) is a cache hit too.
      final MonacoEditorOptions fontSizeOnly = options.copyWith(fontSize: 30);
      expect(
        configuration.update(
          options: fontSizeOnly,
          tabSize: 4,
          insertSpaces: true,
        ),
        isFalse,
      );
      expect(service.getCalls, 1);
      expect(registry.getCalls, 1);

      // A cursor-relevant option change rebuilds the snapshot; the cached
      // resolved language configuration is reused, so the service is not
      // called again.
      final MonacoEditorOptions never = fontSizeOnly.copyWith(
        autoClosingBrackets: MonacoAutoClosingBehavior.never,
      );
      expect(
        configuration.update(options: never, tabSize: 4, insertSpaces: true),
        isTrue,
      );
      expect(
        configuration.autoClosingBrackets,
        MonacoAutoClosingBehavior.never,
      );
      expect(configuration.shouldAutoCloseBefore.bracket('x'), isFalse);
      expect(_opens(configuration.autoClosingPairs), <String>['(', '{']);
      expect(service.getCalls, 1);
      expect(registry.getCalls, 1);

      // Same inputs again: cache hit.
      expect(
        configuration.update(options: never, tabSize: 4, insertSpaces: true),
        isFalse,
      );
      expect(service.getCalls, 1);

      // A model-option (detected indentation) change rebuilds without
      // re-resolving the language either.
      expect(
        configuration.update(options: never, tabSize: 2, insertSpaces: false),
        isTrue,
      );
      expect(configuration.tabSize, 2);
      expect(configuration.indentSize, 2);
      expect(configuration.insertSpaces, isFalse);
      expect(service.getCalls, 1);
      expect(registry.getCalls, 1);
    });

    test('switching languages resolves the new language once and reuses the '
        'service cache when switching back', () {
      final _CountingRegistry registry = _CountingRegistry()
        ..register('mylang', _bracketConfig)
        ..register('other', _otherConfig);
      final _CountingService service = _CountingService(registry: registry);
      addTearDown(service.dispose);

      final MonacoEditorOptions options = MonacoEditorOptions(
        detectIndentation: false,
      );
      final CursorConfiguration configuration = CursorConfiguration(
        languageId: 'mylang',
        languageConfigurationService: service,
        options: options,
      );
      addTearDown(configuration.dispose);
      expect(service.getCalls, 1);
      expect(registry.getCalls, 1);
      expect(_opens(configuration.brackets), <String>['(', '{']);
      expect(configuration.wordPattern, r'[a-z]+');

      // New language: one service lookup, one registry lookup.
      expect(
        configuration.update(
          languageId: 'other',
          options: options,
          tabSize: 4,
          insertSpaces: true,
        ),
        isTrue,
      );
      expect(configuration.languageId, 'other');
      expect(_opens(configuration.brackets), <String>['<']);
      expect(configuration.wordPattern, r'[A-Z]+');
      expect(configuration.comments?.lineComment, '#');
      expect(configuration.blockCommentStartToken, isNull);
      expect(service.getCalls, 2);
      expect(registry.getCalls, 2);

      // Back to `mylang`: the service still caches its resolution from the
      // first lookup, so only the service lookup count moves.
      expect(
        configuration.update(
          languageId: 'mylang',
          options: options,
          tabSize: 4,
          insertSpaces: true,
        ),
        isTrue,
      );
      expect(_opens(configuration.brackets), <String>['(', '{']);
      expect(service.getCalls, 3);
      expect(registry.getCalls, 2);

      // Another language never seen before resolves through the registry.
      expect(
        configuration.update(
          languageId: 'fresh',
          options: options,
          tabSize: 4,
          insertSpaces: true,
        ),
        isTrue,
      );
      expect(_opens(configuration.brackets), isEmpty);
      expect(configuration.autoClosingPairs, isEmpty);
      expect(configuration.surroundingPairs, isEmpty);
      expect(configuration.blockCommentStartToken, isNull);
      expect(configuration.comments, isNull);
      expect(service.getCalls, 4);
      expect(registry.getCalls, 3);

      // Same language: no service call at all.
      expect(
        configuration.update(
          languageId: 'fresh',
          options: options,
          tabSize: 4,
          insertSpaces: true,
        ),
        isFalse,
      );
      expect(service.getCalls, 4);
      expect(registry.getCalls, 3);
    });

    test('language-scoped config changes recompute only the affected language '
        'and reflect registration/disposal', () {
      final _CountingRegistry registry = _CountingRegistry()
        ..register('mylang', _bracketConfig)
        ..register('other', _otherConfig);
      final _CountingService service = _CountingService(registry: registry);
      addTearDown(service.dispose);

      final MonacoEditorOptions options = MonacoEditorOptions(
        detectIndentation: false,
      );
      final CursorConfiguration configuration = CursorConfiguration(
        languageId: 'mylang',
        languageConfigurationService: service,
        options: options,
      );
      addTearDown(configuration.dispose);
      expect(_opens(configuration.brackets), <String>['(', '{']);
      expect(service.getCalls, 1);
      expect(registry.getCalls, 1);

      // An unrelated language's registration invalidates nothing here.
      registry.register('other', _bracketConfig, 10);
      expect(_opens(configuration.brackets), <String>['(', '{']);
      expect(configuration.wordPattern, r'[a-z]+');
      expect(service.getCalls, 1);
      expect(registry.getCalls, 1);

      // A registration for the current language invalidates the service entry
      // and the cursor snapshot; the higher-priority config wins and
      // `blockCommentStartToken` becomes null because it only has a line
      // comment.
      final MonacoDisposable higher = registry.register(
        'mylang',
        _otherConfig,
        10,
      );
      addTearDown(higher);
      expect(_opens(configuration.brackets), <String>['<']);
      expect(configuration.wordPattern, r'[A-Z]+');
      expect(configuration.comments?.lineComment, '#');
      expect(configuration.blockCommentStartToken, isNull);
      expect(service.getCalls, 2);
      expect(registry.getCalls, 2);

      // Disposing that registration falls back to the lower registration.
      higher();
      expect(_opens(configuration.brackets), <String>['(', '{']);
      expect(configuration.wordPattern, r'[a-z]+');
      expect(configuration.blockCommentStartToken, isNull);
      expect(service.getCalls, 3);
      expect(registry.getCalls, 3);

      // A same-language registration with identical content still fires
      // upstream's onDidChange and recreates the snapshot; repeated reads
      // afterwards hit the cache.
      final MonacoDisposable again = registry.register(
        'mylang',
        _bracketConfig,
        20,
      );
      addTearDown(again);
      expect(service.getCalls, 4);
      expect(_opens(configuration.brackets), <String>['(', '{']);
      expect(_opens(configuration.autoClosingPairs), <String>['(', '{']);
      expect(_opens(configuration.brackets), <String>['(', '{']);
      expect(service.getCalls, 4);
    });

    test('a global brackets override clears every language and is reflected '
        'in brackets, pairs and surrounding pairs', () {
      final _CountingRegistry registry = _CountingRegistry()
        ..register('mylang', _bracketConfig);
      final _CountingService service = _CountingService(registry: registry);
      addTearDown(service.dispose);

      final MonacoEditorOptions options = MonacoEditorOptions(
        detectIndentation: false,
      );
      final CursorConfiguration configuration = CursorConfiguration(
        languageId: 'mylang',
        languageConfigurationService: service,
        options: options,
      );
      addTearDown(configuration.dispose);
      expect(_opens(configuration.brackets), <String>['(', '{']);
      expect(_opens(configuration.autoClosingPairs), <String>['(', '{']);
      expect(configuration.surroundingPairs, <String, String>{
        '(': ')',
        '{': '}',
      });
      expect(service.getCalls, 1);
      expect(registry.getCalls, 1);

      const List<CharacterPair> angle = <CharacterPair>[
        CharacterPair('<', '>'),
      ];
      service.setGlobalBracketsOverride(angle);
      expect(_opens(configuration.brackets), <String>['<']);
      expect(_opens(configuration.autoClosingPairs), <String>['<']);
      expect(configuration.surroundingPairs, <String, String>{'<': '>'});
      expect(configuration.wordPattern, r'[a-z]+');
      expect(service.getCalls, 2);
      expect(registry.getCalls, 2);

      // Setting the same override again is an upstream no-op (no event).
      service.setGlobalBracketsOverride(<CharacterPair>[
        CharacterPair('<', '>'),
      ]);
      expect(service.getCalls, 2);
      expect(registry.getCalls, 2);

      // Removing the global override restores the registered brackets.
      service.setGlobalBracketsOverride(null);
      expect(_opens(configuration.brackets), <String>['(', '{']);
      expect(_opens(configuration.autoClosingPairs), <String>['(', '{']);
      expect(service.getCalls, 3);
      expect(registry.getCalls, 3);

      // A language-scoped override fires only that language's event and is
      // reflected too.
      service.setBracketsOverride('mylang', <CharacterPair>[
        CharacterPair('[', ']'),
      ]);
      expect(_opens(configuration.brackets), <String>['[']);
      expect(_opens(configuration.autoClosingPairs), <String>['[']);
      expect(configuration.surroundingPairs, <String, String>{'[': ']'});
      expect(service.getCalls, 4);
      expect(registry.getCalls, 4);

      service.setBracketsOverride('mylang', null);
      expect(_opens(configuration.brackets), <String>['(', '{']);
      expect(service.getCalls, 5);
      expect(registry.getCalls, 5);
    });

    test('global null and empty language-id events invalidate; unrelated and '
        'language-scoped events filter by affects', () {
      final _EmittingService service = _EmittingService(
        registry: LanguageConfigurationRegistry(),
      );
      addTearDown(service.dispose);
      service.configuration = _bracketConfig;

      final MonacoEditorOptions options = MonacoEditorOptions(
        detectIndentation: false,
      );
      final CursorConfiguration configuration = CursorConfiguration(
        languageId: 'mylang',
        languageConfigurationService: service,
        options: options,
      );
      expect(service.getCalls, 1);
      expect(_opens(configuration.brackets), <String>['(', '{']);

      // An event for another language does not resolve and the snapshot keeps
      // the old values even if the service's answer would differ.
      service.configuration = _otherConfig;
      service.emit(const LanguageConfigurationServiceChangeEvent('other'));
      expect(service.getCalls, 1);
      expect(_opens(configuration.brackets), <String>['(', '{']);
      expect(configuration.languageId, 'mylang');

      // Null language id is upstream `undefined`: global.
      service.emit(const LanguageConfigurationServiceChangeEvent(null));
      expect(service.getCalls, 2);
      expect(_opens(configuration.brackets), <String>['<']);
      expect(configuration.wordPattern, r'[A-Z]+');
      expect(configuration.comments?.lineComment, '#');

      // Empty string is falsy upstream (`!this.languageId`), so also global.
      service.configuration = _bracketConfig;
      service.emit(const LanguageConfigurationServiceChangeEvent(''));
      expect(service.getCalls, 3);
      expect(_opens(configuration.brackets), <String>['(', '{']);
      expect(configuration.wordPattern, r'[a-z]+');

      // The current language's own event recomputes even for identical
      // content (upstream recreates the cursor configuration on
      // onDidChangeLanguageConfiguration).
      service.emit(const LanguageConfigurationServiceChangeEvent('mylang'));
      expect(service.getCalls, 4);

      // A different language still does not.
      service.emit(const LanguageConfigurationServiceChangeEvent('other'));
      expect(service.getCalls, 4);

      // After dispose the listener is gone: a global event does nothing.
      configuration.dispose();
      expect(service.hasListeners, isFalse);
      service.configuration = _otherConfig;
      service.emit(const LanguageConfigurationServiceChangeEvent(null));
      expect(service.getCalls, 4);
      expect(_opens(configuration.brackets), <String>['(', '{']);

      // Reads keep the last snapshot; update is rejected after dispose.
      expect(configuration.readOnly, isFalse);
      expect(() => configuration.update(languageId: 'other'), throwsStateError);
    });

    test('dispose detaches the listener, is idempotent, keeps reads and '
        'leaves an injected service caller-owned', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()..register('mylang', _bracketConfig);
      final LanguageConfigurationService service = LanguageConfigurationService(
        registry: registry,
      );

      final CursorConfiguration configuration = CursorConfiguration(
        languageId: 'mylang',
        languageConfigurationService: service,
        options: MonacoEditorOptions(detectIndentation: false),
      );
      expect(service.hasChangeListeners, isTrue);
      expect(registry.hasChangeListeners, isTrue);

      configuration.dispose();
      configuration.dispose(); // idempotent
      expect(configuration.isDisposed, isTrue);
      expect(service.hasChangeListeners, isFalse);
      // The caller's service is not disposed: it still listens to its registry
      // and can resolve configurations.
      expect(registry.hasChangeListeners, isTrue);

      registry.register('mylang', _otherConfig, 10);
      expect(_opens(configuration.brackets), <String>['(', '{']);
      expect(
        _opens(
          service.getLanguageConfiguration('mylang').underlyingConfig.brackets,
        ),
        <String>['<'],
      );
      service.dispose();
      expect(registry.hasChangeListeners, isFalse);
    });
  });

  group('MonacoEditorController cursorConfiguration wiring', () {
    test('exposes a cached snapshot synced with the controller language, '
        'options and resolved configuration', () {
      final _CountingRegistry registry = _CountingRegistry()
        ..register('mylang', _richConfig);
      final _CountingService service = _CountingService(registry: registry);
      final MonacoEditorController controller = MonacoEditorController(
        text: 'ab',
        languageId: 'mylang',
        languageConfigurationService: service,
        options: MonacoEditorOptions(
          detectIndentation: false,
          readOnly: true,
          tabSize: 2,
          insertSpaces: false,
          wordSeparators: 'xyz',
          autoClosingBrackets: MonacoAutoClosingBehavior.never,
          autoIndent: MonacoAutoIndent.full,
        ),
      );
      addTearDown(() {
        controller.dispose();
        service.dispose();
      });

      final CursorConfiguration configuration = controller.cursorConfiguration;
      expect(identical(configuration, controller.cursorConfiguration), isTrue);
      expect(configuration.languageId, 'mylang');
      expect(configuration.readOnly, isTrue);
      expect(configuration.tabSize, 2);
      expect(configuration.indentSize, 2);
      expect(configuration.insertSpaces, isFalse);
      expect(configuration.wordSeparators, 'xyz');
      expect(
        configuration.autoClosingBrackets,
        MonacoAutoClosingBehavior.never,
      );
      expect(configuration.autoIndent, MonacoAutoIndent.full);
      expect(_opens(configuration.brackets), <String>['{', '[']);
      expect(_opens(configuration.autoClosingPairs), <String>['(', '"']);
      expect(configuration.surroundingPairs, <String, String>{'<': '>'});
      expect(configuration.blockCommentStartToken, '/*');
      expect(configuration.shouldAutoCloseBefore.bracket('x'), isFalse);
      expect(
        identical(
          configuration.resolvedLanguageConfiguration,
          controller.languageConfiguration,
        ),
        isTrue,
      );

      // Baseline counts after construction: repeated controller getter reads
      // and cursor fields do not resolve again.
      service.getCalls = 0;
      registry.getCalls = 0;
      expect(identical(controller.cursorConfiguration, configuration), isTrue);
      expect(configuration.wordPattern, r'[A-Za-z_]+');
      expect(configuration.shouldAutoCloseBefore.quote('"'), isFalse);
      expect(service.getCalls, 0);
      expect(registry.getCalls, 0);
      // `controller.languageConfiguration` reads the service cache; no
      // registry lookup either.
      expect(controller.languageConfiguration, isNotNull);
      expect(service.getCalls, 1);
      expect(registry.getCalls, 0);
    });

    test('language switch, service events, bracket override and options '
        'changes update the snapshot; listeners observe the refreshed '
        'snapshot', () {
      final _CountingRegistry registry = _CountingRegistry()
        ..register('mylang', _bracketConfig)
        ..register('other', _otherConfig);
      final _CountingService service = _CountingService(registry: registry);
      final MonacoEditorController controller = MonacoEditorController(
        text: 'ab',
        languageId: 'mylang',
        languageConfigurationService: service,
        options: MonacoEditorOptions(detectIndentation: false),
      );
      addTearDown(() {
        controller.dispose();
        service.dispose();
      });
      final CursorConfiguration configuration = controller.cursorConfiguration;
      expect(configuration.languageId, 'mylang');
      expect(_opens(configuration.brackets), <String>['(', '{']);
      expect(configuration.blockCommentStartToken, isNull);

      // Language switch: the snapshot resolves the new language and the
      // controller's language id matches it.
      controller.languageId = 'other';
      expect(configuration.languageId, 'other');
      expect(_opens(configuration.brackets), <String>['<']);
      expect(configuration.wordPattern, r'[A-Z]+');
      expect(configuration.comments?.lineComment, '#');

      // Language-configuration consumers see the refreshed cursor snapshot
      // inside the change notification (the cursor listener was registered
      // before the controller forwards the event).
      List<String>? opensAtNotification;
      int events = 0;
      controller.addLanguageConfigurationChangeListener(() {
        events++;
        opensAtNotification = _opens(controller.cursorConfiguration.brackets);
      });

      // A language-scoped registration for the current language updates the
      // snapshot and notifies the controller's listeners.
      final MonacoDisposable higher = registry.register(
        'other',
        _bracketConfig,
        10,
      );
      addTearDown(higher);
      expect(events, 1);
      expect(opensAtNotification, <String>['(', '{']);
      expect(_opens(configuration.brackets), <String>['(', '{']);
      expect(configuration.wordPattern, r'[a-z]+');
      // `_otherConfig` still contributes its line comment (field-wise
      // composition); the block comment start token stays absent.
      expect(configuration.comments?.lineComment, '#');
      expect(configuration.blockCommentStartToken, isNull);
      expect(_opens(configuration.autoClosingPairs), <String>['(', '{']);

      // A language-scoped `editor.language.brackets` override is reflected.
      service.setBracketsOverride('other', <CharacterPair>[
        CharacterPair('<', '>'),
      ]);
      expect(events, 2);
      expect(opensAtNotification, <String>['<']);
      expect(_opens(configuration.brackets), <String>['<']);
      expect(_opens(configuration.autoClosingPairs), <String>['<']);

      // A global override reaches the current language via affects(null) and
      // invalidates its cache, but the language-scoped
      // `editor.language.brackets` value still takes precedence
      // (`LanguageConfigurationService.bracketsOverrideFor`: local ?? global).
      service.setGlobalBracketsOverride(<CharacterPair>[
        CharacterPair('{', '}'),
      ]);
      expect(events, 3);
      expect(opensAtNotification, <String>['<']);
      expect(_opens(configuration.brackets), <String>['<']);
      expect(_opens(configuration.autoClosingPairs), <String>['<']);

      // Removing the global override fires another global event; the local
      // override remains.
      service.setGlobalBracketsOverride(null);
      expect(events, 4);
      expect(_opens(configuration.brackets), <String>['<']);

      // Remove the local override too; the higher registration still wins
      // over the original `other` registration.
      service.setBracketsOverride('other', null);
      expect(events, 5);
      expect(_opens(configuration.brackets), <String>['(', '{']);

      // Cursor-relevant option changes rebuild the snapshot without
      // re-resolving the language configuration.
      service.getCalls = 0;
      registry.getCalls = 0;
      controller.options = controller.options.copyWith(
        autoClosingBrackets: MonacoAutoClosingBehavior.always,
        tabSize: 3,
        insertSpaces: false,
        wordSeparators: 'abc',
      );
      expect(
        configuration.autoClosingBrackets,
        MonacoAutoClosingBehavior.always,
      );
      expect(configuration.tabSize, 3);
      expect(configuration.indentSize, 3);
      expect(configuration.insertSpaces, isFalse);
      expect(configuration.wordSeparators, 'abc');
      expect(configuration.shouldAutoCloseBefore.bracket('x'), isTrue);
      expect(service.getCalls, 0);
      expect(registry.getCalls, 0);

      // An unrelated option change leaves the snapshot and counts untouched.
      final CursorConfiguration beforeFont = controller.cursorConfiguration;
      controller.options = controller.options.copyWith(fontSize: 30);
      expect(identical(controller.cursorConfiguration, beforeFont), isTrue);
      expect(configuration.tabSize, 3);
      expect(configuration.wordSeparators, 'abc');
      expect(service.getCalls, 0);
      expect(registry.getCalls, 0);

      // `setModel(..., languageId: ...)` switches the language. The earlier
      // global brackets overrides cleared the whole service cache, so
      // `mylang` is resolved once through the registry (one service lookup).
      final Document second = Document.create('cd');
      addTearDown(second.dispose);
      controller.setModel(second, languageId: 'mylang');
      expect(configuration.languageId, 'mylang');
      expect(_opens(configuration.brackets), <String>['(', '{']);
      expect(configuration.tabSize, 3);
      expect(service.getCalls, 1);
      expect(registry.getCalls, 1);

      // `other` was re-resolved by its last service event after the global
      // cache clear, so switching back to it stays on the service cache (no
      // registry lookup). Other controller consumers may also read the cached
      // `languageConfiguration` during the change event, so only the registry
      // count is asserted exactly here.
      service.getCalls = 0;
      registry.getCalls = 0;
      controller.languageId = 'other';
      expect(configuration.languageId, 'other');
      expect(_opens(configuration.brackets), <String>['(', '{']);
      expect(service.getCalls, greaterThanOrEqualTo(1));
      expect(registry.getCalls, 0);
    });

    test('indentation actions update the cursor snapshot when the effective '
        'model options change', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '  ab\n    cd',
        options: MonacoEditorOptions(
          detectIndentation: false,
          tabSize: 2,
          insertSpaces: true,
        ),
      );
      addTearDown(controller.dispose);

      final CursorConfiguration configuration = controller.cursorConfiguration;
      expect(configuration.tabSize, 2);
      expect(configuration.insertSpaces, isTrue);
      expect(configuration.indentSize, 2);

      // `indentationToTabs` rewrites the leading whitespace and calls
      // `model.updateOptions({ insertSpaces: false })`, which upstream turns
      // into a cursor-configuration recreation (`viewModelImpl.ts:557-558`).
      expect(
        controller.executeCommand('editor.action.indentationToTabs'),
        isNot(false),
      );
      expect(configuration.insertSpaces, isFalse);
      expect(configuration.tabSize, 2);
      expect(configuration.indentSize, 2);
      expect(configuration.insertSpaces, controller.insertSpaces);

      // `detectIndentation` re-guesses from content and updates the snapshot.
      expect(
        controller.executeCommand('editor.action.detectIndentation'),
        isNot(false),
      );
      expect(configuration.tabSize, controller.tabSize);
      expect(configuration.insertSpaces, controller.insertSpaces);
      expect(configuration.indentSize, controller.tabSize);
    });

    test(
      'a language switch preserves detected indentation in the snapshot',
      () {
        final LanguageConfigurationRegistry registry =
            LanguageConfigurationRegistry()
              ..register('mylang', _bracketConfig)
              ..register('other', _otherConfig);
        final LanguageConfigurationService service =
            LanguageConfigurationService(registry: registry);
        final MonacoEditorController controller = MonacoEditorController(
          text: '  ab\n    cd',
          languageId: 'mylang',
          languageConfigurationService: service,
          options: MonacoEditorOptions(tabSize: 4, insertSpaces: true),
        );
        addTearDown(() {
          controller.dispose();
          service.dispose();
        });

        // `detectIndentation` is on by default: the content votes for 2 spaces,
        // so the effective model options differ from `options.tabSize` (4).
        expect(controller.tabSize, 2);
        expect(controller.insertSpaces, isTrue);
        final CursorConfiguration configuration =
            controller.cursorConfiguration;
        expect(configuration.tabSize, 2);
        expect(configuration.indentSize, 2);
        expect(configuration.insertSpaces, isTrue);
        expect(_opens(configuration.brackets), <String>['(', '{']);

        // The model language change recreates the snapshot for the new language
        // without resetting the effective (detected) model options.
        controller.languageId = 'other';
        expect(configuration.languageId, 'other');
        expect(_opens(configuration.brackets), <String>['<']);
        expect(configuration.tabSize, 2);
        expect(configuration.indentSize, 2);
        expect(configuration.insertSpaces, isTrue);
      },
    );

    test('controller dispose disposes its cursor configuration and detaches '
        'both service subscriptions', () {
      final _CountingRegistry registry = _CountingRegistry()
        ..register('mylang', _bracketConfig);
      final MonacoEditorController controller = MonacoEditorController(
        text: 'ab',
        languageId: 'mylang',
        languageConfigurations: registry,
        options: MonacoEditorOptions(detectIndentation: false),
      );
      final LanguageConfigurationService service =
          controller.languageConfigurationService;
      final CursorConfiguration configuration = controller.cursorConfiguration;
      expect(service.hasChangeListeners, isTrue);

      controller.dispose();
      expect(configuration.isDisposed, isTrue);
      expect(service.hasChangeListeners, isFalse);
      expect(registry.hasChangeListeners, isFalse);
      expect(
        () => configuration.update(languageId: 'mylang'),
        throwsStateError,
      );

      // Disposing twice is a no-op (the controller and service are idempotent).
      controller.dispose();
      service.dispose();
    });
  });
}
