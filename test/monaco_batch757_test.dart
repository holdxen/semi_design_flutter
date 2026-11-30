// 1:1 replay of
// editor/contrib/inline_completions/browser/model/suggestWidgetAdapter.ts
// (279 lines) against truth produced by
// tool/ts2dart/_batch757_truth.cjs (real TS + fake editor / suggest widget /
// services / observable modules). Every case resets the fake environment.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/core/edits/text_edit.dart'
    show TextReplacement;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/model/single_text_edit_helpers.dart'
    show ITextModelForSingleTextEditHelpers;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/model/suggest_widget_adapter.dart'
    as target;
import 'package:semi_design_flutter/src/monaco/base/common/event.dart'
    show Emitter, Event;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;

final Map<String, Object?> _truth = (jsonDecode(
      File('tool/ts2dart/batch757_truth.json').readAsStringSync(),
    ) as Map)
    .cast<String, Object?>();

/// JS numbers and Dart ints/doubles must compare equal.
Object? _norm(Object? value) {
  if (value is num) return value.toDouble();
  if (value is List) return value.map(_norm).toList();
  if (value is Map) {
    return value.map<String, Object?>(
      (Object? key, Object? v) =>
          MapEntry<String, Object?>(key.toString(), _norm(v)),
    );
  }
  return value;
}

class _Disposable implements IDisposable {
  _Disposable(this._onDispose);
  final void Function() _onDispose;
  bool _disposed = false;
  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _onDispose();
  }
}

class _Env {
  final Map<String, int> fired = <String, int>{};
  final List<bool> keyDowns = <bool>[];
  String keyUps = '';
  int selectionChanges = 0;
  int preselectorCalls = 0;
  final List<bool> overwriteInfoCalls = <bool>[];
  final List<Map<String, Object?>> snippetAdjusts =
      <Map<String, Object?>>[];
  final List<Object?> accepted = <Object?>[];
  final List<Object?> selectorResults = <Object?>[];
  int forceRenderingAbove = 0;
  int stopForceRenderingAbove = 0;
  int forceUpdates = 0;
  int forceUpdateTx = 0;
  int observableCreates = 0;
  int observableNotifications = 0;
  int getModelCalls = 0;
  int getPositionCalls = 0;
  final List<Map<String, Object?>> getValueInRangeCalls =
      <Map<String, Object?>>[];
  int focusedItemCalls = 0;
}

late _Env env;

void _reset() {
  env = _Env();
}

Map<String, Object?> _dumpPos(Position? p) => p == null
    ? <String, Object?>{}
    : <String, Object?>{
        'lineNumber': p.lineNumber,
        'column': p.column,
      };

Map<String, Object?> _dumpRange(Range? r) => r == null
    ? <String, Object?>{}
    : <String, Object?>{
        'startLineNumber': r.startLineNumber,
        'startColumn': r.startColumn,
        'endLineNumber': r.endLineNumber,
        'endColumn': r.endColumn,
      };

Object? _dumpItemInfo(target.SuggestItemInfo? i) =>
    i == null
        ? null
        : <String, Object?>{
            'range': _dumpRange(i.range),
            'insertText': i.insertText,
            'completionItemKind': i.completionItemKind,
            'isSnippetText': i.isSnippetText,
            'listIncomplete': i.listIncomplete,
          };

// ---------------------------------------------------------------------------
// Recorded fakes
// ---------------------------------------------------------------------------
class _EventSource {
  _EventSource(this.name);
  final String name;
  final List<dynamic> listeners = <dynamic>[];

  late final Event<Object> event = (
    dynamic listener, [
    dynamic thisArgs,
    dynamic disposables,
  ]) {
    final dynamic fn = thisArgs == null
        ? listener
        : (dynamic e) => (listener as Function)(e);
    listeners.add(fn);
    return _Disposable(() {
      final int i = listeners.indexOf(fn);
      if (i >= 0) listeners.removeAt(i);
    });
  };

  void fire([Object? e]) {
    env.fired[name] = (env.fired[name] ?? 0) + 1;
    for (final dynamic l in listeners.toList()) {
      (l as Function)(e);
    }
  }
}

class _KeyEvent {
  _KeyEvent(this.shiftKey);
  final bool shiftKey;
}

class _FocusedItem {
  _FocusedItem(this.item);
  final target.ICompletionItemForSuggestWidgetAdapter item;
}

class _Completion {
  _Completion(this.insertText, this.kind, this.insertTextRules);
  final String insertText;
  final int kind;
  final int insertTextRules;
}

class _Container {
  _Container(this.incomplete);
  final bool? incomplete;
}

class _Item implements target.ICompletionItemForSuggestWidgetAdapter {
  _Item(this.insertText, [this.kind = 0, this.rules = 0, this.incomplete = false]);
  final String insertText;
  final int kind;
  final int rules;
  final bool incomplete;
  @override
  dynamic get completion => _Completion(insertText, kind, rules);
  @override
  dynamic get container => _Container(incomplete);
}

class _OverwriteInfo {
  _OverwriteInfo(this.overwriteBefore, this.overwriteAfter);
  final int overwriteBefore;
  final int overwriteAfter;
}

class _FakeModel implements ITextModelForSingleTextEditHelpers {
  _FakeModel(this.name, this.lines);
  final String name;
  final List<String> lines;
  @override
  String getValueInRange(Range range, [int? endOfLinePreference]) {
    env.getValueInRangeCalls.add(<String, Object?>{
      'eol': endOfLinePreference,
      'range': _dumpRange(range),
    });
    if (range.startLineNumber != range.endLineNumber) return '';
    final String line = lines[range.startLineNumber - 1];
    return line.substring(
      range.startColumn < 1 ? 0 : range.startColumn - 1,
      range.endColumn < 1 ? 0 : range.endColumn - 1,
    );
  }
}

class _FakeEditor implements target.ICodeEditorForSuggestWidgetAdapter {
  _FakeEditor(this.model, this.position, this.suggestController);
  final Object? model;
  final Position? position;
  final _Controller? suggestController;
  final _EventSource keyDown = _EventSource('keyDown');
  final _EventSource keyUp = _EventSource('keyUp');
  @override
  Event<Object> get onKeyDown => keyDown.event;
  @override
  Event<Object> get onKeyUp => keyUp.event;
  @override
  Object? getModel() {
    env.getModelCalls++;
    return model;
  }

  @override
  Object? getPosition() {
    env.getPositionCalls++;
    return position;
  }
}

class _Controller {
  _Controller({
    this.focusedItem,
    this.overwriteBefore = 0,
    this.overwriteAfter = 0,
    this.shiftOverwriteBefore = 0,
    this.shiftOverwriteAfter = 0,
  });

  target.ICompletionItemForSuggestWidgetAdapter? focusedItem;
  final int overwriteBefore;
  final int overwriteAfter;
  final int shiftOverwriteBefore;
  final int shiftOverwriteAfter;

  final Emitter<Object> showEmitter = Emitter<Object>();
  final Emitter<Object> hideEmitter = Emitter<Object>();
  final Emitter<Object> focusEmitter = Emitter<Object>();
  final Emitter<Object> triggerEmitter = Emitter<Object>();
  final Emitter<Object> willInsertEmitter = Emitter<Object>();
  final List<Map<String, Object?>> selectors = <Map<String, Object?>>[];
  int selectorCount = 0;
  int triggerListeners = 0;
  int showListeners = 0;
  int willInsertListeners = 0;

  Event<Object> _counted(Emitter<Object> emitter, String which) {
    return (dynamic listener, [dynamic thisArgs, dynamic disposables]) {
      switch (which) {
        case 'trigger':
          triggerListeners++;
          break;
        case 'show':
          showListeners++;
          break;
        case 'willInsert':
          willInsertListeners++;
          break;
      }
      final IDisposable d = emitter.event(listener, thisArgs, disposables);
      return _Disposable(() {
        switch (which) {
          case 'trigger':
            triggerListeners--;
            break;
          case 'show':
            showListeners--;
            break;
          case 'willInsert':
            willInsertListeners--;
            break;
        }
        d.dispose();
      });
    };
  }

  Event<Object> get onDidShow => _counted(showEmitter, 'show');
  Event<Object> get onDidHide => hideEmitter.event;
  Event<Object> get onDidFocus => focusEmitter.event;
  Event<Object> get onDidTrigger => _counted(triggerEmitter, 'trigger');
  Event<Object> get onWillInsertSuggestItem =>
      _counted(willInsertEmitter, 'willInsert');

  Object get widget => _WidgetHolder(this);
  Object get model => _ControllerModel(this);

  IDisposable registerSelector(Map<String, Object?> selector) {
    selectors.add(selector);
    selectorCount++;
    return _Disposable(() {
      selectorCount--;
      if (selectors.isNotEmpty) selectors.removeLast();
    });
  }

  _OverwriteInfo getOverwriteInfo(Object? item, bool toggleMode) {
    env.overwriteInfoCalls.add(toggleMode);
    return toggleMode
        ? _OverwriteInfo(shiftOverwriteBefore, shiftOverwriteAfter)
        : _OverwriteInfo(overwriteBefore, overwriteAfter);
  }

  void forceRenderingAbove() => env.forceRenderingAbove++;
  void stopForceRenderingAbove() => env.stopForceRenderingAbove++;

  void _count(String name) =>
      env.fired[name] = (env.fired[name] ?? 0) + 1;
  void fireShow() {
    _count('show');
    showEmitter.fire(0);
  }

  void fireHide() {
    _count('hide');
    hideEmitter.fire(0);
  }

  void fireFocus() {
    _count('focus');
    focusEmitter.fire(0);
  }

  void fireTrigger() {
    _count('trigger');
    triggerEmitter.fire(0);
  }

  void fireWillInsert(target.ICompletionItemForSuggestWidgetAdapter item) {
    _count('willInsert');
    willInsertEmitter.fire(_FocusedItem(item));
  }
}

class _WidgetHolder {
  _WidgetHolder(this.controller);
  final _Controller controller;
  Object get value => _Widget(controller);
}

class _Widget {
  _Widget(this.controller);
  final _Controller controller;
  Object? getFocusedItem() {
    env.focusedItemCalls++;
    final target.ICompletionItemForSuggestWidgetAdapter? item =
        controller.focusedItem;
    return item == null ? null : _FocusedItem(item);
  }

  Event<Object> get onDidShow => controller.onDidShow;
  Event<Object> get onDidHide => controller.onDidHide;
  Event<Object> get onDidFocus => controller.onDidFocus;
}

class _ControllerModel {
  _ControllerModel(this.controller);
  final _Controller controller;
  Event<Object> get onDidTrigger => controller.onDidTrigger;
}

class _FakeSnippet {
  _FakeSnippet(this.children, this.text);
  final List<Object?> children;
  final String text;
  @override
  String toString() => text;
}

_FakeSnippet _parseSnippet(String value) {
  final List<Object?> children = <Object?>[];
  String text = '';
  int i = 0;
  while (i < value.length) {
    if (value[i] == r'$' && i + 1 < value.length && value[i + 1] == '{') {
      final int close = value.indexOf('}', i + 2);
      if (close == -1) {
        final String chunk = value.substring(i);
        text += chunk;
        children.add(<String, Object?>{'text': chunk});
        break;
      }
      final String body = value.substring(i + 2, close);
      final int colon = body.indexOf(':');
      final String def = colon >= 0 ? body.substring(colon + 1) : '';
      text += def;
      children.add(<String, Object?>{
        'placeholder': colon >= 0 ? body.substring(0, colon) : body,
        'text': def,
      });
      i = close + 1;
    } else if (value[i] == r'$' &&
        i + 1 < value.length &&
        RegExp(r'[0-9]').hasMatch(value[i + 1])) {
      children.add(<String, Object?>{
        'placeholder': value[i + 1],
        'text': '',
      });
      i += 2;
    } else {
      int j = i;
      while (j < value.length && value[j] != r'$') {
        j++;
      }
      final String chunk = value.substring(i, j);
      text += chunk;
      children.add(<String, Object?>{'text': chunk});
      i = j;
    }
  }
  return _FakeSnippet(children, text);
}

class _FakeObservableEditor {
  _FakeObservableEditor(this.editor);
  final _FakeEditor editor;
  void forceUpdate([Object? arg]) {
    env.forceUpdates++;
    if (arg is Function) {
      env.forceUpdateTx++;
      arg(<String, Object?>{'name': 'tx'});
    }
  }
}

class _FakeObservable {
  _FakeObservable(this.getValue);
  final Object? Function(Object? arg) getValue;
  Object? get() => getValue(null);
}

// ---------------------------------------------------------------------------
// Fixtures and snapshots
// ---------------------------------------------------------------------------
class _Ctx {
  _Ctx({
    required this.controller,
    required this.editor,
    required this.model,
    required this.position,
    required this.preselect,
  });
  final _Controller? controller;
  final _FakeEditor editor;
  final _FakeModel? model;
  final Position? position;
  final TextReplacement? preselect;
  target.SuggestWidgetAdaptor? adapter;
}

_Ctx _context({
  bool noController = false,
  bool noModel = false,
  bool noPosition = false,
  List<String>? lines,
  target.ICompletionItemForSuggestWidgetAdapter? focusedItem,
  int overwriteBefore = 0,
  int overwriteAfter = 0,
  int shiftOverwriteBefore = 0,
  int shiftOverwriteAfter = 0,
  TextReplacement? preselect,
}) {
  final _Controller? controller = noController
      ? null
      : _Controller(
          focusedItem: focusedItem,
          overwriteBefore: overwriteBefore,
          overwriteAfter: overwriteAfter,
          shiftOverwriteBefore: shiftOverwriteBefore,
          shiftOverwriteAfter: shiftOverwriteAfter,
        );
  final _FakeModel? model =
      noModel ? null : _FakeModel('model', lines ?? <String>['', '', 'xxab']);
  final Position? position =
      noPosition ? null : Position(3, 5);
  return _Ctx(
    controller: controller,
    editor: _FakeEditor(model, position, controller),
    model: model,
    position: position,
    preselect: preselect,
  );
}

_Ctx _fixture({
  bool noController = false,
  bool noModel = false,
  bool noPosition = false,
  List<String>? lines,
  target.ICompletionItemForSuggestWidgetAdapter? focusedItem,
  int overwriteBefore = 0,
  int overwriteAfter = 0,
  int shiftOverwriteBefore = 0,
  int shiftOverwriteAfter = 0,
  TextReplacement? preselect,
}) {
  final _Ctx ctx = _context(
    noController: noController,
    noModel: noModel,
    noPosition: noPosition,
    lines: lines,
    focusedItem: focusedItem,
    overwriteBefore: overwriteBefore,
    overwriteAfter: overwriteAfter,
    shiftOverwriteBefore: shiftOverwriteBefore,
    shiftOverwriteAfter: shiftOverwriteAfter,
    preselect: preselect,
  );
  ctx.adapter = target.SuggestWidgetAdaptor(
    ctx.editor,
    () {
      env.preselectorCalls++;
      return ctx.preselect;
    },
    (target.SuggestItemInfo i) {
      env.accepted.add(_dumpItemInfo(i));
    },
  );
  _watch(ctx.adapter!);
  return ctx;
}

void _watch(target.SuggestWidgetAdaptor adapter) {
  adapter.onDidSelectedItemChange((dynamic e) {
    env.selectionChanges++;
  });
}

void _bind(_Ctx ctx) => ctx.controller!.fireTrigger();
void _shiftDown(_Ctx ctx) {
  ctx.editor.keyDown.fire(_KeyEvent(true));
  env.keyDowns.add(true);
}

void _shiftUp(_Ctx ctx) {
  ctx.editor.keyUp.fire(_KeyEvent(true));
  env.keyUps = 'up';
}

int _select(_Ctx ctx, List<target.ICompletionItemForSuggestWidgetAdapter> items) {
  final Object? select = ctx.controller!.selectors.first['select'];
  final int result = (select as int Function(
    Object?,
    Object?,
    List<target.ICompletionItemForSuggestWidgetAdapter>,
  ))(ctx.model, ctx.position, items);
  env.selectorResults.add(result);
  return result;
}

Map<String, Object?> _envSnap() => <String, Object?>{
  'selectionChanges': env.selectionChanges,
  'preselectorCalls': env.preselectorCalls,
  'overwriteInfoCalls': env.overwriteInfoCalls,
  'snippetAdjusts': env.snippetAdjusts,
  'accepted': env.accepted,
  'selectorResults': env.selectorResults,
  'fired': env.fired,
  'keyDowns': env.keyDowns,
  'keyUps': env.keyUps,
  'forceRenderingAbove': env.forceRenderingAbove,
  'stopForceRenderingAbove': env.stopForceRenderingAbove,
  'forceUpdates': env.forceUpdates,
  'forceUpdateTx': env.forceUpdateTx,
  'observableCreates': env.observableCreates,
  'observableNotifications': env.observableNotifications,
  'getModelCalls': env.getModelCalls,
  'getPositionCalls': env.getPositionCalls,
  'getValueInRangeCalls': env.getValueInRangeCalls,
  'focusedItemCalls': env.focusedItemCalls,
};

Map<String, Object?> _snap(
  _Ctx ctx,
  target.SuggestWidgetAdaptor adapter, [
  Map<String, Object?> extra = const <String, Object?>{},
]) {
  final Map<String, Object?> result = <String, Object?>{
    'selectorRegistrations': ctx.controller == null
        ? <Object?>[]
        : ctx.controller!.selectors
            .map((Map<String, Object?> s) => <String, Object?>{
                  'hasSelect': s['select'] is Function,
                  'priority': s['priority'],
                })
            .toList(),
    'selectedItem': _dumpItemInfo(adapter.currentSuggestItemInfo),
    'selectedItemGetter': _dumpItemInfo(adapter.selectedItem),
    'isActive': adapter.isActive,
    'isSuggestWidgetVisible': adapter.isSuggestWidgetVisible,
    'isShiftKeyPressed': adapter.isShiftKeyPressed,
  };
  result.addAll(_envSnap());
  result.addAll(extra);
  return result;
}

Map<String, Object?> _truthExpect(String name) {
  final List<dynamic> cases = _truth['cases'] as List<dynamic>;
  final Map<String, Object?> found = cases
      .cast<Map<String, Object?>>()
      .firstWhere((Map<String, Object?> c) => c['name'] == name);
  return found['expect'] as Map<String, Object?>;
}

void _check(String name, Map<String, Object?> actual) {
  expect(_norm(actual), equals(_norm(_truthExpect(name))), reason: name);
}

TextReplacement _replacement(int sl, int sc, int el, int ec, String text) =>
    TextReplacement(Range(sl, sc, el, ec), text);

void main() {
  setUp(() {
    _reset();
    target.suggestControllerGet = (Object editor) =>
        (editor as _FakeEditor).suggestController;
    target.suggestWidgetParseSnippet = _parseSnippet;
    target.snippetSessionAdjustWhitespace =
        (Object model, Position position, bool trimWhitespace, Object snippet) {
      env.snippetAdjusts.add(<String, Object?>{
        'model': (model as _FakeModel).name,
        'position': _dumpPos(position),
        'trimWhitespace': trimWhitespace,
        'text': snippet.toString(),
        'childCount': (snippet as dynamic).children.length,
      });
    };
    target.suggestWidgetObservableFromEvent =
        (Object owner, Function event, Function getValue) {
      env.observableCreates++;
      event(([Object? e]) {
        env.observableNotifications++;
      });
      return _FakeObservable((Object? arg) => getValue(arg) as Object?);
    };
  });

  test('noController', () {
    final _Ctx ctx = _fixture(noController: true);
    ctx.adapter!.forceRenderingAbove();
    ctx.adapter!.stopForceRenderingAbove();
    _check('noController', _snap(ctx, ctx.adapter!));
  });

  test('controllerConstruct', () {
    final _Ctx ctx = _fixture();
    _check('controllerConstruct', _snap(ctx, ctx.adapter!, <String, Object?>{
      'selectorCount': ctx.controller!.selectorCount,
      'triggerListeners': ctx.controller!.triggerListeners,
      'willInsertListeners': ctx.controller!.willInsertListeners,
    }));
  });

  test('showFocused', () {
    final _Ctx ctx = _fixture(
      focusedItem: _Item('const x = 1', 4),
      overwriteBefore: 2,
      overwriteAfter: 1,
      lines: <String>['', '', 'abcdef'],
    );
    _bind(ctx);
    ctx.controller!.fireShow();
    _check('showFocused', _snap(ctx, ctx.adapter!));
  });

  test('sameItemNoChange', () {
    final _Ctx ctx = _fixture(
      focusedItem: _Item('same'),
      overwriteBefore: 1,
      lines: <String>['', '', 'abcdef'],
    );
    _bind(ctx);
    ctx.controller!.fireShow();
    _bind(ctx);
    ctx.controller!.fireShow();
    ctx.controller!.fireFocus();
    _check('sameItemNoChange', _snap(ctx, ctx.adapter!));
  });

  test('shiftKeyToggle', () {
    final _Ctx ctx = _fixture(
      focusedItem: _Item('shift', 4),
      overwriteBefore: 2,
      shiftOverwriteBefore: 3,
      lines: <String>['', '', 'abcdef'],
    );
    _bind(ctx);
    ctx.controller!.fireShow();
    _shiftDown(ctx);
    _shiftDown(ctx);
    _shiftUp(ctx);
    _check('shiftKeyToggle', _snap(ctx, ctx.adapter!));
  });

  test('hideAndRefocus', () {
    final _Ctx ctx = _fixture(
      focusedItem: _Item('hide', 18),
      overwriteBefore: 1,
      lines: <String>['', '', 'abcdef'],
    );
    _bind(ctx);
    ctx.controller!.fireShow();
    ctx.controller!.fireHide();
    ctx.controller!.fireFocus();
    _check('hideAndRefocus', _snap(ctx, ctx.adapter!));
  });

  test('triggerBindsOnce', () {
    final _Ctx ctx = _fixture(
      focusedItem: _Item('once', 3),
      overwriteBefore: 1,
      lines: <String>['', '', 'abcdef'],
    );
    ctx.controller!.fireTrigger();
    ctx.controller!.fireTrigger();
    ctx.controller!.fireShow();
    _check('triggerBindsOnce', _snap(ctx, ctx.adapter!, <String, Object?>{
      'triggerListeners': ctx.controller!.triggerListeners,
      'showListeners': ctx.controller!.showListeners,
    }));
  });

  test('noFocusedItemOnShow', () {
    final _Ctx ctx = _fixture(lines: <String>['', '', 'abcdef']);
    _bind(ctx);
    ctx.controller!.fireShow();
    ctx.controller!.fireFocus();
    _check('noFocusedItemOnShow', _snap(ctx, ctx.adapter!));
  });

  test('noPosition', () {
    final _Ctx ctx = _fixture(
      noPosition: true,
      focusedItem: _Item('np', 18),
      lines: <String>['', '', 'abcdef'],
    );
    _bind(ctx);
    ctx.controller!.fireShow();
    _check('noPosition', _snap(ctx, ctx.adapter!));
  });

  test('noModel', () {
    final _Ctx ctx = _fixture(
      noModel: true,
      focusedItem: _Item('nm', 18),
    );
    _bind(ctx);
    ctx.controller!.fireShow();
    _check('noModel', _snap(ctx, ctx.adapter!));
  });

  test('willInsertNoContext', () {
    final _Ctx ctx = _fixture(noPosition: true, noModel: true);
    ctx.controller!.fireWillInsert(_Item('ignored', 18));
    _check('willInsertNoContext', _snap(ctx, ctx.adapter!));
  });

  test('willInsertAccept', () {
    final _Ctx ctx = _fixture(
      overwriteBefore: 2,
      shiftOverwriteBefore: 3,
      lines: <String>['', '', 'abcdef'],
    );
    ctx.controller!.fireWillInsert(_Item('plain'));
    _shiftDown(ctx);
    ctx.controller!.fireWillInsert(_Item('shifted', 28));
    _check('willInsertAccept', _snap(ctx, ctx.adapter!));
  });

  test('selectorNoModel', () {
    final _Ctx ctx = _fixture(
      preselect: _replacement(3, 5, 3, 5, 'x'),
    );
    final Object? select = ctx.controller!.selectors.first['select'];
    env.selectorResults.add(
      (select as int Function(
          Object?,
          Object?,
          List<target.ICompletionItemForSuggestWidgetAdapter>,
        ))(
        null,
        ctx.position,
        <target.ICompletionItemForSuggestWidgetAdapter>[_Item('a')],
      ),
    );
    _check('selectorNoModel', _snap(ctx, ctx.adapter!));
  });

  test('selectorNoPreselect', () {
    final _Ctx ctx = _fixture(overwriteBefore: 2);
    _select(ctx, <target.ICompletionItemForSuggestWidgetAdapter>[
      _Item('ab', 18)
    ]);
    _check('selectorNoPreselect', _snap(ctx, ctx.adapter!));
  });

  test('selectorPicksMaxPrefix', () {
    final _Ctx ctx = _fixture(
      preselect: _replacement(3, 5, 3, 5, 'CzzQQ'),
      overwriteBefore: 2,
    );
    _select(
      ctx,
      <String>['ab', 'abC', 'abCz', 'abCzz', 'abCzzz']
          .map((String t) => _Item(t))
          .toList(),
    );
    _check('selectorPicksMaxPrefix', _snap(ctx, ctx.adapter!));
  });

  test('selectorTieFirst', () {
    final _Ctx ctx = _fixture(
      preselect: _replacement(3, 5, 3, 5, 'CzzQQ'),
      overwriteBefore: 2,
    );
    _select(ctx, <target.ICompletionItemForSuggestWidgetAdapter>[
      _Item('abC'),
      _Item('abCz'),
      _Item('abCz'),
    ]);
    _check('selectorTieFirst', _snap(ctx, ctx.adapter!));
  });

  test('selectorShiftMode', () {
    final _Ctx ctx = _fixture(
      lines: <String>['', '', 'abcxx'],
      overwriteBefore: 2,
      shiftOverwriteBefore: 3,
      preselect: _replacement(3, 5, 3, 5, 'zQQ'),
    );
    _shiftDown(ctx);
    _select(ctx, <target.ICompletionItemForSuggestWidgetAdapter>[
      _Item('bcxz', 18)
    ]);
    _check('selectorShiftMode', _snap(ctx, ctx.adapter!));
  });

  test('snippetInsertText', () {
    final _Ctx ctx = _fixture(
      focusedItem: _Item('hello \${1:world}', 28, 4),
      overwriteBefore: 2,
      lines: <String>['', '', 'abcdef'],
    );
    _bind(ctx);
    ctx.controller!.fireShow();
    _check('snippetInsertText', _snap(ctx, ctx.adapter!));
  });

  test('snippetLarge', () {
    final _Ctx ctx = _fixture(
      focusedItem: _Item(r'$1' * 100, 28, 4),
      overwriteBefore: 1,
      lines: <String>['', '', 'abcdef'],
    );
    _bind(ctx);
    ctx.controller!.fireShow();
    _check('snippetLarge', _snap(ctx, ctx.adapter!));
  });

  test('listIncompleteChange', () {
    final _Ctx ctx = _fixture(
      focusedItem: _Item('foo', 4, 0, false),
      overwriteBefore: 1,
      lines: <String>['', '', 'abcdef'],
    );
    _bind(ctx);
    ctx.controller!.fireShow();
    ctx.controller!.focusedItem = _Item('foo', 4, 0, true);
    ctx.controller!.fireFocus();
    ctx.controller!.focusedItem = _Item('bar', 4, 0, false);
    ctx.controller!.fireFocus();
    _check('listIncompleteChange', _snap(ctx, ctx.adapter!));
  });

  test('forceRendering', () {
    final _Ctx ctx = _fixture();
    ctx.adapter!.forceRenderingAbove();
    ctx.adapter!.stopForceRenderingAbove();
    ctx.adapter!.forceRenderingAbove();
    _check('forceRendering', _snap(ctx, ctx.adapter!));
  });

  test('observableAdapter', () {
    final _Ctx ctx = _context(
      focusedItem: _Item('obs', 4),
      overwriteBefore: 1,
      lines: <String>['', '', 'abc'],
    );
    final _FakeObservableEditor editorObs = _FakeObservableEditor(ctx.editor);
    final target.ObservableSuggestWidgetAdapter obs =
        target.ObservableSuggestWidgetAdapter(
      editorObs,
      (target.SuggestItemInfo i) {
        env.accepted.add(_dumpItemInfo(i));
      },
      () {
        env.preselectorCalls++;
        return ctx.preselect;
      },
    );
    _watch(obs.suggestWidgetAdaptor);
    _bind(ctx);
    ctx.controller!.fireShow();
    final Object? observableSelectedItem =
        _dumpItemInfo((obs.selectedItem as dynamic).get() as target.SuggestItemInfo?);
    ctx.controller!.fireWillInsert(_Item('accepted'));
    obs.forceRenderingAbove();
    obs.stopForceRenderingAbove();
    _check(
      'observableAdapter',
      _snap(ctx, obs.suggestWidgetAdaptor, <String, Object?>{
        'observableSelectedItem': observableSelectedItem,
      }),
    );
  });
}
