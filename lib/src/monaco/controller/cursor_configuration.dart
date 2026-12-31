// Cached cursor-level configuration derived from the resolved language
// configuration and the editor options.
//
// 1:1 reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/common/cursorCommon.ts:51-248` — `CursorConfiguration`:
//     the readonly snapshot the cursor/type operations read. Option fields come
//     from `EditorOption.*` (`:122-146`), tab/indent/insertSpaces from the
//     model options (`:123-125`), `shouldAutoCloseBefore` from
//     `_getShouldAutoClose` (`:151-155,203-219`), and the language data from
//     `ILanguageConfigurationService.getLanguageConfiguration(languageId)`
//     (`:157-167`: auto-closing pairs, surrounding pairs, block comment start
//     token). A global change reaches every language through
//     `LanguageConfigurationServiceChangeEvent.affects` (`:157-217`).
//   * `src/vs/editor/common/viewModel/viewModelImpl.ts:88,313-316,528-558` —
//     the view model creates one `CursorConfiguration` and recreates it when
//     `CursorConfiguration.shouldRecreate(e)` or the model language / options /
//     language configuration changes. Field reads never touch the service
//     again; the cached snapshot is the whole point of the class.
//   * `src/vs/editor/common/languages/languageConfigurationRegistry.ts:49-55,
//     59-121` — `LanguageConfigurationService.onDidChange`; global changes
//     carry `undefined` (port: null/empty) and affect every language, other
//     changes name the single affected language (`affects`).
//   * `src/vs/editor/common/languages/supports/characterPair.ts:10-12,34-46`
//     — `getAutoCloseBeforeSet(forQuotes)` and the default auto-close-before
//     sets used by the `languageDefined` strategies.
//
// Port differences:
//   * The port has no `IEditorConfiguration` layout/font metrics, so the
//     layout-derived fields (`pageSize`, `lineHeight`,
//     `typicalHalfwidthCharacterWidth`) are not modeled here; `inputMode`
//     is modeled as the port's `overtype` option (see the getter).
//     `electricChars` and `onElectricCharacter`
//     (`cursorCommon.ts:171-181,190-196`) are modeled: the snapshot builds
//     `RichEditBrackets` / `BracketElectricCharacterSupport` from the
//     resolved `brackets` — the port's home for upstream
//     `ResolvedLanguageConfiguration.brackets` / `.electricCharacter`
//     (`languageConfigurationRegistry.ts:405-419`) — and caches the
//     distinct electric characters with it.
//   * Upstream's `CursorConfiguration` is immutable and the view model
//     recreates it. This class wraps the same immutable snapshot in an
//     updatable object: `update()` replaces the effective language / model /
//     option inputs and the class subscribes to
//     `LanguageConfigurationService.onDidChange` itself, so standalone users
//     get the same invalidation without a view model.
//     `MonacoEditorController` owns one instance, updates it on language /
//     options / indentation changes and disposes it.
//   * Beyond the fields upstream reads from the language configuration
//     (`autoClosingPairs`, `surroundingPairs`, `blockCommentStartToken`,
//     `shouldAutoCloseBefore`), the snapshot keeps the rest of the resolved
//     configuration (`comments`, `brackets`, `indentationRules`,
//     `onEnterRules`, `wordPattern`, `foldingRules`, `autoCloseBefore`) so
//     consumers can read the same cached resolution without resolving again.

import '../language/auto_closing.dart'
    show
        kAutoCloseBeforeLanguageDefinedBrackets,
        kAutoCloseBeforeLanguageDefinedQuotes;
import '../language/electric_character.dart'
    show
        BracketElectricCharacterSupport,
        ElectricCharacterAction,
        RichEditBrackets;
import '../language/language_configuration.dart';
import '../language/language_features.dart' show MonacoDisposable;
import '../language/tokenization/tokenization_types.dart' show TokenizedToken;
import '../textbuffer/indentation.dart' as indentation;
import 'editor_options.dart';

/// The three predicates upstream `CursorConfiguration.shouldAutoCloseBefore`
/// (`cursorCommon.ts:80,151-155`) exposes: whether a quote / bracket / comment
/// auto-closing pair may be inserted when [ch] is the character after the
/// caret.
///
/// Upstream stores `{ quote, bracket, comment }` functions built from the
/// `autoClosingQuotes` / `autoClosingBrackets` / `autoClosingComments`
/// strategies and the language configuration's `autoCloseBefore` set.
class CursorShouldAutoCloseBefore {
  const CursorShouldAutoCloseBefore({
    required this.quote,
    required this.bracket,
    required this.comment,
  });

  /// Upstream `shouldAutoCloseBefore.quote` (`autoClosingQuotes`).
  final bool Function(String ch) quote;

  /// Upstream `shouldAutoCloseBefore.bracket` (`autoClosingBrackets`).
  final bool Function(String ch) bracket;

  /// Upstream `shouldAutoCloseBefore.comment` (`autoClosingComments`).
  final bool Function(String ch) comment;
}

/// Cursor-relevant option values, extracted once per snapshot so
/// [CursorConfiguration.update] can compare them without depending on the
/// full [MonacoEditorOptions] object (an unrelated `fontSize` change must not
/// invalidate the snapshot).
class _CursorOptionValues {
  const _CursorOptionValues({
    required this.readOnly,
    required this.stickyTabStops,
    required this.useTabStops,
    required this.trimWhitespaceOnDelete,
    required this.wordSeparators,
    required this.emptySelectionClipboard,
    required this.copyWithSyntaxHighlighting,
    required this.multiCursorMergeOverlapping,
    required this.multiCursorPaste,
    required this.multiCursorLimit,
    required this.autoClosingBrackets,
    required this.autoClosingComments,
    required this.autoClosingQuotes,
    required this.autoClosingDelete,
    required this.autoClosingOvertype,
    required this.autoSurround,
    required this.autoIndent,
    required this.wordSegmenterLocales,
    required this.overtypeOnPaste,
    required this.overtype,
  });

  factory _CursorOptionValues.from(MonacoEditorOptions options) {
    return _CursorOptionValues(
      readOnly: options.readOnly,
      stickyTabStops: _boolOption(options, 'stickyTabStops', false),
      useTabStops: _boolOption(options, 'useTabStops', true),
      trimWhitespaceOnDelete: _boolOption(
        options,
        'trimWhitespaceOnDelete',
        false,
      ),
      wordSeparators: options.wordSeparators,
      emptySelectionClipboard: options.emptySelectionClipboard,
      copyWithSyntaxHighlighting: _boolOption(
        options,
        'copyWithSyntaxHighlighting',
        true,
      ),
      multiCursorMergeOverlapping: _boolOption(
        options,
        'multiCursorMergeOverlapping',
        true,
      ),
      multiCursorPaste: options.multiCursorPaste,
      multiCursorLimit: _clampedIntOption(
        options,
        'multiCursorLimit',
        10000,
        1,
        100000,
      ),
      autoClosingBrackets: options.autoClosingBrackets,
      autoClosingComments: _autoClosingBehaviorOption(
        options,
        'autoClosingComments',
        MonacoAutoClosingBehavior.languageDefined,
      ),
      autoClosingQuotes: options.autoClosingQuotes,
      autoClosingDelete: _stringOption(options, 'autoClosingDelete', 'auto'),
      autoClosingOvertype: options.autoClosingOvertype,
      autoSurround: options.autoSurround,
      autoIndent: options.autoIndent,
      wordSegmenterLocales: _stringListOption(options, 'wordSegmenterLocales'),
      overtypeOnPaste: _boolOption(options, 'overtypeOnPaste', true),
      overtype: options.overtype,
    );
  }

  final bool readOnly;
  final bool stickyTabStops;
  final bool useTabStops;
  final bool trimWhitespaceOnDelete;
  final String wordSeparators;
  final bool emptySelectionClipboard;
  final bool copyWithSyntaxHighlighting;
  final bool multiCursorMergeOverlapping;
  final MonacoMultiCursorPaste multiCursorPaste;
  final int multiCursorLimit;
  final MonacoAutoClosingBehavior autoClosingBrackets;
  final MonacoAutoClosingBehavior autoClosingComments;
  final MonacoAutoClosingBehavior autoClosingQuotes;
  final String autoClosingDelete;
  final MonacoAutoClosingOvertype autoClosingOvertype;
  final MonacoAutoSurround autoSurround;
  final MonacoAutoIndent autoIndent;
  final List<String> wordSegmenterLocales;
  final bool overtypeOnPaste;
  final bool overtype;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is _CursorOptionValues &&
        other.readOnly == readOnly &&
        other.stickyTabStops == stickyTabStops &&
        other.useTabStops == useTabStops &&
        other.trimWhitespaceOnDelete == trimWhitespaceOnDelete &&
        other.wordSeparators == wordSeparators &&
        other.emptySelectionClipboard == emptySelectionClipboard &&
        other.copyWithSyntaxHighlighting == copyWithSyntaxHighlighting &&
        other.multiCursorMergeOverlapping == multiCursorMergeOverlapping &&
        other.multiCursorPaste == multiCursorPaste &&
        other.multiCursorLimit == multiCursorLimit &&
        other.autoClosingBrackets == autoClosingBrackets &&
        other.autoClosingComments == autoClosingComments &&
        other.autoClosingQuotes == autoClosingQuotes &&
        other.autoClosingDelete == autoClosingDelete &&
        other.autoClosingOvertype == autoClosingOvertype &&
        other.autoSurround == autoSurround &&
        other.autoIndent == autoIndent &&
        _stringListEquals(other.wordSegmenterLocales, wordSegmenterLocales) &&
        other.overtypeOnPaste == overtypeOnPaste &&
        other.overtype == overtype;
  }

  @override
  int get hashCode => Object.hashAll(<Object?>[
    readOnly,
    stickyTabStops,
    useTabStops,
    trimWhitespaceOnDelete,
    wordSeparators,
    emptySelectionClipboard,
    copyWithSyntaxHighlighting,
    multiCursorMergeOverlapping,
    multiCursorPaste,
    multiCursorLimit,
    autoClosingBrackets,
    autoClosingComments,
    autoClosingQuotes,
    autoClosingDelete,
    autoClosingOvertype,
    autoSurround,
    autoIndent,
    Object.hashAll(wordSegmenterLocales),
    overtypeOnPaste,
    overtype,
  ]);
}

bool _boolOption(MonacoEditorOptions options, String key, bool fallback) {
  final Object? value = options.optionValue(key);
  return value is bool ? value : fallback;
}

int _intOption(MonacoEditorOptions options, String key, int fallback) {
  final Object? value = options.optionValue(key);
  if (value is int) return value;
  if (value is num) return value.toInt();
  return fallback;
}

/// The `EditorIntOption` clamp applied at this option's read site:
/// `validate` (`editorOptions.ts:1320-1322`) runs `clampedInt`
/// (`editorOptions.ts:1286-1297`), i.e. `max(minimum, min(maximum, value))`,
/// with the bounds from the registration. `multiCursorLimit` registers
/// `EditorIntOption(..., 10000, 1, 100000)` (`editorOptions.ts:6662-6663`),
/// so upstream's cursor layer only ever sees `1..100000`.
///
/// Kept option-specific: the shared [_intOption] serves the other int
/// options, whose upstream bounds (if any) differ.
int _clampedIntOption(
  MonacoEditorOptions options,
  String key,
  int fallback,
  int minimum,
  int maximum,
) {
  final int value = _intOption(options, key, fallback);
  if (value < minimum) return minimum;
  if (value > maximum) return maximum;
  return value;
}

String _stringOption(MonacoEditorOptions options, String key, String fallback) {
  final Object? value = options.optionValue(key);
  return value is String ? value : fallback;
}

List<String> _stringListOption(MonacoEditorOptions options, String key) {
  final Object? value = options.optionValue(key);
  if (value is! List) return const <String>[];
  return List<String>.unmodifiable(value.whereType<String>());
}

MonacoAutoClosingBehavior _autoClosingBehaviorOption(
  MonacoEditorOptions options,
  String key,
  MonacoAutoClosingBehavior fallback,
) {
  final Object? value = options.optionValue(key);
  if (value is String) {
    for (final MonacoAutoClosingBehavior behavior
        in MonacoAutoClosingBehavior.values) {
      if (behavior.name == value) return behavior;
    }
  }
  return fallback;
}

bool _stringListEquals(List<String> a, List<String> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// 1:1: `CursorConfiguration._getShouldAutoClose` (`cursorCommon.ts:203-219`).
///
/// `languageDefined` uses [languageDefinedSet] (`getAutoCloseBeforeSet`);
/// `beforeWhitespace` is upstream's two-character predicate (`' '` or `'\t'`);
/// `always`/`never` ignore the character.
bool Function(String ch) _shouldAutoClose(
  MonacoAutoClosingBehavior strategy,
  String languageDefinedSet,
) {
  switch (strategy) {
    case MonacoAutoClosingBehavior.always:
      return (String ch) => true;
    case MonacoAutoClosingBehavior.never:
      return (String ch) => false;
    case MonacoAutoClosingBehavior.beforeWhitespace:
      return (String ch) => ch == ' ' || ch == '\t';
    case MonacoAutoClosingBehavior.languageDefined:
      return (String ch) => languageDefinedSet.contains(ch);
  }
}

/// One immutable cursor-configuration snapshot: the option values and the
/// resolved-language data at the time it was built.
class _CursorSnapshot {
  _CursorSnapshot._({
    required this.optionValues,
    required this.tabSize,
    required this.indentSize,
    required this.insertSpaces,
    required this.autoClosingPairs,
    required this.surroundingPairs,
    required this.surroundingPairList,
    required this.blockCommentStartToken,
    required this.comments,
    required this.brackets,
    required this.indentationRules,
    required this.onEnterRules,
    required this.wordPattern,
    required this.wordPatternFlags,
    required this.foldingRules,
    required this.autoCloseBefore,
    required this.shouldAutoCloseBefore,
    required this.richEditBrackets,
    required this.electricSupport,
    required this.electricChars,
  });

  factory _CursorSnapshot.from({
    required _CursorOptionValues optionValues,
    required int tabSize,
    required int indentSize,
    required bool insertSpaces,
    required String languageId,
    required LanguageConfiguration languageConfiguration,
  }) {
    // `CharacterPairSupport`: `config.autoCloseBefore` when it is a string,
    // otherwise the per-quote / per-bracket built-in default set.
    final String quoteAutoCloseBefore =
        languageConfiguration.autoCloseBefore ??
        kAutoCloseBeforeLanguageDefinedQuotes;
    final String bracketAutoCloseBefore =
        languageConfiguration.autoCloseBefore ??
        kAutoCloseBeforeLanguageDefinedBrackets;
    final List<CharacterPair> effectiveSurroundingPairs =
        List<CharacterPair>.unmodifiable(
          languageConfiguration.effectiveSurroundingPairs,
        );
    final Map<String, String> surroundingPairs = <String, String>{
      for (final CharacterPair pair in effectiveSurroundingPairs)
        pair.open: pair.close,
    };
    // Upstream builds these lazily on the resolved configuration
    // (`ResolvedLanguageConfiguration.brackets` / `.electricCharacter`,
    // `languageConfigurationRegistry.ts:405-419`) and `CursorConfiguration`
    // reads them through the service (`cursorCommon.ts:171-181`); the port's
    // snapshot owns the instances so repeated reads never rebuild the
    // bracket regexes. An undeclared `brackets` becomes an empty group
    // list, which upstream expresses as `null` — every method of the
    // support is a no-op either way.
    final RichEditBrackets richEditBrackets = RichEditBrackets(
      languageId,
      languageConfiguration.brackets,
    );
    final BracketElectricCharacterSupport electricSupport =
        BracketElectricCharacterSupport(richEditBrackets);
    return _CursorSnapshot._(
      optionValues: optionValues,
      tabSize: tabSize,
      indentSize: indentSize,
      insertSpaces: insertSpaces,
      autoClosingPairs: List<CharacterPair>.unmodifiable(
        languageConfiguration.effectiveAutoClosingPairs,
      ),
      surroundingPairs: Map<String, String>.unmodifiable(surroundingPairs),
      surroundingPairList: effectiveSurroundingPairs,
      blockCommentStartToken:
          languageConfiguration.comments?.blockComment?.start,
      comments: languageConfiguration.comments,
      brackets: List<CharacterPair>.unmodifiable(
        languageConfiguration.brackets,
      ),
      indentationRules: languageConfiguration.indentationRules,
      onEnterRules: List<OnEnterRule>.unmodifiable(
        languageConfiguration.onEnterRules,
      ),
      wordPattern: languageConfiguration.wordPattern,
      wordPatternFlags: languageConfiguration.wordPatternFlags,
      foldingRules: languageConfiguration.foldingRules,
      autoCloseBefore: languageConfiguration.autoCloseBefore,
      richEditBrackets: richEditBrackets,
      electricSupport: electricSupport,
      electricChars: Set<String>.unmodifiable(
        electricSupport.getElectricCharacters(),
      ),
      shouldAutoCloseBefore: CursorShouldAutoCloseBefore(
        quote: _shouldAutoClose(
          optionValues.autoClosingQuotes,
          quoteAutoCloseBefore,
        ),
        bracket: _shouldAutoClose(
          optionValues.autoClosingBrackets,
          bracketAutoCloseBefore,
        ),
        comment: _shouldAutoClose(
          optionValues.autoClosingComments,
          bracketAutoCloseBefore,
        ),
      ),
    );
  }

  final _CursorOptionValues optionValues;
  final int tabSize;
  final int indentSize;
  final bool insertSpaces;
  final List<CharacterPair> autoClosingPairs;
  final Map<String, String> surroundingPairs;
  final List<CharacterPair> surroundingPairList;
  final String? blockCommentStartToken;
  final CommentRule? comments;
  final List<CharacterPair> brackets;
  final IndentationRules? indentationRules;
  final List<OnEnterRule> onEnterRules;
  final String? wordPattern;
  final String wordPatternFlags;
  final FoldingRules? foldingRules;
  final String? autoCloseBefore;
  final CursorShouldAutoCloseBefore shouldAutoCloseBefore;

  /// The resolved configuration's bracket groups with their reversed regexes
  /// (upstream `ResolvedLanguageConfiguration.brackets`,
  /// `languageConfigurationRegistry.ts:405-412`), used by the upward
  /// bracket search of the electric-character typing interceptor.
  final RichEditBrackets richEditBrackets;

  /// The electric-character support built from [richEditBrackets]
  /// (upstream `ResolvedLanguageConfiguration.electricCharacter`,
  /// `languageConfigurationRegistry.ts:414-419`).
  final BracketElectricCharacterSupport electricSupport;

  /// Upstream `CursorConfiguration.electricChars` (`cursorCommon.ts:
  /// 171-181`): `electricSupport.getElectricCharacters()` — the distinct
  /// last characters of the language's closing brackets.
  final Set<String> electricChars;
}

/// Port of `CursorConfiguration` (`editor/common/cursorCommon.ts:51-248`): a
/// cached snapshot of the cursor-relevant editor options and the resolved
/// language configuration.
///
/// The language data is read from
/// `LanguageConfigurationService.getLanguageConfiguration(languageId)` once
/// when the object is built, on a language switch ([update] with a different
/// [languageId]) and when the service reports a change affecting the current
/// language ([LanguageConfigurationService.onDidChange] +
/// [LanguageConfigurationServiceChangeEvent.affects], so global `null`/empty
/// events invalidate and unrelated languages do not). Option and model-option
/// changes rebuild the snapshot without resolving the service again: the
/// cached language data is reused. Repeated field reads never call the
/// service; that is the cache-hit path.
///
/// The controller owns one instance and keeps it in sync with language,
/// option and detected-indentation changes. Standalone users can call
/// [update] themselves and must call [dispose] to detach the service listener.
///
/// By default the instance subscribes to
/// [LanguageConfigurationService.onDidChange] itself ([listenToService]).
/// `MonacoEditorController` creates it with `listenToService: false` and
/// calls [refresh] from its own service subscription before forwarding the
/// event to its listeners, mirroring upstream where the view model (not
/// `CursorConfiguration`) owns the subscription and recreates the snapshot
/// before notifying view consumers (`viewModelImpl.ts:528-536`).
class CursorConfiguration {
  factory CursorConfiguration({
    required String languageId,
    required LanguageConfigurationService languageConfigurationService,
    required MonacoEditorOptions options,
    int? tabSize,
    bool? insertSpaces,
    int? indentSize,
    bool listenToService = true,
  }) {
    return CursorConfiguration._(
      languageId,
      languageConfigurationService,
      options,
      _normalizeSize(tabSize ?? options.tabSize),
      insertSpaces ?? options.insertSpaces,
      _normalizeSize(indentSize ?? tabSize ?? options.tabSize),
      listenToService,
    );
  }

  CursorConfiguration._(
    this._languageId,
    this._languageConfigurationService,
    this._options,
    this._tabSize,
    this._insertSpaces,
    this._indentSize,
    bool listenToService,
  ) {
    _resolvedLanguageConfiguration = _languageConfigurationService
        .getLanguageConfiguration(_languageId)
        .underlyingConfig;
    _snapshot = _buildSnapshot(_CursorOptionValues.from(_options));
    if (listenToService) {
      _subscription = _languageConfigurationService.onDidChange(
        _handleLanguageConfigurationServiceChange,
      );
    }
  }

  String _languageId;
  final LanguageConfigurationService _languageConfigurationService;
  MonacoEditorOptions _options;
  int _tabSize;
  bool _insertSpaces;
  int _indentSize;

  /// The cached `ResolvedLanguageConfiguration.underlyingConfig` (the port
  /// service exposes the resolved object; this keeps its underlying config).
  late LanguageConfiguration _resolvedLanguageConfiguration;

  late _CursorSnapshot _snapshot;

  /// Subscription to [LanguageConfigurationService.onDidChange]; detached by
  /// [dispose].
  MonacoDisposable? _subscription;

  bool _disposed = false;

  static int _normalizeSize(int value) => value < 1 ? 1 : value;

  /// The language id this snapshot was resolved for.
  String get languageId => _languageId;

  /// The language-configuration service backing this object.
  LanguageConfigurationService get languageConfigurationService =>
      _languageConfigurationService;

  /// The resolved language configuration currently cached by this object
  /// (`getLanguageConfiguration(languageId).underlyingConfig`).
  ///
  /// Unlike `MonacoEditorController.languageConfiguration` (which keeps the
  /// port's historical `null` for an unregistered language), this is always
  /// non-null: the service resolves an unregistered language to an empty
  /// configuration (`languageConfigurationRegistry.ts:131-136`).
  LanguageConfiguration get resolvedLanguageConfiguration =>
      _resolvedLanguageConfiguration;

  /// Upstream `CursorConfiguration.readOnly` (`editor.readOnly`).
  bool get readOnly => _snapshot.optionValues.readOnly;

  /// Upstream `CursorConfiguration.tabSize` (model `tabSize`).
  int get tabSize => _snapshot.tabSize;

  /// Upstream `CursorConfiguration.indentSize` (model `indentSize`); the port
  /// defaults it to [tabSize] because it has no separate model indent size.
  int get indentSize => _snapshot.indentSize;

  /// Upstream `CursorConfiguration.insertSpaces` (model `insertSpaces`).
  bool get insertSpaces => _snapshot.insertSpaces;

  /// Upstream `CursorConfiguration.stickyTabStops` (`editor.stickyTabStops`).
  bool get stickyTabStops => _snapshot.optionValues.stickyTabStops;

  /// Upstream `CursorConfiguration.useTabStops` (`editor.useTabStops`).
  bool get useTabStops => _snapshot.optionValues.useTabStops;

  /// Upstream `CursorConfiguration.trimWhitespaceOnDelete`
  /// (`editor.trimWhitespaceOnDelete`).
  bool get trimWhitespaceOnDelete =>
      _snapshot.optionValues.trimWhitespaceOnDelete;

  /// Upstream `CursorConfiguration.wordSeparators` (`editor.wordSeparators`).
  String get wordSeparators => _snapshot.optionValues.wordSeparators;

  /// Upstream `CursorConfiguration.emptySelectionClipboard`.
  bool get emptySelectionClipboard =>
      _snapshot.optionValues.emptySelectionClipboard;

  /// Upstream `CursorConfiguration.copyWithSyntaxHighlighting`.
  bool get copyWithSyntaxHighlighting =>
      _snapshot.optionValues.copyWithSyntaxHighlighting;

  /// Upstream `CursorConfiguration.multiCursorMergeOverlapping`.
  bool get multiCursorMergeOverlapping =>
      _snapshot.optionValues.multiCursorMergeOverlapping;

  /// Upstream `CursorConfiguration.multiCursorPaste`.
  MonacoMultiCursorPaste get multiCursorPaste =>
      _snapshot.optionValues.multiCursorPaste;

  /// Upstream `CursorConfiguration.multiCursorLimit`, clamped to
  /// `1..100000` at the read site exactly like upstream's
  /// `EditorIntOption.validate` (`editorOptions.ts:1320-1322` →
  /// `clampedInt` `:1286-1297`, bounds `:6662-6663`): the value reported
  /// here is the value the cursor layer acts on.
  int get multiCursorLimit => _snapshot.optionValues.multiCursorLimit;

  /// Upstream `CursorConfiguration.autoClosingBrackets`.
  MonacoAutoClosingBehavior get autoClosingBrackets =>
      _snapshot.optionValues.autoClosingBrackets;

  /// Upstream `CursorConfiguration.autoClosingComments` (stored by the port as
  /// an explicit-exception option; parsed into the port's strategy enum).
  MonacoAutoClosingBehavior get autoClosingComments =>
      _snapshot.optionValues.autoClosingComments;

  /// Upstream `CursorConfiguration.autoClosingQuotes`.
  MonacoAutoClosingBehavior get autoClosingQuotes =>
      _snapshot.optionValues.autoClosingQuotes;

  /// Upstream `CursorConfiguration.autoClosingDelete`; kept as the raw
  /// `'auto' | 'always' | 'never'` string, the shape the port's option uses.
  String get autoClosingDelete => _snapshot.optionValues.autoClosingDelete;

  /// Upstream `CursorConfiguration.autoClosingOvertype`.
  MonacoAutoClosingOvertype get autoClosingOvertype =>
      _snapshot.optionValues.autoClosingOvertype;

  /// Upstream `CursorConfiguration.autoSurround`.
  MonacoAutoSurround get autoSurround => _snapshot.optionValues.autoSurround;

  /// Upstream `CursorConfiguration.autoIndent`.
  MonacoAutoIndent get autoIndent => _snapshot.optionValues.autoIndent;

  /// Upstream `CursorConfiguration.autoClosingPairs`
  /// (`getLanguageConfiguration(languageId).getAutoClosingPairs()`): the
  /// explicitly configured pairs, else the pairs derived from `brackets`.
  List<CharacterPair> get autoClosingPairs => _snapshot.autoClosingPairs;

  /// Upstream `CursorConfiguration.surroundingPairs` (`open -> close` built
  /// from `getSurroundingPairs()`): the configured surrounding pairs, else
  /// the effective auto-closing pairs.
  Map<String, String> get surroundingPairs => _snapshot.surroundingPairs;

  /// The port's `List<CharacterPair>` form of [surroundingPairs]: the cached
  /// `effectiveSurroundingPairs` list before it is mapped to `open -> close`.
  ///
  /// Upstream `CursorConfiguration.surroundingPairs` is the map; the port's
  /// legacy list API (`MonacoEditorController.surroundingPairs`, consumed by
  /// the text-input bridge's surround path) returns this cached list so it
  /// preserves the registered pair objects and their order without reading
  /// the language configuration again.
  List<CharacterPair> get surroundingPairList => _snapshot.surroundingPairList;

  /// Upstream `CursorConfiguration.blockCommentStartToken`
  /// (`comments?.blockCommentStartToken ?? null`).
  String? get blockCommentStartToken => _snapshot.blockCommentStartToken;

  /// Upstream `CursorConfiguration.electricChars` (`cursorCommon.ts:
  /// 171-181`): the lazy `char -> true` map of
  /// `electricCharacter.getElectricCharacters()`, as a set (the port only
  /// needs the `hasOwnProperty(ch)` membership test of
  /// `cursorTypeEditOperations.ts:509`). Recomputed with the snapshot when
  /// the language or the bracket configuration changes; upstream lazily
  /// recomputes when the `CursorConfiguration` is recreated.
  Set<String> get electricChars => _snapshot.electricChars;

  /// Upstream `CursorConfiguration.onElectricCharacter(character, context,
  /// column)` (`cursorCommon.ts:190-196`): runs the language's
  /// `BracketElectricCharacterSupport` over the caret line's tokens.
  ///
  /// The port's line tokens are passed directly instead of upstream's
  /// `LineTokens` + `createScopedLineTokens` pair, and — unlike upstream,
  /// which re-resolves the language of the scoped token run for embedded
  /// regions — the support is the model language's (the port's cursor
  /// configuration is a single-language snapshot; a tracked deviation).
  ElectricCharacterAction? onElectricCharacter({
    required String character,
    required String lineContent,
    required List<TokenizedToken> tokens,
    required int column,
  }) => _snapshot.electricSupport.onElectricCharacter(
        character: character,
        lineContent: lineContent,
        tokens: tokens,
        column: column,
      );

  /// The resolved configuration's `RichEditBrackets` (upstream
  /// `ResolvedLanguageConfiguration.brackets`, reached upstream through
  /// `model.bracketPairs.findMatchingBracketUp`,
  /// `bracketPairsImpl.ts:135-175`).
  RichEditBrackets get richEditBrackets => _snapshot.richEditBrackets;

  /// Upstream `CursorConfiguration.shouldAutoCloseBefore`: the quote /
  /// bracket / comment predicates built from the option strategies and the
  /// language configuration's `autoCloseBefore` set.
  CursorShouldAutoCloseBefore get shouldAutoCloseBefore =>
      _snapshot.shouldAutoCloseBefore;

  /// Upstream `CursorConfiguration.wordSegmenterLocales`.
  List<String> get wordSegmenterLocales =>
      _snapshot.optionValues.wordSegmenterLocales;

  /// Upstream `CursorConfiguration.overtypeOnPaste`.
  bool get overtypeOnPaste => _snapshot.optionValues.overtypeOnPaste;

  /// Upstream `CursorConfiguration.inputMode` (`cursorCommon.ts:183-185`):
  /// `InputMode.getInputMode()`, `'insert'` or `'overtype'`.
  ///
  /// Upstream reads the process-global `InputMode` singleton live and
  /// recreates the cursor configuration when it changes
  /// (`editorConfiguration.ts:100,132`). The port models the insert/overtype
  /// toggle as [MonacoEditorOptions.overtype] (flipped by
  /// `editor.action.toggleOvertypeInsertMode`), so the value is cached in the
  /// snapshot and refreshed, like every other cursor option, by
  /// [update] with the new options.
  String get inputMode =>
      _snapshot.optionValues.overtype ? 'overtype' : 'insert';

  // ---------------------------------------------------------------------------
  // Cached resolved-language-configuration fields (port snapshot additions).
  // ---------------------------------------------------------------------------

  /// Upstream `ResolvedLanguageConfiguration.comments`
  /// (`cursorCommon.ts:166-167` reads it for `blockCommentStartToken`).
  CommentRule? get comments => _snapshot.comments;

  /// Upstream `LanguageConfiguration.brackets` from the resolved config.
  List<CharacterPair> get brackets => _snapshot.brackets;

  /// Upstream `LanguageConfiguration.indentationRules` from the resolved
  /// config.
  IndentationRules? get indentationRules => _snapshot.indentationRules;

  /// Upstream `LanguageConfiguration.onEnterRules` from the resolved config.
  List<OnEnterRule> get onEnterRules => _snapshot.onEnterRules;

  /// Upstream `LanguageConfiguration.wordPattern` from the resolved config.
  String? get wordPattern => _snapshot.wordPattern;

  /// JavaScript `RegExp.prototype.flags` for [wordPattern].
  String get wordPatternFlags => _snapshot.wordPatternFlags;

  /// Upstream `LanguageConfiguration.foldingRules` from the resolved config.
  FoldingRules? get foldingRules => _snapshot.foldingRules;

  /// Upstream `LanguageConfiguration.autoCloseBefore` from the resolved config.
  String? get autoCloseBefore => _snapshot.autoCloseBefore;

  /// Whether [dispose] has detached the service listener.
  bool get isDisposed => _disposed;

  void _checkNotDisposed() {
    if (_disposed) {
      throw StateError('CursorConfiguration has been disposed.');
    }
  }

  _CursorSnapshot _buildSnapshot(_CursorOptionValues optionValues) =>
      _CursorSnapshot.from(
        optionValues: optionValues,
        tabSize: _tabSize,
        indentSize: _indentSize,
        insertSpaces: _insertSpaces,
        languageId: _languageId,
        languageConfiguration: _resolvedLanguageConfiguration,
      );

  /// Replaces the effective inputs and rebuilds the cached snapshot.
  ///
  /// * [languageId] switches the language: the new language is resolved once
  ///   through [languageConfigurationService] (a cache hit inside the service
  ///   when it already holds the language).
  /// * [options] replaces the editor options. Cursor-relevant option values
  ///   are recomputed from them without resolving the service again when the
  ///   language did not change; an unrelated option change (for example
  ///   `fontSize`) is a cache hit and leaves the snapshot untouched.
  /// * [tabSize] / [insertSpaces] / [indentSize] are the effective model
  ///   options (the controller's detected indentation values). When omitted
  ///   they default to the corresponding values of [options] (or to the
  ///   current values when [options] is null); [indentSize] defaults to the
  ///   effective [tabSize].
  ///
  /// Returns `true` when the snapshot was rebuilt, `false` on a cache hit.
  /// Throws [StateError] after [dispose].
  bool update({
    String? languageId,
    MonacoEditorOptions? options,
    int? tabSize,
    bool? insertSpaces,
    int? indentSize,
  }) {
    _checkNotDisposed();
    final String nextLanguageId = languageId ?? _languageId;
    final bool optionsProvided = options != null;
    final MonacoEditorOptions nextOptions = options ?? _options;
    // Model sizes default to the new option values only when [options] is
    // passed; a language-only switch keeps the effective (possibly detected
    // or explicitly overridden) model options.
    final int nextTabSize = _normalizeSize(
      tabSize ?? (optionsProvided ? nextOptions.tabSize : _tabSize),
    );
    final bool nextInsertSpaces =
        insertSpaces ??
        (optionsProvided ? nextOptions.insertSpaces : _insertSpaces);
    final int nextIndentSize;
    if (indentSize != null) {
      nextIndentSize = _normalizeSize(indentSize);
    } else if (tabSize != null || optionsProvided) {
      nextIndentSize = nextTabSize;
    } else {
      nextIndentSize = _indentSize;
    }

    final bool languageChanged = nextLanguageId != _languageId;
    final _CursorOptionValues nextOptionValues = _CursorOptionValues.from(
      nextOptions,
    );
    final bool snapshotChanged =
        languageChanged ||
        nextOptionValues != _snapshot.optionValues ||
        nextTabSize != _tabSize ||
        nextInsertSpaces != _insertSpaces ||
        nextIndentSize != _indentSize;

    // Keep the stored options current even when only an unrelated option
    // changed, so the next update compares against the latest values.
    _options = nextOptions;
    if (!snapshotChanged) return false;

    _languageId = nextLanguageId;
    _tabSize = nextTabSize;
    _insertSpaces = nextInsertSpaces;
    _indentSize = nextIndentSize;
    if (languageChanged) {
      _resolvedLanguageConfiguration = _languageConfigurationService
          .getLanguageConfiguration(_languageId)
          .underlyingConfig;
    }
    _snapshot = _buildSnapshot(nextOptionValues);
    return true;
  }

  /// 1:1: `CursorConfiguration.normalizeIndentation` (`cursorCommon.ts:199-201`)
  /// — re-emits leading whitespace using [indentSize] / [insertSpaces].
  String normalizeIndentation(String str) =>
      indentation.normalizeIndentation(str, indentSize, insertSpaces);

  /// Re-resolves the current language through
  /// [languageConfigurationService] and rebuilds the cached snapshot.
  ///
  /// The service listener calls this for events that
  /// [LanguageConfigurationServiceChangeEvent.affects] the current language.
  /// A controller that owns the dispatch calls it before notifying its own
  /// listeners; the explicit call always re-reads the resolved configuration
  /// (upstream recreates the whole `CursorConfiguration` on
  /// `onDidChangeLanguageConfiguration`, `viewModelImpl.ts:528-536`).
  /// Throws [StateError] after [dispose].
  void refresh() {
    _checkNotDisposed();
    _resolvedLanguageConfiguration = _languageConfigurationService
        .getLanguageConfiguration(_languageId)
        .underlyingConfig;
    _snapshot = _buildSnapshot(_snapshot.optionValues);
  }

  /// `e.affects(currentLanguageId)`: a global (null/empty) event invalidates
  /// every language; a language-scoped event only its own.
  void _handleLanguageConfigurationServiceChange(
    LanguageConfigurationServiceChangeEvent event,
  ) {
    if (_disposed || !event.affects(_languageId)) return;
    refresh();
  }

  /// Detaches the [LanguageConfigurationService.onDidChange] listener.
  ///
  /// Idempotent. After disposal field reads keep the last cached snapshot,
  /// service changes are ignored and [update] throws [StateError]. An
  /// injected service is never disposed here; it belongs to its caller.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _subscription?.call();
    _subscription = null;
  }
}
