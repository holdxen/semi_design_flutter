// Provider infrastructure shared by all language features (hover, completion,
// diagnostics, formatting, …). This is the pure scheduling/registration core
// modelled after Monaco's `LanguageFeatureRegistry` and `CancellationToken`.
//
// Providers are registered per language selector with a priority. Each feature
// service (added in later milestones) owns one registry and decides how to
// debounce/cancel requests; this file only owns selection and lifecycle.

import 'glob_pattern.dart';

export 'glob_pattern.dart' show RelativePattern, matchGlobPattern, uriToFsPath;

/// Disposes one registration. Calling it twice is harmless.
typedef MonacoDisposable = void Function();

/// Upstream `CancellationError` (`base/common/errors.ts`): thrown when an
/// operation is cancelled through its [CancellationToken] (or raced against
/// one). The port's older services keep throwing `StateError` from
/// [CancellationToken.throwIfCancelled]; new code that needs to distinguish
/// cancellation from provider failure can use this type.
class CancellationError implements Exception {
  const CancellationError([this.message = 'Operation cancelled']);

  final String message;

  @override
  String toString() => message;
}

/// 1:1: `isCancellationError` (`base/common/errors.ts`).
bool isCancellationError(Object error) => error is CancellationError;

/// Minimal cancellation token; providers may poll [isCancelled] while working.
class CancellationToken {
  CancellationToken._(this._source);

  final CancellationTokenSource _source;

  bool get isCancelled => _source._cancelled;

  /// Upstream spelling of [isCancelled] (`CancellationToken
  /// .isCancellationRequested`, `base/common/cancellation.ts:17`).
  bool get isCancellationRequested => isCancelled;

  void throwIfCancelled() {
    if (isCancelled) throw StateError('Operation cancelled');
  }

  /// 1:1: `CancellationToken.onCancellationRequested`
  /// (`base/common/cancellation.ts:29-34`). [listener] fires at most once when
  /// the token is cancelled; registering it on an already cancelled token
  /// invokes it immediately. The returned disposable unregisters the listener.
  ///
  /// The port's token originally only supported polling (`isCancelled`); this
  /// event is additive and lets services race a pending provider future
  /// against cancellation like upstream `raceCancellationError`.
  MonacoDisposable onCancellationRequested(void Function() listener) =>
      _source._addListener(listener);
}

class CancellationTokenSource {
  /// 1:1: `new CancellationTokenSource(parent?)`
  /// (`base/common/cancellation.ts:165-167`): cancelling [parent] cancels this
  /// source as well.
  CancellationTokenSource([CancellationToken? parent]) {
    if (parent != null) {
      if (parent.isCancelled) {
        _cancelled = true;
      } else {
        _parentListener = parent.onCancellationRequested(cancel);
      }
    }
  }

  bool _cancelled = false;
  late final CancellationToken token = CancellationToken._(this);
  MonacoDisposable? _parentListener;
  final List<void Function()> _listeners = <void Function()>[];

  bool get isCancelled => _cancelled;

  MonacoDisposable _addListener(void Function() listener) {
    if (_cancelled) {
      listener();
      return () {};
    }
    _listeners.add(listener);
    bool disposed = false;
    return () {
      if (disposed) return;
      disposed = true;
      _listeners.remove(listener);
    };
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    // Snapshot so a listener that unregisters itself (or another listener)
    // cannot corrupt the iteration, like upstream's Emitter delivery queue.
    for (final void Function() listener
        in List<void Function()>.of(_listeners)) {
      listener();
    }
  }

  /// Cancels the token (the port's documented behaviour; upstream's
  /// `dispose(cancel = false)` default differs) and releases its listeners.
  /// Pass `cancel: false` to only release listeners and the parent link, as
  /// upstream `dispose()` does by default.
  void dispose({bool cancel = true}) {
    if (cancel) this.cancel();
    _listeners.clear();
    _parentListener?.call();
    _parentListener = null;
  }
}

/// Selects the languages a provider applies to.
///
/// Upstream `LanguageSelector` is `string | LanguageFilter |
/// ReadonlyArray<...>` (`languageSelector.ts:27`). The port models the
/// string and filter arms with the single-filter constructors
/// [LanguageSelector.language] (the filter's `language` field, which is also
/// the `string` shorthand) and [LanguageSelector.pattern] (the filter's
/// `pattern` field), a complete filter with [LanguageSelector.filter] (any
/// subset of `language`, `scheme`, `pattern` ([LanguageSelector.pattern] or
/// [LanguageSelector.globPattern]), `notebookType`,
/// `hasAccessToAllModels`, `exclusive`), and the array arm with
/// [LanguageSelector.any], which wraps several selectors into one composite
/// selector.
///
/// All `LanguageFilter` fields (`languageSelector.ts:10-25`) are modelled:
/// `language` / `scheme` / `pattern` / `notebookType` / `hasAccessToAllModels`
/// / `exclusive` / `isBuiltin`. The boolean [matches] entry point keeps the
/// legacy language-id/pattern matching the port's services call; the numeric
/// [score] mirrors upstream `score(selector, candidateUri, candidateLanguage,
/// candidateIsSynchronized, candidateNotebookUri, candidateNotebookType)`
/// (`languageSelector.ts:29-133`) with its 10 / 5 / 0 values, `'*'` wildcards
/// and array-max semantics. A registration's effective `_score` is[priority]
/// or the computed selector [score], see `LanguageFeatureRegistry`.
///
/// [isBuiltin] is the filter's `isBuiltin` flag (`languageSelector.ts:21-24`:
/// "This provider comes from a builtin extension"). It defaults to `false`,
/// matching an omitted flag (and an upstream string selector, which
/// `isBuiltinSelector` always treats as non-builtin,
/// `languageFeatureRegistry.ts:234-244`). An array selector is builtin when
/// `some` element is builtin (`isBuiltinSelector`'s array arm); an empty
/// array is therefore not builtin.
class LanguageSelector {
  /// The `string` shorthand: upstream desugars `'fooLang'` to
  /// `{ language: 'fooLang' }` and `'*'` to `{ language: '*' }`
  /// (`languageSelector.ts:51-53`).
  ///
  /// A `'*'` language filter scores 5 upstream (a string `'*'` also scores 5,
  /// `languageSelector.ts:54-57`, `:91-92`); every other id scores 10 on an
  /// exact match and 0 otherwise.
  const LanguageSelector.language(
    String this.languageId, {
    bool isBuiltin = false,
    this.scheme,
    this.notebookType,
    this.hasAccessToAllModels = false,
    this.exclusive = false,
  }) : pattern = null,
       globPattern = null,
       selectors = null,
       _explicitBuiltin = isBuiltin;

  /// The filter's `pattern` arm (`languageSelector.ts:13`).
  ///
  /// Upstream matches `pattern` against the candidate URI's `fsPath` with a
  /// glob or `IRelativePattern` (use [LanguageSelector.globPattern] or
  /// [LanguageSelector.relativePattern] for upstream semantics); this
  /// constructor is the retained port extension for existing callers, where
  /// `pattern` is a [RegExp] matched against the candidate's fs path (or
  /// against the language id in [matches] — the legacy API).
  const LanguageSelector.pattern(
    RegExp this.pattern, {
    bool isBuiltin = false,
    String? language,
    this.scheme,
    this.notebookType,
    this.hasAccessToAllModels = false,
    this.exclusive = false,
  }) : languageId = language,
       globPattern = null,
       selectors = null,
       _explicitBuiltin = isBuiltin;

  /// Upstream's string `pattern` filter arm (`LanguageFilter.pattern` with a
  /// glob `string`, `languageSelector.ts:13, 110-111`): [pattern] is matched
  /// against the candidate URI's fs path with upstream `glob.match`
  /// (`matchGlobPattern`), with exact `fsPath` string equality also accepted
  /// (`languageSelector.ts:121`). An empty string is falsy upstream
  /// (`if (pattern)`, `:108`) and skips the pattern check.
  const LanguageSelector.globPattern(
    String this.globPattern, {
    bool isBuiltin = false,
    String? language,
    this.scheme,
    this.notebookType,
    this.hasAccessToAllModels = false,
    this.exclusive = false,
  }) : languageId = language,
       pattern = null,
       selectors = null,
       _explicitBuiltin = isBuiltin;

  /// Upstream's `IRelativePattern` `pattern` filter arm
  /// (`languageSelector.ts:13, 112-119`): [base] (a `String` path or a `Uri`)
  /// is normalized with `path.normalize` and matched against the candidate
  /// URI's fs path with `glob.match` (`wrapRelativePattern`). Even an empty
  /// inner [pattern] string is an object upstream, so `if (pattern)` is truthy
  /// and the pattern check runs (`languageSelector.ts:108`).
  LanguageSelector.relativePattern({
    required Object base,
    required String pattern,
    bool isBuiltin = false,
    String? language,
    this.scheme,
    this.notebookType,
    this.hasAccessToAllModels = false,
    this.exclusive = false,
  }) : languageId = language,
       pattern = null,
       globPattern = RelativePattern(base: base, pattern: pattern),
       selectors = null,
       _explicitBuiltin = isBuiltin;

  /// A complete `LanguageFilter` (`languageSelector.ts:10-25`): any subset of
  /// its fields. A filter with no `language`, `scheme`, `notebookType` or
  /// `pattern` is `{}` upstream, which scores 0 (`languageSelector.ts:20-21`).
  ///
  /// [pattern] is the filter's `pattern` field (a `RegExp` in the port,
  /// matched against the candidate's fs path — see [LanguageSelector.pattern]);
  /// [globPattern] is upstream's glob/`IRelativePattern` form of `pattern`
  /// (a `String` glob or a [RelativePattern] — pass at most one of `pattern`
  /// and `globPattern`);
  /// [language] is the filter's `language` field (also exposed as `languageId`).
  const LanguageSelector.filter({
    String? language,
    this.scheme,
    this.pattern,
    this.globPattern,
    this.notebookType,
    this.hasAccessToAllModels = false,
    this.exclusive = false,
    bool isBuiltin = false,
  }) : assert(
         globPattern == null ||
             globPattern is String ||
             globPattern is RelativePattern,
         'globPattern must be a String or a RelativePattern',
       ),
       assert(
         pattern == null || globPattern == null,
         'Pass either pattern (RegExp) or globPattern, not both',
       ),
       languageId = language,
       selectors = null,
       _explicitBuiltin = isBuiltin;

  /// Upstream's array arm: `ReadonlyArray<string | LanguageFilter>`
  /// (`languageSelector.ts:27`). Each element is a complete selector (the
  /// string/filter arms are modelled by the single-filter constructors).
  ///
  /// Matching is `some` over the elements: the selector matches a language id
  /// when any filter matches it, and an empty array matches none. The
  /// effective builtin flag is `some` over the elements' [isBuiltin] flags
  /// (upstream `isBuiltinSelector(array)` is `selector.some(isBuiltinSelector)`,
  /// `languageFeatureRegistry.ts:238-240`).
  ///
  /// [score] takes the maximum individual score, like upstream
  /// `score(array)` (`languageSelector.ts:31-43`): an empty array scores 0,
  /// and a filter scoring 10 short-circuits the walk.
  ///
  /// The list is stored as given (the constructor is `const`), so callers
  /// should treat it as a read-only `ReadonlyArray` like upstream. An array is
  /// exclusive only when `every` element is exclusive (upstream
  /// `isExclusive(array)` = `selector.every(isExclusive)`,
  /// `languageFeatureRegistry.ts:19-27`); an empty array therefore is
  /// exclusive (vacuous `every`).
  const LanguageSelector.any(List<LanguageSelector> this.selectors)
    : languageId = null,
      scheme = null,
      pattern = null,
      globPattern = null,
      notebookType = null,
      hasAccessToAllModels = false,
      exclusive = false,
      _explicitBuiltin = false;

  /// The single-filter fields: `languageId`/`pattern` are the filter's
  /// `language`/`pattern` fields; `scheme`, `notebookType`,
  /// `hasAccessToAllModels` and `exclusive` are the remaining `LanguageFilter`
  /// fields (`languageSelector.ts:10-25`). All are null/false for
  /// [LanguageSelector.any].
  final String? languageId;

  /// The filter's `pattern` field (`languageSelector.ts:13`) for legacy
  /// `RegExp` callers. Upstream's `pattern` is a glob `string` or
  /// `IRelativePattern` (`:13`); use [globPattern] for that arm. [pattern] and
  /// [globPattern] are mutually exclusive on a single filter.
  final RegExp? pattern;

  /// Upstream's `pattern` field (`languageSelector.ts:13`) when modelled as a
  /// `string` glob or `IRelativePattern`: either a [String] glob or a
  /// [RelativePattern], null when absent (or when the legacy `RegExp` [pattern]
  /// field is used). Scored in [score] per `languageSelector.ts:108-126` via
  /// `matchGlobPattern` (`glob.ts:547-555`).
  final Object? globPattern;

  /// The filter's `scheme` field (`languageSelector.ts:12`): `'file'`,
  /// `'untitled'`, `'*'` (any scheme, score 5) or null (no scheme constraint).
  final String? scheme;

  /// The filter's `notebookType` field (`languageSelector.ts:14`): the
  /// notebook type the provider targets, or `'*'` (any notebook whose type is
  /// known, score 5). A selector with a `notebookType` is a notebook target
  /// (`targetsNotebooks`, `languageSelector.ts:136-144`).
  final String? notebookType;

  /// The filter's `hasAccessToAllModels` field (`languageSelector.ts:15-18`):
  /// "This provider is implemented in the UI thread". Such a filter is scored
  /// even when the candidate model is not synchronized
  /// (`languageSelector.ts:66-68`: `!candidateIsSynchronized &&
  /// !hasAccessToAllModels` → 0).
  final bool hasAccessToAllModels;

  /// The filter's `exclusive` field (`languageSelector.ts:19`). A matching
  /// exclusive selector takes over the whole registry: every other matching
  /// entry's score is zeroed and the exclusive entry is raised to 1000
  /// (`languageFeatureRegistry.ts:191-203`).
  final bool exclusive;

  /// The array elements for [LanguageSelector.any]; null for a single filter.
  final List<LanguageSelector>? selectors;

  final bool _explicitBuiltin;

  /// Whether this selector is the array form ([LanguageSelector.any]).
  bool get isArray => selectors != null;

  /// Effective builtin flag, mirroring upstream `isBuiltinSelector`
  /// (`languageFeatureRegistry.ts:234-244`): a single filter is builtin when
  /// its `isBuiltin` flag is set (the string arm is never builtin; the port's
  /// string arm is [LanguageSelector.language] with the default `false`), and
  /// an array is builtin when `some` element is builtin. Builtin providers are
  /// de-prioritised against non-builtin providers of the same priority, before
  /// registration time breaks the tie (`languageFeatureRegistry.ts:206-232`).
  ///
  /// A host can also pass the flag at registration time through
  /// [LanguageFeatureRegistry.register]'s `isBuiltin` parameter, mirroring the
  /// extension host folding `extension.isBuiltin` into every selector filter
  /// (`extHostTypeConverters.ts:188-206`). The two flags are OR'ed for the
  /// registration.
  bool get isBuiltin {
    if (_explicitBuiltin) return true;
    final List<LanguageSelector>? selectors = this.selectors;
    if (selectors == null) return false;
    return selectors.any((LanguageSelector selector) => selector.isBuiltin);
  }

  /// Effective exclusive flag, mirroring upstream `isExclusive`
  /// (`languageFeatureRegistry.ts:19-27`): a single filter is exclusive when
  /// its `exclusive` flag is set, and an array is exclusive when `every`
  /// element is exclusive (an empty array is vacuously exclusive).
  bool get isExclusive {
    final List<LanguageSelector>? selectors = this.selectors;
    if (selectors != null) {
      return selectors.every(
        (LanguageSelector selector) => selector.isExclusive,
      );
    }
    return exclusive;
  }

  /// Whether this selector targets notebooks, mirroring upstream
  /// `targetsNotebooks` (`languageSelector.ts:136-144`): an array is a
  /// notebook target when `some` element is, and a single filter when its
  /// `notebookType` is set.
  bool get targetsNotebooks {
    final List<LanguageSelector>? selectors = this.selectors;
    if (selectors != null) {
      return selectors.any(
        (LanguageSelector selector) => selector.targetsNotebooks,
      );
    }
    return notebookType != null;
  }

  /// The language ids this selector names, mirroring upstream
  /// `selectLanguageIds` (`languageSelector.ts:146-159`): the string arm adds
  /// the id, an array recurses into its elements, a filter adds its
  /// `language` when non-null. Used for `LanguageFeatureRegistry
  /// .registeredLanguageIds`.
  void collectLanguageIds(Set<String> into) {
    final List<LanguageSelector>? selectors = this.selectors;
    if (selectors != null) {
      for (final LanguageSelector selector in selectors) {
        selector.collectLanguageIds(into);
      }
      return;
    }
    final String? language = languageId;
    if (language != null) into.add(language);
  }

  /// Whether this selector applies to [id] (the legacy boolean API).
  ///
  /// A single filter with a `languageId` matches by exact language id, except
  /// that the wildcard `'*'` applies to every id (upstream `languageSelector
  /// .ts:45-60` scores `language: '*'` 5 for any candidate language, so the
  /// boolean counterpart must not restrict it to the literal id `'*'`); a
  /// legacy `RegExp` pattern filter matches its regex against the id; an array
  /// selector matches when any element matches. A [globPattern] without a
  /// `languageId` is a file-path constraint (upstream `pattern` matches
  /// `candidateUri.fsPath`, never the language id, `languageSelector.ts:121`),
  /// so `matches` returns false for it and candidate-aware [score] handles
  /// it. Note that the numeric [score] of a filter that constrains
  /// `scheme`/`notebookType` can be 0 even when the id matches; use [score]
  /// for candidate-aware selection.
  bool matches(String id) {
    final List<LanguageSelector>? selectors = this.selectors;
    if (selectors != null) {
      return selectors.any((LanguageSelector selector) => selector.matches(id));
    }
    if (languageId != null) return languageId == '*' || languageId == id;
    return pattern?.hasMatch(id) ?? false;
  }

  static String? _nonEmpty(String? value) =>
      value == null || value.isEmpty ? null : value;

  /// JS-truthy `pattern` for upstream's glob `string` / `IRelativePattern`
  /// arm (`languageSelector.ts:108`): an empty string `''` is falsy and
  /// skipped, whereas a `RelativePattern` object is always truthy (even with
  /// an empty inner `pattern` string).
  static Object? _truthyGlobPattern(Object? value) {
    if (value is String) return value.isEmpty ? null : value;
    return value is RelativePattern ? value : null;
  }

  /// 1:1: upstream `score(selector, candidateUri, candidateLanguage,
  /// candidateIsSynchronized, candidateNotebookUri, candidateNotebookType)`
  /// (`languageSelector.ts:29-133`).
  ///
  /// * array → the maximum individual score, short-circuiting on 10, 0 when
  ///   empty (`:31-43`);
  /// * string filter: 0 when not synchronized, 5 for `'*'`, 10 when equal to
  ///   the candidate language, else 0 (`:45-60`);
  /// * filter: 0 when not synchronized and !hasAccessToAllModels (`:66-68`);
  ///   a `notebookType` filter scores against [candidateNotebookUri] (`:72-74`);
  ///   `scheme` equal → 10, `'*'` → 5, else 0 (`:78-86`); `language` equal /
  ///   `'*'` → max(ret, 5) / else 0 (`:88-96`); `notebookType` equal / `'*'`
  ///   when the candidate has a notebook type → max(ret, 5) / else 0
  ///   (`:98-106`); `pattern` (`globPattern` string/[RelativePattern]) matching
  ///   the candidate fs path → `ret = 10` / else 0 for the whole filter
  ///   (`:108-126`, including the `''` empty-string falsy skip); return `ret`
  ///   (0 when nothing matched).
  ///
  /// Dart differences (documented port deltas):
  /// * [candidateUri] is a nullable [Uri] (null when the port has no URI for
  ///   the document, e.g. a bare `Document`): a `scheme` filter or a `pattern`
  ///   filter against a null URI scores 0, so only language/notebook-only
  ///   filters can match (a host supplies the controller's `documentUri`);
  /// * legacy [pattern] is a [RegExp] matched against the fs path via
  ///   `hasMatch(path)`, and an exact `path == pattern` string is represented
  ///   by the caller as a regex that matches it (retained port extension);
  ///   upstream glob/`IRelativePattern` semantics are in [globPattern];
  /// * a `LanguageSelector.language('foo')` filter matches a string `'foo'`
  ///   with the same 10 score, and a `LanguageSelector.pattern` without a
  ///   `language` scores 10 when the regex matches the path (`:121-122`).
  ///
  /// Candidate inputs:
  /// * [candidateLanguage]: the model's language id (upstream
  ///   `candidateLanguage`);
  /// * [candidateIsSynchronized]: upstream `shouldSynchronizeModel(model)`
  ///   (`model.ts:1629-1633`); defaults to `true`;
  /// * [candidateUri]: the model's URI (`model.uri` upstream);
  /// * [candidateNotebookUri] / [candidateNotebookType]: the notebook info
  ///   resolved by the registry's notebook resolver (`:100,:173`);
  /// * [candidatePath]: the candidate URI's `fsPath` used for `pattern` /
  ///   `globPattern`
  ///   matching; when null the path is derived from [candidateUri] (its path
  ///   component without query/fragment).
  int score({
    required String candidateLanguage,
    Uri? candidateUri,
    bool candidateIsSynchronized = true,
    Uri? candidateNotebookUri,
    String? candidateNotebookType,
    String? candidatePath,
  }) {
    final List<LanguageSelector>? selectors = this.selectors;
    if (selectors != null) {
      // array -> take max individual value (`languageSelector.ts:31-43`)
      int ret = 0;
      for (final LanguageSelector filter in selectors) {
        final int value = filter.score(
          candidateLanguage: candidateLanguage,
          candidateUri: candidateUri,
          candidateIsSynchronized: candidateIsSynchronized,
          candidateNotebookUri: candidateNotebookUri,
          candidateNotebookType: candidateNotebookType,
          candidatePath: candidatePath,
        );
        if (value == 10) return value;
        if (value > ret) ret = value;
      }
      return ret;
    }

    // Filter arm (the port's `languageId`-only/`pattern`-only constructors are
    // the string/filter desugaring, `languageSelector.ts:51-53`). Upstream
    // tests each field as truthy (`if (scheme)` etc., `languageSelector.ts:78,
    // 88, 98, 108`), so an empty string is the same as absent: `{ language:
    // 'farboo', scheme: '' }` scores 10 for a `git:` URI
    // (`languageSelector.test.ts:42`).
    final String? language = _nonEmpty(languageId);
    final String? schemeFilter = _nonEmpty(scheme);
    final String? notebookTypeFilter = _nonEmpty(notebookType);
    final RegExp? patternFilter = pattern;
    final Object? globFilter = _truthyGlobPattern(globPattern);

    // A filter with no fields at all is `{}` upstream -> 0.
    if (language == null &&
        schemeFilter == null &&
        notebookTypeFilter == null &&
        patternFilter == null &&
        globFilter == null) {
      return 0;
    }

    if (!candidateIsSynchronized && !hasAccessToAllModels) return 0;

    Uri? uri = candidateUri;
    // selector targets a notebook -> use the notebook uri instead of the
    // "normal" document uri (`languageSelector.ts:70-74`).
    if (notebookTypeFilter != null && candidateNotebookUri != null) {
      uri = candidateNotebookUri;
    }

    int ret = 0;

    if (schemeFilter != null) {
      final String? candidateScheme = uri?.scheme;
      if (candidateScheme == null) return 0;
      if (schemeFilter == candidateScheme) {
        ret = 10;
      } else if (schemeFilter == '*') {
        ret = 5;
      } else {
        return 0;
      }
    }

    if (language != null) {
      if (language == candidateLanguage) {
        ret = 10;
      } else if (language == '*') {
        ret = ret > 5 ? ret : 5;
      } else {
        return 0;
      }
    }

    if (notebookTypeFilter != null) {
      if (candidateNotebookType != null &&
          notebookTypeFilter == candidateNotebookType) {
        ret = 10;
      } else if (notebookTypeFilter == '*' && candidateNotebookType != null) {
        ret = ret > 5 ? ret : 5;
      } else {
        return 0;
      }
    }

    if (patternFilter != null) {
      final String? path = candidatePath ?? _fsPathOf(uri);
      if (path != null && patternFilter.hasMatch(path)) {
        ret = 10;
      } else {
        return 0;
      }
    }

    if (globFilter != null) {
      // languageSelector.ts:108-126 (`if (pattern)`).
      final String? path = candidatePath ?? _fsPathOf(uri);
      bool matched = false;
      if (path != null) {
        if (globFilter is String) {
          // `:110-111`: `normalizedPattern = pattern`; `:121`:
          // `normalizedPattern === candidateUri.fsPath || match(...)`.
          matched =
              globFilter == path || matchGlobPattern(globFilter, path);
        } else if (globFilter is RelativePattern) {
          // `:112-119`: `normalizedPattern = { ...pattern, base: normalize(pattern.base) }`.
          // In JS `normalizedPattern === candidateUri.fsPath` is always false
          // for an IRelativePattern object (`===` compares object reference
          // with string), so only `match` (`wrapRelativePattern`) applies.
          final RelativePattern normalized =
              globFilter.normalizedBase();
          matched = matchGlobPattern(normalized, path);
        }
      }
      if (matched) {
        ret = 10; // `:122` (`ret = 10`, overwrites rather than max)
      } else {
        return 0; // `:124` (`return 0` zeroes the whole filter score)
      }
    }

    return ret;
  }

  /// The fs path used for `pattern` scoring when [score]'s `candidatePath` is
  /// omitted: upstream `URI.fsPath` / `uriToFsPath` (`base/common/uri.ts:209,
  /// 636-661`) for the port's [Uri]:
  ///
  /// * a `file` URI with an authority and a path longer than one character is
  ///   a UNC path (`//host/share`);
  /// * `/c:/...` loses its leading slash and lowercases the drive letter
  ///   (`c:/...`, upstream `keepDriveLetterCasing === false`).
  ///
  /// Upstream replaces `/` with `\` on Windows; the port has no platform
  /// separator dependency (matching the controller's `documentPath`
  /// convention).
  static String? _fsPathOf(Uri? uri) => uriToFsPathOrNull(uri);
}

/// 1:1: `TextModel._MODEL_SYNC_LIMIT` (`textModel.ts:188`: 50 MB), the limit
/// behind `model.isTooLargeForSyncing()` (`textModel.ts:368,633-634`).
///
/// Upstream has exactly one such constant; the port currently carries it in
/// three layers (`find_controller.dart`'s `_modelSyncLimit`,
/// `section_headers.dart`'s `kSectionHeaderModelSyncLimit` and this one)
/// because a lower layer must not import the widget layer.
const int kModelSyncLimit = 50 * 1024 * 1024;

/// 1:1: upstream `shouldSynchronizeModel(model)` (`model.ts:1629-1633`:
/// `!model.isTooLargeForSyncing() && !model.isForSimpleWidget`).
///
/// The port models the first conjunct from the model's buffer length
/// (`bufferTextLength`, upstream `textModel.ts:333`) and the second from
/// [isForSimpleWidget], which defaults to `false` exactly like upstream's
/// `DEFAULT_CREATION_OPTIONS.isForSimpleWidget` (`textModel.ts:193-194`): the
/// only setter is `IModelService.createModel(..., isForSimpleWidget = false)`
/// (`modelService.ts:440`), all `true` call sites live under
/// `src/vs/workbench/**`, and Monaco's standalone `createModel`
/// (`standaloneEditor.ts:224-235` → `standaloneCodeEditor.ts:616-617`) passes
/// three arguments, so a model built through this port's public surface is
/// always `false` and only the first conjunct is production-observable.
/// A model above [limit] or flagged [isForSimpleWidget] scores 0 for every
/// selector filter that does not set `hasAccessToAllModels`
/// (`languageSelector.ts:66-68`).
bool shouldSynchronizeModel({
  required int modelValueLength,
  int limit = kModelSyncLimit,
  bool isForSimpleWidget = false,
}) => !isForSimpleWidget && modelValueLength <= limit;

/// The scoring candidate for a selector: the port's counterpart of upstream
/// `score(selector, candidateUri, candidateLanguage, candidateIsSynchronized,
/// candidateNotebookUri, candidateNotebookType)`'s arguments
/// (`languageSelector.ts:29`) and the registry's `MatchCandidate`
/// (`languageFeatureRegistry.ts:38-54`).
///
/// A service that knows the model (its language id, the controller's
/// `documentUri`, and optionally a notebook's URI/type) passes one of these to
/// the registry's candidate-aware selection methods
/// (`LanguageFeatureRegistry.providersForCandidate` and friends); the legacy
/// `providersFor(languageId)` methods keep their language-id-only behaviour.
class LanguageFeatureCandidate {
  const LanguageFeatureCandidate({
    required this.languageId,
    this.uri,
    this.isSynchronized = true,
    this.notebookUri,
    this.notebookType,
    this.path,
  });

  /// Builds the candidate for a model the port can identify only by its
  /// language id, the host's `documentUri` and its buffer length — the facts
  /// upstream reads off `model` in `LanguageFeatureRegistry._updateScores`
  /// (`languageFeatureRegistry.ts:171-179`: `new MatchCandidate(model.uri,
  /// model.getLanguageId(), …)` scored with `shouldSynchronizeModel(model)`).
  ///
  /// * [documentUri] is the port's stand-in for `model.uri`
  ///   (`MonacoEditorController.documentUri`; the port's `TextModel`/
  ///   `Document` has no URI of its own). Null or empty leaves [uri] null,
  ///   which scores 0 for every `scheme` / `pattern` / `globPattern` filter
  ///   (see [LanguageSelector.score]) — only language/notebook-only selectors
  ///   can still match.
  /// * [modelValueLength] is the model's `bufferTextLength`; null leaves
  ///   [isSynchronized] `true` because the caller had no model to measure —
  ///   unless [isForSimpleWidget] is set, which means the caller *did* know
  ///   the model and upstream's `!model.isForSimpleWidget` (`model.ts:1631`)
  ///   wins.
  /// * [isForSimpleWidget] is the model's `isForSimpleWidget`
  ///   (`model.ts:724-729`, default `false` per `textModel.ts:193-194`); it
  ///   only ever reaches `false` through this port's public surface because
  ///   Monaco's `monaco.d.ts` does not expose it.
  /// * The candidate language is always the *model's* language id: upstream
  ///   never feeds `getLanguageIdAtPosition` into the registry score.
  factory LanguageFeatureCandidate.forDocument({
    required String languageId,
    String? documentUri,
    int? modelValueLength,
    bool isForSimpleWidget = false,
  }) {
    final String raw = documentUri ?? '';
    return LanguageFeatureCandidate(
      languageId: languageId,
      uri: raw.isEmpty ? null : Uri.tryParse(raw),
      isSynchronized: isForSimpleWidget
          ? false
          : modelValueLength == null ||
                shouldSynchronizeModel(modelValueLength: modelValueLength),
    );
  }

  /// `candidateLanguage` (`languageSelector.ts:29`): the model's language id.
  final String languageId;

  /// `candidateUri` (`languageSelector.ts:29`): the model's URI; null when the
  /// port has no URI for the document (the selector's `scheme`/`pattern`
  /// filters then score 0, and only language/notebook-only filters can match).
  final Uri? uri;

  /// `candidateIsSynchronized` (`languageSelector.ts:29`): upstream
  /// `shouldSynchronizeModel(model)` (`model.ts:1629-1633`: `!model
  /// .isTooLargeForSyncing() && !model.isForSimpleWidget`) — both conjuncts
  /// are modelled (size via `modelValueLength`, flag via
  /// [LanguageFeatureCandidate.forDocument]'s `isForSimpleWidget`).
  /// Defaults to `true` (the direct-constructor path has no model to read).
  final bool isSynchronized;

  /// `candidateNotebookUri` (`languageSelector.ts:29`): the notebook's URI when
  /// the model is a notebook cell.
  final Uri? notebookUri;

  /// `candidateNotebookType` (`languageSelector.ts:29`): the notebook's type
  /// (for example `'jupyter'`).
  final String? notebookType;

  /// The candidate's fs path used for `pattern` scoring; when null the path is
  /// derived from [uri] (see `LanguageSelector.score`).
  final String? path;

  /// The upstream `MatchCandidate` identity used by the registry's
  /// `_lastCandidate` cache: the notebook type, language id, URI, notebook URI
  /// (`languageFeatureRegistry.ts:47-53`). The port has no recursive flag on
  /// its selection, so `recursive` is fixed at `false`.
  bool sameAs(LanguageFeatureCandidate other) =>
      notebookType == other.notebookType &&
      languageId == other.languageId &&
      uri?.toString() == other.uri?.toString() &&
      notebookUri?.toString() == other.notebookUri?.toString() &&
      path == other.path;

  @override
  String toString() =>
      'LanguageFeatureCandidate(languageId: $languageId, uri: $uri, '
      'isSynchronized: $isSynchronized, notebookType: $notebookType)';
}

class _RegisteredProvider<T> {
  _RegisteredProvider(
    this.selector,
    this.provider,
    this.priority,
    this.order,
    this.isBuiltin, [
    this.label,
  ]);

  final LanguageSelector selector;
  final T provider;

  /// The port's legacy explicit priority (`register(priority:)`), kept as the
  /// upstream selector-score replacement for registrations that predate the
  /// scoring model, and as an additive/override input to the candidate-aware
  /// `_score` computation (see [LanguageFeatureRegistry._effectiveScore]).
  final int priority;

  final int order;

  /// Effective builtin flag: [LanguageSelector.isBuiltin] (some over the
  /// filters of an array selector) OR the registration-level
  /// `register(isBuiltin:)` flag. Upstream derives it from the selector alone
  /// (`isBuiltinSelector`, `languageFeatureRegistry.ts:234-244`), because the
  /// extension host has already merged the extension's `isBuiltin` into every
  /// filter.
  final bool isBuiltin;

  /// Registration metadata label (upstream
  /// `DocumentSymbolProviderMetadata.label`); null when the host passed none.
  final String? label;
}

/// One matching provider together with the registration metadata that orders
/// it (upstream `Entry<T>`: selector `_score`, builtin flag and registration
/// `_time`).
///
/// [priority] is the port's counterpart of the upstream selector score
/// (`LanguageFeatureRegistry.register(priority:)`); [registrationOrder] is the
/// monotonically increasing registration sequence (`Entry._time`). Higher
/// priority sorts first; for equal priorities a non-builtin provider sorts
/// before a builtin one, and then a later registration sorts first
/// (`LanguageFeatureRegistry._compareByScoreAndTime`,
/// `languageFeatureRegistry.ts:210-232`).
///
/// [score] is the upstream-faithful numeric selector score computed for a
/// candidate (`LanguageSelector.score`, 10 / 5 / 0, or 1000 for a matching
/// exclusive selector, `languageFeatureRegistry.ts:189-200`). It is null on
/// the legacy language-id-only selection path (`priority` then serves as the
/// score); the candidate-aware selection methods
/// (`providersForCandidate`, `orderedEntriesForCandidate`, …) fill it.
///
/// Consumers that must merge two registries of different provider types into
/// one upstream-ordered list (the document-symbol hierarchical and legacy
/// registries, see `DocumentSymbolService.orderedOutlineProviders`) read these
/// values through [LanguageFeatureRegistry.orderedEntriesFor].
class LanguageFeatureEntry<T> {
  const LanguageFeatureEntry({
    required this.provider,
    required this.priority,
    required this.registrationOrder,
    this.isBuiltin = false,
    this.label,
    this.score,
  });

  final T provider;

  /// Configured registration priority (upstream selector score counterpart).
  final int priority;

  /// Registration sequence (`Entry._time`); higher means registered later.
  final int registrationOrder;

  /// Whether the registration is builtin: [LanguageSelector.isBuiltin] (any
  /// filter of an array selector) or
  /// `LanguageFeatureRegistry.register(isBuiltin: true)`. Consumers that merge
  /// several registries into one upstream-ordered list (for example
  /// `DocumentSymbolService.orderedOutlineProviders`) must apply the same
  /// score → non-builtin-before-builtin → time comparator to it.
  final bool isBuiltin;

  /// Registration metadata label.
  ///
  /// Upstream `LanguageFeatureRegistry.register(selector, provider)` stores no
  /// label (`languageFeatureRegistry.ts:66-73`); the document-symbol label is a
  /// property of the provider object itself
  /// (`common/languages.ts:1766-1772` `DocumentSymbolProvider.displayName`).
  /// The port additionally lets a host pass a label at registration time
  /// (`DocumentSymbolProviderMetadata.label` in the extension-host flow:
  /// `extHostLanguageFeatures.ts:2314-2319` resolves
  /// `(metadata && metadata.label) || _extLabel(extension)` and
  /// `mainThreadLanguageFeatures.ts:179-185` stores it on the registered
  /// provider). See `documentSymbolProviderLabel` for the resolution order.
  final String? label;

  /// The upstream selector `_score` for the candidate this entry was selected
  /// for (`LanguageSelector.score`, raised to 1000 when an exclusive selector
  /// wins), or null on the legacy language-id-only path.
  final int? score;
}

/// The notebook info of a candidate, upstream `NotebookInfo`
/// (`languageFeatureRegistry.ts:29-32`): the notebook's URI and notebook type,
/// returned by the `NotebookInfoResolver` (`:34-36`).
class LanguageFeatureNotebookInfo {
  const LanguageFeatureNotebookInfo({required this.uri, required this.type});

  final Uri uri;
  final String type;
}

/// Internal: a matching entry with the score used for ordering and the raw
/// selector score (`LanguageSelector.score`).
class _ScoredEntry<T> {
  _ScoredEntry(this.entry, this.score, this.selectorScore);

  final _RegisteredProvider<T> entry;

  /// The ordering score (upstream `_score` after the port's priority
  /// combination).
  final int score;

  /// The raw upstream selector score (`LanguageSelector.score`).
  final int selectorScore;

  T get provider => entry.provider;
}

/// Internal: a registration's raw score before the exclusive takeover filters
/// the candidates.
class _RawScore<T> {
  _RawScore(this.entry, this.score, this.selectorScore)
    : priority = entry.priority;

  final _RegisteredProvider<T> entry;

  /// Legacy registration priority (0 when not explicitly configured).
  final int priority;

  /// The effective ordering score (after the priority combination and the
  /// exclusive takeover).
  int score;

  /// The raw upstream selector score (`LanguageSelector.score`); 0 when the
  /// selector did not match the candidate.
  final int selectorScore;

  /// Whether the exclusive-selector takeover zeroed this entry's score.
  bool zeroed = false;
}

/// A priority-ordered set of providers selected by language id.
///
/// Upstream `LanguageFeatureRegistry<T>` (`languageFeatureRegistry.ts:56-232`)
/// computes every entry's `_score = score(selector, candidate…)` per query,
/// applies the exclusive-selector takeover (`:191-203`) and sorts by
/// `_compareByScoreAndTime` (`:210-232`: score desc, non-builtin before
/// builtin, `_time` desc).
///
/// The port keeps the existing boolean/priority API (`register(priority:)`,
/// `providersFor(languageId)`, `highestPriorityGroupFor(languageId)`,
/// `topPriorityProvidersFor(languageId)`, `orderedEntriesFor(languageId)`,
/// `hasProvidersFor(languageId)`) unchanged for every existing caller, and
/// adds the upstream scoring path:
///
/// * [LanguageSelector.score] implements `score(...)` (10 / 5 / 0, `'*'`
///   wildcards, `hasAccessToAllModels`, `notebookType`, `scheme`, `pattern`,
///   array max);
/// * [providersForCandidate] / [orderedEntriesForCandidate] /
///   [highestPriorityGroupForCandidate] / [topPriorityProvidersForCandidate] /
///   [hasProvidersForCandidate] select and order by that score (with exclusive
///   takeover), using the same comparator;
/// * [LanguageFeatureCandidate] is the scoring candidate (language id, URI,
///   synchronized flag, notebook URI/type, path) — upstream's
///   `score(selector, candidateUri, candidateLanguage, candidateIsSynchronized,
///   candidateNotebookUri, candidateNotebookType)` arguments;
/// * [notebookInfoResolver] is upstream's `NotebookInfoResolver`
///   (`languageFeatureRegistry.ts:34-36,64`), and a candidate's
///   `synchronized` flag mirrors `shouldSynchronizeModel(model)`
///   (`model.ts:1629-1633`).
///
/// How the port's legacy registration `priority` combines with the computed
/// selector score: when `priority` is `0` (the default, no explicit priority)
/// the upstream selector score is the score; a positive explicit `priority`
/// (the pre-scoring callers: LSP `100`, JSON mode, …) stays the score when the
/// selector matched (`selectorScore > 0`) and 0 when it did not; a negative
/// explicit priority (the port's "lowest / fallback last" convention for the
/// default color and textual highlight providers) stays when matched and 0
/// otherwise. See `_effectiveScore`.
///
/// On the legacy language-id-only API (`providersFor(languageId)` etc.) the
/// score remains the registration `priority` and matching remains
/// [LanguageSelector.matches]; the candidate-aware API is additive, so every
/// existing caller and test keeps its behaviour.
class LanguageFeatureRegistry<T> {
  /// [notebookInfoResolver] is upstream's `NotebookInfoResolver`
  /// (`languageFeatureRegistry.ts:34-36`): given the candidate/model URI it
  /// returns the notebook's `(uri, type)` when the candidate is a notebook cell
  /// (`languageFeatureRegistry.ts:100,173`). The port's resolver returns a
  /// [LanguageFeatureNotebookInfo] (URI + type).
  LanguageFeatureRegistry({this.notebookInfoResolver});

  /// Upstream `LanguageFeatureRegistry._notebookInfoResolver`
  /// (`languageFeatureRegistry.ts:34-36,64`): given a candidate URI, returns the
  /// notebook's URI/type when the candidate is a notebook cell, else null.
  final LanguageFeatureNotebookInfo? Function(Uri uri)? notebookInfoResolver;

  final List<_RegisteredProvider<T>> _entries = <_RegisteredProvider<T>>[];
  final List<void Function()> _changeListeners = <void Function()>[];

  /// Process-wide registration sequence shared by every registry instance.
  ///
  /// Upstream `LanguageFeatureRegistry._clock` is per-registry, which is
  /// enough because every feature type owns one registry. The port's two
  /// document-symbol registries (`DocumentSymbolService.registry` and
  /// `symbolInformationRegistry`) are one ordered provider pool upstream, so
  /// their registration times must be comparable across the two instances.
  /// A shared monotonic counter preserves the per-registry relative order
  /// (`providersFor` only needs later-registration-first within a registry)
  /// and lets the merged outline list break equal-priority ties the same way
  /// as upstream `_compareByScoreAndTime` (non-builtin before builtin, then
  /// later registration first).
  static int _registrationClock = 0;

  /// Registers [listener] for provider add/remove notifications.
  ///
  /// Mirrors upstream `LanguageFeatureRegistry.onDidChange`: services such as
  /// linked editing re-query when the set of providers changes at runtime.
  /// The returned disposable removes only this registration.
  MonacoDisposable onDidChange(void Function() listener) {
    _changeListeners.add(listener);
    bool disposed = false;
    return () {
      if (disposed) return;
      disposed = true;
      _changeListeners.remove(listener);
    };
  }

  void _notifyChanged() {
    if (_changeListeners.isEmpty) return;
    // A listener may register or dispose providers while being notified; work
    // on a snapshot so every listener that was registered at notification
    // time sees the event exactly once.
    for (final void Function() listener
        in List<void Function()>.of(_changeListeners)) {
      listener();
    }
  }

  /// Registers [provider] for [selector]. [selector] may be a single
  /// [LanguageSelector.language]/[LanguageSelector.pattern] filter or an
  /// array selector ([LanguageSelector.any]) whose filters are matched with
  /// `any` (`some`); an array is one registration (one entry in the registry),
  /// so the provider is listed once even when several of its filters match
  /// the requested language. Higher [priority] wins/comes first.
  /// Equal priorities are ordered non-builtin-before-builtin, then
  /// later-registration-first, by every selection ([providersFor],
  /// [highestPriorityGroupFor], [topPriorityProvidersFor]), mirroring upstream
  /// `LanguageFeatureRegistry._compareByScoreAndTime`
  /// (`languageFeatureRegistry.ts:210-232`).
  ///
  /// [isBuiltin] is the registration-level counterpart of upstream
  /// `LanguageFilter.isBuiltin` (`languageSelector.ts:20-24`) / the extension
  /// host's `isBuiltin: extension.isBuiltin` when it serializes selectors
  /// (`extHostTypeConverters.ts:188-206`). It is OR'ed with
  /// [LanguageSelector.isBuiltin], so either the selector (for an array, any
  /// of its filters) or the registration can mark a provider as builtin.
  /// Defaults to `false`.
  ///
  /// [label] is optional registration metadata. Upstream's registry has no
  /// such parameter (the document-symbol label lives on the provider as
  /// `displayName`); the port accepts it so hosts can supply the extension
  /// flow's `(metadata.label) || extLabel(extension)` label without wrapping
  /// the provider, and [orderedEntriesFor] exposes it as
  /// [LanguageFeatureEntry.label]. Consumers resolve it against the provider's
  /// structural `displayName` with `documentSymbolProviderLabel` (registration
  /// label wins, empty string kept, null falls back to the provider label).
  MonacoDisposable register({
    required LanguageSelector selector,
    required T provider,
    int priority = 0,
    String? label,
    bool isBuiltin = false,
  }) {
    final _RegisteredProvider<T> entry = _RegisteredProvider<T>(
      selector,
      provider,
      priority,
      _registrationClock++,
      selector.isBuiltin || isBuiltin,
      label,
    );
    _entries.add(entry);
    _notifyChanged();
    bool disposed = false;
    return () {
      if (disposed) return;
      disposed = true;
      if (_entries.remove(entry)) _notifyChanged();
    };
  }

  /// All providers matching [languageId], highest priority first. Equal
  /// priorities are ordered non-builtin-before-builtin, then
  /// later-registration-first, like upstream
  /// `LanguageFeatureRegistry._compareByScoreAndTime`
  /// (`languageFeatureRegistry.ts:210-232`): a higher `_score` sorts first,
  /// then a non-builtin selector, then a later `_time`.
  ///
  /// 1:1: `LanguageFeatureRegistry.orderedGroups(model)[0]` — the providers
  /// sharing the highest priority. Upstream buckets groups by `_score` alone
  /// (`languageFeatureRegistry.ts:136-152`), so builtin de-prioritisation
  /// orders members inside the bucket but does not split the group. Upstream's
  /// semantic-token driver only asks that group (`getSemanticTokens.ts:41-44`).
  List<T> highestPriorityGroupFor(String languageId) {
    final List<_ScoredEntry<T>> matched = _matchingSorted(languageId);
    if (matched.isEmpty) return <T>[];
    final int highest = matched.first.score;
    return <T>[
      for (final _ScoredEntry<T> entry in matched)
        if (entry.score == highest) entry.provider,
    ];
  }

  /// Matching providers with their ordering metadata, in upstream order
  /// (`_compareByScoreAndTime`: higher priority first, equal priorities
  /// non-builtin before builtin, then later registration first). This is the
  /// port counterpart of the entries behind upstream
  /// `LanguageFeatureRegistry.ordered(model)`.
  List<LanguageFeatureEntry<T>> orderedEntriesFor(String languageId) {
    return <LanguageFeatureEntry<T>>[
      for (final _ScoredEntry<T> entry in _matchingSorted(languageId))
        LanguageFeatureEntry<T>(
          provider: entry.provider,
          priority: entry.entry.priority,
          registrationOrder: entry.entry.order,
          isBuiltin: entry.entry.isBuiltin,
          label: entry.entry.label,
          score: entry.score,
        ),
    ];
  }

  /// All providers matching [languageId] in upstream order:
  /// `LanguageFeatureRegistry.ordered(model)` sorts higher scores first; for
  /// equal scores, non-builtin providers before builtin providers, then later
  /// registrations first via `_compareByScoreAndTime`
  /// (`languageFeatureRegistry.ts:210-232`). On this legacy language-id-only
  /// path the selector score counterpart is the registration [priority].
  List<T> providersFor(String languageId) {
    return <T>[
      for (final _ScoredEntry<T> entry in _matchingSorted(languageId))
        entry.provider,
    ];
  }

  /// Providers matching [languageId] that share the highest registered
  /// priority, in upstream order (equal priorities:
  /// non-builtin-before-builtin, then later-registration-first, per
  /// `languageFeatureRegistry.ts:210-232`).
  ///
  /// Mirrors upstream `LanguageFeatureRegistry.orderedGroups(model)[0]`, which
  /// only-top-group features rely on (for example
  /// `DocumentRangeSemanticTokensProvider`). Returns an empty list when nothing
  /// matches.
  List<T> topPriorityProvidersFor(String languageId) =>
      highestPriorityGroupFor(languageId);

  /// Candidate-aware counterpart of [providersFor]: computes each matching
  /// registration's upstream selector score for [candidate] (`score(...)`,
  /// `languageFeatureRegistry.ts:189`), applies the exclusive-selector takeover
  /// when a matching exclusive selector scores > 0 (`:191-203`), and returns
  /// the providers in `_compareByScoreAndTime` order
  /// (`languageFeatureRegistry.ts:210-232`: score desc, non-builtin before
  /// builtin, later registration first). Providers whose score is 0 are
  /// filtered out (only `_score > 0` entries are returned, `:112-120,162-166`).
  ///
  /// This is the port counterpart of upstream `registry.ordered(model)` used
  /// with a model URI/notebook candidate. The notebook info is resolved with
  /// the registry's `notebookInfoResolver` when [candidate]'s
  /// [LanguageFeatureCandidate.notebookType] is null, like upstream
  /// `_updateScores` (`:171-179`).
  List<T> providersForCandidate(LanguageFeatureCandidate candidate) {
    return <T>[
      for (final _ScoredEntry<T> entry in _matchingSortedForCandidate(
        candidate,
      ))
        entry.provider,
    ];
  }

  /// Candidate-aware counterpart of [orderedEntriesFor], exposing the computed
  /// selector [LanguageFeatureEntry.score] for each matching provider.
  List<LanguageFeatureEntry<T>> orderedEntriesForCandidate(
    LanguageFeatureCandidate candidate,
  ) {
    return <LanguageFeatureEntry<T>>[
      for (final _ScoredEntry<T> entry in _matchingSortedForCandidate(
        candidate,
      ))
        LanguageFeatureEntry<T>(
          provider: entry.provider,
          priority: entry.entry.priority,
          registrationOrder: entry.entry.order,
          isBuiltin: entry.entry.isBuiltin,
          label: entry.entry.label,
          score: entry.score,
        ),
    ];
  }

  /// Candidate-aware counterpart of [highestPriorityGroupFor]: the providers
  /// sharing the highest computed selector score for [candidate].
  List<T> highestPriorityGroupForCandidate(LanguageFeatureCandidate candidate) {
    final List<_ScoredEntry<T>> matched = _matchingSortedForCandidate(
      candidate,
    );
    if (matched.isEmpty) return <T>[];
    final int highest = matched.first.score;
    return <T>[
      for (final _ScoredEntry<T> entry in matched)
        if (entry.score == highest) entry.provider,
    ];
  }

  /// Candidate-aware counterpart of [topPriorityProvidersFor].
  List<T> topPriorityProvidersForCandidate(
    LanguageFeatureCandidate candidate,
  ) => highestPriorityGroupForCandidate(candidate);

  /// Candidate-aware counterpart of [hasProvidersFor]: whether any
  /// registration scores > 0 for [candidate] (upstream `has(model)`,
  /// `languageFeatureRegistry.ts:92-94`, and `hasForResource`, `:99-102`).
  bool hasProvidersForCandidate(LanguageFeatureCandidate candidate) =>
      _matchingSortedForCandidate(candidate).isNotEmpty;

  /// Matching entries in upstream order: `_compareByScoreAndTime`
  /// (`languageFeatureRegistry.ts:210-232`) sorts by `_score` descending, then
  /// de-prioritises builtin selectors (non-builtin before builtin), then
  /// `_time` descending (later registration first). The port's explicit
  /// [priority] models upstream's selector `score`; the builtin step reads the
  /// effective builtin flag ([LanguageSelector.isBuiltin], for an array the
  /// `some` over its filters, or `register(isBuiltin:)`). Matching accepts
  /// array selectors through [LanguageSelector.matches]'s `any`.
  ///
  /// A registration whose selector matches only through a `scheme` /
  /// `notebookType` / `pattern` constraint is matched by [LanguageSelector
  /// .matches] (which only knows the language id) and ranked by [priority],
  /// preserving every pre-scoring caller; the candidate-aware path uses
  /// [LanguageSelector.score] instead. A registration whose selector is a
  /// wildcard language `'*'` matches any language id and therefore participates
  /// here too (upstream scores it 5; on this legacy path it keeps its
  /// [priority]).
  List<_ScoredEntry<T>> _matchingSorted(String languageId) {
    final List<_ScoredEntry<T>> matched = <_ScoredEntry<T>>[
      for (final _RegisteredProvider<T> entry in _entries)
        if (entry.selector.matches(languageId))
          _ScoredEntry<T>(entry, entry.priority, entry.priority),
    ];
    matched.sort(_compareByScoreAndTime);
    return matched;
  }

  /// _compareByScoreAndTime (`languageFeatureRegistry.ts:210-232`): higher
  /// score first, then non-builtin before builtin, then later `_time` first.
  static int _compareByScoreAndTime<T>(_ScoredEntry<T> a, _ScoredEntry<T> b) {
    final int score = b.score.compareTo(a.score);
    if (score != 0) return score;
    // De-prioritize built-in providers (`languageFeatureRegistry.ts:217-223`).
    if (a.entry.isBuiltin && !b.entry.isBuiltin) return 1;
    if (!a.entry.isBuiltin && b.entry.isBuiltin) return -1;
    return b.entry.order.compareTo(a.entry.order);
  }

  /// Candidate-aware scoring path: upstream `_updateScores(model)`'s loop
  /// (`languageFeatureRegistry.ts:188-207`) plus the `_score > 0` filter of
  /// `all(model)` / `ordered(model)` (`:112-120,162-166`).
  ///
  /// Every entry gets `entry._score = score(selector, candidate…)`; a matching
  /// exclusive selector (`isExclusive(selector) && _score > 0`) zeroes every
  /// other entry and takes 1000 (`:191-203`). The port has no `recursive`
  /// flag, so the exclusive-takeover runs on every candidate selection.
  List<_ScoredEntry<T>> _matchingSortedForCandidate(
    LanguageFeatureCandidate candidate,
  ) {
    final Uri? uri = candidate.uri;
    // Upstream `_updateScores` resolves the notebook info from the candidate
    // URI via the registry's `NotebookInfoResolver`
    // (`languageFeatureRegistry.ts:173-179`). The port also lets the candidate
    // carry notebook info directly (a service that knows it); it wins over the
    // resolver.
    final LanguageFeatureNotebookInfo? notebook = uri == null
        ? null
        : notebookInfoResolver?.call(uri);
    final Uri? notebookUri = candidate.notebookUri ?? notebook?.uri;
    final String? notebookType = candidate.notebookType ?? notebook?.type;
    // Upstream replaces the candidate URI with the notebook URI when the
    // selector targets a notebook (`languageSelector.ts:72-74`); the port
    // models that per filter in `LanguageSelector.score` (via
    // `candidateNotebookUri`), so both are passed through unchanged.

    final List<_RawScore<T>> raw = <_RawScore<T>>[];
    int exclusiveIndex = -1;
    for (int i = 0; i < _entries.length; i++) {
      final _RegisteredProvider<T> entry = _entries[i];
      final int selectorScore = entry.selector.score(
        candidateLanguage: candidate.languageId,
        candidateUri: uri,
        candidateIsSynchronized: candidate.isSynchronized,
        candidateNotebookUri: notebookUri,
        candidateNotebookType: notebookType,
        candidatePath: candidate.path,
      );
      final int score = _effectiveScore(entry, selectorScore);
      raw.add(_RawScore<T>(entry, score, selectorScore));
      // Upstream `isExclusive(entry.selector) && entry._score > 0`
      // (`languageFeatureRegistry.ts:191`): the first matching exclusive
      // registration (in registration order, which is `_entries` order until
      // the sort) takes the registry over.
      if (entry.selector.isExclusive && score > 0 && exclusiveIndex < 0) {
        exclusiveIndex = i;
      }
    }

    if (exclusiveIndex >= 0) {
      // `languageFeatureRegistry.ts:191-203`: one matching exclusive selector
      // overwrites every other selector: all other scores become 0 and the
      // exclusive entry takes 1000.
      for (int i = 0; i < raw.length; i++) {
        if (i == exclusiveIndex) {
          raw[i].score = 1000;
        } else {
          raw[i].score = 0;
          raw[i].zeroed = true;
        }
      }
    }

    // Upstream includes entries with `_score > 0` (`languageFeatureRegistry
    // .ts:112-120,162-166`). The port's legacy negative priorities (the
    // "fallback last" convention) are included when their selector matched and
    // were not zeroed by the takeover, with the negative priority as ordering
    // score, so the candidate-aware path preserves the default color /
    // textual highlight providers.
    final List<_ScoredEntry<T>> matched = <_ScoredEntry<T>>[
      for (final _RawScore<T> r in raw)
        if (r.score > 0 || (!r.zeroed && r.priority < 0 && r.selectorScore > 0))
          _ScoredEntry<T>(r.entry, r.score, r.selectorScore),
    ];
    matched.sort(_compareByScoreAndTime);
    return matched;
  }

  /// How the port combines its legacy registration [priority] with the
  /// upstream selector score for a candidate:
  ///
  /// * when no legacy priority was supplied (`priority == 0`), the upstream
  ///   selector [selectorScore] is the score (10 / 5 / 0, or 1000 after the
  ///   exclusive takeover); this is the faithful upstream `_score`;
  /// * when a positive legacy priority was supplied (`register(priority: n)`,
  ///   `n > 0`, the pre-scoring callers such as the LSP binding's 100 and
  ///   JSON's priority), the legacy priority stays the score (the port's
  ///   design §4.4 "LSP 100, built-in 0" ordering) so existing registrations
  ///   keep their relative order;
  /// * a negative legacy priority (the port's "lowest, fallback last"
  ///   convention for the default color/textual highlight providers) is kept
  ///   when the selector matched (upstream score > 0), and 0 otherwise.
  ///
  /// This keeps `register(priority:)` as the documented override, while a
  /// plain `register(selector: ...)` uses the upstream numeric selector score.
  int _effectiveScore(_RegisteredProvider<T> entry, int selectorScore) {
    if (entry.priority == 0) return selectorScore;
    if (entry.priority > 0) return selectorScore > 0 ? entry.priority : 0;
    return selectorScore > 0 ? entry.priority : 0;
  }

  /// The language ids named by every registered selector (upstream
  /// `LanguageFeatureRegistry.registeredLanguageIds`,
  /// `languageFeatureRegistry.ts:126-132`, via `selectLanguageIds`,
  /// `languageSelector.ts:146-159`): a `'*'` selector contributes the literal
  /// `'*'`, a scheme-only/pattern-only filter contributes nothing.
  Set<String> get registeredLanguageIds {
    final Set<String> result = <String>{};
    for (final _RegisteredProvider<T> entry in _entries) {
      entry.selector.collectLanguageIds(result);
    }
    return result;
  }

  bool hasProvidersFor(String languageId) =>
      _entries.any((_RegisteredProvider<T> entry) => entry.selector.matches(languageId));

  int get length => _entries.length;

  /// Every registered provider in registration order, selectors ignored.
  ///
  /// Upstream `WorkspaceSymbolProviderRegistry.all()`
  /// (`workbench/contrib/search/common/search.ts:60-83`) is a plain list
  /// without selectors (`register` pushes, `all()` returns a copy), and
  /// `getWorkspaceSymbols` (`:89-137`) asks all of it. Only a feature whose
  /// upstream registry is selector-less may use this; everything else goes
  /// through [providersFor].
  List<T> get all => <T>[
    for (final _RegisteredProvider<T> entry in _entries) entry.provider,
  ];
}
