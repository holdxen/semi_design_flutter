// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/common/view_layout/lineDecorations.test.ts
// @bfbf12b — all eight cases preserved.
// ---------------------------------------------------------------------------

import '../../../common/core/range.dart' show Range;
import '../../../common/view_layout/line_decorations.dart'
    show DecorationSegment, LineDecoration, LineDecorationsNormalizer;
import '../../../common/view_model/inline_decorations.dart'
    show InlineDecoration, InlineDecorationType;

const String _text = 'abcabcabcabcabcabcabcabcabcabc';

bool _segmentsEq(List<DecorationSegment> a, List<DecorationSegment> b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i].startOffset != b[i].startOffset ||
        a[i].endOffset != b[i].endOffset ||
        a[i].className != b[i].className ||
        a[i].metadata != b[i].metadata) return false;
  }
  return true;
}

void _assertNormalize(String text, List<LineDecoration> decorations,
    List<DecorationSegment> expected, String msg) {
  final List<DecorationSegment> actual =
      LineDecorationsNormalizer.normalize(text, decorations);
  assert(_segmentsEq(actual, expected), '$msg: expected $expected, got $actual');
}

bool _linesEq(List<LineDecoration> a, List<LineDecoration> b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i].startColumn != b[i].startColumn ||
        a[i].endColumn != b[i].endColumn ||
        a[i].className != b[i].className ||
        a[i].type != b[i].type) return false;
  }
  return true;
}

void _assertFilter(List<InlineDecoration> decorations, int lineNumber,
    int minColumn, int maxColumn, List<LineDecoration> expected, String msg) {
  final List<LineDecoration> actual = LineDecoration.filter(
      decorations, lineNumber, minColumn, maxColumn);
  assert(_linesEq(actual, expected), '$msg: expected $expected, got $actual');
}

/// 1:1: `test('Bug 9827: Overlapping inline decorations...')`
void testBug9827() {
  _assertNormalize(
    _text,
    <LineDecoration>[
      LineDecoration(1, 11, 'c1', InlineDecorationType.Regular),
      LineDecoration(3, 4, 'c2', InlineDecorationType.Regular),
    ],
    <DecorationSegment>[
      DecorationSegment(0, 1, 'c1', 0),
      DecorationSegment(2, 2, 'c2 c1', 0),
      DecorationSegment(3, 9, 'c1', 0),
    ],
    'bug9827',
  );
}

/// 1:1: `test('issue #3462: no whitespace shown at the end...')`
void testIssue3462() {
  _assertNormalize(
    _text,
    <LineDecoration>[
      LineDecoration(15, 21, 'mtkw', InlineDecorationType.Regular),
      LineDecoration(20, 21, 'inline-folded', InlineDecorationType.Regular),
    ],
    <DecorationSegment>[
      DecorationSegment(14, 18, 'mtkw', 0),
      DecorationSegment(19, 19, 'mtkw inline-folded', 0),
    ],
    'issue3462',
  );
}

/// 1:1: `test('issue #3661: Link decoration bleeds...')`
void testIssue3661() {
  _assertFilter(
    <InlineDecoration>[
      InlineDecoration(
          Range(2, 12, 3, 30), 'detected-link', InlineDecorationType.Regular),
    ],
    3,
    12,
    500,
    <LineDecoration>[
      LineDecoration(12, 30, 'detected-link', InlineDecorationType.Regular),
    ],
    'issue3661',
  );
}

/// 1:1: `test('issue #37401: Allow both before and after decorations on empty line')`
void testIssue37401() {
  _assertFilter(
    <InlineDecoration>[
      InlineDecoration(Range(4, 1, 4, 2), 'before', InlineDecorationType.Before),
      InlineDecoration(Range(4, 0, 4, 1), 'after', InlineDecorationType.After),
    ],
    4,
    1,
    500,
    <LineDecoration>[
      LineDecoration(1, 2, 'before', InlineDecorationType.Before),
      LineDecoration(0, 1, 'after', InlineDecorationType.After),
    ],
    'issue37401',
  );
}

/// 1:1: `test('empty width only decorations are kept...')`
void testEmptyWidthOnly() {
  _assertFilter(
    <InlineDecoration>[
      InlineDecoration(
          Range(4, 3, 4, 3), 'spacer', InlineDecorationType.WidthOnly),
      InlineDecoration(
          Range(4, 3, 4, 3), 'regular', InlineDecorationType.Regular),
    ],
    4,
    1,
    500,
    <LineDecoration>[
      LineDecoration(3, 3, 'spacer', InlineDecorationType.WidthOnly),
    ],
    'empty-width-only',
  );
}

/// 1:1: `test('width only decorations come before other decorations...')`
void testWidthOnlyFirst() {
  final List<LineDecoration> decorations = <LineDecoration>[
    LineDecoration(3, 3, 'regular', InlineDecorationType.Regular),
    LineDecoration(3, 3, 'after', InlineDecorationType.After),
    LineDecoration(3, 3, 'spacer', InlineDecorationType.WidthOnly),
    LineDecoration(3, 3, 'before', InlineDecorationType.Before),
  ];
  decorations.sort(LineDecoration.compare);
  final List<String> names = decorations.map((LineDecoration d) => d.className).toList();
  final bool ok = _strEq(names, <String>['spacer', 'before', 'after', 'regular']);
  assert(ok, 'expected [spacer, before, after, regular], got $names');
}

bool _strEq(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// 1:1: `test('width only decorations are not turned into pseudo elements')`
void testWidthOnlyNotPseudo() {
  _assertNormalize(
    'abc',
    <LineDecoration>[
      LineDecoration(2, 2, 'spacer', InlineDecorationType.WidthOnly),
    ],
    <DecorationSegment>[DecorationSegment(1, 0, 'spacer', 0)],
    'width-only-not-pseudo',
  );
}

/// 1:1: `test('ViewLineParts')`
void testViewLineParts() {
  _assertNormalize(
    _text,
    <LineDecoration>[
      LineDecoration(1, 2, 'c1', InlineDecorationType.Regular),
      LineDecoration(3, 4, 'c2', InlineDecorationType.Regular),
    ],
    <DecorationSegment>[
      DecorationSegment(0, 0, 'c1', 0),
      DecorationSegment(2, 2, 'c2', 0),
    ],
    'parts1',
  );
  _assertNormalize(
    _text,
    <LineDecoration>[
      LineDecoration(1, 3, 'c1', InlineDecorationType.Regular),
      LineDecoration(3, 4, 'c2', InlineDecorationType.Regular),
    ],
    <DecorationSegment>[
      DecorationSegment(0, 1, 'c1', 0),
      DecorationSegment(2, 2, 'c2', 0),
    ],
    'parts2',
  );
  _assertNormalize(
    _text,
    <LineDecoration>[
      LineDecoration(1, 4, 'c1', InlineDecorationType.Regular),
      LineDecoration(3, 4, 'c2', InlineDecorationType.Regular),
    ],
    <DecorationSegment>[
      DecorationSegment(0, 1, 'c1', 0),
      DecorationSegment(2, 2, 'c1 c2', 0),
    ],
    'parts3',
  );
  _assertNormalize(
    _text,
    <LineDecoration>[
      LineDecoration(1, 4, 'c1', InlineDecorationType.Regular),
      LineDecoration(1, 4, 'c1*', InlineDecorationType.Regular),
      LineDecoration(3, 4, 'c2', InlineDecorationType.Regular),
    ],
    <DecorationSegment>[
      DecorationSegment(0, 1, 'c1 c1*', 0),
      DecorationSegment(2, 2, 'c1 c1* c2', 0),
    ],
    'parts4',
  );
  _assertNormalize(
    _text,
    <LineDecoration>[
      LineDecoration(1, 4, 'c1', InlineDecorationType.Regular),
      LineDecoration(1, 4, 'c1*', InlineDecorationType.Regular),
      LineDecoration(1, 4, 'c1**', InlineDecorationType.Regular),
      LineDecoration(3, 4, 'c2', InlineDecorationType.Regular),
    ],
    <DecorationSegment>[
      DecorationSegment(0, 1, 'c1 c1* c1**', 0),
      DecorationSegment(2, 2, 'c1 c1* c1** c2', 0),
    ],
    'parts5',
  );
  _assertNormalize(
    _text,
    <LineDecoration>[
      LineDecoration(1, 4, 'c1', InlineDecorationType.Regular),
      LineDecoration(1, 4, 'c1*', InlineDecorationType.Regular),
      LineDecoration(1, 4, 'c1**', InlineDecorationType.Regular),
      LineDecoration(3, 4, 'c2', InlineDecorationType.Regular),
      LineDecoration(3, 4, 'c2*', InlineDecorationType.Regular),
    ],
    <DecorationSegment>[
      DecorationSegment(0, 1, 'c1 c1* c1**', 0),
      DecorationSegment(2, 2, 'c1 c1* c1** c2 c2*', 0),
    ],
    'parts6',
  );
  _assertNormalize(
    _text,
    <LineDecoration>[
      LineDecoration(1, 4, 'c1', InlineDecorationType.Regular),
      LineDecoration(1, 4, 'c1*', InlineDecorationType.Regular),
      LineDecoration(1, 4, 'c1**', InlineDecorationType.Regular),
      LineDecoration(3, 4, 'c2', InlineDecorationType.Regular),
      LineDecoration(3, 5, 'c2*', InlineDecorationType.Regular),
    ],
    <DecorationSegment>[
      DecorationSegment(0, 1, 'c1 c1* c1**', 0),
      DecorationSegment(2, 2, 'c1 c1* c1** c2 c2*', 0),
      DecorationSegment(3, 3, 'c2*', 0),
    ],
    'parts7',
  );
}

void runAll() {
  testBug9827();
  testIssue3462();
  testIssue3661();
  testIssue37401();
  testEmptyWidthOnly();
  testWidthOnlyFirst();
  testWidthOnlyNotPseudo();
  testViewLineParts();
}
