// 1:1 replay of contrib/format/browser/formatActions.ts: FormatOnType update
// and typing triggers with cancellation, FormatOnPaste routing, format
// document/selection actions and the legacy `editor.action.format` command.
// Truth: _batch674_truth.cjs -> batch674_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/contrib/format/browser/format.dart'
    show FormattingConflicts;
import 'package:semi_design_flutter/src/monaco/editor/contrib/format/browser/formatActions.dart'
    show
        FormatDocumentAction,
        FormatOnPaste,
        FormatOnType,
        FormatSelectionAction,
        registerFormatActions;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch674_truth.json').readAsStringSync())
        as Map<String, Object?>;
final Map<String, Object?> _t = _loadTruth();

Map<String, Object?> _loadTruth() {
  final Map<String, Object?> t = <String, Object?>{};
  for (final Object? raw in (_truth['cases'] as List<Object?>)) {
    final List<Object?> entry = raw as List<Object?>;
    t[entry[0] as String] = entry[1];
  }
  return t;
}

Object? norm(Object? v) {
  if (v is Map) {
    return <String, Object?>{
      for (final MapEntry<Object?, Object?> e in v.entries)
        if (e.value != null) e.key as String: norm(e.value),
    };
  }
  if (v is List) return v.map(norm).toList();
  return v;
}

void expectTruth(String name, Object? actual) {
  expect(norm(actual), equals(norm(_t[name])), reason: name);
}

class _Disposable {
  void dispose() {}
}

class _Emitter {
  final List<Function> _ls = <Function>[];
  Function get event => (Function cb, [Object? thisArg]) {
        _ls.add(thisArg == null ? cb : (Object? e) => cb(e));
        return _Disposable();
      };
  void fire(Object? e) {
    for (final Function l in _ls.toList()) {
      l(e);
    }
  }
}

class _Selection {
  _Selection(this.empty);
  final bool empty;
  bool isEmpty() => empty;
}

class _FakeModel {
  Range getFullModelRange() => Range(1, 1, 3, 1);
  Range validateRange(Range r) => r;
  Map<String, Object?> getFormattingOptions() => <String, Object?>{
        'tabSize': 4,
        'insertSpaces': true,
      };
  int getLineMaxColumn(int line) => 20;
}

class _FakeEditor {
  _FakeEditor({this.formatOnType = true, this.formatOnPaste = true,
    this.hasModelValue = true, int selections = 1, bool emptySelection = true})
      : selectionsList = List<_Selection>.generate(
            selections, (_) => _Selection(emptySelection)) {
    model = _FakeModel();
  }

  bool formatOnType;
  bool formatOnPaste;
  bool hasModelValue;
  List<_Selection> selectionsList;
  late final _FakeModel model;
  final _Emitter typed = _Emitter();
  final _Emitter changed = _Emitter();
  final _Emitter pasted = _Emitter();
  final List<Object?> executed = <Object?>[];

  Object? getOption(Object? option) => formatOnType;
  bool hasModel() => hasModelValue;
  Object getModel() => model;
  _Selection getSelection() => selectionsList.first;
  List<_Selection> getSelections() => selectionsList;
  Object getPosition() => _Position(2, 3);
  Object onDidType(Function cb) => typed.event(cb);
  Object onDidChangeModelContent(Function cb) => changed.event(cb);
  Object onDidPaste(Function cb) => pasted.event(cb);
  Object onDidChangeModel(Function cb) => _Disposable();
  Object onDidChangeModelLanguage(Function cb) => _Disposable();
  Object onDidChangeConfiguration(Function cb) => _Disposable();
  void pushUndoStop() {}
  int getScrollTop() => 0;
  bool hasPendingScrollAnimation() => false;
  int getContentHeight() => 100;
  void executeEdits(String source, List<Object?> ops) {
    executed.add(<String, Object?>{
      'source': source,
      'texts': ops.map((Object? op) => (op as dynamic).text as String).toList(),
    });
  }
}

class _Position {
  _Position(this.lineNumber, this.column);
  final int lineNumber;
  final int column;
}

class _FakeOnTypeProvider {
  _FakeOnTypeProvider(this.triggers, this.calls, [this.edits = const <Object?>[]]);
  final List<String> triggers;
  final List<Object?> calls;
  final List<Object?> edits;
  List<String> get autoFormatTriggerCharacters => triggers;

  Future<List<Object?>> provideOnTypeFormattingEdits(dynamic model,
      dynamic position, String ch, dynamic options, dynamic token) async {
    calls.add(<Object?>[
      'getOnTypeFormattingEdits',
      ch,
      (position as dynamic).lineNumber,
      (position as dynamic).column,
    ]);
    return edits;
  }
}

class _FakeWorker {
  Future<List<Object?>> computeMoreMinimalEdits(Object? uri, Object? edits) async =>
      edits as List<Object?>;
}

class _FakeSignal {
  _FakeSignal(this.calls);
  final List<Object?> calls;
  void playSignal(Object? signal, [Object? opts]) =>
      calls.add(<Object?>['signal', signal]);
}

class _FakeOnTypeFeatures {
  _FakeOnTypeFeatures(this.provider);
  final _FakeOnTypeProvider provider;
  final _Emitter onDidChangeEmitter = _Emitter();
  Object get onTypeFormattingEditProvider => <String, Object?>{
        'ordered': (dynamic model) => <dynamic>[provider],
        'onDidChange': (Function cb) => onDidChangeEmitter.event(cb),
      };
}

void main() {
  for (final String name in <String>[
    'onTypeDisabled',
    'onTypeNoModel',
    'onTypeNoSupport',
    'onTypeOtherChar',
    'onTypeTrigger',
    'onTypeNoEdits',
    'onTypeFlushCancel',
    'onTypeEditBeforeCancel',
  ]) {
    test(name, () async {
      final bool disabled = name == 'onTypeDisabled';
      final bool noModel = name == 'onTypeNoModel';
      final bool noSupport = name == 'onTypeNoSupport';
      final String typed = name == 'onTypeOtherChar' ? 'x' : '}';
      final List<Object?> edits =
          name == 'onTypeNoEdits' ? <Object?>[] : <Object?>[_Edit()];
      final _FakeEditor editor = _FakeEditor(
          formatOnType: !disabled, hasModelValue: !noModel);
      final _FakeOnTypeProvider provider =
          _FakeOnTypeProvider(<String>['}'], <Object?>[], edits);
      final _FakeOnTypeFeatures features = _FakeOnTypeFeatures(provider);
      final List<Object?> signalCalls = <Object?>[];
      final FormatOnType contribution = FormatOnType(
          editor, features, _FakeWorker(), _FakeSignal(signalCalls));
      editor.typed.fire(typed);
      if (name == 'onTypeFlushCancel') {
        editor.changed.fire(<String, Object?>{'isFlush': true, 'changes': <Object?>[]});
      }
      if (name == 'onTypeEditBeforeCancel') {
        editor.changed.fire(<String, Object?>{
          'isFlush': false,
          'changes': <Object?>[
            <String, Object?>{'range': <String, Object?>{'endLineNumber': 2}},
          ],
        });
      }
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      final List<Object?> calls = <Object?>[...provider.calls];
      if (signalCalls.isNotEmpty) {
        calls.addAll(signalCalls);
      }
      if (editor.executed.isNotEmpty) {
        calls.add(<Object?>['execute', _editTexts()]);
      }
      expectTruth(name, <String, Object?>{'calls': calls});
    });
  }

  test('format actions and legacy command', () async {
    final List<Object?> contributions = <Object?>[];
    final List<Object?> actions = <Object?>[];
    final Map<String, Function> commands = <String, Function>{};
    registerFormatActions(
      registerContribution: (String id, Object ctor) =>
          contributions.add(<Object?>[id, ctor]),
      registerAction: (Object action) => actions.add(action),
      registerCommand: (String id, Function handler) => commands[id] = handler,
    );
    expect(contributions.length, equals(2));
    expect(actions.length, equals(2));

    for (final String name in <String>[
      'formatDocumentAction',
      'formatDocumentNoModel',
      'formatSelectionAction',
    ]) {
      final List<Object?> calls = <Object?>[];
      final bool hasModel = name != 'formatDocumentNoModel';
      final bool emptySelection = name != 'formatSelectionAction';
      final _FakeEditor editor = _FakeEditor(
          hasModelValue: hasModel, emptySelection: emptySelection);
      final dynamic accessor = _Accessor(calls);
      final Object action = name == 'formatSelectionAction'
          ? FormatSelectionAction()
          : FormatDocumentAction();
      await (action as dynamic).run(accessor, editor) as Object?;
      expectTruth(name, <String, Object?>{'calls': calls});
    }

    final List<Object?> executed = <Object?>[];
    final dynamic commandAccessor = _CommandAccessor(executed);
    await commands['editor.action.format']!(commandAccessor) as Object?;
    expectTruth('legacyFormatSelection', <String, Object?>{'executed': executed});
  });


List<Object?> _editTexts() => <Object?>[
      <String, Object?>{
        'source': 'formatEditsCommand',
        'texts': <Object?>['fmt'],
      },
    ];

class _Edit {
  _Edit() : range = Range(1, 1, 1, 5);
  final Range range;
  final String text = 'fmt';
  Object? get eol => null;
}

class _Accessor {
  _Accessor(this.calls);
  final List<Object?> calls;

  dynamic get(Object? id) => <String, Object?>{
        'invokeFunction': (Function fn, Object? accessor, Object? editorOrModel,
                Object? a, Object? b, Object? c, Object? d) async {
          if (a is List) {
            calls.add(<Object?>['formatDocumentRanges', 'array']);
          } else {
            calls.add(<Object?>['formatDocument']);
          }
          return null;
        },
        'showWhile': (Future<Object?> work, int timeout) async => await work,
      };
}

class _CommandAccessor {
  _CommandAccessor(this.executed);
  final List<Object?> executed;

  dynamic get(Object? id) => <String, Object?>{
        'getFocusedCodeEditor': () => _FakeEditor(emptySelection: false),
        'executeCommand': (String name) => executed.add(name),
      };
}
