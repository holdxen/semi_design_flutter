// 1:1 replay of screenReaderSupport.ts against TS truth.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/selection.dart'
    show Selection;
import 'package:semi_design_flutter/src/monaco/editor/browser/controller/edit_context/native/screen_reader_support.dart'
    as support;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch728_truth.json').readAsStringSync())
        as Map<String, Object?>;

Object? _norm(Object? value) {
  if (value is List) return value.map(_norm).toList();
  if (value is Map) {
    return value.map((k, v) => MapEntry<String, Object?>('$k', _norm(v)));
  }
  if (value is num) return value.toDouble();
  return value;
}

class _DomNode {
  final Map<String, Object?> attrs = <String, Object?>{};
  final Map<String, Object?> style = <String, Object?>{};

  void setAttribute(String key, Object value) => attrs[key] = '$value';
  void removeAttribute(String key) => attrs.remove(key);
}

class _ViewLayout {
  int getCurrentScrollLeft() => 10;
  int getCurrentScrollTop() => 20;
  int getVerticalOffsetForLineNumber(int lineNumber) => lineNumber * 30;
  int getLineHeightForLineNumber(int lineNumber) => 15;
}

class _Model {
  Map<String, Object?> getOptions() => <String, Object?>{'tabSize': 4};
}

class _ViewModel {
  final _Model model = _Model();
}

class _Configuration {
  _Configuration(this.options);

  final Object options;
}

class _Context {
  _Context(this.optionValues)
      : options = <String, Object?>{
          'get': (String key) => optionValues[key],
        };

  final Map<String, Object?> optionValues;
  final Object options;
  final _ViewLayout viewLayout = _ViewLayout();
  final _ViewModel viewModel = _ViewModel();

  _Configuration get configuration => _Configuration(options);
}

Map<String, Object?> _content(String name) {
  final List<Object?> calls = <Object?>[];
  return <String, Object?>{
    'name': name,
    'calls': calls,
    'onConfigurationChanged': (Object o) => calls.add('config'),
    'onWillPaste': () => calls.add('paste'),
    'onWillCut': () => calls.add('cut'),
    'onFocusChange': (Object v) => calls.add('focus:$v'),
    'updateScreenReaderContent': (Object s) => calls.add('write:$s'),
    'updateScrollTop': (Object s) => calls.add('scroll:$s'),
  };
}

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

  final Map<String, Object?> optionValues = <String, Object?>{
    'renderRichScreenReaderContent': false,
    'layoutInfo': <String, Object?>{
      'wrappingColumn': 20,
      'contentLeft': 5,
      'contentWidth': 100,
      'height': 200,
    },
    'fontInfo': <String, Object?>{
      'typicalHalfwidthCharacterWidth': 8,
      'spaceWidth': 4,
    },
    'ariaRequired': true,
    'readOnly': false,
    'wordWrapOverride2': 'inherit',
    'wordWrapOverride1': 'on',
    'wordWrap': 'off',
    'accessibilitySupport': 2,
  };
  final _Context context = _Context(optionValues);
  final List<String> created = <String>[];
  final List<Object?> fontCalls = <Object?>[];

  support.screenReaderSupportAriaLabel =
      (Object options, Object keybindingService) => 'aria:Alt+F1';
  support.screenReaderSupportApplyFontInfo = (Object node, Object fontInfo) =>
      fontCalls.add('8');
  support.screenReaderSupportCreateContent = (
    bool rich,
    Object domNode,
    Object context,
    Object viewController,
    Object accessibilityService,
  ) {
    final String name = rich ? 'RichScreenReaderContent' : 'SimpleScreenReaderContent';
    created.add(name);
    return _content(name);
  };

  void reset() {
    created.clear();
    fontCalls.clear();
    optionValues['renderRichScreenReaderContent'] = false;
  }

  support.ScreenReaderSupport makeSupport(_DomNode domNode) =>
      support.ScreenReaderSupport(
        support.ScreenReaderSupportFastDomNode(domNode),
        context,
        Object(),
        Object(),
        Object(),
      );

  void recordSnapshot(
    String name,
    support.ScreenReaderSupport s,
    _DomNode domNode,
  ) {
    final Map<String, Object?> state = s.state as Map<String, Object?>;
    record(name, <Object?>[
      <Object?>[
        'json',
        jsonEncode(<String, Object?>{
          'created': created.toList(),
          'attrs': domNode.attrs,
          'style': domNode.style,
          'contentCalls': state['calls'],
          'fontInfoCalls': fontCalls.toList(),
        }),
      ],
    ]);
  }

  test('constructor', () {
    reset();
    final _DomNode domNode = _DomNode();
    recordSnapshot('constructor', makeSupport(domNode), domNode);
  });

  test('rich content and configuration', () {
    reset();
    optionValues['renderRichScreenReaderContent'] = true;
    final _DomNode domNode = _DomNode();
    final support.ScreenReaderSupport s = makeSupport(domNode);
    s.onConfigurationChanged(<String, Object?>{'hasChanged': (String k) => false});
    optionValues['renderRichScreenReaderContent'] = false;
    s.onConfigurationChanged(<String, Object?>{
      'hasChanged': (String k) => k == 'accessibilitySupport',
    });
    recordSnapshot('richContentAndConfiguration', s, domNode);
  });

  test('delegation', () {
    reset();
    final _DomNode domNode = _DomNode();
    final support.ScreenReaderSupport s = makeSupport(domNode);
    s.onWillPaste();
    s.onWillCut();
    s.handleFocusChange(true);
    s.onCursorStateChanged(<String, Object?>{
      'selections': <Object?>[
        Selection.fromPositions(Position(3, 4), end: Position(3, 4)),
      ],
    });
    s.writeScreenReaderContent();
    recordSnapshot('delegation', s, domNode);
  });

  test('render outside viewport', () {
    reset();
    final _DomNode domNode = _DomNode();
    final support.ScreenReaderSupport s = makeSupport(domNode);
    s.prepareRender(<String, Object?>{
      'visibleRangeForPosition': (Object position) => null,
    });
    s.render(<String, Object?>{});
    recordSnapshot('renderOutsideViewport', s, domNode);
  });

  test('render inside viewport', () {
    reset();
    final _DomNode domNode = _DomNode();
    final support.ScreenReaderSupport s = makeSupport(domNode);
    s.onCursorStateChanged(<String, Object?>{
      'selections': <Object?>[
        Selection.fromPositions(Position(4, 2), end: Position(4, 2)),
      ],
    });
    s.prepareRender(<String, Object?>{
      'visibleRangeForPosition': (Object position) => <String, Object?>{'left': 12},
    });
    s.render(<String, Object?>{});
    recordSnapshot('renderInsideViewport', s, domNode);
  });

  test('render cursor outside horizontal bounds', () {
    reset();
    final _DomNode domNode = _DomNode();
    final support.ScreenReaderSupport s = makeSupport(domNode);
    s.prepareRender(<String, Object?>{
      'visibleRangeForPosition': (Object position) => <String, Object?>{'left': 200},
    });
    s.render(<String, Object?>{});
    recordSnapshot('renderCursorOutsideHorizontal', s, domNode);
  });

  test('setAriaOptions', () {
    reset();
    final _DomNode domNode = _DomNode();
    final support.ScreenReaderSupport s = makeSupport(domNode);
    s.setAriaOptions(<String, Object?>{'activeDescendant': 'item1', 'role': 'listbox'});
    s.setAriaOptions(<String, Object?>{});
    recordSnapshot('setAriaOptions', s, domNode);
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
