// ---------------------------------------------------------------------------
// Generated 1:1 from vscode/src/vs/editor/test/browser/view_model/viewModelImpl.test.ts
// @bfbf12b (batch845, record-replay).
// Do not edit by hand — regenerate with tool/ts2dart/_gen_batch845.py.
//
// The official test bodies were executed against the REAL TypeScript ViewModel
// (viewModelImpl.ts) and the REAL TextModel, with the real TestConfiguration,
// MonospaceLineBreaksComputerFactory, TestLanguageConfigurationService,
// TestThemeService and a real UndoRedoService. Every test-visible ViewModel /
// TextModel call is recorded as one step `{owner, method, args, result, obs}`;
// calls/events raised inside a ViewEventHandler are recorded in `handlerLog`,
// and outgoing ViewModel events in `events`.
//
// This file replays exactly those steps on the REAL ported Dart ViewModel and
// compares every normalized result, per-step observation sequence, handler log
// and event list 1:1.
//
// Skipped (see batch845 truth `skipped`):
//   * `view models react first to model changes` — needs the browser test
//     code-editor harness (`createCodeEditorServices` /
//     `instantiateTestCodeEditor`); `editor/test/browser/testCodeEditor.dart`
//     is not ported.
// ---------------------------------------------------------------------------

// ignore_for_file: avoid_print, non_constant_identifier_names

import 'dart:convert' show jsonDecode, jsonEncode;

import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/src/monaco/base/common/event.dart' show Event;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/editor/common/config/editor_configuration_schema.dart'
    show editorConfiguration;
import 'package:semi_design_flutter/src/monaco/editor/common/core/edit_operation.dart'
    show ISingleEditOperation;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/core/selection.dart'
    show Selection;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language.dart'
    show ILanguageServiceType;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language_configuration.dart'
    show LanguageConfiguration;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language_configuration_registry.dart'
    show
        ILanguageConfigurationServiceForRegistry,
        LanguageConfigurationServiceChangeEvent,
        ResolvedLanguageConfiguration;
import 'package:semi_design_flutter/src/monaco/editor/common/model/edit_stack.dart'
    show IValidEditOperationCarrier;
import 'package:semi_design_flutter/src/monaco/editor/common/model/text_model.dart'
    show
        IModelDecorationOptions,
        IModelDeltaDecoration,
        ITextModelUpdateOptions,
        InjectedTextOptions,
        TextModel;
import 'package:semi_design_flutter/src/monaco/editor/common/tokens/line_tokens.dart'
    show ILanguageIdCodec;
import 'package:semi_design_flutter/src/monaco/editor/common/view_model/monospace_line_breaks_computer.dart'
    show MonospaceLineBreaksComputerFactory;
import 'package:semi_design_flutter/src/monaco/editor/common/view_model/view_model_impl.dart'
    show IBatchableTarget, ViewModel;
import 'package:semi_design_flutter/src/monaco/editor/common/view_model_event_dispatcher.dart'
    show OutgoingViewModelEvent, ViewEventHandler;
import 'package:semi_design_flutter/src/monaco/editor/test/browser/config/test_configuration.dart'
    show TestCodeEditorCreationOptions, TestConfiguration;
import 'package:semi_design_flutter/src/monaco/editor/test/common/modes/test_language_configuration_service.dart'
    show TestLanguageConfigurationService;
import 'package:semi_design_flutter/src/monaco/platform/instantiation/common/instantiation.dart'
    show IInstantiationServiceType;
import 'package:semi_design_flutter/src/monaco/platform/theme/test/common/test_theme_service.dart'
    show TestThemeService;
import 'package:semi_design_flutter/src/monaco/platform/undo_redo/common/undo_redo_service.dart'
    show UndoRedoService;

// ---------------------------------------------------------------------------
// Fake services (same minimal surface as the batch844 TextModel replay).
// ---------------------------------------------------------------------------
class _Noop implements IDisposable {
  const _Noop();
  @override
  void dispose() {}
}

IDisposable _noopEvent(dynamic listener,
        [dynamic thisArgs, dynamic disposables]) =>
    const _Noop();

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
  void requestBasicLanguageFeatures(String languageId) {}
  @override
  void requestRichLanguageFeatures(String languageId) {}
  @override
  Event<String> get onDidRequestBasicLanguageFeatures => _noopEvent;
  @override
  Event<String> get onDidRequestRichLanguageFeatures => _noopEvent;
  @override
  Event<void> get onDidChange => _noopEvent;
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeLanguageConfigService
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

/// Delegates to the ported [TestLanguageConfigurationService] (the class does
/// not nominally implement [ILanguageConfigurationServiceForRegistry]).
class _LcsAdapter implements ILanguageConfigurationServiceForRegistry {
  _LcsAdapter(this.inner);
  final TestLanguageConfigurationService inner;
  @override
  Event<LanguageConfigurationServiceChangeEvent> get onDidChange =>
      inner.onDidChange;
  @override
  IDisposable registerConfiguration(
          String languageId, LanguageConfiguration configuration,
          [int? priority]) =>
      inner.registerConfiguration(languageId, configuration, priority);
  @override
  ResolvedLanguageConfiguration getLanguageConfiguration(String languageId) =>
      inner.getLanguageConfiguration(languageId);
  void dispose() => inner.dispose();
}

/// `{ setVisibleLines(visibleLines, stabilized) {} }` from testViewModel.ts.
class _AttachedView {
  void setVisibleLines(List<Range> visibleLines, bool stabilized) {}
}

/// `{ batchChanges: (cb) => cb() }` from testViewModel.ts.
class _BatchTarget implements IBatchableTarget {
  @override
  T batchChanges<T>(T Function() cb) => cb();
}

final _LanguageService _languageService = _LanguageService();
final _FakeLanguageConfigService _modelLanguageConfigService =
    _FakeLanguageConfigService();
final _InstantiationService _instantiationService = _InstantiationService();

// ---------------------------------------------------------------------------
// Normalization helpers.
// ---------------------------------------------------------------------------
int _asInt(Object? v) => (v as num).toInt();

Position _positionFrom(Object? v) {
  final List<Object?> l = v as List<Object?>;
  return Position(_asInt(l[1]), _asInt(l[2]));
}

Range _rangeFrom(Object? v) {
  final List<Object?> l = v as List<Object?>;
  return Range(_asInt(l[1]), _asInt(l[2]), _asInt(l[3]), _asInt(l[4]));
}

List<Range> _rangesFrom(Object? v) =>
    (v as List<Object?>).map(_rangeFrom).toList();

ISingleEditOperation _editFrom(Object? raw) {
  final Map<String, Object?> m = (raw as Map).cast<String, Object?>();
  return ISingleEditOperation(_rangeFrom(m['range']), m['text'] as String?);
}

Object? _norm(Object? v) {
  if (v == null) return null;
  if (v is bool || v is String || v is num) return v;
  if (v is Position) return <Object?>['P', v.lineNumber, v.column];
  if (v is Range) {
    return <Object?>[
      'R', v.startLineNumber, v.startColumn, v.endLineNumber, v.endColumn,
    ];
  }
  if (v is List) return v.map(_norm).toList();
  return v.toString();
}

TestCodeEditorCreationOptions _creationOptions(Map<String, Object?> options) {
  final TestCodeEditorCreationOptions opts = TestCodeEditorCreationOptions();
  if (options.containsKey('lineNumbersMinChars')) {
    opts.lineNumbersMinChars = options['lineNumbersMinChars'] as num?;
  }
  if (options.containsKey('wordWrap')) {
    opts.wordWrap = options['wordWrap'] as String?;
  }
  if (options.containsKey('wordWrapColumn')) {
    opts.wordWrapColumn = options['wordWrapColumn'] as num?;
  }
  return opts;
}

// ---------------------------------------------------------------------------
// Replay.
// ---------------------------------------------------------------------------
class _CountingHandler implements ViewEventHandler {
  _CountingHandler(this.runner);
  final _Runner runner;
  @override
  void handleEvents(List<Object> events) {
    runner.handlerLog.add(<Object?>[
      'vm', 'getLineCount', <Object?>[], runner.viewModel.getLineCount(),
    ]);
  }
}

class _Runner {
  _Runner(this.name, this.data, this.mismatches);

  final String name;
  final Map<String, Object?> data;
  final List<String> mismatches;

  late final UndoRedoService undoRedoService;
  late final TestConfiguration configuration;
  late final TextModel model;
  late final _LcsAdapter lcs;
  late final ViewModel viewModel;

  final List<IDisposable> _subscriptions = <IDisposable>[];
  final List<Object?> handlerLog = <Object?>[];
  final List<Object?> events = <Object?>[];
  List<Object?>? _stepObs;
  _CountingHandler? _countingHandler;

  void run() {
    editorConfiguration; // force editor option registry initialization

    final List<String> text =
        (data['text'] as List<Object?>).cast<String>();
    final Map<String, Object?> options =
        (data['options'] as Map).cast<String, Object?>();

    undoRedoService =
        UndoRedoService(_DialogService(), _NotificationService());
    configuration = TestConfiguration(_creationOptions(options));
    model = TextModel(
      text.join('\n'),
      'plaintext',
      TextModel.DEFAULT_CREATION_OPTIONS,
      undoRedoService: undoRedoService,
      languageService: _languageService,
      languageConfigurationService: _modelLanguageConfigService,
      instantiationService: _instantiationService,
    );
    final MonospaceLineBreaksComputerFactory factory =
        MonospaceLineBreaksComputerFactory.create(configuration.options);
    lcs = _LcsAdapter(TestLanguageConfigurationService());
    viewModel = ViewModel(
      1,
      configuration,
      model,
      factory,
      factory,
      (void Function() cb) {
        cb();
        return const _Noop();
      },
      lcs,
      TestThemeService(),
      _AttachedView(),
      _BatchTarget(),
    );
    _subscriptions.add(viewModel.onEvent((OutgoingViewModelEvent e) {
      final List<Object?> rec = <Object?>['event', e.runtimeType.toString()];
      if (_stepObs != null) {
        _stepObs!.add(rec);
      } else {
        events.add(rec);
      }
    }));

    final List<Object?> steps = data['steps'] as List<Object?>;
    for (int i = 0; i < steps.length; i++) {
      final Map<String, Object?> step =
          (steps[i] as Map).cast<String, Object?>();
      final String owner = step['owner'] as String;
      final String method = step['method'] as String;
      final List<Object?> args = (step['args'] as List).cast<Object?>();
      final List<Object?> obs = <Object?>[];
      _stepObs = obs;
      Object? actual;
      try {
        actual = _invoke(owner, method, args);
      } catch (e) {
        _stepObs = null;
        mismatches.add('$name [$i] $owner.$method threw: $e');
        continue;
      }
      _stepObs = null;
      final Object? actualNorm = _norm(actual);
      final Object? expectedNorm = step['result'];
      if (jsonEncode(actualNorm) != jsonEncode(expectedNorm)) {
        mismatches.add('$name [$i] $owner.$method result: '
            'expected ${jsonEncode(expectedNorm)} got ${jsonEncode(actualNorm)}');
      }
      final Object? expectedObs = step['obs'];
      if (jsonEncode(obs) != jsonEncode(expectedObs)) {
        mismatches.add('$name [$i] $owner.$method obs: '
            'expected ${jsonEncode(expectedObs)} got ${jsonEncode(obs)}');
      }
    }

    final Object? expectedHandlerLog = data['handlerLog'];
    if (jsonEncode(handlerLog) != jsonEncode(expectedHandlerLog)) {
      mismatches.add('$name handlerLog: expected '
          '${jsonEncode(expectedHandlerLog)} got ${jsonEncode(handlerLog)}');
    }
    final Object? expectedEvents = data['events'];
    if (jsonEncode(events) != jsonEncode(expectedEvents)) {
      mismatches.add('$name events: expected ${jsonEncode(expectedEvents)} '
          'got ${jsonEncode(events)}');
    }

    for (final IDisposable s in _subscriptions) {
      s.dispose();
    }
    viewModel.dispose();
    model.dispose();
    configuration.dispose();
    lcs.dispose();
  }

  Object? _invoke(String owner, String method, List<Object?> args) {
    switch (owner) {
      case 'vm':
        return _invokeVm(method, args);
      case 'model':
        return _invokeModel(method, args);
      default:
        throw StateError('unknown owner: $owner');
    }
  }

  Object? _invokeVm(String method, List<Object?> args) {
    switch (method) {
      case 'getLineCount':
        return viewModel.getLineCount();
      case 'setViewport':
        viewModel.setViewport(
            _asInt(args[0]), _asInt(args[1]), _asInt(args[2]));
        return null;
      case 'setHiddenAreas':
        final List<Range> ranges = _rangesFrom(args[0]);
        if (args.length > 1) {
          viewModel.setHiddenAreas(ranges, args[1]);
        } else {
          viewModel.setHiddenAreas(ranges);
        }
        return null;
      case 'getVisibleRanges':
        return viewModel.getVisibleRanges();
      case 'getHiddenAreas':
        return viewModel.getHiddenAreas();
      case 'getPlainTextToCopy':
        return viewModel
            .getPlainTextToCopy(_rangesFrom(args[0]), args[1] as bool,
                args[2] as bool)
            .sourceText;
      case 'normalizePosition':
        return viewModel.normalizePosition(
            _positionFrom(args[0]), _asInt(args[1]));
      case 'modifyPosition':
        return viewModel.modifyPosition(
            _positionFrom(args[0]), _asInt(args[1]));
      case 'getLineContent':
        return viewModel.getLineContent(_asInt(args[0]));
      case 'getLineLength':
        return viewModel.getLineLength(_asInt(args[0]));
      case 'addViewEventHandler':
        final _CountingHandler handler = _CountingHandler(this);
        _countingHandler = handler;
        viewModel.addViewEventHandler(handler);
        return null;
      case 'removeViewEventHandler':
        final _CountingHandler? handler = _countingHandler;
        if (handler != null) {
          viewModel.removeViewEventHandler(handler);
          _countingHandler = null;
        }
        return null;
      default:
        throw StateError('unknown vm method: $method');
    }
  }

  Object? _invokeModel(String method, List<Object?> args) {
    switch (method) {
      case 'applyEdits':
        final List<Object?> raw = (args[0] as List).cast<Object?>();
        model.applyEditsWithResult(raw.map(_editFrom).toList());
        return null;
      case 'pushEditOperations':
        final List<Object?> raw = (args[0] as List).cast<Object?>();
        model.pushEditOperations(
          <Selection>[],
          raw.map(_editFrom).toList(),
          (List<IValidEditOperationCarrier> inverse) => <Selection>[],
        );
        return null;
      case 'undo':
        model.undo();
        return null;
      case 'setEOL':
        model.setEOL(_asInt(args[0]));
        return null;
      case 'updateOptions':
        final Map<String, Object?> m =
            (args[0] as Map).cast<String, Object?>();
        model.updateOptions(
            ITextModelUpdateOptions(tabSize: m['tabSize'] as num?));
        return null;
      case 'deltaDecorations':
        final List<Object?> raw = (args[0] as List).cast<Object?>();
        final List<IModelDeltaDecoration> decorations = raw.map((Object? e) {
          final Map<String, Object?> m =
              (e as Map).cast<String, Object?>();
          final String? before = m['before'] as String?;
          return IModelDeltaDecoration(
            _rangeFrom(m['range']),
            IModelDecorationOptions(
              description: (m['description'] as String?) ?? '',
              before:
                  before == null ? null : InjectedTextOptions(content: before),
              showIfCollapsed: m['showIfCollapsed'] as bool?,
            ),
          );
        }).toList();
        model.deltaDecorations(<String>[], decorations);
        return null;
      case 'getLineCount':
        return model.getLineCount();
      case 'getLineContent':
        return model.getLineContent(_asInt(args[0]));
      default:
        throw StateError('unknown model method: $method');
    }
  }
}

final List<String> mismatches = <String>[];
int totalSteps = 0;
int totalEvents = 0;
int totalHandlerCalls = 0;

void runAll() {
  final Map<String, Object?> truth =
      jsonDecode(_truthJson) as Map<String, Object?>;
  final List<Object?> cases = truth['cases'] as List<Object?>;
  mismatches.clear();
  totalSteps = 0;
  totalEvents = 0;
  totalHandlerCalls = 0;
  for (final Object? raw in cases) {
    final List<Object?> pair = raw as List<Object?>;
    final String name = pair[0] as String;
    final Map<String, Object?> data =
        (pair[1] as Map).cast<String, Object?>();
    totalSteps += (data['steps'] as List).length;
    for (final Object? rawStep in (data['steps'] as List)) {
      final List<Object?> stepObs =
          ((rawStep as Map)['obs'] as List).cast<Object?>();
      for (final Object? ob in stepObs) {
        if (ob is List && ob.isNotEmpty && ob[0] == 'event') {
          totalEvents++;
        }
      }
    }
    totalEvents += (data['events'] as List).length;
    totalHandlerCalls += (data['handlerLog'] as List).length;
    _Runner(name, data, mismatches).run();
  }
}

const String _truthJson = r'''
{
 "source": "viewModelImpl.test.ts",
 "cases": [
  [
   "ViewModel :: issue #21073: SplitLinesCollection: attempt to access a 'newer' model",
   {
    "text": [
     ""
    ],
    "options": {
     "lineNumbersMinChars": 1
    },
    "steps": [
     {
      "owner": "vm",
      "method": "getLineCount",
      "args": [],
      "obs": [],
      "result": 1
     },
     {
      "owner": "vm",
      "method": "setViewport",
      "args": [
       1,
       1,
       1
      ],
      "obs": [],
      "result": null
     },
     {
      "owner": "model",
      "method": "applyEdits",
      "args": [
       [
        {
         "range": [
          "R",
          1,
          1,
          1,
          1
         ],
         "text": "line01\nline02\nline03\nline04\nline05\nline06\nline07\nline08\nline09\nline10",
         "forceMoveMarkers": false
        }
       ]
      ],
      "obs": [
       [
        "event",
        "ScrollChangedEvent"
       ],
       [
        "event",
        "ContentSizeChangedEvent"
       ],
       [
        "event",
        "ScrollChangedEvent"
       ],
       [
        "event",
        "ModelContentChangedEvent"
       ],
       [
        "event",
        "CursorStateChangedEvent"
       ],
       [
        "event",
        "ModelDecorationsChangedEvent"
       ]
      ],
      "result": null
     },
     {
      "owner": "vm",
      "method": "getLineCount",
      "args": [],
      "obs": [],
      "result": 10
     }
    ],
    "handlerLog": [],
    "events": []
   }
  ],
  [
   "ViewModel :: issue #44805: SplitLinesCollection: attempt to access a 'newer' model",
   {
    "text": [
     ""
    ],
    "options": {},
    "steps": [
     {
      "owner": "vm",
      "method": "getLineCount",
      "args": [],
      "obs": [],
      "result": 1
     },
     {
      "owner": "model",
      "method": "pushEditOperations",
      "args": [
       [
        {
         "range": [
          "R",
          1,
          1,
          1,
          1
         ],
         "text": "\ninsert1",
         "forceMoveMarkers": false
        }
       ]
      ],
      "obs": [
       [
        "event",
        "ScrollChangedEvent"
       ],
       [
        "event",
        "ContentSizeChangedEvent"
       ],
       [
        "event",
        "ModelContentChangedEvent"
       ],
       [
        "event",
        "CursorStateChangedEvent"
       ],
       [
        "event",
        "ModelDecorationsChangedEvent"
       ]
      ],
      "result": null
     },
     {
      "owner": "model",
      "method": "pushEditOperations",
      "args": [
       [
        {
         "range": [
          "R",
          1,
          1,
          1,
          1
         ],
         "text": "\ninsert2",
         "forceMoveMarkers": false
        }
       ]
      ],
      "obs": [
       [
        "event",
        "ScrollChangedEvent"
       ],
       [
        "event",
        "ContentSizeChangedEvent"
       ],
       [
        "event",
        "ModelContentChangedEvent"
       ],
       [
        "event",
        "CursorStateChangedEvent"
       ],
       [
        "event",
        "ModelDecorationsChangedEvent"
       ]
      ],
      "result": null
     },
     {
      "owner": "model",
      "method": "pushEditOperations",
      "args": [
       [
        {
         "range": [
          "R",
          1,
          1,
          1,
          1
         ],
         "text": "\ninsert3",
         "forceMoveMarkers": false
        }
       ]
      ],
      "obs": [
       [
        "event",
        "ScrollChangedEvent"
       ],
       [
        "event",
        "ContentSizeChangedEvent"
       ],
       [
        "event",
        "ModelContentChangedEvent"
       ],
       [
        "event",
        "CursorStateChangedEvent"
       ],
       [
        "event",
        "ModelDecorationsChangedEvent"
       ]
      ],
      "result": null
     },
     {
      "owner": "vm",
      "method": "getLineCount",
      "args": [],
      "obs": [],
      "result": 4
     },
     {
      "owner": "vm",
      "method": "addViewEventHandler",
      "args": [
       "[object Object]"
      ],
      "obs": [],
      "result": null
     },
     {
      "owner": "model",
      "method": "undo",
      "args": [],
      "obs": [
       [
        "event",
        "ScrollChangedEvent"
       ],
       [
        "event",
        "ContentSizeChangedEvent"
       ],
       [
        "event",
        "ModelContentChangedEvent"
       ],
       [
        "event",
        "CursorStateChangedEvent"
       ],
       [
        "event",
        "ModelDecorationsChangedEvent"
       ]
      ],
      "result": null
     },
     {
      "owner": "vm",
      "method": "getLineCount",
      "args": [],
      "obs": [],
      "result": 1
     },
     {
      "owner": "vm",
      "method": "removeViewEventHandler",
      "args": [
       "[object Object]"
      ],
      "obs": [],
      "result": null
     }
    ],
    "handlerLog": [
     [
      "vm",
      "getLineCount",
      [],
      1
     ],
     [
      "vm",
      "getLineCount",
      [],
      1
     ],
     [
      "vm",
      "getLineCount",
      [],
      1
     ]
    ],
    "events": []
   }
  ],
  [
   "ViewModel :: issue #44805: No visible lines via API call",
   {
    "text": [
     "line1",
     "line2",
     "line3"
    ],
    "options": {},
    "steps": [
     {
      "owner": "vm",
      "method": "getLineCount",
      "args": [],
      "obs": [],
      "result": 3
     },
     {
      "owner": "vm",
      "method": "setHiddenAreas",
      "args": [
       [
        [
         "R",
         1,
         1,
         3,
         1
        ]
       ]
      ],
      "obs": [
       [
        "event",
        "ModelDecorationsChangedEvent"
       ],
       [
        "event",
        "ModelDecorationsChangedEvent"
       ],
       [
        "event",
        "HiddenAreasChangedEvent"
       ]
      ],
      "result": null
     },
     {
      "owner": "vm",
      "method": "getVisibleRanges",
      "args": [],
      "obs": [],
      "result": [
       [
        "R",
        1,
        1,
        3,
        6
       ]
      ]
     }
    ],
    "handlerLog": [],
    "events": []
   }
  ],
  [
   "ViewModel :: issue #44805: No visible lines via undoing",
   {
    "text": [
     ""
    ],
    "options": {},
    "steps": [
     {
      "owner": "vm",
      "method": "getLineCount",
      "args": [],
      "obs": [],
      "result": 1
     },
     {
      "owner": "model",
      "method": "pushEditOperations",
      "args": [
       [
        {
         "range": [
          "R",
          1,
          1,
          1,
          1
         ],
         "text": "line1\nline2\nline3",
         "forceMoveMarkers": false
        }
       ]
      ],
      "obs": [
       [
        "event",
        "ScrollChangedEvent"
       ],
       [
        "event",
        "ContentSizeChangedEvent"
       ],
       [
        "event",
        "ModelContentChangedEvent"
       ],
       [
        "event",
        "CursorStateChangedEvent"
       ],
       [
        "event",
        "ModelDecorationsChangedEvent"
       ]
      ],
      "result": null
     },
     {
      "owner": "vm",
      "method": "setHiddenAreas",
      "args": [
       [
        [
         "R",
         1,
         1,
         1,
         1
        ]
       ]
      ],
      "obs": [
       [
        "event",
        "ModelDecorationsChangedEvent"
       ],
       [
        "event",
        "ScrollChangedEvent"
       ],
       [
        "event",
        "ContentSizeChangedEvent"
       ],
       [
        "event",
        "HiddenAreasChangedEvent"
       ]
      ],
      "result": null
     },
     {
      "owner": "vm",
      "method": "getLineCount",
      "args": [],
      "obs": [],
      "result": 2
     },
     {
      "owner": "model",
      "method": "undo",
      "args": [],
      "obs": [
       [
        "event",
        "ScrollChangedEvent"
       ],
       [
        "event",
        "ContentSizeChangedEvent"
       ],
       [
        "event",
        "ModelContentChangedEvent"
       ],
       [
        "event",
        "CursorStateChangedEvent"
       ],
       [
        "event",
        "ModelDecorationsChangedEvent"
       ]
      ],
      "result": null
     },
     {
      "owner": "vm",
      "method": "getVisibleRanges",
      "args": [],
      "obs": [],
      "result": []
     }
    ],
    "handlerLog": [],
    "events": []
   }
  ],
  [
   "ViewModel :: getPlainTextToCopy 0/1",
   {
    "text": [
     "",
     "line2",
     "line3",
     "line4",
     ""
    ],
    "options": {},
    "steps": [
     {
      "owner": "vm",
      "method": "getPlainTextToCopy",
      "args": [
       [
        [
         "R",
         2,
         2,
         2,
         2
        ]
       ],
       false,
       false
      ],
      "obs": [],
      "result": ""
     }
    ],
    "handlerLog": [],
    "events": []
   }
  ],
  [
   "ViewModel :: getPlainTextToCopy 0/1 - emptySelectionClipboard",
   {
    "text": [
     "",
     "line2",
     "line3",
     "line4",
     ""
    ],
    "options": {},
    "steps": [
     {
      "owner": "vm",
      "method": "getPlainTextToCopy",
      "args": [
       [
        [
         "R",
         2,
         2,
         2,
         2
        ]
       ],
       true,
       false
      ],
      "obs": [],
      "result": "line2\n"
     }
    ],
    "handlerLog": [],
    "events": []
   }
  ],
  [
   "ViewModel :: getPlainTextToCopy 1/1",
   {
    "text": [
     "",
     "line2",
     "line3",
     "line4",
     ""
    ],
    "options": {},
    "steps": [
     {
      "owner": "vm",
      "method": "getPlainTextToCopy",
      "args": [
       [
        [
         "R",
         2,
         2,
         2,
         6
        ]
       ],
       false,
       false
      ],
      "obs": [],
      "result": "ine2"
     }
    ],
    "handlerLog": [],
    "events": []
   }
  ],
  [
   "ViewModel :: getPlainTextToCopy 1/1 - emptySelectionClipboard",
   {
    "text": [
     "",
     "line2",
     "line3",
     "line4",
     ""
    ],
    "options": {},
    "steps": [
     {
      "owner": "vm",
      "method": "getPlainTextToCopy",
      "args": [
       [
        [
         "R",
         2,
         2,
         2,
         6
        ]
       ],
       true,
       false
      ],
      "obs": [],
      "result": "ine2"
     }
    ],
    "handlerLog": [],
    "events": []
   }
  ],
  [
   "ViewModel :: getPlainTextToCopy 0/2",
   {
    "text": [
     "",
     "line2",
     "line3",
     "line4",
     ""
    ],
    "options": {},
    "steps": [
     {
      "owner": "vm",
      "method": "getPlainTextToCopy",
      "args": [
       [
        [
         "R",
         2,
         2,
         2,
         2
        ],
        [
         "R",
         3,
         2,
         3,
         2
        ]
       ],
       false,
       false
      ],
      "obs": [],
      "result": ""
     }
    ],
    "handlerLog": [],
    "events": []
   }
  ],
  [
   "ViewModel :: getPlainTextToCopy 0/2 - emptySelectionClipboard",
   {
    "text": [
     "",
     "line2",
     "line3",
     "line4",
     ""
    ],
    "options": {},
    "steps": [
     {
      "owner": "vm",
      "method": "getPlainTextToCopy",
      "args": [
       [
        [
         "R",
         2,
         2,
         2,
         2
        ],
        [
         "R",
         3,
         2,
         3,
         2
        ]
       ],
       true,
       false
      ],
      "obs": [],
      "result": [
       "line2\n",
       "line3\n"
      ]
     }
    ],
    "handlerLog": [],
    "events": []
   }
  ],
  [
   "ViewModel :: issue #256039: getPlainTextToCopy with multiple cursors and empty selections should return array",
   {
    "text": [
     "",
     "line2",
     "line3",
     "line4",
     ""
    ],
    "options": {},
    "steps": [
     {
      "owner": "vm",
      "method": "getPlainTextToCopy",
      "args": [
       [
        [
         "R",
         2,
         1,
         2,
         1
        ],
        [
         "R",
         3,
         1,
         3,
         1
        ]
       ],
       true,
       false
      ],
      "obs": [],
      "result": [
       "line2\n",
       "line3\n"
      ]
     }
    ],
    "handlerLog": [],
    "events": []
   }
  ],
  [
   "ViewModel :: getPlainTextToCopy 1/2",
   {
    "text": [
     "",
     "line2",
     "line3",
     "line4",
     ""
    ],
    "options": {},
    "steps": [
     {
      "owner": "vm",
      "method": "getPlainTextToCopy",
      "args": [
       [
        [
         "R",
         2,
         2,
         2,
         6
        ],
        [
         "R",
         3,
         2,
         3,
         2
        ]
       ],
       false,
       false
      ],
      "obs": [],
      "result": "ine2"
     }
    ],
    "handlerLog": [],
    "events": []
   }
  ],
  [
   "ViewModel :: getPlainTextToCopy 1/2 - emptySelectionClipboard",
   {
    "text": [
     "",
     "line2",
     "line3",
     "line4",
     ""
    ],
    "options": {},
    "steps": [
     {
      "owner": "vm",
      "method": "getPlainTextToCopy",
      "args": [
       [
        [
         "R",
         2,
         2,
         2,
         6
        ],
        [
         "R",
         3,
         2,
         3,
         2
        ]
       ],
       true,
       false
      ],
      "obs": [],
      "result": [
       "ine2",
       "line3\n"
      ]
     }
    ],
    "handlerLog": [],
    "events": []
   }
  ],
  [
   "ViewModel :: getPlainTextToCopy 2/2",
   {
    "text": [
     "",
     "line2",
     "line3",
     "line4",
     ""
    ],
    "options": {},
    "steps": [
     {
      "owner": "vm",
      "method": "getPlainTextToCopy",
      "args": [
       [
        [
         "R",
         2,
         2,
         2,
         6
        ],
        [
         "R",
         3,
         2,
         3,
         6
        ]
       ],
       false,
       false
      ],
      "obs": [],
      "result": [
       "ine2",
       "ine3"
      ]
     }
    ],
    "handlerLog": [],
    "events": []
   }
  ],
  [
   "ViewModel :: getPlainTextToCopy 2/2 reversed",
   {
    "text": [
     "",
     "line2",
     "line3",
     "line4",
     ""
    ],
    "options": {},
    "steps": [
     {
      "owner": "vm",
      "method": "getPlainTextToCopy",
      "args": [
       [
        [
         "R",
         3,
         2,
         3,
         6
        ],
        [
         "R",
         2,
         2,
         2,
         6
        ]
       ],
       false,
       false
      ],
      "obs": [],
      "result": [
       "ine2",
       "ine3"
      ]
     }
    ],
    "handlerLog": [],
    "events": []
   }
  ],
  [
   "ViewModel :: getPlainTextToCopy 0/3 - emptySelectionClipboard",
   {
    "text": [
     "",
     "line2",
     "line3",
     "line4",
     ""
    ],
    "options": {},
    "steps": [
     {
      "owner": "vm",
      "method": "getPlainTextToCopy",
      "args": [
       [
        [
         "R",
         2,
         2,
         2,
         2
        ],
        [
         "R",
         2,
         3,
         2,
         3
        ],
        [
         "R",
         3,
         2,
         3,
         2
        ]
       ],
       true,
       false
      ],
      "obs": [],
      "result": [
       "line2\n",
       "line3\n"
      ]
     }
    ],
    "handlerLog": [],
    "events": []
   }
  ],
  [
   "ViewModel :: issue #22688 - always use CRLF for clipboard on Windows",
   {
    "text": [
     "",
     "line2",
     "line3",
     "line4",
     ""
    ],
    "options": {},
    "steps": [
     {
      "owner": "model",
      "method": "setEOL",
      "args": [
       0
      ],
      "obs": [],
      "result": null
     },
     {
      "owner": "vm",
      "method": "getPlainTextToCopy",
      "args": [
       [
        [
         "R",
         2,
         1,
         5,
         1
        ]
       ],
       true,
       true
      ],
      "obs": [],
      "result": "line2\r\nline3\r\nline4\r\n"
     }
    ],
    "handlerLog": [],
    "events": []
   }
  ],
  [
   "ViewModel :: issue #40926: Incorrect spacing when inserting new line after multiple folded blocks of code",
   {
    "text": [
     "foo = {",
     "    foobar: function() {",
     "        this.foobar();",
     "    },",
     "    foobar: function() {",
     "        this.foobar();",
     "    },",
     "    foobar: function() {",
     "        this.foobar();",
     "    },",
     "}"
    ],
    "options": {},
    "steps": [
     {
      "owner": "vm",
      "method": "setHiddenAreas",
      "args": [
       [
        [
         "R",
         3,
         1,
         3,
         1
        ],
        [
         "R",
         6,
         1,
         6,
         1
        ],
        [
         "R",
         9,
         1,
         9,
         1
        ]
       ]
      ],
      "obs": [
       [
        "event",
        "ModelDecorationsChangedEvent"
       ],
       [
        "event",
        "ScrollChangedEvent"
       ],
       [
        "event",
        "ContentSizeChangedEvent"
       ],
       [
        "event",
        "HiddenAreasChangedEvent"
       ]
      ],
      "result": null
     },
     {
      "owner": "model",
      "method": "applyEdits",
      "args": [
       [
        {
         "range": [
          "R",
          4,
          7,
          4,
          7
         ],
         "text": "\n    ",
         "forceMoveMarkers": false
        },
        {
         "range": [
          "R",
          7,
          7,
          7,
          7
         ],
         "text": "\n    ",
         "forceMoveMarkers": false
        },
        {
         "range": [
          "R",
          10,
          7,
          10,
          7
         ],
         "text": "\n    ",
         "forceMoveMarkers": false
        }
       ]
      ],
      "obs": [
       [
        "event",
        "ScrollChangedEvent"
       ],
       [
        "event",
        "ContentSizeChangedEvent"
       ],
       [
        "event",
        "ModelContentChangedEvent"
       ],
       [
        "event",
        "ModelDecorationsChangedEvent"
       ]
      ],
      "result": null
     },
     {
      "owner": "vm",
      "method": "getLineCount",
      "args": [],
      "obs": [],
      "result": 11
     }
    ],
    "handlerLog": [],
    "events": []
   }
  ],
  [
   "ViewModel :: normalizePosition with multiple touching injected text",
   {
    "text": [
     "just some text"
    ],
    "options": {},
    "steps": [
     {
      "owner": "model",
      "method": "deltaDecorations",
      "args": [
       [
        {
         "range": [
          "R",
          1,
          8,
          1,
          8
         ],
         "description": "test",
         "before": "bar",
         "showIfCollapsed": true
        },
        {
         "range": [
          "R",
          1,
          8,
          1,
          8
         ],
         "description": "test",
         "before": "bz",
         "showIfCollapsed": true
        }
       ]
      ],
      "obs": [
       [
        "event",
        "ModelDecorationsChangedEvent"
       ]
      ],
      "result": null
     },
     {
      "owner": "vm",
      "method": "normalizePosition",
      "args": [
       [
        "P",
        1,
        8
       ],
       2
      ],
      "obs": [],
      "result": [
       "P",
       1,
       8
      ]
     },
     {
      "owner": "vm",
      "method": "normalizePosition",
      "args": [
       [
        "P",
        1,
        9
       ],
       2
      ],
      "obs": [],
      "result": [
       "P",
       1,
       8
      ]
     },
     {
      "owner": "vm",
      "method": "normalizePosition",
      "args": [
       [
        "P",
        1,
        11
       ],
       2
      ],
      "obs": [],
      "result": [
       "P",
       1,
       11
      ]
     },
     {
      "owner": "vm",
      "method": "normalizePosition",
      "args": [
       [
        "P",
        1,
        12
       ],
       2
      ],
      "obs": [],
      "result": [
       "P",
       1,
       11
      ]
     },
     {
      "owner": "vm",
      "method": "normalizePosition",
      "args": [
       [
        "P",
        1,
        13
       ],
       2
      ],
      "obs": [],
      "result": [
       "P",
       1,
       13
      ]
     },
     {
      "owner": "vm",
      "method": "normalizePosition",
      "args": [
       [
        "P",
        1,
        8
       ],
       0
      ],
      "obs": [],
      "result": [
       "P",
       1,
       8
      ]
     },
     {
      "owner": "vm",
      "method": "normalizePosition",
      "args": [
       [
        "P",
        1,
        9
       ],
       0
      ],
      "obs": [],
      "result": [
       "P",
       1,
       8
      ]
     },
     {
      "owner": "vm",
      "method": "normalizePosition",
      "args": [
       [
        "P",
        1,
        11
       ],
       0
      ],
      "obs": [],
      "result": [
       "P",
       1,
       8
      ]
     },
     {
      "owner": "vm",
      "method": "normalizePosition",
      "args": [
       [
        "P",
        1,
        12
       ],
       0
      ],
      "obs": [],
      "result": [
       "P",
       1,
       8
      ]
     },
     {
      "owner": "vm",
      "method": "normalizePosition",
      "args": [
       [
        "P",
        1,
        13
       ],
       0
      ],
      "obs": [],
      "result": [
       "P",
       1,
       8
      ]
     },
     {
      "owner": "vm",
      "method": "normalizePosition",
      "args": [
       [
        "P",
        1,
        8
       ],
       1
      ],
      "obs": [],
      "result": [
       "P",
       1,
       13
      ]
     },
     {
      "owner": "vm",
      "method": "normalizePosition",
      "args": [
       [
        "P",
        1,
        9
       ],
       1
      ],
      "obs": [],
      "result": [
       "P",
       1,
       13
      ]
     },
     {
      "owner": "vm",
      "method": "normalizePosition",
      "args": [
       [
        "P",
        1,
        11
       ],
       1
      ],
      "obs": [],
      "result": [
       "P",
       1,
       13
      ]
     },
     {
      "owner": "vm",
      "method": "normalizePosition",
      "args": [
       [
        "P",
        1,
        12
       ],
       1
      ],
      "obs": [],
      "result": [
       "P",
       1,
       13
      ]
     },
     {
      "owner": "vm",
      "method": "normalizePosition",
      "args": [
       [
        "P",
        1,
        13
       ],
       1
      ],
      "obs": [],
      "result": [
       "P",
       1,
       13
      ]
     }
    ],
    "handlerLog": [],
    "events": []
   }
  ],
  [
   "ViewModel :: issue #193262: Incorrect implementation of modifyPosition",
   {
    "text": [
     "just some text"
    ],
    "options": {
     "wordWrap": "wordWrapColumn",
     "wordWrapColumn": 5
    },
    "steps": [
     {
      "owner": "vm",
      "method": "modifyPosition",
      "args": [
       [
        "P",
        3,
        2
       ],
       -1
      ],
      "obs": [],
      "result": [
       "P",
       3,
       1
      ]
     }
    ],
    "handlerLog": [],
    "events": []
   }
  ],
  [
   "ViewModel :: hidden areas must always leave at least one visible line :: replacing the only visible line content does not make it hidden",
   {
    "text": [
     "line1",
     "line2",
     "line3"
    ],
    "options": {},
    "steps": [
     {
      "owner": "vm",
      "method": "setHiddenAreas",
      "args": [
       [
        [
         "R",
         1,
         1,
         1,
         1
        ],
        [
         "R",
         3,
         1,
         3,
         1
        ]
       ]
      ],
      "obs": [
       [
        "event",
        "ModelDecorationsChangedEvent"
       ],
       [
        "event",
        "ScrollChangedEvent"
       ],
       [
        "event",
        "ContentSizeChangedEvent"
       ],
       [
        "event",
        "HiddenAreasChangedEvent"
       ]
      ],
      "result": null
     },
     {
      "owner": "vm",
      "method": "getLineCount",
      "args": [],
      "obs": [],
      "result": 1
     },
     {
      "owner": "model",
      "method": "applyEdits",
      "args": [
       [
        {
         "range": [
          "R",
          2,
          1,
          2,
          6
         ],
         "text": "new content",
         "forceMoveMarkers": false
        }
       ]
      ],
      "obs": [
       [
        "event",
        "ModelContentChangedEvent"
       ],
       [
        "event",
        "ModelDecorationsChangedEvent"
       ]
      ],
      "result": null
     },
     {
      "owner": "vm",
      "method": "getLineCount",
      "args": [],
      "obs": [],
      "result": 1
     },
     {
      "owner": "vm",
      "method": "getLineCount",
      "args": [],
      "obs": [],
      "result": 1
     }
    ],
    "handlerLog": [],
    "events": []
   }
  ],
  [
   "ViewModel :: hidden areas must always leave at least one visible line :: deleting the only visible line when it is the last line",
   {
    "text": [
     "line1",
     "line2",
     "line3"
    ],
    "options": {},
    "steps": [
     {
      "owner": "vm",
      "method": "setHiddenAreas",
      "args": [
       [
        [
         "R",
         1,
         1,
         2,
         1
        ]
       ]
      ],
      "obs": [
       [
        "event",
        "ModelDecorationsChangedEvent"
       ],
       [
        "event",
        "ScrollChangedEvent"
       ],
       [
        "event",
        "ContentSizeChangedEvent"
       ],
       [
        "event",
        "HiddenAreasChangedEvent"
       ]
      ],
      "result": null
     },
     {
      "owner": "vm",
      "method": "getLineCount",
      "args": [],
      "obs": [],
      "result": 1
     },
     {
      "owner": "model",
      "method": "applyEdits",
      "args": [
       [
        {
         "range": [
          "R",
          2,
          6,
          3,
          6
         ],
         "text": null,
         "forceMoveMarkers": false
        }
       ]
      ],
      "obs": [
       [
        "event",
        "ContentSizeChangedEvent"
       ],
       [
        "event",
        "ModelContentChangedEvent"
       ],
       [
        "event",
        "ModelDecorationsChangedEvent"
       ]
      ],
      "result": null
     },
     {
      "owner": "vm",
      "method": "getLineCount",
      "args": [],
      "obs": [],
      "result": 1
     },
     {
      "owner": "vm",
      "method": "getLineCount",
      "args": [],
      "obs": [],
      "result": 1
     }
    ],
    "handlerLog": [],
    "events": []
   }
  ],
  [
   "ViewModel :: hidden areas must always leave at least one visible line :: deleting the only visible line when it is in the middle",
   {
    "text": [
     "line1",
     "line2",
     "line3",
     "line4",
     "line5"
    ],
    "options": {},
    "steps": [
     {
      "owner": "vm",
      "method": "setHiddenAreas",
      "args": [
       [
        [
         "R",
         1,
         1,
         2,
         1
        ],
        [
         "R",
         4,
         1,
         5,
         1
        ]
       ]
      ],
      "obs": [
       [
        "event",
        "ModelDecorationsChangedEvent"
       ],
       [
        "event",
        "ScrollChangedEvent"
       ],
       [
        "event",
        "ContentSizeChangedEvent"
       ],
       [
        "event",
        "HiddenAreasChangedEvent"
       ]
      ],
      "result": null
     },
     {
      "owner": "vm",
      "method": "getLineCount",
      "args": [],
      "obs": [],
      "result": 1
     },
     {
      "owner": "model",
      "method": "applyEdits",
      "args": [
       [
        {
         "range": [
          "R",
          2,
          6,
          4,
          1
         ],
         "text": null,
         "forceMoveMarkers": false
        }
       ]
      ],
      "obs": [
       [
        "event",
        "ContentSizeChangedEvent"
       ],
       [
        "event",
        "ModelContentChangedEvent"
       ],
       [
        "event",
        "ModelDecorationsChangedEvent"
       ]
      ],
      "result": null
     },
     {
      "owner": "vm",
      "method": "getLineCount",
      "args": [],
      "obs": [],
      "result": 1
     },
     {
      "owner": "vm",
      "method": "getLineCount",
      "args": [],
      "obs": [],
      "result": 1
     }
    ],
    "handlerLog": [],
    "events": []
   }
  ],
  [
   "ViewModel :: hidden areas must always leave at least one visible line :: undo that removes the only visible line",
   {
    "text": [
     "line1"
    ],
    "options": {},
    "steps": [
     {
      "owner": "vm",
      "method": "getLineCount",
      "args": [],
      "obs": [],
      "result": 1
     },
     {
      "owner": "model",
      "method": "pushEditOperations",
      "args": [
       [
        {
         "range": [
          "R",
          1,
          6,
          1,
          6
         ],
         "text": "\nline2\nline3\nline4\nline5",
         "forceMoveMarkers": false
        }
       ]
      ],
      "obs": [
       [
        "event",
        "ScrollChangedEvent"
       ],
       [
        "event",
        "ContentSizeChangedEvent"
       ],
       [
        "event",
        "ModelContentChangedEvent"
       ],
       [
        "event",
        "ModelDecorationsChangedEvent"
       ]
      ],
      "result": null
     },
     {
      "owner": "vm",
      "method": "getLineCount",
      "args": [],
      "obs": [],
      "result": 5
     },
     {
      "owner": "vm",
      "method": "setHiddenAreas",
      "args": [
       [
        [
         "R",
         1,
         1,
         2,
         1
        ],
        [
         "R",
         4,
         1,
         5,
         1
        ]
       ]
      ],
      "obs": [
       [
        "event",
        "ModelDecorationsChangedEvent"
       ],
       [
        "event",
        "ScrollChangedEvent"
       ],
       [
        "event",
        "ContentSizeChangedEvent"
       ],
       [
        "event",
        "HiddenAreasChangedEvent"
       ]
      ],
      "result": null
     },
     {
      "owner": "vm",
      "method": "getLineCount",
      "args": [],
      "obs": [],
      "result": 1
     },
     {
      "owner": "model",
      "method": "undo",
      "args": [],
      "obs": [
       [
        "event",
        "ContentSizeChangedEvent"
       ],
       [
        "event",
        "ModelContentChangedEvent"
       ],
       [
        "event",
        "ModelDecorationsChangedEvent"
       ]
      ],
      "result": null
     },
     {
      "owner": "vm",
      "method": "getLineCount",
      "args": [],
      "obs": [],
      "result": 1
     },
     {
      "owner": "vm",
      "method": "getLineCount",
      "args": [],
      "obs": [],
      "result": 1
     }
    ],
    "handlerLog": [],
    "events": []
   }
  ],
  [
   "ViewModel :: hidden areas must always leave at least one visible line :: deleting the only visible line between two hidden areas leaves all lines hidden",
   {
    "text": [
     "line1",
     "line2",
     "line3",
     "line4",
     "line5",
     "line6",
     "line7",
     "line8"
    ],
    "options": {},
    "steps": [
     {
      "owner": "vm",
      "method": "getLineCount",
      "args": [],
      "obs": [],
      "result": 8
     },
     {
      "owner": "vm",
      "method": "setHiddenAreas",
      "args": [
       [
        [
         "R",
         1,
         1,
         5,
         1
        ],
        [
         "R",
         7,
         1,
         8,
         1
        ]
       ]
      ],
      "obs": [
       [
        "event",
        "ModelDecorationsChangedEvent"
       ],
       [
        "event",
        "ScrollChangedEvent"
       ],
       [
        "event",
        "ContentSizeChangedEvent"
       ],
       [
        "event",
        "HiddenAreasChangedEvent"
       ]
      ],
      "result": null
     },
     {
      "owner": "vm",
      "method": "getLineCount",
      "args": [],
      "obs": [],
      "result": 1
     },
     {
      "owner": "model",
      "method": "applyEdits",
      "args": [
       [
        {
         "range": [
          "R",
          6,
          1,
          8,
          5
         ],
         "text": null,
         "forceMoveMarkers": false
        }
       ]
      ],
      "obs": [
       [
        "event",
        "ModelContentChangedEvent"
       ],
       [
        "event",
        "ModelDecorationsChangedEvent"
       ]
      ],
      "result": null
     },
     {
      "owner": "vm",
      "method": "getLineCount",
      "args": [],
      "obs": [],
      "result": 1
     },
     {
      "owner": "vm",
      "method": "getLineCount",
      "args": [],
      "obs": [],
      "result": 1
     }
    ],
    "handlerLog": [],
    "events": []
   }
  ],
  [
   "ViewModel :: hidden areas must always leave at least one visible line :: multiple visible lines deleted leaving only hidden lines",
   {
    "text": [
     "hidden1",
     "hidden2",
     "visible1",
     "visible2",
     "hidden3",
     "hidden4"
    ],
    "options": {},
    "steps": [
     {
      "owner": "vm",
      "method": "setHiddenAreas",
      "args": [
       [
        [
         "R",
         1,
         1,
         2,
         1
        ],
        [
         "R",
         5,
         1,
         6,
         1
        ]
       ]
      ],
      "obs": [
       [
        "event",
        "ModelDecorationsChangedEvent"
       ],
       [
        "event",
        "ScrollChangedEvent"
       ],
       [
        "event",
        "ContentSizeChangedEvent"
       ],
       [
        "event",
        "HiddenAreasChangedEvent"
       ]
      ],
      "result": null
     },
     {
      "owner": "vm",
      "method": "getLineCount",
      "args": [],
      "obs": [],
      "result": 2
     },
     {
      "owner": "model",
      "method": "applyEdits",
      "args": [
       [
        {
         "range": [
          "R",
          2,
          8,
          5,
          1
         ],
         "text": null,
         "forceMoveMarkers": false
        }
       ]
      ],
      "obs": [
       [
        "event",
        "ScrollChangedEvent"
       ],
       [
        "event",
        "ContentSizeChangedEvent"
       ],
       [
        "event",
        "ModelContentChangedEvent"
       ],
       [
        "event",
        "ModelDecorationsChangedEvent"
       ]
      ],
      "result": null
     },
     {
      "owner": "vm",
      "method": "getLineCount",
      "args": [],
      "obs": [],
      "result": 1
     },
     {
      "owner": "vm",
      "method": "getLineCount",
      "args": [],
      "obs": [],
      "result": 1
     }
    ],
    "handlerLog": [],
    "events": []
   }
  ],
  [
   "ViewModel :: hidden areas must always leave at least one visible line :: hidden areas from multiple sources that overlap produce valid merged result",
   {
    "text": [
     "line1",
     "line2",
     "line3",
     "line4",
     "line5",
     "line6",
     "line7",
     "line8",
     "line9",
     "line10"
    ],
    "options": {},
    "steps": [
     {
      "owner": "vm",
      "method": "setHiddenAreas",
      "args": [
       [
        [
         "R",
         1,
         1,
         8,
         1
        ]
       ],
       "sourceA"
      ],
      "obs": [
       [
        "event",
        "ModelDecorationsChangedEvent"
       ],
       [
        "event",
        "ScrollChangedEvent"
       ],
       [
        "event",
        "ContentSizeChangedEvent"
       ],
       [
        "event",
        "HiddenAreasChangedEvent"
       ]
      ],
      "result": null
     },
     {
      "owner": "vm",
      "method": "setHiddenAreas",
      "args": [
       [
        [
         "R",
         2,
         1,
         3,
         1
        ],
        [
         "R",
         5,
         1,
         6,
         1
        ],
        [
         "R",
         8,
         1,
         9,
         1
        ]
       ],
       "sourceB"
      ],
      "obs": [
       [
        "event",
        "ModelDecorationsChangedEvent"
       ],
       [
        "event",
        "ScrollChangedEvent"
       ],
       [
        "event",
        "ContentSizeChangedEvent"
       ],
       [
        "event",
        "HiddenAreasChangedEvent"
       ]
      ],
      "result": null
     },
     {
      "owner": "vm",
      "method": "getLineCount",
      "args": [],
      "obs": [],
      "result": 1
     },
     {
      "owner": "vm",
      "method": "getHiddenAreas",
      "args": [],
      "obs": [],
      "result": [
       [
        "R",
        1,
        1,
        9,
        1
       ]
      ]
     }
    ],
    "handlerLog": [],
    "events": []
   }
  ],
  [
   "ViewModel :: hidden areas must always leave at least one visible line :: tab size change with drifted hidden area decorations must not leave 0 visible lines",
   {
    "text": [
     "line1",
     "line2",
     "line3"
    ],
    "options": {},
    "steps": [
     {
      "owner": "vm",
      "method": "setHiddenAreas",
      "args": [
       [
        [
         "R",
         1,
         1,
         2,
         1
        ]
       ]
      ],
      "obs": [
       [
        "event",
        "ModelDecorationsChangedEvent"
       ],
       [
        "event",
        "ScrollChangedEvent"
       ],
       [
        "event",
        "ContentSizeChangedEvent"
       ],
       [
        "event",
        "HiddenAreasChangedEvent"
       ]
      ],
      "result": null
     },
     {
      "owner": "vm",
      "method": "getLineCount",
      "args": [],
      "obs": [],
      "result": 1
     },
     {
      "owner": "model",
      "method": "applyEdits",
      "args": [
       [
        {
         "range": [
          "R",
          2,
          1,
          2,
          1
         ],
         "text": "x\n",
         "forceMoveMarkers": false
        }
       ]
      ],
      "obs": [
       [
        "event",
        "ModelContentChangedEvent"
       ],
       [
        "event",
        "ModelDecorationsChangedEvent"
       ]
      ],
      "result": null
     },
     {
      "owner": "model",
      "method": "applyEdits",
      "args": [
       [
        {
         "range": [
          "R",
          3,
          1,
          3,
          1
         ],
         "text": "y\n",
         "forceMoveMarkers": false
        }
       ]
      ],
      "obs": [
       [
        "event",
        "ModelContentChangedEvent"
       ],
       [
        "event",
        "ModelDecorationsChangedEvent"
       ]
      ],
      "result": null
     },
     {
      "owner": "model",
      "method": "applyEdits",
      "args": [
       [
        {
         "range": [
          "R",
          4,
          1,
          5,
          6
         ],
         "text": "",
         "forceMoveMarkers": false
        }
       ]
      ],
      "obs": [
       [
        "event",
        "ContentSizeChangedEvent"
       ],
       [
        "event",
        "ModelContentChangedEvent"
       ],
       [
        "event",
        "ModelDecorationsChangedEvent"
       ]
      ],
      "result": null
     },
     {
      "owner": "model",
      "method": "updateOptions",
      "args": [
       {
        "tabSize": 8
       }
      ],
      "obs": [
       [
        "event",
        "ModelOptionsChangedEvent"
       ]
      ],
      "result": null
     },
     {
      "owner": "vm",
      "method": "getLineCount",
      "args": [],
      "obs": [],
      "result": 1
     },
     {
      "owner": "vm",
      "method": "getLineCount",
      "args": [],
      "obs": [],
      "result": 1
     }
    ],
    "handlerLog": [],
    "events": []
   }
  ]
 ],
 "skipped": [
  "ViewModel :: view models react first to model changes"
 ]
}
''';

void main() {
  test('official ViewModel suites replayed against TS trace', () {
    runAll();
    print('batch845: cases=${(jsonDecode(_truthJson) as Map)['cases'].length}, '
        'steps=$totalSteps, events=$totalEvents, '
        'handlerEvents=$totalHandlerCalls');
    expect(
      mismatches,
      isEmpty,
      reason: mismatches.take(10).join('\n'),
    );
  });
}
