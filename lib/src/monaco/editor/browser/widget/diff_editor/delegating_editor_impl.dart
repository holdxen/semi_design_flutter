// 1:1 port of vscode/src/vs/editor/browser/widget/diff_editor/delegatingEditorImpl.ts
// File-local carriers and replay configurators mirror the truth harness seams.

import '../../../../base/common/event.dart' show Emitter, Event;
import '../../../../base/common/lifecycle.dart' show Disposable;
import '../../../common/config/editor_options.dart' show IEditorOptions;
import '../../../common/core/2d/dimension.dart' show IDimension;
import '../../../common/core/position.dart' show IPosition, Position;
import '../../../common/core/range.dart' show IRange, Range;
import '../../../common/core/selection.dart' show ISelection, Selection;
import '../../../common/editor_common.dart' show ScrollType;

/// Narrow carrier for the erased `IEditor` interface.
abstract class IEditorForDelegatingEditor {}
typedef IEditor = IEditorForDelegatingEditor;

/// Narrow carrier for the erased `IEditorModel` interface.
abstract class IEditorModelForDelegatingEditor {}
typedef IEditorModel = IEditorModelForDelegatingEditor;

/// Narrow carrier for the erased `IEditorViewState` interface.
abstract class IEditorViewStateForDelegatingEditor {}
typedef IEditorViewState = IEditorViewStateForDelegatingEditor;

/// Narrow carrier for the erased `IDiffEditorViewModel` interface.
abstract class IDiffEditorViewModelForDelegatingEditor {}
typedef IDiffEditorViewModel = IDiffEditorViewModelForDelegatingEditor;

/// Narrow carrier for the erased `IEditorAction` interface.
abstract class IEditorActionForDelegatingEditor {}
typedef IEditorAction = IEditorActionForDelegatingEditor;

/// Narrow carrier for the erased `IEditorDecorationsCollection` interface.
abstract class IEditorDecorationsCollectionForDelegatingEditor {}
typedef IEditorDecorationsCollection = IEditorDecorationsCollectionForDelegatingEditor;

/// Narrow carrier for the erased `IModelDeltaDecoration` interface.
abstract class IModelDeltaDecorationForDelegatingEditor {}
typedef IModelDeltaDecoration = IModelDeltaDecorationForDelegatingEditor;

/// Narrow carrier for the erased `IModelDecorationsChangeAccessor` interface.
abstract class IModelDecorationsChangeAccessorForDelegatingEditor {}
typedef IModelDecorationsChangeAccessor = IModelDecorationsChangeAccessorForDelegatingEditor;

/// Narrow carrier for the erased `CodeEditorWidget` target.
abstract class CodeEditorWidgetForDelegatingEditor {
  int getVisibleColumnFromPosition(IPosition position);
  int getStatusbarColumn(IPosition position);
  Position? getPosition();
  void setPosition(IPosition position, String source);
  void revealLine(int lineNumber, int scrollType);
  void revealLineInCenter(int lineNumber, int scrollType);
  void revealLineInCenterIfOutsideViewport(int lineNumber, int scrollType);
  void revealLineNearTop(int lineNumber, int scrollType);
  void revealPosition(IPosition position, int scrollType);
  void revealPositionInCenter(IPosition position, int scrollType);
  void revealPositionInCenterIfOutsideViewport(IPosition position, int scrollType);
  void revealPositionNearTop(IPosition position, int scrollType);
  Selection? getSelection();
  List<Selection>? getSelections();
  void setSelection(Object? something, String source);
  void setSelections(List<ISelection> ranges, String source);
  void revealLines(int startLineNumber, int endLineNumber, int scrollType);
  void revealLinesInCenter(int startLineNumber, int endLineNumber, int scrollType);
  void revealLinesInCenterIfOutsideViewport(int startLineNumber, int endLineNumber, int scrollType);
  void revealLinesNearTop(int startLineNumber, int endLineNumber, int scrollType);
  void revealRange(IRange range, int scrollType, bool revealVerticalInCenter, bool revealHorizontal);
  void revealRangeInCenter(IRange range, int scrollType);
  void revealRangeInCenterIfOutsideViewport(IRange range, int scrollType);
  void revealRangeNearTop(IRange range, int scrollType);
  void revealRangeNearTopIfOutsideViewport(IRange range, int scrollType);
  void revealRangeAtTop(IRange range, int scrollType);
  List<IEditorAction> getSupportedActions();
  void focus();
  void trigger(String? source, String handlerId, Object? payload);
  IEditorDecorationsCollection createDecorationsCollection(List<IModelDeltaDecoration>? decorations);
  T? changeDecorations<T>(T Function(IModelDecorationsChangeAccessor accessor) callback);
}

typedef CodeEditorWidget = CodeEditorWidgetForDelegatingEditor;

abstract class DelegatingEditor extends Disposable implements IEditor {
  static int idCounter = 0;
  final int _id = ++DelegatingEditor.idCounter;

  late final Emitter<void> _onDidDispose;
  late final Event<void> onDidDispose;

  DelegatingEditor() {
    _onDidDispose = register(Emitter<void>());
    onDidDispose = _onDidDispose.event;
  }

  CodeEditorWidget get _targetEditor;

  String getId() => '${getEditorType()}:v2:$_id';

  String getEditorType();
  void updateOptions(IEditorOptions newOptions);
  void onVisible();
  void onHide();
  void layout([IDimension? dimension]);
  bool hasTextFocus();
  IEditorViewState? saveViewState();
  void restoreViewState(IEditorViewState? state);
  IEditorModel? getModel();
  void setModel(Object? model);

  int getVisibleColumnFromPosition(IPosition position) =>
      _targetEditor.getVisibleColumnFromPosition(position);

  int getStatusbarColumn(IPosition position) =>
      _targetEditor.getStatusbarColumn(position);

  Position? getPosition() => _targetEditor.getPosition();

  void setPosition(IPosition position, [String source = 'api']) =>
      _targetEditor.setPosition(position, source);

  void revealLine(int lineNumber, [int scrollType = ScrollType.Smooth]) =>
      _targetEditor.revealLine(lineNumber, scrollType);

  void revealLineInCenter(int lineNumber, [int scrollType = ScrollType.Smooth]) =>
      _targetEditor.revealLineInCenter(lineNumber, scrollType);

  void revealLineInCenterIfOutsideViewport(int lineNumber,
          [int scrollType = ScrollType.Smooth]) =>
      _targetEditor.revealLineInCenterIfOutsideViewport(lineNumber, scrollType);

  void revealLineNearTop(int lineNumber, [int scrollType = ScrollType.Smooth]) =>
      _targetEditor.revealLineNearTop(lineNumber, scrollType);

  void revealPosition(IPosition position, [int scrollType = ScrollType.Smooth]) =>
      _targetEditor.revealPosition(position, scrollType);

  void revealPositionInCenter(IPosition position,
          [int scrollType = ScrollType.Smooth]) =>
      _targetEditor.revealPositionInCenter(position, scrollType);

  void revealPositionInCenterIfOutsideViewport(IPosition position,
          [int scrollType = ScrollType.Smooth]) =>
      _targetEditor.revealPositionInCenterIfOutsideViewport(position, scrollType);

  void revealPositionNearTop(IPosition position,
          [int scrollType = ScrollType.Smooth]) =>
      _targetEditor.revealPositionNearTop(position, scrollType);

  Selection? getSelection() => _targetEditor.getSelection();

  List<Selection>? getSelections() => _targetEditor.getSelections();

  void setSelection(Object? something, [String source = 'api']) =>
      _targetEditor.setSelection(something, source);

  void setSelections(List<ISelection> ranges, [String source = 'api']) =>
      _targetEditor.setSelections(ranges, source);

  void revealLines(int startLineNumber, int endLineNumber,
          [int scrollType = ScrollType.Smooth]) =>
      _targetEditor.revealLines(startLineNumber, endLineNumber, scrollType);

  void revealLinesInCenter(int startLineNumber, int endLineNumber,
          [int scrollType = ScrollType.Smooth]) =>
      _targetEditor.revealLinesInCenter(startLineNumber, endLineNumber, scrollType);

  void revealLinesInCenterIfOutsideViewport(int startLineNumber, int endLineNumber,
          [int scrollType = ScrollType.Smooth]) =>
      _targetEditor.revealLinesInCenterIfOutsideViewport(
          startLineNumber, endLineNumber, scrollType);

  void revealLinesNearTop(int startLineNumber, int endLineNumber,
          [int scrollType = ScrollType.Smooth]) =>
      _targetEditor.revealLinesNearTop(startLineNumber, endLineNumber, scrollType);

  void revealRange(IRange range,
          [int scrollType = ScrollType.Smooth,
          bool revealVerticalInCenter = false,
          bool revealHorizontal = true]) =>
      _targetEditor.revealRange(
          range, scrollType, revealVerticalInCenter, revealHorizontal);

  void revealRangeInCenter(IRange range, [int scrollType = ScrollType.Smooth]) =>
      _targetEditor.revealRangeInCenter(range, scrollType);

  void revealRangeInCenterIfOutsideViewport(IRange range,
          [int scrollType = ScrollType.Smooth]) =>
      _targetEditor.revealRangeInCenterIfOutsideViewport(range, scrollType);

  void revealRangeNearTop(IRange range, [int scrollType = ScrollType.Smooth]) =>
      _targetEditor.revealRangeNearTop(range, scrollType);

  void revealRangeNearTopIfOutsideViewport(IRange range,
          [int scrollType = ScrollType.Smooth]) =>
      _targetEditor.revealRangeNearTopIfOutsideViewport(range, scrollType);

  void revealRangeAtTop(IRange range, [int scrollType = ScrollType.Smooth]) =>
      _targetEditor.revealRangeAtTop(range, scrollType);

  List<IEditorAction> getSupportedActions() =>
      _targetEditor.getSupportedActions();

  void focus() => _targetEditor.focus();

  void trigger(String? source, String handlerId, Object? payload) =>
      _targetEditor.trigger(source, handlerId, payload);

  IEditorDecorationsCollection createDecorationsCollection(
          [List<IModelDeltaDecoration>? decorations]) =>
      _targetEditor.createDecorationsCollection(decorations);

  T? changeDecorations<T>(
          T Function(IModelDecorationsChangeAccessor accessor) callback) =>
      _targetEditor.changeDecorations<T>(callback);
}

// --- replay configurators ---------------------------------------------------

class _ReplayState {
  final List<Object?> ids = <Object?>[];
  final List<Object?> registered = <Object?>[];
  final List<Object?> disposed = <Object?>[];
  final List<Object?> events = <Object?>[];
  final List<Object?> subscriptions = <Object?>[];
  final List<Object?> targetCalls = <Object?>[];
  final List<Object?> results = <Object?>[];
  Map<String, dynamic> returns = <String, dynamic>{};
}

class _JsonCarrier
    implements
        IEditorActionForDelegatingEditor,
        IEditorDecorationsCollectionForDelegatingEditor,
        IEditorModelForDelegatingEditor,
        IEditorViewStateForDelegatingEditor,
        IModelDecorationsChangeAccessorForDelegatingEditor {
  _JsonCarrier(this.json);
  final Object? json;
}

class _DeltaDecoration implements IModelDeltaDecorationForDelegatingEditor {
  _DeltaDecoration(this.range, this.options);
  final IRange range;
  final Object? options;
}

Map<String, dynamic> _asMap(Object? value) =>
    (value as Map).cast<String, dynamic>();

List<Object?> _asList(Object? value) => (value as List).cast<Object?>();

Object? _stable(Object? value) {
  if (value == null) return null;
  if (value is bool || value is num || value is String) return value;
  if (value is _JsonCarrier) return _stable(value.json);
  if (value is _DeltaDecoration) {
    return <String, Object?>{
      'options': _stable(value.options),
      'range': _stable(value.range),
    };
  }
  if (value is Position) {
    return <String, Object?>{
      'column': value.column,
      'lineNumber': value.lineNumber,
    };
  }
  if (value is Range) {
    return <String, Object?>{
      'endColumn': value.endColumn,
      'endLineNumber': value.endLineNumber,
      'startColumn': value.startColumn,
      'startLineNumber': value.startLineNumber,
    };
  }
  if (value is Map) {
    final List<String> keys =
        value.keys.map((Object? k) => k.toString()).toList()..sort();
    return <String, Object?>{
      for (final String key in keys) key: _stable(value[key]),
    };
  }
  if (value is List) return value.map(_stable).toList();
  return value.toString();
}

Position _positionOf(Object? spec) {
  final Map<String, dynamic> map = _asMap(spec);
  return Position(map['lineNumber'] as int, map['column'] as int);
}

Range _rangeOf(Object? spec) {
  final Map<String, dynamic> map = _asMap(spec);
  return Range(map['startLineNumber'] as int, map['startColumn'] as int,
      map['endLineNumber'] as int, map['endColumn'] as int);
}

Selection _selectionOf(Object? spec) {
  final Map<String, dynamic> map = _asMap(spec);
  return Selection(map['startLineNumber'] as int, map['startColumn'] as int,
      map['endLineNumber'] as int, map['endColumn'] as int);
}

List<Selection> _selectionListOf(Object? spec) =>
    _asList(spec).map(_selectionOf).toList();

List<IModelDeltaDecoration> _deltaDecorationsOf(Object? spec) =>
    _asList(spec).map((Object? raw) {
      final Map<String, dynamic> map = _asMap(raw);
      return _DeltaDecoration(_rangeOf(map['range']), map['options']);
    }).toList();

class _ReplayTarget implements CodeEditorWidgetForDelegatingEditor {
  _ReplayTarget(this._state);

  final _ReplayState _state;

  void _rec(String method, List<Object?> args) {
    _state.targetCalls
        .add(<Object?>[method, args.map(_stable).toList()]);
  }

  Object? _ret(String method) => _state.returns[method];

  @override
  int getVisibleColumnFromPosition(IPosition position) {
    _rec('getVisibleColumnFromPosition', <Object?>[position]);
    return _ret('getVisibleColumnFromPosition') as int;
  }

  @override
  int getStatusbarColumn(IPosition position) {
    _rec('getStatusbarColumn', <Object?>[position]);
    return _ret('getStatusbarColumn') as int;
  }

  @override
  Position? getPosition() {
    _rec('getPosition', const <Object?>[]);
    final Object? raw = _ret('getPosition');
    return raw == null ? null : _positionOf(raw);
  }

  @override
  void setPosition(IPosition position, String source) {
    _rec('setPosition', <Object?>[position, source]);
  }

  @override
  void revealLine(int lineNumber, int scrollType) {
    _rec('revealLine', <Object?>[lineNumber, scrollType]);
  }

  @override
  void revealLineInCenter(int lineNumber, int scrollType) {
    _rec('revealLineInCenter', <Object?>[lineNumber, scrollType]);
  }

  @override
  void revealLineInCenterIfOutsideViewport(int lineNumber, int scrollType) {
    _rec('revealLineInCenterIfOutsideViewport', <Object?>[lineNumber, scrollType]);
  }

  @override
  void revealLineNearTop(int lineNumber, int scrollType) {
    _rec('revealLineNearTop', <Object?>[lineNumber, scrollType]);
  }

  @override
  void revealPosition(IPosition position, int scrollType) {
    _rec('revealPosition', <Object?>[position, scrollType]);
  }

  @override
  void revealPositionInCenter(IPosition position, int scrollType) {
    _rec('revealPositionInCenter', <Object?>[position, scrollType]);
  }

  @override
  void revealPositionInCenterIfOutsideViewport(IPosition position, int scrollType) {
    _rec('revealPositionInCenterIfOutsideViewport', <Object?>[position, scrollType]);
  }

  @override
  void revealPositionNearTop(IPosition position, int scrollType) {
    _rec('revealPositionNearTop', <Object?>[position, scrollType]);
  }

  @override
  Selection? getSelection() {
    _rec('getSelection', const <Object?>[]);
    final Object? raw = _ret('getSelection');
    return raw == null ? null : _selectionOf(raw);
  }

  @override
  List<Selection>? getSelections() {
    _rec('getSelections', const <Object?>[]);
    final Object? raw = _ret('getSelections');
    return raw == null ? null : _selectionListOf(raw);
  }

  @override
  void setSelection(Object? something, String source) {
    _rec('setSelection', <Object?>[something, source]);
  }

  @override
  void setSelections(List<ISelection> ranges, String source) {
    _rec('setSelections', <Object?>[ranges, source]);
  }

  @override
  void revealLines(int startLineNumber, int endLineNumber, int scrollType) {
    _rec('revealLines', <Object?>[startLineNumber, endLineNumber, scrollType]);
  }

  @override
  void revealLinesInCenter(int startLineNumber, int endLineNumber, int scrollType) {
    _rec('revealLinesInCenter', <Object?>[startLineNumber, endLineNumber, scrollType]);
  }

  @override
  void revealLinesInCenterIfOutsideViewport(
      int startLineNumber, int endLineNumber, int scrollType) {
    _rec('revealLinesInCenterIfOutsideViewport',
        <Object?>[startLineNumber, endLineNumber, scrollType]);
  }

  @override
  void revealLinesNearTop(int startLineNumber, int endLineNumber, int scrollType) {
    _rec('revealLinesNearTop', <Object?>[startLineNumber, endLineNumber, scrollType]);
  }

  @override
  void revealRange(IRange range, int scrollType, bool revealVerticalInCenter,
      bool revealHorizontal) {
    _rec('revealRange',
        <Object?>[range, scrollType, revealVerticalInCenter, revealHorizontal]);
  }

  @override
  void revealRangeInCenter(IRange range, int scrollType) {
    _rec('revealRangeInCenter', <Object?>[range, scrollType]);
  }

  @override
  void revealRangeInCenterIfOutsideViewport(IRange range, int scrollType) {
    _rec('revealRangeInCenterIfOutsideViewport', <Object?>[range, scrollType]);
  }

  @override
  void revealRangeNearTop(IRange range, int scrollType) {
    _rec('revealRangeNearTop', <Object?>[range, scrollType]);
  }

  @override
  void revealRangeNearTopIfOutsideViewport(IRange range, int scrollType) {
    _rec('revealRangeNearTopIfOutsideViewport', <Object?>[range, scrollType]);
  }

  @override
  void revealRangeAtTop(IRange range, int scrollType) {
    _rec('revealRangeAtTop', <Object?>[range, scrollType]);
  }

  @override
  List<IEditorAction> getSupportedActions() {
    _rec('getSupportedActions', const <Object?>[]);
    return _asList(_ret('getSupportedActions'))
        .map((Object? e) => _JsonCarrier(e) as IEditorAction)
        .toList();
  }

  @override
  void focus() {
    _rec('focus', const <Object?>[]);
  }

  @override
  void trigger(String? source, String handlerId, Object? payload) {
    _rec('trigger', <Object?>[source, handlerId, payload]);
  }

  @override
  IEditorDecorationsCollection createDecorationsCollection(
      List<IModelDeltaDecoration>? decorations) {
    _rec('createDecorationsCollection', <Object?>[decorations]);
    return _JsonCarrier(_ret('createDecorationsCollection'))
        as IEditorDecorationsCollection;
  }

  @override
  T? changeDecorations<T>(
      T Function(IModelDecorationsChangeAccessor accessor) callback) {
    _rec('changeDecorations', const <Object?>['<callback>']);
    return callback(_JsonCarrier(<String, Object?>{'kind': 'accessor'})
        as IModelDecorationsChangeAccessor);
  }
}

class _ReplayConcrete extends DelegatingEditor {
  _ReplayConcrete(this._type, this._state);

  final String _type;
  final _ReplayState _state;
  late final CodeEditorWidget _target = _ReplayTarget(_state);

  @override
  CodeEditorWidget get _targetEditor => _target;

  @override
  String getEditorType() => _type;

  @override
  void updateOptions(IEditorOptions newOptions) {}

  @override
  void onVisible() {}

  @override
  void onHide() {}

  @override
  void layout([IDimension? dimension]) {}

  @override
  bool hasTextFocus() => false;

  @override
  IEditorViewState? saveViewState() => null;

  @override
  void restoreViewState(IEditorViewState? state) {}

  @override
  IEditorModel? getModel() => null;

  @override
  void setModel(Object? model) {}
}

const Set<String> _resultMethods = <String>{
  'getId',
  'getVisibleColumnFromPosition',
  'getStatusbarColumn',
  'getPosition',
  'getSelection',
  'getSelections',
  'getSupportedActions',
  'createDecorationsCollection',
  'changeDecorations',
};

Map<String, Object?> _snapshot(_ReplayState state, String label) =>
    <String, Object?>{
      'label': label,
      'ids': state.ids.toList(),
      'registered': state.registered.toList(),
      'disposed': state.disposed.toList(),
      'events': state.events.toList(),
      'subscriptions': state.subscriptions.toList(),
      'targetCalls': state.targetCalls.map(_stable).toList(),
      'results': state.results.map(_stable).toList(),
    };

void _resetStep(_ReplayState state) {
  state.ids.clear();
  state.registered.clear();
  state.disposed.clear();
  state.events.clear();
  state.subscriptions.clear();
  state.targetCalls.clear();
  state.results.clear();
}

void _applyStep(
    Map<String, dynamic> step, _ReplayState state, List<_ReplayConcrete> instances) {
  if (step.containsKey('create')) {
    final _ReplayConcrete instance =
        _ReplayConcrete(step['create'] as String, state);
    instances.add(instance);
    state.registered.add('Emitter');
    state.ids.add(instance._id);
    state.results.add(instance.getId());
    return;
  }
  if (step.containsKey('subscribe')) {
    final int at = step['subscribe'] as int;
    instances[at].onDidDispose((Object? e) => state.events.add('onDidDispose'));
    state.subscriptions.add(at);
    return;
  }
  if (step.containsKey('fire')) {
    instances[step['fire'] as int]._onDidDispose.fire(null);
    return;
  }
  if (step.containsKey('dispose')) {
    instances[step['dispose'] as int].dispose();
    state.disposed.add('Emitter');
    return;
  }
  if (!step.containsKey('call')) return;

  final Map<String, dynamic> call = _asMap(step['call']);
  final _ReplayConcrete instance = instances[call['at'] as int];
  final String method = call['method'] as String;
  final List<Object?> args = _asList(call['args']);
  Object? result;
  switch (method) {
    case 'getId':
      result = instance.getId();
      break;
    case 'getVisibleColumnFromPosition':
      result = instance.getVisibleColumnFromPosition(_positionOf(args[0]));
      break;
    case 'getStatusbarColumn':
      result = instance.getStatusbarColumn(_positionOf(args[0]));
      break;
    case 'getPosition':
      result = instance.getPosition();
      break;
    case 'setPosition':
      instance.setPosition(_positionOf(args[0]),
          args.length > 1 ? args[1] as String : 'api');
      break;
    case 'revealLine':
      instance.revealLine(args[0] as int,
          args.length > 1 ? args[1] as int : ScrollType.Smooth);
      break;
    case 'revealLineInCenter':
      instance.revealLineInCenter(args[0] as int,
          args.length > 1 ? args[1] as int : ScrollType.Smooth);
      break;
    case 'revealLineInCenterIfOutsideViewport':
      instance.revealLineInCenterIfOutsideViewport(args[0] as int,
          args.length > 1 ? args[1] as int : ScrollType.Smooth);
      break;
    case 'revealLineNearTop':
      instance.revealLineNearTop(args[0] as int,
          args.length > 1 ? args[1] as int : ScrollType.Smooth);
      break;
    case 'revealPosition':
      instance.revealPosition(_positionOf(args[0]),
          args.length > 1 ? args[1] as int : ScrollType.Smooth);
      break;
    case 'revealPositionInCenter':
      instance.revealPositionInCenter(_positionOf(args[0]),
          args.length > 1 ? args[1] as int : ScrollType.Smooth);
      break;
    case 'revealPositionInCenterIfOutsideViewport':
      instance.revealPositionInCenterIfOutsideViewport(_positionOf(args[0]),
          args.length > 1 ? args[1] as int : ScrollType.Smooth);
      break;
    case 'revealPositionNearTop':
      instance.revealPositionNearTop(_positionOf(args[0]),
          args.length > 1 ? args[1] as int : ScrollType.Smooth);
      break;
    case 'getSelection':
      result = instance.getSelection();
      break;
    case 'getSelections':
      result = instance.getSelections();
      break;
    case 'setSelection':
      instance.setSelection(_selectionOf(args[0]),
          args.length > 1 ? args[1] as String : 'api');
      break;
    case 'setSelections':
      instance.setSelections(_selectionListOf(args[0]),
          args.length > 1 ? args[1] as String : 'api');
      break;
    case 'revealLines':
      instance.revealLines(args[0] as int, args[1] as int,
          args.length > 2 ? args[2] as int : ScrollType.Smooth);
      break;
    case 'revealLinesInCenter':
      instance.revealLinesInCenter(args[0] as int, args[1] as int,
          args.length > 2 ? args[2] as int : ScrollType.Smooth);
      break;
    case 'revealLinesInCenterIfOutsideViewport':
      instance.revealLinesInCenterIfOutsideViewport(args[0] as int, args[1] as int,
          args.length > 2 ? args[2] as int : ScrollType.Smooth);
      break;
    case 'revealLinesNearTop':
      instance.revealLinesNearTop(args[0] as int, args[1] as int,
          args.length > 2 ? args[2] as int : ScrollType.Smooth);
      break;
    case 'revealRange':
      instance.revealRange(
        _rangeOf(args[0]),
        args.length > 1 ? args[1] as int : ScrollType.Smooth,
        args.length > 2 ? args[2] as bool : false,
        args.length > 3 ? args[3] as bool : true,
      );
      break;
    case 'revealRangeInCenter':
      instance.revealRangeInCenter(_rangeOf(args[0]),
          args.length > 1 ? args[1] as int : ScrollType.Smooth);
      break;
    case 'revealRangeInCenterIfOutsideViewport':
      instance.revealRangeInCenterIfOutsideViewport(_rangeOf(args[0]),
          args.length > 1 ? args[1] as int : ScrollType.Smooth);
      break;
    case 'revealRangeNearTop':
      instance.revealRangeNearTop(_rangeOf(args[0]),
          args.length > 1 ? args[1] as int : ScrollType.Smooth);
      break;
    case 'revealRangeNearTopIfOutsideViewport':
      instance.revealRangeNearTopIfOutsideViewport(_rangeOf(args[0]),
          args.length > 1 ? args[1] as int : ScrollType.Smooth);
      break;
    case 'revealRangeAtTop':
      instance.revealRangeAtTop(_rangeOf(args[0]),
          args.length > 1 ? args[1] as int : ScrollType.Smooth);
      break;
    case 'getSupportedActions':
      result = instance.getSupportedActions();
      break;
    case 'focus':
      instance.focus();
      break;
    case 'trigger':
      instance.trigger(args[0] as String?, args[1] as String, args[2]);
      break;
    case 'createDecorationsCollection':
      result = args.isEmpty
          ? instance.createDecorationsCollection()
          : instance.createDecorationsCollection(_deltaDecorationsOf(args[0]));
      break;
    case 'changeDecorations':
      result = instance.changeDecorations<Object?>((_) => call['callbackResult']);
      break;
    default:
      throw StateError('unsupported method $method');
  }
  if (_resultMethods.contains(method)) state.results.add(_stable(result));
}

Map<String, Object?> _runScenario(Map<String, dynamic> config) {
  DelegatingEditor.idCounter = 0;
  final _ReplayState state = _ReplayState()
    ..returns = _asMap(config['returns']);
  final List<_ReplayConcrete> instances = <_ReplayConcrete>[];
  final List<Object?> snapshots = <Object?>[_snapshot(state, 'init')];
  for (final Object? rawStep in _asList(config['steps'])) {
    final Map<String, dynamic> step = _asMap(rawStep);
    _applyStep(step, state, instances);
    snapshots.add(_snapshot(state, step['label'] as String));
    _resetStep(state);
  }
  return <String, Object?>{'snapshots': snapshots};
}

Map<String, Object?> replayScenario(
    String category, Map<String, dynamic> config) {
  switch (category) {
    case 'meta':
      return <String, Object?>{
        'exports': <Object?>['DelegatingEditor'],
      };
    case 'scenario':
      return _runScenario(config);
    default:
      throw StateError('unknown category $category');
  }
}
