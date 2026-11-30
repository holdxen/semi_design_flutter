// 1:1 port of vs/editor/test/common/model/editableTextModelTestUtils.ts
// @bfbf12b (123 lines). Test-utility port: the three exported/helper functions
// are translated 1:1 and driven through an injected fake TextModel /
// MirrorTextModel / createTextModel / assert environment so their line-mapping
// traversal, edit/inverse round-trip and mirror-model checks can be replayed
// headlessly against the TS truth harness.
// ---------------------------------------------------------------------------

/// 1:1: `EndOfLinePreference` / `EndOfLineSequence` carriers (int enums).
class EndOfLinePreference {
  static const int textDefined = 0;
  static const int lf = 1;
  static const int crlf = 2;
}
class EndOfLineSequence {
  static const int lf = 0;
  static const int crlf = 1;
}

/// 1:1: `AssertDocumentLineMappingDirection` const enum.
class AssertDocumentLineMappingDirection {
  static const int offsetToPosition = 0;
  static const int positionToOffset = 1;
}

/// 1:1: a position carrier (line/column + toString).
class PositionCarrier {
  PositionCarrier(this.lineNumber, this.column);
  final int lineNumber;
  final int column;
  @override
  String toString() => '($lineNumber,$column)';
}

/// 1:1: a single edit operation carrier.
class SingleEditOperation {
  SingleEditOperation(this.range, this.text, [this.forceMoveMarkers = false]);
  final Object range;
  final String? text;
  final bool forceMoveMarkers;
}

/// 1:1: injected environment (TextModel / MirrorTextModel / asserts).
class EditableTextModelTestEnvironment {
  EditableTextModelTestEnvironment({
    required this.createTextModel,
    required this.getText,
    required this.getPositionAt,
    required this.getOffsetAt,
    required this.setEOL,
    required this.applyEdits,
    required this.getLinesContent,
    required this.getEOL,
    required this.getVersionId,
    required this.onDidChangeContent,
    required this.newMirrorModel,
    required this.mirrorGetText,
    required this.mirrorVersion,
    required this.mirrorOnEvents,
    required this.dispose,
    required this.strictEqual,
    required this.deepStrictEqual,
    required this.warn,
  });

  final Object Function(String text) createTextModel;
  final String Function(Object model, int eolPreference) getText;
  final PositionCarrier Function(Object model, int offset) getPositionAt;
  final int Function(Object model, PositionCarrier position) getOffsetAt;
  final void Function(Object model, int eol) setEOL;
  final List<SingleEditOperation> Function(
      Object model, List<SingleEditOperation> edits, bool computeInverse) applyEdits;
  final List<String> Function(Object model) getLinesContent;
  final Object Function(Object model) getEOL;
  final int Function(Object model) getVersionId;
  final Object Function(Object model, void Function(Object e) listener) onDidChangeContent;
  final Object Function(Object? parent, List<String> lines, Object eol, int versionId) newMirrorModel;
  final String Function(Object mirror) mirrorGetText;
  final int Function(Object mirror) mirrorVersion;
  final void Function(Object mirror, Object e) mirrorOnEvents;
  final void Function(Object obj) dispose;
  final void Function(Object? actual, Object? expected, String msg) strictEqual;
  final void Function(Object? actual, Object? expected) deepStrictEqual;
  final void Function(String msg) warn;
}

EditableTextModelTestEnvironment? _environment;
void configureEditableTextModelTest(EditableTextModelTestEnvironment env) =>
    _environment = env;
EditableTextModelTestEnvironment get _e => _environment!;

/// 1:1: `assertOneDirectionLineMapping(model, direction, msg)`.
void assertOneDirectionLineMapping(
    Object model, int direction, String msg) {
  final EditableTextModelTestEnvironment e = _e;
  final String allText = e.getText(model, EndOfLinePreference.textDefined);
  int line = 1, column = 1;
  bool previousIsCarriageReturn = false;

  final int length = allText.length;
  for (int offset = 0; offset <= length; offset++) {
    final PositionCarrier position =
        PositionCarrier(line, column + (previousIsCarriageReturn ? -1 : 0));
    if (direction == AssertDocumentLineMappingDirection.offsetToPosition) {
      final PositionCarrier actualPosition = e.getPositionAt(model, offset);
      e.strictEqual(actualPosition.toString(), position.toString(),
          '$msg - getPositionAt mismatch for offset $offset');
    } else {
      final int expectedOffset =
          offset + (previousIsCarriageReturn ? -1 : 0);
      final int actualOffset = e.getOffsetAt(model, position);
      e.strictEqual(actualOffset, expectedOffset,
          '$msg - getOffsetAt mismatch for position ${position.toString()}');
    }

    if (offset < length && allText.codeUnitAt(offset) == 10) {
      line++;
      column = 1;
    } else {
      column++;
    }
    previousIsCarriageReturn =
        offset < length && allText.codeUnitAt(offset) == 13;
  }
}

/// 1:1: `assertLineMapping(model, msg)`.
void assertLineMapping(Object model, String msg) {
  assertOneDirectionLineMapping(
      model, AssertDocumentLineMappingDirection.positionToOffset, msg);
  assertOneDirectionLineMapping(
      model, AssertDocumentLineMappingDirection.offsetToPosition, msg);
}

/// 1:1: `assertSyncedModels(text, callback, setup)`.
void assertSyncedModels(
  String text,
  void Function(Object model, void Function() assertMirrorModels) callback, [
  void Function(Object model)? setup,
]) {
  final EditableTextModelTestEnvironment e = _e;
  final Object model = e.createTextModel(text);
  e.setEOL(model, EndOfLineSequence.lf);
  assertLineMapping(model, 'model');

  if (setup != null) {
    setup(model);
    assertLineMapping(model, 'model');
  }

  final Object mirrorModel2 = e.newMirrorModel(
      null, e.getLinesContent(model), e.getEOL(model), e.getVersionId(model));
  int mirrorModel2PrevVersionId = e.getVersionId(model);

  final Object disposable = e.onDidChangeContent(model, (Object evt) {
    final int versionId = (evt as Map<String, Object?>)['versionId'] as int;
    if (versionId < mirrorModel2PrevVersionId) {
      e.warn('Model version id did not advance between edits (2)');
    }
    mirrorModel2PrevVersionId = versionId;
    e.mirrorOnEvents(mirrorModel2, evt);
  });

  void assertMirrorModels() {
    assertLineMapping(model, 'model');
    e.strictEqual(e.mirrorGetText(mirrorModel2), e.getText(model, EndOfLinePreference.textDefined),
        'mirror model 2 text OK');
    e.strictEqual(e.mirrorVersion(mirrorModel2), e.getVersionId(model),
        'mirror model 2 version OK');
  }

  callback(model, assertMirrorModels);

  e.dispose(disposable);
  e.dispose(model);
  e.dispose(mirrorModel2);
}

/// 1:1: `testApplyEditsWithSyncedModels(original, edits, expected, inputEditsAreInvalid)`.
void testApplyEditsWithSyncedModels(
  List<String> original,
  List<SingleEditOperation> edits,
  List<String> expected, [
  bool inputEditsAreInvalid = false,
]) {
  final EditableTextModelTestEnvironment e = _e;
  final String originalStr = original.join('\n');
  final String expectedStr = expected.join('\n');

  assertSyncedModels(originalStr, (Object model, void Function() assertMirrorModels) {
    final List<SingleEditOperation> inverseEdits =
        e.applyEdits(model, edits, true);
    e.deepStrictEqual(e.getText(model, EndOfLinePreference.lf), expectedStr);
    assertMirrorModels();

    final List<SingleEditOperation> inverseInverseEdits =
        e.applyEdits(model, inverseEdits, true);
    e.deepStrictEqual(e.getText(model, EndOfLinePreference.lf), originalStr);

    if (!inputEditsAreInvalid) {
      Map<String, Object?> simplifyEdit(SingleEditOperation edit) =>
          <String, Object?>{
            'range': edit.range,
            'text': edit.text,
            'forceMoveMarkers': edit.forceMoveMarkers || false,
          };
      e.deepStrictEqual(inverseInverseEdits.map(simplifyEdit).toList(),
          edits.map(simplifyEdit).toList());
    }
    assertMirrorModels();
  });
}
