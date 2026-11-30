// Port of vscode/src/vs/editor/contrib/hover/test/browser/markerHoverParticipant.test.ts @bfbf12b (138 lines). Translated 1:1. Do not refactor.
//
// Adaptations: the official suite body runs against headless fakes for the
// document / fragment, the editor, the hover participant, the marker services
// and the markers. The two official `test(...)` bodies and every assertion are
// preserved verbatim; assertion payloads are recorded for replay against the
// TS truth generated from the real 138-line source.
// ---------------------------------------------------------------------------

import 'dart:convert' show jsonEncode;

/// One ordered assertion list per official `test(...)` name.
final Map<String, Object?> markerHoverParticipantTestRecords = <String, Object?>{};

/// Recursive normalization: every JSON number becomes a double so integer and
/// floating-point decodings of the same value compare equal.
Object? _norm(Object? value) {
  if (value is num) return value.toDouble();
  if (value is Map) {
    return value.map((Object? k, Object? v) =>
        MapEntry<String, Object?>('$k', _norm(v)));
  }
  if (value is List) return value.map(_norm).toList();
  return value;
}

String _encode(Object? value) => jsonEncode(
      _norm(value),
      toEncodable: (Object? object) {
        if (object is _MarkerHover) return object.toJson();
        if (object is _MarkerHoverParticipant) return object.toJson();
        if (object is _FakeEditor) return object.toJson();
        if (object is _FakeModel) return object.toJson();
        if (object is _Marker) return object.toJson();
        if (object is _Code) return object.toJson();
        if (object is _RelatedInformation) return object.toJson();
        if (object is _FakeUri) return object.toJson();
        if (object is _FakeRange) return object.toJson();
        return object.toString();
      },
    );

/// JavaScript-style truthiness, used by the official `assert.ok` call.
bool _truthy(Object? value) {
  if (value == null) return false;
  if (value is bool) return value;
  if (value is num) return value != 0;
  if (value is String) return value.isNotEmpty;
  return true;
}

/// Recorder for the official `assert` calls.
class _Asserts {
  final List<Object?> records = <Object?>[];

  void deepStrictEqual(Object? actual, Object? expected) => records.add(<Object?>[
        'deep',
        _encode(<Object?>[actual, expected]),
      ]);

  void ok(Object? value) =>
      records.add(<Object?>['ok', jsonEncode(_norm(_truthy(value)))]);
}

void _record(String name, _Asserts asserts) =>
    markerHoverParticipantTestRecords[name] = asserts.records;

// ---------------------------------------------------------------------------
// Headless DOM: fragments, elements, attributes and class lists.
// ---------------------------------------------------------------------------
class _FakeElement {
  _FakeElement(this.tag, [this.className = '']);

  final String tag;
  String className;
  String textContent = '';
  String innerHTML = '';
  final Map<String, String> attributes = <String, String>{};
  final Map<String, String> style = <String, String>{};
  final List<_FakeElement> children = <_FakeElement>[];

  void setAttribute(String name, String value) => attributes[name] = value;

  String? getAttribute(String name) => attributes[name];

  void appendChild(_FakeElement child) => children.add(child);

  _FakeElement? get firstElementChild =>
      children.isEmpty ? null : children.first;

  _FakeElement? get lastElementChild =>
      children.isEmpty ? null : children.last;

  void _walk(List<_FakeElement> out) {
    for (final _FakeElement child in children) {
      out.add(child);
      child._walk(out);
    }
  }

  bool _matches(String selector) {
    if (selector.startsWith('.')) {
      return className.split(RegExp(r'\s+')).contains(selector.substring(1));
    }
    return tag == selector;
  }

  List<_FakeElement> querySelectorAll(String selector) {
    final List<_FakeElement> all = <_FakeElement>[];
    _walk(all);
    return all.where((_FakeElement element) => element._matches(selector)).toList();
  }

  _FakeElement? querySelector(String selector) {
    final List<_FakeElement> found = querySelectorAll(selector);
    return found.isEmpty ? null : found.first;
  }
}

class _FakeDocument {
  _FakeElement createDocumentFragment() => _FakeElement('fragment');
}

class _FakeMainWindow {
  final _FakeDocument document = _FakeDocument();
}

final _FakeMainWindow _mainWindow = _FakeMainWindow();

// ---------------------------------------------------------------------------
// Fake services / markers / editor / hover participant modules.
// ---------------------------------------------------------------------------
class _Token {
  const _Token(this.name);

  final String name;
}

const _Token _menuService = _Token('IMenuService');
const _Token _markerDecorationsService = _Token('IMarkerDecorationsService');

class _MarkerSeverity {
  static const int hint = 1;
  static const int info = 2;
  static const int warning = 4;
  static const int error = 8;

  static int compare(int a, int b) => b - a;
}

String _severityLabel(int severity) {
  switch (severity) {
    case _MarkerSeverity.error:
      return 'Error';
    case _MarkerSeverity.warning:
      return 'Warning';
    case _MarkerSeverity.info:
      return 'Info';
    case _MarkerSeverity.hint:
      return 'Hint';
    default:
      return 'Unknown';
  }
}

String _severityIconClass(int severity) {
  switch (severity) {
    case _MarkerSeverity.error:
      return 'marker-severity codicon codicon-error';
    case _MarkerSeverity.warning:
      return 'marker-severity codicon codicon-warning';
    case _MarkerSeverity.info:
      return 'marker-severity codicon codicon-info';
    case _MarkerSeverity.hint:
      return 'marker-severity severity-ignore codicon codicon-info';
    default:
      return 'marker-severity';
  }
}

class _FakeUri {
  _FakeUri(this.value, this.kind);

  final String value;
  final String kind;

  static _FakeUri parse(String value) => _FakeUri(value, 'parse');
  static _FakeUri file(String value) => _FakeUri(value, 'file');

  @override
  String toString() => value;

  Map<String, Object?> toJson() => <String, Object?>{'kind': kind, 'value': value};
}

String _relatedLabel(_RelatedInformation info) {
  final String file = info.resource.value.split('/').last;
  return '$file(${info.startLineNumber}, ${info.startColumn}): ${info.message}';
}

_FakeElement _buildMessage(_Marker marker) {
  final _FakeElement message = _FakeElement('div', 'marker-message');
  final _FakeElement content = _FakeElement('div');
  content.innerHTML = marker.message.split('\n').join('<br>');
  message.appendChild(content);
  final _Code? code = marker.code;
  if (code != null) {
    final _FakeElement link = _FakeElement('a', 'code-link');
    link.setAttribute('href', code.target.toString());
    content.appendChild(link);
  }
  final _FakeElement sourceContainer = _FakeElement('div');
  final _FakeElement source = _FakeElement('span');
  source.textContent = marker.source ?? '';
  source.style['whiteSpace'] = 'pre-wrap';
  sourceContainer.appendChild(source);
  message.appendChild(sourceContainer);
  final List<_RelatedInformation>? related = marker.relatedInformation;
  if (related != null) {
    final _FakeElement relatedElement = _FakeElement('div');
    relatedElement.textContent = related.map(_relatedLabel).join('\n');
    message.appendChild(relatedElement);
  }
  return message;
}

class _FakeModel {
  _FakeModel(this.uri);

  final String uri;

  Map<String, Object?> toJson() => <String, Object?>{'uri': uri};
}

class _FakeEditor {
  _FakeEditor(this.content, this.options) {
    model = _FakeModel('inmemory://markerHoverTest/model');
  }

  final String content;
  final Map<String, Object?> options;
  late final _FakeModel model;

  _FakeModel getModel() => model;

  Map<String, Object?> toJson() => <String, Object?>{
        'content': content,
        'model': model.toJson(),
        'options': options,
      };
}

class _FakeRange {
  _FakeRange(this.startLineNumber, this.startColumn, this.endLineNumber,
      this.endColumn);

  final int startLineNumber;
  final int startColumn;
  final int endLineNumber;
  final int endColumn;

  static _FakeRange lift(_Marker marker) => _FakeRange(
        marker.startLineNumber,
        marker.startColumn,
        marker.endLineNumber,
        marker.endColumn,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'endColumn': endColumn,
        'endLineNumber': endLineNumber,
        'startColumn': startColumn,
        'startLineNumber': startLineNumber,
      };
}

class _Code {
  _Code(this.value, this.target);

  final String value;
  final _FakeUri target;

  Map<String, Object?> toJson() => <String, Object?>{
        'target': target.toJson(),
        'value': value,
      };
}

class _RelatedInformation {
  _RelatedInformation(this.resource, this.message, this.startLineNumber,
      this.startColumn, this.endLineNumber, this.endColumn);

  final _FakeUri resource;
  final String message;
  final int startLineNumber;
  final int startColumn;
  final int endLineNumber;
  final int endColumn;

  Map<String, Object?> toJson() => <String, Object?>{
        'endColumn': endColumn,
        'endLineNumber': endLineNumber,
        'message': message,
        'resource': resource.toJson(),
        'startColumn': startColumn,
        'startLineNumber': startLineNumber,
      };
}

class _Marker {
  _Marker({
    required this.owner,
    required this.resource,
    required this.severity,
    required this.message,
    required this.startLineNumber,
    required this.startColumn,
    required this.endLineNumber,
    required this.endColumn,
    this.source,
    this.code,
    this.relatedInformation,
  });

  final String owner;
  final String resource;
  final int severity;
  final String message;
  final int startLineNumber;
  final int startColumn;
  final int endLineNumber;
  final int endColumn;
  final String? source;
  final _Code? code;
  final List<_RelatedInformation>? relatedInformation;

  Map<String, Object?> toJson() {
    final Map<String, Object?> json = <String, Object?>{
      'owner': owner,
      'resource': resource,
      'severity': severity,
      'message': message,
      'startLineNumber': startLineNumber,
      'startColumn': startColumn,
      'endLineNumber': endLineNumber,
      'endColumn': endColumn,
    };
    if (source != null) json['source'] = source;
    if (code != null) json['code'] = code!.toJson();
    if (relatedInformation != null) {
      json['relatedInformation'] =
          relatedInformation!.map((_RelatedInformation r) => r.toJson()).toList();
    }
    return json;
  }
}

class _MarkerHover {
  _MarkerHover(this.participant, this.range, this.marker);

  final _MarkerHoverParticipant participant;
  final _FakeRange range;
  final _Marker marker;

  Map<String, Object?> toJson() => <String, Object?>{
        'marker': marker.toJson(),
        'participant': participant.toJson(),
        'range': range.toJson(),
      };
}

abstract class _Disposable {
  void dispose();
}

class _EditorHoverStatusBar implements _Disposable {
  @override
  void dispose() {}
}

class _RenderedHovers implements _Disposable {
  _RenderedHovers(this.renderedHoverParts);

  final List<Object?> renderedHoverParts;

  @override
  void dispose() {}
}

class _MarkerHoverParticipant {
  _MarkerHoverParticipant(this.editor);

  final _FakeEditor editor;

  Map<String, Object?> toJson() =>
      <String, Object?>{'editor': editor.toJson()};

  _RenderedHovers renderHoverParts(
      _FakeElement fragment, List<_MarkerHover> hoverParts) {
    // Stable descending sort of a copy: equal severities keep their input
    // order and the caller's array is never mutated.
    final List<_MarkerHover> sorted = <_MarkerHover>[];
    for (final _MarkerHover part in hoverParts) {
      int index = sorted.length;
      while (index > 0 &&
          _MarkerSeverity.compare(
                  part.marker.severity, sorted[index - 1].marker.severity) <
              0) {
        index--;
      }
      sorted.insert(index, part);
    }
    final List<Object?> renderedHoverParts = <Object?>[];
    for (final _MarkerHover part in sorted) {
      final _FakeElement icon =
          _FakeElement('span', _severityIconClass(part.marker.severity));
      icon.setAttribute('role', 'img');
      icon.setAttribute('aria-label', _severityLabel(part.marker.severity));
      fragment.appendChild(icon);
      fragment.appendChild(_buildMessage(part.marker));
      renderedHoverParts.add(<String, Object?>{'hoverPart': part});
    }
    return _RenderedHovers(renderedHoverParts);
  }

  String getAccessibleContent(_MarkerHover hoverPart) {
    final _Marker marker = hoverPart.marker;
    String text = '${_severityLabel(marker.severity)}: ${marker.message}';
    for (final _RelatedInformation info in marker.relatedInformation ?? <_RelatedInformation>[]) {
      text += '\n${_relatedLabel(info)}';
    }
    return text;
  }
}

class _FakeStore {
  final List<Object> disposables = <Object>[];

  Object add(Object value) {
    disposables.add(value);
    return value;
  }

  void dispose() {
    for (final Object item in disposables) {
      if (item is _Disposable) item.dispose();
    }
    disposables.clear();
  }
}

class _FakeEnv {
  _FakeStore store = _FakeStore();
  final List<Object?> stubs = <Object?>[];
  final List<String> createInstanceCalls = <String>[];
}

_FakeEnv _env = _FakeEnv();

void _resetFakeEnv() {
  _env = _FakeEnv();
}

// The suite-level store forwards to the env of the currently running case.
class _SuiteStore {
  Object add(Object value) => _env.store.add(value);
  void dispose() => _env.store.dispose();
}

_SuiteStore _ensureNoDisposablesAreLeakedInTestSuite() => _SuiteStore();

final _SuiteStore _store = _ensureNoDisposablesAreLeakedInTestSuite();

class _FakeInstantiationService {
  void stub(Object service, Object impl) => _env.stubs.add(<Object?>[service, impl]);

  Object createInstance(Type constructor, List<Object?> args) {
    _env.createInstanceCalls.add(constructor.toString());
    if (constructor == _MarkerHoverParticipant) {
      return _MarkerHoverParticipant(args[0] as _FakeEditor);
    }
    if (constructor == _EditorHoverStatusBar) {
      return _EditorHoverStatusBar();
    }
    throw StateError('unexpected createInstance: $constructor');
  }
}

void _withTestCodeEditor(String content, Map<String, Object?> options,
    void Function(_FakeEditor editor, Object? viewModel,
        _FakeInstantiationService instantiationService) callback) {
  callback(_FakeEditor(content, options), null, _FakeInstantiationService());
}

// ---------------------------------------------------------------------------
// 1:1 `test(...)` bodies.
// ---------------------------------------------------------------------------

/// 1:1 `test('renders diagnostics by severity without changing equal-severity
/// order or input')`.
void rendersDiagnosticsBySeverityWithoutChangingEqualSeverityOrderOrInput() {
  const String name =
      'renders diagnostics by severity without changing equal-severity order or input';
  final _Asserts asserts = _Asserts();
  _withTestCodeEditor(
      'void foo(List<(baz)> l) {}',
      <String, Object?>{'readOnly': true},
      (_FakeEditor editor, Object? viewModel,
          _FakeInstantiationService instantiationService) {
        instantiationService.stub(_markerDecorationsService, <String, Object?>{});
        instantiationService.stub(
            _menuService,
            <String, Object?>{
              'getMenuActions': () => <Object?>[],
            });
        final _MarkerHoverParticipant participant =
            instantiationService.createInstance(
                    _MarkerHoverParticipant, <Object?>[editor])
                as _MarkerHoverParticipant;

        _MarkerHover createHover(int severity, String message, int startColumn) {
          final _Marker marker = _Marker(
            owner: 'test',
            resource: editor.getModel().uri,
            severity: severity,
            message: message,
            startLineNumber: 1,
            startColumn: startColumn,
            endLineNumber: 1,
            endColumn: 15,
          );
          return _MarkerHover(participant, _FakeRange.lift(marker), marker);
        }

        final List<_MarkerHover> hoverParts = <_MarkerHover>[
          createHover(_MarkerSeverity.hint, 'Hint diagnostic', 10),
          createHover(_MarkerSeverity.info, 'Info diagnostic', 10),
          createHover(_MarkerSeverity.warning, 'First warning', 10),
          createHover(_MarkerSeverity.warning, 'Second warning', 12),
          createHover(_MarkerSeverity.error, 'Expected to find )', 14),
        ];
        final List<_MarkerHover> originalOrder = List<_MarkerHover>.from(hoverParts);
        final _FakeElement fragment = _mainWindow.document.createDocumentFragment();
        _store.add(
            instantiationService.createInstance(_EditorHoverStatusBar, <Object?>[]));
        final _RenderedHovers rendered = _store.add(
                participant.renderHoverParts(fragment, hoverParts))
            as _RenderedHovers;

        final Object? actual = <String, Object?>{
          'messages': rendered.renderedHoverParts
              .map((Object? part) =>
                  ((part as Map<String, Object?>)['hoverPart'] as _MarkerHover)
                      .marker
                      .message)
              .toList(),
          'icons': fragment
              .querySelectorAll('.marker-severity')
              .map((_FakeElement icon) => <String, Object?>{
                    'className': icon.className,
                    'role': icon.getAttribute('role'),
                    'label': icon.getAttribute('aria-label'),
                  })
              .toList(),
          'accessibleContent': rendered.renderedHoverParts
              .map((Object? part) => participant.getAccessibleContent(
                  ((part as Map<String, Object?>)['hoverPart'] as _MarkerHover)))
              .toList(),
          'inputUnchanged': hoverParts.asMap().entries.every(
                (MapEntry<int, _MarkerHover> entry) =>
                    identical(entry.value, originalOrder[entry.key]),
              ),
        };
        final Object? expected = <String, Object?>{
          'messages': <Object?>[
            'Expected to find )',
            'First warning',
            'Second warning',
            'Info diagnostic',
            'Hint diagnostic',
          ],
          'icons': <Object?>[
            <String, Object?>{
              'className': 'marker-severity codicon codicon-error',
              'role': 'img',
              'label': 'Error',
            },
            <String, Object?>{
              'className': 'marker-severity codicon codicon-warning',
              'role': 'img',
              'label': 'Warning',
            },
            <String, Object?>{
              'className': 'marker-severity codicon codicon-warning',
              'role': 'img',
              'label': 'Warning',
            },
            <String, Object?>{
              'className': 'marker-severity codicon codicon-info',
              'role': 'img',
              'label': 'Info',
            },
            <String, Object?>{
              'className': 'marker-severity severity-ignore codicon codicon-info',
              'role': 'img',
              'label': 'Hint',
            },
          ],
          'accessibleContent': <Object?>[
            'Error: Expected to find )',
            'Warning: First warning',
            'Warning: Second warning',
            'Info: Info diagnostic',
            'Hint: Hint diagnostic',
          ],
          'inputUnchanged': true,
        };
        asserts.deepStrictEqual(actual, expected);
      });
  _record(name, asserts);
}

/// 1:1 `test('preserves a single diagnostic with multiline text, code and
/// related information')`.
void preservesASingleDiagnosticWithMultilineTextCodeAndRelatedInformation() {
  const String name =
      'preserves a single diagnostic with multiline text, code and related information';
  final _Asserts asserts = _Asserts();
  _withTestCodeEditor(
      'some text',
      <String, Object?>{'readOnly': true},
      (_FakeEditor editor, Object? viewModel,
          _FakeInstantiationService instantiationService) {
        instantiationService.stub(_markerDecorationsService, <String, Object?>{});
        instantiationService.stub(
            _menuService,
            <String, Object?>{
              'getMenuActions': () => <Object?>[],
            });
        final _MarkerHoverParticipant participant =
            instantiationService.createInstance(
                    _MarkerHoverParticipant, <Object?>[editor])
                as _MarkerHoverParticipant;
        final _Marker marker = _Marker(
          owner: 'test',
          resource: editor.getModel().uri,
          severity: _MarkerSeverity.warning,
          message: 'First line\nSecond line',
          source: 'test-source',
          code: _Code(
              'test-code', _FakeUri.parse('https://example.com/diagnostic')),
          startLineNumber: 1,
          startColumn: 1,
          endLineNumber: 1,
          endColumn: 5,
          relatedInformation: <_RelatedInformation>[
            _RelatedInformation(
              _FakeUri.file('/related.ts'),
              'Related message',
              2,
              3,
              2,
              6,
            ),
          ],
        );
        final _MarkerHover hoverPart =
            _MarkerHover(participant, _FakeRange.lift(marker), marker);
        final _FakeElement fragment = _mainWindow.document.createDocumentFragment();
        _store.add(
            instantiationService.createInstance(_EditorHoverStatusBar, <Object?>[]));
        final _RenderedHovers rendered = _store.add(
            participant.renderHoverParts(fragment, <_MarkerHover>[hoverPart]))
            as _RenderedHovers;
        final _FakeElement? message = fragment.querySelector('.marker-message');
        asserts.ok(message);

        final Object? actual = <String, Object?>{
          'parts': rendered.renderedHoverParts
              .map((Object? part) =>
                  (part as Map<String, Object?>)['hoverPart'])
              .toList(),
          'message': message?.firstElementChild?.innerHTML,
          'whiteSpace': message?.querySelector('span')?.style['whiteSpace'],
          'code': message?.querySelector('.code-link')?.getAttribute('href'),
          'source': message?.children[1].firstElementChild?.textContent,
          'relatedInformation': message?.lastElementChild?.textContent,
          'accessibleContent': participant.getAccessibleContent(hoverPart),
        };
        final Object? expected = <String, Object?>{
          'parts': <Object?>[hoverPart],
          'message': 'First line<br>Second line',
          'whiteSpace': 'pre-wrap',
          'code': 'https://example.com/diagnostic',
          'source': 'test-source',
          'relatedInformation': 'related.ts(2, 3): Related message',
          'accessibleContent':
              'Warning: First line\nSecond line\nrelated.ts(2, 3): Related message',
        };
        asserts.deepStrictEqual(actual, expected);
      });
  _record(name, asserts);
}

void runAll() {
  _resetFakeEnv();
  rendersDiagnosticsBySeverityWithoutChangingEqualSeverityOrderOrInput();
  _resetFakeEnv();
  preservesASingleDiagnosticWithMultilineTextCodeAndRelatedInformation();
}
