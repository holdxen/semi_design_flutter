// Partition test: **render-class** vs **layout-class** diff options.
//
// Upstream keeps every diff option on one shared `DiffEditorOptions` object
// (`diffEditorWidget.ts` `updateOptions(changedOptions)` forwards to
// `this._options.updateOptions(changedOptions)`), so the widget and all features
// read the same observables. The port splits that object by responsibility:
//
//   * computation-class options (and `hideUnchangedRegions.contextLineCount` /
//     `minimumLineCount`, which upstream's compute autorun reads on purpose)
//     invalidate the diff (`_DiffComputationOptions`);
//   * render-class options are read from `DiffEditorOptionsHandle`
//     (`_RenderOptions`) and only re-render;
//   * layout-class options (`renderSideBySide`,
//     `useInlineViewWhenSpaceIsLimited`, `renderSideBySideInlineBreakpoint`,
//     `compactMode`) stay on `DiffEditorLayoutController` — the same object the
//     `MonacoDiffEditor` facade updates next to the handle, so there is exactly
//     one source of truth and no double application.
//
// The last point is the port's documented deviation: a bare handle push that
// carries only layout fields does not change the layout by itself; the layout
// observer (the shared controller / the widget props) does.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_pane.dart'
    show DiffEditorPane;
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart'
    show clearFontMeasurementCache;

Widget _host(Widget child, {double width = 1000, double height = 400}) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(),
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: width, height: height, child: child),
        ),
      ),
    );

List<DiffEditorPane> _panes(WidgetTester tester) =>
    tester.widgetList<DiffEditorPane>(find.byType(DiffEditorPane)).toList();

const String _originalText = 'a\nb\nc\nd\ne';
const String _modifiedText = 'a\nX\nc\nY\ne';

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

  testWidgets(
    'the controller stays the layout authority while render-class options come from the handle',
    (WidgetTester tester) async {
      final DiffEditorLayoutController layout = DiffEditorLayoutController();
      addTearDown(layout.dispose);
      final DiffEditorOptionsHandle handle = DiffEditorOptionsHandle(
        // Layout-class values in the handle must not drive the layout; the
        // render-class `renderIndicators` must.
        options: DiffEditorOptions(
          renderSideBySide: false,
          useInlineViewWhenSpaceIsLimited: false,
          renderIndicators: false,
        ),
      );
      addTearDown(handle.dispose);

      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: _originalText,
            modifiedText: _modifiedText,
            renderSideBySide: true,
            useInlineViewWhenSpaceIsLimited: false,
            layoutController: layout,
            diffOptionsHandle: handle,
          ),
        ),
      );
      await tester.pump();

      // Layout: the widget configured the shared controller from its props; the
      // handle's `renderSideBySide: false` was not applied a second time.
      expect(layout.renderSideBySideOption, isTrue);
      expect(layout.renderSideBySide, isTrue);
      expect(_panes(tester), hasLength(2));
      // Render: the handle's `renderIndicators: false` reached both panes.
      expect(
        _panes(tester).every((DiffEditorPane p) => !p.renderIndicators),
        isTrue,
      );

      // Pushing only layout-class fields through the handle does not move the
      // layout (the controller is the layout observer).
      handle.update(
        handle.value.copyWith(
          renderSideBySide: false,
          useInlineViewWhenSpaceIsLimited: false,
        ),
      );
      await tester.pump();
      expect(layout.renderSideBySide, isTrue);
      expect(_panes(tester), hasLength(2));

      // The layout observer (controller) applies the layout-class option.
      layout.configureLayout(
        renderSideBySide: false,
        useInlineViewWhenSpaceIsLimited: false,
        renderSideBySideInlineBreakpoint: 900,
        compactMode: false,
      );
      await tester.pump();
      expect(layout.renderSideBySide, isFalse);
      expect(_panes(tester), hasLength(1));
      // The render-class option still comes from the handle in the inline view.
      expect(_panes(tester).single.renderIndicators, isFalse);
    },
  );

  testWidgets(
    'a render-class prop is overridden by the handle; a layout-class prop goes through the controller',
    (WidgetTester tester) async {
      final DiffEditorLayoutController layout = DiffEditorLayoutController();
      addTearDown(layout.dispose);
      final DiffEditorOptionsHandle handle = DiffEditorOptionsHandle(
        options: DiffEditorOptions(renderIndicators: false),
      );
      addTearDown(handle.dispose);

      Widget build({required bool indicators, required bool sideBySide}) =>
          _host(
            SemiDiffEditor(
              originalText: _originalText,
              modifiedText: _modifiedText,
              renderSideBySide: sideBySide,
              useInlineViewWhenSpaceIsLimited: false,
              renderIndicators: indicators,
              layoutController: layout,
              diffOptionsHandle: handle,
            ),
          );

      await tester.pumpWidget(build(indicators: true, sideBySide: true));
      await tester.pump();
      // Upstream reads the shared options object: the handle wins over the
      // matching prop for the render class.
      expect(
        _panes(tester).every((DiffEditorPane p) => !p.renderIndicators),
        isTrue,
      );

      await tester.pumpWidget(build(indicators: true, sideBySide: false));
      await tester.pump();
      // The layout-class prop is re-configured onto the shared controller and
      // takes effect there (never through the handle).
      expect(layout.renderSideBySideOption, isFalse);
      expect(layout.renderSideBySide, isFalse);
      expect(_panes(tester), hasLength(1));
      expect(_panes(tester).single.renderIndicators, isFalse);
    },
  );
}
