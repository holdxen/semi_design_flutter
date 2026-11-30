// 1:1 port of vs/editor/test/common/model/editableTextModelAuto.test.ts
// @bfbf12b (300 lines). Test-vector port: the 4 official cases (auto1-4) call
// testApplyEditsWithSyncedModels with fixed (original, edits, expected) data.
// `GENERATE_TESTS` is false in the source, so the random generator helpers
// (getRandomInt / getRandomString / generateFile / generateEdits / TestModel)
// are inert dead code and are omitted from the port (documented here).
// ---------------------------------------------------------------------------

/// 1:1: an edit operation as recorded by the test body.
class AutoEditOp {
  AutoEditOp(this.startLineNumber, this.startColumn, this.endLineNumber,
      this.endColumn, this.textLines);
  final int startLineNumber;
  final int startColumn;
  final int endLineNumber;
  final int endColumn;
  final List<String> textLines;
}

/// 1:1: injected environment — `testApplyEditsWithSyncedModels` recorder.
class EditableTextModelAutoEnvironment {
  EditableTextModelAutoEnvironment(this.applyWithSyncedModels);

  final void Function(
    List<String> original,
    List<AutoEditOp> edits,
    List<String> expected,
  ) applyWithSyncedModels;
}

EditableTextModelAutoEnvironment? _environment;
void configureEditableTextModelAuto(EditableTextModelAutoEnvironment env) =>
    _environment = env;
EditableTextModelAutoEnvironment get _e => _environment!;

/// 1:1: `editOp(sl, sc, el, ec, text[])` helper.
AutoEditOp editOp(int sl, int sc, int el, int ec, List<String> text) =>
    AutoEditOp(sl, sc, el, ec, text);

void _call(List<String> original, List<AutoEditOp> edits, List<String> expected) =>
    _e.applyWithSyncedModels(original, edits, expected);

/// 1:1: 'auto1'.
void caseAuto1() => _call(
      <String>['ioe', '', 'yjct', '', ''],
      <AutoEditOp>[
        editOp(1, 2, 1, 2, <String>['b', 'r', 'fq']),
        editOp(1, 4, 2, 1, <String>['', '']),
      ],
      <String>['ib', 'r', 'fqoe', '', 'yjct', '', ''],
    );

/// 1:1: 'auto2'.
void caseAuto2() => _call(
      <String>['f', 'littnhskrq', 'utxvsizqnk', 'lslqz', 'jxn', 'gmm'],
      <AutoEditOp>[
        editOp(1, 2, 1, 2, <String>['', 'o']),
        editOp(2, 4, 2, 4, <String>['zaq', 'avb']),
        editOp(2, 5, 6, 2, <String>['jlr', 'zl', 'j']),
      ],
      <String>['f', 'o', 'litzaq', 'avbtjlr', 'zl', 'jmm'],
    );

/// 1:1: 'auto3'.
void caseAuto3() => _call(
      <String>[
        'ofw', 'qsxmziuvzw', 'rp', 'qsnymek', 'elth',
        'wmgzbwudxz', 'iwsdkndh', 'bujlbwb', 'asuouxfv', 'xuccnb',
      ],
      <AutoEditOp>[
        editOp(4, 3, 4, 3, <String>['']),
      ],
      <String>[
        'ofw', 'qsxmziuvzw', 'rp', 'qsnymek', 'elth',
        'wmgzbwudxz', 'iwsdkndh', 'bujlbwb', 'asuouxfv', 'xuccnb',
      ],
    );

/// 1:1: 'auto4'.
void caseAuto4() => _call(
      <String>['fefymj', 'qum', 'vmiwxxaiqq', 'dz', 'lnqdgorosf'],
      <AutoEditOp>[
        editOp(1, 3, 1, 5, <String>['hp']),
        editOp(1, 7, 2, 1, <String>['kcg', '', 'mpx']),
        editOp(2, 2, 2, 2, <String>['', 'aw', '']),
        editOp(2, 2, 2, 2, <String>['vqr', 'mo']),
        editOp(4, 2, 5, 3, <String>['xyc']),
      ],
      <String>[
        'fehpmjkcg', '', 'mpxq', 'aw', 'vqr', 'moum',
        'vmiwxxaiqq', 'dxycqdgorosf',
      ],
    );

void runCase(String name) {
  switch (name) {
    case 'auto1':
      caseAuto1();
      break;
    case 'auto2':
      caseAuto2();
      break;
    case 'auto3':
      caseAuto3();
      break;
    case 'auto4':
      caseAuto4();
      break;
    default:
      throw ArgumentError('unknown case: $name');
  }
}
