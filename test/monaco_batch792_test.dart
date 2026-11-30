// Replay test for batch792: compressedVirtualizedScrollView.ts.
// Mirrors tool/ts2dart/_batch792_truth.cjs: each case seeds the private state
// of a headless view, calls `update` (the `_update` state machine), and compares
// the journal + final state snapshot against JSON produced from the REAL TS
// source via Object.create(proto) + fake DOM/observable/layout modules.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/browser/widget/multi_diff_editor/compressed_virtualized_scroll_view.dart'
    as sut;
import 'package:semi_design_flutter/src/monaco/editor/browser/widget/multi_diff_editor/compressed_virtualized_scroll_layout.dart'
    as lay;

// ---------------------------------------------------------------------------
// Recorder hooks.
// ---------------------------------------------------------------------------
class _Env {
  final List<Object?> journal = <Object?>[];
  int appliedScrollTop = 0;
}

late _Env _env;

List<Object?> _range(Object? r) =>
    r == null ? <Object?>[] : <Object?>[(r as dynamic).start, (r as dynamic).endExclusive];

Object? _normGeom(sut.ICompressedVirtualizedGeometryEdit? g) {
  if (g == null) return null;
  return <String, Object?>{
    'fromRevision': g.fromRevision,
    'toRevision': g.toRevision,
    'edits': g.edits
        .map((lay.ISizeEdit e) => <Object?>[
              e.oldRange.start, e.oldRange.endExclusive,
              e.newRange.start, e.newRange.endExclusive,
            ])
        .toList(),
    'anchorKind': g.anchorKind,
    'anchorOffset': g.anchorOffset,
    'mappedAnchorOffset': g.mappedAnchorOffset,
    'anchorViewportOffset': g.anchorViewportOffset,
    'desiredScrollTop': g.desiredScrollTop,
    'appliedScrollTop': g.appliedScrollTop,
    'leadingScrollSlack': g.leadingScrollSlack,
    'trailingScrollSlack': g.trailingScrollSlack,
  };
}

Object? _normLayout(lay.ICompressedVirtualizedScrollLayout l) => <String, Object?>{
      'revision': l.revision,
      'scrollTop': l.scrollTop,
      'logicalScrollHeight': l.logicalScrollHeight,
      'scrollHeight': l.scrollHeight,
      'renderedHeight': l.renderedHeight,
      'hiddenContentHeightAboveViewport': l.hiddenContentHeightAboveViewport,
      'renderedViewport': _range(l.renderedViewport),
      'items': l.items
          .map((lay.ICompressedVirtualizedItemLayout it) => <Object?>[
                it.contentRange.start, it.contentRange.endExclusive,
                it.renderedRange.start, it.renderedRange.endExclusive,
                it.maxScrollOffset, it.scrollOffset, it.visibility,
              ])
          .toList(),
    };

void _installHooks() {
  sut.csvScheduleHook = () => _env.journal.add(<Object?>['schedule']);
  sut.csvStyleHook = (String node, String prop, String value) =>
      _env.journal.add(<Object?>['style', '$node.$prop', value]);
  sut.csvScrollDimensionsHook =
      (int w, int h, int sw, int sh, bool immediate) => _env.journal
          .add(<Object?>['setScrollDimensions', w, h, sw, sh, immediate]);
  sut.csvScrollPositionNowHook = (int scrollTop) =>
      _env.journal.add(<Object?>['setScrollPositionNow', scrollTop]);
  sut.csvGetScrollPositionHook = () => _env.appliedScrollTop;
  sut.csvObsSetHook = (String name, Object? value, Object? tx) {
    Object? norm = value;
    if (name == 'lastGeometryEdit') {
      norm = _normGeom(value as sut.ICompressedVirtualizedGeometryEdit?);
    } else if (name == 'layout') {
      norm = _normLayout(value as lay.ICompressedVirtualizedScrollLayout);
    } else if (name == 'scrollDimensions') {
      norm = value;
    }
    final String key = name == 'lastGeometryEdit'
        ? 'geometryEdit'
        : name == 'layout'
            ? 'layout'
            : name;
    _env.journal.add(<Object?>['obsSet', key, norm]);
  };
  sut.csvTransactionHook = (void Function(Object tx) fn) =>
      fn(<String, Object?>{'name': 'tx'});
}

// ---------------------------------------------------------------------------
// Fake item.
// ---------------------------------------------------------------------------
class _Item implements sut.ICompressedVirtualizedScrollItem {
  _Item(this.id);
  final String id;

  @override
  Object get size => throw UnsupportedError('size not read by update');

  @override
  Object get maxScroll => throw UnsupportedError('maxScroll not read by update');

  @override
  void render(Object renderedRange, num scrollOffset, num width,
      Object renderedViewport, sut.ICompressedVirtualizedScrollItemContext context) {
    _env.journal.add(<Object?>[
      'render', id, (renderedRange as dynamic).start, (renderedRange as dynamic).endExclusive,
      scrollOffset, width, (renderedViewport as dynamic).start, (renderedViewport as dynamic).endExclusive,
    ]);
  }

  @override
  void hide() => _env.journal.add(<Object?>['hide', id]);
}

// ---------------------------------------------------------------------------
// Case spec.
// ---------------------------------------------------------------------------
class _Spec {
  _Spec(Map<String, Object?> m)
      : itemCount = (m['itemCount'] as num?)?.toInt() ?? 0,
        call = m['call'] as Map<String, Object?>,
        previousItemHeights = (m['previousItemHeights'] as List<Object?>?)
            ?.map((Object? e) => (e as num))
            .toList(),
        previousItemGap = (m['previousItemGap'] as num?) ?? 0,
        previousItemsSame = m['previousItemsSame'] as bool? ?? true,
        lastScrollTop = (m['lastScrollTop'] as num?) ?? 0,
        lastScrollDirection = m['lastScrollDirection'] as String?,
        leadingScrollSlack = (m['leadingScrollSlack'] as num?) ?? 0,
        trailingScrollSlack = (m['trailingScrollSlack'] as num?) ?? 0,
        revision = (m['revision'] as num?)?.toInt() ?? 0,
        appliedScrollTop = (m['appliedScrollTop'] as num?)?.toInt() ?? 0,
        pendingAnchor = m['pendingAnchor'] as Map<String, Object?>?;

  final int itemCount;
  final Map<String, Object?> call;
  final List<num>? previousItemHeights;
  final num previousItemGap;
  final bool previousItemsSame;
  final num lastScrollTop;
  final String? lastScrollDirection;
  final num leadingScrollSlack;
  final num trailingScrollSlack;
  final int revision;
  final int appliedScrollTop;
  final Map<String, Object?>? pendingAnchor;
}

Map<String, Object?> _runUpdate(_Spec s) {
  _env = _Env()..appliedScrollTop = s.appliedScrollTop;
  _installHooks();

  final sut.CompressedVirtualizedScrollView<_Item> view =
      sut.CompressedVirtualizedScrollView<_Item>.forReplay();
  view.lastScrollTop = s.lastScrollTop;
  view.lastScrollDirection = s.lastScrollDirection;
  view.previousItemHeights = s.previousItemHeights;
  view.previousItemGap = s.previousItemGap;
  view.leadingScrollSlack = s.leadingScrollSlack;
  view.trailingScrollSlack = s.trailingScrollSlack;
  view.revision = s.revision;

  final List<_Item> items = List<_Item>.generate(
      s.itemCount, (int i) => _Item('item$i'));
  view.previousItems =
      s.previousItemsSame ? items : items.reversed.toList(growable: false);
  view.items = items;

  if (s.pendingAnchor != null) {
    final Map<String, Object?> pa = s.pendingAnchor!;
    final int? itemIndex = (pa['itemIndex'] as num?)?.toInt();
    final num? off = (pa['getOffset'] as num?);
    view.pendingAnchor = sut.CsvPendingAnchor(
      position: lay.ILogicalPosition(
        (pa['revision'] as num?)?.toInt() ?? s.revision,
        (pa['offset'] as num).toInt(),
      ),
      viewportOffset: (pa['viewportOffset'] as num),
      item: itemIndex == null ? null : items[itemIndex],
      getItemOffset: off == null ? null : () => off,
    );
  }

  final Map<String, Object?> c = s.call;
  Object? error;
  try {
    view.update(
      items,
      (c['itemHeights'] as List<Object?>).map((Object? e) => (e as num)).toList(),
      (c['itemGap'] as num),
      (c['width'] as num),
      (c['height'] as num),
      (c['scrollWidth'] as num),
      (c['requestedScrollTop'] as num),
      <String, Object?>{'name': 'tx'},
    );
  } catch (e) {
    error = '${e.runtimeType}: $e';
  }

  return <String, Object?>{
    'journal': _env.journal,
    'state': <String, Object?>{
      'revision': view.revision,
      'leadingScrollSlack': view.leadingScrollSlack,
      'trailingScrollSlack': view.trailingScrollSlack,
      'lastScrollTop': view.lastScrollTop,
      'lastScrollDirection': view.lastScrollDirection,
      'previousItemGap': view.previousItemGap,
      'previousItemHeights': view.previousItemHeights,
      'pendingAnchor': view.pendingAnchor != null,
      'geometryEdit': _normGeom(view.lastGeometryEdit.get()),
      'layout': _normLayout(view.layout.get()),
      'scrollDimensions': view.scrollDimensions.get(),
    },
    'error': error,
  };
}

// The case specs must mirror the truth harness exactly.
final Map<String, Map<String, Object?>> _specs = <String, Map<String, Object?>>{
  'initial': <String, Object?>{
    'itemCount': 3,
    'call': <String, Object?>{
      'itemHeights': <Object?>[100, 100, 100], 'itemGap': 10, 'width': 80,
      'height': 100, 'scrollWidth': 80, 'requestedScrollTop': 0,
    },
  },
  'geometry_grow': <String, Object?>{
    'itemCount': 3, 'previousItemHeights': <Object?>[100, 100, 100],
    'previousItemGap': 10, 'previousItemsSame': true, 'lastScrollTop': 0,
    'call': <String, Object?>{
      'itemHeights': <Object?>[150, 100, 100], 'itemGap': 10, 'width': 80,
      'height': 100, 'scrollWidth': 80, 'requestedScrollTop': 0,
    },
  },
  'geometry_shrink_scroll_up': <String, Object?>{
    'itemCount': 3, 'previousItemHeights': <Object?>[100, 100, 100],
    'previousItemGap': 10, 'previousItemsSame': true,
    'lastScrollDirection': 'up', 'lastScrollTop': 40,
    'call': <String, Object?>{
      'itemHeights': <Object?>[60, 100, 100], 'itemGap': 10, 'width': 80,
      'height': 100, 'scrollWidth': 80, 'requestedScrollTop': 40,
    },
  },
  'anchor_logical': <String, Object?>{
    'itemCount': 3, 'previousItemHeights': <Object?>[100, 100, 100],
    'previousItemGap': 10, 'previousItemsSame': true, 'lastScrollTop': 50,
    'pendingAnchor': <String, Object?>{
      'revision': 0, 'offset': 120, 'viewportOffset': 20,
    },
    'call': <String, Object?>{
      'itemHeights': <Object?>[100, 150, 100], 'itemGap': 10, 'width': 80,
      'height': 100, 'scrollWidth': 80, 'requestedScrollTop': 50,
    },
  },
  'anchor_item': <String, Object?>{
    'itemCount': 3, 'previousItemHeights': <Object?>[100, 100, 100],
    'previousItemGap': 10, 'previousItemsSame': true, 'lastScrollTop': 30,
    'pendingAnchor': <String, Object?>{
      'revision': 0, 'offset': 30, 'viewportOffset': 10,
      'itemIndex': 0, 'getOffset': 15,
    },
    'call': <String, Object?>{
      'itemHeights': <Object?>[140, 100, 100], 'itemGap': 10, 'width': 80,
      'height': 100, 'scrollWidth': 80, 'requestedScrollTop': 30,
    },
  },
  'consume_leading_slack': <String, Object?>{
    'itemCount': 3, 'previousItemHeights': <Object?>[100, 100, 100],
    'previousItemGap': 10, 'previousItemsSame': true,
    'leadingScrollSlack': 20, 'lastScrollTop': 10,
    'call': <String, Object?>{
      'itemHeights': <Object?>[100, 100, 100], 'itemGap': 10, 'width': 80,
      'height': 100, 'scrollWidth': 80, 'requestedScrollTop': 30,
    },
  },
  'trailing_slack_shrink': <String, Object?>{
    'itemCount': 3, 'previousItemHeights': <Object?>[100, 100, 100],
    'previousItemGap': 10, 'previousItemsSame': true,
    'trailingScrollSlack': 30, 'lastScrollTop': 250,
    'call': <String, Object?>{
      'itemHeights': <Object?>[100, 100, 100], 'itemGap': 10, 'width': 80,
      'height': 100, 'scrollWidth': 80, 'requestedScrollTop': 230,
    },
  },
  'items_changed': <String, Object?>{
    'itemCount': 3, 'previousItemHeights': <Object?>[100, 100, 100],
    'previousItemGap': 10, 'previousItemsSame': false, 'lastScrollTop': 20,
    'call': <String, Object?>{
      'itemHeights': <Object?>[100, 100, 100], 'itemGap': 10, 'width': 80,
      'height': 100, 'scrollWidth': 80, 'requestedScrollTop': 20,
    },
  },
  'gap_change': <String, Object?>{
    'itemCount': 3, 'previousItemHeights': <Object?>[100, 100, 100],
    'previousItemGap': 10, 'previousItemsSame': true, 'lastScrollTop': 0,
    'call': <String, Object?>{
      'itemHeights': <Object?>[100, 100, 100], 'itemGap': 20, 'width': 80,
      'height': 100, 'scrollWidth': 80, 'requestedScrollTop': 0,
    },
  },
  'applied_scroll_correction': <String, Object?>{
    'itemCount': 3, 'appliedScrollTop': 60, 'lastScrollTop': 0,
    'call': <String, Object?>{
      'itemHeights': <Object?>[100, 100, 100], 'itemGap': 10, 'width': 80,
      'height': 100, 'scrollWidth': 80, 'requestedScrollTop': 0,
    },
  },
};

Object? _replayCase(String name) {
  if (name == 'arrayEquals') {
    return <String, Object?>{
      'equal': sut.arrayEquals(<num>[100, 100, 100], <num>[100, 100, 100]),
      'diff': sut.arrayEquals(<num>[100, 100], <num>[100, 100, 100]),
      'value': sut.arrayEquals(<num>[1, 2, 3], <num>[1, 9, 3]),
    };
  }
  if (name == 'setLogical') {
    _env = _Env();
    late Object? recorded;
    sut.csvSetScrollPositionHook = (Object position, bool smooth) =>
        recorded = (position as Map<String, Object?>)['scrollTop'];
    final sut.CompressedVirtualizedScrollView<_Item> view =
        sut.CompressedVirtualizedScrollView<_Item>.forReplay();
    view.leadingScrollSlack = 25;
    view.setLogicalScrollPosition(40, false);
    return <String, Object?>{
      'journal': <Object?>[
        <Object?>['setScrollPosition', recorded, false],
      ],
    };
  }
  return _runUpdate(_Spec(_specs[name]!));
}

void main() {
  final Map<String, Object?> truthDoc = jsonDecode(
      File('tool/ts2dart/batch792_truth.json').readAsStringSync())
      as Map<String, Object?>;
  final Map<String, Object?> byName = <String, Object?>{};
  for (final Object? raw in truthDoc['cases'] as List<Object?>) {
    final List<Object?> pair = raw as List<Object?>;
    byName[pair[0] as String] = jsonDecode(pair[1] as String) as Object?;
  }

  group('batch792 replay', () {
    for (final String name in byName.keys) {
      test(name, () {
        final Object? expected = byName[name];
        final Object? actual = _replayCase(name);
        expect(actual, equals(expected), reason: name);
      });
    }
  });
}
