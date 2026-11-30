// ---------------------------------------------------------------------------
// Generated from vscode/src/vs/editor/contrib/find/test/browser/
// findModel.test.ts @bfbf12b (batch852, record-replay).
// Do not edit by hand - regenerate with tool/ts2dart/_gen_batch852.py.
//
// The official 44 test cases were executed against the REAL TypeScript
// FindModelBoundToEditorModel + FindReplaceState + FindDecorations +
// TestCodeEditor (no View) + Real TextModel/PieceTreeTextBufferBuilder +
// REAL replace commands. Every test-level operation and the state observed
// right after it were recorded in
// lib/src/monaco/editor/contrib/find/test/browser/findModel.test.dart
// (`findModelTruthJson`).
//
// This file replays that trace against the REAL ported find contribution:
// FindModelBoundToEditorModel / FindReplaceState / FindDecorations /
// TextModel / PieceTreeTextBufferBuilder and the REAL ReplaceCommand /
// ReplaceAllCommand / ReplaceCommandThatPreservesSelection via a fake editor
// that mirrors the TestCodeEditor surface used by findModel and executes
// commands through the real TextModel edit/undo stack. No expectation is
// hard-coded here: every recorded snapshot is compared field by field.
//
// Fake-editor adaptations (no contribution logic is reimplemented):
//   - decoration option maps are converted to IModelDecorationOptions before
//     reaching the real TextModel change accessor (the ported FindDecorations
//     uses the repo's erased map convention).
//   - command execution follows the real CodeEditor `executeCommand` path:
//     command builder -> TextModel.pushEditOperations -> command
//     computeCursorState, using tracked ranges (`setTrackedRange`) exactly as
//     the real cursor does for ReplaceAll / ReplaceCommandThatPreservesSelection.
//   - the model transaction identifier is not needed (single selection).
//   - cleanup after the final snapshot disposes model/state/findModel so no
//     deferred RunOnceScheduler timer leaks (the official suite does the same
//     via ensureNoDisposablesAreLeakedInTestSuite).
// ---------------------------------------------------------------------------

// ignore_for_file: avoid_print, non_constant_identifier_names

import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/src/monaco/base/common/event.dart'
    show Emitter, Event;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/base/common/uri.dart' show URI;
import 'package:semi_design_flutter/src/monaco/editor/common/commands/command_interfaces.dart'
    show
        ICommand,
        ICursorStateComputerData,
        IEditOperationBuilder,
        ITextModelForCommand,
        ITokenizationForCommand;
import 'package:semi_design_flutter/src/monaco/editor/common/config/editor_options.dart'
    show EditorOption;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show IRange, Range;
import 'package:semi_design_flutter/src/monaco/editor/common/core/selection.dart'
    show Selection, SelectionDirection;
import 'package:semi_design_flutter/src/monaco/editor/common/core/word_helper.dart'
    show USUAL_WORD_SEPARATORS;
import 'package:semi_design_flutter/src/monaco/editor/common/cursor_events.dart'
    show CursorChangeReason;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language.dart'
    show ILanguageServiceType;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language_configuration.dart'
    show LanguageConfiguration;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language_configuration_registry.dart'
    show
        ILanguageConfigurationServiceForRegistry,
        LanguageConfigurationRegistry,
        LanguageConfigurationServiceChangeEvent,
        ResolvedLanguageConfiguration;
import 'package:semi_design_flutter/src/monaco/editor/common/model.dart'
    show TrackedRangeStickiness;
import 'package:semi_design_flutter/src/monaco/editor/common/model/piece_tree_text_buffer/piece_tree_text_buffer_builder.dart'
    show PieceTreeTextBufferBuilder;
import 'package:semi_design_flutter/src/monaco/editor/common/model/text_model.dart'
    show
        IModelDecorationOptions,
        IModelDecorationsChangeAccessor,
        IModelDeltaDecoration,
        IIdentifiedSingleEditOperation,
        ModelDecorationOptions,
        TextModel;
import 'package:semi_design_flutter/src/monaco/editor/common/tokens/line_tokens.dart'
    show ILanguageIdCodec;
import 'package:semi_design_flutter/src/monaco/editor/contrib/find/browser/find_model.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/find/browser/find_state.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/find/test/browser/find_model.test.dart'
    show
        FindModelTestCase,
        FindModelTestOp,
        FindModelTestRun,
        findModelTestCases;
import 'package:semi_design_flutter/src/monaco/platform/instantiation/common/instantiation.dart'
    show IInstantiationServiceType;
import 'package:semi_design_flutter/src/monaco/platform/undo_redo/common/undo_redo_service.dart'
    show UndoRedoService;

void main() {
  for (final FindModelTestCase testCase in findModelTestCases) {
    test(testCase.name, () => _runCase(testCase));
  }
}

void _runCase(FindModelTestCase c) {
  for (int runIndex = 0; runIndex < c.runs.length; runIndex++) {
    _runSingle(c.name, runIndex, c.runs[runIndex]);
  }
}

void _runSingle(String caseName, int runIndex, FindModelTestRun run) {
  final String label = '$caseName / run $runIndex';

  final TextModel model = _createModel(run.fixture);
  final _FakeEditor editor = _FakeEditor(model);

  FindReplaceState<Object>? state;
  FindModelBoundToEditorModel? findModel;

  try {
    _expectSnapshot(editor, state, label + ' / initial', run.initial);

    final List<FindModelTestOp> ops = run.ops;
    for (int i = 0; i < ops.length; i++) {
      final FindModelTestOp op = ops[i];
      final Map<String, Object?> opDesc = op.op;
      final Map<String, Object?> expected = op.state;
      switch (opDesc['op'] as String) {
        case 'construct':
          final String what = opDesc['what'] as String;
          if (what == 'FindReplaceState') {
            state = FindReplaceState<Object>();
          } else if (what == 'FindModelBoundToEditorModel') {
            findModel = FindModelBoundToEditorModel(editor, state!);
          } else {
            fail('$label / op $i: unknown construct $what');
          }
          break;
        case 'change':
          final Map<String, Object?> patch =
              (opDesc['patch'] as Map).cast<String, Object?>();
          state!.change(
            _newState(patch),
            opDesc['moveCursor'] as bool,
            opDesc['updateHistory'] as bool? ?? true,
          );
          break;
        case 'moveToNextMatch':
          findModel!.moveToNextMatch();
          break;
        case 'moveToPrevMatch':
          findModel!.moveToPrevMatch();
          break;
        case 'moveToMatch':
          findModel!.moveToMatch(opDesc['index'] as int);
          break;
        case 'replace':
          findModel!.replace();
          break;
        case 'replaceAll':
          findModel!.replaceAll();
          break;
        case 'selectAllMatches':
          findModel!.selectAllMatches();
          break;
        case 'dispose':
          final String what = opDesc['what'] as String;
          if (what == 'FindModelBoundToEditorModel') {
            findModel?.dispose();
          } else if (what == 'FindReplaceState') {
            state?.dispose();
          } else {
            fail('$label / op $i: unknown dispose $what');
          }
          break;
        case 'setPosition':
          final List<Object?> p = (opDesc['position'] as List).cast<Object?>();
          editor.setPosition(Position(p[0] as int, p[1] as int));
          break;
        case 'setSelection':
          final List<Object?> r = (opDesc['range'] as List).cast<Object?>();
          editor.setSelection(Range(r[0] as int, r[1] as int, r[2] as int, r[3] as int));
          break;
        case 'trigger':
          final List<Object?> p = (opDesc['position'] as List).cast<Object?>();
          editor.trigger(opDesc['source'] as String?, opDesc['handlerId'] as String,
              <String, Object?>{'position': Position(p[0] as int, p[1] as int)});
          break;
        case 'setValue':
          model.setValue(opDesc['text'] as String);
          break;
        default:
          fail('$label / op $i: unknown op ${opDesc['op']}');
      }
      _expectSnapshot(editor, state, '$label / op $i (${opDesc['op']})',
          expected);
    }

    _expectSnapshot(editor, state, label + ' / final', run.finalState);
  } finally {
    // Official teardown (ensureNoDisposablesAreLeakedInTestSuite) disposes the
    // registered find model/state after the run; do the same here after the
    // final snapshot so pending schedulers are cancelled.
    try {
      findModel?.dispose();
    } catch (_) {}
    try {
      state?.dispose();
    } catch (_) {}
    editor.dispose();
    try {
      model.dispose();
    } catch (_) {}
  }
}

NewFindReplaceState<Object> _newState(Map<String, Object?> patch) {
  final bool hasScope = patch.containsKey('searchScope');
  final List<Object?>? rawScope =
      hasScope ? (patch['searchScope'] as List?)?.cast<Object?>() : null;
  return NewFindReplaceState<Object>(
    searchString: patch['searchString'] as String?,
    replaceString: patch['replaceString'] as String?,
    isRegex: patch['isRegex'] as bool?,
    wholeWord: patch['wholeWord'] as bool?,
    matchCase: patch['matchCase'] as bool?,
    preserveCase: patch['preserveCase'] as bool?,
    loop: patch['loop'] as bool?,
    searchScope: rawScope == null
        ? null
        : rawScope
            .map((Object? r) => Range(
                (r as List)[0] as int,
                r[1] as int,
                r[2] as int,
                r[3] as int))
            .toList(),
    clearSearchScope: hasScope && patch['searchScope'] == null,
  );
}

TextModel _createModel(Map<String, Object?> fixture) {
  final LanguageConfigurationRegistry registry =
      LanguageConfigurationRegistry();
  final _TestLanguageConfigurationService langConfigService =
      _TestLanguageConfigurationService(registry);
  final Object source;
  if (fixture['kind'] == 'pieceTree') {
    final PieceTreeTextBufferBuilder builder = PieceTreeTextBufferBuilder();
    for (final Object? chunk in (fixture['chunks'] as List)) {
      builder.acceptChunk(chunk as String);
    }
    source = builder.finish();
  } else {
    source = (fixture['chunks'] as List).join();
  }
  return TextModel(
    source,
    'findModelTestLangage',
    TextModel.DEFAULT_CREATION_OPTIONS,
    associatedResource: URI.parse('test:somefile.ttt'),
    undoRedoService: UndoRedoService(_DialogService(), _NotificationService()),
    languageService: _LanguageService(),
    languageConfigurationService: langConfigService,
    instantiationService: _InstantiationService(),
  );
}

// ===========================================================================
// Snapshot comparison
// ===========================================================================

List<int> _r(Range range) => <int>[
      range.startLineNumber,
      range.startColumn,
      range.endLineNumber,
      range.endColumn,
    ];

Map<String, Object?> _snapshot(_FakeEditor editor,
    FindReplaceState<Object>? state) {
  final TextModel model = editor._model;
  final List<Map<String, Object?>> decorations = <Map<String, Object?>>[];
  final List<({Range range, String className})> collected =
      <({Range range, String className})>[];
  for (final Object? raw in model.getAllDecorations()) {
    final dynamic node = raw;
    final ModelDecorationOptions? options =
        node.options as ModelDecorationOptions?;
    final String? className = options?.className;
    if (className == 'currentFindMatch' || className == 'findMatch') {
      final Range range =
          model.getDecorationRange(node.id as String) as Range;
      collected.add((range: range, className: className!));
    }
  }
  collected.sort((({Range range, String className}) a,
          ({Range range, String className}) b) =>
      Range.compareRangesUsingStarts(a.range, b.range));
  for (final ({Range range, String className}) d in collected) {
    decorations.add(<String, Object?>{
      'range': _r(d.range),
      'className': d.className,
    });
  }

  final Selection selection = editor.getSelection()!;
  return <String, Object?>{
    'text': model.getValue(),
    'versionId': model.getVersionId(),
    'selection': _r(selection),
    'selections': editor
        .getSelections()!
        .map((Selection s) => _r(s))
        .toList(),
    'matchesCount': state?.matchesCount,
    'matchesPosition': state?.matchesPosition,
    'canNavigateForward': state?.canNavigateForward(),
    'canNavigateBack': state?.canNavigateBack(),
    'currentMatch':
        state?.currentMatch == null ? null : _r(state!.currentMatch!),
    'decorations': decorations,
  };
}

void _expectSnapshot(_FakeEditor editor, FindReplaceState<Object>? state,
    String label, Map<String, Object?> expected) {
  final Map<String, Object?> actual = _snapshot(editor, state);
  final List<String> diffs = <String>[];
  _diff(actual, expected, '', diffs);
  if (diffs.isNotEmpty) {
    fail('$label mismatch:\n${diffs.join('\n')}');
  }
}

void _diff(Object? actual, Object? expected, String path, List<String> diffs) {
  if (expected is Map) {
    if (actual is! Map) {
      diffs.add('$path: expected object, got $actual');
      return;
    }
    final Set<Object?> keys = <Object?>{...actual.keys, ...expected.keys};
    for (final Object? key in keys) {
      _diff(actual[key], expected[key], '$path.$key', diffs);
    }
    return;
  }
  if (expected is List) {
    if (actual is! List) {
      diffs.add('$path: expected list, got $actual');
      return;
    }
    if (actual.length != expected.length) {
      diffs.add('$path: expected length ${expected.length}, got ${actual.length}');
    }
    final int n = actual.length < expected.length ? actual.length : expected.length;
    for (int i = 0; i < n; i++) {
      _diff(actual[i], expected[i], '$path[$i]', diffs);
    }
    return;
  }
  if (actual != expected) {
    diffs.add('$path: expected ${_show(expected)}, got ${_show(actual)}');
  }
}

String _show(Object? value) {
  if (value is String) {
    final String s = value.length > 120 ? value.substring(0, 120) + '…' : value;
    return "'$s'";
  }
  return '$value';
}

// ===========================================================================
// Fake editor (official TestCodeEditor surface used by findModel)
// ===========================================================================

class _FakeEditor {
  _FakeEditor(this._model) {
    _modelSub = _model.onDidChangeContent((Object? e) {
      _onDidChangeModelContent.fire(e);
    });
  }

  final TextModel _model;
  late final IDisposable _modelSub;
  final Emitter<Object?> _onDidChangeCursorPosition = Emitter<Object?>();
  final Emitter<Object?> _onDidChangeModelContent = Emitter<Object?>();
  List<Selection> _selections = <Selection>[Selection(1, 1, 1, 1)];

  Event<Object?> get onDidChangeCursorPosition =>
      _onDidChangeCursorPosition.event;
  Event<Object?> get onDidChangeModelContent =>
      _onDidChangeModelContent.event;

  TextModel? getModel() => _model;
  bool hasModel() => true;
  Selection? getSelection() => _selections.first;
  List<Selection>? getSelections() => List<Selection>.of(_selections);
  Position getPosition() => _selections.first.getStartPosition();
  bool get hasWidgetFocus => true;
  bool get hasTextFocus => true;
  bool get inComposition => false;

  Object? getOption(int id) {
    if (id == EditorOption.find) {
      return <String, Object?>{
        'cursorMoveOnType': true,
        'findOnType': false,
        'seedSearchStringFromSelection': 'singleSelection',
        'autoFindInSelection': 'never',
        'globalFindClipboard': false,
        'addExtraSpaceOnTop': true,
        'loop': true,
      };
    }
    if (id == EditorOption.wordSeparators) {
      return USUAL_WORD_SEPARATORS;
    }
    return null;
  }

  void setPosition(Position position, [String source = 'api']) {
    _setSelections(<Selection>[Selection.fromPositions(position)], source, 0);
  }

  void setSelection(Object? something, [String source = 'api']) {
    if (something is Selection) {
      _setSelections(<Selection>[something], source, 0);
      return;
    }
    final Range range = something as Range;
    _setSelections(
        <Selection>[Selection.fromRange(range, SelectionDirection.LTR)],
        source,
        0);
  }

  void setSelections(List<Selection> selections,
      [String source = 'api', int reason = 0]) {
    _setSelections(selections, source, reason);
  }

  void _setSelections(List<Selection> selections, String? source, int reason) {
    if (selections.isEmpty) {
      return;
    }
    _selections = List<Selection>.of(selections);
    _onDidChangeCursorPosition.fire(<String, Object?>{
      'reason': reason,
      'source': source,
      'position': _selections.first.getStartPosition(),
      'secondaryPositions': _selections.skip(1).toList(),
    });
  }

  void trigger(String? source, String handlerId, Object? payload) {
    if (handlerId == '_moveTo') {
      final Map map = payload as Map;
      final Position position = map['position'] as Position;
      _model.pushStackElement();
      _setSelections(<Selection>[Selection.fromPositions(position)], source,
          CursorChangeReason.Explicit);
    }
  }

  void revealRangeInCenterIfOutsideViewport(Object? range, int scrollType) {}

  bool pushUndoStop() {
    _model.pushStackElement();
    return true;
  }

  void executeEdits(String? source, List<Object?> edits,
      [Object? Function(List<Object?>)? cursorStateComputer]) {
    _model.pushEditOperations(
      getSelections(),
      edits,
      cursorStateComputer == null
          ? null
          : (List<Object?> inverse) =>
              cursorStateComputer(inverse) as List<Selection>?,
    );
  }

  void executeCommand(String source, ICommand command) {
    final _CommandBuilder builder = _CommandBuilder(_model);
    command.getEditOperations(_ModelForCommand(_model), builder);
    if (builder.operations.isEmpty) {
      builder.disposeTrackedRanges();
      return;
    }
    if (builder.hadTrackedEditOperation) {
      builder.operations[0].isTracked = true;
    }
    final List<Selection>? result = _model.pushEditOperations(
      getSelections(),
      builder.operations,
      (List<Object?> inverse) => <Selection>[
        command.computeCursorState(
            _ModelForCommand(_model), _CommandStateHelper(builder, inverse)),
      ],
    );
    builder.disposeTrackedRanges();
    if (result != null && result.isNotEmpty) {
      _setSelections(result, source, CursorChangeReason.NotSet);
    }
  }

  Object? changeDecorations(
      Object? Function(dynamic changeAccessor) callback,
      [int ownerId = 0]) {
    return _model.changeDecorations(
        (IModelDecorationsChangeAccessor accessor) =>
            callback(_DecorationAccessor(accessor)),
        ownerId);
  }

  void removeDecorations(List<String> ids) {
    _model.deltaDecorations(ids, <IModelDeltaDecoration>[]);
  }

  Map<String, Object?> getLayoutInfo() => <String, Object?>{
        'width': 800,
        'height': 1000,
        'glyphMarginLeft': 0,
        'glyphMarginWidth': 0,
        'lineNumbersLeft': 0,
        'lineNumbersWidth': 0,
        'decorationsLeft': 0,
        'decorationsWidth': 0,
        'contentLeft': 0,
        'contentWidth': 800,
      };

  void dispose() {
    _modelSub.dispose();
    _onDidChangeCursorPosition.dispose();
    _onDidChangeModelContent.dispose();
  }
}

IModelDecorationOptions _toOptions(Object? raw) {
  if (raw is IModelDecorationOptions) {
    return raw;
  }
  final Map map = raw as Map;
  return IModelDecorationOptions(
    description: (map['description'] as String?) ?? '',
    stickiness: map['stickiness'] as int?,
    zIndex: map['zIndex'] as int?,
    className: map['className'] as String?,
    inlineClassName: map['inlineClassName'] as String?,
    showIfCollapsed: map['showIfCollapsed'] as bool?,
    isWholeLine: map['isWholeLine'] as bool?,
  );
}

IModelDeltaDecoration _toDelta(Object? raw) {
  if (raw is IModelDeltaDecoration) {
    return raw;
  }
  final Map map = raw as Map;
  return IModelDeltaDecoration(
      map['range'] as IRange, _toOptions(map['options']));
}

class _DecorationAccessor {
  _DecorationAccessor(this._real);
  final IModelDecorationsChangeAccessor _real;

  String addDecoration(IRange range, Object? options) =>
      _real.addDecoration(range, _toOptions(options));
  void changeDecoration(String id, IRange newRange) =>
      _real.changeDecoration(id, newRange);
  void changeDecorationOptions(String id, Object? options) =>
      _real.changeDecorationOptions(id, _toOptions(options));
  void removeDecoration(String id) => _real.removeDecoration(id);
  List<String> deltaDecorations(
          List<String> oldDecorations, List<Object?> newDecorations) =>
      _real.deltaDecorations(
          oldDecorations, newDecorations.map(_toDelta).toList());
}

class _ModelForCommand implements ITextModelForCommand {
  _ModelForCommand(this._model);
  final TextModel _model;

  @override
  int getLineCount() => _model.getLineCount();
  @override
  String getLineContent(int lineNumber) => _model.getLineContent(lineNumber);
  @override
  int getLineMaxColumn(int lineNumber) => _model.getLineMaxColumn(lineNumber);
  @override
  String getEOL() => _model.getEOL();
  @override
  String getValueInRange(IRange range) => _model.getValueInRange(range);
  @override
  ITokenizationForCommand get tokenization =>
      _model.tokenization as dynamic;
}

class _TrackedSelection {
  _TrackedSelection(this.id, this.ltr);
  final String id;
  final bool ltr;
}

class _CommandBuilder implements IEditOperationBuilder {
  _CommandBuilder(this._model);
  final TextModel _model;
  final List<IIdentifiedSingleEditOperation> operations =
      <IIdentifiedSingleEditOperation>[];
  final List<_TrackedSelection> tracked = <_TrackedSelection>[];
  bool hadTrackedEditOperation = false;

  @override
  void addEditOperation(IRange range, String? text, [bool? forceMoveMarkers]) {
    operations.add(IIdentifiedSingleEditOperation(range,
        text: text, forceMoveMarkers: forceMoveMarkers));
  }

  @override
  void addTrackedEditOperation(IRange range, String? text,
      [bool? forceMoveMarkers]) {
    hadTrackedEditOperation = true;
    addEditOperation(range, text, forceMoveMarkers);
  }

  @override
  String trackSelection(Selection selection, [bool? trackPreviousOnEmpty]) {
    final int stickiness;
    if (selection.isEmpty()) {
      stickiness = (trackPreviousOnEmpty ?? false)
          ? TrackedRangeStickiness.GrowsOnlyWhenTypingBefore
          : TrackedRangeStickiness.GrowsOnlyWhenTypingAfter;
    } else {
      stickiness = TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges;
    }
    final String id =
        _model.setTrackedRange(null, selection, stickiness) as String;
    tracked.add(_TrackedSelection(
        id, selection.getDirection() == SelectionDirection.LTR));
    return '${tracked.length - 1}';
  }

  void disposeTrackedRanges() {
    for (final _TrackedSelection t in tracked) {
      _model.setTrackedRange(
          t.id, null, TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges);
    }
  }
}

class _CommandStateHelper implements ICursorStateComputerData {
  _CommandStateHelper(this._builder, this._inverse);
  final _CommandBuilder _builder;
  final List<Object?> _inverse;

  @override
  List<Object?> getInverseEditOperations() => _inverse;

  @override
  Selection getTrackedSelection(String id) {
    final int index = int.parse(id);
    final _TrackedSelection tracked = _builder.tracked[index];
    final Range range = _builder._model.getTrackedRange(tracked.id) as Range;
    if (tracked.ltr) {
      return Selection(range.startLineNumber, range.startColumn,
          range.endLineNumber, range.endColumn);
    }
    return Selection(range.endLineNumber, range.endColumn,
        range.startLineNumber, range.startColumn);
  }
}

// ===========================================================================
// Minimal model services (same stubs as the other record-replay batches).
// ===========================================================================

class _TestLanguageConfigurationService
    implements ILanguageConfigurationServiceForRegistry {
  _TestLanguageConfigurationService(this._registry);

  final LanguageConfigurationRegistry _registry;

  @override
  Event<LanguageConfigurationServiceChangeEvent> get onDidChange =>
      _noopEventOf<LanguageConfigurationServiceChangeEvent>();

  @override
  IDisposable registerConfiguration(
          String languageId, LanguageConfiguration configuration,
          [int? priority]) =>
      _registry.registerConfiguration(languageId, configuration, priority ?? 0);

  @override
  ResolvedLanguageConfiguration getLanguageConfiguration(String languageId) =>
      _registry.getLanguageConfiguration(languageId) ??
      ResolvedLanguageConfiguration('unknown', LanguageConfiguration());
}

class _Codec implements ILanguageIdCodec {
  @override
  int encodeLanguageId(String languageId) => 1;
  @override
  String decodeLanguageId(int languageId) => 'findModelTestLangage';
}

class _LanguageService implements ILanguageServiceType {
  @override
  ILanguageIdCodec get languageIdCodec => _Codec();
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _InstantiationService implements IInstantiationServiceType {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _DialogService {
  Future<Map<String, Object?>> confirm(Object? options) async =>
      <String, Object?>{'confirmed': true};
  Future<Object?> show(Object? options) async => null;
}

class _NotificationService {
  void error(Object? e) {}
  void warn(Object? m) {}
  void info(Object? m) {}
  void notify(Object? m) {}
}

class _Noop implements IDisposable {
  const _Noop();
  @override
  void dispose() {}
}

Event<T> _noopEventOf<T>() =>
    (dynamic listener, [dynamic thisArgs, dynamic disposables]) => const _Noop();
