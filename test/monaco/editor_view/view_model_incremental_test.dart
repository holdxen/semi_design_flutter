// The identity-projection fast path must be indistinguishable from a full
// rebuild. Every case compares the incrementally updated ViewModel with a fresh
// ViewModel built from the same text.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

List<String> snapshot(ViewModel vm) => <String>[
      for (final ViewLine line in vm.viewLines)
        '${line.viewLineNumber}|${line.modelLineNumber}|${line.startColumn}|'
            '${line.endColumn}|${line.continuesWrappedLine ? 1 : 0}|'
            '${line.isCollapsedFoldStart ? 1 : 0}|${line.content}',
    ];

ViewModel fresh(TextModel model) => ViewModel(model);

List<ValidAnnotatedEditOperation> replace(
        int sl, int sc, int el, int ec, String? text) =>
    <ValidAnnotatedEditOperation>[
      ValidAnnotatedEditOperation(
          null, Range(sl, sc, el, ec), text, false, false, false),
    ];

void main() {
  test('in-line insert updates one row and leaves the rest untouched', () {
    final Document doc = Document.create('first\nsecond\nthird');
    final TextModel model = TextModel.wrap(doc);
    final ViewModel vm = ViewModel(model);

    model.applyEdits(replace(2, 4, 2, 4, 'XX'));

    final Document freshDoc = Document.create(doc.getValue());
    final ViewModel expected = fresh(TextModel.wrap(freshDoc));
    expect(snapshot(vm), snapshot(expected));
    expect(vm.viewLineCount, 3);
    expect(vm.getLineContent(2), 'secXXond');

    vm.dispose();
    expected.dispose();
    freshDoc.dispose();
    model.dispose();
    doc.dispose();
  });

  test('inserting newlines grows the projection and keeps line numbers', () {
    final Document doc = Document.create('a\nb\nc');
    final TextModel model = TextModel.wrap(doc);
    final ViewModel vm = ViewModel(model);

    model.applyEdits(replace(2, 2, 2, 2, '1\n2'));

    final Document freshDoc = Document.create(doc.getValue());
    final ViewModel expected = fresh(TextModel.wrap(freshDoc));
    expect(snapshot(vm), snapshot(expected));
    expect(doc.getValue(), 'a\nb1\n2\nc');
    expect(vm.viewLineCount, 4);
    expect(vm.getLine(4).content, 'c');
    expect(vm.getLine(4).viewLineNumber, 4);
    expect(vm.getLine(4).modelLineNumber, 4);

    vm.dispose();
    expected.dispose();
    freshDoc.dispose();
    model.dispose();
    doc.dispose();
  });

  test('deleting a line span shrinks the projection', () {
    final Document doc = Document.create('a\nb\nc\nd');
    final TextModel model = TextModel.wrap(doc);
    final ViewModel vm = ViewModel(model);

    model.applyEdits(replace(2, 1, 4, 2, 'B'));

    final Document freshDoc = Document.create(doc.getValue());
    final ViewModel expected = fresh(TextModel.wrap(freshDoc));
    expect(snapshot(vm), snapshot(expected));
    expect(doc.getValue(), 'a\nB');
    expect(vm.viewLineCount, 2);

    vm.dispose();
    expected.dispose();
    freshDoc.dispose();
    model.dispose();
    doc.dispose();
  });

  test('undo and redo also match a full rebuild', () {
    final Document doc = Document.create('one\ntwo\nthree');
    final TextModel model = TextModel.wrap(doc);
    final ViewModel vm = ViewModel(model);
    final String original = doc.getValue();

    model.pushEditOperations(
        null, replace(2, 1, 2, 4, 'TWO\nand more'), (_) => null);
    model.undo();
    expect(doc.getValue(), original);
    Document freshDoc = Document.create(doc.getValue());
    ViewModel expected = fresh(TextModel.wrap(freshDoc));
    expect(snapshot(vm), snapshot(expected));
    expected.dispose();
    freshDoc.dispose();

    model.redo();
    freshDoc = Document.create(doc.getValue());
    expected = fresh(TextModel.wrap(freshDoc));
    expect(snapshot(vm), snapshot(expected));

    vm.dispose();
    expected.dispose();
    freshDoc.dispose();
    model.dispose();
    doc.dispose();
  });

  test('coordinate conversions stay correct after an incremental edit', () {
    final Document doc = Document.create('a\nb\nc');
    final TextModel model = TextModel.wrap(doc);
    final ViewModel vm = ViewModel(model);
    model.applyEdits(replace(2, 2, 2, 2, 'X\nY'));

    const Position modelPos = Position(3, 2); // on the new "Y" line
    final Position viewPos = vm.modelToViewPosition(modelPos);
    expect(vm.viewToModelPosition(viewPos), modelPos);

    vm.dispose();
    model.dispose();
    doc.dispose();
  });
}
