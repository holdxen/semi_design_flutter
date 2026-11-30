// 1:1 replay of screenReaderContentSimple.ts against TS truth.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/selection.dart'
    show Selection;
import 'package:semi_design_flutter/src/monaco/editor/browser/controller/edit_context/native/screen_reader_content_simple.dart'
    as sr;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch727_truth.json').readAsStringSync())
        as Map<String, Object?>;

Object? _norm(Object? value) {
  if (value is List) return value.map(_norm).toList();
  if (value is Map) {
    return value.map((k, v) => MapEntry<String, Object?>('$k', _norm(v)));
  }
  if (value is num) return value.toDouble();
  return value;
}

class _JsObject {
  const _JsObject();

  @override
  String toString() => '[object Object]';
}

class _DomNode {
  String textContent = '';
  int scrollTop = 0;
  Object firstChild = const _JsObject();
  Object ownerDocument = Object();
}

class _AccessService {
  bool optimized = true;
  int support = sr.accessibilitySupportUnknown;

  bool isScreenReaderOptimized() => optimized;
  int getAccessibilitySupport() => support;
}

class _ViewLayout {
  int getVerticalOffsetForLineNumber(int lineNumber) => lineNumber * 10;
}

class _Model {
  int eol = 0;

  Position getPositionAt(Object offset) {
    if (offset == double.infinity || offset == 0) return Position(1, 1);
    if (offset is int) return Position(1, offset + 1);
    return Position(1, (offset as num).toInt() + 1);
  }

  int getOffsetAt(Position position) => position.column - 1;
  int getEndOfLineSequence() => eol;
}

class _Context {
  final _ViewLayout viewLayout = _ViewLayout();
  final _Model model = _Model();
  final Object coordinatesConverter = _CoordinatesConverter();

  Object get configuration => <String, Object?>{
    'options': <String, Object?>{
      'get': (String key) => key == 'accessibilityPageSize' ? 7 : null,
    },
  };

  Object get viewModel => _srViewModel(this);

  // Kept as a top-level function below to avoid a recursive getter.
}

Object _srViewModel(_Context context) => _ViewModel(context);

class _ViewModel {
  _ViewModel(this.context);

  final _Context context;

  Object get viewLayout => context.viewLayout;
  Object get model => context.model;
  Object get coordinatesConverter => context.coordinatesConverter;
}

class _CoordinatesConverter {
  Position convertViewPositionToModelPosition(Position position) => position;
}

class _ViewController {
  final List<String> calls = <String>[];

  void setSelection(Object selection) => calls.add('$selection');
}

sr.SimpleScreenReaderContentState _state({
  String value = 'preTEXTpost',
  int start = 3,
  int end = 7,
}) =>
    sr.SimpleScreenReaderContentState(
      value: value,
      selectionStart: start,
      selectionEnd: end,
      selection: Selection.fromPositions(Position(1, 3), end: Position(1, 7)),
      startPositionWithinEditor: Position(1, 1),
      newlineCountBeforeSelection: 0,
    );

void main() {
  final Map<String, Object?> expected = <String, Object?>{};
  for (final Object? raw in (_truth['cases'] as List<Object?>)) {
    final List<Object?> entry = raw as List<Object?>;
    expected[entry[0] as String] = entry[1];
  }
  final Map<String, List<List<Object?>>> actual =
      <String, List<List<Object?>>>{};

  void record(String name, List<Object?> asserts) {
    actual[name] = asserts.map((Object? a) => (a as List<Object?>).toList()).toList();
  }

  final _Context context = _Context();
  final _AccessService access = _AccessService();
  final _ViewController viewController = _ViewController();
  final List<List<Object?>> strategyCalls = <List<Object?>>[];
  final List<Object?> baseExtentCalls = <Object?>[];
  final List<List<Object?>> listenerCaptures = <List<Object?>>[];
  void Function()? selectionListener;
  int now = 1000;
  Object? selectionObj;

  sr.screenReaderNow = () => now;
  sr.screenReaderImeEnabled = true;
  sr.screenReaderStrategyFromSelection = (
    Object viewModel,
    Selection selection,
    int pageSize,
    bool trimLongText,
  ) {
    strategyCalls.add(<Object?>[pageSize, trimLongText, '$selection']);
    return _state();
  };
  sr.screenReaderAddSelectionChangeListener = (Object node, void Function() cb) {
    listenerCaptures.add(<Object?>[node]);
    selectionListener = cb;
    return Object();
  };
  sr.screenReaderCreateDomRange = () => <String, Object?>{};

  void reset() {
    now = 1000;
    strategyCalls.clear();
    baseExtentCalls.clear();
    listenerCaptures.clear();
    viewController.calls.clear();
    selectionListener = null;
    access.optimized = true;
    access.support = sr.accessibilitySupportUnknown;
    context.model.eol = 0;
    sr.screenReaderImeEnabled = true;
    sr.screenReaderActiveWindow.document.activeElement = null;
    sr.screenReaderActiveWindow.document.getSelection = null;
    selectionObj = null;
  }

  sr.SimpleScreenReaderContent makeContent(_DomNode domNode) =>
      sr.SimpleScreenReaderContent(
        sr.ScreenReaderFastDomNode(domNode),
        context,
        viewController,
        access,
      );

  Selection selection() => Selection.fromPositions(Position(1, 3), end: Position(1, 7));

  test('not focused', () {
    reset();
    final _DomNode domNode = _DomNode();
    final sr.SimpleScreenReaderContent c = makeContent(domNode);
    c.updateScreenReaderContent(selection());
    record('notFocused', <Object?>[
      <Object?>['json', jsonEncode(<Object?>[
        domNode.textContent,
        baseExtentCalls.length,
        strategyCalls.length,
      ])],
    ]);
  });

  test('optimized screen reader content', () {
    reset();
    final _DomNode domNode = _DomNode();
    final sr.SimpleScreenReaderContent c = makeContent(domNode);
    sr.screenReaderActiveWindow.document.activeElement = domNode;
    sr.screenReaderActiveWindow.document.getSelection = () => selectionObj;
    selectionObj = <String, Object?>{
      'setBaseAndExtent': (Object? a, Object? b, Object? c, Object? d) =>
          baseExtentCalls.add(<Object?>['$a', '$b', '$c', '$d']),
    };
    c.updateScreenReaderContent(selection());
    record('optimized', <Object?>[
      <Object?>['json', jsonEncode(<Object?>[
        domNode.textContent,
        baseExtentCalls,
        strategyCalls,
      ])],
    ]);
  });

  test('not optimized clears content', () {
    reset();
    final _DomNode domNode = _DomNode()..textContent = 'old';
    access.optimized = false;
    final sr.SimpleScreenReaderContent c = makeContent(domNode);
    sr.screenReaderActiveWindow.document.activeElement = domNode;
    c.updateScreenReaderContent(selection());
    c.updateScrollTop(selection());
    record('notOptimized', <Object?>[
      <Object?>['json', jsonEncode(<Object?>[
        domNode.textContent,
        domNode.scrollTop,
        c.state == null ? 'undefined' : '${c.state}',
      ])],
    ]);
  });

  test('updateScrollTop', () {
    reset();
    final _DomNode domNode = _DomNode();
    final sr.SimpleScreenReaderContent c = makeContent(domNode);
    sr.screenReaderActiveWindow.document.activeElement = domNode;
    sr.screenReaderActiveWindow.document.getSelection = () => selectionObj;
    selectionObj = <String, Object?>{
      'setBaseAndExtent': (Object? a, Object? b, Object? d, Object? e) {},
    };
    c.updateScreenReaderContent(selection());
    c.updateScrollTop(
        Selection.fromPositions(Position(4, 2), end: Position(4, 2)));
    record('scrollTop', <Object?>[<Object?>['val', '${domNode.scrollTop}']]);
  });

  test('selection change throttling', () {
    reset();
    final _DomNode domNode = _DomNode();
    final sr.SimpleScreenReaderContent c = makeContent(domNode);
    sr.screenReaderActiveWindow.document.activeElement = domNode;
    sr.screenReaderActiveWindow.document.getSelection = () => selectionObj;
    selectionObj = <String, Object?>{
      'setBaseAndExtent': (Object? a, Object? b, Object? d, Object? e) {},
      'rangeCount': 1,
      'direction': 'forward',
      'getRangeAt': (int i) => <String, Object?>{'startOffset': 2, 'endOffset': 5},
    };
    c.updateScreenReaderContent(selection());
    c.onFocusChange(true);
    now = 2000;
    selectionListener!();
    now = 2001;
    selectionListener!();
    now = 2200;
    selectionListener!();
    sr.screenReaderImeEnabled = false;
    now = 3000;
    selectionListener!();
    sr.screenReaderImeEnabled = true;
    c.onFocusChange(false);
    record('selectionChange', <Object?>[
      <Object?>['json', jsonEncode(<Object?>[
        viewController.calls,
        listenerCaptures.length,
        c.selectionChangeListenerValue == null
            ? 'undefined'
            : '${c.selectionChangeListenerValue}',
      ])],
    ]);
  });

  test('screen reader DOM range', () {
    reset();
    final sr.SimpleScreenReaderContent c = makeContent(_DomNode());
    final Map<String, Object?>? range = c.screenReaderRangeForTest(3, 7);
    record('screenReaderRange', <Object?>[
      <Object?>['json', jsonEncode(<Object?>[
        range?['anchorOffset'],
        range?['focusOffset'],
      ])],
    ]);
  });

  test('editor selection from DOM range', () {
    reset();
    final sr.SimpleScreenReaderContent c = makeContent(_DomNode());
    final sr.SimpleScreenReaderContentState state = _state();
    final Object range = <String, Object?>{'startOffset': 2, 'endOffset': 5};
    record('editorSelectionFromDomRange', <Object?>[
      <Object?>['json', jsonEncode(<Object?>[
        c.editorSelectionForTest(state, 'forward', range),
        c.editorSelectionForTest(state, 'backward', range),
      ])],
      <Object?>['json', jsonEncode(() {
        context.model.eol = 1;
        final String result = c.editorSelectionForTest(
          _state(value: 'a\nb\nc'),
          'forward',
          range,
        );
        context.model.eol = 0;
        return result;
      }())],
    ]);
  });

  test('configuration changes', () {
    reset();
    final sr.SimpleScreenReaderContent c = makeContent(_DomNode());
    c.onWillCut();
    c.onWillPaste();
    c.onConfigurationChanged(<String, Object?>{
      'get': (String key) => key == 'accessibilityPageSize' ? 12 : null,
    });
    record('configuration', <Object?>[
      <Object?>['vals', jsonEncode(<String>[
        '${strategyCalls.length}',
        '${c.accessibilityPageSize}',
      ])],
    ]);
  });

  test('all cases match TS truth', () {
    expect(actual.keys.length, equals(expected.length));
    for (final MapEntry<String, Object?> entry in expected.entries) {
      final List<Object?> ts =
          ((entry.value as Map<String, Object?>)['asserts'] as List<Object?>);
      final List<Object?> dartAsserts = actual[entry.key]!;
      expect(dartAsserts.length, equals(ts.length), reason: entry.key);
      for (int i = 0; i < ts.length; i++) {
        final List<Object?> t = ts[i] as List<Object?>;
        final List<Object?> d = dartAsserts[i] as List<Object?>;
        expect(d[0], equals(t[0]), reason: '${entry.key}#$i kind');
        if (t[0] == 'json' || t[0] == 'vals') {
          expect(_norm(jsonDecode(d[1] as String)),
              equals(_norm(jsonDecode(t[1] as String))),
              reason: '${entry.key}#$i payload');
        } else {
          expect('${d[1]}', equals('${t[1]}'), reason: '${entry.key}#$i value');
        }
      }
    }
  });
}
