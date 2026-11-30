// batch902: focused verification of renameSymbolProcessor.ts port.
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/model/rename_symbol_processor.dart'
    as sut;

class _FakeTokens {
  _FakeTokens(this.word);
  final String word;
  int findTokenIndexAtOffset(int offset) => 0;
  int getStandardTokenType(int index) => 0; // StandardTokenType.other
  int getStartOffset(int index) => 0;
  int getEndOffset(int index) => word.length;
}

class _FakeTokenization {
  _FakeTokenization(this.word);
  final String word;
  void tokenizeIfCheap(int lineNumber) {}
  dynamic getLineTokens(int lineNumber) => _FakeTokens(word);
}

class _FakeWord {
  _FakeWord(this.startColumn, this.endColumn);
  final int startColumn;
  final int endColumn;
}

class _FakeModel {
  _FakeModel(this.value);
  final String value;

  dynamic get tokenization => _FakeTokenization(value);

  int getLineMaxColumn(int lineNumber) => value.length + 1;

  int getOffsetAt(Position position) => (position.column - 1).clamp(0, value.length);

  Position getPositionAt(int offset) => Position(1, offset + 1);

  _FakeWord? getWordAtPosition(Position position) {
    if (value.isEmpty) return null;
    return _FakeWord(1, value.length + 1);
  }

  String getValueInRange(Range range) {
    final int start = (range.startColumn - 1).clamp(0, value.length);
    final int end = (range.endColumn - 1).clamp(start, value.length);
    return value.substring(start, end);
  }
}

void main() {
  final RegExp wordDefinition = RegExp(r'[a-zA-Z0-9_]+');

  test('RenameKind.fromString maps values (default no)', () {
    expect(sut.RenameKind.fromString('yes'), sut.RenameKind.yes);
    expect(sut.RenameKind.fromString('maybe'), sut.RenameKind.maybe);
    expect(sut.RenameKind.fromString('nonsense'), sut.RenameKind.no);
  });

  test('hasProvider reflects registry.ordered()', () {
    expect(sut.hasProvider(_Registry(<Object>[]), Object()), isFalse);
    expect(sut.hasProvider(_Registry(<Object>[1]), Object()), isTrue);
  });

  test('inferRename: foo -> bar is a single rename edit', () {
    final engine = sut.RenameInferenceEngine();
    final result = engine.inferRename(
        _FakeModel('foo'), Range(1, 1, 1, 4), 'bar', wordDefinition);
    expect(result, isNotNull);
    expect(result!.renames.oldName, 'foo');
    expect(result.renames.newName, 'bar');
    expect(result.renames.position.lineNumber, 1);
    expect(result.renames.position.column, 1);
    expect(result.renames.edits.length, 1);
    expect(result.renames.edits[0].text, 'bar');
    expect(result.renames.edits[0].range.startColumn, 1);
    expect(result.renames.edits[0].range.endColumn, 4);
    expect(result.others.edits, isEmpty);
  });

  test('inferRename: identical text yields no edits (null)', () {
    final engine = sut.RenameInferenceEngine();
    final result = engine.inferRename(
        _FakeModel('foo'), Range(1, 1, 1, 4), 'foo', wordDefinition);
    expect(result, isNull);
  });

  test('inferRename: whitespace in inserted text is not a rename', () {
    final engine = sut.RenameInferenceEngine();
    final result = engine.inferRename(
        _FakeModel('foo'), Range(1, 1, 1, 4), 'b r', wordDefinition);
    // The only change is treated as a non-rename, so there is no old/new name.
    expect(result, isNull);
  });
}

class _Registry {
  _Registry(this._items);
  final List<Object> _items;
  List<Object> ordered(Object model) => _items;
}