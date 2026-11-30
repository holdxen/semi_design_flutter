// 1:1 replay of editor/contrib/code_action/browser/lightBulbWidget.ts against
// truth produced by tool/ts2dart/_batch749_truth.cjs (real TS source + fake
// editor/DOM/services/code actions). Every case builds fresh fakes.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/event.dart'
    show Emitter, Event;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/editor/common/config/editor_options.dart'
    show EditorOption;
import 'package:semi_design_flutter/src/monaco/editor/contrib/code_action/browser/light_bulb_widget.dart'
    as lb;

final Map<String, Object?> _truth = (jsonDecode(
      File('tool/ts2dart/batch749_truth.json').readAsStringSync(),
    ) as Map)
    .cast<String, Object?>();

/// JS numbers and Dart ints/doubles must compare equal.
Object? _norm(Object? value) {
  if (value is num) return value.toDouble();
  if (value is List) return value.map(_norm).toList();
  if (value is Map) {
    return value.map<String, Object?>(
      (Object? key, Object? v) => MapEntry<String, Object?>(key as String, _norm(v)),
    );
  }
  return value;
}

Object? _truthCase(String name) {
  for (final Object? raw in _truth['cases']! as List<Object?>) {
    final List<Object?> c = raw as List<Object?>;
    if (c[0] == name) return c[1];
  }
  throw StateError('missing truth case: $name');
}

void _replay(String name, Object? actual) {
  test(name, () {
    expect(_norm(actual), _norm(_truthCase(name)));
  });
}

class _DummyDisposable implements IDisposable {
  @override
  void dispose() {}
}

class _ClassList {
  _ClassList(this.node);

  final _FakeNode node;

  void add(String cls) => node.classes.add(cls);
  void remove(String cls) => node.classes.remove(cls);
  bool contains(String cls) => node.classes.contains(cls);
}

class _FakeNode {
  _FakeNode(this.desc);

  final String desc;
  Object? role;
  Object? title;
  final Set<String> classes = <String>{};
  late final _ClassList classList = _ClassList(this);
  void Function(Object e)? mousedown;
  void Function(Object e)? mouseenter;

  List<Object?> snapshot() => <Object?>[
        desc,
        role,
        title,
        classes.toList(),
      ];
}

class _DomEvent {
  _DomEvent(this.posx, [this.buttons = 0, this.onPrevent]);

  final num posx;
  final int buttons;
  final void Function()? onPrevent;

  void preventDefault() => onPrevent?.call();
}

class _GutterElement {
  _GutterElement(this.className);

  final String className;
  late final _ClassList classList = _ClassList(_FakeNode(className))
    ..add(className);
}

class _MouseTarget {
  _MouseTarget(this.element);

  final Object element;
}

class _EditorMouseEvent {
  _EditorMouseEvent(this.element, this.posx);

  final Object element;
  final num posx;
  late final _MouseTarget target = _MouseTarget(element);
  late final _DomEvent event = _DomEvent(posx);
}

class _Action {
  _Action(this.title, this.kind);

  final String title;
  final Object? kind;
}

class _CodeAction {
  _CodeAction(this.title, [this.kind]);

  final String title;
  final Object? kind;

  late final _Action action = _Action(title, kind);
}

class _ActionSet {
  _ActionSet(
    this.label, {
    List<Object>? validActions,
    this.allAIFixes = false,
    this.hasAutoFix = false,
    this.hasAIFix = false,
  }) : validActions = validActions ?? <Object>[_CodeAction('Fix action')];

  final String label;
  final List<Object> validActions;
  final bool allAIFixes;
  final bool hasAutoFix;
  final bool hasAIFix;
}

class _Position {
  const _Position(this.lineNumber, this.column);

  final int lineNumber;
  final int column;
}

class _Selection {
  _Selection(this.isEmptyValue, this.startLineNumber);

  final bool isEmptyValue;
  final int startLineNumber;

  bool isEmpty() => isEmptyValue;
}

class _LightbulbOptions {
  _LightbulbOptions(this.enabled);

  final String enabled;
}

class _FontInfo {
  _FontInfo(this.spaceWidth);

  final num spaceWidth;
}

class _ModelOptions {
  _ModelOptions(this.tabSize);

  final int tabSize;
}

class _DecorationOptions {
  _DecorationOptions(this.glyphMarginClassName);

  final Object? glyphMarginClassName;
}

class _Decoration {
  _Decoration(this.options);

  final _DecorationOptions options;
}

class _Counter {
  int value = 0;
}

class _Accessor {
  _Accessor(this.sink, this.counter);

  final List<List<Object?>> sink;
  final _Counter counter;

  Object addDecoration(Object range, Map<String, Object?> options) {
    final String id = 'deco-${++counter.value}';
    final List<int> r = <int>[
      (range as dynamic).startLineNumber as int,
      (range as dynamic).startColumn as int,
      (range as dynamic).endLineNumber as int,
      (range as dynamic).endColumn as int,
    ];
    sink.add(<Object?>[
      'addDecoration',
      id,
      r,
      options['glyphMarginClassName'],
      (options['glyphMargin']! as Map<String, Object?>)['position'],
    ]);
    return id;
  }

  void removeDecoration(String id) {
    sink.add(<Object?>['removeDecoration', id]);
  }

  void changeDecoration(String id, Object range) {
    sink.add(<Object?>[
      'changeDecoration',
      id,
      <int>[
        (range as dynamic).startLineNumber as int,
        (range as dynamic).startColumn as int,
        (range as dynamic).endLineNumber as int,
        (range as dynamic).endColumn as int,
      ],
    ]);
  }

  void changeDecorationOptions(String id, Map<String, Object?> options) {
    sink.add(<Object?>[
      'changeDecorationOptions',
      id,
      options['glyphMarginClassName'],
      (options['glyphMargin']! as Map<String, Object?>)['position'],
    ]);
  }
}

class _EditorOptions {
  _EditorOptions(this.editor);

  final _Editor editor;

  Object get(int key) {
    if (key == EditorOption.lightbulb) {
      return _LightbulbOptions(editor.lightbulb);
    }
    if (key == EditorOption.fontInfo) {
      return _FontInfo(editor.spaceWidth);
    }
    throw StateError('unexpected option: $key');
  }
}

class _Model {
  _Model(this.editor);

  final _Editor editor;

  int getLineCount() => editor.lines.length;

  String getLineContent(int n) =>
      n < 1 || n > editor.lines.length ? '' : editor.lines[n - 1];

  Object getOptions() => _ModelOptions(editor.tabSize);

  _Position validatePosition(Object pos) {
    final _Position p = pos as _Position;
    return _Position(
      p.lineNumber < 1 ? 1 : (p.lineNumber > getLineCount() ? getLineCount() : p.lineNumber),
      p.column < 1 ? 1 : p.column,
    );
  }
}

class _Editor {
  _Editor(this.lines, this.spaceWidth, this.hasFocusValue, this.lightbulb,
      this.modelNull, this.selection, this.decorations, this.tops,
      this.decorationSink, this.counter);

  List<String> lines;
  final num spaceWidth;
  final int tabSize = 4;
  final bool hasFocusValue;
  final String lightbulb;
  final bool modelNull;
  final _Selection selection;
  final Map<int, List<_Decoration>> decorations;
  final Map<int, num>? tops;
  final List<List<Object?>> decorationSink;
  final _Counter counter;
  final List<List<Object?>> calls = <List<Object?>>[];
  void Function(dynamic event)? contentHandler;
  void Function(dynamic event)? mouseDownHandler;
  late final _Model model = _Model(this);
  late final _EditorOptions options = _EditorOptions(this);

  void addContentWidget(Object widget) =>
      calls.add(<Object?>['addContentWidget', (widget as dynamic).getId()]);

  void removeContentWidget(Object widget) =>
      calls.add(<Object?>['removeContentWidget', (widget as dynamic).getId()]);

  void layoutContentWidget(Object widget) =>
      calls.add(<Object?>['layoutContentWidget', (widget as dynamic).getId()]);

  IDisposable onDidChangeModelContent(void Function(dynamic e) cb) {
    contentHandler = cb;
    return _DummyDisposable();
  }

  IDisposable onMouseDown(void Function(dynamic e) cb) {
    mouseDownHandler = cb;
    return _DummyDisposable();
  }

  void focus() => calls.add(<Object?>['focus']);

  bool hasTextFocus() => hasFocusValue;

  Object? getModel() => modelNull ? null : model;
  Object getSelection() => selection;
  Object getOptions() => options;
  num getOption(int key) => key == EditorOption.lineHeight ? 20 : 0;

  num getTopForLineNumber(int n) => tops == null ? n * 20 : (tops![n] ?? n * 20);

  Object? getLineDecorations(int n) => decorations[n];

  void changeDecorations(void Function(dynamic accessor) cb) =>
      cb(_Accessor(decorationSink, counter));
}

class _Keybinding {
  _Keybinding(this.label);

  final String label;

  String getLabel() => label;
}

class _Keybindings {
  final Emitter<Object?> emitter = Emitter<Object?>();
  final List<String> lookups = <String>[];
  final Map<String, String> labels = <String, String>{};

  Event<Object?> get onDidUpdateKeybindings => emitter.event;

  Object? lookupKeybinding(String id) {
    lookups.add(id);
    final String? label = labels[id];
    return label == null ? null : _Keybinding(label);
  }

  void update(Map<String, String> next) {
    labels.addAll(next);
    emitter.fire(null);
  }
}

class _Opts {
  _Opts({
    this.lines = const <String>['first', '    indented line', 'third', 'fourth'],
    this.spaceWidth = 10,
    this.focus = true,
    this.lightbulb = 'onCode',
    this.modelNull = false,
    this.selectionEmpty = true,
    this.decorations = const <int, List<_Decoration>>{},
    this.tops,
  });

  final List<String> lines;
  final num spaceWidth;
  final bool focus;
  final String lightbulb;
  final bool modelNull;
  final bool selectionEmpty;
  final Map<int, List<_Decoration>> decorations;
  final Map<int, num>? tops;
}

class _Harness {
  _Harness([_Opts? opts]) : o = opts ?? _Opts() {
    editor = _Editor(
      List<String>.from(o.lines),
      o.spaceWidth,
      o.focus,
      o.lightbulb,
      o.modelNull,
      _Selection(o.selectionEmpty, 2),
      Map<int, List<_Decoration>>.from(o.decorations),
      o.tops == null ? null : Map<int, num>.from(o.tops!),
      decorationCalls,
      counter,
    );
    keybindings = _Keybindings();
    final lb.LightBulbWidgetEnvironment env = lb.LightBulbWidgetEnvironment(
      createDomNode: (String description) {
        final _FakeNode node = _FakeNode(description);
        nodes.add(node);
        return node;
      },
      ignoreGestureTarget: (Object node) {
        gestureIgnores.add((node as _FakeNode).desc);
        return _DummyDisposable();
      },
      addGenericMouseDownListener:
          (Object node, void Function(Object e) handler) {
        final _FakeNode n = node as _FakeNode;
        listeners.add(<Object?>['generic-mousedown', n.desc]);
        n.mousedown = handler;
        return _DummyDisposable();
      },
      addDomListener: (Object node, String type, void Function(Object e) handler) {
        final _FakeNode n = node as _FakeNode;
        listeners.add(<Object?>[type, n.desc]);
        if (type == 'mouseenter') n.mouseenter = handler;
        return _DummyDisposable();
      },
      getDomNodePagePosition: (Object node) =>
          lb.LightBulbPagePosition(pageTop, pageHeight),
    );
    widget = lb.LightBulbWidget(editor, keybindings, env);
  }

  final _Opts o;
  late final _Editor editor;
  late final _Keybindings keybindings;
  late final lb.LightBulbWidget widget;
  final List<_FakeNode> nodes = <_FakeNode>[];
  final List<Object?> gestureIgnores = <Object?>[];
  final List<Object?> listeners = <Object?>[];
  final List<List<Object?>> fired = <List<Object?>>[];
  final List<List<Object?>> decorationCalls = <List<Object?>>[];
  final _Counter counter = _Counter();
  final num pageTop = 100;
  final num pageHeight = 18;

  void watchClicks() {
    widget.onClick((dynamic e) {
      final List<dynamic> ev = e as List<dynamic>;
      fired.add(<Object?>[
        ev[0],
        ev[1],
        (ev[2] as _ActionSet).label,
        ev[3],
      ]);
    });
  }

  List<Object?> nodesSnapshot() =>
      nodes.map((_FakeNode n) => n.snapshot()).toList();

  Map<String, Object?> states() => <String, Object?>{
        'state': _stateSnapshot(widget.currentState),
        'gutter': _stateSnapshot(widget.currentGutterState),
      };

  List<Object?>? _stateSnapshot(lb.LightBulbState state) {
    if (state.type == 0) return null;
    final lb.LightBulbShowing showing = state as lb.LightBulbShowing;
    final lb.LightBulbWidgetPositionData widgetPosition =
        showing.widgetPosition as lb.LightBulbWidgetPositionData;
    return <Object?>[
      showing.editorPosition.lineNumber as int,
      showing.editorPosition.column as int,
      widgetPosition.position.lineNumber,
      widgetPosition.position.column,
      widgetPosition.preference,
    ];
  }

  List<Object?>? infoSnapshot() {
    final lb.LightBulbInfo? info = widget.lightBulbInfo.get();
    return info == null
        ? null
        : <Object?>[info.icon.id, info.autoRun, info.title, info.isGutter];
  }

  List<Object?>? infoSnapshotWithIdentity(_ActionSet set) {
    final lb.LightBulbInfo? info = widget.lightBulbInfo.get();
    return info == null
        ? null
        : <Object?>[
            info.icon.id,
            info.autoRun,
            info.title,
            info.isGutter,
            identical(info.actions, set) ? 1 : 0,
            info.trigger,
          ];
  }
}

_CodeAction _fa(String title, [Object? kind]) => _CodeAction(title, kind);

_ActionSet _aset(
  String label, {
  List<Object>? validActions,
  String title = 'Fix action',
  Object? kind,
  bool allAIFixes = false,
  bool hasAutoFix = false,
  bool hasAIFix = false,
}) =>
    _ActionSet(
      label,
      validActions: validActions ?? <Object>[_fa(title, kind)],
      allAIFixes: allAIFixes,
      hasAutoFix: hasAutoFix,
      hasAIFix: hasAIFix,
    );

const List<String> _gutterClasses = <String>[
  'codicon-gutter-lightbulb',
  'codicon-gutter-lightbulb-aifix-auto-fix',
  'codicon-gutter-lightbulb-auto-fix',
  'codicon-gutter-lightbulb-aifix',
  'codicon-gutter-lightbulb-sparkle-filled',
];

void main() {
  _replay('registration', () {
    final Map<String, Object?> dec =
        lb.LightBulbWidget.gutterDecorationOptions();
    return <String, Object?>{
      'icons': lb.registerLightBulbWidgetIcons(),
      'staticDecoration': <Object?>[
        dec['description'],
        dec['glyphMarginClassName'],
        (dec['glyphMargin']! as Map<String, Object?>)['position'],
        dec['stickiness'],
      ],
      'id': lb.LightBulbWidget.id,
      'positionPreference': lb.LightBulbWidget.positionPreference,
      'classes': _gutterClasses,
    };
  }());

  _replay('computeInfo', () {
    final List<Object?> results = <Object?>[];
    final List<_ActionSet> sets = <_ActionSet>[
      _aset('empty', validActions: <Object>[]),
      _aset('plain'),
      _aset('auto', hasAutoFix: true),
      _aset('ai', hasAIFix: true),
      _aset('aiauto', hasAutoFix: true, hasAIFix: true),
      _aset('allai1', allAIFixes: true),
      _aset('allai2', allAIFixes: true, validActions: <Object>[_fa('A'), _fa('B')]),
    ];
    for (final _ActionSet set in sets) {
      for (final bool gutter in <bool>[false, true]) {
        final lb.LightBulbInfo? info = lb.computeLightBulbInfo(
            set, 'auto', '(Ctrl+.)', '(Alt+.)', gutter);
        results.add(<Object?>[
          '${set.label}:${gutter ? 'gutter' : 'inline'}',
          info == null
              ? null
              : <Object?>[
                  info.icon.id,
                  info.autoRun,
                  info.title,
                  info.isGutter,
                  identical(info.actions, set) ? 1 : 0,
                  info.trigger,
                ],
        ]);
      }
    }
    results.add(<Object?>[
      'noKb',
      lb.computeLightBulbInfo(_aset('plain'), 'auto', null, null)!.title,
    ]);
    results.add(<Object?>[
      'plainKb',
      lb.computeLightBulbInfo(_aset('plain'), 'auto', null, '(Alt+.)')!.title,
    ]);
    results.add(<Object?>[
      'autoKb',
      lb.computeLightBulbInfo(
          _aset('auto', hasAutoFix: true), 'auto', '(Ctrl+.)', null)!.title,
    ]);
    return results;
  }());

  {
    final _Harness h = _Harness();
    _replay('constructor', <String, Object?>{
      'nodes': h.nodesSnapshot(),
      'gesture': h.gestureIgnores,
      'listeners': h.listeners,
      'editorCalls': h.editor.calls,
      'lookups': h.keybindings.lookups,
      'info': h.widget.lightBulbInfo.get(),
      'id': h.widget.getId(),
      'position': h.widget.getPosition(),
      'domNodeIsFirst': identical(h.widget.domNode, h.nodes[0]) ? 1 : 0,
    });
  }

  {
    final _Harness h = _Harness();
    h.widget.update(_aset('empty', validActions: <Object>[]), 'auto',
        const _Position(2, 3));
    _replay('updateNoActions', <String, Object?>{
      'states': h.states(),
      'editorCalls': h.editor.calls,
      'layoutCalls': h.editor.calls
          .where((List<Object?> c) => c[0] == 'layoutContentWidget')
          .length,
    });
  }

  {
    final List<Object?> results = <Object?>[];
    final List<List<Object?>> variants = <List<Object?>>[
      <Object?>['selection', false, true, 'onCode', false],
      <Object?>['noFocus', false, false, 'onCode', false],
      <Object?>['off', false, true, 'off', false],
      <Object?>['noModel', false, true, 'onCode', true],
    ];
    for (final List<Object?> v in variants) {
      final String label = v[0] as String;
      final _Harness h = _Harness(_Opts(
        selectionEmpty: v[1] as bool,
        focus: v[2] as bool,
        lightbulb: v[3] as String,
        modelNull: v[4] as bool,
      ));
      h.widget.onlyWithEmptySelection = label == 'selection';
      h.widget.update(_aset(label), 'auto', const _Position(2, 3));
      results.add(<Object?>[
        label,
        <String, Object?>{
          'states': h.states(),
          'editorCalls': h.editor.calls
              .where((List<Object?> c) => c[0] != 'addContentWidget')
              .toList(),
          'modelCalls': null,
        },
      ]);
    }
    _replay('updateGuards', results);
  }

  {
    final _Harness h = _Harness();
    final int from = h.editor.calls.length;
    h.widget.update(_aset('inline'), 'auto', const _Position(2, 5));
    _replay('updateInline', <String, Object?>{
      'states': h.states(),
      'calls': h.editor.calls.sublist(from),
      'dom': h.nodesSnapshot(),
      'info': h.infoSnapshot(),
    });
  }

  {
    final List<Object?> results = <Object?>[];
    final List<List<Object?>> variants = <List<Object?>>[
      <Object?>[
        'foldedAbove',
        _Opts(
          lines: <String>['a', '    b', '    c', 'd'],
          tops: <int, num>{1: 20, 2: 40, 3: 40, 4: 80},
        ),
        2,
        5,
      ],
      <Object?>[
        'line1Blocked',
        _Opts(lines: <String>['AAA', 'BBB', 'CCC'], spaceWidth: 2),
        1,
        5,
      ],
      <Object?>[
        'line1NextFree',
        _Opts(lines: <String>['AAA', ' ', 'CCC'], spaceWidth: 2),
        1,
        5,
      ],
      <Object?>[
        'columnNarrow',
        _Opts(
            lines: <String>['    a', '    b', 'c'], spaceWidth: 2),
        2,
        2,
      ],
      <Object?>[
        'singleChar',
        _Opts(lines: <String>['    a', '    b', 'c']),
        2,
        5,
      ],
    ];
    for (final List<Object?> v in variants) {
      final _Harness h = _Harness(v[1] as _Opts);
      h.widget.update(_aset(v[0] as String), 'auto',
          _Position(v[2] as int, v[3] as int));
      results.add(<Object?>[
        v[0],
        <String, Object?>{
          'states': h.states(),
          'calls': h.editor.calls
              .where((List<Object?> c) => c[0] != 'addContentWidget')
              .toList(),
          'decorations': h.decorationCalls,
        },
      ]);
    }
    _replay('updatePlacement', results);
  }

  {
    final List<Object?> results = <Object?>[];
    final List<List<Object?>> variants = <List<Object?>>[
      <Object?>['blockedBoth', _Opts(lines: <String>['AAA', ' ', 'CCC', 'DDD'])],
      <Object?>[
        'withDecoration',
        _Opts(
          lines: <String>['AAA', ' ', 'CCC', 'DDD'],
          decorations: <int, List<_Decoration>>{
            2: <_Decoration>[
              _Decoration(_DecorationOptions('custom-glyph')),
            ],
          },
        ),
      ],
      <Object?>[
        'onlyLightbulbDecoration',
        _Opts(
          lines: <String>['AAA', ' ', 'CCC', 'DDD'],
          decorations: <int, List<_Decoration>>{
            2: <_Decoration>[
              _Decoration(_DecorationOptions('codicon-gutter-lightbulb')),
            ],
          },
        ),
      ],
    ];
    for (final List<Object?> v in variants) {
      final _Harness h = _Harness(v[1] as _Opts);
      h.widget.update(_aset(v[0] as String), 'auto', const _Position(2, 5));
      results.add(<Object?>[
        v[0],
        <String, Object?>{
          'states': h.states(),
          'info': h.infoSnapshot(),
          'calls': h.editor.calls
              .where((List<Object?> c) => c[0] != 'addContentWidget')
              .toList(),
          'decorations': h.decorationCalls,
          'dom': h.nodesSnapshot(),
        },
      ]);
    }
    _replay('gutter', results);
  }

  {
    final _Harness h = _Harness();
    h.watchClicks();
    h.widget.update(_aset('click'), 'manual', const _Position(2, 5));
    h.nodes[0].mousedown!(_DomEvent(77, 0, () {
      h.editor.calls.add(<Object?>['preventDefault']);
    }));
    _replay('widgetClick', <String, Object?>{
      'fired': h.fired,
      'calls': h.editor.calls,
    });
  }

  {
    final _Harness h = _Harness(_Opts(lines: <String>['AAA', ' ', 'CCC', 'DDD']));
    h.watchClicks();
    h.widget.update(_aset('above'), 'auto', const _Position(3, 5));
    h.nodes[0].mousedown!(_DomEvent(12, 0, () {}));
    _replay('widgetClickAbove', <String, Object?>{
      'fired': h.fired,
      'states': h.states(),
    });
  }

  {
    final List<Object?> results = <Object?>[];
    for (final int buttons in <int>[0, 1, 3]) {
      final _Harness h = _Harness();
      h.widget.update(_aset('hover'), 'auto', const _Position(2, 5));
      h.nodes[0].mouseenter!(_DomEvent(0, buttons));
      results.add(<Object?>[buttons, h.states()]);
    }
    _replay('mouseEnter', results);
  }

  {
    final _Harness h = _Harness(_Opts(lines: <String>['AAA', ' ', 'CCC', 'DDD']));
    h.watchClicks();
    h.widget.update(_aset('gutterClick'), 'auto', const _Position(2, 5));
    h.editor.mouseDownHandler!(_EditorMouseEvent(
        _GutterElement('codicon-gutter-lightbulb'), 41));
    _replay('gutterClick', <String, Object?>{
      'fired': h.fired,
      'calls': h.editor.calls,
    });
  }

  {
    final List<Object?> results = <Object?>[];
    final List<List<Object?>> variants = <List<Object?>>[
      <Object?>[
        'lineRemoved',
        <String>['first', '    b', 'c', 'd'],
        <String>['first'],
      ],
      <Object?>[
        'stillPresent',
        <String>['first', '    b', 'c', 'd'],
        <String>['first', '    b', 'c', 'd'],
      ],
      <Object?>[
        'gutterRemoved',
        <String>['AAA', ' ', 'CCC', 'DDD'],
        <String>['AAA'],
      ],
    ];
    for (final List<Object?> v in variants) {
      final _Harness h = _Harness(_Opts(lines: v[1] as List<String>));
      h.widget.update(_aset(v[0] as String), 'auto', const _Position(2, 5));
      h.editor.lines = v[2] as List<String>;
      h.editor.contentHandler!({});
      results.add(<Object?>[
        v[0],
        <String, Object?>{
          'states': h.states(),
          'calls': h.editor.calls,
        },
      ]);
    }
    _replay('modelContentChange', results);
  }

  {
    final _Harness h = _Harness();
    h.widget.update(_aset('kb'), 'auto', const _Position(2, 5));
    final int from = h.editor.calls.length;
    h.keybindings.update(<String, String>{
      'editor.action.autoFix': '(Ctrl+.)',
      'editor.action.quickFix': '(Alt+.)',
    });
    _replay('keybindingUpdate', <String, Object?>{
      'title': h.widget.lightBulbInfo.get()!.title,
      'lookups': h.keybindings.lookups,
      'dom': h.nodesSnapshot(),
      'calls': h.editor.calls.sublist(from),
    });
  }

  {
    final _Harness h = _Harness();
    h.widget.update(_aset('hide'), 'auto', const _Position(2, 5));
    final int from = h.editor.calls.length;
    h.widget.hide();
    h.widget.hide();
    _replay('hide', <String, Object?>{
      'states': h.states(),
      'calls': h.editor.calls.sublist(from),
      'position': h.widget.getPosition(),
    });
  }

  {
    final _Harness h = _Harness(_Opts(lines: <String>['AAA', ' ', 'CCC', 'DDD']));
    h.widget.update(_aset('gutterHide'), 'auto', const _Position(2, 5));
    final int from = h.decorationCalls.length;
    h.widget.gutterHide();
    h.widget.gutterHide();
    _replay('gutterHide', <String, Object?>{
      'states': h.states(),
      'decorations': h.decorationCalls.sublist(from),
    });
  }

  {
    final _Harness h = _Harness(_Opts(lines: <String>['AAA', ' ', 'CCC', 'DDD']));
    h.widget.update(_aset('gutter1'), 'auto', const _Position(2, 5));
    h.widget.gutterHide();
    h.widget.update(_aset('gutter2'), 'auto', const _Position(2, 5));
    h.editor.lines = <String>['AAA'];
    h.editor.contentHandler!({});
    h.widget.dispose();
    _replay('gutterDecorationLifecycle', <String, Object?>{
      'decorations': h.decorationCalls,
      'calls': h.editor.calls,
      'states': h.states(),
    });
  }

  {
    final _Harness h = _Harness();
    h.widget.update(_aset('dispose'), 'auto', const _Position(2, 5));
    final int from = h.editor.calls.length;
    h.widget.dispose();
    _replay('dispose', <String, Object?>{
      'calls': h.editor.calls.sublist(from),
      'states': h.states(),
    });
  }
}
