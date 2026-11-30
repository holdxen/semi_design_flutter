// 1:1 replay of editor/contrib/inline_completions/browser/view/inline_edits/inlineEditWithChanges.ts.
// Truth: tool/ts2dart/_batch553_truth.cjs -> batch553_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/uri.dart' show URI;
import '../lib/src/monaco/editor/common/core/edits/text_edit.dart'
    show TextEdit, TextReplacement;
import '../lib/src/monaco/editor/common/core/position.dart' show Position;
import '../lib/src/monaco/editor/common/core/range.dart' show Range;
import '../lib/src/monaco/editor/contrib/inline_completions/browser/model/text_model_value_reference.dart'
    show ITextModelForValueReference, TextModelValueReference;
import '../lib/src/monaco/editor/contrib/inline_completions/browser/view/inline_edits/inline_edit_with_changes.dart'
    show InlineEditWithChanges, InlineSuggestionAction;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch553_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Model implements ITextModelForValueReference {
  @override
  URI get uri => URI.parse('test:///x');
  @override
  int getVersionId() => 1;
  final List<String> lines = const <String>['a', 'b', 'c', 'd', 'e'];
  @override
  String getValueInRange(Range range) {
    if (range.startLineNumber == range.endLineNumber) {
      final String line = lines[range.startLineNumber - 1];
      final int from = range.startColumn - 1;
      final int to = range.endColumn - 1;
      if (from < 0 || to > line.length || from > to) return '';
      return line.substring(from, to);
    }
    final StringBuffer out = StringBuffer();
    out.writeln(lines[range.startLineNumber - 1].substring(range.startColumn - 1));
    for (int i = range.startLineNumber + 1; i < range.endLineNumber; i++) {
      out.writeln(lines[i - 1]);
    }
    out.write(lines[range.endLineNumber - 1].substring(0, range.endColumn - 1));
    return out.toString();
  }
  @override
  int getLineLength(int lineNumber) => lines[lineNumber - 1].length;
  @override
  int getLineCount() => 5;
  @override
  String getEOL() => '\n';
  @override
  Position getPositionAt(int offset) => Position(1, 1);
}

Object? _snap(InlineEditWithChanges e) => <Object?>[
      e.lineEdit.lineRange.toString(),
      e.lineEdit.newLines,
      e.originalLineRange.toString(),
      e.modifiedLineRange.toString(),
      e.displayRange?.toString(),
    ];

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };
  final TextModelValueReference text = TextModelValueReference.snapshot(_Model());

  test('default matches real TS truth', () {
    final InlineEditWithChanges e = InlineEditWithChanges(
        text, null, null, Position(1, 1), const <Position>[],
        const <Object>[], const <String, Object>{});
    expect(_snap(e), expected['default']);
  });

  test('jump matches real TS truth', () {
    final InlineEditWithChanges e = InlineEditWithChanges(
        text,
        InlineSuggestionAction(kind: 'jumpTo', position: Position(4, 1)),
        null,
        Position(1, 1),
        const <Position>[],
        const <Object>[],
        const <String, Object>{});
    expect(_snap(e), expected['jump']);
  });

  test('edit matches real TS truth', () {
    final TextEdit edit = TextEdit(<TextReplacement>[
      TextReplacement(Range(2, 1, 5, 2), 'x\ny'),
    ]);
    final InlineEditWithChanges e = InlineEditWithChanges(
        text,
        InlineSuggestionAction(kind: 'edit'),
        edit,
        Position(1, 1),
        const <Position>[],
        const <Object>[],
        const <String, Object>{});
    expect(_snap(e), expected['edit']);
  });
}
