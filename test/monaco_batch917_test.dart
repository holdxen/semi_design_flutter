// batch917: focused verification of
// editor/contrib/inline_completions/browser/view/inlineSuggestionsView.ts
// Truth: tool/ts2dart/_batch917_truth.cjs (countPrefixRepeats + getGhostTextTopOffset).
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/view/inline_suggestions_view.dart'
    show countPrefixRepeats, getGhostTextTopOffset;

class _Range {
  _Range(this._empty);
  final bool _empty;
  bool isEmpty() => _empty;
  Object getStartPosition() => Object();
}

class _Repl {
  _Repl(this.text, this.range);
  final String text;
  final _Range range;
}

class _FakeCompletion {
  _FakeCompletion(this.repl);
  final _Repl repl;
  dynamic getSingleTextEdit() => repl;
}

class _Model {
  String getEOL() => '\n';
}

class _FakeEditor {
  _FakeEditor(this.lineHeight);
  final num lineHeight;
  Object getModel() => _Model();
  num getLineHeightForPosition(Object pos) => lineHeight;
}

void main() {
  test('countPrefixRepeats', () {
    expect(countPrefixRepeats('\n\n\nx', '\n'), 3);
    expect(countPrefixRepeats('abc', ''), 0);
    expect(countPrefixRepeats('xyz', 'a'), 0);
    expect(countPrefixRepeats('aaa', 'a'), 3);
  });

  test('getGhostTextTopOffset: leading EOLs, empty range -> 36', () {
    final c = _FakeCompletion(_Repl('\n\nfoo', _Range(true)));
    expect(getGhostTextTopOffset(c, _FakeEditor(18)), 36);
  });

  test('getGhostTextTopOffset: no leading EOL -> 0', () {
    final c = _FakeCompletion(_Repl('foo', _Range(true)));
    expect(getGhostTextTopOffset(c, _FakeEditor(18)), 0);
  });

  test('getGhostTextTopOffset: non-empty range -> 0', () {
    final c = _FakeCompletion(_Repl('\nfoo', _Range(false)));
    expect(getGhostTextTopOffset(c, _FakeEditor(20)), 0);
  });
}
