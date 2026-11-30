// ---------------------------------------------------------------------------
// Generated 1:1 from vscode/src/vs/editor/test/common/services/modelService.test.ts
// @bfbf12b (batch846, record-replay).
// Do not edit by hand — regenerate with tool/ts2dart/_gen_batch846.py.
//
// The official test bodies were executed against the REAL TypeScript
// `ModelService` (services/modelService.ts) and the REAL `TextModel`, with the
// REAL `TestConfigurationService`, `TestTextResourcePropertiesService` and
// `UndoRedoService`. `createModelServices` / `createTextModel` were replaced by
// a minimal instantiation shim wiring those same real services (the official
// helper depends on the sinon-based `TestInstantiationService`).
//
// Every test-visible call on `modelService` / `TextModel` / the static
// `_computeEdits` / `createTextBuffer` is recorded as one step
// `{owner, method, args, result, events}`. `events` holds the `ModelService`
// events (`onModelAdded` / `onModelRemoved` / `onModelLanguageChanged`) fired
// while that call was running. This file replays exactly those steps on the
// REAL ported Dart `ModelService` + `TextModel` and compares every normalized
// result and per-step event list 1:1.
//
// Skipped: none — all 20 official cases are replayed.
// ---------------------------------------------------------------------------

// ignore_for_file: avoid_print, non_constant_identifier_names

import 'dart:convert' show jsonDecode, jsonEncode;

import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/src/monaco/base/common/event.dart' show Event;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/base/common/uri.dart' show URI;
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
    show ICursorStateComputer, IValidEditOperationCarrier;
import 'package:semi_design_flutter/src/monaco/editor/common/model/piece_tree_text_buffer/piece_tree_text_buffer.dart'
    show ITextBuffer;
import 'package:semi_design_flutter/src/monaco/editor/common/model/text_model.dart'
    show ITextModelCreationOptions, TextModel, createTextBuffer;
import 'package:semi_design_flutter/src/monaco/editor/common/services/model.dart'
    show ITextModelForModelService;
import 'package:semi_design_flutter/src/monaco/editor/common/services/model_service.dart'
    show ModelService;
import 'package:semi_design_flutter/src/monaco/editor/common/tokens/line_tokens.dart'
    show ILanguageIdCodec;
import 'package:semi_design_flutter/src/monaco/editor/test/common/services/test_text_resource_properties_service.dart'
    show TestTextResourcePropertiesService;
import 'package:semi_design_flutter/src/monaco/platform/configuration/test/common/test_configuration_service.dart'
    show TestConfigurationService;
import 'package:semi_design_flutter/src/monaco/platform/instantiation/common/instantiation.dart'
    show IInstantiationServiceType;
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

final _LanguageService _languageService = _LanguageService();
final _LanguageConfigurationService _languageConfigurationService =
    _LanguageConfigurationService();
final _InstantiationService _instantiationService = _InstantiationService();

// ---------------------------------------------------------------------------
// Normalization helpers.
// ---------------------------------------------------------------------------
Object? _norm(Object? v) {
  if (v == null) return null;
  if (v is bool || v is String) return v;
  if (v is num) {
    if (v is double) {
      if (v.isNaN) return 'NaN';
      if (v == double.infinity) return 'Infinity';
      if (v == double.negativeInfinity) return '-Infinity';
    }
    return v;
  }
  if (v is Selection) {
    return <Object?>[
      'S', v.selectionStartLineNumber, v.selectionStartColumn,
      v.positionLineNumber, v.positionColumn,
    ];
  }
  if (v is Position) return <Object?>['P', v.lineNumber, v.column];
  if (v is Range) {
    return <Object?>[
      'R', v.startLineNumber, v.startColumn, v.endLineNumber, v.endColumn,
    ];
  }
  if (v is List) return v.map(_norm).toList();
  if (v is Map) {
    return v.map((Object? k, Object? val) => MapEntry<Object?, Object?>(k, _norm(val)));
  }
  return v.toString();
}

Map<String, Object?> _editNorm(ISingleEditOperation e) => <String, Object?>{
      'range': _norm(e.range),
      'text': e.text,
      'forceMoveMarkers': e.forceMoveMarkers == true,
    };

Range _rangeFrom(Object? v) {
  final List<Object?> l = v as List<Object?>;
  return Range((l[1] as num).toInt(), (l[2] as num).toInt(),
      (l[3] as num).toInt(), (l[4] as num).toInt());
}

Selection _selectionFrom(Object? v) {
  final List<Object?> l = v as List<Object?>;
  return Selection((l[1] as num).toInt(), (l[2] as num).toInt(),
      (l[3] as num).toInt(), (l[4] as num).toInt());
}

ISingleEditOperation _editFrom(Object? raw) {
  final Map<String, Object?> m = (raw as Map).cast<String, Object?>();
  return ISingleEditOperation(
    _rangeFrom(m['range']),
    m['text'] as String?,
    forceMoveMarkers: m['forceMoveMarkers'] as bool?,
  );
}

Object? _resultNorm(String owner, String method, Object? res) {
  if (owner.startsWith('model:') && method == 'getOptions') {
    final dynamic o = res;
    return <Object?>[
      'opts',
      _norm(o.tabSize),
      _norm(o.indentSize),
      o.insertSpaces,
      _norm(o.originalIndentSize),
      o.defaultEOL,
      o.trimAutoWhitespace,
    ];
  }
  return _norm(res);
}

// ---------------------------------------------------------------------------
// Replay.
// ---------------------------------------------------------------------------
class _Runner {
  _Runner(this.name, this.data, this.mismatches);

  final String name;
  final Map<String, Object?> data;
  final List<String> mismatches;

  late final TestConfigurationService configService;
  late final UndoRedoService undoRedoService;
  late final ModelService modelService;

  final Map<int, Object?> objects = <int, Object?>{};
  final Map<Object, int> objIds = <Object, int>{};
  final List<IDisposable> _subscriptions = <IDisposable>[];
  final List<Object?> events = <Object?>[];
  List<Object?>? _stepEvents;

  void run() {
    configService = TestConfigurationService();
    for (final Object? raw in (data['setup'] as List<Object?>)) {
      final List<Object?> e = raw as List<Object?>;
      final String? root = e[2] as String?;
      configService.setUserConfiguration(
        e[0] as String,
        e[1],
        root == null ? null : URI.parse(root),
      );
    }

    undoRedoService = UndoRedoService(_DialogService(), _NotificationService());
    modelService = ModelService(
      configService,
      TestTextResourcePropertiesService(configService),
      undoRedoService,
      _instantiationService,
      textModelFactory: _createTextModelForService,
    );
    _subscriptions.add(modelService.onModelAdded(
        (ITextModelForModelService m) => _pushEvent(<Object?>['onModelAdded', m])));
    _subscriptions.add(modelService.onModelRemoved(
        (ITextModelForModelService m) => _pushEvent(<Object?>['onModelRemoved', m])));
    _subscriptions.add(modelService.onModelLanguageChanged(
        (({ITextModelForModelService model, String oldLanguageId}) e) =>
            _pushEvent(<Object?>[
              'onModelLanguageChanged', e.model, e.oldLanguageId,
            ])));

    final List<Object?> steps = data['steps'] as List<Object?>;
    for (int i = 0; i < steps.length; i++) {
      final Map<String, Object?> step =
          (steps[i] as Map).cast<String, Object?>();
      _stepEvents = <Object?>[];
      Object? actual;
      try {
        actual = _invoke(step);
      } catch (e) {
        _stepEvents = null;
        mismatches.add('$name [$i] ${step['owner']}.${step['method']} threw: $e');
        continue;
      }
      final List<Object?> stepEvents = _stepEvents!;
      _stepEvents = null;

      final Object? actualNorm = _resultNorm(
          step['owner'] as String, step['method'] as String, actual);
      final Object? expectedNorm = step['result'];
      if (jsonEncode(actualNorm) != jsonEncode(expectedNorm)) {
        mismatches.add('$name [$i] ${step['owner']}.${step['method']} result: '
            'expected ${jsonEncode(expectedNorm)} got ${jsonEncode(actualNorm)}');
      }
      final List<Object?> eventNorms =
          stepEvents.map(_eventNorm).toList();
      if (jsonEncode(eventNorms) != jsonEncode(step['events'])) {
        mismatches.add('$name [$i] ${step['owner']}.${step['method']} events: '
            'expected ${jsonEncode(step['events'])} got ${jsonEncode(eventNorms)}');
      }
    }

    final List<Object?> globalEventNorms = events.map(_eventNorm).toList();
    if (jsonEncode(globalEventNorms) != jsonEncode(data['events'])) {
      mismatches.add('$name events: expected ${jsonEncode(data['events'])} '
          'got ${jsonEncode(globalEventNorms)}');
    }

    for (final IDisposable s in _subscriptions) {
      s.dispose();
    }
    modelService.dispose();
  }

  void _pushEvent(Object? rec) {
    if (_stepEvents != null) {
      _stepEvents!.add(rec);
    } else {
      events.add(rec);
    }
  }

  Object? _eventNorm(Object? rec) {
    final List<Object?> e = rec as List<Object?>;
    if (e[0] == 'onModelAdded' || e[0] == 'onModelRemoved') {
      return <Object?>[e[0], objIds[e[1]]];
    }
    return e;
  }

  void _register(int id, Object obj) {
    objects[id] = obj;
    objIds[obj] = id;
  }

  TextModel _createTextModelForService(
    Object value,
    Object languageIdOrSelection,
    ITextModelCreationOptions creationOptions,
    URI? associatedResource,
  ) {
    return TextModel(
      value,
      languageIdOrSelection,
      creationOptions,
      associatedResource: associatedResource,
      undoRedoService: undoRedoService,
      languageService: _languageService,
      languageConfigurationService: _languageConfigurationService,
      instantiationService: _instantiationService,
    );
  }

  Object? _invoke(Map<String, Object?> step) {
    final String owner = step['owner'] as String;
    final String method = step['method'] as String;
    final List<Object?> args = (step['args'] as List).cast<Object?>();

    if (owner == 'modelService') {
      switch (method) {
        case 'createModel':
          final ITextModelForModelService r = modelService.createModel(
            args[0] as Object,
            null,
            args[2] == null ? null : URI.parse(args[2] as String),
            args[3] as bool,
          );
          final TextModel m = r as TextModel;
          final int id = ((step['result'] as List)[1]) as int;
          _register(id, m);
          return <Object?>['model', id];
        case 'destroyModel':
          modelService.destroyModel(URI.parse(args[0] as String));
          return null;
        case 'getModel':
          final ITextModelForModelService? m =
              modelService.getModel(URI.parse(args[0] as String));
          return m == null ? null : <Object?>['model', objIds[m]];
        case 'getModels':
          return modelService
              .getModels()
              .map((ITextModelForModelService m) => <Object?>['model', objIds[m]])
              .toList();
        case 'updateModel':
          throw StateError('updateModel is not exercised by this suite');
        case 'getCreationOptions':
          modelService.getCreationOptions(args[0] as Object,
              args[1] == null ? null : URI.parse(args[1] as String),
              args[2] as bool);
          return null;
        default:
          throw StateError('unknown modelService method: $method');
      }
    }

    if (owner == 'helper' && method == 'createTextModel') {
      final TextModel m = TextModel(
        args[0] as String,
        args[1] as String,
        TextModel.DEFAULT_CREATION_OPTIONS,
        undoRedoService: UndoRedoService(_DialogService(), _NotificationService()),
        languageService: _languageService,
        languageConfigurationService: _languageConfigurationService,
        instantiationService: _instantiationService,
      );
      final int id = ((step['result'] as List)[1]) as int;
      _register(id, m);
      return <Object?>['model', id];
    }

    if (owner == 'buffer' && method == 'new') {
      final ITextBuffer b =
          createTextBuffer(args[0] as Object, args[1] as int).textBuffer;
      final int id = ((step['result'] as List)[1]) as int;
      _register(id, b);
      return <Object?>['buffer', id];
    }

    if (owner == 'static' && method == 'computeEdits') {
      final TextModel m = objects[args[0] as int]! as TextModel;
      final ITextBuffer b = objects[args[1] as int]! as ITextBuffer;
      return ModelService.computeEdits(m, b).map(_editNorm).toList();
    }

    if (owner.startsWith('model:')) {
      final int id = int.parse(owner.substring('model:'.length));
      final TextModel m = objects[id]! as TextModel;
      switch (method) {
        case 'getOptions':
          return m.getOptions();
        case 'getValue':
          return m.getValue();
        case 'getValueLength':
          return m.getValueLength();
        case 'getVersionId':
          return m.getVersionId();
        case 'getAlternativeVersionId':
          return m.getAlternativeVersionId();
        case 'getLanguageId':
          return m.getLanguageId();
        case 'getLineCount':
          return m.getLineCount();
        case 'getLineContent':
          return m.getLineContent((args[0] as num).toInt());
        case 'pushEditOperations':
          final List<Selection>? before = args[0] == null
              ? null
              : (args[0] as List).map(_selectionFrom).toList();
          final List<Object?> edits =
              (args[1] as List).map(_editFrom).toList();
          final Object? computerRaw = args[2];
          final ICursorStateComputer? computer = computerRaw == null
              ? null
              : (List<IValidEditOperationCarrier> inverse) =>
                  ((computerRaw as Map)['returns'] as List)
                      .map(_selectionFrom)
                      .toList();
          return m.pushEditOperations(before, edits, computer);
        case 'pushStackElement':
          m.pushStackElement();
          return null;
        case 'pushEOL':
          m.pushEOL((args[0] as num).toInt());
          return null;
        case 'undo':
          m.undo();
          return null;
        case 'redo':
          m.redo();
          return null;
        case 'setValue':
          m.setValue(args[0] as Object);
          return null;
        case 'dispose':
          m.dispose();
          return null;
        default:
          throw StateError('unknown model method: $method');
      }
    }

    throw StateError('unknown owner: $owner');
  }
}

final List<String> mismatches = <String>[];
int totalSteps = 0;
int totalStepsEvents = 0;
int totalEvents = 0;

void runAll() {
  final Map<String, Object?> truth =
      jsonDecode(_truthJson) as Map<String, Object?>;
  final List<Object?> cases = truth['cases'] as List<Object?>;
  mismatches.clear();
  totalSteps = 0;
  totalStepsEvents = 0;
  totalEvents = 0;
  for (final Object? raw in cases) {
    final List<Object?> pair = raw as List<Object?>;
    final String name = pair[0] as String;
    final Map<String, Object?> data =
        (pair[1] as Map).cast<String, Object?>();
    final List<Object?> steps = data['steps'] as List<Object?>;
    totalSteps += steps.length;
    for (final Object? rawStep in steps) {
      totalStepsEvents +=
          ((rawStep as Map)['events'] as List).length;
    }
    totalEvents += (data['events'] as List).length;
    _Runner(name, data, mismatches).run();
  }
}

const String _truthJson = r'''
{
 "source": "modelService.test.ts",
 "cases": [
  [
   "EOL setting respected depending on root",
   {
    "setup": [
     [
      "files",
      {
       "eol": "\n"
      },
      null
     ],
     [
      "files",
      {
       "eol": "\r\n"
      },
      "file:///myroot"
     ]
    ],
    "steps": [
     {
      "owner": "modelService",
      "method": "createModel",
      "args": [
       "farboo",
       null,
       null,
       false
      ],
      "result": [
       "model",
       1
      ],
      "events": [
       [
        "onModelAdded",
        1
       ]
      ]
     },
     {
      "owner": "modelService",
      "method": "createModel",
      "args": [
       "farboo",
       null,
       "file:///myroot/myfile.txt",
       false
      ],
      "result": [
       "model",
       2
      ],
      "events": [
       [
        "onModelAdded",
        2
       ]
      ]
     },
     {
      "owner": "modelService",
      "method": "createModel",
      "args": [
       "farboo",
       null,
       "file:///other/myfile.txt",
       false
      ],
      "result": [
       "model",
       3
      ],
      "events": [
       [
        "onModelAdded",
        3
       ]
      ]
     },
     {
      "owner": "model:1",
      "method": "getOptions",
      "args": [],
      "result": [
       "opts",
       4,
       4,
       true,
       "tabSize",
       1,
       true
      ],
      "events": []
     },
     {
      "owner": "model:2",
      "method": "getOptions",
      "args": [],
      "result": [
       "opts",
       4,
       4,
       true,
       "tabSize",
       2,
       true
      ],
      "events": []
     },
     {
      "owner": "model:3",
      "method": "getOptions",
      "args": [],
      "result": [
       "opts",
       4,
       4,
       true,
       "tabSize",
       1,
       true
      ],
      "events": []
     },
     {
      "owner": "model:1",
      "method": "dispose",
      "args": [],
      "result": null,
      "events": [
       [
        "onModelRemoved",
        1
       ]
      ]
     },
     {
      "owner": "model:2",
      "method": "dispose",
      "args": [],
      "result": null,
      "events": [
       [
        "onModelRemoved",
        2
       ]
      ]
     },
     {
      "owner": "model:3",
      "method": "dispose",
      "args": [],
      "result": null,
      "events": [
       [
        "onModelRemoved",
        3
       ]
      ]
     }
    ],
    "events": []
   }
  ],
  [
   "_computeEdits no change",
   {
    "setup": [
     [
      "files",
      {
       "eol": "\n"
      },
      null
     ],
     [
      "files",
      {
       "eol": "\r\n"
      },
      "file:///myroot"
     ]
    ],
    "steps": [
     {
      "owner": "helper",
      "method": "createTextModel",
      "args": [
       "This is line one\nand this is line number two\nit is followed by #3\nand finished with the fourth.",
       "plaintext"
      ],
      "result": [
       "model",
       4
      ],
      "events": []
     },
     {
      "owner": "buffer",
      "method": "new",
      "args": [
       "This is line one\nand this is line number two\nit is followed by #3\nand finished with the fourth.",
       1
      ],
      "result": [
       "buffer",
       5
      ],
      "events": []
     },
     {
      "owner": "static",
      "method": "computeEdits",
      "args": [
       4,
       5
      ],
      "result": [],
      "events": []
     }
    ],
    "events": []
   }
  ],
  [
   "_computeEdits first line changed",
   {
    "setup": [
     [
      "files",
      {
       "eol": "\n"
      },
      null
     ],
     [
      "files",
      {
       "eol": "\r\n"
      },
      "file:///myroot"
     ]
    ],
    "steps": [
     {
      "owner": "helper",
      "method": "createTextModel",
      "args": [
       "This is line one\nand this is line number two\nit is followed by #3\nand finished with the fourth.",
       "plaintext"
      ],
      "result": [
       "model",
       6
      ],
      "events": []
     },
     {
      "owner": "buffer",
      "method": "new",
      "args": [
       "This is line One\nand this is line number two\nit is followed by #3\nand finished with the fourth.",
       1
      ],
      "result": [
       "buffer",
       7
      ],
      "events": []
     },
     {
      "owner": "static",
      "method": "computeEdits",
      "args": [
       6,
       7
      ],
      "result": [
       {
        "range": [
         "R",
         1,
         1,
         2,
         1
        ],
        "text": "This is line One\n",
        "forceMoveMarkers": true
       }
      ],
      "events": []
     }
    ],
    "events": []
   }
  ],
  [
   "_computeEdits EOL changed",
   {
    "setup": [
     [
      "files",
      {
       "eol": "\n"
      },
      null
     ],
     [
      "files",
      {
       "eol": "\r\n"
      },
      "file:///myroot"
     ]
    ],
    "steps": [
     {
      "owner": "helper",
      "method": "createTextModel",
      "args": [
       "This is line one\nand this is line number two\nit is followed by #3\nand finished with the fourth.",
       "plaintext"
      ],
      "result": [
       "model",
       8
      ],
      "events": []
     },
     {
      "owner": "buffer",
      "method": "new",
      "args": [
       "This is line one\r\nand this is line number two\r\nit is followed by #3\r\nand finished with the fourth.",
       1
      ],
      "result": [
       "buffer",
       9
      ],
      "events": []
     },
     {
      "owner": "static",
      "method": "computeEdits",
      "args": [
       8,
       9
      ],
      "result": [],
      "events": []
     }
    ],
    "events": []
   }
  ],
  [
   "_computeEdits EOL and other change 1",
   {
    "setup": [
     [
      "files",
      {
       "eol": "\n"
      },
      null
     ],
     [
      "files",
      {
       "eol": "\r\n"
      },
      "file:///myroot"
     ]
    ],
    "steps": [
     {
      "owner": "helper",
      "method": "createTextModel",
      "args": [
       "This is line one\nand this is line number two\nit is followed by #3\nand finished with the fourth.",
       "plaintext"
      ],
      "result": [
       "model",
       10
      ],
      "events": []
     },
     {
      "owner": "buffer",
      "method": "new",
      "args": [
       "This is line One\r\nand this is line number two\r\nIt is followed by #3\r\nand finished with the fourth.",
       1
      ],
      "result": [
       "buffer",
       11
      ],
      "events": []
     },
     {
      "owner": "static",
      "method": "computeEdits",
      "args": [
       10,
       11
      ],
      "result": [
       {
        "range": [
         "R",
         1,
         1,
         4,
         1
        ],
        "text": "This is line One\r\nand this is line number two\r\nIt is followed by #3\r\n",
        "forceMoveMarkers": true
       }
      ],
      "events": []
     }
    ],
    "events": []
   }
  ],
  [
   "_computeEdits EOL and other change 2",
   {
    "setup": [
     [
      "files",
      {
       "eol": "\n"
      },
      null
     ],
     [
      "files",
      {
       "eol": "\r\n"
      },
      "file:///myroot"
     ]
    ],
    "steps": [
     {
      "owner": "helper",
      "method": "createTextModel",
      "args": [
       "package main\nfunc foo() {\n}",
       "plaintext"
      ],
      "result": [
       "model",
       12
      ],
      "events": []
     },
     {
      "owner": "buffer",
      "method": "new",
      "args": [
       "package main\r\nfunc foo() {\r\n}\r\n",
       1
      ],
      "result": [
       "buffer",
       13
      ],
      "events": []
     },
     {
      "owner": "static",
      "method": "computeEdits",
      "args": [
       12,
       13
      ],
      "result": [
       {
        "range": [
         "R",
         3,
         2,
         3,
         2
        ],
        "text": "\r\n",
        "forceMoveMarkers": true
       }
      ],
      "events": []
     }
    ],
    "events": []
   }
  ],
  [
   "generated1",
   {
    "setup": [
     [
      "files",
      {
       "eol": "\n"
      },
      null
     ],
     [
      "files",
      {
       "eol": "\r\n"
      },
      "file:///myroot"
     ]
    ],
    "steps": [
     {
      "owner": "helper",
      "method": "createTextModel",
      "args": [
       "pram\nokctibad\npjuwtemued\nknnnm\nu\n",
       "plaintext"
      ],
      "result": [
       "model",
       14
      ],
      "events": []
     },
     {
      "owner": "buffer",
      "method": "new",
      "args": [
       "tcnr\nrxwlicro\nvnzy\n\n\npjzcogzur\nptmxyp\ndfyshia\npee\nygg",
       1
      ],
      "result": [
       "buffer",
       15
      ],
      "events": []
     },
     {
      "owner": "static",
      "method": "computeEdits",
      "args": [
       14,
       15
      ],
      "result": [
       {
        "range": [
         "R",
         1,
         1,
         6,
         1
        ],
        "text": "tcnr\nrxwlicro\nvnzy\n\n\npjzcogzur\nptmxyp\ndfyshia\npee\nygg",
        "forceMoveMarkers": true
       }
      ],
      "events": []
     },
     {
      "owner": "model:14",
      "method": "pushEditOperations",
      "args": [
       [],
       [
        {
         "range": [
          "R",
          1,
          1,
          6,
          1
         ],
         "text": "tcnr\nrxwlicro\nvnzy\n\n\npjzcogzur\nptmxyp\ndfyshia\npee\nygg",
         "forceMoveMarkers": true
        }
       ],
       null
      ],
      "result": null,
      "events": []
     },
     {
      "owner": "model:14",
      "method": "getValue",
      "args": [],
      "result": "tcnr\nrxwlicro\nvnzy\n\n\npjzcogzur\nptmxyp\ndfyshia\npee\nygg",
      "events": []
     },
     {
      "owner": "model:14",
      "method": "dispose",
      "args": [],
      "result": null,
      "events": []
     }
    ],
    "events": []
   }
  ],
  [
   "generated2",
   {
    "setup": [
     [
      "files",
      {
       "eol": "\n"
      },
      null
     ],
     [
      "files",
      {
       "eol": "\r\n"
      },
      "file:///myroot"
     ]
    ],
    "steps": [
     {
      "owner": "helper",
      "method": "createTextModel",
      "args": [
       "\nitls\nhrilyhesv\n",
       "plaintext"
      ],
      "result": [
       "model",
       16
      ],
      "events": []
     },
     {
      "owner": "buffer",
      "method": "new",
      "args": [
       "vdl\n\ntchgz\nbhx\nnyl",
       1
      ],
      "result": [
       "buffer",
       17
      ],
      "events": []
     },
     {
      "owner": "static",
      "method": "computeEdits",
      "args": [
       16,
       17
      ],
      "result": [
       {
        "range": [
         "R",
         1,
         1,
         4,
         1
        ],
        "text": "vdl\n\ntchgz\nbhx\nnyl",
        "forceMoveMarkers": true
       }
      ],
      "events": []
     },
     {
      "owner": "model:16",
      "method": "pushEditOperations",
      "args": [
       [],
       [
        {
         "range": [
          "R",
          1,
          1,
          4,
          1
         ],
         "text": "vdl\n\ntchgz\nbhx\nnyl",
         "forceMoveMarkers": true
        }
       ],
       null
      ],
      "result": null,
      "events": []
     },
     {
      "owner": "model:16",
      "method": "getValue",
      "args": [],
      "result": "vdl\n\ntchgz\nbhx\nnyl",
      "events": []
     },
     {
      "owner": "model:16",
      "method": "dispose",
      "args": [],
      "result": null,
      "events": []
     }
    ],
    "events": []
   }
  ],
  [
   "generated3",
   {
    "setup": [
     [
      "files",
      {
       "eol": "\n"
      },
      null
     ],
     [
      "files",
      {
       "eol": "\r\n"
      },
      "file:///myroot"
     ]
    ],
    "steps": [
     {
      "owner": "helper",
      "method": "createTextModel",
      "args": [
       "ubrbrcv\nwv\nxodspybszt\ns\nwednjxm\nfklajt\nfyfc\nlvejgge\nrtpjlodmmk\narivtgmjdm",
       "plaintext"
      ],
      "result": [
       "model",
       18
      ],
      "events": []
     },
     {
      "owner": "buffer",
      "method": "new",
      "args": [
       "s\nqj\ntu\nur\nqerhjjhyvx\nt",
       1
      ],
      "result": [
       "buffer",
       19
      ],
      "events": []
     },
     {
      "owner": "static",
      "method": "computeEdits",
      "args": [
       18,
       19
      ],
      "result": [
       {
        "range": [
         "R",
         1,
         1,
         10,
         11
        ],
        "text": "s\nqj\ntu\nur\nqerhjjhyvx\nt",
        "forceMoveMarkers": true
       }
      ],
      "events": []
     },
     {
      "owner": "model:18",
      "method": "pushEditOperations",
      "args": [
       [],
       [
        {
         "range": [
          "R",
          1,
          1,
          10,
          11
         ],
         "text": "s\nqj\ntu\nur\nqerhjjhyvx\nt",
         "forceMoveMarkers": true
        }
       ],
       null
      ],
      "result": null,
      "events": []
     },
     {
      "owner": "model:18",
      "method": "getValue",
      "args": [],
      "result": "s\nqj\ntu\nur\nqerhjjhyvx\nt",
      "events": []
     },
     {
      "owner": "model:18",
      "method": "dispose",
      "args": [],
      "result": null,
      "events": []
     }
    ],
    "events": []
   }
  ],
  [
   "generated4",
   {
    "setup": [
     [
      "files",
      {
       "eol": "\n"
      },
      null
     ],
     [
      "files",
      {
       "eol": "\r\n"
      },
      "file:///myroot"
     ]
    ],
    "steps": [
     {
      "owner": "helper",
      "method": "createTextModel",
      "args": [
       "ig\nkh\nhxegci\nsmvker\npkdmjjdqnv\nvgkkqqx\n\njrzeb",
       "plaintext"
      ],
      "result": [
       "model",
       20
      ],
      "events": []
     },
     {
      "owner": "buffer",
      "method": "new",
      "args": [
       "yk\n",
       1
      ],
      "result": [
       "buffer",
       21
      ],
      "events": []
     },
     {
      "owner": "static",
      "method": "computeEdits",
      "args": [
       20,
       21
      ],
      "result": [
       {
        "range": [
         "R",
         1,
         1,
         8,
         6
        ],
        "text": "yk\n",
        "forceMoveMarkers": true
       }
      ],
      "events": []
     },
     {
      "owner": "model:20",
      "method": "pushEditOperations",
      "args": [
       [],
       [
        {
         "range": [
          "R",
          1,
          1,
          8,
          6
         ],
         "text": "yk\n",
         "forceMoveMarkers": true
        }
       ],
       null
      ],
      "result": null,
      "events": []
     },
     {
      "owner": "model:20",
      "method": "getValue",
      "args": [],
      "result": "yk\n",
      "events": []
     },
     {
      "owner": "model:20",
      "method": "dispose",
      "args": [],
      "result": null,
      "events": []
     }
    ],
    "events": []
   }
  ],
  [
   "does insertions in the middle of the document",
   {
    "setup": [
     [
      "files",
      {
       "eol": "\n"
      },
      null
     ],
     [
      "files",
      {
       "eol": "\r\n"
      },
      "file:///myroot"
     ]
    ],
    "steps": [
     {
      "owner": "helper",
      "method": "createTextModel",
      "args": [
       "line 1\nline 2\nline 3",
       "plaintext"
      ],
      "result": [
       "model",
       22
      ],
      "events": []
     },
     {
      "owner": "buffer",
      "method": "new",
      "args": [
       "line 1\nline 2\nline 5\nline 3",
       1
      ],
      "result": [
       "buffer",
       23
      ],
      "events": []
     },
     {
      "owner": "static",
      "method": "computeEdits",
      "args": [
       22,
       23
      ],
      "result": [
       {
        "range": [
         "R",
         3,
         1,
         3,
         1
        ],
        "text": "line 5\n",
        "forceMoveMarkers": true
       }
      ],
      "events": []
     },
     {
      "owner": "model:22",
      "method": "pushEditOperations",
      "args": [
       [],
       [
        {
         "range": [
          "R",
          3,
          1,
          3,
          1
         ],
         "text": "line 5\n",
         "forceMoveMarkers": true
        }
       ],
       null
      ],
      "result": null,
      "events": []
     },
     {
      "owner": "model:22",
      "method": "getValue",
      "args": [],
      "result": "line 1\nline 2\nline 5\nline 3",
      "events": []
     },
     {
      "owner": "model:22",
      "method": "dispose",
      "args": [],
      "result": null,
      "events": []
     }
    ],
    "events": []
   }
  ],
  [
   "does insertions at the end of the document",
   {
    "setup": [
     [
      "files",
      {
       "eol": "\n"
      },
      null
     ],
     [
      "files",
      {
       "eol": "\r\n"
      },
      "file:///myroot"
     ]
    ],
    "steps": [
     {
      "owner": "helper",
      "method": "createTextModel",
      "args": [
       "line 1\nline 2\nline 3",
       "plaintext"
      ],
      "result": [
       "model",
       24
      ],
      "events": []
     },
     {
      "owner": "buffer",
      "method": "new",
      "args": [
       "line 1\nline 2\nline 3\nline 4",
       1
      ],
      "result": [
       "buffer",
       25
      ],
      "events": []
     },
     {
      "owner": "static",
      "method": "computeEdits",
      "args": [
       24,
       25
      ],
      "result": [
       {
        "range": [
         "R",
         3,
         7,
         3,
         7
        ],
        "text": "\nline 4",
        "forceMoveMarkers": true
       }
      ],
      "events": []
     },
     {
      "owner": "model:24",
      "method": "pushEditOperations",
      "args": [
       [],
       [
        {
         "range": [
          "R",
          3,
          7,
          3,
          7
         ],
         "text": "\nline 4",
         "forceMoveMarkers": true
        }
       ],
       null
      ],
      "result": null,
      "events": []
     },
     {
      "owner": "model:24",
      "method": "getValue",
      "args": [],
      "result": "line 1\nline 2\nline 3\nline 4",
      "events": []
     },
     {
      "owner": "model:24",
      "method": "dispose",
      "args": [],
      "result": null,
      "events": []
     }
    ],
    "events": []
   }
  ],
  [
   "does insertions at the beginning of the document",
   {
    "setup": [
     [
      "files",
      {
       "eol": "\n"
      },
      null
     ],
     [
      "files",
      {
       "eol": "\r\n"
      },
      "file:///myroot"
     ]
    ],
    "steps": [
     {
      "owner": "helper",
      "method": "createTextModel",
      "args": [
       "line 1\nline 2\nline 3",
       "plaintext"
      ],
      "result": [
       "model",
       26
      ],
      "events": []
     },
     {
      "owner": "buffer",
      "method": "new",
      "args": [
       "line 0\nline 1\nline 2\nline 3",
       1
      ],
      "result": [
       "buffer",
       27
      ],
      "events": []
     },
     {
      "owner": "static",
      "method": "computeEdits",
      "args": [
       26,
       27
      ],
      "result": [
       {
        "range": [
         "R",
         1,
         1,
         1,
         1
        ],
        "text": "line 0\n",
        "forceMoveMarkers": true
       }
      ],
      "events": []
     },
     {
      "owner": "model:26",
      "method": "pushEditOperations",
      "args": [
       [],
       [
        {
         "range": [
          "R",
          1,
          1,
          1,
          1
         ],
         "text": "line 0\n",
         "forceMoveMarkers": true
        }
       ],
       null
      ],
      "result": null,
      "events": []
     },
     {
      "owner": "model:26",
      "method": "getValue",
      "args": [],
      "result": "line 0\nline 1\nline 2\nline 3",
      "events": []
     },
     {
      "owner": "model:26",
      "method": "dispose",
      "args": [],
      "result": null,
      "events": []
     }
    ],
    "events": []
   }
  ],
  [
   "does replacements",
   {
    "setup": [
     [
      "files",
      {
       "eol": "\n"
      },
      null
     ],
     [
      "files",
      {
       "eol": "\r\n"
      },
      "file:///myroot"
     ]
    ],
    "steps": [
     {
      "owner": "helper",
      "method": "createTextModel",
      "args": [
       "line 1\nline 2\nline 3",
       "plaintext"
      ],
      "result": [
       "model",
       28
      ],
      "events": []
     },
     {
      "owner": "buffer",
      "method": "new",
      "args": [
       "line 1\nline 7\nline 3",
       1
      ],
      "result": [
       "buffer",
       29
      ],
      "events": []
     },
     {
      "owner": "static",
      "method": "computeEdits",
      "args": [
       28,
       29
      ],
      "result": [
       {
        "range": [
         "R",
         2,
         1,
         3,
         1
        ],
        "text": "line 7\n",
        "forceMoveMarkers": true
       }
      ],
      "events": []
     },
     {
      "owner": "model:28",
      "method": "pushEditOperations",
      "args": [
       [],
       [
        {
         "range": [
          "R",
          2,
          1,
          3,
          1
         ],
         "text": "line 7\n",
         "forceMoveMarkers": true
        }
       ],
       null
      ],
      "result": null,
      "events": []
     },
     {
      "owner": "model:28",
      "method": "getValue",
      "args": [],
      "result": "line 1\nline 7\nline 3",
      "events": []
     },
     {
      "owner": "model:28",
      "method": "dispose",
      "args": [],
      "result": null,
      "events": []
     }
    ],
    "events": []
   }
  ],
  [
   "does deletions",
   {
    "setup": [
     [
      "files",
      {
       "eol": "\n"
      },
      null
     ],
     [
      "files",
      {
       "eol": "\r\n"
      },
      "file:///myroot"
     ]
    ],
    "steps": [
     {
      "owner": "helper",
      "method": "createTextModel",
      "args": [
       "line 1\nline 2\nline 3",
       "plaintext"
      ],
      "result": [
       "model",
       30
      ],
      "events": []
     },
     {
      "owner": "buffer",
      "method": "new",
      "args": [
       "line 1\nline 3",
       1
      ],
      "result": [
       "buffer",
       31
      ],
      "events": []
     },
     {
      "owner": "static",
      "method": "computeEdits",
      "args": [
       30,
       31
      ],
      "result": [
       {
        "range": [
         "R",
         2,
         1,
         3,
         1
        ],
        "text": "",
        "forceMoveMarkers": true
       }
      ],
      "events": []
     },
     {
      "owner": "model:30",
      "method": "pushEditOperations",
      "args": [
       [],
       [
        {
         "range": [
          "R",
          2,
          1,
          3,
          1
         ],
         "text": "",
         "forceMoveMarkers": true
        }
       ],
       null
      ],
      "result": null,
      "events": []
     },
     {
      "owner": "model:30",
      "method": "getValue",
      "args": [],
      "result": "line 1\nline 3",
      "events": []
     },
     {
      "owner": "model:30",
      "method": "dispose",
      "args": [],
      "result": null,
      "events": []
     }
    ],
    "events": []
   }
  ],
  [
   "does insert, replace, and delete",
   {
    "setup": [
     [
      "files",
      {
       "eol": "\n"
      },
      null
     ],
     [
      "files",
      {
       "eol": "\r\n"
      },
      "file:///myroot"
     ]
    ],
    "steps": [
     {
      "owner": "helper",
      "method": "createTextModel",
      "args": [
       "line 1\nline 2\nline 3\nline 4\nline 5",
       "plaintext"
      ],
      "result": [
       "model",
       32
      ],
      "events": []
     },
     {
      "owner": "buffer",
      "method": "new",
      "args": [
       "line 0\nline 1\nreplace line 2\nline 3\nline 5",
       1
      ],
      "result": [
       "buffer",
       33
      ],
      "events": []
     },
     {
      "owner": "static",
      "method": "computeEdits",
      "args": [
       32,
       33
      ],
      "result": [
       {
        "range": [
         "R",
         1,
         1,
         5,
         1
        ],
        "text": "line 0\nline 1\nreplace line 2\nline 3\n",
        "forceMoveMarkers": true
       }
      ],
      "events": []
     },
     {
      "owner": "model:32",
      "method": "pushEditOperations",
      "args": [
       [],
       [
        {
         "range": [
          "R",
          1,
          1,
          5,
          1
         ],
         "text": "line 0\nline 1\nreplace line 2\nline 3\n",
         "forceMoveMarkers": true
        }
       ],
       null
      ],
      "result": null,
      "events": []
     },
     {
      "owner": "model:32",
      "method": "getValue",
      "args": [],
      "result": "line 0\nline 1\nreplace line 2\nline 3\nline 5",
      "events": []
     },
     {
      "owner": "model:32",
      "method": "dispose",
      "args": [],
      "result": null,
      "events": []
     }
    ],
    "events": []
   }
  ],
  [
   "maintains undo for same resource and same content",
   {
    "setup": [
     [
      "files",
      {
       "eol": "\n"
      },
      null
     ],
     [
      "files",
      {
       "eol": "\r\n"
      },
      "file:///myroot"
     ]
    ],
    "steps": [
     {
      "owner": "modelService",
      "method": "createModel",
      "args": [
       "text",
       null,
       "file://test.txt/",
       false
      ],
      "result": [
       "model",
       34
      ],
      "events": [
       [
        "onModelAdded",
        34
       ]
      ]
     },
     {
      "owner": "model:34",
      "method": "pushEditOperations",
      "args": [
       null,
       [
        {
         "range": [
          "R",
          1,
          5,
          1,
          5
         ],
         "text": "1",
         "forceMoveMarkers": false
        }
       ],
       {
        "returns": [
         [
          "S",
          1,
          5,
          1,
          5
         ]
        ]
       }
      ],
      "result": [
       [
        "S",
        1,
        5,
        1,
        5
       ]
      ],
      "events": []
     },
     {
      "owner": "model:34",
      "method": "getValue",
      "args": [],
      "result": "text1",
      "events": []
     },
     {
      "owner": "modelService",
      "method": "destroyModel",
      "args": [
       "file://test.txt/"
      ],
      "result": null,
      "events": [
       [
        "onModelRemoved",
        34
       ]
      ]
     },
     {
      "owner": "modelService",
      "method": "createModel",
      "args": [
       "text1",
       null,
       "file://test.txt/",
       false
      ],
      "result": [
       "model",
       35
      ],
      "events": [
       [
        "onModelAdded",
        35
       ]
      ]
     },
     {
      "owner": "model:35",
      "method": "undo",
      "args": [],
      "result": null,
      "events": []
     },
     {
      "owner": "model:35",
      "method": "getValue",
      "args": [],
      "result": "text",
      "events": []
     },
     {
      "owner": "modelService",
      "method": "destroyModel",
      "args": [
       "file://test.txt/"
      ],
      "result": null,
      "events": [
       [
        "onModelRemoved",
        35
       ]
      ]
     }
    ],
    "events": []
   }
  ],
  [
   "maintains version id and alternative version id for same resource and same content",
   {
    "setup": [
     [
      "files",
      {
       "eol": "\n"
      },
      null
     ],
     [
      "files",
      {
       "eol": "\r\n"
      },
      "file:///myroot"
     ]
    ],
    "steps": [
     {
      "owner": "modelService",
      "method": "createModel",
      "args": [
       "text",
       null,
       "file://test.txt/",
       false
      ],
      "result": [
       "model",
       36
      ],
      "events": [
       [
        "onModelAdded",
        36
       ]
      ]
     },
     {
      "owner": "model:36",
      "method": "pushEditOperations",
      "args": [
       null,
       [
        {
         "range": [
          "R",
          1,
          5,
          1,
          5
         ],
         "text": "1",
         "forceMoveMarkers": false
        }
       ],
       {
        "returns": [
         [
          "S",
          1,
          5,
          1,
          5
         ]
        ]
       }
      ],
      "result": [
       [
        "S",
        1,
        5,
        1,
        5
       ]
      ],
      "events": []
     },
     {
      "owner": "model:36",
      "method": "getValue",
      "args": [],
      "result": "text1",
      "events": []
     },
     {
      "owner": "model:36",
      "method": "getVersionId",
      "args": [],
      "result": 2,
      "events": []
     },
     {
      "owner": "model:36",
      "method": "getAlternativeVersionId",
      "args": [],
      "result": 2,
      "events": []
     },
     {
      "owner": "modelService",
      "method": "destroyModel",
      "args": [
       "file://test.txt/"
      ],
      "result": null,
      "events": [
       [
        "onModelRemoved",
        36
       ]
      ]
     },
     {
      "owner": "modelService",
      "method": "createModel",
      "args": [
       "text1",
       null,
       "file://test.txt/",
       false
      ],
      "result": [
       "model",
       37
      ],
      "events": [
       [
        "onModelAdded",
        37
       ]
      ]
     },
     {
      "owner": "model:37",
      "method": "getVersionId",
      "args": [],
      "result": 2,
      "events": []
     },
     {
      "owner": "model:37",
      "method": "getAlternativeVersionId",
      "args": [],
      "result": 2,
      "events": []
     },
     {
      "owner": "modelService",
      "method": "destroyModel",
      "args": [
       "file://test.txt/"
      ],
      "result": null,
      "events": [
       [
        "onModelRemoved",
        37
       ]
      ]
     }
    ],
    "events": []
   }
  ],
  [
   "does not maintain undo for same resource and different content",
   {
    "setup": [
     [
      "files",
      {
       "eol": "\n"
      },
      null
     ],
     [
      "files",
      {
       "eol": "\r\n"
      },
      "file:///myroot"
     ]
    ],
    "steps": [
     {
      "owner": "modelService",
      "method": "createModel",
      "args": [
       "text",
       null,
       "file://test.txt/",
       false
      ],
      "result": [
       "model",
       38
      ],
      "events": [
       [
        "onModelAdded",
        38
       ]
      ]
     },
     {
      "owner": "model:38",
      "method": "pushEditOperations",
      "args": [
       null,
       [
        {
         "range": [
          "R",
          1,
          5,
          1,
          5
         ],
         "text": "1",
         "forceMoveMarkers": false
        }
       ],
       {
        "returns": [
         [
          "S",
          1,
          5,
          1,
          5
         ]
        ]
       }
      ],
      "result": [
       [
        "S",
        1,
        5,
        1,
        5
       ]
      ],
      "events": []
     },
     {
      "owner": "model:38",
      "method": "getValue",
      "args": [],
      "result": "text1",
      "events": []
     },
     {
      "owner": "modelService",
      "method": "destroyModel",
      "args": [
       "file://test.txt/"
      ],
      "result": null,
      "events": [
       [
        "onModelRemoved",
        38
       ]
      ]
     },
     {
      "owner": "modelService",
      "method": "createModel",
      "args": [
       "text2",
       null,
       "file://test.txt/",
       false
      ],
      "result": [
       "model",
       39
      ],
      "events": [
       [
        "onModelAdded",
        39
       ]
      ]
     },
     {
      "owner": "model:39",
      "method": "undo",
      "args": [],
      "result": null,
      "events": []
     },
     {
      "owner": "model:39",
      "method": "getValue",
      "args": [],
      "result": "text2",
      "events": []
     },
     {
      "owner": "modelService",
      "method": "destroyModel",
      "args": [
       "file://test.txt/"
      ],
      "result": null,
      "events": [
       [
        "onModelRemoved",
        39
       ]
      ]
     }
    ],
    "events": []
   }
  ],
  [
   "setValue should clear undo stack",
   {
    "setup": [
     [
      "files",
      {
       "eol": "\n"
      },
      null
     ],
     [
      "files",
      {
       "eol": "\r\n"
      },
      "file:///myroot"
     ]
    ],
    "steps": [
     {
      "owner": "modelService",
      "method": "createModel",
      "args": [
       "text",
       null,
       "file://test.txt/",
       false
      ],
      "result": [
       "model",
       40
      ],
      "events": [
       [
        "onModelAdded",
        40
       ]
      ]
     },
     {
      "owner": "model:40",
      "method": "pushEditOperations",
      "args": [
       null,
       [
        {
         "range": [
          "R",
          1,
          5,
          1,
          5
         ],
         "text": "1",
         "forceMoveMarkers": false
        }
       ],
       {
        "returns": [
         [
          "S",
          1,
          5,
          1,
          5
         ]
        ]
       }
      ],
      "result": [
       [
        "S",
        1,
        5,
        1,
        5
       ]
      ],
      "events": []
     },
     {
      "owner": "model:40",
      "method": "getValue",
      "args": [],
      "result": "text1",
      "events": []
     },
     {
      "owner": "model:40",
      "method": "setValue",
      "args": [
       "text2"
      ],
      "result": null,
      "events": []
     },
     {
      "owner": "model:40",
      "method": "undo",
      "args": [],
      "result": null,
      "events": []
     },
     {
      "owner": "model:40",
      "method": "getValue",
      "args": [],
      "result": "text2",
      "events": []
     },
     {
      "owner": "modelService",
      "method": "destroyModel",
      "args": [
       "file://test.txt/"
      ],
      "result": null,
      "events": [
       [
        "onModelRemoved",
        40
       ]
      ]
     }
    ],
    "events": []
   }
  ]
 ],
 "skipped": []
}
''';

void main() {
  test('official ModelService suites replayed against TS trace', () {
    runAll();
    print('batch846: cases=${(jsonDecode(_truthJson) as Map)['cases'].length}, '
        'steps=$totalSteps, events=$totalStepsEvents, '
        'globalEvents=$totalEvents');
    expect(
      mismatches,
      isEmpty,
      reason: mismatches.take(10).join('\n'),
    );
  });
}
