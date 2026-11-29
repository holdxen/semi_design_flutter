// 1:1 port of vs/editor/test/common/model/modelEditOperation.test.ts
// @bfbf12b (182 lines). Test-file port: 8 official cases exercising
// `assertSingleEditOp` (edit -> inverse round-trip + line-content assertions)
// are translated 1:1 and driven through an injected fake TextModel /
// createTextModel / Range / assert environment for headless replay.
// ---------------------------------------------------------------------------

const String line1 = 'My First Line';
const String line2 = '\t\tMy Second Line';
const String line3 = '    Third Line';
const String line4 = '';
const String line5 = '1';

/// 1:1: a range carrier.
class RangeCarrier {
  RangeCarrier(this.sl, this.sc, this.el, this.ec);
  final int sl, sc, el, ec;
}

/// 1:1: `ISingleEditOperation`.
class SingleEditOp {
  SingleEditOp(this.range, this.text, [this.forceMoveMarkers = false]);
  final RangeCarrier range;
  final String text;
  final bool forceMoveMarkers;
}

/// 1:1: injected environment.
class ModelEditOperationEnvironment {
  ModelEditOperationEnvironment({
    required this.createTextModel,
    required this.disposeModel,
    required this.applyEdits,
    required this.getLineCount,
    required this.getLineContent,
    required this.range,
    required this.strictEqual,
    required this.deepStrictEqual,
  });

  final Object Function(String text) createTextModel;
  final void Function(Object model) disposeModel;
  final List<SingleEditOp> Function(
      Object model, List<SingleEditOp> edits, bool computeInverse) applyEdits;
  final int Function(Object model) getLineCount;
  final String Function(Object model, int lineNumber) getLineContent;
  final RangeCarrier Function(int sl, int sc, int el, int ec) range;
  final void Function(Object? actual, Object? expected) strictEqual;
  final void Function(Object? actual, Object? expected) deepStrictEqual;
}

ModelEditOperationEnvironment? _environment;
void configureModelEditOperation(ModelEditOperationEnvironment env) =>
    _environment = env;
ModelEditOperationEnvironment get _e => _environment!;

Object? _model;

/// 1:1: `setup()`.
void setup() {
  final String text = '$line1\r\n$line2\n$line3\n$line4\r\n$line5';
  _model = _e.createTextModel(text);
}

/// 1:1: `teardown()`.
void teardown() => _e.disposeModel(_model!);

/// 1:1: `createSingleEditOp(text, positionLineNumber, positionColumn, selectionLineNumber, selectionColumn)`.
SingleEditOp createSingleEditOp(
  String text,
  int positionLineNumber,
  int positionColumn, [
  int? selectionLineNumber,
  int? selectionColumn,
]) {
  final RangeCarrier range = _e.range(
    selectionLineNumber ?? positionLineNumber,
    selectionColumn ?? positionColumn,
    positionLineNumber,
    positionColumn,
  );
  return SingleEditOp(range, text, false);
}

/// 1:1: `simplifyEdit`.
Map<String, Object?> simplifyEdit(SingleEditOp edit) => <String, Object?>{
      'range': <String, Object?>{
        'startLineNumber': edit.range.sl,
        'startColumn': edit.range.sc,
        'endLineNumber': edit.range.el,
        'endColumn': edit.range.ec,
      },
      'text': edit.text,
      'forceMoveMarkers': edit.forceMoveMarkers || false,
    };

/// 1:1: `assertSingleEditOp(singleEditOp, editedLines)`.
void assertSingleEditOp(SingleEditOp singleEditOp, List<String> editedLines) {
  final ModelEditOperationEnvironment e = _e;
  final List<SingleEditOp> editOp = <SingleEditOp>[singleEditOp];

  final List<SingleEditOp> inverseEditOp = e.applyEdits(_model!, editOp, true);

  e.strictEqual(e.getLineCount(_model!), editedLines.length);
  for (int i = 0; i < editedLines.length; i++) {
    e.strictEqual(e.getLineContent(_model!, i + 1), editedLines[i]);
  }

  final List<SingleEditOp> originalOp = e.applyEdits(_model!, inverseEditOp, true);

  e.strictEqual(e.getLineCount(_model!), 5);
  e.strictEqual(e.getLineContent(_model!, 1), line1);
  e.strictEqual(e.getLineContent(_model!, 2), line2);
  e.strictEqual(e.getLineContent(_model!, 3), line3);
  e.strictEqual(e.getLineContent(_model!, 4), line4);
  e.strictEqual(e.getLineContent(_model!, 5), line5);

  e.deepStrictEqual(
    originalOp.map(simplifyEdit).toList(),
    editOp.map(simplifyEdit).toList(),
  );
}

/// 1:1: 'Insert inline'.
void caseInsertInline() => assertSingleEditOp(
      createSingleEditOp('a', 1, 1),
      <String>['aMy First Line', line2, line3, line4, line5],
    );

/// 1:1: 'Replace inline/inline 1'.
void caseReplaceInline1() => assertSingleEditOp(
      createSingleEditOp(' incredibly awesome', 1, 3),
      <String>['My incredibly awesome First Line', line2, line3, line4, line5],
    );

/// 1:1: 'Replace inline/inline 2'.
void caseReplaceInline2() => assertSingleEditOp(
      createSingleEditOp(' with text at the end.', 1, 14),
      <String>['My First Line with text at the end.', line2, line3, line4, line5],
    );

/// 1:1: 'Replace inline/inline 3'.
void caseReplaceInline3() => assertSingleEditOp(
      createSingleEditOp('My new First Line.', 1, 1, 1, 14),
      <String>['My new First Line.', line2, line3, line4, line5],
    );

/// 1:1: 'Replace inline/multi line 1'.
void caseReplaceMulti1() => assertSingleEditOp(
      createSingleEditOp('My new First Line.', 1, 1, 3, 15),
      <String>['My new First Line.', line4, line5],
    );

/// 1:1: 'Replace inline/multi line 2'.
void caseReplaceMulti2() => assertSingleEditOp(
      createSingleEditOp('My new First Line.', 1, 2, 3, 15),
      <String>['MMy new First Line.', line4, line5],
    );

/// 1:1: 'Replace inline/multi line 3'.
void caseReplaceMulti3() => assertSingleEditOp(
      createSingleEditOp('My new First Line.', 1, 2, 3, 2),
      <String>['MMy new First Line.   Third Line', line4, line5],
    );

/// 1:1: 'Replace muli line/multi line'.
void caseReplaceMultiMulti() => assertSingleEditOp(
      createSingleEditOp('1\n2\n3\n4\n', 1, 1),
      <String>['1', '2', '3', '4', line1, line2, line3, line4, line5],
    );

void runCase(String name) {
  setup();
  try {
    switch (name) {
      case 'Insert inline':
        caseInsertInline();
        break;
      case 'Replace inline/inline 1':
        caseReplaceInline1();
        break;
      case 'Replace inline/inline 2':
        caseReplaceInline2();
        break;
      case 'Replace inline/inline 3':
        caseReplaceInline3();
        break;
      case 'Replace inline/multi line 1':
        caseReplaceMulti1();
        break;
      case 'Replace inline/multi line 2':
        caseReplaceMulti2();
        break;
      case 'Replace inline/multi line 3':
        caseReplaceMulti3();
        break;
      case 'Replace muli line/multi line':
        caseReplaceMultiMulti();
        break;
      default:
        throw ArgumentError('unknown case: $name');
    }
  } finally {
    teardown();
  }
}
