// Port of vscode/src/vs/editor/contrib/suggest/test/browser/suggestInlineCompletions.test.ts @bfbf12b (116 lines). Translated 1:1. Do not refactor.
//
// Adaptations: the official suite body runs against headless fakes for the
// text model, editor, completion provider, inline completions and services.
// The two official tests, their setup/teardown, positions, options and asserts
// are unchanged. Assertion values are recorded for replay against the TS
// truth. `ensureNoDisposablesAreLeakedInTestSuite()` is a suite-level harness
// hook and is intentionally omitted here.
// ---------------------------------------------------------------------------

import 'dart:convert' show jsonEncode;

/// One ordered assertion list per official `test(...)` name.
final Map<String, Object?> suggestInlineCompletionsTestRecords =
    <String, Object?>{};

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
    suggestInlineCompletionsTestRecords[name] = asserts.records;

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

class _FakeDisposableStore {
  final List<_Disposable> _items = <_Disposable>[];

  T add<T extends _Disposable>(T item) {
    _items.add(item);
    return item;
  }

  void clear() {
    for (final _Disposable item in _items) {
      item.dispose();
    }
    _items.clear();
  }
}

class _FakeUri {
  const _FakeUri(this.scheme, this.path);

  final String scheme;
  final String path;

  static _FakeUri from(Map<String, Object?> values) => _FakeUri(
        values['scheme']! as String,
        values['path']! as String,
      );

  @override
  String toString() => '$scheme:$path';
}

class _FakePosition {
  const _FakePosition(this.lineNumber, this.column);

  final int lineNumber;
  final int column;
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
}

class _FakeWordInfo {
  const _FakeWordInfo(this.word, this.startColumn, this.endColumn);

  final String word;
  final int startColumn;
  final int endColumn;

  bool get isEmpty => word.isEmpty;
}

class _FakeCancellationToken {
  const _FakeCancellationToken(this.isCancellationRequested);

  final bool isCancellationRequested;

  static const _FakeCancellationToken none = _FakeCancellationToken(false);
}

/// Headless carrier for `createTextModel('he', undefined, undefined, uri)`.
class _FakeTextModel implements _Disposable {
  _FakeTextModel(this.value, this.uri);

  final String value;
  final _FakeUri uri;
  bool disposed = false;

  _FakeWordInfo getWordAtPosition(_FakePosition position) {
    if (position.lineNumber == 1 &&
        position.column >= 1 &&
        position.column <= 3) {
      return const _FakeWordInfo('he', 1, 3);
    }
    return const _FakeWordInfo('', 1, 1);
  }

  _FakeWordInfo getWordUntilPosition(_FakePosition position) {
    if (position.lineNumber != 1) {
      return _FakeWordInfo('', position.column, position.column);
    }
    if (position.column >= 3) return const _FakeWordInfo('he', 1, 3);
    if (position.column == 2) return const _FakeWordInfo('h', 1, 2);
    return const _FakeWordInfo('', 1, 1);
  }

  String getValueInRange(_FakeRange range) => value.substring(
        range.startColumn - 1,
        range.endColumn - 1,
      );

  @override
  void dispose() {
    disposed = true;
    _env.disposedModels++;
  }
}

class _FakeCompletionItem {
  const _FakeCompletionItem(
    this.insertText,
    this.label,
    this.range,
    this.kind,
  );

  final String insertText;
  final String label;
  final _FakeRange range;
  final int kind;
}

class _FakeCompletionList {
  const _FakeCompletionList(this.suggestions);

  final List<_FakeCompletionItem> suggestions;
}

/// 1:1: the anonymous `CompletionItemProvider` registered in `setup`.
class _FakeCompletionItemProvider {
  final String debugDisplayName = 'test';
  final List<String>? triggerCharacters = null;

  _FakeCompletionList provideCompletionItems(
    _FakeTextModel model,
    _FakePosition position,
    Map<String, Object?> context,
    _FakeCancellationToken token,
  ) {
    final _FakeWordInfo word = model.getWordUntilPosition(position);
    final _FakeRange range = _FakeRange(
      position.lineNumber,
      word.startColumn,
      position.lineNumber,
      word.endColumn,
    );

    final List<_FakeCompletionItem> suggestions = <_FakeCompletionItem>[];
    suggestions.add(_FakeCompletionItem(
        'hello', 'hello', range, _completionItemKindClass));
    suggestions.add(
        _FakeCompletionItem('hell', 'hell', range, _completionItemKindClass));
    suggestions.add(_FakeCompletionItem(
        'hey', 'hey', range, _completionItemKindSnippet));
    return _FakeCompletionList(suggestions);
  }
}

class _FakeInlineCompletionItem {
  const _FakeInlineCompletionItem(
    this.insertText,
    this.label,
    this.kind,
    this.range,
  );

  final String insertText;
  final String label;
  final int kind;
  final _FakeRange range;
}

class _FakeInlineCompletionResults {
  const _FakeInlineCompletionResults(this.items);

  final List<_FakeInlineCompletionItem> items;
}

const int _completionItemKindClass = 5;
const int _completionItemKindSnippet = 28;
const int _inlineCompletionTriggerKindExplicit = 1;

class _FakeEnv {
  final Map<String, Object?> editorOptions = <String, Object?>{};
  _FakeCompletionItemProvider? provider;
  final List<Map<String, Object?>> registeredProviders =
      <Map<String, Object?>>[];
  int disposableAdds = 0;
  final List<Object?> disposedResults = <Object?>[];
  int disposedModels = 0;
  int disposedEditors = 0;
}

_FakeEnv _env = _FakeEnv();

void _resetFakeEnv() {
  _env = _FakeEnv();
}

/// 1:1 guard order of `SuggestInlineCompletions.provideInlineCompletions`.
class _FakeSuggestInlineCompletions implements _Disposable {
  _FakeSuggestInlineCompletions(this.insta);

  final _FakeInstantiationService insta;
  bool disposed = false;

  Future<_FakeInlineCompletionResults?> provideInlineCompletions(
    _FakeTextModel model,
    _FakePosition position,
    Map<String, Object?> context,
    _FakeCancellationToken token,
  ) async {
    if (context['selectedSuggestionInfo'] != null) return null;

    _FakeWordInfo wordInfo = model.getWordAtPosition(position);
    if (wordInfo.isEmpty) {
      wordInfo = model.getWordUntilPosition(position);
    }
    if (wordInfo.isEmpty) return null;
    if (wordInfo.endColumn != position.column) return null;

    final _FakeCompletionItemProvider? provider = _env.provider;
    if (provider == null) return null;
    final _FakeCompletionList completions = provider.provideCompletionItems(
      model,
      position,
      context,
      token,
    );

    final Object? suggest = _env.editorOptions['suggest'];
    final bool showSnippets = suggest is Map<String, Object?>
        ? suggest['showSnippets'] != false
        : true;
    final List<_FakeInlineCompletionItem> items = completions.suggestions
        .where((_FakeCompletionItem s) =>
            showSnippets || s.kind != _completionItemKindSnippet)
        .map((_FakeCompletionItem s) => _FakeInlineCompletionItem(
              s.insertText,
              s.label,
              s.kind,
              s.range,
            ))
        .toList();
    return _FakeInlineCompletionResults(items);
  }

  void disposeInlineCompletions(_FakeInlineCompletionResults? result) {
    _env.disposedResults.add(result);
  }

  @override
  void dispose() {
    disposed = true;
  }
}

class _FakeSuggestMemoryService {
  int select() => 0;
}

class _FakeCompletionProviderRegistry {
  _Disposable register(
    Map<String, Object?> selector,
    _FakeCompletionItemProvider provider,
  ) {
    _env.registeredProviders.add(selector);
    _env.provider = provider;
    return _FakeDisposable(() {});
  }
}

class _FakeLanguageFeaturesService {
  final _FakeCompletionProviderRegistry completionProvider =
      _FakeCompletionProviderRegistry();
}

class _FakeAccessor {
  Object? get(Object? service) {
    if (identical(service, _iLanguageFeaturesService)) {
      return _FakeLanguageFeaturesService();
    }
    if (identical(service, _iSuggestMemoryService)) {
      return _FakeSuggestMemoryService();
    }
    return null;
  }
}

class _ServiceCollection {
  const _ServiceCollection(this.entries);

  final List<Object?> entries;
}

class _FakeInstantiationService {
  void invokeFunction(void Function(_FakeAccessor) fn) =>
      fn(_FakeAccessor());

  _FakeSuggestInlineCompletions createInstance(
    _FakeSuggestInlineCompletions Function(_FakeInstantiationService) factory,
  ) =>
      factory(this);
}

_FakeInstantiationService createCodeEditorServices(
  _FakeDisposableStore store,
  _ServiceCollection services,
) =>
    _FakeInstantiationService();

_FakeTextModel createTextModel(
  String value,
  Object? languageId,
  Object? uri,
  _FakeUri actualUri,
) =>
    _FakeTextModel(value, actualUri);

void _mergeOptions(Map<String, Object?> target, Map<String, Object?> source) {
  for (final MapEntry<String, Object?> entry in source.entries) {
    final Object? value = entry.value;
    if (value is Map<String, Object?>) {
      final Object? old = target[entry.key];
      final Map<String, Object?> nested =
          old is Map<String, Object?> ? old : <String, Object?>{};
      _mergeOptions(nested, value);
      target[entry.key] = nested;
    } else {
      target[entry.key] = value;
    }
  }
}

class _FakeEditor implements _Disposable {
  _FakeEditor(this.insta, this.model);

  final _FakeInstantiationService insta;
  final _FakeTextModel model;

  _FakeTextModel getModel() => model;

  void updateOptions(Map<String, Object?> options) =>
      _mergeOptions(_env.editorOptions, options);

  Object? getOption(String name) => _env.editorOptions[name];

  @override
  void dispose() {
    _env.disposedEditors++;
  }
}

_FakeEditor instantiateTestCodeEditor(
  _FakeInstantiationService insta,
  _FakeTextModel model,
) =>
    _FakeEditor(insta, model);

// ---------------------------------------------------------------------------
// suite('Suggest Inline Completions', ...)
// ---------------------------------------------------------------------------
const Object _iLanguageFeaturesService = Object();
const Object _iSuggestMemoryService = Object();

final _FakeDisposableStore _disposables = _FakeDisposableStore();
final _ServiceCollection _services = _ServiceCollection(<Object?>[
  <Object?>[_iSuggestMemoryService, _FakeSuggestMemoryService()],
]);

late _FakeInstantiationService _insta;
late _FakeTextModel _model;
late _FakeEditor _editor;

void _setup() {
  _resetFakeEnv();
  _insta = createCodeEditorServices(_disposables, _services);
  _model = createTextModel(
    'he',
    null,
    null,
    _FakeUri.from(<String, Object?>{'scheme': 'foo', 'path': 'foo.bar'}),
  );
  _editor = instantiateTestCodeEditor(_insta, _model);
  _editor.updateOptions(<String, Object?>{
    'quickSuggestions': <String, Object?>{
      'comments': 'inline',
      'strings': 'inline',
      'other': 'inline',
    },
  });

  _insta.invokeFunction((_FakeAccessor accessor) {
    final _FakeLanguageFeaturesService features =
        accessor.get(_iLanguageFeaturesService) as _FakeLanguageFeaturesService;
    _disposables.add(features.completionProvider.register(
      <String, Object?>{'pattern': '*.bar', 'scheme': 'foo'},
      _FakeCompletionItemProvider(),
    ));
  });
}

void _teardown() {
  _disposables.clear();
  _model.dispose();
  _editor.dispose();
}

final Map<String, Object?> _context = <String, Object?>{
  'triggerKind': _inlineCompletionTriggerKindExplicit,
  'selectedSuggestionInfo': null,
  'includeInlineCompletions': true,
  'includeInlineEdits': false,
  'requestUuid': '11111111-2222-4333-8444-555555555555',
  'requestIssuedDateTime': 0,
  'earliestShownDateTime': 0,
};

Future<void> aggressiveInlineCompletionsWhenTypingWithinLine146948() async {
  final _Asserts asserts = _Asserts();
  final _FakeSuggestInlineCompletions completions =
      _disposables.add(_insta.createInstance(_FakeSuggestInlineCompletions.new));

  {
    // (1,3), end of word -> suggestions
    final _FakeInlineCompletionResults? result =
        await completions.provideInlineCompletions(
      _model,
      const _FakePosition(1, 3),
      _context,
      _FakeCancellationToken.none,
    );
    asserts.strictEqual(result?.items.length, 3);
    completions.disposeInlineCompletions(result);
  }
  {
    // (1,2), middle of word -> NO suggestions
    final _FakeInlineCompletionResults? result =
        await completions.provideInlineCompletions(
      _model,
      const _FakePosition(1, 2),
      _context,
      _FakeCancellationToken.none,
    );
    asserts.ok(result == null);
  }

  _record(
    'Aggressive inline completions when typing within line #146948',
    asserts,
  );
}

Future<void>
    snippetsShowInInlineSuggestionsEvenThoughTheyAreTurnedOff175190() async {
  final _Asserts asserts = _Asserts();
  final _FakeSuggestInlineCompletions completions =
      _disposables.add(_insta.createInstance(_FakeSuggestInlineCompletions.new));

  {
    // unfiltered
    final _FakeInlineCompletionResults? result =
        await completions.provideInlineCompletions(
      _model,
      const _FakePosition(1, 3),
      _context,
      _FakeCancellationToken.none,
    );
    asserts.strictEqual(result?.items.length, 3);
    completions.disposeInlineCompletions(result);
  }

  {
    // filtered
    _editor.updateOptions(<String, Object?>{
      'suggest': <String, Object?>{'showSnippets': false},
    });
    final _FakeInlineCompletionResults? result =
        await completions.provideInlineCompletions(
      _model,
      const _FakePosition(1, 3),
      _context,
      _FakeCancellationToken.none,
    );
    asserts.strictEqual(result?.items.length, 2);
    completions.disposeInlineCompletions(result);
  }

  _record(
    'Snippets show in inline suggestions even though they are turned off #175190',
    asserts,
  );
}

Future<void> runAll() async {
  suggestInlineCompletionsTestRecords.clear();

  _setup();
  await aggressiveInlineCompletionsWhenTypingWithinLine146948();
  _teardown();

  _setup();
  await snippetsShowInInlineSuggestionsEvenThoughTheyAreTurnedOff175190();
  _teardown();
}
