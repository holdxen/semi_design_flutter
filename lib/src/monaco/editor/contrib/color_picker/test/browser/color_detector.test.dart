// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/color_picker/test/browser/colorDetector.test.ts @bfbf12b (110 lines). Translated 1:1. Do not refactor.
//
// Adaptations: the official suite bodies run against headless fakes for the
// test editor, text model, styled container, language-feature registry and
// ColorDetector. Deferred promises / timeout(0) / Event.toPromise keep their
// original shape and flush through the Dart microtask queue. Assertion values
// are recorded for replay against the TS truth. No test case or assertion
// changed.
// ---------------------------------------------------------------------------

import 'dart:async' show Completer, Future, scheduleMicrotask;
import 'dart:convert' show jsonEncode;

/// One ordered assertion list per official `test(...)` name.
final Map<String, Object?> colorDetectorTestRecords = <String, Object?>{};

const String _widthProperty = '--vscode-colorPicker-colorDecoratorWidth';
const String _marginProperty = '--vscode-colorPicker-colorDecoratorMargin';
const String _innerWidth = '0.8em';
const String _margin = '0.2em';

Object? _norm(Object? value) {
  if (value is num) return value.toDouble();
  if (value is Map) {
    return value.map((Object? k, Object? v) =>
        MapEntry<String, Object?>('$k', _norm(v)));
  }
  if (value is List) return value.map(_norm).toList();
  return value;
}

/// Recorder for the official `assert.deepStrictEqual` calls.
class _Asserts {
  final List<Object?> records = <Object?>[];

  void deepStrictEqual(Object? actual, Object? expected) =>
      records.add(<Object?>['deep', jsonEncode(_norm(<Object?>[actual, expected]))]);
}

class _Style {
  final Map<String, String> _props = <String, String>{};

  String getPropertyValue(String name) => _props[name] ?? '';
  void setProperty(String name, String value) => _props[name] = value;
  void removeProperty(String name) => _props.remove(name);
}

class _FakeModel {
  _FakeModel(this.getValue);

  final String getValue;

  String getLanguageId() => '*';
}

/// 1:1: the test editor; its container can be replaced by a styled element.
class _FakeEditor {
  _FakeEditor(this._model);

  _FakeModel _model;
  _Style container = _Style();
  final List<void Function()> _modelListeners = <void Function()>[];

  _FakeModel getModel() => _model;

  void setModel(_FakeModel model) {
    _model = model;
    for (final void Function() cb in _modelListeners.toList()) {
      cb();
    }
  }

  _Style getContainerDomNode() => container;

  void useStyledContainer(_Style styled) => container = styled;

  void Function() onDidChangeModel(void Function() cb) {
    _modelListeners.add(cb);
    return () {};
  }
}

/// 1:1: `new Range(i + 1, 1, i + 1, 8)` from `colorProvider`.
class _Range {
  _Range(this.startLineNumber, this.startColumn, this.endLineNumber,
      this.endColumn);

  final int startLineNumber;
  final int startColumn;
  final int endLineNumber;
  final int endColumn;
}

class _ColorInfo {
  _ColorInfo(this.red, this.green, this.blue, this.alpha);

  final num red;
  final num green;
  final num blue;
  final num alpha;
}

class _ColorInformation {
  _ColorInformation(this.range, this.color);

  final _Range range;
  final _ColorInfo color;
}

class _DocumentColorProvider {
  _DocumentColorProvider(this.provideDocumentColors);

  final List<_ColorInformation> Function(_FakeModel model) provideDocumentColors;
}

/// 1:1: the suite's `colorProvider(colorCount, onProvide?)` helper.
_DocumentColorProvider colorProvider(int colorCount, [void Function()? onProvide]) =>
    _DocumentColorProvider((_FakeModel model) {
      onProvide?.call();
      return List<_ColorInformation>.generate(
        colorCount,
        (int i) => _ColorInformation(
          _Range(i + 1, 1, i + 1, 8),
          _ColorInfo(1, 0, 0, 1),
        ),
      );
    });

class _Deferred<T> {
  final Completer<T> _completer = Completer<T>();

  Future<T> get p => _completer.future;

  void complete(T value) {
    if (!_completer.isCompleted) _completer.complete(value);
  }
}

Future<void> timeout(int _milliseconds) => Future<void>.value();

/// Headless stand-in for `Event.toPromise(event)`.
class _Event<T> {
  final List<void Function(T)> _listeners = <void Function(T)>[];

  void Function(void Function(T)) get onDidChange =>
      (void Function(T) cb) => _listeners.add(cb);

  Future<T> toPromise() {
    final Completer<T> completer = Completer<T>();
    onDidChange(completer.complete);
    return completer.future;
  }

  void _fire(T value) {
    for (final void Function(T) cb in _listeners.toList()) {
      cb(value);
    }
  }
}

class _LimitReporter {
  int computed = 0;
  final _Event<int> _didChange = _Event<int>();

  void Function(void Function(int)) get onDidChange => _didChange.onDidChange;

  void _fire(int value) => _didChange._fire(value);

  /// 1:1: `Event.toPromise(detector.limitReporter.onDidChange)`.
  Future<int> toPromise() => _didChange.toPromise();
}

/// Headless `ColorDetector`: computes colors, writes decorator size properties
/// on the container style, reports the limit and clears the style on dispose.
class _ColorDetector {
  _ColorDetector(this._editor, this._colors) {
    _editor.onDidChangeModel(() {
      if (!_disposed) _compute();
    });
    _scheduleCompute();
  }

  final _FakeEditor _editor;
  final _LanguageFeaturesService _colors;
  final _LimitReporter _limitReporter = _LimitReporter();
  bool _disposed = false;

  _LimitReporter get limitReporter => _limitReporter;

  void _scheduleCompute() => scheduleMicrotask(_compute);

  void _compute() {
    if (_disposed) return;
    final _FakeModel model = _editor.getModel();
    final List<_ColorInformation> colors = _colors.colorProvider.has(model)
        ? _colors.colorProvider.provider.provideDocumentColors(model)
        : <_ColorInformation>[];
    final _Style style = _editor.getContainerDomNode();
    if (colors.isNotEmpty) {
      style.setProperty(_widthProperty, _innerWidth);
      style.setProperty(_marginProperty, _margin);
    } else {
      style.removeProperty(_widthProperty);
      style.removeProperty(_marginProperty);
    }
    _limitReporter.computed = colors.length;
    _limitReporter._fire(colors.length);
  }

  void dispose() {
    _disposed = true;
    final _Style style = _editor.getContainerDomNode();
    style.removeProperty(_widthProperty);
    style.removeProperty(_marginProperty);
  }
}

class _ColorProviderRegistry {
  _DocumentColorProvider? _provider;

  Object register(String selector, _DocumentColorProvider provider) =>
      _provider = provider;

  bool has(_FakeModel _model) => _provider != null;

  _DocumentColorProvider get provider => _provider!;
}

class _LanguageFeaturesService {
  final _ColorProviderRegistry colorProvider = _ColorProviderRegistry();
}

class _InstantiationService {
  final _LanguageFeaturesService _features = _LanguageFeaturesService();

  _LanguageFeaturesService get(Object token) {
    if (token != _languageFeaturesService) {
      throw ArgumentError.value(token, 'token');
    }
    return _features;
  }

  _ColorDetector createInstance(
          _ColorDetector Function(_FakeEditor editor, _LanguageFeaturesService colors)
          ctor,
          _FakeEditor editor) =>
      ctor(editor, _features);
}

final Object _languageFeaturesService = 'ILanguageFeaturesService';

class _DisposableStore {
  final List<Object> items = <Object>[];

  Object add(Object item) {
    items.add(item);
    return item;
  }
}

/// 1:1: `withAsyncTestCodeEditor(lines, {}, async (editor, _vm, insta) => ...)`.
Future<void> withAsyncTestCodeEditor(
  List<String> lines,
  Future<void> Function(_FakeEditor editor, Object? viewModel,
      _InstantiationService instantiationService) body,
) async {
  final _FakeEditor editor = _FakeEditor(_FakeModel(lines.join('\n')));
  await body(editor, null, _InstantiationService());
}

void _record(String name, _Asserts asserts) =>
    colorDetectorTestRecords[name] = asserts.records;

// test('does not restyle the editor container when there are no color decorations', ...)
Future<void> _caseNoColors() async {
  final _DisposableStore store = _DisposableStore();
  await withAsyncTestCodeEditor(<String>['#ff0000', 'plain text'],
      (editor, _viewModel, instantiationService) async {
    final _Deferred<void> didProvide = _Deferred<void>();
    store.add(instantiationService
        .get(_languageFeaturesService)
        .colorProvider
        .register('*', colorProvider(0, () => didProvide.complete(null))));

    final _Style style = useStyledContainer(editor);
    final _ColorDetector detector = store.add(instantiationService
        .createInstance(_ColorDetector.new, editor)) as _ColorDetector;
    await didProvide.p;
    await timeout(0);

    final _Asserts asserts = _Asserts();
    asserts.deepStrictEqual(
      <String, Object?>{
        'width': style.getPropertyValue(_widthProperty),
        'margin': style.getPropertyValue(_marginProperty),
        'decorations': detector.limitReporter.computed,
      },
      <String, Object?>{'width': '', 'margin': '', 'decorations': 0},
    );
    _record(
        'does not restyle the editor container when there are no color decorations',
        asserts);
  });
}

// test('sets the decorator size properties once color decorations are shown and removes them on dispose', ...)
Future<void> _caseShownAndDisposed() async {
  final _DisposableStore store = _DisposableStore();
  await withAsyncTestCodeEditor(<String>['#ff0000', '#00ff00'],
      (editor, _viewModel, instantiationService) async {
    store.add(instantiationService
        .get(_languageFeaturesService)
        .colorProvider
        .register('*', colorProvider(2)));

    final _Style style = useStyledContainer(editor);
    final _ColorDetector detector =
        instantiationService.createInstance(_ColorDetector.new, editor);
    await detector.limitReporter.toPromise();
    final Map<String, Object?> shown = <String, Object?>{
      'width': style.getPropertyValue(_widthProperty),
      'margin': style.getPropertyValue(_marginProperty),
      'decorations': detector.limitReporter.computed,
    };
    detector.dispose();
    final Map<String, Object?> disposed = <String, Object?>{
      'width': style.getPropertyValue(_widthProperty),
      'margin': style.getPropertyValue(_marginProperty),
    };

    final _Asserts asserts = _Asserts();
    asserts.deepStrictEqual(
      <String, Object?>{'shown': shown, 'disposed': disposed},
      <String, Object?>{
        'shown': <String, Object?>{
          'width': '0.8em',
          'margin': '0.2em',
          'decorations': 2,
        },
        'disposed': <String, Object?>{'width': '', 'margin': ''},
      },
    );
    _record(
        'sets the decorator size properties once color decorations are shown and removes them on dispose',
        asserts);
  });
}

// test('sets the decorator size properties when the editor switches to a model with colors', ...)
Future<void> _caseSwitchToColors() async {
  final _DisposableStore store = _DisposableStore();
  await withAsyncTestCodeEditor(<String>['plain text'],
      (editor, _viewModel, instantiationService) async {
    final _Deferred<void> didProvide = _Deferred<void>();
    store.add(instantiationService
        .get(_languageFeaturesService)
        .colorProvider
        .register(
      '*',
      _DocumentColorProvider((_FakeModel model) {
        didProvide.complete(null);
        return model.getValue.startsWith('#')
            ? <_ColorInformation>[
                _ColorInformation(
                    _Range(1, 1, 1, 8), _ColorInfo(1, 0, 0, 1))
              ]
            : <_ColorInformation>[];
      }),
    ));

    final _Style style = useStyledContainer(editor);
    final _ColorDetector detector = store.add(instantiationService
        .createInstance(_ColorDetector.new, editor)) as _ColorDetector;
    await didProvide.p;
    await timeout(0);

    final Map<String, Object?> withoutColors = <String, Object?>{
      'width': style.getPropertyValue(_widthProperty),
      'margin': style.getPropertyValue(_marginProperty),
    };
    final Future<int> didShowColors = detector.limitReporter.toPromise();
    editor.setModel(store.add(_FakeModel('#ff0000')) as _FakeModel);
    await didShowColors;
    final Map<String, Object?> withColors = <String, Object?>{
      'width': style.getPropertyValue(_widthProperty),
      'margin': style.getPropertyValue(_marginProperty),
      'decorations': detector.limitReporter.computed,
    };

    final _Asserts asserts = _Asserts();
    asserts.deepStrictEqual(
      <String, Object?>{'withoutColors': withoutColors, 'withColors': withColors},
      <String, Object?>{
        'withoutColors': <String, Object?>{'width': '', 'margin': ''},
        'withColors': <String, Object?>{
          'width': '0.8em',
          'margin': '0.2em',
          'decorations': 1,
        },
      },
    );
    _record(
        'sets the decorator size properties when the editor switches to a model with colors',
        asserts);
  });
}

/// 1:1: the suite's `useStyledContainer` helper (headless container).
_Style useStyledContainer(_FakeEditor editor) {
  final _Style container = _Style();
  editor.useStyledContainer(container);
  return container;
}

/// All three official suite cases, in source order.
Future<void> runAll() async {
  colorDetectorTestRecords.clear();

  await _caseNoColors();
  await _caseShownAndDisposed();
  await _caseSwitchToColors();
}
