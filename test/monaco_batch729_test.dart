// 1:1 replay of screenReaderContentRich.ts against TS truth.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/selection.dart'
    show Selection;
import 'package:semi_design_flutter/src/monaco/editor/browser/controller/edit_context/native/screen_reader_content_rich.dart'
    as rich;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch729_truth.json').readAsStringSync())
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

bool optimized729 = true;

Map<String, Object?> _domElement([String tag = 'div']) =>
    <String, Object?>{
      'tag': tag,
      'style': <String, Object?>{},
      'attrs': <String, Object?>{},
      'children': <Object?>[],
    };

class _AccessService {
  bool isScreenReaderOptimized() => optimized729;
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

  Object get configuration => _Configuration(options);

  @override
  dynamic noSuchMethod(Invocation invocation) {
    final String name = '${invocation.memberName}';
    if (name.contains('viewModel')) return viewModel;
    return super.noSuchMethod(invocation);
  }

  Object get viewModel => <String, Object?>{
    'getLineCount': () => 20,
    'getLineContent': (int n) => 'line-$n',
    'getLineMaxColumn': () => 10,
    'getValueInRange': () => '',
    'getValueLengthInRange': () => 0,
    'modifyPosition': (Object p, Object o) => p,
    'viewLayout': <String, Object?>{
      'getVerticalOffsetForLineNumber': (int n) => n * 10,
      'getLineHeightForLineNumber': (int n) => 15,
    },
    'model': <String, Object?>{
      'getCharacterCountInRange': (Object r) => 5,
    },
    'coordinatesConverter': <String, Object?>{
      'convertViewRangeToModelRange': (Object r) => r,
    },
  };
}

Map<String, Object?> _domNode() => <String, Object?>{
  'textContent': '',
  'scrollTop': 0,
  'ownerDocument': <String, Object?>{},
  'replaced': <Object?>[],
};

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
    'accessibilityPageSize': 5,
    'fontInfo': <String, Object?>{
      'isMonospace': true,
      'canUseHalfwidthRightwardsArrow': false,
      'spaceWidth': 8,
      'middotWidth': 4,
      'wsmiddotWidth': 4,
    },
    'stopRenderingLineAfter': -1,
    'renderControlCharacters': false,
    'fontLigatures': 0,
    'disableMonospaceOptimizations': false,
    'experimentalWhitespaceRendering': 'off',
    'renderWhitespace': 'none',
  };
  final _Context context = _Context(optionValues);
  final List<Object?> renderCalls = <Object?>[];
  int now = 1000;
  final List<String> selections = <String>[];

  rich.richScreenReaderNow = () => now;
  rich.richScreenReaderImeEnabled = true;
  rich.richScreenReaderActiveDocument.activeElement = null;
  rich.richScreenReaderActiveDocument.getSelection = null;
  rich.richScreenReaderAddListener = (Object node) => const _JsObject();
  rich.richScreenReaderCreateElement = () => _domElement();
  rich.richScreenReaderLineHeight = (int line) => '15px';
  rich.richScreenReaderRenderLineHtml = (Object ctx, int line) {
    renderCalls.add(22);
    return 'line$line';
  };
  rich.richScreenReaderLineMapping = (Object ctx, int line) =>
      rich.RichCharacterMapping((int offset) =>
          rich.RichDomPosition(offset % 2, offset));
  rich.richScreenReaderColumnOfNodeOffset =
      (rich.RichCharacterMapping mapping, Object node, int offset) => offset + 1;

  void reset() {
    now = 1000;
    renderCalls.clear();
    selections.clear();
    rich.richScreenReaderImeEnabled = true;
    optimized729 = true;
    rich.richScreenReaderActiveDocument.activeElement = null;
    rich.richScreenReaderActiveDocument.getSelection = null;
    optionValues['accessibilityPageSize'] = 5;
  }

  rich.RichScreenReaderContent makeContent(Map<String, Object?> domNode) =>
      rich.RichScreenReaderContent(
        rich.RichScreenReaderFastDomNode(domNode),
        context,
        <String, Object?>{
          'setSelection': (Object s) => selections.add('$s'),
        },
        _AccessService(),
      );

  Selection sel(int a, int b) =>
      Selection.fromPositions(Position(a, 1), end: Position(b, 1));


  test('strategy intervals', () {
    reset();
    final rich.RichScreenReaderContent c = makeContent(_domNode());
    final List<Object?> payload = <Object?>[];
    for (final Selection selection in <Selection>[
      sel(1, 1), sel(3, 5), sel(3, 12), sel(11, 9),
    ]) {
      final rich.RichScreenReaderState state = c.intervalsForTest(selection);
      payload.add(<Object?>[
        state.value,
        state.intervals.map((rich.RichLineInterval i) => i.toJson()).toList(),
      ]);
    }
    payload.add(rich.RichScreenReaderState.NULL.value);
    record('strategy', <Object?>[
      for (final Object? item in payload.take(4))
        <Object?>['json', jsonEncode(item)],
      <Object?>['val', '${payload.last}'],
    ]);
  });

  test('render focused content', () {
    reset();
    final Map<String, Object?> domNode = _domNode();
    rich.richScreenReaderActiveDocument.activeElement = domNode;
    final rich.RichScreenReaderContent c = makeContent(domNode);
    c.updateScreenReaderContent(
      Selection.fromPositions(Position(3, 2), end: Position(3, 6)),
    );
    final Map<String, Object?> snapshot = <String, Object?>{
      'replaced': (domNode['replaced'] as List<Object?>).map((Object? raw) {
        final Map<String, Object?> node = raw as Map<String, Object?>;
        return <Object?>[
          ((node['children'] as List<Object?>).isEmpty
              ? null
              : (node['children'] as List<Object?>).first),
          (node['attrs'] as Map)[rich.richScreenReaderLineNumberAttribute],
          (node['style'] as Map)['lineHeight'],
          (node['style'] as Map)['height'],
        ];
      }).toList(),
      'textContent': domNode['textContent'],
      'scrollTop': domNode['scrollTop'],
      'renderCalls': renderCalls.toList(),
    };
    record('renderFocused', <Object?>[
      <Object?>['json', jsonEncode(<Object?>[
        snapshot,
        c.state.value,
        '${c.renderedSelection}',
      ])],
    ]);
  });

  test('not optimized clears content', () {
    reset();
    optimized729 = false;
    final Map<String, Object?> domNode = _domNode()..['textContent'] = 'old';
    rich.richScreenReaderActiveDocument.activeElement = domNode;
    final rich.RichScreenReaderContent c = makeContent(domNode);
    c.updateScreenReaderContent(
      Selection.fromPositions(Position(3, 2), end: Position(3, 6)),
    );
    record('notOptimized', <Object?>[
      <Object?>['json', jsonEncode(<Object?>[
        domNode['textContent'],
        c.state.value,
      ])],
    ]);
  });

  test('updateScrollTop', () {
    reset();
    final Map<String, Object?> domNode = _domNode();
    rich.richScreenReaderActiveDocument.activeElement = domNode;
    final rich.RichScreenReaderContent c = makeContent(domNode);
    c.updateScreenReaderContent(
      Selection.fromPositions(Position(1, 1), end: Position(1, 2)),
    );
    c.updateScrollTop(Selection.fromPositions(Position(4, 1), end: Position(4, 1)));
    record('scrollTop', <Object?>[
      <Object?>['val', '${domNode['scrollTop']}'],
    ]);
  });

  test('selection change throttling', () {
    reset();
    final Map<String, Object?> domNode = _domNode();
    rich.richScreenReaderActiveDocument.activeElement = domNode;
    final rich.RichScreenReaderContent c = makeContent(domNode);
    c.updateScreenReaderContent(
      Selection.fromPositions(Position(1, 1), end: Position(1, 2)),
    );
    c.onFocusChange(true);

    Map<String, Object?> spanNode(Map<String, Object?> lineNode) =>
        <String, Object?>{
          'firstChild': <String, Object?>{},
          'parentElement': <String, Object?>{'parentElement': lineNode},
        };
    final Map<String, Object?> startLine = <String, Object?>{
      'attrs': <String, Object?>{rich.richScreenReaderLineNumberAttribute: '1'},
    };
    final Map<String, Object?> endLine = <String, Object?>{
      'attrs': <String, Object?>{rich.richScreenReaderLineNumberAttribute: '1'},
    };
    final Map<String, Object?> startSpan = spanNode(startLine);
    final Map<String, Object?> endSpan = spanNode(endLine);
    rich.richScreenReaderActiveDocument.getSelection = () => <String, Object?>{
      'rangeCount': 1,
      'direction': 'forward',
      'getRangeAt': (int i) => <String, Object?>{
        'startContainer': <String, Object?>{'parentElement': startSpan},
        'endContainer': <String, Object?>{'parentElement': endSpan},
        'startOffset': 1,
        'endOffset': 3,
      },
    };

    now = 2000;
    c.onSelectionChange();
    now = 2001;
    c.onSelectionChange();
    now = 2200;
    c.onSelectionChange();
    record('selectionChange', <Object?>[
      <Object?>['json', jsonEncode(<Object?>[
        selections,
        c.selectionChangeListenerValue == null
            ? 'undefined'
            : '${c.selectionChangeListenerValue}',
      ])],
    ]);
  });

  test('set selection on rendered content', () {
    reset();
    final rich.RichScreenReaderContent c = makeContent(_domNode());
    final List<Object?> baseExtentCalls = <Object?>[];
    final Map<String, Object?> baseCalls = <String, Object?>{
      'setBaseAndExtent': (Object? a, Object? b, Object? d, Object? e) =>
          baseExtentCalls.add(<Object?>['$a', '$b', '$d', '$e']),
    };
    rich.richScreenReaderActiveDocument.getSelection = () => baseCalls;

    rich.RichRenderedScreenReaderLine line(int lineNumber) {
      final int partIndex = lineNumber == 1 ? 1 : 0;
      final int charIndex = lineNumber == 1 ? 2 : 4;
      return rich.RichRenderedScreenReaderLine(
        <String, Object?>{
          'firstChild': <String, Object?>{
            'childNodes': <String, Object?>{
              'item': (int i) => <String, Object?>{
                'firstChild': const _JsObject(),
              },
            },
          },
        },
        rich.RichCharacterMapping((int offset) =>
            rich.RichDomPosition(partIndex, charIndex)),
      );
    }
    c.setSelectionOnContentForTest(
      <int, rich.RichRenderedScreenReaderLine>{1: line(1), 2: line(2)},
      Selection.fromPositions(Position(1, 1), end: Position(2, 5)),
    );
    record('setSelectionOnContent', <Object?>[
      <Object?>['json', jsonEncode(baseExtentCalls)],
    ]);
  });

  test('configuration', () {
    reset();
    final rich.RichScreenReaderContent c = makeContent(_domNode());
    c.onWillCut();
    c.onWillPaste();
    c.onConfigurationChanged(<String, Object?>{
      'get': (String key) => key == 'accessibilityPageSize' ? 12 : null,
    });
    record('configuration', <Object?>[
      <Object?>['vals', jsonEncode(<String>[
        '${c.accessibilityPageSize}',
        c.state.value,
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
