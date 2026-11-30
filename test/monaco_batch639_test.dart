// 1:1 replay of abstractSyntaxTokenBackend.ts.
// Truth: tool/ts2dart/_batch639_truth.cjs -> batch639_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/core/ranges/line_range.dart'
    show LineRange;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show IRange, Range;
import 'package:semi_design_flutter/src/monaco/editor/common/model/tokens/abstract_syntax_token_backend.dart'
    show
      AttachedViewHandler,
      AttachedViewState,
      AttachedViews,
      IAttachedViewForSyntaxTokenBackend;

final List<Object?> _cases =
    ((jsonDecode(File('tool/ts2dart/batch639_truth.json').readAsStringSync())
            as Map<String, dynamic>)['cases'] as List)
        .cast<Object?>();
List<Object?> _c(int i) => (_cases[i] as List).cast<Object?>();

List<Object?> _ranges(List<LineRange> ranges) => ranges
    .map((LineRange r) => <Object?>[
          r.startLineNumber,
          r.endLineNumberExclusive,
        ])
    .toList();

Object? _eventProjection(
    ({Object view, AttachedViewState? state}) e) {
  return <Object?>[
    e.state == null ? null : _ranges(e.state!.visibleLineRanges),
    e.state?.stabilized,
  ];
}

// The port's `setVisibleLines` takes `List<IRange>`: TS's structural
// `{ startLineNumber; endLineNumber }` is modelled by the `IRange` interface
// (Dart has no structural typing), and `Range` is the canonical implementor.
List<IRange> _lines(int start, int end) => <IRange>[
      Range(start, 1, end, 1),
    ];

void main() {
  group('abstractSyntaxTokenBackend.ts (1:1 truth replay)', () {
    final AttachedViews views = AttachedViews();
    final List<Object?> events = <Object?>[];
    views.onDidChangeVisibleRanges((e) => events.add(_eventProjection(e)));
    final IAttachedViewForSyntaxTokenBackend v1 = views.attachView();
    final IAttachedViewForSyntaxTokenBackend v2 = views.attachView();

    test('initial', () {
      expect(jsonEncode(_ranges(views.visibleLineRanges.read(null))),
          jsonEncode(_c(0)[1]));
    });
    test('v1', () {
      v1.setVisibleLines(_lines(1, 5), true);
      expect(jsonEncode(_ranges(views.visibleLineRanges.read(null))),
          jsonEncode(_c(1)[1]));
      expect(jsonEncode(events), jsonEncode(_c(1)[2]));
    });
    test('v2', () {
      v2.setVisibleLines(<IRange>[
        Range(10, 1, 12, 1),
        Range(20, 1, 22, 1),
      ], false);
      expect(jsonEncode(_ranges(views.visibleLineRanges.read(null))),
          jsonEncode(_c(2)[1]));
    });
    test('v1Same', () {
      v1.setVisibleLines(_lines(1, 5), true);
      expect(events.length, _c(3)[1]);
    });
    test('detach', () {
      views.detachView(v1);
      expect(jsonEncode(_ranges(views.visibleLineRanges.read(null))),
          jsonEncode(_c(4)[1]));
      expect(jsonEncode(events), jsonEncode(_c(4)[2]));
    });
    test('stateEquals', () {
      final AttachedViewState s1 =
          AttachedViewState(<LineRange>[LineRange(1, 3)], true);
      final AttachedViewState s2 =
          AttachedViewState(<LineRange>[LineRange(1, 3)], true);
      final AttachedViewState s3 =
          AttachedViewState(<LineRange>[LineRange(1, 4)], true);
      final AttachedViewState s4 =
          AttachedViewState(<LineRange>[LineRange(1, 3)], false);
      expect(jsonEncode(<Object?>[
        s1.equals(s2),
        s1.equals(s3),
        s1.equals(s4),
      ]), jsonEncode(_c(5).skip(1).toList()));
    });
    test('handler', () {
      int refreshes = 0;
      final AttachedViewHandler handler = AttachedViewHandler(() => refreshes++);
      handler.handleStateChange(
          AttachedViewState(<LineRange>[LineRange(1, 3)], true));
      expect(refreshes, _c(6)[1]);
      handler.handleStateChange(
          AttachedViewState(<LineRange>[LineRange(1, 3)], true));
      expect(refreshes, _c(7)[1]);
      handler.handleStateChange(
          AttachedViewState(<LineRange>[LineRange(2, 4)], false));
      expect(refreshes, _c(8)[1]);
    });
  });
}
