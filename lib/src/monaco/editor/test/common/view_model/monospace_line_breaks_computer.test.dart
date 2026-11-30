import 'dart:convert' show jsonEncode;

// Generated 1:1 from monospaceLineBreaksComputer.test.ts with replay recorders.

import '../../../common/view_model/monospace_line_breaks_computer.dart'
    show MonospaceLineBreaksComputerFactory;
import '../../../common/config/editor_options.dart' show WrappingIndent;
import '../../../common/model_line_projection_data.dart'
    show ILineBreaksComputerContext, ModelLineProjectionData;
import '../../../common/text_model_events.dart' show LineInjectedText;
import '../../../common/config/font_info.dart' show FontInfo, FontInfoOptions;


({String text, List<int> indices}) parseAnnotatedText(String annotatedText) {
  final StringBuffer text = StringBuffer();
  final List<int> indices = <int>[];
  int currentLineIndex = 0;
  for (int i = 0; i < annotatedText.length; i++) {
    if (annotatedText[i] == '|') { currentLineIndex++; }
    else { text.write(annotatedText[i]); indices.add(currentLineIndex); }
  }
  return (text: text.toString(), indices: indices);
}

String toAnnotatedText(String text, ModelLineProjectionData? data) {
  if (data == null) return text;
  final StringBuffer result = StringBuffer();
  int previousLineIndex = 0;
  for (int i = 0; i < text.length; i++) {
    final dynamic r = data.translateToOutputPosition(i);
    if (previousLineIndex != r.outputLineIndex) {
      previousLineIndex = r.outputLineIndex as int;
      result.write('|');
    }
    result.write(text[i]);
  }
  return result.toString();
}

ModelLineProjectionData? getLineBreakData(
  MonospaceLineBreaksComputerFactory factory,
  int tabSize, int breakAfter, num columnsForFullWidthChar,
  int wrappingIndent, String wordBreak, bool wrapOnEscapedLineFeeds,
  String text, ModelLineProjectionData? previousLineBreakData, [
  List<LineInjectedText>? injectedText,
  bool useTwoCellFullwidthCharacters = false,
]) {
  final FontInfo fontInfo = FontInfo(FontInfoOptions(
    pixelRatio: 1, fontFamily: 'testFontFamily', fontWeight: 'normal',
    fontSize: 14, fontFeatureSettings: '', fontVariationSettings: '',
    lineHeight: 19, letterSpacing: 0, isMonospace: true,
    typicalHalfwidthCharacterWidth: 7.0,
    typicalFullwidthCharacterWidth: 7.0 * columnsForFullWidthChar,
    canUseHalfwidthRightwardsArrow: true, spaceWidth: 7.0, middotWidth: 7.0,
    wsmiddotWidth: 7.0, maxDigitWidth: 7.0,
  ), false);
  final ILineBreaksComputerContext context =
      _LineBreaksContext(text, injectedText);
  final dynamic computer = factory.createLineBreaksComputer(context, fontInfo,
      tabSize, breakAfter, wrappingIndent, wordBreak, wrapOnEscapedLineFeeds,
      useTwoCellFullwidthCharacters);
  (computer as dynamic).addRequest(1, null);
  return (computer.finalize() as List<dynamic>).first as ModelLineProjectionData?;
}

ModelLineProjectionData? assertLineBreaks(MonospaceLineBreaksComputerFactory factory,
    int tabSize, int breakAfter, String annotatedText,
    [int wrappingIndent = WrappingIndent.None, String wordBreak = 'normal']) {
  final String text = parseAnnotatedText(annotatedText).text;
  final ModelLineProjectionData? data = getLineBreakData(factory, tabSize,
      breakAfter, 2, wrappingIndent, wordBreak, false, text, null);
  _check(toAnnotatedText(text, data), annotatedText);
  return data;
}

void assertLineBreakDataEqual(ModelLineProjectionData? a, ModelLineProjectionData? b) {
  if (a == null || b == null) { _checkJson(a, b); return; }
  _checkJson(a.breakOffsets, b.breakOffsets);
  _check(a.wrappedTextIndentLength, b.wrappedTextIndentLength);
  for (int i = 0; i < a.breakOffsetsVisibleColumn.length; i++) {
    _checkOk((a.breakOffsetsVisibleColumn[i] - b.breakOffsetsVisibleColumn[i]).abs() < 0.001);
  }
}

void assertIncrementalLineBreaks(MonospaceLineBreaksComputerFactory factory,
    String text, int tabSize, int breakAfter1, String annotatedText1,
    int breakAfter2, String annotatedText2,
    [int wrappingIndent = WrappingIndent.None,
    num columnsForFullWidthChar = 2, bool useTwoCellFullwidthCharacters = false]) {
  _check(text, parseAnnotatedText(annotatedText1).text);
  _check(text, parseAnnotatedText(annotatedText2).text);
  final d1 = getLineBreakData(factory, tabSize, breakAfter1, columnsForFullWidthChar,
      wrappingIndent, 'normal', false, text, null, null, useTwoCellFullwidthCharacters);
  _check(toAnnotatedText(text, d1), annotatedText1);
  final d2 = getLineBreakData(factory, tabSize, breakAfter2, columnsForFullWidthChar,
      wrappingIndent, 'normal', false, text, null, null, useTwoCellFullwidthCharacters);
  _check(toAnnotatedText(text, d2), annotatedText2);
  final d2from1 = getLineBreakData(factory, tabSize, breakAfter2, columnsForFullWidthChar,
      wrappingIndent, 'normal', false, text, d1, null, useTwoCellFullwidthCharacters);
  _check(toAnnotatedText(text, d2from1), annotatedText2);
  assertLineBreakDataEqual(d2from1, d2);
  final d1from2 = getLineBreakData(factory, tabSize, breakAfter1, columnsForFullWidthChar,
      wrappingIndent, 'normal', false, text, d2, null, useTwoCellFullwidthCharacters);
  _check(toAnnotatedText(text, d1from2), annotatedText1);
  assertLineBreakDataEqual(d1from2, d1);
}

class _LineBreaksContext implements ILineBreaksComputerContext {
  _LineBreaksContext(this.text, this.injected);
  final String text;
  final List<LineInjectedText>? injected;
  @override
  String getLineContent(int lineNumber) => text;
  @override
  List<LineInjectedText>? getLineInjectedText(int lineNumber) => injected;
}

String _repeat(String s, int n) => s * n;

String currentCase = '';
final Map<String, List<Object?>> records = <String, List<Object?>>{};
const String _breakBefore = '([{‘“〈《「『【〔（［｛｢£¥＄￡￥+＋';
const String _breakAfter = ' \t})]?|/&.,;¢°′″‰℃、。｡､￠，．：；？！％・･ゝゞヽヾーァィゥェォッャュョヮヵヶぁぃぅぇぉっゃゅょゎゕゖㇰㇱㇲㇳㇴㇵㇶㇷㇸㇹㇺㇻㇼㇽㇾㇿ々〻ｧｨｩｪｫｬｭｮｯｰ”〉》」』】〕）］｝｣';
void _check(Object? a, Object? b) {
  (records[currentCase] ??= <Object?>[]).add(<Object?>['eq', a.toString(), b.toString()]);
}
void _checkJson(Object? a, Object? b) {
  (records[currentCase] ??= <Object?>[]).add(<Object?>['json', jsonEncode(a), jsonEncode(b)]);
}
void _checkOk(bool a) {
  (records[currentCase] ??= <Object?>[]).add(<Object?>['ok', a.toString(), 'true']);
}

/// 1:1: 'test('MonospaceLineBreaksComputer')'.
void test_MonospaceLineBreaksComputer() {
  currentCase = 'MonospaceLineBreaksComputer';
  final dynamic factory = MonospaceLineBreaksComputerFactory('(', '\t).');
  // Empty string
  assertLineBreaks(factory, 4, 5, '');
  // No wrapping if not necessary
  assertLineBreaks(factory, 4, 5, 'aaa');
  assertLineBreaks(factory, 4, 5, 'aaaaa');
  assertLineBreaks(factory, 4, -1, 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa');
  // Acts like hard wrapping if no char found
  assertLineBreaks(factory, 4, 5, 'aaaaa|a');
  // Honors wrapping character
  assertLineBreaks(factory, 4, 5, 'aaaaa|.');
  assertLineBreaks(factory, 4, 5, 'aaaaa|a.|aaa.|aa');
  assertLineBreaks(factory, 4, 5, 'aaaaa|a..|aaa.|aa');
  assertLineBreaks(factory, 4, 5, 'aaaaa|a...|aaa.|aa');
  assertLineBreaks(factory, 4, 5, 'aaaaa|a....|aaa.|aa');
  // Honors tabs when computing wrapping position
  assertLineBreaks(factory, 4, 5, '\t');
  assertLineBreaks(factory, 4, 5, '\t|aaa');
  assertLineBreaks(factory, 4, 5, '\t|a\t|aa');
  assertLineBreaks(factory, 4, 5, 'aa\ta');
  assertLineBreaks(factory, 4, 5, 'aa\t|aa');
  // Honors wrapping before characters (& gives it priority)
  assertLineBreaks(factory, 4, 5, 'aaa.|aa');
  assertLineBreaks(factory, 4, 5, 'aaa(.|aa');
  // Honors wrapping after characters (& gives it priority)
  assertLineBreaks(factory, 4, 5, 'aaa))|).aaa');
  assertLineBreaks(factory, 4, 5, 'aaa))|).|aaaa');
  assertLineBreaks(factory, 4, 5, 'aaa)|().|aaa');
  assertLineBreaks(factory, 4, 5, 'aaa|(().|aaa');
  assertLineBreaks(factory, 4, 5, 'aa.|(().|aaa');
  assertLineBreaks(factory, 4, 5, 'aa.|(.).|aaa');
}

/// 1:1: 'test('accounts for fixed injected text width when wrapping')'.
void test_accounts_for_fixed_injected_text_width_when_wrapping() {
  currentCase = 'accounts for fixed injected text width when wrapping';
  final dynamic factory = MonospaceLineBreaksComputerFactory('', '');
  final dynamic lineBreakData = getLineBreakData(factory, 4, 5, 2, WrappingIndent.None, 'normal', false, 'abcdef', null, [
  LineInjectedText(0, 1, 5, { 'content': '\xa0', 'widthInEm': 1 }, 0)
  ]);
  _checkJson({
  'breakOffsets': lineBreakData?.breakOffsets,
  'breakOffsetsVisibleColumn': lineBreakData?.breakOffsetsVisibleColumn
  }, {
  'breakOffsets': [4, 7],
  'breakOffsetsVisibleColumn': [4, 7]
  });
}

/// 1:1: 'test('treats multi-character fixed-width injected text as an atomic span')'.
void test_treats_multi_character_fixed_width_injected_text_as_an_atomic_span() {
  currentCase = 'treats multi-character fixed-width injected text as an atomic span';
  final dynamic factory = MonospaceLineBreaksComputerFactory('', '');
  final dynamic lineBreakData = getLineBreakData(factory, 4, 5, 2, WrappingIndent.None, 'normal', false, 'abcdef', null, [
  LineInjectedText(0, 1, 4, { 'content': 'hello', 'widthInEm': 1 }, 0)
  ]);
  _checkJson({
  'breakOffsets': lineBreakData?.breakOffsets,
  'breakOffsetsVisibleColumn': lineBreakData?.breakOffsetsVisibleColumn
  }, {
  'breakOffsets': [8, 11],
  'breakOffsetsVisibleColumn': [8, 11]
  });
}

/// 1:1: 'test('wraps after an escaped line feed followed by fixed-width injected text')'.
void test_wraps_after_an_escaped_line_feed_followed_by_fixed_width_injected_text() {
  currentCase = 'wraps after an escaped line feed followed by fixed-width injected text';
  final dynamic factory = MonospaceLineBreaksComputerFactory('', '');
  final dynamic lineBreakData = getLineBreakData(factory, 4, 100, 2, WrappingIndent.None, 'normal', true, '"a\\nb"', null, [
  LineInjectedText(0, 1, 5, { 'content': 'hint', 'widthInEm': 1 }, 0)
  ]);
  _checkJson(lineBreakData?.breakOffsets, [4, 10]);
}

/// 1:1: 'test('treats adjacent fixed-width injected texts as separate atomic spans')'.
void test_treats_adjacent_fixed_width_injected_texts_as_separate_atomic_spans() {
  currentCase = 'treats adjacent fixed-width injected texts as separate atomic spans';
  final dynamic factory = MonospaceLineBreaksComputerFactory('', '');
  final dynamic lineBreakData = getLineBreakData(factory, 4, 5, 2, WrappingIndent.None, 'normal', false, 'abcdef', null, [
  LineInjectedText(0, 1, 4, { 'content': 'x', 'widthInEm': 0.5 }, 0),
  LineInjectedText(0, 1, 4, { 'content': 'y', 'widthInEm': 1 }, 1)
  ]);
  _checkJson({
  'breakOffsets': lineBreakData?.breakOffsets,
  'breakOffsetsVisibleColumn': lineBreakData?.breakOffsetsVisibleColumn
  }, {
  'breakOffsets': [4, 8],
  'breakOffsetsVisibleColumn': [4, 8]
  });
}

/// 1:1: 'test('keeps fixed-width injected text wider than the wrap column atomic')'.
void test_keeps_fixed_width_injected_text_wider_than_the_wrap_column_atomic() {
  currentCase = 'keeps fixed-width injected text wider than the wrap column atomic';
  final dynamic factory = MonospaceLineBreaksComputerFactory('', '');
  final dynamic lineBreakData = getLineBreakData(factory, 4, 5, 2, WrappingIndent.None, 'normal', false, 'abcdef', null, [
  LineInjectedText(0, 1, 4, { 'content': 'x', 'widthInEm': 3 }, 0)
  ]);
  _checkJson({
  'breakOffsets': lineBreakData?.breakOffsets,
  'breakOffsetsVisibleColumn': lineBreakData?.breakOffsetsVisibleColumn
  }, {
  'breakOffsets': [3, 4, 7],
  'breakOffsetsVisibleColumn': [3, 4, 7]
  });
}

/// 1:1: 'test('wraps before a tab that no longer fits after fixed-width injected text')'.
void test_wraps_before_a_tab_that_no_longer_fits_after_fixed_width_injected_text() {
  currentCase = 'wraps before a tab that no longer fits after fixed-width injected text';
  final dynamic factory = MonospaceLineBreaksComputerFactory('', '');
  final dynamic lineBreakData = getLineBreakData(factory, 4, 4, 2, WrappingIndent.None, 'normal', false, 'ab\tcd', null, [
  LineInjectedText(0, 1, 3, { 'content': '\xa0', 'widthInEm': 0.75 }, 0)
  ]);
  // 'ab' plus a 0.75em wide injection fills 2.75 columns worth of pixels, so the tab (which
  // expands from character column 3 to character column 4) no longer fits and the line wraps
  // right before it.
  _checkJson({
  'breakOffsets': lineBreakData?.breakOffsets,
  'breakOffsetsVisibleColumn': lineBreakData?.breakOffsetsVisibleColumn
  }, {
  'breakOffsets': [3, 6],
  'breakOffsetsVisibleColumn': [3, 6]
  });
}

/// 1:1: 'test('expands a tab following fixed-width injected text from the character column')'.
void test_expands_a_tab_following_fixed_width_injected_text_from_the_character_column() {
  currentCase = 'expands a tab following fixed-width injected text from the character column';
  final dynamic factory = MonospaceLineBreaksComputerFactory('', '');
  final dynamic lineBreakData = getLineBreakData(factory, 4, 10, 2, WrappingIndent.None, 'normal', false, 'ab\tcdefgh', null, [
  LineInjectedText(0, 1, 3, { 'content': '\xa0', 'widthInEm': 1.5 }, 0)
  ]);
  // The injection counts as a single character column, so the tab at character column 3 expands
  // to character column 4 and the whole line spans 10 columns. Its 1.5em is spent on the wrapping
  // decision alone, which runs out of room at 'g'. Were that width to leak into the column
  // accumulator, the injection would count as 3 columns, the tab would expand to character
  // column 8, and the line would already run out of room at 'e'.
  _checkJson({
  'breakOffsets': lineBreakData?.breakOffsets,
  'breakOffsetsVisibleColumn': lineBreakData?.breakOffsetsVisibleColumn
  }, {
  'breakOffsets': [8, 10],
  'breakOffsetsVisibleColumn': [8, 10]
  });
}

/// 1:1: 'test('reserves width for a spacing-only injection at the beginning of a line')'.
void test_reserves_width_for_a_spacing_only_injection_at_the_beginning_of_a_line() {
  currentCase = 'reserves width for a spacing-only injection at the beginning of a line';
  final dynamic factory = MonospaceLineBreaksComputerFactory('', '');
  final dynamic lineBreakData = getLineBreakData(factory, 4, 6, 2, WrappingIndent.None, 'normal', false, 'abcdef', null, [
  LineInjectedText(0, 1, 1, { 'content': '', 'widthInEm': 1 }, 0)
  ]);
  // 1em is two columns wide here, so the spacer pushes the last two characters onto a second
  // line. It consumes no character, so the offsets still refer to the original text.
  _checkJson({
  'breakOffsets': lineBreakData?.breakOffsets,
  'breakOffsetsVisibleColumn': lineBreakData?.breakOffsetsVisibleColumn
  }, {
  'breakOffsets': [4, 6],
  'breakOffsetsVisibleColumn': [4, 6]
  });
}

/// 1:1: 'test('does not create empty lines for oversized spacing-only injected text')'.
void test_does_not_create_empty_lines_for_oversized_spacing_only_injected_text() {
  currentCase = 'does not create empty lines for oversized spacing-only injected text';
  final dynamic factory = MonospaceLineBreaksComputerFactory('', '');
  final dynamic lineBreakData = getLineBreakData(factory, 4, 2, 2, WrappingIndent.None, 'normal', false, 'abc', null, [
  LineInjectedText(0, 1, 1, { 'content': '', 'widthInEm': 2 }, 0)
  ]);
  // The spacer alone already overflows the wrap width, but there is no character before it to
  // wrap, so it must share the first line with 'a' rather than emit an empty leading line.
  _checkJson(lineBreakData?.breakOffsets, [1, 3]);
}

/// 1:1: 'test('lets a spacing-only injection in the middle of a line inherit surrounding break opportunities')'.
void test_lets_a_spacing_only_injection_in_the_middle_of_a_line_inherit_surrounding_break_opportunities() {
  currentCase = 'lets a spacing-only injection in the middle of a line inherit surrounding break opportunities';
  final dynamic factory = MonospaceLineBreaksComputerFactory('', ' ');
  final dynamic lineBreakData = getLineBreakData(factory, 4, 8, 2, WrappingIndent.None, 'normal', false, 'ab cdef', null, [
  LineInjectedText(0, 1, 4, { 'content': '', 'widthInEm': 1 }, 0)
  ]);
  // The spacer is transparent for break opportunities: it neither creates nor suppresses one, so
  // the break after the space is still recorded even though the spacer sits on top of it, and the
  // line breaks there rather than at 'f' where it runs out of room. Its 1em is what makes the line
  // run out of room at all: without it the seven characters fit in the eight available columns.
  _checkJson({
  'breakOffsets': lineBreakData?.breakOffsets,
  'breakOffsetsVisibleColumn': lineBreakData?.breakOffsetsVisibleColumn
  }, {
  'breakOffsets': [3, 7],
  'breakOffsetsVisibleColumn': [3, 7]
  });
}

/// 1:1: 'test('ignores a spacing-only injection at the end of a line')'.
void test_ignores_a_spacing_only_injection_at_the_end_of_a_line() {
  currentCase = 'ignores a spacing-only injection at the end of a line';
  final dynamic factory = MonospaceLineBreaksComputerFactory('', '');
  final dynamic lineBreakData = getLineBreakData(factory, 4, 6, 2, WrappingIndent.None, 'normal', false, 'abcdef', null, [
  LineInjectedText(0, 1, 7, { 'content': '', 'widthInEm': 1 }, 0)
  ]);
  // The line is exactly full, and there is no character after the spacer that could be moved to a
  // following line, so the spacer cannot introduce a break.
  _checkJson({
  'breakOffsets': lineBreakData?.breakOffsets,
  'breakOffsetsVisibleColumn': lineBreakData?.breakOffsetsVisibleColumn
  }, {
  'breakOffsets': [6],
  'breakOffsetsVisibleColumn': [6]
  });
}

/// 1:1: 'test('expands a tab following a spacing-only injection from the character column')'.
void test_expands_a_tab_following_a_spacing_only_injection_from_the_character_column() {
  currentCase = 'expands a tab following a spacing-only injection from the character column';
  final dynamic factory = MonospaceLineBreaksComputerFactory('', '');
  final dynamic lineBreakData = getLineBreakData(factory, 4, 6, 2, WrappingIndent.None, 'normal', false, 'ab\tcd', null, [
  LineInjectedText(0, 1, 3, { 'content': '', 'widthInEm': 1 }, 0)
  ]);
  // The spacer occupies no character column, so the tab still expands from character column 2 to
  // character column 4. Were its 1em width to leak into the column accumulator, the tab would
  // start at character column 4 and expand to character column 8 instead.
  _checkJson({
  'breakOffsets': lineBreakData?.breakOffsets,
  'breakOffsetsVisibleColumn': lineBreakData?.breakOffsetsVisibleColumn
  }, {
  'breakOffsets': [3, 5],
  'breakOffsetsVisibleColumn': [4, 6]
  });
}

/// 1:1: 'test('does not use fixed-width injected whitespace as continuation indentation')'.
void test_does_not_use_fixed_width_injected_whitespace_as_continuation_indentation() {
  currentCase = 'does not use fixed-width injected whitespace as continuation indentation';
  final dynamic factory = MonospaceLineBreaksComputerFactory('', '');
  final dynamic lineBreakData = getLineBreakData(factory, 4, 5, 2, WrappingIndent.Same, 'normal', false, 'abcdef', null, [
  LineInjectedText(0, 1, 1, { 'content': ' ', 'widthInEm': 0.75 }, 0)
  ]);
  _checkJson({
  'breakOffsets': lineBreakData?.breakOffsets,
  'wrappedTextIndentLength': lineBreakData?.wrappedTextIndentLength
  }, {
  'breakOffsets': [4, 7],
  'wrappedTextIndentLength': 0
  });
}

/// 1:1: 'test('MonospaceLineBreaksComputer incremental 1')'.
void test_MonospaceLineBreaksComputer_incremental_1() {
  currentCase = 'MonospaceLineBreaksComputer incremental 1';
  final dynamic factory = MonospaceLineBreaksComputerFactory(_breakBefore, _breakAfter);
  assertIncrementalLineBreaks(
  factory, 'just some text and more', 4,
  10, 'just some |text and |more',
  15, 'just some text |and more'
  );
  assertIncrementalLineBreaks(
  factory, 'Cu scripserit suscipiantur eos, in affert pericula contentiones sed, cetero sanctus et pro. Ius vidit magna regione te, sit ei elaboraret liberavisse. Mundi verear eu mea, eam vero scriptorem in, vix in menandri assueverit. Natum definiebas cu vim. Vim doming vocibus efficiantur id. In indoctum deseruisse voluptatum vim, ad debitis verterem sed.', 4,
  47, 'Cu scripserit suscipiantur eos, in affert |pericula contentiones sed, cetero sanctus et |pro. Ius vidit magna regione te, sit ei |elaboraret liberavisse. Mundi verear eu mea, |eam vero scriptorem in, vix in menandri |assueverit. Natum definiebas cu vim. Vim |doming vocibus efficiantur id. In indoctum |deseruisse voluptatum vim, ad debitis verterem |sed.',
  142, 'Cu scripserit suscipiantur eos, in affert pericula contentiones sed, cetero sanctus et pro. Ius vidit magna regione te, sit ei elaboraret |liberavisse. Mundi verear eu mea, eam vero scriptorem in, vix in menandri assueverit. Natum definiebas cu vim. Vim doming vocibus efficiantur |id. In indoctum deseruisse voluptatum vim, ad debitis verterem sed.',
  );
  assertIncrementalLineBreaks(
  factory, 'An his legere persecuti, oblique delicata efficiantur ex vix, vel at graecis officiis maluisset. Et per impedit voluptua, usu discere maiorum at. Ut assum ornatus temporibus vis, an sea melius pericula. Ea dicunt oblique phaedrum nam, eu duo movet nobis. His melius facilis eu, vim malorum temporibus ne. Nec no sale regione, meliore civibus placerat id eam. Mea alii fabulas definitionem te, agam volutpat ad vis, et per bonorum nonumes repudiandae.', 4,
  57, 'An his legere persecuti, oblique delicata efficiantur ex |vix, vel at graecis officiis maluisset. Et per impedit |voluptua, usu discere maiorum at. Ut assum ornatus |temporibus vis, an sea melius pericula. Ea dicunt |oblique phaedrum nam, eu duo movet nobis. His melius |facilis eu, vim malorum temporibus ne. Nec no sale |regione, meliore civibus placerat id eam. Mea alii |fabulas definitionem te, agam volutpat ad vis, et per |bonorum nonumes repudiandae.',
  58, 'An his legere persecuti, oblique delicata efficiantur ex |vix, vel at graecis officiis maluisset. Et per impedit |voluptua, usu discere maiorum at. Ut assum ornatus |temporibus vis, an sea melius pericula. Ea dicunt oblique |phaedrum nam, eu duo movet nobis. His melius facilis eu, |vim malorum temporibus ne. Nec no sale regione, meliore |civibus placerat id eam. Mea alii fabulas definitionem |te, agam volutpat ad vis, et per bonorum nonumes |repudiandae.'
  );
  assertIncrementalLineBreaks(
  factory, '\t\t"owner": "vscode",', 4,
  14, '\t\t"owner|": |"vscod|e",',
  16, '\t\t"owner":| |"vscode"|,',
  WrappingIndent.Same
  );
  assertIncrementalLineBreaks(
  factory, '🐇👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇&👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇👬', 4,
  51, '🐇👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇&|👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇👬',
  50, '🐇👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇|&|👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇👬',
  WrappingIndent.Same
  );
  assertIncrementalLineBreaks(
  factory, '🐇👬&🌞🌖', 4,
  5, '🐇👬&|🌞🌖',
  4, '🐇👬|&|🌞🌖',
  WrappingIndent.Same
  );
  assertIncrementalLineBreaks(
  factory, '\t\tfunc(\'🌞🏇🍼🌞🏇🍼🐇&👬🌖🌞👬🌖🌞🏇🍼🐇👬\', WrappingIndent.Same);', 4,
  26, '\t\tfunc|(\'🌞🏇🍼🌞🏇🍼🐇&|👬🌖🌞👬🌖🌞🏇🍼🐇|👬\', |WrappingIndent.|Same);',
  27, '\t\tfunc|(\'🌞🏇🍼🌞🏇🍼🐇&|👬🌖🌞👬🌖🌞🏇🍼🐇|👬\', |WrappingIndent.|Same);',
  WrappingIndent.Same
  );
  assertIncrementalLineBreaks(
  factory, 'factory, "xtxtfunc(x"🌞🏇🍼🌞🏇🍼🐇&👬🌖🌞👬🌖🌞🏇🍼🐇👬x"', 4,
  16, 'factory, |"xtxtfunc|(x"🌞🏇🍼🌞🏇🍼|🐇&|👬🌖🌞👬🌖🌞🏇🍼|🐇👬x"',
  17, 'factory, |"xtxtfunc|(x"🌞🏇🍼🌞🏇🍼🐇|&👬🌖🌞👬🌖🌞🏇🍼|🐇👬x"',
  WrappingIndent.Same
  );
}

/// 1:1: 'test('issue #95686: CRITICAL: loop forever on the monospaceLineBreaksComputer')'.
void test_issue_95686_CRITICAL_loop_forever_on_the_monospaceLineBreaksComputer() {
  currentCase = 'issue #95686: CRITICAL: loop forever on the monospaceLineBreaksComputer';
  final dynamic factory = MonospaceLineBreaksComputerFactory(_breakBefore, _breakAfter);
  assertIncrementalLineBreaks(
  factory,
  '						<tr dmx-class:table-danger="(alt <= 50)" dmx-class:table-warning="(alt <= 200)" dmx-class:table-primary="(alt <= 400)" dmx-class:table-info="(alt <= 800)" dmx-class:table-success="(alt >= 400)">',
  4,
  179, '						<tr dmx-class:table-danger="(alt <= 50)" dmx-class:table-warning="(alt <= 200)" dmx-class:table-primary="(alt <= 400)" dmx-class:table-info="(alt <= 800)" |dmx-class:table-success="(alt >= 400)">',
  1, '	|	|	|	|	|	|<|t|r| |d|m|x|-|c|l|a|s|s|:|t|a|b|l|e|-|d|a|n|g|e|r|=|"|(|a|l|t| |<|=| |5|0|)|"| |d|m|x|-|c|l|a|s|s|:|t|a|b|l|e|-|w|a|r|n|i|n|g|=|"|(|a|l|t| |<|=| |2|0|0|)|"| |d|m|x|-|c|l|a|s|s|:|t|a|b|l|e|-|p|r|i|m|a|r|y|=|"|(|a|l|t| |<|=| |4|0|0|)|"| |d|m|x|-|c|l|a|s|s|:|t|a|b|l|e|-|i|n|f|o|=|"|(|a|l|t| |<|=| |8|0|0|)|"| |d|m|x|-|c|l|a|s|s|:|t|a|b|l|e|-|s|u|c|c|e|s|s|=|"|(|a|l|t| |>|=| |4|0|0|)|"|>',
  WrappingIndent.Same
  );
}

/// 1:1: 'test('issue #110392: Occasional crash when resize with panel on the right')'.
void test_issue_110392_Occasional_crash_when_resize_with_panel_on_the_right() {
  currentCase = 'issue #110392: Occasional crash when resize with panel on the right';
  final dynamic factory = MonospaceLineBreaksComputerFactory(_breakBefore, _breakAfter);
  assertIncrementalLineBreaks(
  factory,
  '你好 **hello** **hello** **hello-world** hey there',
  4,
  15, '你好 **hello** |**hello** |**hello-world**| hey there',
  1, '你|好| |*|*|h|e|l|l|o|*|*| |*|*|h|e|l|l|o|*|*| |*|*|h|e|l|l|o|-|w|o|r|l|d|*|*| |h|e|y| |t|h|e|r|e|!',
  WrappingIndent.Same,
  1.6605405405405405
  );
}

/// 1:1: 'test('MonospaceLineBreaksComputer - CJK and Kinsoku Shori')'.
void test_MonospaceLineBreaksComputer_CJK_and_Kinsoku_Shori() {
  currentCase = 'MonospaceLineBreaksComputer - CJK and Kinsoku Shori';
  final dynamic factory = MonospaceLineBreaksComputerFactory('(', '\t)');
  assertLineBreaks(factory, 4, 5, 'aa \u5b89|\u5b89');
  assertLineBreaks(factory, 4, 5, '\u3042 \u5b89|\u5b89');
  assertLineBreaks(factory, 4, 5, '\u3042\u3042|\u5b89\u5b89');
  assertLineBreaks(factory, 4, 5, 'aa |\u5b89)\u5b89|\u5b89');
  assertLineBreaks(factory, 4, 5, 'aa \u3042|\u5b89\u3042)|\u5b89');
  assertLineBreaks(factory, 4, 5, 'aa |(\u5b89aa|\u5b89');
}

/// 1:1: 'test('MonospaceLineBreaksComputer - two-cell full-width character width')'.
void test_MonospaceLineBreaksComputer_two_cell_full_width_character_width() {
  currentCase = 'MonospaceLineBreaksComputer - two-cell full-width character width';
  final dynamic factory = MonospaceLineBreaksComputerFactory('(', '\t)');
  final dynamic text = '\u3042\u3042\u3042\u3042';
  final dynamic wrapWith = (columnsForFullWidthChar, useTwoCellFullwidthCharacters) => toAnnotatedText(text, getLineBreakData(factory, 4, 5, columnsForFullWidthChar, WrappingIndent.None, 'normal', false, text, null, null, useTwoCellFullwidthCharacters));
  _checkJson({
  'lyingFont': wrapWith(3, false),
  'lyingFontTwoCells': wrapWith(3, true),
  'gridAlignedFont': wrapWith(2, false)
  }, {
  'lyingFont': '\u3042|\u3042|\u3042|\u3042',
  'lyingFontTwoCells': '\u3042\u3042|\u3042\u3042',
  'gridAlignedFont': '\u3042\u3042|\u3042\u3042'
  });
}

/// 1:1: 'test('MonospaceLineBreaksComputer - two-cell width determines whether continuation indentation fits')'.
void test_MonospaceLineBreaksComputer_two_cell_width_determines_whether_continuation_indentation_fits() {
  currentCase = 'MonospaceLineBreaksComputer - two-cell width determines whether continuation indentation fits';
  final dynamic factory = MonospaceLineBreaksComputerFactory('(', '\t)');
  final dynamic text = '    \u3042\u3042\u3042';
  final dynamic wrappedIndentWith = (lineText, breakAfter, columnsForFullWidthChar, useTwoCellFullwidthCharacters) =>
  getLineBreakData(factory, 4, breakAfter, columnsForFullWidthChar, WrappingIndent.Same, 'normal', false, lineText, null, null, useTwoCellFullwidthCharacters)?.wrappedTextIndentLength;
  _checkJson({
  'wideNatural': wrappedIndentWith(text, 6, 3, false),
  'wideTwoCells': wrappedIndentWith(text, 6, 3, true),
  'narrowNatural': wrappedIndentWith(text, 5, 1, false),
  'narrowTwoCells': wrappedIndentWith(text, 5, 1, true),
  }, {
  'wideNatural': 0,
  'wideTwoCells': 4,
  'narrowNatural': 4,
  'narrowTwoCells': 0,
  });
}

/// 1:1: 'test('MonospaceLineBreaksComputer - two-cell width uses shared full-width classification')'.
void test_MonospaceLineBreaksComputer_two_cell_width_uses_shared_full_width_classification() {
  currentCase = 'MonospaceLineBreaksComputer - two-cell width uses shared full-width classification';
  final dynamic factory = MonospaceLineBreaksComputerFactory('(', '\t)');
  final dynamic wrapWith = (text, useTwoCellFullwidthCharacters) => toAnnotatedText(text, getLineBreakData(factory, 4, 5, 3, WrappingIndent.None, 'normal', false, text, null, null, useTwoCellFullwidthCharacters));
  final dynamic fullwidthAscii = _repeat('\uFF21', 4);
  final dynamic vaiSyllables = _repeat('\uA500', 4);
  _checkJson({
  'fullwidthAsciiNatural': wrapWith(fullwidthAscii, false),
  'fullwidthAsciiTwoCells': wrapWith(fullwidthAscii, true),
  'vaiNatural': wrapWith(vaiSyllables, false),
  'vaiTwoCells': wrapWith(vaiSyllables, true),
  }, {
  'fullwidthAsciiNatural': '\uFF21|\uFF21|\uFF21|\uFF21',
  'fullwidthAsciiTwoCells': '\uFF21\uFF21|\uFF21\uFF21',
  'vaiNatural': '\uA500|\uA500|\uA500|\uA500',
  'vaiTwoCells': '\uA500\uA500|\uA500\uA500',
  });
}

/// 1:1: 'test('MonospaceLineBreaksComputer - two-cell width preserves natural control-character metrics')'.
void test_MonospaceLineBreaksComputer_two_cell_width_preserves_natural_control_character_metrics() {
  currentCase = 'MonospaceLineBreaksComputer - two-cell width preserves natural control-character metrics';
  final dynamic factory = MonospaceLineBreaksComputerFactory('(', '\t)');
  final dynamic wrapWith = (text, useTwoCellFullwidthCharacters) => toAnnotatedText(text, getLineBreakData(factory, 4, 4, 3, WrappingIndent.None, 'normal', false, text, null, null, useTwoCellFullwidthCharacters));
  final dynamic controlCharacters = '\u0001\u0001';
  final dynamic controlCharacterWithTab = '\u0001\t';
  _checkJson({
  'controlNatural': wrapWith(controlCharacters, false),
  'controlTwoCells': wrapWith(controlCharacters, true),
  'controlWithTabNaturalColumns': getLineBreakData(factory, 4, 3, 3, WrappingIndent.None, 'normal', false, controlCharacterWithTab, null, null, false)?.breakOffsetsVisibleColumn,
  'controlWithTabTwoCellsColumns': getLineBreakData(factory, 4, 3, 3, WrappingIndent.None, 'normal', false, controlCharacterWithTab, null, null, true)?.breakOffsetsVisibleColumn,
  }, {
  'controlNatural': '\u0001|\u0001',
  'controlTwoCells': '\u0001|\u0001',
  'controlWithTabNaturalColumns': [3, 4],
  'controlWithTabTwoCellsColumns': [3, 4],
  });
}

/// 1:1: 'test('MonospaceLineBreaksComputer - two-cell width treats combining marks independently')'.
void test_MonospaceLineBreaksComputer_two_cell_width_treats_combining_marks_independently() {
  currentCase = 'MonospaceLineBreaksComputer - two-cell width treats combining marks independently';
  final dynamic factory = MonospaceLineBreaksComputerFactory('(', '\t)');
  final dynamic wrapWith = (text, useTwoCellFullwidthCharacters) => toAnnotatedText(text, getLineBreakData(factory, 4, 4, 3, WrappingIndent.None, 'normal', false, text, null, null, useTwoCellFullwidthCharacters));
  final dynamic combinedCharacter = '\u3042\u0301aa';
  _checkJson({
  'combinedNatural': wrapWith(combinedCharacter, false),
  'combinedTwoCells': wrapWith(combinedCharacter, true),
  }, {
  'combinedNatural': '\u3042|\u0301aa',
  'combinedTwoCells': '\u3042|\u0301aa',
  });
}

/// 1:1: 'test('MonospaceLineBreaksComputer - two-cell width supports incremental line breaks')'.
void test_MonospaceLineBreaksComputer_two_cell_width_supports_incremental_line_breaks() {
  currentCase = 'MonospaceLineBreaksComputer - two-cell width supports incremental line breaks';
  final dynamic factory = MonospaceLineBreaksComputerFactory(_breakBefore, _breakAfter);
  // A font that lies about its full-width ratio: each ideograph still occupies exactly two cells.
  assertIncrementalLineBreaks(
  factory, 'ああああああ', 4,
  5, 'ああ|ああ|ああ',
  7, 'あああ|あああ',
  WrappingIndent.None,
  3,
  true
  );
  assertIncrementalLineBreaks(
  factory, '    ああああ', 4,
  8, '    ああ|ああ',
  10, '    あああ|あ',
  WrappingIndent.Same,
  3,
  true
  );
  assertIncrementalLineBreaks(
  factory, '你好 **hello** **hello** **hello-world** hey there', 4,
  15, '你好 **hello** |**hello** |**hello-world**| hey there',
  1, '你|好| |*|*|h|e|l|l|o|*|*| |*|*|h|e|l|l|o|*|*| |*|*|h|e|l|l|o|-|w|o|r|l|d|*|*| |h|e|y| |t|h|e|r|e|!',
  WrappingIndent.Same,
  1.6605405405405405,
  true
  );
}

/// 1:1: 'test('MonospaceLineBreaksComputer - WrappingIndent.Same')'.
void test_MonospaceLineBreaksComputer_WrappingIndent_Same() {
  currentCase = 'MonospaceLineBreaksComputer - WrappingIndent.Same';
  final dynamic factory = MonospaceLineBreaksComputerFactory('', '\t ');
  assertLineBreaks(factory, 4, 38, ' *123456789012345678901234567890123456|7890', WrappingIndent.Same);
}

/// 1:1: 'test('issue #16332: Scroll bar overlaying on top of text')'.
void test_issue_16332_Scroll_bar_overlaying_on_top_of_text() {
  currentCase = 'issue #16332: Scroll bar overlaying on top of text';
  final dynamic factory = MonospaceLineBreaksComputerFactory('', '\t ');
  assertLineBreaks(factory, 4, 24, 'a/ very/long/line/of/tex|t/that/expands/beyon|d/your/typical/line/|of/code/', WrappingIndent.Indent);
}

/// 1:1: 'test('issue #35162: wrappingIndent not consistently working')'.
void test_issue_35162_wrappingIndent_not_consistently_working() {
  currentCase = 'issue #35162: wrappingIndent not consistently working';
  final dynamic factory = MonospaceLineBreaksComputerFactory('', '\t ');
  final dynamic mapper = assertLineBreaks(factory, 4, 24, '                t h i s |i s |a l |o n |g l |i n |e', WrappingIndent.Indent);
  _check(mapper.wrappedTextIndentLength, '                    '.length);
}

/// 1:1: 'test('issue #75494: surrogate pairs')'.
void test_issue_75494_surrogate_pairs() {
  currentCase = 'issue #75494: surrogate pairs';
  final dynamic factory = MonospaceLineBreaksComputerFactory('\t', ' ');
  assertLineBreaks(factory, 4, 49, '🐇👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼|🐇👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼🐇👬🌖🌞🏇🍼|🐇👬', WrappingIndent.Same);
}

/// 1:1: 'test('issue #75494: surrogate pairs overrun 1')'.
void test_issue_75494_surrogate_pairs_overrun_1() {
  currentCase = 'issue #75494: surrogate pairs overrun 1';
  final dynamic factory = MonospaceLineBreaksComputerFactory(_breakBefore, _breakAfter);
  assertLineBreaks(factory, 4, 4, '🐇👬|&|🌞🌖', WrappingIndent.Same);
}

/// 1:1: 'test('issue #75494: surrogate pairs overrun 2')'.
void test_issue_75494_surrogate_pairs_overrun_2() {
  currentCase = 'issue #75494: surrogate pairs overrun 2';
  final dynamic factory = MonospaceLineBreaksComputerFactory(_breakBefore, _breakAfter);
  assertLineBreaks(factory, 4, 17, 'factory, |"xtxtfunc|(x"🌞🏇🍼🌞🏇🍼🐇|&👬🌖🌞👬🌖🌞🏇🍼|🐇👬x"', WrappingIndent.Same);
}

/// 1:1: 'test('MonospaceLineBreaksComputer - WrappingIndent.DeepIndent')'.
void test_MonospaceLineBreaksComputer_WrappingIndent_DeepIndent() {
  currentCase = 'MonospaceLineBreaksComputer - WrappingIndent.DeepIndent';
  final dynamic factory = MonospaceLineBreaksComputerFactory('', '\t ');
  final dynamic mapper = assertLineBreaks(factory, 4, 26, '        W e A r e T e s t |i n g D e |e p I n d |e n t a t |i o n', WrappingIndent.DeepIndent);
  _check(mapper.wrappedTextIndentLength, '                '.length);
}

/// 1:1: 'test('issue #33366: Word wrap algorithm behaves differently around punctuation')'.
void test_issue_33366_Word_wrap_algorithm_behaves_differently_around_punctuation() {
  currentCase = 'issue #33366: Word wrap algorithm behaves differently around punctuation';
  final dynamic factory = MonospaceLineBreaksComputerFactory(_breakBefore, _breakAfter);
  assertLineBreaks(factory, 4, 23, 'this is a line of |text, text that sits |on a line', WrappingIndent.Same);
}

/// 1:1: 'test('issue #152773: Word wrap algorithm behaves differently with bracket followed by comma')'.
void test_issue_152773_Word_wrap_algorithm_behaves_differently_with_bracket_followed_by_comma() {
  currentCase = 'issue #152773: Word wrap algorithm behaves differently with bracket followed by comma';
  final dynamic factory = MonospaceLineBreaksComputerFactory(_breakBefore, _breakAfter);
  assertLineBreaks(factory, 4, 24, 'this is a line of |(text), text that sits |on a line', WrappingIndent.Same);
}

/// 1:1: 'test('Word break work well with Chinese/Japanese/Korean (CJK) text when setting normal')'.
void test_Word_break_work_well_with_Chinese_Japanese_Korean_CJK_text_when_setting_normal() {
  currentCase = 'Word break work well with Chinese/Japanese/Korean (CJK) text when setting normal';
  final dynamic factory = MonospaceLineBreaksComputerFactory(_breakBefore, _breakAfter);
  assertLineBreaks(factory, 4, 5, '你好|1111', WrappingIndent.Same, 'normal');
}

/// 1:1: 'test('Word break work well with Chinese/Japanese/Korean (CJK) text when setting keepAll')'.
void test_Word_break_work_well_with_Chinese_Japanese_Korean_CJK_text_when_setting_keepAll() {
  currentCase = 'Word break work well with Chinese/Japanese/Korean (CJK) text when setting keepAll';
  final dynamic factory = MonospaceLineBreaksComputerFactory(_breakBefore, _breakAfter);
  assertLineBreaks(factory, 4, 8, '你好1111', WrappingIndent.Same, 'keepAll');
}

/// 1:1: 'test('issue #258022: wrapOnEscapedLineFeeds: should work correctly after editor resize')'.
void test_issue_258022_wrapOnEscapedLineFeeds_should_work_correctly_after_editor_resize() {
  currentCase = 'issue #258022: wrapOnEscapedLineFeeds: should work correctly after editor resize';
  final dynamic factory = MonospaceLineBreaksComputerFactory(_breakBefore, _breakAfter);
  // Test text with escaped line feeds - simulates a JSON string with \n
  // The \n should trigger a soft wrap when wrapOnEscapedLineFeeds is enabled
  final dynamic text = '"Short text with\\nescaped newline and an escaped\\\\nbackslash"';
  // First, compute line breaks with wrapOnEscapedLineFeeds enabled at initial width
  final dynamic initialBreakData = getLineBreakData(factory, 4, 30, 2, WrappingIndent.None, 'normal', true, text, null);
  final dynamic initialAnnotatedText = toAnnotatedText(text, initialBreakData);
  // Verify the escaped \n triggers a wrap in the initial case
  _checkOk(initialAnnotatedText.contains('with\\n'));
  // Now simulate editor resize by computing line breaks with different width using previous data
  // This triggers createLineBreaksFromPreviousLineBreaks which has the bug
  final dynamic resizedBreakData = getLineBreakData(factory, 4, 35, 2, WrappingIndent.None, 'normal', true, text, initialBreakData);
  final dynamic resizedAnnotatedText = toAnnotatedText(text, resizedBreakData);
  // Compute fresh line breaks at the new width (without using previous data)
  // This uses createLineBreaks which correctly handles wrapOnEscapedLineFeeds
  final dynamic freshBreakData = getLineBreakData(factory, 4, 35, 2, WrappingIndent.None, 'normal', true, text, null);
  final dynamic freshAnnotatedText = toAnnotatedText(text, freshBreakData);
  // Fresh computation should still wrap at escaped line feeds
  _checkOk(freshAnnotatedText.contains('with\\n'));
  // BUG DEMONSTRATION: Incremental computation after resize doesn't handle escaped line feeds
  // The two results should be identical, but they're not due to the bug
  _check(resizedAnnotatedText, freshAnnotatedText);
}

void runAll() {
  test_MonospaceLineBreaksComputer();
  test_accounts_for_fixed_injected_text_width_when_wrapping();
  test_treats_multi_character_fixed_width_injected_text_as_an_atomic_span();
  test_wraps_after_an_escaped_line_feed_followed_by_fixed_width_injected_text();
  test_treats_adjacent_fixed_width_injected_texts_as_separate_atomic_spans();
  test_keeps_fixed_width_injected_text_wider_than_the_wrap_column_atomic();
  test_wraps_before_a_tab_that_no_longer_fits_after_fixed_width_injected_text();
  test_expands_a_tab_following_fixed_width_injected_text_from_the_character_column();
  test_reserves_width_for_a_spacing_only_injection_at_the_beginning_of_a_line();
  test_does_not_create_empty_lines_for_oversized_spacing_only_injected_text();
  test_lets_a_spacing_only_injection_in_the_middle_of_a_line_inherit_surrounding_break_opportunities();
  test_ignores_a_spacing_only_injection_at_the_end_of_a_line();
  test_expands_a_tab_following_a_spacing_only_injection_from_the_character_column();
  test_does_not_use_fixed_width_injected_whitespace_as_continuation_indentation();
  test_MonospaceLineBreaksComputer_incremental_1();
  test_issue_95686_CRITICAL_loop_forever_on_the_monospaceLineBreaksComputer();
  test_issue_110392_Occasional_crash_when_resize_with_panel_on_the_right();
  test_MonospaceLineBreaksComputer_CJK_and_Kinsoku_Shori();
  test_MonospaceLineBreaksComputer_two_cell_full_width_character_width();
  test_MonospaceLineBreaksComputer_two_cell_width_determines_whether_continuation_indentation_fits();
  test_MonospaceLineBreaksComputer_two_cell_width_uses_shared_full_width_classification();
  test_MonospaceLineBreaksComputer_two_cell_width_preserves_natural_control_character_metrics();
  test_MonospaceLineBreaksComputer_two_cell_width_treats_combining_marks_independently();
  test_MonospaceLineBreaksComputer_two_cell_width_supports_incremental_line_breaks();
  test_MonospaceLineBreaksComputer_WrappingIndent_Same();
  test_issue_16332_Scroll_bar_overlaying_on_top_of_text();
  test_issue_35162_wrappingIndent_not_consistently_working();
  test_issue_75494_surrogate_pairs();
  test_issue_75494_surrogate_pairs_overrun_1();
  test_issue_75494_surrogate_pairs_overrun_2();
  test_MonospaceLineBreaksComputer_WrappingIndent_DeepIndent();
  test_issue_33366_Word_wrap_algorithm_behaves_differently_around_punctuation();
  test_issue_152773_Word_wrap_algorithm_behaves_differently_with_bracket_followed_by_comma();
  test_Word_break_work_well_with_Chinese_Japanese_Korean_CJK_text_when_setting_normal();
  test_Word_break_work_well_with_Chinese_Japanese_Korean_CJK_text_when_setting_keepAll();
  test_issue_258022_wrapOnEscapedLineFeeds_should_work_correctly_after_editor_resize();
}
