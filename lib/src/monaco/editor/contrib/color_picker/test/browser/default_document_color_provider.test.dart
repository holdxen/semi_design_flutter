// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/colorPicker/test/browser/defaultDocumentColorProvider.test.ts
// @bfbf12b — all five cases preserved.
// ---------------------------------------------------------------------------

import '../../../../../base/common/cancellation.dart' show CancellationToken;
import '../../../../common/core/range.dart' show Range;
import '../../../colorPicker/browser/default_document_color_provider.dart'
    show
        ColorInfo,
        ColorInformation,
        DefaultDocumentColorProvider,
        EditorWorkerServiceForColors;

class _NoopWorker implements EditorWorkerServiceForColors {
  @override
  Future<List<ColorInformation>?> computeDefaultDocumentColors(Object uri) =>
      Future<List<ColorInformation>?>.value(null);
}

DefaultDocumentColorProvider _provider() =>
    DefaultDocumentColorProvider(_NoopWorker());

ColorInformation _info(num r, num g, num b, num a) => ColorInformation(
      Range(1, 1, 1, 10),
      ColorInfo(r, g, b, a),
    );

void _assertLabels(ColorInformation info, List<String> expected, String msg) {
  final List<dynamic> presentations = _provider()
      .provideColorPresentations(null, info, CancellationToken.none);
  assert(presentations.length == 3, 'len');
  for (int i = 0; i < expected.length; i++) {
    final String label = (presentations[i] as dynamic).label as String;
    assert(label == expected[i],
        '$msg [$i]: expected ${expected[i]}, got $label');
  }
}

/// 1:1: `Color presentations should not include alpha channel when alpha is 1`
void testOpaque() {
  _assertLabels(_info(1, 0, 0, 1), <String>[
    'rgb(255, 0, 0)',
    'hsl(0, 100%, 50%)',
    '#ff0000',
  ], 'opaque');
}

/// 1:1: `Color presentations should include alpha channel when alpha is not 1`
void testTransparent() {
  _assertLabels(_info(0, 0, 0, 0), <String>[
    'rgba(0, 0, 0, 0)',
    'hsla(0, 0%, 0%, 0.00)',
    '#00000000',
  ], 'transparent');
}

/// 1:1: `Color presentations should include alpha channel when alpha is between 0 and 1`
void testSemiTransparent() {
  _assertLabels(_info(0.67, 0, 0, 0.67), <String>[
    'rgba(171, 0, 0, 0.67)',
    'hsla(0, 100%, 34%, 0.67)',
    '#ab0000ab',
  ], 'semi-transparent');
}

/// 1:1: `Regression test for issue #243746`
void testIssue243746() {
  final List<dynamic> p = _provider().provideColorPresentations(
      null, _info(0.5, 0.5, 0.5, 0.5), CancellationToken.none);
  final String hex = (p[2] as dynamic).label as String;
  assert(hex == '#80808080', 'expected #80808080, got $hex');
}

/// 1:1: `Regression test for issue #256853`
void testIssue256853() {
  final List<dynamic> p = _provider().provideColorPresentations(
      null, _info(0.58, 0.36, 0.65, 1), CancellationToken.none);
  final String hex = (p[2] as dynamic).label as String;
  assert(hex == '#945ca6', 'expected #945ca6, got $hex');
}

void runAll() {
  testOpaque();
  testTransparent();
  testSemiTransparent();
  testIssue243746();
  testIssue256853();
}
