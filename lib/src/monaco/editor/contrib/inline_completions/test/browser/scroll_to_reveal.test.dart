// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/inline_completions/test/browser/
// scrollToReveal.test.ts
// Runtime truth: tool/ts2dart/_batch633_truth.cjs
// `scrollToReveal` is inlined 1:1 from the pending source file
// inlineEditsViews/long_distance_hint/inlineEditsLongDistanceHint.ts.
// ---------------------------------------------------------------------------

import '../../../../common/core/ranges/offset_range.dart' show OffsetRange;

/// 1:1: `scrollToReveal` (inlineEditsLongDistanceHint.ts).
({int newScrollPosition}) scrollToReveal(
  int currentScrollPosition,
  int windowWidth,
  OffsetRange contentRangeToReveal,
) {
  final OffsetRange visibleRange =
      OffsetRange(currentScrollPosition, currentScrollPosition + windowWidth);
  if (visibleRange.containsRange(contentRangeToReveal)) {
    return (newScrollPosition: currentScrollPosition);
  }
  if (contentRangeToReveal.length > windowWidth) {
    return (newScrollPosition: contentRangeToReveal.start);
  }
  if (contentRangeToReveal.endExclusive > visibleRange.endExclusive) {
    return (newScrollPosition: contentRangeToReveal.endExclusive - windowWidth);
  }
  if (contentRangeToReveal.start < visibleRange.start) {
    return (newScrollPosition: contentRangeToReveal.start);
  }
  return (newScrollPosition: currentScrollPosition);
}

void _check(int scroll, int width, int start, int endExclusive, int expected) {
  final int actual = scrollToReveal(
    scroll,
    width,
    OffsetRange(start, endExclusive),
  ).newScrollPosition;
  assert(actual == expected,
      'scrollToReveal($scroll, $width, [$start, $endExclusive)): '
      'expected $expected, got $actual');
}

void testShouldNotScrollWhenContentIsAlreadyVisible() =>
    _check(10, 40, 20, 30, 10);
void testShouldNotScrollWhenContentExactlyFits() =>
    _check(10, 40, 10, 50, 10);
void testShouldScrollLeftWhenContentStartsBefore() =>
    _check(20, 40, 5, 15, 5);
void testShouldScrollRightWhenContentEndsAfter() =>
    _check(10, 40, 50, 80, 40);
void testShouldShowStartWhenContentLargerThanWindow() =>
    _check(10, 40, 20, 100, 20);
void testZeroWidthContent() => _check(10, 40, 25, 25, 10);
void testZeroWindowWidth() => _check(10, 0, 20, 30, 20);
void testLeftEdge() => _check(10, 40, 10, 20, 10);
void testRightEdge() => _check(10, 40, 40, 50, 10);
void testExtendsBeyondRight() => _check(10, 40, 40, 60, 20);
void testExtendsBeyondLeft() => _check(20, 40, 5, 25, 5);
void testOverlapsBothBoundaries() => _check(20, 40, 5, 70, 5);
void testNegativeScroll() => _check(-10, 40, 35, 45, 5);
void testLargeNumbers() => _check(1000000, 500, 1000600, 1000700, 1000200);
void testSpansWindowStartsBefore() => _check(20, 40, 5, 55, 5);
void testSingleCharacter() => _check(10, 40, 100, 101, 61);
void testBarelyOutsideLeft() => _check(10, 40, 9, 19, 9);
void testBarelyOutsideRight() => _check(10, 40, 45, 51, 11);
void testMinimumWindow() => _check(50, 1, 100, 105, 100);
void testPartiallyVisibleRight() => _check(20, 40, 45, 65, 25);

void runAll() {
  testShouldNotScrollWhenContentIsAlreadyVisible();
  testShouldNotScrollWhenContentExactlyFits();
  testShouldScrollLeftWhenContentStartsBefore();
  testShouldScrollRightWhenContentEndsAfter();
  testShouldShowStartWhenContentLargerThanWindow();
  testZeroWidthContent();
  testZeroWindowWidth();
  testLeftEdge();
  testRightEdge();
  testExtendsBeyondRight();
  testExtendsBeyondLeft();
  testOverlapsBothBoundaries();
  testNegativeScroll();
  testLargeNumbers();
  testSpansWindowStartsBefore();
  testSingleCharacter();
  testBarelyOutsideLeft();
  testBarelyOutsideRight();
  testMinimumWindow();
  testPartiallyVisibleRight();
}
