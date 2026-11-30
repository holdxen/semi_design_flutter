// 1:1 replay of gotoErrorWidget.ts behavior against TS truth.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/platform/markers/common/markers.dart'
    show MarkerSeverity;
import 'package:semi_design_flutter/src/monaco/editor/contrib/goto_error/browser/goto_error_widget.dart'
    as widget;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch723_truth.json').readAsStringSync())
        as Map<String, Object?>;

Object? _norm(Object? value) {
  if (value is List) return value.map(_norm).toList();
  if (value is Map) {
    return value.map((k, v) => MapEntry<String, Object?>('$k', _norm(v)));
  }
  if (value is num) return value.toDouble();
  return value;
}

class _FontInfo {
  final int typicalFullwidthCharacterWidth = 10;
  final int lineHeight = 20;
}

class _Model implements widget.GotoErrorModel {
  @override
  int getLineCount() => 10;

  @override
  String getLineContent(int lineNumber) => 'line-$lineNumber-content';

  @override
  Object get uri => 'file:///workspace/src/problem.dart';
}

class _Editor implements widget.GotoErrorEditor {
  _Editor([this._position]);

  final Position? _position;
  final List<String> calls = <String>[];

  @override
  void applyFontInfo(Object element) => calls.add('font');

  @override
  Object getOption(String key) => key == 'lineHeight' ? 20 : _FontInfo();

  @override
  widget.GotoErrorModel? getModel() => _Model();

  @override
  Position? getPosition() => _position;

  @override
  void revealPositionInCenterIfOutsideViewport(Position position, int scrollType) {
    calls.add('reveal:$position:$scrollType');
  }

  @override
  void focus() => calls.add('focus');
}

class _Theme implements widget.GotoErrorTheme {
  @override
  Object getColor(String id) => id;
}

class _ThemeService implements widget.GotoErrorThemeService {
  @override
  widget.GotoErrorTheme getColorTheme() => _Theme();

  @override
  Object onDidColorThemeChange(void Function(widget.GotoErrorTheme theme) listener) =>
      Object();
}

class _LabelService implements widget.GotoErrorLabelService {
  @override
  String getUriBasenameLabel(Object resource) => '$resource'.split('/').last;

  @override
  String getUriLabel(Object resource) => 'label:$resource';
}

class _MenuService {
  Object getMenuActions(Object menuId, Object context) => <Object>[
    <String>['a1', 'a2']
  ];
}

class _Opener {
  final List<String> opened = <String>[];

  void open(Object target) => opened.add('$target');
}

widget.GotoErrorMarker _marker({
  int severity = MarkerSeverity.Warning,
  String message = 'first\nsecond',
  String? source = 'dart',
  Object? code = 'E123',
  List<widget.GotoErrorRelatedInformation> relatedInformation =
      const <widget.GotoErrorRelatedInformation>[],
}) {
  return widget.GotoErrorMarker(
    severity: severity,
    message: message,
    source: source,
    code: code,
    relatedInformation: relatedInformation,
    startLineNumber: 3,
    startColumn: 5,
    endLineNumber: 3,
    endColumn: 9,
  );
}

widget.MarkerNavigationWidget _makeWidget(widget.GotoErrorEditor editor,
    [Object? opener]) {
  return widget.MarkerNavigationWidget(
    editor,
    _ThemeService(),
    opener ?? _Opener(),
    _MenuService(),
    Object(),
    Object(),
    _LabelService(),
  );
}

void main() {
  widget.gotoErrorColorToString = (Object? color) => 'c_$color';
  widget.gotoErrorSeverityIconClassName = (int severity) => 'icon-severity$severity';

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

  test('message aria/details/related/dimensions', () {
    widget.gotoErrorAriaStatus.clear();
    final w = _makeWidget(_Editor());
    w.messageWidget.update(_marker(relatedInformation: <widget.GotoErrorRelatedInformation>[
      widget.GotoErrorRelatedInformation(
        resource: 'file:///workspace/src/other.dart',
        startLineNumber: 7,
        startColumn: 11,
        message: 'related detail',
      ),
    ]));
    record('message', <Object?>[
      <Object?>['json', jsonEncode(w.messageWidget.snapshot())]
    ]);
  });

  test('code link', () {
    widget.gotoErrorAriaStatus.clear();
    final _Opener opener = _Opener();
    final w = _makeWidget(_Editor(), opener);
    w.messageWidget.update(_marker(
      source: null,
      code: <String, Object?>{'value': 'E999', 'target': 'https://example.com/x'},
      message: 'linked',
    ));
    final widget.GotoErrorElement? link = w.messageWidget.codeLink;
    record('codeLink', <Object?>[
      <Object?>['json', jsonEncode(w.messageWidget.snapshot())],
      <Object?>[
        'vals',
        jsonEncode(<String>[
          link!.attrs['href'] ?? '',
          link.className,
          link.children.single.innerText,
          '${opener.opened.length}',
        ]),
      ],
    ]);
  });

  test('no source/code', () {
    widget.gotoErrorAriaStatus.clear();
    final w = _makeWidget(_Editor());
    w.messageWidget.update(_marker(
      source: null,
      code: null,
      message: 'only',
      severity: MarkerSeverity.Error,
    ));
    record('noSourceCode', <Object?>[
      <Object?>['json', jsonEncode(w.messageWidget.snapshot())]
    ]);
  });

  test('height is capped at 17 lines', () {
    final w = _makeWidget(_Editor());
    w.messageWidget.update(_marker(
      source: null,
      code: null,
      message: List<String>.generate(25, (int i) => 'l$i').join('\n'),
    ));
    record('tooManyLines', <Object?>[
      <Object?>['val', '${w.messageWidget.getHeightInLines()}']
    ]);
  });

  test('showAtMarker sets title, icon, position and style', () {
    widget.gotoErrorAriaStatus.clear();
    final _Editor editor = _Editor(Position(3, 6));
    final w = _makeWidget(editor);
    w.styleCalls.clear();
    w.titles.clear();
    w.shows.clear();
    w.showAtMarker(
      _marker(severity: MarkerSeverity.Error),
      2,
      5,
    );
    record('showAtMarker', <Object?>[
      <Object?>[
        'vals',
        jsonEncode(<String>[
          w.titles.single.join('|'),
          w.icon.className,
          w.shows.single.join('|'),
          '${w.computeRequiredHeight()}',
          editor.calls.join(','),
          w.container.classes.join(','),
        ]),
      ],
      <Object?>[
        'json',
        jsonEncode((w.styleCalls.last.entries
              .map((MapEntry<String, Object?> e) => <Object?>[e.key, '${e.value}'])
              .toList()
            ..sort((List<Object?> a, List<Object?> b) =>
                (a[0] as String).compareTo(b[0] as String)))),
      ],
    ]);
  });

  test('show throws; stale marker updates', () {
    final w = _makeWidget(_Editor());
    String thrown = '';
    try {
      w.show();
    } on StateError catch (e) {
      thrown = e.message;
    }
    record('showThrows', <Object?>[<Object?>['val', thrown]]);

    widget.gotoErrorAriaStatus.clear();
    final w2 = _makeWidget(_Editor());
    w2.showStale();
    final List<Object?> stale = <Object?>[
      w2.container.classes.join(','),
      '${w2.relayouts.length}',
    ];
    w2.updateMarker(_marker(
      message: 'updated',
      source: null,
      code: null,
    ));
    record('stale', <Object?>[
      <Object?>['vals', jsonEncode(stale)],
      <Object?>[
        'vals',
        jsonEncode(<String>[
          w2.container.classes.join(','),
          w2.messageWidget.snapshot()['ariaLabel'] as String,
        ]),
      ],
    ]);
  });

  test('registered color ids', () {
    record('colors', <Object?>[
      <Object?>['val', widget.gotoErrorRegisteredColorIds.join('|')]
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
