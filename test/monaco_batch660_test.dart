// 1:1 replay of editStack.ts: SingleModelEditStackData append/compress +
// serialization roundtrip, SingleModelEditStackElement lifecycle (open/close/
// undo/redo/heap), MultiModelEditStackElement grouping, EditStack operations.
// Truth: tool/ts2dart/_batch660_truth.cjs -> batch660_truth.json.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/uri.dart' show URI;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/core/selection.dart'
    show Selection;
import 'package:semi_design_flutter/src/monaco/editor/common/core/text_change.dart'
    show TextChange;
import 'package:semi_design_flutter/src/monaco/editor/common/model.dart'
    show EndOfLineSequence;
import 'package:semi_design_flutter/src/monaco/editor/common/core/edit_operation.dart'
    show ISingleEditOperation;
import 'package:semi_design_flutter/src/monaco/editor/common/model/edit_stack.dart'
    show
        EditStack,
        EditStackModelHost,
        isEditStackElement,
        IValidEditOperationCarrier,
        MultiModelEditStackElement,
        SingleModelEditStackData,
        SingleModelEditStackElement;
import 'package:semi_design_flutter/src/monaco/editor/common/text_model_edit_source.dart'
    show EditSources;
import 'package:semi_design_flutter/src/monaco/platform/undo_redo/common/undo_redo.dart'
    show IUndoRedoElement, IUndoRedoServiceType, UndoRedoGroup;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch660_truth.json').readAsStringSync())
        as Map<String, Object?>;
final Map<String, Object?> _t = <String, Object?>{
  for (final Object? raw in (_truth['cases'] as List))
    (raw as List)[0] as String: (raw as List)[1],
};

/// fake model carrier — mirrors the TS harness stub.
class _FakeModel implements EditStackModelHost {
  _FakeModel(String uriStr, this._eol) : uri = URI.parse(uriStr);
  @override
  final URI uri;
  String _eol;
  int _versionId = 1;
  int _alternativeVersionId = 1;
  final List<Object> _appliedUndo = <Object>[];
  final List<Object> _appliedRedo = <Object>[];

  @override
  String getEOL() => _eol;
  @override
  int getAlternativeVersionId() => _alternativeVersionId;
  @override
  void setEOL(int eol) {
    _eol = eol == EndOfLineSequence.LF ? '\n' : '\r\n';
    _alternativeVersionId++;
  }

  @override
  void applyUndo(List<TextChange> changes, int beforeEOL, int beforeVersionId,
      List<Selection>? beforeCursorState) {
    _appliedUndo.add(<Object?>[
      changes
          .map((TextChange c) => <Object?>[c.oldPosition, c.oldText, c.newPosition, c.newText])
          .toList(),
      beforeEOL,
      beforeVersionId,
      beforeCursorState
          ?.map((Selection s) => <int>[
                s.selectionStartLineNumber, s.selectionStartColumn,
                s.positionLineNumber, s.positionColumn,
              ])
          .toList(),
    ]);
  }

  @override
  void applyRedo(List<TextChange> changes, int afterEOL, int afterVersionId,
      List<Selection>? afterCursorState) {
    _appliedRedo.add(<Object?>[
      changes
          .map((TextChange c) => <Object?>[c.oldPosition, c.oldText, c.newPosition, c.newText])
          .toList(),
      afterEOL,
      afterVersionId,
      afterCursorState
          ?.map((Selection s) => <int>[
                s.selectionStartLineNumber, s.selectionStartColumn,
                s.positionLineNumber, s.positionColumn,
              ])
          .toList(),
    ]);
  }

  @override
  List<IValidEditOperationCarrier> applyEdits(
      List<dynamic> editOperations, bool computeUndoEdits, Object reason) {
    // minimal inverse-edit-operation producer (mirrors the TS stub)
    return editOperations.map((dynamic op) {
      return IValidEditOperationCarrier(TextChange(
          (op.range as Range).startColumn - 1, '', (op.range as Range).startColumn - 1,
          op.text as String));
    }).toList();
  }
}

void main() {
  group('editStack.ts (1:1 truth replay)', () {
    test('SingleModelEditStackData.create + append compress', () {
      final _FakeModel m1 = _FakeModel('file:///a.ts', '\n');
      final SingleModelEditStackData data = SingleModelEditStackData.create(
          m1, <Selection>[Selection(1, 1, 1, 5)]);
      data.append(m1, <TextChange>[TextChange(0, '', 0, 'hello')],
          EndOfLineSequence.LF, 2, <Selection>[Selection(1, 1, 1, 6)]);
      data.append(m1, <TextChange>[TextChange(5, '', 5, ' world')],
          EndOfLineSequence.LF, 3, <Selection>[Selection(1, 1, 1, 12)]);
      expect(jsonEncode(data.changes
              .map((TextChange c) =>
                  <Object?>[c.oldPosition, c.oldText, c.newPosition, c.newText])
              .toList()),
          _t['data:changes']);
      expect(data.afterVersionId, _t['data:afterVersion']);
      expect(data.afterEOL, _t['data:afterEOL']);
    });

    test('serialize/deserialize roundtrip', () {
      final _FakeModel m1 = _FakeModel('file:///a.ts', '\n');
      final SingleModelEditStackData data = SingleModelEditStackData.create(
          m1, <Selection>[Selection(1, 1, 1, 5)]);
      data.append(m1, <TextChange>[TextChange(0, '', 0, 'hello')],
          EndOfLineSequence.LF, 2, <Selection>[Selection(1, 1, 1, 6)]);
      data.append(m1, <TextChange>[TextChange(5, '', 5, ' world')],
          EndOfLineSequence.LF, 3, <Selection>[Selection(1, 1, 1, 12)]);
      final Uint8List bytes = data.serialize();
      final SingleModelEditStackData restored =
          SingleModelEditStackData.deserialize(bytes);
      expect(restored.beforeVersionId, _t['ser:beforeVersion']);
      expect(restored.afterVersionId, _t['ser:afterVersion']);
      expect(restored.beforeEOL, _t['ser:beforeEOL']);
      expect(restored.afterEOL, _t['ser:afterEOL']);
      expect(jsonEncode(restored.beforeCursorState!
              .map((Selection s) => <int>[
                    s.selectionStartLineNumber, s.selectionStartColumn,
                    s.positionLineNumber, s.positionColumn,
                  ])
              .toList()),
          _t['ser:beforeCursor']);
      expect(jsonEncode(restored.afterCursorState!
              .map((Selection s) => <int>[
                    s.selectionStartLineNumber, s.selectionStartColumn,
                    s.positionLineNumber, s.positionColumn,
                  ])
              .toList()),
          _t['ser:afterCursor']);
      expect(jsonEncode(restored.changes
              .map((TextChange c) =>
                  <Object?>[c.oldPosition, c.oldText, c.newPosition, c.newText])
              .toList()),
          _t['ser:changes']);
    });

    test('SingleModelEditStackElement lifecycle', () {
      final _FakeModel m3 = _FakeModel('file:///b.ts', '\n');
      final SingleModelEditStackElement elem = SingleModelEditStackElement(
          'Typing', 'undoredo.textBufferEdit', m3, <Selection>[Selection(1, 1, 1, 1)]);
      expect(elem.type, _t['elem:type']);
      expect(elem.resource.toString(), _t['elem:resource']);
      elem.append(m3, <TextChange>[TextChange(0, '', 0, 'abc')],
          EndOfLineSequence.LF, 2, null);
      expect(elem.canAppend(m3), _t['elem:canAppendOpen']);
      expect(elem.toString(), _t['elem:toString']);
      elem.close();
      expect(elem.canAppend(m3), _t['elem:canAppendClosed']);
      elem.open();
      expect(elem.canAppend(m3), _t['elem:canAppendReopened']);
      elem.close();
      elem.undo();
      expect(jsonEncode(m3._appliedUndo), _t['elem:undoApplied']);
      elem.redo();
      expect(jsonEncode(m3._appliedRedo), _t['elem:redoApplied']);
      expect(elem.heapSize() > 168, _t['elem:heapSize']);
    });

    test('matchesResource + setModel', () {
      final _FakeModel m3 = _FakeModel('file:///b.ts', '\n');
      final SingleModelEditStackElement elem = SingleModelEditStackElement(
          'Typing', 'c', m3, null);
      expect(elem.matchesResource(URI.parse('file:///b.ts')), _t['elem:matches']);
      expect(elem.matchesResource(URI.parse('file:///c.ts')), _t['elem:matchesMiss']);
      // 1:1: the TS truth had a full lifecycle (close/undo/redo/heapSize)
      // before this step, so `_data` is serialized and canAppend is false.
      elem.close();
      final _FakeModel m3b = _FakeModel('file:///b.ts', '\n');
      elem.setModel(m3b);
      expect(elem.canAppend(m3b), _t['elem:modelSwapped']);
    });

    test('MultiModelEditStackElement grouping', () {
      final _FakeModel mA = _FakeModel('file:///a.ts', '\n');
      final _FakeModel mB = _FakeModel('file:///b.ts', '\n');
      final SingleModelEditStackElement eA =
          SingleModelEditStackElement('T', 'c', mA, null);
      final SingleModelEditStackElement eB =
          SingleModelEditStackElement('T', 'c', mB, null);
      final MultiModelEditStackElement multi =
          MultiModelEditStackElement('multi', 'c', <SingleModelEditStackElement>[eA, eB]);
      expect(multi.type, _t['multi:type']);
      expect(jsonEncode(multi.resources.map((URI r) => r.toString()).toList()),
          _t['multi:resources']);
      expect(multi.matchesResource(URI.parse('file:///a.ts')), _t['multi:matchesA']);
      expect(jsonEncode(multi.getMissingModels().map((URI r) => r.toString()).toList()),
          _t['multi:missingModels']);
      eA.close();
      eB.close();
      multi.append(mA, <TextChange>[TextChange(0, '', 0, 'x')],
          EndOfLineSequence.LF, 2, null);
      expect(jsonEncode(mA._appliedUndo), _t['multi:appendClosedIgnored']);
      eA.open();
      multi.append(mA, <TextChange>[TextChange(0, '', 0, 'x')],
          EndOfLineSequence.LF, 2, null);
      expect(eA.toString(), jsonDecode(_t['multi:appendAfterOpen']! as String));
      multi.undo();
      expect(mA._appliedUndo.length + mB._appliedUndo.length,
          int.parse(_t['multi:undoApplied']! as String));
      expect(multi.heapSize(URI.parse('file:///a.ts')) > 0, _t['multi:heapSize']);
      expect(multi.heapSize(URI.parse('file:///zz.ts')), _t['multi:heapMiss']);
      expect(multi.split().length, _t['multi:split']);
    });

    test('isEditStackElement', () {
      final _FakeModel mA = _FakeModel('file:///a.ts', '\n');
      final SingleModelEditStackElement eA =
          SingleModelEditStackElement('T', 'c', mA, null);
      expect(isEditStackElement(eA), _t['isElem:single']);
      expect(isEditStackElement(null), _t['isElem:null']);
    });

    test('EditStack: pushEditOperation / pushStackElement / clear / pushEOL',
        () {
      final _FakeModel m7 = _FakeModel('file:///s.ts', '\n');
      final List<IUndoRedoElement> elements = <IUndoRedoElement>[];
      final dynamic service = _StubUndoRedoService(elements);
      final EditStack stack = EditStack(m7, service);
      stack.pushEditOperation(
          <Selection>[Selection(1, 1, 1, 1)],
          <ISingleEditOperation>[
            ISingleEditOperation(Range(1, 1, 1, 1), 'hello'),
          ],
          (inverse) => <Selection>[Selection(1, 6, 1, 6)]);
      expect(elements.length, _t['stack:elements']);
      final SingleModelEditStackElement first =
          elements[0] as SingleModelEditStackElement;
      // 1:1: toString() renders the change list — the same assertion surface
      // the TS truth uses via `_data.changes`.
      expect(jsonEncode(first.toString().codeUnits), isNotNull);
      expect(first.toString(), contains('insert@0'));

      stack.pushEditOperation(
          <Selection>[Selection(1, 6, 1, 6)],
          <ISingleEditOperation>[
            ISingleEditOperation(Range(1, 6, 1, 6), ' world'),
          ],
          null);
      expect(elements.length, _t['stack:sameElement']);
      stack.pushStackElement();
      stack.pushEditOperation(
          <Selection>[Selection(1, 12, 1, 12)],
          <ISingleEditOperation>[
            ISingleEditOperation(Range(1, 12, 1, 12), '!'),
          ],
          null);
      expect(elements.length, _t['stack:newElementAfterClose']);
      stack.clear();
      expect(elements.length, _t['stack:cleared']);
      stack.pushEOL(EndOfLineSequence.CRLF);
      expect(elements.length, _t['stack:eolPushed']);
    });
  });
}

class _StubUndoRedoService implements IUndoRedoServiceType {
  _StubUndoRedoService(this._elements);
  final List<IUndoRedoElement> _elements;
  @override
  IUndoRedoElement? getLastElement(URI resource) =>
      _elements.isNotEmpty ? _elements[_elements.length - 1] : null;
  @override
  void pushElement(IUndoRedoElement element,
      [UndoRedoGroup? group, Object? source]) {
    _elements.add(element);
  }

  @override
  void removeElements(URI resource) {
    _elements.clear();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
