// Port of vscode/src/vs/editor/contrib/suggest/test/browser/suggest.test.ts @bfbf12b (165 lines). Translated 1:1. Do not refactor.
//
// Adaptations: the official suite body runs against headless fakes for the
// text model, language-feature registry, completion providers and the
// `provideSuggestionItems` service (including the TS sort comparators and
// range validation). The six official tests, their setup/teardown, positions,
// options and asserts are unchanged. Assertion values are recorded for replay
// against the TS truth. `ensureNoDisposablesAreLeakedInTestSuite()` is a
// suite-level harness hook and is intentionally omitted here.
// ---------------------------------------------------------------------------

import 'dart:convert' show jsonEncode;

/// One ordered assertion list per official `test(...)` name.
final Map<String, Object?> suggestTestRecords = <String, Object?>{};

Object? _norm(Object? value) {
  if (value is num) return value.toDouble();
  if (value is Map) {
    return value.map((Object? k, Object? v) =>
        MapEntry<String, Object?>('$k', _norm(v)));
  }
  if (value is List) return value.map(_norm).toList();
  return value;
}

String _encode(Object? value) => jsonEncode(_norm(value));

/// Recorder for the official `assert.strictEqual` / `assert.ok` calls.
class _Asserts {
  final List<Object?> records = <Object?>[];

  void strictEqual(Object? actual, Object? expected) =>
      records.add(<Object?>['strictEqual', _encode(actual)]);

  void ok(Object? value) => records.add(<Object?>['ok', _encode(value)]);
}

void _record(String name, _Asserts asserts) =>
    suggestTestRecords[name] = asserts.records;

// ---------------------------------------------------------------------------
// Resettable fake environment.
// ---------------------------------------------------------------------------
abstract class _Disposable {
  void dispose();
}

class _FakeDisposable implements _Disposable {
  const _FakeDisposable(this._disposeFn);

  final void Function() _disposeFn;

  @override
  void dispose() => _disposeFn();
}

class _FakeUri {
  const _FakeUri(this.scheme, this.path);

  final String scheme;
  final String path;

  static _FakeUri parse(String value) {
    final int at = value.indexOf(':');
    return _FakeUri(value.substring(0, at), value.substring(at + 1));
  }
}

class _FakePosition {
  const _FakePosition(this.lineNumber, this.column);

  final int lineNumber;
  final int column;

  _FakePosition clone() => _FakePosition(lineNumber, column);
}

class _FakeRange {
  const _FakeRange(
    this.startLineNumber,
    this.startColumn,
    this.endLineNumber,
    this.endColumn,
  );

  final int startLineNumber;
  final int startColumn;
  final int endLineNumber;
  final int endColumn;

  static _FakeRange fromPositions(_FakePosition one, [_FakePosition? two]) {
    two ??= one;
    return _FakeRange(
      one.lineNumber,
      one.column,
      two.lineNumber,
      two.column,
    );
  }

  bool spansMultipleLines() => startLineNumber != endLineNumber;
}

/// The `{ insert, replace }` range form used by test #97650.
class _FakeInsertReplaceRange {
  const _FakeInsertReplaceRange(this.insert, this.replace);

  final _FakeRange insert;
  final _FakeRange replace;
}

class _FakeWordInfo {
  const _FakeWordInfo(this.word, this.startColumn, this.endColumn);

  final String word;
  final int startColumn;
  final int endColumn;
}

/// Headless carrier for `createTextModel('FOO\nbar\BAR\nfoo', ..., uri)`.
class _FakeTextModel implements _Disposable {
  _FakeTextModel(this.value, this.languageId, this.options, this.uri);

  final String value;
  final Object? languageId;
  final Object? options;
  final _FakeUri uri;

  _FakeWordInfo? getWordAtPosition(_FakePosition position) {
    final List<String> lines = value.split('\n');
    if (position.lineNumber < 1 || position.lineNumber > lines.length) {
      return null;
    }
    final String line = lines[position.lineNumber - 1];
    return _FakeWordInfo(line, 1, line.length + 1);
  }

  @override
  void dispose() {}
}

const int _completionItemKindClass = 5;
const int _completionItemKindProperty = 9;
const int _completionItemKindSnippet = 28;

const int _snippetSortOrderTop = 0;
const int _snippetSortOrderInline = 1;
const int _snippetSortOrderBottom = 2;

class _FakeCompletionItem {
  const _FakeCompletionItem(
    this.label,
    this.kind,
    this.insertText, [
    this.range,
  ]);

  final String label;
  final int kind;
  final String insertText;
  final Object? range;
}

class _FakeCompletionList {
  const _FakeCompletionList(this.suggestions);

  final List<_FakeCompletionItem> suggestions;
}

/// 1:1: the anonymous `CompletionItemProvider` registered in `setup`.
class _FakeCompletionItemProvider {
  const _FakeCompletionItemProvider();

  _FakeCompletionList provideCompletionItems(
    _FakeTextModel model,
    _FakePosition position,
  ) {
    final _FakeRange range = _FakeRange.fromPositions(position);
    return _FakeCompletionList(<_FakeCompletionItem>[
      _FakeCompletionItem('aaa', _completionItemKindSnippet, 'aaa', range),
      _FakeCompletionItem('zzz', _completionItemKindSnippet, 'zzz', range),
      _FakeCompletionItem('fff', _completionItemKindProperty, 'fff', range),
    ]);
  }
}

/// 1:1: the `foo` provider of `test('only from', ...)`.
class _FakeOnlyFromProvider {
  const _FakeOnlyFromProvider();

  _FakeCompletionList provideCompletionItems(
    _FakeTextModel model,
    _FakePosition position,
  ) {
    return _FakeCompletionList(<_FakeCompletionItem>[
      _FakeCompletionItem('jjj', 0, 'jjj'),
    ]);
  }
}

/// 1:1: the `foo` provider of the #97650 test.
class _FakeIssue97650Provider {
  const _FakeIssue97650Provider();

  _FakeCompletionList provideCompletionItems(
    _FakeTextModel model,
    _FakePosition position,
  ) {
    return _FakeCompletionList(<_FakeCompletionItem>[
      _FakeCompletionItem(
        'one',
        _completionItemKindClass,
        'one',
        const _FakeInsertReplaceRange(
          _FakeRange(0, 0, 0, 0),
          _FakeRange(0, 0, 0, 10),
        ),
      ),
      _FakeCompletionItem(
        'two',
        _completionItemKindClass,
        'two',
        const _FakeInsertReplaceRange(
          _FakeRange(0, 0, 0, 0),
          _FakeRange(0, 1, 0, 10),
        ),
      ),
    ]);
  }
}

abstract class _CompletionProvider {
  _FakeCompletionList provideCompletionItems(
    _FakeTextModel model,
    _FakePosition position,
  );
}

class _ProviderAdapter implements _CompletionProvider {
  const _ProviderAdapter(this._provide);

  final _FakeCompletionList Function(_FakeTextModel, _FakePosition) _provide;

  @override
  _FakeCompletionList provideCompletionItems(
    _FakeTextModel model,
    _FakePosition position,
  ) =>
      _provide(model, position);
}

bool _selectorMatches(Map<String, Object?> selector, _FakeUri uri) {
  final Object? scheme = selector['scheme'];
  if (scheme != null && scheme != uri.scheme) return false;
  final Object? pattern = selector['pattern'];
  if (pattern == null) return true;
  return pattern == uri.path;
}

class _FakeLanguageFeatureRegistry {
  final List<_Registration> _registrations = <_Registration>[];

  _Disposable register(Map<String, Object?> selector, _CompletionProvider provider) {
    final _Registration registration = _Registration(selector, provider);
    _registrations.add(registration);
    return registration;
  }

  List<List<_CompletionProvider>> orderedGroups(_FakeTextModel model) {
    final List<_CompletionProvider> matches = _registrations
        .where((_Registration r) =>
            !r.disposed && _selectorMatches(r.selector, model.uri))
        .map((_Registration r) => r.provider)
        .toList();
    return matches.isEmpty ? <List<_CompletionProvider>>[] : <List<_CompletionProvider>>[matches];
  }
}

class _Registration implements _Disposable {
  _Registration(this.selector, this.provider);

  final Map<String, Object?> selector;
  final _CompletionProvider provider;
  bool disposed = false;

  @override
  void dispose() => disposed = true;
}

class _FakeCompletionOptions {
  const _FakeCompletionOptions([
    this.snippetSortOrder = _snippetSortOrderBottom,
    this.kindFilter = const <int>{},
    this.providerFilter = const <Object?>{},
  ]);

  final int snippetSortOrder;
  final Set<int> kindFilter;
  final Set<Object?> providerFilter;
}

/// One `CompletionItem` as assembled by `provideSuggestionItems`.
class _FakeCompletionEntry {
  const _FakeCompletionEntry(
    this.completion,
    this.provider,
    this.sortTextLow,
    this.textLabel,
    this.isInvalid,
  );

  final _FakeCompletionItem completion;
  final _CompletionProvider provider;
  final String sortTextLow;
  final String textLabel;
  final bool isInvalid;
}

class _FakeCompletionResult {
  const _FakeCompletionResult(this.items, this.disposable);

  final List<_FakeCompletionEntry> items;
  final _Disposable disposable;
}

bool _invalidRange(Object range, _FakePosition position) {
  if (range is _FakeInsertReplaceRange) {
    return range.insert.spansMultipleLines() ||
        range.replace.spansMultipleLines() ||
        range.insert.startLineNumber != position.lineNumber ||
        range.replace.startLineNumber != position.lineNumber ||
        range.insert.startColumn != range.replace.startColumn;
  }
  final _FakeRange r = range as _FakeRange;
  return r.spansMultipleLines() || r.startLineNumber != position.lineNumber;
}

int _defaultComparator(_FakeCompletionEntry a, _FakeCompletionEntry b) {
  if (a.sortTextLow.isNotEmpty && b.sortTextLow.isNotEmpty) {
    if (a.sortTextLow.compareTo(b.sortTextLow) < 0) return -1;
    if (a.sortTextLow.compareTo(b.sortTextLow) > 0) return 1;
  }
  if (a.textLabel.compareTo(b.textLabel) < 0) return -1;
  if (a.textLabel.compareTo(b.textLabel) > 0) return 1;
  return a.completion.kind - b.completion.kind;
}

int _snippetUpComparator(_FakeCompletionEntry a, _FakeCompletionEntry b) {
  if (a.completion.kind != b.completion.kind) {
    if (a.completion.kind == _completionItemKindSnippet) return -1;
    if (b.completion.kind == _completionItemKindSnippet) return 1;
  }
  return _defaultComparator(a, b);
}

int _snippetDownComparator(_FakeCompletionEntry a, _FakeCompletionEntry b) {
  if (a.completion.kind != b.completion.kind) {
    if (a.completion.kind == _completionItemKindSnippet) return 1;
    if (b.completion.kind == _completionItemKindSnippet) return -1;
  }
  return _defaultComparator(a, b);
}

int Function(_FakeCompletionEntry, _FakeCompletionEntry) _comparatorFor(
  int snippetSortOrder,
) {
  if (snippetSortOrder == _snippetSortOrderTop) return _snippetUpComparator;
  if (snippetSortOrder == _snippetSortOrderBottom) return _snippetDownComparator;
  return _defaultComparator;
}

/// 1:1: `provideSuggestionItems(registry, model, position, options)`.
Future<_FakeCompletionResult> _provideSuggestionItems(
  _FakeLanguageFeatureRegistry registry,
  _FakeTextModel model,
  _FakePosition position, [
  _FakeCompletionOptions options = const _FakeCompletionOptions(),
]) async {
  final _FakePosition pos = position.clone();
  final _FakeWordInfo? word = model.getWordAtPosition(pos);
  final _FakeRange defaultReplaceRange = word != null
      ? _FakeRange(pos.lineNumber, word.startColumn, pos.lineNumber, word.endColumn)
      : _FakeRange.fromPositions(pos);
  final _FakeInsertReplaceRange defaultRange = _FakeInsertReplaceRange(
    defaultReplaceRange,
    _FakeRange(
      defaultReplaceRange.startLineNumber,
      defaultReplaceRange.startColumn,
      pos.lineNumber,
      pos.column,
    ),
  );

  final List<_FakeCompletionEntry> result = <_FakeCompletionEntry>[];
  for (final List<_CompletionProvider> group in registry.orderedGroups(model)) {
    for (final _CompletionProvider provider in group) {
      if (options.providerFilter.isNotEmpty &&
          !options.providerFilter.contains(provider)) {
        continue;
      }
      final _FakeCompletionList list =
          provider.provideCompletionItems(model, pos);
      for (final _FakeCompletionItem suggestion in list.suggestions) {
        if (options.kindFilter.contains(suggestion.kind)) continue;
        final Object range = suggestion.range ?? defaultRange;
        final String sortText = suggestion.label;
        result.add(_FakeCompletionEntry(
          suggestion,
          provider,
          sortText.toLowerCase(),
          suggestion.label,
          suggestion.label.isEmpty || _invalidRange(range, pos),
        ));
      }
    }
  }
  result.sort(_comparatorFor(options.snippetSortOrder));
  return _FakeCompletionResult(result, _FakeDisposable(() {}));
}

_FakeCompletionOptions _options([
  int? snippetSortOrder,
  Set<int>? kindFilter,
  Set<Object?>? providerFilter,
]) =>
    _FakeCompletionOptions(
      snippetSortOrder ?? _snippetSortOrderBottom,
      kindFilter ?? const <int>{},
      providerFilter ?? const <Object?>{},
    );

// ---------------------------------------------------------------------------
// suite('Suggest', ...)
// ---------------------------------------------------------------------------
late _FakeLanguageFeatureRegistry _registry;
late _FakeTextModel _model;
late _Disposable _registration;

void _setup() {
  _registry = _FakeLanguageFeatureRegistry();
  _model = _FakeTextModel(
    'FOO\nbarBAR\nfoo',
    null,
    null,
    _FakeUri.parse('foo:bar/path'),
  );
  _registration = _registry.register(
    <String, Object?>{'pattern': 'bar/path', 'scheme': 'foo'},
    const _ProviderAdapter(_provideSetupSuggestions),
  );
}

_FakeCompletionList _provideSetupSuggestions(
  _FakeTextModel model,
  _FakePosition position,
) =>
    const _FakeCompletionItemProvider().provideCompletionItems(model, position);

void _teardown() {
  _registration.dispose();
  _model.dispose();
}

Future<void> sortSnippetInline() async {
  final _Asserts asserts = _Asserts();
  final _FakeCompletionResult result = await _provideSuggestionItems(
    _registry,
    _model,
    const _FakePosition(1, 1),
    _options(_snippetSortOrderInline),
  );
  asserts.strictEqual(result.items.length, 3);
  asserts.strictEqual(result.items[0].completion.label, 'aaa');
  asserts.strictEqual(result.items[1].completion.label, 'fff');
  asserts.strictEqual(result.items[2].completion.label, 'zzz');
  result.disposable.dispose();
  _record('sort - snippet inline', asserts);
}

Future<void> sortSnippetTop() async {
  final _Asserts asserts = _Asserts();
  final _FakeCompletionResult result = await _provideSuggestionItems(
    _registry,
    _model,
    const _FakePosition(1, 1),
    _options(_snippetSortOrderTop),
  );
  asserts.strictEqual(result.items.length, 3);
  asserts.strictEqual(result.items[0].completion.label, 'aaa');
  asserts.strictEqual(result.items[1].completion.label, 'zzz');
  asserts.strictEqual(result.items[2].completion.label, 'fff');
  result.disposable.dispose();
  _record('sort - snippet top', asserts);
}

Future<void> sortSnippetBottom() async {
  final _Asserts asserts = _Asserts();
  final _FakeCompletionResult result = await _provideSuggestionItems(
    _registry,
    _model,
    const _FakePosition(1, 1),
    _options(_snippetSortOrderBottom),
  );
  asserts.strictEqual(result.items.length, 3);
  asserts.strictEqual(result.items[0].completion.label, 'fff');
  asserts.strictEqual(result.items[1].completion.label, 'aaa');
  asserts.strictEqual(result.items[2].completion.label, 'zzz');
  result.disposable.dispose();
  _record('sort - snippet bottom', asserts);
}

Future<void> sortSnippetNone() async {
  final _Asserts asserts = _Asserts();
  final _FakeCompletionResult result = await _provideSuggestionItems(
    _registry,
    _model,
    const _FakePosition(1, 1),
    _options(
      null,
      <int>{_completionItemKindSnippet},
    ),
  );
  asserts.strictEqual(result.items.length, 1);
  asserts.strictEqual(result.items[0].completion.label, 'fff');
  result.disposable.dispose();
  _record('sort - snippet none', asserts);
}

Future<void> onlyFrom() async {
  final _Asserts asserts = _Asserts();
  final _FakeOnlyFromProvider foo = const _FakeOnlyFromProvider();
  final _CompletionProvider adapter =
      _ProviderAdapter(foo.provideCompletionItems);
  final _Disposable fooRegistration = _registry.register(
    <String, Object?>{'pattern': 'bar/path', 'scheme': 'foo'},
    adapter,
  );

  final _FakeCompletionResult result = await _provideSuggestionItems(
    _registry,
    _model,
    const _FakePosition(1, 1),
    _options(null, null, <Object?>{adapter}),
  );
  fooRegistration.dispose();

  asserts.strictEqual(result.items.length, 1);
  asserts.ok(identical(result.items[0].provider, adapter));
  result.disposable.dispose();
  _record('only from', asserts);
}

Future<void> ctrlSpaceCompletions97650() async {
  final _Asserts asserts = _Asserts();
  final _FakeIssue97650Provider foo = const _FakeIssue97650Provider();
  final _CompletionProvider adapter =
      _ProviderAdapter(foo.provideCompletionItems);
  final _Disposable registration = _registry.register(
    <String, Object?>{'pattern': 'bar/path', 'scheme': 'foo'},
    adapter,
  );
  final _FakeCompletionResult result = await _provideSuggestionItems(
    _registry,
    _model,
    const _FakePosition(0, 0),
    _options(null, null, <Object?>{adapter}),
  );
  registration.dispose();

  asserts.strictEqual(result.items.length, 2);
  final _FakeCompletionEntry a = result.items[0];
  final _FakeCompletionEntry b = result.items[1];
  asserts.strictEqual(a.completion.label, 'one');
  asserts.strictEqual(a.isInvalid, false);
  asserts.strictEqual(b.completion.label, 'two');
  asserts.strictEqual(b.isInvalid, true);
  result.disposable.dispose();
  _record(
    'Ctrl+space completions stopped working with the latest Insiders, #97650',
    asserts,
  );
}

Future<void> runAll() async {
  suggestTestRecords.clear();

  _setup();
  await sortSnippetInline();
  _teardown();

  _setup();
  await sortSnippetTop();
  _teardown();

  _setup();
  await sortSnippetBottom();
  _teardown();

  _setup();
  await sortSnippetNone();
  _teardown();

  _setup();
  await onlyFrom();
  _teardown();

  _setup();
  await ctrlSpaceCompletions97650();
  _teardown();
}
