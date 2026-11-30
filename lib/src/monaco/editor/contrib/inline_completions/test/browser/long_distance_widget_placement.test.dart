// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/inlineCompletions/test/browser/
// longDistanceWidgetPlacement.test.ts @bfbf12b (298 lines).
// Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../../common/core/2d/size.dart' show Size2D;
import '../../../../common/core/ranges/line_range.dart' show LineRange;
import '../../../inlineCompletions/browser/view/inlineEdits/inlineEditsViews/longDistanceHint/long_distnace_widget_placement.dart'
    show
        ContinuousLineSizes,
        WidgetLayoutConstants,
        WidgetPlacementContext;

ContinuousLineSizes _info(int startLine, List<Size2D> sizes, [int top = 0]) =>
    ContinuousLineSizes(LineRange.ofLength(startLine, sizes.length), top, sizes);

final WidgetLayoutConstants _defaults = WidgetLayoutConstants(
  previewEditorMargin: 5,
  widgetPadding: 2,
  widgetBorder: 1,
  lowerBarHeight: 10,
  minWidgetWidth: 50,
);

void _eq(Object? actual, Object? expected, String reason) {
  if (actual.toString() != expected.toString()) {
    throw StateError('$reason: $actual != $expected');
  }
}

WidgetPlacementContext _ctx(List<Size2D> sizes,
        [int start = 1, int top = 0, int Function(int)? padding]) =>
    WidgetPlacementContext(
      _info(start, sizes, top),
      500,
      padding ?? ((int lineNumber) => 0),
    );

void runAll() {
  {
    final WidgetPlacementContext c = _ctx(<Size2D>[
      Size2D(100, 20),
      Size2D(150, 20),
      Size2D(80, 20),
    ]);
    _eq(c.availableSpaceSizes.length, 3, 'available count');
    _eq(c.availableSpaceSizes[0].width, 400, 'available 0');
    _eq(c.availableSpaceSizes[1].width, 350, 'available 1');
    _eq(c.availableSpaceSizes[2].width, 420, 'available 2');
  }
  {
    final WidgetPlacementContext c = _ctx(<Size2D>[
      Size2D(100, 20),
      Size2D(150, 20),
    ], 1, 0, (int lineNumber) => lineNumber * 10);
    _eq(c.availableSpaceSizes[0].width, 390, 'padding 0');
    _eq(c.availableSpaceSizes[1].width, 330, 'padding 1');
  }
  {
    final WidgetPlacementContext c = _ctx(<Size2D>[Size2D(600, 20)]);
    _eq(c.availableSpaceSizes[0].width, 0, 'never negative');
  }
  {
    final WidgetPlacementContext c = _ctx(<Size2D>[
      Size2D(100, 25),
      Size2D(100, 30),
      Size2D(100, 20),
    ]);
    _eq(c.availableSpaceSizes[0].height, 25, 'height 0');
    _eq(c.availableSpaceSizes[1].height, 30, 'height 1');
    _eq(c.availableSpaceSizes[2].height, 20, 'height 2');
  }
  {
    final WidgetPlacementContext c = _ctx(<Size2D>[
      Size2D(100, 20),
      Size2D(100, 30),
      Size2D(100, 25),
    ]);
    _eq(c.availableSpaceHeightPrefixSums, <num>[0, 20, 50, 75], 'prefix sums');
    _eq(c.availableSpaceHeightPrefixSums[0], 0, 'prefix start');
    _eq(c.availableSpaceHeightPrefixSums.length, 4, 'prefix length');
  }
  {
    final WidgetPlacementContext c = _ctx(<Size2D>[
      Size2D(100, 20),
      Size2D(100, 10),
    ]);
    _eq(c.availableSpaceHeightPrefixSums.length, 3, 'prefix length 2');
  }
  {
    final WidgetPlacementContext c = _ctx(<Size2D>[
      Size2D(100, 20),
      Size2D(150, 30),
    ]);
    _eq(c.availableSpaceSizesTransposed[0].width, 20, 'transpose width 0');
    _eq(c.availableSpaceSizesTransposed[0].height, 400, 'transpose height 0');
    _eq(c.availableSpaceSizesTransposed[1].width, 30, 'transpose width 1');
    _eq(c.availableSpaceSizesTransposed[1].height, 350, 'transpose height 1');
  }
  {
    final WidgetPlacementContext c = _ctx(<Size2D>[
      Size2D(100, 20),
      Size2D(100, 20),
    ], 1, 100);
    final Object outline = c.getWidgetVerticalOutline(1, 50, _defaults);
    _eq((outline as dynamic).start, 92, 'outline start 1');
    _eq((outline as dynamic).endExclusive, 168, 'outline end 1');
  }
  {
    final WidgetPlacementContext c = _ctx(<Size2D>[
      Size2D(100, 20),
      Size2D(100, 25),
    ], 1, 100);
    final Object outline = c.getWidgetVerticalOutline(2, 50, _defaults);
    _eq((outline as dynamic).start, 112, 'outline start 2');
    _eq((outline as dynamic).endExclusive, 188, 'outline end 2');
  }
  {
    final WidgetPlacementContext c = _ctx(<Size2D>[Size2D(100, 20)]);
    final WidgetLayoutConstants zero = WidgetLayoutConstants(
      previewEditorMargin: 0,
      widgetPadding: 0,
      widgetBorder: 0,
      lowerBarHeight: 0,
      minWidgetWidth: 50,
    );
    final Object outline = c.getWidgetVerticalOutline(1, 50, zero);
    _eq((outline as dynamic).start, 0, 'zero outline start');
    _eq((outline as dynamic).endExclusive, 50, 'zero outline end');
  }
  {
    final WidgetPlacementContext c = _ctx(<Size2D>[
      Size2D(460, 20),
      Size2D(470, 20),
      Size2D(480, 20),
    ]);
    _eq(c.tryFindWidgetOutline(2, 15, 500, _defaults), null, 'no space');
  }
  {
    final WidgetPlacementContext c = _ctx(<Size2D>[
      Size2D(100, 20),
      Size2D(100, 20),
      Size2D(100, 20),
    ]);
    final Object? result = c.tryFindWidgetOutline(2, 15, 500, _defaults);
    if (result == null) throw StateError('expected outline on target line');
    if (((result as dynamic).horizontalWidgetRange.endExclusive -
            (result as dynamic).horizontalWidgetRange.start) <
        _defaults.minWidgetWidth) {
      throw StateError('outline too narrow');
    }
    _eq((result as dynamic).horizontalWidgetRange.endExclusive, 500,
        'range ends at content right');
  }
  {
    final WidgetPlacementContext c = _ctx(<Size2D>[
      Size2D(100, 20),
      Size2D(460, 20),
      Size2D(460, 20),
      Size2D(100, 20),
      Size2D(100, 20),
      Size2D(100, 20),
      Size2D(100, 20),
    ]);
    if (c.tryFindWidgetOutline(3, 15, 500, _defaults) == null) {
      throw StateError('expected outward search to find a line');
    }
  }
  {
    final WidgetPlacementContext c = _ctx(<Size2D>[
      Size2D(100, 20),
      Size2D(100, 20),
      Size2D(100, 20),
      Size2D(100, 20),
      Size2D(500, 9999),
      Size2D(100, 20),
      Size2D(100, 20),
      Size2D(100, 20),
      Size2D(100, 20),
    ]);
    for (int target = 0; target <= 4; target++) {
      final Object? r = c.tryFindWidgetOutline(target, 15, 500, _defaults);
      if (r == null || (r as dynamic).verticalWidgetRange.endExclusive >= 9999) {
        throw StateError('prefers closer line, target $target');
      }
    }
    for (int target = 5; target <= 10; target++) {
      final Object? r = c.tryFindWidgetOutline(target, 15, 500, _defaults);
      if (r == null || (r as dynamic).verticalWidgetRange.start <= 9999) {
        throw StateError('handles outside range, target $target');
      }
    }
  }
  {
    final WidgetPlacementContext c = _ctx(<Size2D>[Size2D(100, 20)], 5, 50);
    _eq(c.availableSpaceSizes.length, 1, 'single line count');
    _eq(c.availableSpaceHeightPrefixSums, <num>[0, 20], 'single line prefix');
  }
  {
    final WidgetPlacementContext c =
        _ctx(<Size2D>[Size2D(0, 20), Size2D(0, 20)]);
    _eq(c.availableSpaceSizes[0].width, 500, 'empty line 0');
    _eq(c.availableSpaceSizes[1].width, 500, 'empty line 1');
  }
  {
    final WidgetPlacementContext c = _ctx(<Size2D>[
      Size2D(100, 10),
      Size2D(100, 30),
      Size2D(100, 20),
    ], 1, 100);
    _eq(c.availableSpaceHeightPrefixSums, <num>[0, 10, 40, 60],
        'varying heights');
  }
  {
    final WidgetPlacementContext c =
        _ctx(<Size2D>[Size2D(100, 20)], 10000);
    c.getWidgetVerticalOutline(10000, 50, _defaults);
  }
}
