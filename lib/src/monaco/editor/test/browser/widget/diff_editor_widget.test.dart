// 1:1 port of vs/editor/test/browser/widget/diffEditorWidget.test.ts
// @bfbf12b (222 lines). Test-file port: the UnchangedRegion suite's 4 official
// cases are translated 1:1 and run against the already-ported real
// UnchangedRegion.fromDiffs (diffEditorViewModel.dart) + LineRange +
// DetailedLineRangeMapping. The 3 browser-widget suites (compact disclosures /
// width based layout) rely on DOM widget lifecycle and are omitted.
// ---------------------------------------------------------------------------

import '../../../browser/widget/diff_editor/diff_editor_view_model.dart'
    show DetailedLineRangeMapping, LineRange, UnchangedRegion;

/// 1:1: injected assert hook.
class DiffEditorWidgetTestEnvironment {
  DiffEditorWidgetTestEnvironment(this.deepStrictEqual);
  final void Function(Object? actual, Object? expected) deepStrictEqual;
}

DiffEditorWidgetTestEnvironment? _environment;
void configureDiffEditorWidgetTest(DiffEditorWidgetTestEnvironment env) =>
    _environment = env;
DiffEditorWidgetTestEnvironment get _e => _environment!;

/// 1:1: `serialize(regions)`: `${originalUnchangedRange} - ${modifiedUnchangedRange}`.
/// The ported LineRange carrier has no toString override, so format explicitly
/// to match TS `LineRange.toString()` -> `[start,endExclusive)`.
String _rangeToString(LineRange r) =>
    '[${r.startLineNumber},${r.endLineNumberExclusive})';
List<Object?> serialize(List<UnchangedRegion> regions) => regions
    .map((UnchangedRegion r) =>
        '${_rangeToString(r.originalUnchangedRange)} - ${_rangeToString(r.modifiedUnchangedRange)}')
    .toList();

DetailedLineRangeMapping _diff(int os, int oe, int ms, int me) =>
    DetailedLineRangeMapping(
      LineRange(os, oe),
      LineRange(ms, me),
      const [],
    );

/// 1:1: 'Everything changed'.
void caseEverythingChanged() {
  _e.deepStrictEqual(
    serialize(UnchangedRegion.fromDiffs(
      <DetailedLineRangeMapping>[_diff(1, 10, 1, 10)],
      10,
      10,
      3,
      3,
    )),
    <Object?>[],
  );
}

/// 1:1: 'Nothing changed'.
void caseNothingChanged() {
  _e.deepStrictEqual(
    serialize(UnchangedRegion.fromDiffs(
      <DetailedLineRangeMapping>[],
      10,
      10,
      3,
      3,
    )),
    <Object?>['[1,11) - [1,11)'],
  );
}

/// 1:1: 'Change in the middle'.
void caseChangeInMiddle() {
  _e.deepStrictEqual(
    serialize(UnchangedRegion.fromDiffs(
      <DetailedLineRangeMapping>[_diff(50, 60, 50, 60)],
      100,
      100,
      3,
      3,
    )),
    <Object?>['[1,47) - [1,47)', '[63,101) - [63,101)'],
  );
}

/// 1:1: 'Change at the end'.
void caseChangeAtEnd() {
  _e.deepStrictEqual(
    serialize(UnchangedRegion.fromDiffs(
      <DetailedLineRangeMapping>[_diff(99, 100, 100, 100)],
      100,
      100,
      3,
      3,
    )),
    <Object?>['[1,96) - [1,96)'],
  );
}

void runCase(String name) {
  switch (name) {
    case 'Everything changed':
      caseEverythingChanged();
      break;
    case 'Nothing changed':
      caseNothingChanged();
      break;
    case 'Change in the middle':
      caseChangeInMiddle();
      break;
    case 'Change at the end':
      caseChangeAtEnd();
      break;
    default:
      throw ArgumentError('unknown case (widget suites omitted): $name');
  }
}
