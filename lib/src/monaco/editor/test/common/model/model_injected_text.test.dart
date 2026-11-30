// 1:1 port of vs/editor/test/common/model/modelInjectedText.test.ts @bfbf12b
// (183 lines). Test-file port: the `mapChange` helper (6 RawContentChangedType
// branches) and the single 'Basic' case's injected-text event sequence are
// translated 1:1 and driven through an injected fake TextModel / EditOperation
// / Range / assert environment so both can be replayed headlessly against the
// TS truth harness. `ensureNoDisposablesAreLeakedInTestSuite` is a suite-level
// leak hook and is omitted.
// ---------------------------------------------------------------------------

import '../../../common/text_model_events.dart' show RawContentChangedType;

/// 1:1: `ModelRawChange` carrier (the helper reads `changeType` and fields).
class RawChange {
  RawChange(this.changeType,
      {this.lineNumber,
      this.lineNumberPostEdit,
      this.fromLineNumber,
      this.count});
  final int changeType;
  final int? lineNumber;
  final int? lineNumberPostEdit;
  final int? fromLineNumber;
  final int? count;
}

/// 1:1: `mapChange(change: ModelRawChange): unknown`.
Object mapChange(RawChange change) {
  if (change.changeType == RawContentChangedType.LineChanged) {
    return <String, Object?>{
      'kind': 'lineChanged',
      'lineNumber': change.lineNumber,
      'lineNumberPostEdit': change.lineNumberPostEdit,
    };
  } else if (change.changeType == RawContentChangedType.LinesInserted) {
    return <String, Object?>{
      'kind': 'linesInserted',
      'fromLineNumber': change.fromLineNumber,
      'count': change.count,
    };
  } else if (change.changeType == RawContentChangedType.LinesDeleted) {
    return <String, Object?>{'kind': 'linesDeleted'};
  } else if (change.changeType == RawContentChangedType.EOLChanged) {
    return <String, Object?>{'kind': 'eolChanged'};
  } else if (change.changeType == RawContentChangedType.Flush) {
    return <String, Object?>{'kind': 'flush'};
  }
  return <String, Object?>{'kind': 'unknown'};
}

/// 1:1: a minimal range carrier used by `EditOperation.replace`.
class RangeCarrier {
  RangeCarrier(this.startLineNumber, this.startColumn, this.endLineNumber,
      this.endColumn);
  final int startLineNumber;
  final int startColumn;
  final int endLineNumber;
  final int endColumn;
}

/// 1:1: text model edit operation carrier.
class EditOperationCarrier {
  EditOperationCarrier(this.range, this.text);
  final RangeCarrier range;
  final String text;
}

/// 1:1: a decoration descriptor as used by the test assertions.
class DecorationCarrier {
  DecorationCarrier(this.description, this.range);
  final String? description;
  final String range;
}

/// 1:1: injected environment for the fake TextModel / helpers / asserts.
class InjectedTextTestEnvironment {
  InjectedTextTestEnvironment({
    required this.createTextModel,
    required this.replaceOperation,
    required this.range,
    required this.registerViewModel,
    required this.unregisterViewModel,
    required this.deltaDecorations,
    required this.applyEdits,
    required this.pushEditOperations,
    required this.undo,
    required this.getAllDecorations,
    required this.deepStrictEqual,
    required this.strictEqual,
  });

  final Object Function(String text) createTextModel;
  final EditOperationCarrier Function(RangeCarrier range, String text)
      replaceOperation;
  final RangeCarrier Function(int sl, int sc, int el, int ec) range;
  final void Function(Object model, Object viewModel) registerViewModel;
  final void Function(Object model, Object viewModel) unregisterViewModel;
  final Object Function(Object model, Object oldIds, List<Object> newDecorations)
      deltaDecorations;
  final void Function(Object model, List<EditOperationCarrier> edits) applyEdits;
  final void Function(Object model, Object? beforeCursor,
      List<EditOperationCarrier> edits, Object? afterCursor) pushEditOperations;
  final Object? Function(Object model) undo;
  final List<DecorationCarrier> Function(Object model) getAllDecorations;
  final void Function(Object? actual, Object? expected) deepStrictEqual;
  final void Function(Object? actual, Object? expected) strictEqual;
}

InjectedTextTestEnvironment? _environment;
void configureInjectedTextTest(InjectedTextTestEnvironment env) =>
    _environment = env;
InjectedTextTestEnvironment get _e => _environment!;

/// 1:1: `recordedChanges.splice(0)` — returns the removed elements, then clears.
List<Object?> _drain(List<Object?> list) {
  final List<Object?> out = List<Object?>.from(list);
  list.clear();
  return out;
}

/// 1:1: `new class extends mock<IViewModel>() { onDidChangeContentOrInjectedText }`.
Object makeSpyViewModel(InjectedTextTestEnvironment e,
    void Function(List<RawChange> changes) onChanges) {
  // The spy is an opaque carrier; the fake model invokes it via the environment.
  return <String, Object?>{
    'onChanges': (Object changes) =>
        onChanges((changes as List<Object?>).cast<RawChange>()),
  };
}

/// 1:1: the single 'Basic' official case.
void caseBasic() {
  final InjectedTextTestEnvironment e = _e;
  final Object model = e.createTextModel('First Line\nSecond Line');

  final List<Object?> recordedChanges = <Object?>[];
  final Object spy = makeSpyViewModel(e, (List<RawChange> changes) {
    for (final RawChange change in changes) {
      recordedChanges.add(mapChange(change));
    }
  });
  e.registerViewModel(model, spy);

  // Initial decoration.
  Object decorations = e.deltaDecorations(model, const <Object>[], <Object>[
    <String, Object?>{
      'options': <String, Object?>{
        'after': <String, Object?>{'content': 'injected1'},
        'description': 'test1',
        'showIfCollapsed': true,
      },
      'range': e.range(1, 1, 1, 1),
    },
  ]);
  e.deepStrictEqual(
    _drain(recordedChanges),
    <Object?>[
      <String, Object?>{
        'kind': 'lineChanged',
        'lineNumber': 1,
        'lineNumberPostEdit': 1,
      },
    ],
  );

  // Decoration change.
  decorations = e.deltaDecorations(model, decorations, <Object>[
    <String, Object?>{
      'options': <String, Object?>{
        'after': <String, Object?>{'content': 'injected1'},
        'description': 'test1',
        'showIfCollapsed': true,
      },
      'range': e.range(2, 1, 2, 1),
    },
    <String, Object?>{
      'options': <String, Object?>{
        'after': <String, Object?>{'content': 'injected2'},
        'description': 'test2',
        'showIfCollapsed': true,
      },
      'range': e.range(2, 2, 2, 2),
    },
  ]);
  e.deepStrictEqual(
    _drain(recordedChanges),
    <Object?>[
      <String, Object?>{
        'kind': 'lineChanged',
        'lineNumber': 1,
        'lineNumberPostEdit': 1,
      },
      <String, Object?>{
        'kind': 'lineChanged',
        'lineNumber': 2,
        'lineNumberPostEdit': 2,
      },
    ],
  );

  // Simple Insert.
  e.applyEdits(model, <EditOperationCarrier>[
    e.replaceOperation(e.range(2, 2, 2, 2), 'Hello'),
  ]);
  e.deepStrictEqual(
    _drain(recordedChanges),
    <Object?>[
      <String, Object?>{
        'kind': 'lineChanged',
        'lineNumber': 2,
        'lineNumberPostEdit': 2,
      },
    ],
  );

  // Multi-Line Insert.
  e.pushEditOperations(model, null, <EditOperationCarrier>[
    e.replaceOperation(e.range(2, 2, 2, 2), '\n\n\n'),
  ], null);
  e.deepStrictEqual(
    e.getAllDecorations(model)
        .map((DecorationCarrier d) => <String, Object?>{
              'description': d.description,
              'range': d.range,
            })
        .toList(),
    <Object?>[
      <String, Object?>{'description': 'test1', 'range': '[2,1 -> 2,1]'},
      <String, Object?>{'description': 'test2', 'range': '[2,2 -> 5,6]'},
    ],
  );
  e.deepStrictEqual(
    _drain(recordedChanges),
    <Object?>[
      <String, Object?>{
        'kind': 'lineChanged',
        'lineNumber': 2,
        'lineNumberPostEdit': 2,
      },
      <String, Object?>{
        'kind': 'linesInserted',
        'fromLineNumber': 3,
        'count': 3,
      },
    ],
  );

  // Multi-Line Replace.
  e.pushEditOperations(model, null, <EditOperationCarrier>[
    e.replaceOperation(e.range(3, 1, 5, 1), '\n\n\n\n\n\n\n\n\n\n\n\n\n'),
  ], null);
  e.deepStrictEqual(
    _drain(recordedChanges),
    <Object?>[
      <String, Object?>{
        'kind': 'lineChanged',
        'lineNumber': 5,
        'lineNumberPostEdit': 5,
      },
      <String, Object?>{
        'kind': 'lineChanged',
        'lineNumber': 4,
        'lineNumberPostEdit': 4,
      },
      <String, Object?>{
        'kind': 'lineChanged',
        'lineNumber': 3,
        'lineNumberPostEdit': 3,
      },
      <String, Object?>{
        'kind': 'linesInserted',
        'fromLineNumber': 6,
        'count': 11,
      },
    ],
  );

  // Multi-Line Replace undo.
  e.strictEqual(e.undo(model), null);
  e.deepStrictEqual(
    _drain(recordedChanges),
    <Object?>[
      <String, Object?>{
        'kind': 'lineChanged',
        'lineNumber': 2,
        'lineNumberPostEdit': 2,
      },
      <String, Object?>{'kind': 'linesDeleted'},
    ],
  );

  e.unregisterViewModel(model, spy);
}

void runCase(String name) {
  switch (name) {
    case 'Basic':
      caseBasic();
      break;
    default:
      throw ArgumentError('unknown case: $name');
  }
}
