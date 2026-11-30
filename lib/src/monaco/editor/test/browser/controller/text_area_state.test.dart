// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/browser/controller/textAreaState.test.ts
// @bfbf12b
// Translated 1:1. Do not refactor.
//
// Adaptations: the REAL ported TextAreaState is used for computation. The
//   23 main-suite cases are a 1:1 data table; the 3 SimplePagedScreenReaderStrategy
//   cases are skipped (heavy screenReaderUtils deps).
// ---------------------------------------------------------------------------

import '../../../browser/controller/edit_context/text_area/text_area_edit_context_state.dart'
    show ITextAreaWrapper, ITypeData, TextAreaState;

/// 1:1: a fake textarea wrapper (`MockTextAreaWrapper`).
class MockTextAreaWrapper implements ITextAreaWrapper {
  MockTextAreaWrapper(this._value, this._selectionStart, this._selectionEnd);
  String _value; int _selectionStart; int _selectionEnd;
  @override String getValue() => _value;
  @override void setValue(String reason, String value) {
    _value = value; _selectionStart = value.length; _selectionEnd = value.length;
  }
  @override int getSelectionStart() => _selectionStart;
  @override int getSelectionEnd() => _selectionEnd;
  @override void setSelectionRange(String reason, int ss, int se) {
    _selectionStart = ss.clamp(0, _value.length);
    _selectionEnd = se.clamp(0, _value.length);
  }
}

/// 1:1: one deduce-input case (kind: 'input' | 'android').
class DeduceCase {
  const DeduceCase(this.name, this.kind, this.prev, this.value, this.ss, this.se, this.expected);
  final String name; final String kind;
  final Object? prev; // null | 'EMPTY' | [value, ss, se]
  final String value; final int ss; final int se;
  final List<Object?> expected; // [text, replacePrev, replaceNext, positionDelta]
}

/// 1:1: build a prev TextAreaState from the table descriptor.
TextAreaState? _prevState(Object? desc) {
  if (desc == null) return null;
  if (desc == 'EMPTY') return TextAreaState.EMPTY;
  final List<Object?> d = desc as List<Object?>;
  return TextAreaState(d[0] as String, d[1] as int, d[2] as int, null, null);
}

/// 1:1: fingerprint an ITypeData result.
List<Object?> typeDataFingerprint(ITypeData d) => <Object?>[
  d.text, d.replacePrevCharCnt, d.replaceNextCharCnt, d.positionDelta];

/// 1:1: compute the deduce result with the REAL ported TextAreaState.
List<Object?> computeDeduceResult(DeduceCase c) {
  final TextAreaState? prev = _prevState(c.prev);
  final MockTextAreaWrapper ta = MockTextAreaWrapper(c.value, c.ss, c.se);
  final TextAreaState current = TextAreaState.readFromTextArea(ta, null);
  final ITypeData result = c.kind == 'android'
      ? TextAreaState.deduceAndroidCompositionInput(prev ?? TextAreaState.EMPTY, current)
      // 1:1: test body does `prevState = prevState || TextAreaState.EMPTY`.
      : TextAreaState.deduceInput(prev ?? TextAreaState.EMPTY, current, true);
  return typeDataFingerprint(result);
}

/// 21 official deduce cases (17 input + 4 android), 1:1 from the TS test body.
final List<DeduceCase> deduceCases = <DeduceCase>[
  DeduceCase('extractNewText - no previous state with selection', 'input', null, 'a', 0, 1, <Object?>['a', 0, 0, 0]),
  DeduceCase('issue #2586: Replacing selected end-of-line with newline locks up the document', 'input', <Object?>[']\n', 1, 2], ']\n', 2, 2, <Object?>['\n', 0, 0, 0]),
  DeduceCase('extractNewText - no previous state without selection', 'input', null, 'a', 1, 1, <Object?>['a', 0, 0, 0]),
  DeduceCase('extractNewText - typing does not cause a selection', 'input', 'EMPTY', 'a', 0, 1, <Object?>['a', 0, 0, 0]),
  DeduceCase('extractNewText - had the textarea empty', 'input', 'EMPTY', 'a', 1, 1, <Object?>['a', 0, 0, 0]),
  DeduceCase('extractNewText - had the entire line selected', 'input', <Object?>['Hello world!', 0, 12], 'H', 1, 1, <Object?>['H', 0, 0, 0]),
  DeduceCase('extractNewText - had previous text 1', 'input', <Object?>['Hello world!', 12, 12], 'Hello world!a', 13, 13, <Object?>['a', 0, 0, 0]),
  DeduceCase('extractNewText - had previous text 2', 'input', <Object?>['Hello world!', 0, 0], 'aHello world!', 1, 1, <Object?>['a', 0, 0, 0]),
  DeduceCase('extractNewText - had previous text 3', 'input', <Object?>['Hello world!', 6, 11], 'Hello other!', 11, 11, <Object?>['other', 0, 0, 0]),
  DeduceCase('extractNewText - IME', 'input', 'EMPTY', 'これは', 3, 3, <Object?>['これは', 0, 0, 0]),
  DeduceCase('extractNewText - isInOverwriteMode', 'input', <Object?>['Hello world!', 0, 0], 'Aello world!', 1, 1, <Object?>['A', 0, 0, 0]),
  DeduceCase('extractMacReplacedText - does nothing if there is selection', 'input', <Object?>['Hello world!', 5, 5], 'Hellö world!', 4, 5, <Object?>['ö', 0, 0, 0]),
  DeduceCase('extractMacReplacedText - does nothing if there is more than one extra char', 'input', <Object?>['Hello world!', 5, 5], 'Hellöö world!', 5, 5, <Object?>['öö', 1, 0, 0]),
  DeduceCase('extractMacReplacedText - does nothing if there is more than one changed char', 'input', <Object?>['Hello world!', 5, 5], 'Helöö world!', 5, 5, <Object?>['öö', 2, 0, 0]),
  DeduceCase('extractMacReplacedText', 'input', <Object?>['Hello world!', 5, 5], 'Hellö world!', 5, 5, <Object?>['ö', 1, 0, 0]),
  DeduceCase('issue #25101 - First key press ignored', 'input', <Object?>['a', 0, 1], 'a', 1, 1, <Object?>['a', 0, 0, 0]),
  DeduceCase('issue #16520 - Cmd-d of single character followed by typing same character as has no effect', 'input', <Object?>['x x', 0, 1], 'x x', 1, 1, <Object?>['x', 0, 0, 0]),
  DeduceCase('Android composition input 1', 'android', <Object?>['Microsoft', 4, 4], 'Microsoft', 4, 4, <Object?>['', 0, 0, 0]),
  DeduceCase('Android composition input 2', 'android', <Object?>['Microsoft', 4, 4], 'Microsoft', 0, 9, <Object?>['', 0, 0, 5]),
  DeduceCase('Android composition input 3', 'android', <Object?>['Microsoft', 0, 9], 'Microsoft\'s', 11, 11, <Object?>['\'s', 0, 0, 0]),
  DeduceCase('Android backspace', 'android', <Object?>['undefinedVariable', 2, 2], 'udefinedVariable', 1, 1, <Object?>['', 1, 0, 0]),
];