// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/browser/widget/
//   compressedVirtualizedScrollLayout.test.ts  (pure-layout cases only)
// @bfbf12b
// Translated 1:1. Do not refactor.
//
// Adaptations: the REAL ported compressedVirtualizedScrollLayout.dart is used.
//   The 4 pure-function cases are translated; the 11 CompressedVirtualizedScrollView
//   DOM cases are skipped (heavy DOM/observable setup).
// ---------------------------------------------------------------------------

import '../../../browser/widget/multi_diff_editor/compressed_virtualized_scroll_layout.dart'
    show
        ICompressedVirtualizedScrollLayout,
        ICompressedVirtualizedScrollLayoutInput,
        ILogicalPosition,
        asLayoutRevision,
        computeCompressedVirtualizedScrollLayout,
        createAnchoredSizeEditBatch,
        mapLogicalPosition;

/// Deterministic LCG (1:1 with the truth harness), used by the 2000-iteration
/// property case so both sides generate the same pseudo-random inputs.
class Lcg {
  Lcg(this._seed);
  int _seed;
  int next() {
    _seed = ((_seed * 1664525) + 1013904223) & 0xFFFFFFFF;
    return _seed;
  }

  int nextIntRange(int start, int endExclusive) =>
      start + next() % (endExclusive - start);
}

/// 1:1: 'describes mixed-height content in complete and rendered coordinates'.
Map<String, Object?> describesMixedHeight() {
  final ICompressedVirtualizedScrollLayout layout =
      computeCompressedVirtualizedScrollLayout(
    const ICompressedVirtualizedScrollLayoutInput(
      scrollTop: 500,
      viewportHeight: 400,
      itemGap: 10,
      itemHeights: <int>[200, 900, 300],
    ),
  );
  return <String, Object?>{
    'scrollTop': layout.scrollTop,
    'scrollHeight': layout.scrollHeight,
    'renderedHeight': layout.renderedHeight,
    'renderedScrollTop': layout.renderedViewport.start,
    'hiddenContentHeightAboveViewport': layout.hiddenContentHeightAboveViewport,
    'items': layout.items
        .map((dynamic item) => <String, Object?>{
              'content': item.contentRange.toString(),
              'rendered': item.renderedRange.toString(),
              'maxScrollOffset': item.maxScrollOffset,
              'scrollOffset': item.scrollOffset,
              'visibility': item.visibility,
            })
        .toList(),
  };
}

/// 1:1: 'conserves vertical displacement' (2000 pseudo-random iterations).
/// Returns the list of failures (expected empty).
List<Object?> conservesVerticalDisplacement() {
  final Lcg random = Lcg(873245);
  final List<Object?> failures = <Object?>[];
  for (int caseIndex = 0; caseIndex < 2000; caseIndex++) {
    final int viewportHeight = random.nextIntRange(1, 1000);
    final int itemGap = random.nextIntRange(0, 41);
    final List<int> itemHeights = List<int>.generate(
      random.nextIntRange(0, 31),
      (_) => random.nextIntRange(0, 2501),
    );
    final ICompressedVirtualizedScrollLayout initial =
        computeCompressedVirtualizedScrollLayout(
      ICompressedVirtualizedScrollLayoutInput(
        scrollTop: random.nextIntRange(0, 50001),
        viewportHeight: viewportHeight,
        itemGap: itemGap,
        itemHeights: itemHeights,
      ),
    );
    final ICompressedVirtualizedScrollLayout next =
        computeCompressedVirtualizedScrollLayout(
      ICompressedVirtualizedScrollLayoutInput(
        scrollTop: initial.scrollTop + random.nextIntRange(-2000, 2001),
        viewportHeight: viewportHeight,
        itemGap: itemGap,
        itemHeights: itemHeights,
      ),
    );
    final int scrollDelta = next.scrollTop - initial.scrollTop;
    final int renderedDelta =
        next.renderedViewport.start - initial.renderedViewport.start;
    final int hiddenDelta =
        next.hiddenContentHeightAboveViewport - initial.hiddenContentHeightAboveViewport;
    final int residual = scrollDelta - renderedDelta - hiddenDelta;
    final bool invalidItem = next.items.any((dynamic item) =>
        item.scrollOffset < 0 ||
        item.scrollOffset > item.maxScrollOffset ||
        item.maxScrollOffset !=
            (item.contentRange.length - item.renderedRange.length > 0
                ? item.contentRange.length - item.renderedRange.length
                : 0));
    if (residual.abs() > 0 || invalidItem) {
      failures.add('case $caseIndex: residual=$residual, invalidItem=$invalidItem');
      if (failures.length == 10) break;
    }
  }
  return failures;
}

/// 1:1: 'keeps transient scroll slack outside logical item ranges'.
Map<String, Object?> keepsTransientSlack() {
  final ICompressedVirtualizedScrollLayout layout =
      computeCompressedVirtualizedScrollLayout(
    ICompressedVirtualizedScrollLayoutInput(
      revision: asLayoutRevision(7),
      scrollTop: 0,
      viewportHeight: 400,
      itemGap: 10,
      itemHeights: <int>[200, 300],
      leadingScrollSlack: 100,
      trailingScrollSlack: 150,
    ),
  );
  return <String, Object?>{
    'revision': layout.revision,
    'logicalScrollHeight': layout.logicalScrollHeight,
    'scrollHeight': layout.scrollHeight,
    'renderedHeight': layout.renderedHeight,
    'contentViewport': layout.contentViewport.toString(),
    'itemRanges': layout.items
        .map((dynamic item) => item.contentRange.toString())
        .toList(),
    'renderedRanges': layout.items
        .map((dynamic item) => item.renderedRange.toString())
        .toList(),
  };
}

/// 1:1: 'maps a revisioned viewport anchor through simultaneous size edits'.
Map<String, Object?> mapsRevisionedAnchor() {
  final dynamic edit = createAnchoredSizeEditBatch(
    asLayoutRevision(3),
    asLayoutRevision(4),
    <int>[200, 900, 300],
    <int>[300, 40, 500],
    10,
    10,
    750,
  );
  return <String, Object?>{
    'edits': (edit.edits as List<dynamic>)
        .map((dynamic e) => <String, Object?>{
              'oldRange': e.oldRange.toString(),
              'newRange': e.newRange.toString(),
            })
        .toList(),
    'anchor': <String, Object?>{
      'revision': edit.anchor.revision,
      'offset': edit.anchor.offset,
    },
    'mappedAnchor': _positionFingerprint(mapLogicalPosition(edit.anchor, edit)),
    'mappedAnchorWithItemEndAffinity':
        _positionFingerprint(mapLogicalPosition(edit.anchor, edit, 'itemEnd')),
    'positionAfterAllItems': _positionFingerprint(
      mapLogicalPosition(
        ILogicalPosition(asLayoutRevision(3), 1420),
        edit,
      ),
    ),
  };
}

Map<String, Object?> _positionFingerprint(dynamic p) => <String, Object?>{
      'revision': p.revision,
      'offset': p.offset,
    };
