// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/common/services/unicodeTextModelHighlighter.test.ts
// @bfbf12b — the single computeUnicodeHighlights (#168068) case preserved.
// createTextModel (testTextModel.ts, heavy) is replaced by a minimal target.
// ---------------------------------------------------------------------------

import '../../../common/core/range.dart' show Range;
import '../../../common/services/unicode_text_model_highlighter.dart'
    show
        IUnicodeCharacterSearcherTarget,
        IUnicodeHighlightsResult,
        UnicodeHighlighterOptions,
        UnicodeTextModelHighlighter;

class _Model implements IUnicodeCharacterSearcherTarget {
  _Model(this.text);
  final String text;
  @override
  int getLineCount() => text.split('\n').length;
  @override
  String getLineContent(int lineNumber) => text.split('\n')[lineNumber - 1];
}

void testComputeHighlights() {
  const String text = '\n\tFor å gi et eksempel\n';
  final UnicodeHighlighterOptions options = UnicodeHighlighterOptions(
    allowedCodePoints: <int>[],
    allowedLocales: <String>[],
    ambiguousCharacters: true,
    invisibleCharacters: true,
    includeComments: false,
    includeStrings: false,
    nonBasicASCII: false,
  );
  final IUnicodeHighlightsResult r =
      UnicodeTextModelHighlighter.computeUnicodeHighlights(_Model(text), options);
  final List<String> ranges = r.ranges
      .map((Range x) =>
          '[${x.startLineNumber},${x.startColumn} -> ${x.endLineNumber},${x.endColumn}]')
      .toList();
  const List<String> expected = <String>[
    '[2,5 -> 2,6]',
    '[2,7 -> 2,8]',
    '[2,10 -> 2,11]',
    '[2,13 -> 2,14]',
  ];
  assert(_listEq(ranges, expected), 'ranges: expected $expected, got $ranges');
  assert(r.ambiguousCharacterCount == 0, 'ambiguous: ${r.ambiguousCharacterCount}');
  assert(r.hasMore == false, 'hasMore: ${r.hasMore}');
  assert(r.invisibleCharacterCount == 4, 'invisible: ${r.invisibleCharacterCount}');
  assert(r.nonBasicAsciiCharacterCount == 0,
      'nonBasicAscii: ${r.nonBasicAsciiCharacterCount}');
}

bool _listEq(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

void runAll() => testComputeHighlights();
