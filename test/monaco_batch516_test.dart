// 1:1 replay of browser/view_parts/overview_ruler/overviewRuler.ts.
// Truth: tool/ts2dart/_batch516_truth.cjs -> batch516_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/browser/view_parts/overview_ruler/overview_ruler.dart'
    show OverviewRuler;
import '../lib/src/monaco/editor/common/config/editor_options.dart'
    show EditorOption;
import '../lib/src/monaco/editor/common/view_event_handler.dart'
    show ViewEventHandler;
import '../lib/src/monaco/editor/common/view_model/view_context.dart'
    show
        IEditorConfigurationForViewContext,
        IViewModelForViewContext,
        IViewLayoutForViewContext,
        ViewContext;
import '../lib/src/monaco/platform/theme/common/theme_service.dart'
    show IColorTheme;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch516_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Options {
  Object get(int id) => id == EditorOption.lineHeight
      ? 19
      : id == EditorOption.pixelRatio
          ? 2
          : 14;
}

class _Configuration implements IEditorConfigurationForViewContext {
  final _Options options = _Options();
}

class _Layout implements IViewLayoutForViewContext {
  int getVerticalOffsetForLineNumber(int lineNumber) => lineNumber * 19;
  int getScrollHeight() => 1000;
}

class _Model implements IViewModelForViewContext {
  final _Layout layout = _Layout();
  @override
  IViewLayoutForViewContext get viewLayout => layout;
  @override
  void addViewEventHandler(ViewEventHandler eventHandler) {}
  @override
  void removeViewEventHandler(ViewEventHandler eventHandler) {}
}

class _Theme implements IColorTheme {
  @override
  dynamic noSuchMethod(Invocation inv) {
    if (inv.memberName.toString().contains('type')) return null;
    return null;
  }
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('OverviewRuler matches real TS truth', () {
    final _Model model = _Model();
    final ViewContext context =
        ViewContext(_Configuration(), _Theme(), model);
    final OverviewRuler ruler = OverviewRuler(context, 'overview-ruler');
    expect(ruler.zoneCalls, (expected['initial'] as Map<String, Object?>)['zones'],
        reason: 'initial');
    ruler.dispose();
  });
}
