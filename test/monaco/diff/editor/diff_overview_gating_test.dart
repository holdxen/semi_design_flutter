// Upstream-derived tests for `diffEditor.renderOverviewRuler` gating and the
// overview-ruler geometry.
//
// Expectations come from VS Code `bfbf12b35b9` (1.148.0):
//   * `browser/widget/diffEditor/features/overviewRulerFeature.ts`:
//
//     ```ts
//     private static readonly ONE_OVERVIEW_WIDTH = 15;
//     public static readonly ENTIRE_DIFF_OVERVIEW_WIDTH = this.ONE_OVERVIEW_WIDTH * 2;
//     public readonly width = OverviewRulerFeature.ENTIRE_DIFF_OVERVIEW_WIDTH;
//     ```
//
//     and the two ruler layouts: the original pane's ruler is placed at
//     `right = freeSpace + ONE_OVERVIEW_WIDTH` and the modified pane's at
//     `right = 0`, each `ONE_OVERVIEW_WIDTH` wide, with
//     `freeSpace = ENTIRE_DIFF_OVERVIEW_WIDTH - 2 * ONE_OVERVIEW_WIDTH = 0`;
//   * `browser/widget/diffEditor/diffEditorWidget.ts` gates the whole part on
//     the option:
//
//     ```ts
//     this._overviewRulerPart = derivedDisposable(this, reader =>
//       !this._options.renderOverviewRuler.read(reader) ? undefined : ...);
//     const dimensions = { width: rootWidth.map(w => w - (this._overviewRulerPart.read(reader)?.width ?? 0)) };
//     ```
//
//   * `common/config/diffEditor.ts` `diffEditorDefaultOptions.renderOverviewRuler
//     = true`.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_pane.dart';

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 1000, height: 300, child: child),
    ),
  ),
);

void main() {
  setUp(() {
    clearFontMeasurementCache();
    final TestFlutterView view = TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .views
        .first;
    view.physicalSize = const Size(1200, 800);
    view.devicePixelRatio = 1.0;
  });
  tearDown(() {
    final TestFlutterView view = TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .views
        .first;
    view.resetPhysicalSize();
    view.resetDevicePixelRatio();
    clearFontMeasurementCache();
  });

  group('OverviewRulerFeature widths', () {
    test('ONE_OVERVIEW_WIDTH is 15', () {
      expect(DiffOverviewRuler.oneOverviewWidth, 15);
    });

    test('ENTIRE_DIFF_OVERVIEW_WIDTH is 30 (ONE_OVERVIEW_WIDTH * 2)', () {
      expect(DiffOverviewRuler.entireDiffOverviewWidth, 30);
      expect(
        DiffOverviewRuler.entireDiffOverviewWidth,
        DiffOverviewRuler.oneOverviewWidth * 2,
      );
    });

    test('the two ruler halves tile the entire width (freeSpace == 0)', () {
      // Upstream: freeSpace = ENTIRE_DIFF_OVERVIEW_WIDTH - 2 * ONE_OVERVIEW_WIDTH.
      final double freeSpace =
          DiffOverviewRuler.entireDiffOverviewWidth -
          2 * DiffOverviewRuler.oneOverviewWidth;
      expect(freeSpace, 0);
    });
  });

  group('renderOverviewRuler gating', () {
    SemiDiffEditor editor({bool? renderOverviewRuler, bool show = true}) =>
        SemiDiffEditor(
          originalText: 'a\nb',
          modifiedText: 'a\nc',
          showOverviewRuler: show,
          renderOverviewRuler: renderOverviewRuler,
          useInlineViewWhenSpaceIsLimited: false,
        );

    testWidgets('on by default: the ruler occupies 30 px', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(_host(editor()));
      await tester.pump();
      expect(find.byType(DiffOverviewRuler), findsOneWidget);
      expect(
        tester.getSize(find.byType(DiffOverviewRuler)).width,
        DiffOverviewRuler.entireDiffOverviewWidth,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('renderOverviewRuler: false removes the ruler part', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(_host(editor(renderOverviewRuler: false)));
      await tester.pump();
      expect(find.byType(DiffOverviewRuler), findsNothing);
      // The panes take the 30 px the ruler would have reserved. The
      // side-by-side layout renders two inner editors (`DiffEditorPane`); the
      // inline layout renders one over the modified model document.
      final Size original = tester.getSize(find.byType(DiffEditorPane).at(0));
      expect(original.width, greaterThan(400));
      expect(tester.takeException(), isNull);
    });

    testWidgets('the upstream option wins over the legacy showOverviewRuler', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(editor(renderOverviewRuler: true, show: false)),
      );
      await tester.pump();
      expect(find.byType(DiffOverviewRuler), findsOneWidget);

      await tester.pumpWidget(
        _host(editor(renderOverviewRuler: false, show: true)),
      );
      await tester.pump();
      expect(find.byType(DiffOverviewRuler), findsNothing);
    });

    testWidgets('the legacy showOverviewRuler flag still gates when unset', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(_host(editor(show: false)));
      await tester.pump();
      expect(find.byType(DiffOverviewRuler), findsNothing);
      await tester.pumpWidget(_host(editor(show: true)));
      await tester.pump();
      expect(find.byType(DiffOverviewRuler), findsOneWidget);
    });

    testWidgets('the inline layout renders the ruler too', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _host(
          const SemiDiffEditor(
            originalText: 'a\nb',
            modifiedText: 'a\nc',
            renderSideBySide: false,
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(DiffOverviewRuler), findsOneWidget);
      expect(find.byType(DiffEditorPane), findsOneWidget);
      expect(
        tester.getSize(find.byType(DiffOverviewRuler)).width,
        DiffOverviewRuler.entireDiffOverviewWidth,
      );
    });
  });
}
