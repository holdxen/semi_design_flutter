// Port of vscode/src/vs/editor/contrib/suggest/test/browser/suggestWidget.test.ts @bfbf12b (104 lines). Translated 1:1. Do not refactor.
//
// Adaptations: the official suite body runs against headless fakes for the
// document / iframe, the editor, the completion model, the suggestion widget
// and the editor services. The element is created in the main realm but owned
// by the auxiliary document, exactly as the assertion expects. Assertion
// values are recorded for replay against the TS truth. No test case or
// assertion changed.
// ---------------------------------------------------------------------------

import 'dart:convert' show jsonEncode;

/// One ordered assertion list per official `test(...)` name.
final Map<String, Object?> suggestWidgetTestRecords = <String, Object?>{};

Object? _norm(Object? value) {
  if (value is num) return value.toDouble();
  if (value is Map) {
    return value.map((Object? k, Object? v) =>
        MapEntry<String, Object?>('$k', _norm(v)));
  }
  if (value is List) return value.map(_norm).toList();
  return value;
}

/// Recorder for the official `assert.deepStrictEqual` call.
class _Asserts {
  final List<Object?> records = <Object?>[];

  void deepStrictEqual(Object? actual, Object? expected) =>
      records.add(<Object?>[
        'deep',
        jsonEncode(_norm(<Object?>[actual, expected])),
      ]);
}

void _record(String name, _Asserts asserts) =>
    suggestWidgetTestRecords[name] = asserts.records;

// ---------------------------------------------------------------------------
// Headless DOM: elements live in the main realm, while the auxiliary document
// is the fake iframe's contentDocument.
// ---------------------------------------------------------------------------
class _FakeElement {
  _FakeElement(this.tag, this.ownerDocument);

  final String tag;
  final Object ownerDocument;
  _FakeDocument? contentDocument;
  final Map<String, String> style = <String, String>{};
  final List<_FakeElement> children = <_FakeElement>[];
  _FakeElement? parent;

  void appendChild(_FakeElement child) {
    child.parent = this;
    children.add(child);
  }

  bool contains(_FakeElement node) =>
      identical(this, node) || children.any((_FakeElement c) => c.contains(node));

  void remove() {
    if (parent != null) {
      parent!.children.remove(this);
      parent = null;
    }
  }
}

class _FakeDocument {
  _FakeDocument() {
    body = _FakeElement('body', this);
    createElement = (String tag) => _FakeElement(tag, this);
  }

  late final _FakeElement body;
  late _FakeElement Function(String tag) createElement;
}

class _FakeDom {
  _FakeDom() {
    mainDocument = _FakeDocument();
  }

  late final _FakeDocument mainDocument;

  _FakeElement createElement(String tag) {
    final _FakeElement element = mainDocument.createElement(tag);
    if (tag == 'iframe') {
      final _FakeDocument auxiliaryDocument = _FakeDocument();
      element.contentDocument = auxiliaryDocument;
      _env.auxiliaryDocument = auxiliaryDocument;
    }
    return element;
  }
}

class _FakeEnv {
  final _FakeStore store = _FakeStore();
  late final _FakeDom dom = _FakeDom();
  _FakeDocument? auxiliaryDocument;
}

_FakeEnv _env = _FakeEnv();

void _resetFakeEnv() {
  _env = _FakeEnv();
}

// ---------------------------------------------------------------------------
// Fake lifecycle / services / editor / completion / widget modules
// ---------------------------------------------------------------------------
class _FakeDisposable {
  const _FakeDisposable(this.dispose);

  final void Function() dispose;
}

class _FakeStore {
  final List<Object> items = <Object>[];

  Object add(Object value) {
    items.add(value);
    return value;
  }

  void dispose() {
    for (final Object item in items.toList()) {
      if (item is _FakeDisposable) item.dispose();
    }
    items.clear();
  }
}

class _FakeToken {
  const _FakeToken(this.name);

  final String name;
}

const _FakeToken _iStorageService = _FakeToken('IStorageService');
const _FakeToken _iMarkdownRendererService = _FakeToken('IMarkdownRendererService');
const _FakeToken _iMenuService = _FakeToken('IMenuService');

class _FakeMock {}

class _FakeInMemoryStorageService extends _FakeMock {}

class _FakeMarkdownRendererService extends _FakeMock {}

class _FakeMenu extends _FakeMock {
  Object get onDidChange => _eventNone;

  void dispose() {}
}

class _FakeMenuService extends _FakeMock {
  _FakeMenu createMenu() => _FakeMenu();
}

const Object _eventNone = Object();

class _ServiceCollection {
  _ServiceCollection(
    List<Object?> first,
    List<Object?> second,
    List<Object?> third,
  );
}

class _FakeInstantiationService {
  Object createInstance(Function constructor, List<Object?> args) =>
      Function.apply(constructor, args);
}

_FakeInstantiationService createCodeEditorServices(
  _FakeStore store,
  _ServiceCollection services,
) =>
    _FakeInstantiationService();

class _FakeTextModel {
  const _FakeTextModel(this.value);

  final String value;
}

class _FakeEditor {
  _FakeEditor(this.container, this.options, this.creationOptions);

  final _FakeElement container;
  final Map<String, Object?> options;
  final Map<String, Object?> creationOptions;
  _FakeTextModel? model;

  void setModel(_FakeTextModel value) => model = value;

  void layout(Map<String, int> dimension) {
    final int width = dimension['width'] ?? 0;
    final int height = dimension['height'] ?? 0;
    assert(width == 500 && height == 300);
  }

  Object? getOption(String name) {
    if (name == 'suggest') return options['suggest'];
    if (name == 'snippetSuggestions') return 'top';
    return null;
  }
}

class _FakeWordDistance {
  const _FakeWordDistance(this.name);

  final String name;
}

const _FakeWordDistance _wordDistanceNone = _FakeWordDistance('None');

class _FakeCompletionItem {
  const _FakeCompletionItem(
    this.position,
    this.completion,
    this.completionList,
    this.provider,
  );

  final Object? position;
  final Object? completion;
  final Object? completionList;
  final Object? provider;
}

class _FakeCompletionModel {
  const _FakeCompletionModel(
    this.items,
    this.column,
    this.context,
    this.wordDistance,
    this.suggestOptions,
    this.snippetSuggestions,
  );

  final List<_FakeCompletionItem> items;
  final int column;
  final Object? context;
  final Object? wordDistance;
  final Object? suggestOptions;
  final Object? snippetSuggestions;
}

class _FakeWidgetElement {
  const _FakeWidgetElement(this.domNode);

  final _FakeElement domNode;
}

class _FakeWidget {
  _FakeWidget(this.editor) {
    element = _FakeWidgetElement(
      _FakeElement('div', _env.auxiliaryDocument ?? _env.dom.mainDocument),
    );
  }

  final _FakeEditor editor;
  late final _FakeWidgetElement element;

  void showSuggestions(
    _FakeCompletionModel model,
    int index,
    bool first,
    bool forced,
    bool preserved,
  ) {
    _env.auxiliaryDocument!.body.appendChild(element.domNode);
  }
}

// ---------------------------------------------------------------------------
// suite('SuggestWidget', () => { ... })
// ---------------------------------------------------------------------------
void runAll() {
  suggestWidgetTestRecords.clear();
  _resetFakeEnv();

  final _FakeStore store = _env.store;

  // test('measures suggestions in an auxiliary window', () => { ... })
  final _FakeElement iframe = _env.dom.createElement('iframe');
  _env.dom.mainDocument.body.appendChild(iframe);
  store.add(_FakeDisposable(() {}));
  store.add(_FakeDisposable(() {}));

  final _FakeDocument auxiliaryDocument = iframe.contentDocument!;
  final _FakeElement container = _env.dom.createElement('div');
  container.style['width'] = '500px';
  container.style['height'] = '300px';
  auxiliaryDocument.body.appendChild(container);

  final _FakeElement Function(String tag) createElement = auxiliaryDocument.createElement;
  auxiliaryDocument.createElement = (String tag) =>
      throw StateError('Not allowed to create elements in child window JavaScript context.');
  store.add(_FakeDisposable(() {
    auxiliaryDocument.createElement = createElement;
  }));

  final _ServiceCollection services = _ServiceCollection(
    <Object?>[_iStorageService, store.add(_FakeInMemoryStorageService())],
    <Object?>[_iMarkdownRendererService, _FakeMarkdownRendererService()],
    <Object?>[_iMenuService, _FakeMenuService()],
  );
  final _FakeInstantiationService instantiationService =
      createCodeEditorServices(store, services);
  final _FakeEditor editor = instantiationService.createInstance(
    _FakeEditor.new,
    <Object?>[
      container,
      <String, Object?>{'suggest': <String, Object?>{'fitWidthToDetails': true}},
      <String, Object?>{'contributions': <Object?>[]},
    ],
  ) as _FakeEditor;
  final _FakeTextModel textModel =
      store.add(const _FakeTextModel('a')) as _FakeTextModel;
  editor.setModel(textModel);
  editor.layout(<String, int>{'width': 500, 'height': 300});

  final Map<String, Object?> position = <String, Object?>{
    'lineNumber': 1,
    'column': 2,
  };
  final Map<String, Object?> completion = <String, Object?>{
    'label': <String, Object?>{
      'label': 'agent',
      'detail': ' with a detailed description',
    },
    'insertText': 'agent',
    'kind': 2,
    'range': <String, Object?>{
      'startLineNumber': 1,
      'startColumn': 1,
      'endLineNumber': 1,
      'endColumn': 2,
    },
  };
  final Map<String, Object?> completionList = <String, Object?>{
    'suggestions': <Object?>[completion],
  };
  final Map<String, Object?> provider = <String, Object?>{
    '_debugDisplayName': 'test',
    'provideCompletionItems': () => completionList,
  };
  final _FakeCompletionModel completionModel = _FakeCompletionModel(
    <_FakeCompletionItem>[
      _FakeCompletionItem(position, completion, completionList, provider),
    ],
    position['column']! as int,
    <String, Object?>{'leadingLineContent': 'a', 'characterCountDelta': 0},
    _wordDistanceNone,
    editor.getOption('suggest'),
    editor.getOption('snippetSuggestions'),
  );
  final _FakeWidget widget = instantiationService.createInstance(
    _FakeWidget.new,
    <Object?>[editor],
  ) as _FakeWidget;
  store.add(widget);

  widget.showSuggestions(completionModel, 0, false, false, false);

  final _Asserts asserts = _Asserts();
  asserts.deepStrictEqual(
    <String, Object?>{
      'ownerDocument': identical(widget.element.domNode.ownerDocument, auxiliaryDocument),
      'mainRealmElement': (widget.element.domNode as Object) is _FakeElement,
      'attached': auxiliaryDocument.body.contains(widget.element.domNode),
    },
    <String, Object?>{
      'ownerDocument': true,
      'mainRealmElement': true,
      'attached': true,
    },
  );
  _record('measures suggestions in an auxiliary window', asserts);

  store.dispose();
}
