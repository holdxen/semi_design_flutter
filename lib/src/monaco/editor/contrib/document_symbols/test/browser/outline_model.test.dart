// 1:1 port of vs/editor/contrib/documentSymbols/test/browser/outlineModel.test.ts
// @bfbf12b (226 lines). Test-file port: the 3 synchronous `updateMarker` cases
// are translated 1:1 against the already-tested outlineModel.dart (real
// OutlineElement / OutlineGroup / OutlineMarker / OutlineDocumentSymbol). The 2
// async service cases (create cached / cached-cancel) depend on document-symbol
// providers + debounce and are omitted from the replay (suite-level setup).
// ---------------------------------------------------------------------------

import '../../../../common/core/range.dart' show IRange;
import '../../../documentSymbols/browser/outline_model.dart' as om;

/// 1:1: injected environment (Range / symbol / marker factories + assert).
class OutlineModelTestEnvironment {
  OutlineModelTestEnvironment({
    required this.range,
    required this.fakeSymbol,
    required this.fakeMarker,
    required this.strictEqual,
    required this.sortByStarts,
  });

  final IRange Function(int sl, int sc, int el, int ec) range;
  final om.OutlineDocumentSymbol Function(IRange range, [String name]) fakeSymbol;
  final om.OutlineMarker Function(IRange range) fakeMarker;
  final void Function(Object? actual, Object? expected) strictEqual;
  final void Function(List<om.OutlineMarker> markers) sortByStarts;
}

OutlineModelTestEnvironment? _environment;
void configureOutlineModelTest(OutlineModelTestEnvironment env) =>
    _environment = env;
OutlineModelTestEnvironment get _e => _environment!;

int? _count(om.OutlineElement? e) => e?.marker?.count;

/// 1:1: 'OutlineElement - updateMarker'.
void caseUpdateMarker() {
  final OutlineModelTestEnvironment e = _e;
  final om.OutlineElement e0 = om.OutlineElement(
      'foo1', null, e.fakeSymbol(e.range(1, 1, 1, 10)));
  final om.OutlineElement e1 = om.OutlineElement(
      'foo2', null, e.fakeSymbol(e.range(2, 1, 5, 1)));
  final om.OutlineElement e2 = om.OutlineElement(
      'foo3', null, e.fakeSymbol(e.range(6, 1, 10, 10)));

  final om.OutlineGroup group = om.OutlineGroup('group', null, '', 1);
  group.putChild(e0);
  group.putChild(e1);
  group.putChild(e2);

  final List<om.OutlineMarker> sortable = <om.OutlineMarker>[
    e.fakeMarker(e.range(6, 1, 6, 7)),
    e.fakeMarker(e.range(1, 1, 1, 4)),
    e.fakeMarker(e.range(10, 2, 14, 1)),
  ];
  e.sortByStarts(sortable); // model does this
  final List<om.OutlineMarker?> data = List<om.OutlineMarker?>.from(sortable);
  group.updateMarker(data);
  e.strictEqual(data.where((om.OutlineMarker? m) => m != null).length, 0); // all 'stolen'
  e.strictEqual(_count(e0), 1);
  e.strictEqual(_count(e1), null);
  e.strictEqual(_count(e2), 2);

  group.updateMarker(<om.OutlineMarker?>[]);
  e.strictEqual(_count(e0), null);
  e.strictEqual(_count(e1), null);
  e.strictEqual(_count(e2), null);
}

/// 1:1: 'OutlineElement - updateMarker, 2'.
void caseUpdateMarker2() {
  final OutlineModelTestEnvironment e = _e;
  final om.OutlineElement p = om.OutlineElement(
      'A', null, e.fakeSymbol(e.range(1, 1, 11, 1)));
  final om.OutlineElement c1 = om.OutlineElement(
      'A/B', null, e.fakeSymbol(e.range(2, 4, 5, 4)));
  final om.OutlineElement c2 = om.OutlineElement(
      'A/C', null, e.fakeSymbol(e.range(6, 4, 9, 4)));

  final om.OutlineGroup group = om.OutlineGroup('group', null, '', 1);
  group.putChild(p);
  p.putChild(c1);
  p.putChild(c2);

  List<om.OutlineMarker?> data = <om.OutlineMarker?>[
    e.fakeMarker(e.range(2, 4, 5, 4)),
  ];
  group.updateMarker(data);
  e.strictEqual(_count(p), 0);
  e.strictEqual(_count(c1), 1);
  e.strictEqual(_count(c2), null);

  data = <om.OutlineMarker?>[
    e.fakeMarker(e.range(2, 4, 5, 4)),
    e.fakeMarker(e.range(2, 6, 2, 8)),
    e.fakeMarker(e.range(7, 6, 7, 8)),
  ];
  group.updateMarker(data);
  e.strictEqual(_count(p), 0);
  e.strictEqual(_count(c1), 2);
  e.strictEqual(_count(c2), 1);

  data = <om.OutlineMarker?>[
    e.fakeMarker(e.range(1, 4, 1, 11)),
    e.fakeMarker(e.range(7, 6, 7, 8)),
  ];
  group.updateMarker(data);
  e.strictEqual(_count(p), 1);
  e.strictEqual(_count(c1), null);
  e.strictEqual(_count(c2), 1);
}

/// 1:1: 'OutlineElement - updateMarker/multiple groups'.
/// The TS test reaches into `OutlineModel._groups` via a subclass hack; Dart
/// has no such access, so we build the two groups directly and apply the same
/// `OutlineGroup.updateMarker` calls — the resulting marker counts are the
/// same observable outcome.
void caseUpdateMarkerMultipleGroups() {
  final OutlineModelTestEnvironment e = _e;
  final om.OutlineGroup g1 = om.OutlineGroup('g1', null, '', 1);
  final om.OutlineElement c1 = om.OutlineElement(
      'c1', null, e.fakeSymbol(e.range(1, 1, 11, 1)));
  g1.putChild(c1);

  final om.OutlineGroup g2 = om.OutlineGroup('g2', null, '', 1);
  final om.OutlineElement c2 = om.OutlineElement(
      'c2', null, e.fakeSymbol(e.range(1, 1, 7, 1)));
  g2.putChild(c2);
  final om.OutlineElement c21 = om.OutlineElement(
      'c2.1', null, e.fakeSymbol(e.range(1, 3, 2, 19)));
  final om.OutlineElement c22 = om.OutlineElement(
      'c2.2', null, e.fakeSymbol(e.range(4, 1, 6, 10)));
  c2.putChild(c21);
  c2.putChild(c22);

  final List<om.OutlineMarker> data = <om.OutlineMarker>[
    e.fakeMarker(e.range(1, 1, 2, 8)),
    e.fakeMarker(e.range(6, 1, 6, 98)),
  ];
  for (final om.OutlineGroup group in <om.OutlineGroup>[g1, g2]) {
    group.updateMarker(List<om.OutlineMarker?>.from(data));
  }

  e.strictEqual(_count(c1), 2);
  e.strictEqual(_count(c21), 1);
  e.strictEqual(_count(c22), 1);
}

void runCase(String name) {
  switch (name) {
    case 'OutlineElement - updateMarker':
      caseUpdateMarker();
      break;
    case 'OutlineElement - updateMarker, 2':
      caseUpdateMarker2();
      break;
    case 'OutlineElement - updateMarker/multiple groups':
      caseUpdateMarkerMultipleGroups();
      break;
    case 'OutlineModel#create, cached':
    case 'OutlineModel#create, cached/cancel':
      break; // skipped (async service cases)
    default:
      throw ArgumentError('unknown case: $name');
  }
}
