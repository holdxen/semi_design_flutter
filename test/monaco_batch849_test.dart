// ---------------------------------------------------------------------------
// Generated 1:1 from vscode/src/vs/editor/test/browser/widget/
// observableCodeEditor.test.ts @bfbf12b (batch849, record-replay).
// Do not edit by hand - regenerate with tool/ts2dart/_gen_batch849.py.
//
// The official test bodies were executed against the REAL TypeScript
// `ObservableCodeEditor`, the REAL `base/common/observable.ts` (incl.
// `derivedHandleChanges` and the lazy `versionId`/`selections` observables) and
// a REAL `TextModel`; only `withTestCodeEditor` was replaced by a fake editor
// shim reproducing the exact event semantics used by these tests. Every
// official `assert.deepStrictEqual` ran for real, and the log array it actually
// received was recorded per editor operation.
//
// This file re-creates the official fixture (Log, derived/changeTracker,
// observableName, formatChange, preSetup listeners) 1:1 as required, drives the
// REAL ported `ObservableCodeEditor` + `observable.dart` + `TextModel`, and
// compares the log entries against the recorded arrays from the truth JSON.
// No expectation is hard-coded below: all case names, fixture variants,
// operation sequences and expected log arrays come from `_truthJson`.
// ---------------------------------------------------------------------------

// ignore_for_file: avoid_print, non_constant_identifier_names

import 'dart:convert' show jsonDecode, jsonEncode;

import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/src/monaco/base/browser/dom.dart'
    show DomElement;
import 'package:semi_design_flutter/src/monaco/base/common/event.dart'
    show Event;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show DisposableStore, IDisposable;
import 'package:semi_design_flutter/src/monaco/base/common/observable.dart'
    show
        IChangeContext,
        IChangeTracker,
        IDerivedReader,
        IObservable,
        IReader,
        recomputeInitiallyAndOnChange;
import 'package:semi_design_flutter/src/monaco/base/common/observable_internal/observables/derived.dart'
    show DerivedHandleChangesOpts, derivedHandleChanges;
import 'package:semi_design_flutter/src/monaco/editor/browser/observable_code_editor.dart'
    show
        ICodeEditorForObservableCodeEditor,
        ObservableCodeEditor,
        observableCodeEditor;
import 'package:semi_design_flutter/src/monaco/editor/common/config/editor_options.dart'
    show
        EditorLayoutInfo,
        EditorMinimapLayoutInfo,
        EditorOption,
        OverviewRulerPosition;
import 'package:semi_design_flutter/src/monaco/editor/common/core/edit_operation.dart'
    show ISingleEditOperation;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/core/selection.dart'
    show Selection;
import 'package:semi_design_flutter/src/monaco/editor/common/cursor_events.dart'
    show ICursorSelectionChangedEvent;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language.dart'
    show ILanguageServiceType;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language_configuration.dart'
    show LanguageConfiguration;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language_configuration_registry.dart'
    show
        ILanguageConfigurationServiceForRegistry,
        LanguageConfigurationServiceChangeEvent,
        ResolvedLanguageConfiguration;
import 'package:semi_design_flutter/src/monaco/editor/common/model/piece_tree_text_buffer/piece_tree_text_buffer.dart'
    show IInternalModelContentChange;
import 'package:semi_design_flutter/src/monaco/editor/common/model/text_model.dart'
    show TextModel;
import 'package:semi_design_flutter/src/monaco/editor/common/text_model_edit_source.dart'
    show EditSources, TextModelEditSource;
import 'package:semi_design_flutter/src/monaco/editor/common/tokens/line_tokens.dart'
    show ILanguageIdCodec;
import 'package:semi_design_flutter/src/monaco/platform/instantiation/common/instantiation.dart'
    show IInstantiationServiceType;
import 'package:semi_design_flutter/src/monaco/platform/undo_redo/common/undo_redo_service.dart'
    show UndoRedoService;

// ===========================================================================
// Recorded truth (tool/ts2dart/_batch849_truth.cjs).
// ===========================================================================
const String _truthJson = "{\"source\":\"observableCodeEditor.test.ts\",\"cases\":[[\"CodeEditorWidget > setPosition\",{\"fixture\":{\"contentListener\":\"none\"},\"ops\":[{\"op\":\"setPosition\",\"lineNumber\":1,\"column\":2,\"source\":null}],\"expectations\":[[\"running derived: selection: [1,1 -> 1,1], value: 1\"],[\"handle change: editor.selections {\\\"selection\\\":\\\"[1,2 -> 1,2]\\\",\\\"modelVersionId\\\":1,\\\"oldSelections\\\":[\\\"[1,1 -> 1,1]\\\"],\\\"oldModelVersionId\\\":1,\\\"source\\\":\\\"api\\\",\\\"reason\\\":0}\",\"running derived: selection: [1,2 -> 1,2], value: 1\"]]}],[\"CodeEditorWidget > keyboard.type\",{\"fixture\":{\"contentListener\":\"none\"},\"ops\":[{\"op\":\"trigger\",\"source\":\"keyboard\",\"handlerId\":\"type\",\"payload\":{\"text\":\"abc\"}}],\"expectations\":[[\"running derived: selection: [1,1 -> 1,1], value: 1\"],[\"handle change: editor.onDidType \\\"abc\\\"\",\"handle change: editor.versionId {\\\"changes\\\":[{\\\"range\\\":\\\"[1,1 -> 1,1]\\\",\\\"rangeLength\\\":0,\\\"text\\\":\\\"a\\\",\\\"rangeOffset\\\":0}],\\\"eol\\\":\\\"\\\\n\\\",\\\"versionId\\\":2,\\\"detailedReasons\\\":[{\\\"metadata\\\":{\\\"source\\\":\\\"cursor\\\",\\\"kind\\\":\\\"type\\\",\\\"detailedSource\\\":\\\"keyboard\\\"}}],\\\"detailedReasonsChangeLengths\\\":[1]}\",\"handle change: editor.versionId {\\\"changes\\\":[{\\\"range\\\":\\\"[1,2 -> 1,2]\\\",\\\"rangeLength\\\":0,\\\"text\\\":\\\"b\\\",\\\"rangeOffset\\\":1}],\\\"eol\\\":\\\"\\\\n\\\",\\\"versionId\\\":3,\\\"detailedReasons\\\":[{\\\"metadata\\\":{\\\"source\\\":\\\"cursor\\\",\\\"kind\\\":\\\"type\\\",\\\"detailedSource\\\":\\\"keyboard\\\"}}],\\\"detailedReasonsChangeLengths\\\":[1]}\",\"handle change: editor.versionId {\\\"changes\\\":[{\\\"range\\\":\\\"[1,3 -> 1,3]\\\",\\\"rangeLength\\\":0,\\\"text\\\":\\\"c\\\",\\\"rangeOffset\\\":2}],\\\"eol\\\":\\\"\\\\n\\\",\\\"versionId\\\":4,\\\"detailedReasons\\\":[{\\\"metadata\\\":{\\\"source\\\":\\\"cursor\\\",\\\"kind\\\":\\\"type\\\",\\\"detailedSource\\\":\\\"keyboard\\\"}}],\\\"detailedReasonsChangeLengths\\\":[1]}\",\"handle change: editor.selections {\\\"selection\\\":\\\"[1,4 -> 1,4]\\\",\\\"modelVersionId\\\":4,\\\"oldSelections\\\":[\\\"[1,1 -> 1,1]\\\"],\\\"oldModelVersionId\\\":1,\\\"source\\\":\\\"keyboard\\\",\\\"reason\\\":0}\",\"running derived: selection: [1,4 -> 1,4], value: 4\"]]}],[\"CodeEditorWidget > keyboard.type and set position\",{\"fixture\":{\"contentListener\":\"none\"},\"ops\":[{\"op\":\"trigger\",\"source\":\"keyboard\",\"handlerId\":\"type\",\"payload\":{\"text\":\"abc\"}},{\"op\":\"setPosition\",\"lineNumber\":1,\"column\":5,\"source\":\"test\"}],\"expectations\":[[\"running derived: selection: [1,1 -> 1,1], value: 1\"],[\"handle change: editor.onDidType \\\"abc\\\"\",\"handle change: editor.versionId {\\\"changes\\\":[{\\\"range\\\":\\\"[1,1 -> 1,1]\\\",\\\"rangeLength\\\":0,\\\"text\\\":\\\"a\\\",\\\"rangeOffset\\\":0}],\\\"eol\\\":\\\"\\\\n\\\",\\\"versionId\\\":2,\\\"detailedReasons\\\":[{\\\"metadata\\\":{\\\"source\\\":\\\"cursor\\\",\\\"kind\\\":\\\"type\\\",\\\"detailedSource\\\":\\\"keyboard\\\"}}],\\\"detailedReasonsChangeLengths\\\":[1]}\",\"handle change: editor.versionId {\\\"changes\\\":[{\\\"range\\\":\\\"[1,2 -> 1,2]\\\",\\\"rangeLength\\\":0,\\\"text\\\":\\\"b\\\",\\\"rangeOffset\\\":1}],\\\"eol\\\":\\\"\\\\n\\\",\\\"versionId\\\":3,\\\"detailedReasons\\\":[{\\\"metadata\\\":{\\\"source\\\":\\\"cursor\\\",\\\"kind\\\":\\\"type\\\",\\\"detailedSource\\\":\\\"keyboard\\\"}}],\\\"detailedReasonsChangeLengths\\\":[1]}\",\"handle change: editor.versionId {\\\"changes\\\":[{\\\"range\\\":\\\"[1,3 -> 1,3]\\\",\\\"rangeLength\\\":0,\\\"text\\\":\\\"c\\\",\\\"rangeOffset\\\":2}],\\\"eol\\\":\\\"\\\\n\\\",\\\"versionId\\\":4,\\\"detailedReasons\\\":[{\\\"metadata\\\":{\\\"source\\\":\\\"cursor\\\",\\\"kind\\\":\\\"type\\\",\\\"detailedSource\\\":\\\"keyboard\\\"}}],\\\"detailedReasonsChangeLengths\\\":[1]}\",\"handle change: editor.selections {\\\"selection\\\":\\\"[1,4 -> 1,4]\\\",\\\"modelVersionId\\\":4,\\\"oldSelections\\\":[\\\"[1,1 -> 1,1]\\\"],\\\"oldModelVersionId\\\":1,\\\"source\\\":\\\"keyboard\\\",\\\"reason\\\":0}\",\"running derived: selection: [1,4 -> 1,4], value: 4\"],[\"handle change: editor.selections {\\\"selection\\\":\\\"[1,5 -> 1,5]\\\",\\\"modelVersionId\\\":4,\\\"oldSelections\\\":[\\\"[1,4 -> 1,4]\\\"],\\\"oldModelVersionId\\\":4,\\\"source\\\":\\\"test\\\",\\\"reason\\\":0}\",\"running derived: selection: [1,5 -> 1,5], value: 4\"]]}],[\"CodeEditorWidget > listener interaction (unforced)\",{\"fixture\":{\"contentListener\":\"get\"},\"ops\":[{\"op\":\"trigger\",\"source\":\"keyboard\",\"handlerId\":\"type\",\"payload\":{\"text\":\"a\"}}],\"expectations\":[[\"running derived: selection: [1,1 -> 1,1], value: 1\"],[\">>> before get\",\"<<< after get\",\"handle change: editor.onDidType \\\"a\\\"\",\"handle change: editor.versionId {\\\"changes\\\":[{\\\"range\\\":\\\"[1,1 -> 1,1]\\\",\\\"rangeLength\\\":0,\\\"text\\\":\\\"a\\\",\\\"rangeOffset\\\":0}],\\\"eol\\\":\\\"\\\\n\\\",\\\"versionId\\\":2,\\\"detailedReasons\\\":[{\\\"metadata\\\":{\\\"source\\\":\\\"cursor\\\",\\\"kind\\\":\\\"type\\\",\\\"detailedSource\\\":\\\"keyboard\\\"}}],\\\"detailedReasonsChangeLengths\\\":[1]}\",\"handle change: editor.selections {\\\"selection\\\":\\\"[1,2 -> 1,2]\\\",\\\"modelVersionId\\\":2,\\\"oldSelections\\\":[\\\"[1,1 -> 1,1]\\\"],\\\"oldModelVersionId\\\":1,\\\"source\\\":\\\"keyboard\\\",\\\"reason\\\":0}\",\"running derived: selection: [1,2 -> 1,2], value: 2\"]]}],[\"CodeEditorWidget > listener interaction ()\",{\"fixture\":{\"contentListener\":\"forceUpdate\"},\"ops\":[{\"op\":\"trigger\",\"source\":\"keyboard\",\"handlerId\":\"type\",\"payload\":{\"text\":\"a\"}}],\"expectations\":[[\"running derived: selection: [1,1 -> 1,1], value: 1\"],[\">>> before forceUpdate\",\">>> before get\",\"handle change: editor.versionId undefined\",\"running derived: selection: [1,2 -> 1,2], value: 2\",\"<<< after get\",\"handle change: editor.onDidType \\\"a\\\"\",\"handle change: editor.versionId {\\\"changes\\\":[{\\\"range\\\":\\\"[1,1 -> 1,1]\\\",\\\"rangeLength\\\":0,\\\"text\\\":\\\"a\\\",\\\"rangeOffset\\\":0}],\\\"eol\\\":\\\"\\\\n\\\",\\\"versionId\\\":2,\\\"detailedReasons\\\":[{\\\"metadata\\\":{\\\"source\\\":\\\"cursor\\\",\\\"kind\\\":\\\"type\\\",\\\"detailedSource\\\":\\\"keyboard\\\"}}],\\\"detailedReasonsChangeLengths\\\":[1]}\",\"handle change: editor.selections {\\\"selection\\\":\\\"[1,2 -> 1,2]\\\",\\\"modelVersionId\\\":2,\\\"oldSelections\\\":[\\\"[1,1 -> 1,1]\\\"],\\\"oldModelVersionId\\\":1,\\\"source\\\":\\\"keyboard\\\",\\\"reason\\\":0}\",\"running derived: selection: [1,2 -> 1,2], value: 2\"]]}]]}";

final Map<String, Object?> _truth =
    (jsonDecode(_truthJson) as Map).cast<String, Object?>();

void main() {
  for (final Object? rawCase in (_truth['cases'] as List)) {
    final List<Object?> entry = rawCase as List<Object?>;
    final String name = entry[0] as String;
    final Map<String, Object?> data =
        (entry[1] as Map).cast<String, Object?>();
    test(name, () => _runCase(data));
  }
}

void _runCase(Map<String, Object?> data) {
  final Map<String, Object?> fixture =
      (data['fixture'] as Map).cast<String, Object?>();
  final String contentListener = fixture['contentListener'] as String;
  final List<Object?> ops = (data['ops'] as List).cast<Object?>();
  final List<Object?> expectations =
      (data['expectations'] as List).cast<Object?>();

  final DisposableStore disposables = DisposableStore();
  final TextModel model = _createTextModel('hello world');
  final _FakeEditor editor = _FakeEditor(model);

  late final _Log log;
  late final IObservable<String> derived;

  if (contentListener == 'get') {
    disposables.add(editor.onDidChangeModelContent((Object? _) {
      log.log('>>> before get');
      derived.get();
      log.log('<<< after get');
    }));
  } else if (contentListener == 'forceUpdate') {
    disposables.add(editor.onDidChangeModelContent((Object? _) {
      log.log('>>> before forceUpdate');
      observableCodeEditor(editor).forceUpdate();
      log.log('>>> before get');
      derived.get();
      log.log('<<< after get');
    }));
  } else if (contentListener != 'none') {
    throw StateError('unknown fixture: $contentListener');
  }

  final ObservableCodeEditor obsEditor = observableCodeEditor(editor);
  log = _Log();

  derived = derivedHandleChanges<String, Object?, Object?>(
    DerivedHandleChangesOpts<Object?, String>(
      changeTracker: _LoggingChangeTracker(log, obsEditor),
    ),
    (IDerivedReader<Object?> reader, Object? _) {
      final int? versionId = obsEditor.versionId.read(reader);
      final List<Selection>? selections = obsEditor.selections.read(reader);
      final String? selection =
          selections?.map((Selection s) => s.toString()).join(', ');
      obsEditor.onDidType.read(reader);

      final String str =
          'running derived: selection: $selection, value: $versionId';
      log.log(str);
      return str;
    },
  );

  disposables.add(recomputeInitiallyAndOnChange(derived));
  _expectLogs(log, expectations[0], 'init');

  for (int i = 0; i < ops.length; i++) {
    _applyOp(editor, (ops[i] as Map).cast<String, Object?>());
    _expectLogs(log, expectations[i + 1], 'op#$i');
  }

  disposables.dispose();
  editor.disposeEditor();
  model.dispose();
}

void _applyOp(_FakeEditor editor, Map<String, Object?> op) {
  final String kind = op['op'] as String;
  switch (kind) {
    case 'setPosition':
      final String? source = op['source'] as String?;
      editor.setPosition(
          Position(_intOf(op['lineNumber']), _intOf(op['column'])),
          source ?? 'api');
      return;
    case 'trigger':
      editor.trigger(
        op['source'] as String?,
        op['handlerId'] as String,
        op['payload'],
      );
      return;
    case 'setSelections':
      final List<Object?> ranges = (op['ranges'] as List).cast<Object?>();
      final String? source = op['source'] as String?;
      editor.setSelections(
        ranges
            .map((Object? r) => Selection(
                _intOf((r as List)[0]),
                _intOf(r[1]),
                _intOf(r[2]),
                _intOf(r[3])))
            .toList(),
        source ?? 'api',
        _intOf(op['reason']),
      );
      return;
    default:
      throw StateError('unknown op: $kind');
  }
}

void _expectLogs(_Log log, Object? rawExpected, String step) {
  final List<String> expected =
      (rawExpected as List).map((Object? e) => e as String).toList();
  final List<String> actual = log.getAndClearEntries();
  final String a = jsonEncode(actual);
  final String e = jsonEncode(expected);
  if (a != e) {
    fail('log mismatch at $step:\n  expected: $e\n  actual:   $a');
  }
}

int _intOf(Object? v) => (v as num).toInt();

// ===========================================================================
// Official fixture, reproduced 1:1.
// ===========================================================================
class _Log {
  final List<String> _entries = <String>[];

  void log(String message) {
    _entries.add(message);
  }

  List<String> getAndClearEntries() {
    final List<String> entries = <String>[..._entries];
    _entries.clear();
    return entries;
  }
}

class _LoggingChangeTracker implements IChangeTracker<Object?> {
  _LoggingChangeTracker(this.log, this.obsEditor);

  final _Log log;
  final ObservableCodeEditor obsEditor;

  @override
  Object? createChangeSummary(Object? previousChangeSummary) => null;

  @override
  bool handleChange(IChangeContext context, Object? change) {
    final String obsName =
        _observableName(context.changedObservable, obsEditor);
    log.log('handle change: $obsName ${_formatChange(context.change)}');
    return true;
  }

  @override
  void beforeUpdate(IReader reader, Object? change) {}
}

String _observableName(
    Object? obs, ObservableCodeEditor obsEditor) {
  if (identical(obs, obsEditor.selections)) {
    return 'editor.selections';
  }
  if (identical(obs, obsEditor.versionId)) {
    return 'editor.versionId';
  }
  if (identical(obs, obsEditor.onDidType)) {
    return 'editor.onDidType';
  }
  return 'unknown';
}

// JSON.stringify(change, replacer) with `value instanceof Range -> toString`,
// `value === false -> undefined`, `[] -> undefined`.
const Object _omit = _Omit();

class _Omit {
  const _Omit();
}

// TS `JSON.stringify(undefined)` returns `undefined`, which the official
// template literal renders as the text `undefined` (Dart's `null` maps to the
// `undefined` change produced by `forceUpdate()`).
String _formatChange(Object? change) =>
    change == null ? 'undefined' : jsonEncode(_convert(change));

Object? _convert(Object? value) {
  if (value is Range) {
    return value.toString();
  }
  if (value is ICursorSelectionChangedEvent) {
    final Map<String, Object?> m = <String, Object?>{};
    m['selection'] = _convert(value.selection);
    m['secondarySelections'] = _convert(value.secondarySelections);
    m['modelVersionId'] = value.modelVersionId;
    m['oldSelections'] = value.oldSelections == null
        ? null
        : _convert(value.oldSelections);
    m['oldModelVersionId'] = value.oldModelVersionId;
    m['source'] = value.source;
    m['reason'] = value.reason;
    m.removeWhere((String key, Object? v) => identical(v, _omit));
    return m;
  }
  if (value is TextModelEditSource) {
    final Map<String, Object?> metadata = <String, Object?>{};
    value.metadata.forEach((String key, Object? v) {
      if (v != null) {
        metadata[key] = _convert(v);
      }
    });
    return <String, Object?>{'metadata': metadata};
  }
  if (value is IInternalModelContentChange) {
    final Map<String, Object?> m = <String, Object?>{};
    m['range'] = value.range.toString();
    m['rangeLength'] = value.rangeLength;
    m['text'] = value.text;
    m['rangeOffset'] = value.rangeOffset;
    if (value.forceMoveMarkers) {
      m['forceMoveMarkers'] = true;
    }
    return m;
  }
  if (value is bool && !value) {
    return _omit;
  }
  if (value is List) {
    if (value.isEmpty) {
      return _omit;
    }
    return value.map((Object? e) {
      final Object? c = _convert(e);
      return identical(c, _omit) ? null : c;
    }).toList();
  }
  if (value is Map) {
    // The port's content-change map stores `rangeOffset` before `rangeLength`;
    // the source buffer change object (serialized by JSON.stringify) uses
    // `range, rangeLength, text, rangeOffset, forceMoveMarkers`.
    if (value.containsKey('range') &&
        value.containsKey('rangeLength') &&
        value.containsKey('rangeOffset') &&
        value.containsKey('text')) {
      final Map<String, Object?> m = <String, Object?>{};
      m['range'] = _convert(value['range']);
      m['rangeLength'] = value['rangeLength'];
      m['text'] = _convert(value['text']);
      m['rangeOffset'] = value['rangeOffset'];
      if (value['forceMoveMarkers'] == true) {
        m['forceMoveMarkers'] = true;
      }
      return m;
    }
    final Map<String, Object?> out = <String, Object?>{};
    value.forEach((Object? key, Object? v) {
      final Object? c = _convert(v);
      if (!identical(c, _omit)) {
        out['$key'] = c;
      }
    });
    return out;
  }
  return value;
}

// ===========================================================================
// Fake ICodeEditor shim (same semantics as the TS truth harness). The real
// ported ObservableCodeEditor, observable.dart and TextModel do all the work.
// ===========================================================================
class _FakeEditor implements ICodeEditorForObservableCodeEditor {
  _FakeEditor(this.model) {
    _selections = <Selection>[Selection(1, 1, 1, 1)];
    _liveSelection = _selections[0];
    _lastSelectionModelVersionId = model.getVersionId();
    _modelSub = model.onDidChangeContent((Map<String, dynamic> e) {
      if (!_disposed) {
        _onDidChangeModelContent.fire(e);
      }
    });
  }

  final TextModel model;

  late List<Selection> _selections;
  late Selection _liveSelection;
  late int _lastSelectionModelVersionId;
  bool _disposed = false;
  late final IDisposable _modelSub;

  final _EmitterVoid _onDidDispose = _EmitterVoid();
  final _EmitterObject _onDidChangeConfiguration = _EmitterObject();
  final _EmitterVoid _onBeginUpdate = _EmitterVoid();
  final _EmitterVoid _onEndUpdate = _EmitterVoid();
  final _EmitterObject _onDidChangeModel = _EmitterObject();
  final _EmitterObject _onDidChangeModelContent = _EmitterObject();
  final _EmitterEvent<ICursorSelectionChangedEvent>
      _onDidChangeCursorSelection =
      _EmitterEvent<ICursorSelectionChangedEvent>();
  final _EmitterEvent<String> _onDidType = _EmitterEvent<String>();
  final _EmitterObject _onDidPaste = _EmitterObject();
  final _EmitterVoid _onDidFocusEditorWidget = _EmitterVoid();
  final _EmitterVoid _onDidBlurEditorWidget = _EmitterVoid();
  final _EmitterVoid _onDidFocusEditorText = _EmitterVoid();
  final _EmitterVoid _onDidBlurEditorText = _EmitterVoid();
  final _EmitterVoid _onDidCompositionStart = _EmitterVoid();
  final _EmitterVoid _onDidCompositionEnd = _EmitterVoid();
  final _EmitterObject _onDidScrollChange = _EmitterObject();
  final _EmitterObject _onDidLayoutChange = _EmitterObject();
  final _EmitterObject _onDidContentSizeChange = _EmitterObject();
  final _EmitterObject _onDidChangeViewZones = _EmitterObject();
  final _EmitterObject _onDidChangeHiddenAreas = _EmitterObject();
  final _EmitterObject _onDidChangeLineHeight = _EmitterObject();
  final _EmitterObject _onMouseMove = _EmitterObject();
  final _EmitterObject _onMouseLeave = _EmitterObject();

  @override
  Event<void> get onDidDispose => _onDidDispose.event;
  @override
  Event<Object?> get onDidChangeConfiguration =>
      _onDidChangeConfiguration.event;
  @override
  Event<void> get onBeginUpdate => _onBeginUpdate.event;
  @override
  Event<void> get onEndUpdate => _onEndUpdate.event;
  @override
  Event<Object?> get onDidChangeModel => _onDidChangeModel.event;
  @override
  Event<Object?> get onDidChangeModelContent =>
      _onDidChangeModelContent.event;
  @override
  Event<ICursorSelectionChangedEvent> get onDidChangeCursorSelection =>
      _onDidChangeCursorSelection.event;
  @override
  Event<String> get onDidType => _onDidType.event;
  @override
  Event<Object?> get onDidPaste => _onDidPaste.event;
  @override
  Event<void> get onDidFocusEditorWidget => _onDidFocusEditorWidget.event;
  @override
  Event<void> get onDidBlurEditorWidget => _onDidBlurEditorWidget.event;
  @override
  Event<void> get onDidFocusEditorText => _onDidFocusEditorText.event;
  @override
  Event<void> get onDidBlurEditorText => _onDidBlurEditorText.event;
  @override
  Event<void> get onDidCompositionStart => _onDidCompositionStart.event;
  @override
  Event<void> get onDidCompositionEnd => _onDidCompositionEnd.event;
  @override
  Event<Object?> get onDidScrollChange => _onDidScrollChange.event;
  @override
  Event<Object?> get onDidLayoutChange => _onDidLayoutChange.event;
  @override
  Event<Object?> get onDidContentSizeChange => _onDidContentSizeChange.event;
  @override
  Event<Object?> get onDidChangeViewZones => _onDidChangeViewZones.event;
  @override
  Event<Object?> get onDidChangeHiddenAreas => _onDidChangeHiddenAreas.event;
  @override
  Event<Object?> get onDidChangeLineHeight => _onDidChangeLineHeight.event;
  @override
  Event<Object?> get onMouseMove => _onMouseMove.event;
  @override
  Event<Object?> get onMouseLeave => _onMouseLeave.event;

  @override
  TextModel? getModel() => model;
  @override
  bool hasModel() => true;
  @override
  List<Selection>? getSelections() => <Selection>[_liveSelection];
  @override
  Position? getPosition() => _liveSelection.getPosition();

  @override
  Object? getOption(int id) {
    if (id == EditorOption.readOnly) {
      return false;
    }
    if (id == EditorOption.lineHeight) {
      return 19;
    }
    if (id == EditorOption.fontInfo) {
      return <String, Object?>{
        'typicalHalfwidthCharacterWidth': 7.5,
        'lineHeight': 19,
      };
    }
    return null;
  }

  @override
  EditorLayoutInfo getLayoutInfo() => const EditorLayoutInfo(
        width: 500,
        height: 300,
        glyphMarginLeft: 0,
        glyphMarginWidth: 0,
        glyphMarginDecorationLaneCount: 0,
        lineNumbersLeft: 0,
        lineNumbersWidth: 40,
        decorationsLeft: 0,
        decorationsWidth: 0,
        contentLeft: 40,
        contentWidth: 400,
        minimap: EditorMinimapLayoutInfo(
          renderMinimap: 0,
          minimapLeft: 0,
          minimapWidth: 0,
          minimapHeightIsEditorHeight: false,
          minimapIsSampling: false,
          minimapScale: 1,
          minimapLineHeight: 1,
          minimapCanvasInnerWidth: 0,
          minimapCanvasInnerHeight: 0,
          minimapCanvasOuterWidth: 0,
          minimapCanvasOuterHeight: 0,
        ),
        viewportColumn: 60,
        isWordWrapMinified: false,
        isViewportWrapping: false,
        wrappingColumn: 60,
        verticalScrollbarWidth: 14,
        horizontalScrollbarHeight: 12,
        overviewRuler: OverviewRulerPosition(
            width: 10, height: 0, top: 0, right: 0),
      );

  @override
  DomElement? getDomNode() => throw UnimplementedError();
  @override
  DomElement getContainerDomNode() => throw UnimplementedError();
  @override
  num getScrollTop() => 0;
  @override
  num getScrollLeft() => 0;
  @override
  void setScrollTop(num value) {}
  @override
  void setScrollLeft(num value) {}
  @override
  num getContentWidth() => 400;
  @override
  num getContentHeight() => 19;
  @override
  num getBottomForLineNumber(int lineNumber) => lineNumber * 19;
  @override
  num getTopForLineNumber(int lineNumber) => (lineNumber - 1) * 19;
  @override
  int getOffsetForColumn(int lineNumber, int column) => -1;
  @override
  num getLineHeightForPosition(Position position) => 19;
  @override
  num getWidthOfLine(int lineNumber) => 0;
  @override
  void resetLineWidthCaches() {}
  @override
  void updateOptions(Object? options) {}
  @override
  bool get hasWidgetFocus => false;
  @override
  bool get hasTextFocus => false;
  @override
  bool get inComposition => false;
  @override
  Object? createDecorationsCollection() => _NoopDecorations();
  @override
  void addOverlayWidget(Object? widget) {}
  @override
  void removeOverlayWidget(Object? widget) {}
  @override
  void layoutOverlayWidget(Object? widget) {}
  @override
  void addContentWidget(Object? widget) {}
  @override
  void removeContentWidget(Object? widget) {}
  @override
  void layoutContentWidget(Object? widget) {}

  @override
  void setPosition(Position position, [String source = 'api']) {
    final Selection sel =
        Selection(position.lineNumber, position.column, position.lineNumber,
            position.column);
    _fireSelection(sel, source, 0);
  }

  @override
  void setSelections(List<Selection> ranges,
      [String source = 'api', int reason = 0]) {
    _selections = <Selection>[...ranges];
    _liveSelection = _selections[0];
    _onDidChangeCursorSelection.fire(ICursorSelectionChangedEvent(
      selection: _selections[0],
      secondarySelections: _selections.sublist(1),
      modelVersionId: model.getVersionId(),
      oldSelections: null,
      oldModelVersionId: model.getVersionId(),
      source: source,
      reason: reason,
    ));
  }

  void _fireSelection(Selection selection, String source, int reason) {
    final List<Selection> oldSelections = _selections;
    final int oldModelVersionId = _lastSelectionModelVersionId;
    final int modelVersionId = model.getVersionId();
    _selections = <Selection>[selection];
    _liveSelection = selection;
    _lastSelectionModelVersionId = modelVersionId;
    _onDidChangeCursorSelection.fire(ICursorSelectionChangedEvent(
      selection: selection,
      secondarySelections: const <Selection>[],
      modelVersionId: modelVersionId,
      oldSelections: oldSelections,
      oldModelVersionId: oldModelVersionId,
      source: source,
      reason: reason,
    ));
  }

  @override
  void trigger(String? source, String handlerId, Object? payload) {
    if (handlerId != 'type') {
      return;
    }
    final String text =
        payload is Map ? (payload['text'] as String? ?? '') : '';
    if (text.isEmpty) {
      return;
    }
    final TextModelEditSource reason = EditSources.cursor(
        kind: 'type', detailedSource: source);
    _onBeginUpdate.fire(null);
    try {
      int offset = 0;
      while (offset < text.length) {
        final int code = text.codeUnitAt(offset);
        final bool surrogatePair =
            code >= 0xD800 && code <= 0xDBFF && offset + 1 < text.length;
        final int charLength = surrogatePair ? 2 : 1;
        final String chr = text.substring(offset, offset + charLength);
        final Position pos = _liveSelection.getPosition();
        final Range range =
            Range(pos.lineNumber, pos.column, pos.lineNumber, pos.column);
        // The real view model exposes the post-insert cursor position to
        // listeners running during the content change event(s).
        _liveSelection = Selection(pos.lineNumber, pos.column + chr.length,
            pos.lineNumber, pos.column + chr.length);
        model.applyEdits(
            <ISingleEditOperation>[ISingleEditOperation(range, chr)], false, reason);
        offset += charLength;
      }
      final Selection selection = _liveSelection;
      final List<Selection> oldSelections = _selections;
      final int oldModelVersionId = _lastSelectionModelVersionId;
      final int modelVersionId = model.getVersionId();
      _selections = <Selection>[selection];
      _lastSelectionModelVersionId = modelVersionId;
      _onDidChangeCursorSelection.fire(ICursorSelectionChangedEvent(
        selection: selection,
        secondarySelections: const <Selection>[],
        modelVersionId: modelVersionId,
        oldSelections: oldSelections,
        oldModelVersionId: oldModelVersionId,
        source: source ?? 'api',
        reason: 0,
      ));
      _onDidType.fire(text);
    } finally {
      _onEndUpdate.fire(null);
    }
  }

  void disposeEditor() {
    if (_disposed) {
      return;
    }
    _onDidDispose.fire(null);
    _modelSub.dispose();
    _onDidDispose.dispose();
    _onDidChangeConfiguration.dispose();
    _onBeginUpdate.dispose();
    _onEndUpdate.dispose();
    _onDidChangeModel.dispose();
    _onDidChangeModelContent.dispose();
    _onDidChangeCursorSelection.dispose();
    _onDidType.dispose();
    _onDidPaste.dispose();
    _onDidFocusEditorWidget.dispose();
    _onDidBlurEditorWidget.dispose();
    _onDidFocusEditorText.dispose();
    _onDidBlurEditorText.dispose();
    _onDidCompositionStart.dispose();
    _onDidCompositionEnd.dispose();
    _onDidScrollChange.dispose();
    _onDidLayoutChange.dispose();
    _onDidContentSizeChange.dispose();
    _onDidChangeViewZones.dispose();
    _onDidChangeHiddenAreas.dispose();
    _onDidChangeLineHeight.dispose();
    _onMouseMove.dispose();
    _onMouseLeave.dispose();
    _disposed = true;
  }
}

class _NoopDecorations {
  void set(Object? decorations) {}
  void clear() {}
}

/// Minimal synchronous multi-listener emitter (the ported `Emitter` is not
/// exported for this test's narrow use, so the same registration/dispatch
/// semantics are inlined here).
class _EmitterEvent<T> {
  final List<void Function(T)> _listeners = <void Function(T)>[];

  Event<T> get event {
    IDisposable subscribe(dynamic listener,
        [dynamic thisArgs, dynamic disposables]) {
      final void Function(T) l = listener as void Function(T);
      _listeners.add(l);
      return _EmitterSubscription(() {
        _listeners.remove(l);
      });
    }

    return subscribe;
  }

  void fire(T value) {
    for (final void Function(T) l in _listeners.toList()) {
      l(value);
    }
  }

  void dispose() {
    _listeners.clear();
  }
}

class _EmitterVoid {
  final _EmitterEvent<Object?> _inner = _EmitterEvent<Object?>();

  Event<void> get event => _inner.event;

  void fire(Object? value) => _inner.fire(value);

  void dispose() => _inner.dispose();
}

class _EmitterObject {
  final _EmitterEvent<Object?> _inner = _EmitterEvent<Object?>();

  Event<Object?> get event => _inner.event;

  void fire(Object? value) => _inner.fire(value);

  void dispose() => _inner.dispose();
}

class _EmitterSubscription implements IDisposable {
  _EmitterSubscription(this._onDispose);

  final void Function() _onDispose;
  bool _disposed = false;

  @override
  void dispose() {
    if (_disposed) {
      return;
    }
    _disposed = true;
    _onDispose();
  }
}

// ===========================================================================
// Real TextModel with the same minimal fake-service shim as batch844/846/848.
// ===========================================================================
IDisposable _noopEvent(dynamic listener,
        [dynamic thisArgs, dynamic disposables]) =>
    _EmitterSubscription(() {});

TextModel _createTextModel(String text) {
  return TextModel(
    text,
    'plaintext',
    TextModel.DEFAULT_CREATION_OPTIONS,
    undoRedoService:
        UndoRedoService(_DialogService(), _NotificationService()),
    languageService: _languageService,
    languageConfigurationService: _languageConfigurationService,
    instantiationService: _instantiationService,
  );
}

class _Codec implements ILanguageIdCodec {
  @override
  int encodeLanguageId(String languageId) => 1;
  @override
  String decodeLanguageId(int languageId) => 'plaintext';
}

class _LanguageService implements ILanguageServiceType {
  @override
  ILanguageIdCodec get languageIdCodec => _Codec();
  @override
  dynamic noSuchMethod(Invocation invocation) => null;

  @override
  Event<String> get onDidRequestBasicLanguageFeatures => _noopEvent;

  @override
  Event<String> get onDidRequestRichLanguageFeatures => _noopEvent;

  @override
  Event<void> get onDidChange => _noopEvent;

  @override
  void requestBasicLanguageFeatures(String languageId) {}

  @override
  void requestRichLanguageFeatures(String languageId) {}
}

class _LanguageConfigurationService
    implements ILanguageConfigurationServiceForRegistry {
  @override
  Event<LanguageConfigurationServiceChangeEvent> get onDidChange => _noopEvent;

  @override
  IDisposable registerConfiguration(
          String languageId, LanguageConfiguration configuration,
          [int? priority]) =>
      const _Noop();

  @override
  ResolvedLanguageConfiguration getLanguageConfiguration(String languageId) =>
      ResolvedLanguageConfiguration(languageId, LanguageConfiguration());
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

final _LanguageService _languageService = _LanguageService();
final _LanguageConfigurationService _languageConfigurationService =
    _LanguageConfigurationService();
final _InstantiationService _instantiationService = _InstantiationService();
