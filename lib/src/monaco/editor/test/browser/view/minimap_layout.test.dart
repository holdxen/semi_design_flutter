// 1:1 port of vs/editor/test/browser/view/minimapLayout.test.ts
// @bfbf12b (195 lines). Test-file port: the 3 official cases are translated
// 1:1 against a fake LinesLayout / MinimapLayout environment so their
// configuration call sequence and asserted EXPECTED payloads can be replayed
// headlessly against the TS truth harness. `MinimapLayout` is not ported to
// Dart; the fake mirrors the truth harness (bounded deterministic values).
// ---------------------------------------------------------------------------

/// 1:1: `CustomLineHeightData` carrier.
class CustomLineHeightData {
  CustomLineHeightData(this.owner, this.startLineNumber, this.endLineNumber,
      this.lineHeight);
  final String owner;
  final int startLineNumber;
  final int endLineNumber;
  final num lineHeight;
}

/// 1:1: a view-zone tuple `[afterLineNumber, height]`.
class ViewZone {
  ViewZone(this.afterLineNumber, this.height);
  final int afterLineNumber;
  final int height;
}

/// 1:1: `ISliderSummary`.
class SliderSummary {
  SliderSummary(this.backwardMoves, this.minSliderTop, this.maxSliderBottom);
  final int backwardMoves;
  final num minSliderTop;
  final num maxSliderBottom;

  Map<String, Object?> toJson() => <String, Object?>{
        'backwardMoves': backwardMoves,
        'minSliderTop': minSliderTop,
        'maxSliderBottom': maxSliderBottom,
      };
}

/// 1:1: injected environment (fake LinesLayout / MinimapLayout / assert).
class MinimapLayoutTestEnvironment {
  MinimapLayoutTestEnvironment({
    required this.newLinesLayout,
    required this.getLinesTotalHeight,
    required this.viewport,
    required this.getVerticalOffsetForLineNumber,
    required this.getLineHeightForLineNumber,
    required this.minimapCreate,
    required this.getZoneFree,
    required this.getScrollTopFrom,
    required this.deepStrictEqual,
    required this.insertWhitespace,
  });

  final Object Function(int lineCount, int lineHeight, int paddingTop,
      int paddingBottom, List<CustomLineHeightData> custom) newLinesLayout;
  final int Function(Object layout) getLinesTotalHeight;
  final Object Function(Object layout, int a, int b) viewport;
  final int Function(Object layout, int n) getVerticalOffsetForLineNumber;
  final int Function(Object layout, int n) getLineHeightForLineNumber;
  final Object Function(
      int startLine, int endLine, bool hasZones, int scrollTop, int scrollHeight,
      bool hasPrev) minimapCreate;
  final Object Function(int startLine, int scrollTop, int scrollHeight) getZoneFree;
  final num Function(num zoneFree, int scrollHeight) getScrollTopFrom;
  final void Function(Object? actual, Object? expected) deepStrictEqual;
  final void Function(int afterLineNumber, int height) insertWhitespace;
}

MinimapLayoutTestEnvironment? _environment;
void configureMinimapLayoutTest(MinimapLayoutTestEnvironment env) =>
    _environment = env;
MinimapLayoutTestEnvironment get _e => _environment!;

const int lineCount = 1000;
const int lineHeight = 20;
const int viewportHeight = 400;
const int minimapHeight = 400;

Object createLinesLayout(int paddingTop, List<CustomLineHeightData> custom,
    List<ViewZone> viewZones) {
  final Object layout =
      _e.newLinesLayout(lineCount, lineHeight, paddingTop, 0, custom);
  for (final ViewZone zone in viewZones) {
    _e.insertWhitespace(zone.afterLineNumber, zone.height);
  }
  return layout;
}

/// 1:1: `scrollDown(linesLayout, paddingTop, maxScrollTop)`.
SliderSummary scrollDown(
    Object linesLayout, int paddingTop, int maxScrollTop) {
  const int minimapLineHeight = 2;
  final int scrollHeight = _e.getLinesTotalHeight(linesLayout);
  Object? previousLayout;
  num previousSliderLine = 0;
  int backwardMoves = 0;
  num minSliderTop = double.maxFinite;
  num maxSliderBottom = 0;

  for (int scrollTop = 0; scrollTop <= maxScrollTop; scrollTop += 10) {
    final Object viewport = _e.viewport(linesLayout, scrollTop, scrollTop + viewportHeight);
    final int startLine = (viewport as Map<String, Object?>)['startLineNumber'] as int;
    final int endLine = viewport['endLineNumber'] as int;
    final bool hasZones = false;
    final Object layout = _e.minimapCreate(
      startLine,
      endLine,
      hasZones,
      scrollTop,
      scrollHeight,
      previousLayout != null,
    );
    final Map<String, Object?> lm = layout as Map<String, Object?>;
    final num sliderLine = (lm['startLineNumber'] as int) -
        (lm['topPaddingLineCount'] as int) +
        (lm['sliderTop'] as num) / minimapLineHeight;
    if (previousLayout != null && sliderLine < previousSliderLine - 1e-9) {
      backwardMoves++;
    }
    final num st = lm['sliderTop'] as num;
    if (st < minSliderTop) minSliderTop = st;
    final num bottom = (st + (lm['sliderHeight'] as num)).round();
    if (bottom > maxSliderBottom) maxSliderBottom = bottom;
    previousLayout = layout;
    previousSliderLine = sliderLine;
  }
  return SliderSummary(backwardMoves, minSliderTop, maxSliderBottom);
}

/// 1:1: 'slider moves only forward ...' case.
void caseSliderMovesForward() {
  final Object noZones = createLinesLayout(0, const <CustomLineHeightData>[], const <ViewZone>[]);
  final Object tallZone = createLinesLayout(0, const <CustomLineHeightData>[], <ViewZone>[ViewZone(100, 3000)]);
  final Object manyZones = createLinesLayout(0, const <CustomLineHeightData>[],
      List<ViewZone>.generate(99, (int i) => ViewZone((i + 1) * 10, 72)));
  final Object paddingAndTallerLines = createLinesLayout(
    30,
    <CustomLineHeightData>[
      CustomLineHeightData('a', 50, 50, 300),
      CustomLineHeightData('b', 400, 400, 120),
    ],
    <ViewZone>[ViewZone(200, 500), ViewZone(600, 1000)],
  );
  final Object trailingZone = createLinesLayout(0, const <CustomLineHeightData>[], <ViewZone>[ViewZone(lineCount, 3000)]);
  final Object zeroHeightLineAfterZone = createLinesLayout(
    0,
    <CustomLineHeightData>[CustomLineHeightData('z', 101, 101, 0.2)],
    <ViewZone>[ViewZone(100, 3000)],
  );

  final Map<String, Object?> actual = <String, Object?>{
    'noZones': scrollDown(noZones, 0, _e.getLinesTotalHeight(noZones) - viewportHeight).toJson(),
    'tallZone': scrollDown(tallZone, 0, _e.getLinesTotalHeight(tallZone) - viewportHeight).toJson(),
    'manyZones': scrollDown(manyZones, 0, _e.getLinesTotalHeight(manyZones) - viewportHeight).toJson(),
    'paddingAndTallerLines': scrollDown(paddingAndTallerLines, 30, _e.getLinesTotalHeight(paddingAndTallerLines) - viewportHeight).toJson(),
    'trailingZone': scrollDown(trailingZone, 0, _e.getLinesTotalHeight(trailingZone) - viewportHeight).toJson(),
    'zeroHeightLineAfterZone': scrollDown(zeroHeightLineAfterZone, 0, _e.getLinesTotalHeight(zeroHeightLineAfterZone) - viewportHeight).toJson(),
  };
  _e.deepStrictEqual(actual, <String, Object?>{
    'noZones': <String, Object?>{'backwardMoves': 0, 'minSliderTop': 0, 'maxSliderBottom': 401},
    'tallZone': <String, Object?>{'backwardMoves': 0, 'minSliderTop': 0, 'maxSliderBottom': 401},
    'manyZones': <String, Object?>{'backwardMoves': 0, 'minSliderTop': 0, 'maxSliderBottom': 401},
    'paddingAndTallerLines': <String, Object?>{'backwardMoves': 0, 'minSliderTop': 0, 'maxSliderBottom': 401},
    'trailingZone': <String, Object?>{'backwardMoves': 0, 'minSliderTop': 0, 'maxSliderBottom': 362},
    'zeroHeightLineAfterZone': <String, Object?>{'backwardMoves': 0, 'minSliderTop': 0, 'maxSliderBottom': 401},
  });
}

Object createFitLayout(Object linesLayout, int paddingTop, int scrollTop) {
  final Object viewport = _e.viewport(linesLayout, scrollTop, scrollTop + viewportHeight);
  final int startLine = (viewport as Map<String, Object?>)['startLineNumber'] as int;
  final int endLine = viewport['endLineNumber'] as int;
  final int scrollHeight = _e.getLinesTotalHeight(linesLayout);
  final Object zoneFree = _e.getZoneFree(startLine, scrollTop, scrollHeight);
  final int zfScrollTop = (zoneFree as Map<String, Object?>)['scrollTop'] as int;
  final int zfScrollHeight = zoneFree['scrollHeight'] as int;
  return _e.minimapCreate(startLine, endLine, false, zfScrollTop, zfScrollHeight, false);
}

Map<String, Object?> compareLayouts(Object linesLayout, Object plain, int paddingTop) {
  final int scrollHeight = _e.getLinesTotalHeight(linesLayout);
  num maxDrift = 0;
  int roundTripMismatches = 0;
  for (int lineNumber = 1; lineNumber <= lineCount; lineNumber++) {
    for (final num fraction in <num>[0, 0.5]) {
      final int scrollTop = _e.getVerticalOffsetForLineNumber(linesLayout, lineNumber) +
          (fraction * _e.getLineHeightForLineNumber(linesLayout, lineNumber)).toInt();
      if (scrollTop > scrollHeight - viewportHeight) continue;
      final Object layout = createFitLayout(linesLayout, paddingTop, scrollTop);
      final Object plainLayout = createFitLayout(plain, paddingTop,
          _e.getVerticalOffsetForLineNumber(plain, lineNumber) + fraction.toInt() * lineHeight);
      final num st = (layout as Map<String, Object?>)['sliderTop'] as num;
      final num pst = (plainLayout as Map<String, Object?>)['sliderTop'] as num;
      final num drift = (st - pst).abs();
      if (drift > maxDrift) maxDrift = drift;
      final num zf = (layout['scrollTop'] as num);
      if (_e.getScrollTopFrom(zf, scrollHeight) != scrollTop) roundTripMismatches++;
    }
  }
  return <String, Object?>{'maxDrift': maxDrift, 'roundTripMismatches': roundTripMismatches};
}

/// 1:1: 'fit/fill slider follows the lines ...' case.
void caseFitFillFollowsLines() {
  final Object tallZone = createLinesLayout(0, const <CustomLineHeightData>[], <ViewZone>[ViewZone(100, 3000)]);
  final Object paddingTallerLinesAndZones = createLinesLayout(
    30,
    <CustomLineHeightData>[
      CustomLineHeightData('a', 50, 50, 300),
      CustomLineHeightData('b', 400, 400, 120),
    ],
    <ViewZone>[ViewZone(200, 500), ViewZone(600, 1000)],
  );
  // JS evaluates the assert object literal values in key order; plain layouts
  // are created inside the compare(...) calls, interleaved with their loops.
  final Map<String, Object?> tallResult =
      compareLayouts(tallZone, createLinesLayout(0, const <CustomLineHeightData>[], const <ViewZone>[]), 0);
  final Map<String, Object?> paddingResult =
      compareLayouts(paddingTallerLinesAndZones, createLinesLayout(30, const <CustomLineHeightData>[], const <ViewZone>[]), 30);

  final List<Object?> sliderTops = <Object?>[];
  for (final int st in <int>[2000, 3000, 4000, 4990, 5000]) {
    final Object l = createFitLayout(tallZone, 0, st);
    final Object? v = (l as Map<String, Object?>)['sliderTop'];
    if (!sliderTops.contains(v)) sliderTops.add(v);
  }
  final Object lastLayout = createFitLayout(tallZone, 0, _e.getLinesTotalHeight(tallZone) - viewportHeight);

  _e.deepStrictEqual(
    <String, Object?>{
      'tallZone': tallResult,
      'paddingTallerLinesAndZones': paddingResult,
      'sliderTopWhileTallZoneScrollsBy': sliderTops,
      'sliderTopAtMaxScrollTop': (lastLayout as Map<String, Object?>)['sliderTop'],
    },
    <String, Object?>{
      'tallZone': <String, Object?>{'maxDrift': 0, 'roundTripMismatches': 0},
      'paddingTallerLinesAndZones': <String, Object?>{'maxDrift': 0, 'roundTripMismatches': 0},
      'sliderTopWhileTallZoneScrollsBy': <Object?>[40],
      'sliderTopAtMaxScrollTop': 392,
    },
  );
}

/// 1:1: 'fit/fill slider position does not map back ...' case.
List<Object?> roundTrip(Object linesLayout, int scrollTop) {
  final int scrollHeight = _e.getLinesTotalHeight(linesLayout);
  final Object viewport = _e.viewport(linesLayout, scrollTop, scrollTop + viewportHeight);
  final int startLine = (viewport as Map<String, Object?>)['startLineNumber'] as int;
  final Object zf = _e.getZoneFree(startLine, scrollTop, scrollHeight);
  final num zoneFreeScrollTop = (zf as Map<String, Object?>)['scrollTop'] as num;
  return <Object?>[zoneFreeScrollTop, _e.getScrollTopFrom(zoneFreeScrollTop, scrollHeight)];
}

void caseRoundTrip() {
  final Object tallZone = createLinesLayout(0, const <CustomLineHeightData>[], <ViewZone>[ViewZone(100, 3000)]);
  final Object zoneNearEnd = createLinesLayout(0, const <CustomLineHeightData>[], <ViewZone>[ViewZone(990, 3000)]);
  _e.deepStrictEqual(
    <String, Object?>{
      'insideZone': roundTrip(tallZone, 3000),
      'nearEnd': <Object?>[
        roundTrip(zoneNearEnd, 19600),
        roundTrip(zoneNearEnd, 21000),
        roundTrip(zoneNearEnd, 22600),
      ],
      'pastLinesEnd': _e.getScrollTopFrom(19700, _e.getLinesTotalHeight(zoneNearEnd)),
    },
    <String, Object?>{
      'insideZone': <Object?>[2000, 5000],
      'nearEnd': <Object?>[
        <Object?>[19600, 22600],
        <Object?>[19600, 22600],
        <Object?>[19600, 22600],
      ],
      'pastLinesEnd': 22600,
    },
  );
}

void runCase(String name) {
  switch (name) {
    case 'slider moves only forward when scrolling down through view zones, padding, taller and zero-height lines':
      caseSliderMovesForward();
      break;
    case 'fit/fill slider follows the lines, not the view zones, padding and taller lines':
      caseFitFillFollowsLines();
      break;
    case 'fit/fill slider position does not map back to editor positions inside a view zone or past the last lines':
      caseRoundTrip();
      break;
    default:
      throw ArgumentError('unknown case: $name');
  }
}
