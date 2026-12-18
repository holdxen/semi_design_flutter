// `MonacoDiffEditor.updateOptions(diffOptions: ...)` → mounted `SemiDiffEditor`,
// derived from upstream `bfbf12b35b9`:
//
//   * `diffEditorWidget.ts` `updateOptions(changedOptions)` forwards to the
//     shared observable `DiffEditorOptions` (`this._options.updateOptions(
//     changedOptions)`); features and the view model's compute autorun re-read
//     the options in place, the widget is never rebuilt by the host.
//   * `onDidUpdateDiff = Event.fromObservableLight(this._diffValue)`: fired when
//     a new diff state is committed (initial computation, content edit,
//     computation option change) — the facade and the widget therefore report
//     the same number of events for the same drives.
//   * `hideUnchangedRegionsFeature.ts` derives `_modifiedOutlineSource` from
//     `this._editors.modifiedModel.read(reader)`: after `setModel` the breadcrumb
//     source is built from the **new** modified model, not the widget's
//     `modifiedText` prop.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_pane.dart'
    show DiffEditorPane;

// A whitespace-only change: the default `ignoreTrimWhitespace: true` hides it,
// flipping the option produces one change — the inline layout exposes the
// recompute through its deleted-code view zones.
const String _originalText = 'a\nb\nc\nd\n  e\nf\ng\nh\ni\nj\nk\nl';
const String _modifiedText = 'a\nb\nc\nd\ne\nf\ng\nh\ni\nj\nk\nl';

const String _nextOriginalText = 'x\n  y\nz';
const String _nextModifiedText = 'x\n  y\nz2';

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 1000, height: 500, child: child),
    ),
  ),
);

Monaco _monaco() {
  final Monaco monaco = Monaco();
  addTearDown(monaco.dispose);
  return monaco;
}

({MonacoModel original, MonacoModel modified, MonacoDiffEditor diff}) _diff(
  String suffix,
) {
  final Monaco monaco = _monaco();
  final MonacoModel original = monaco.createModel(
    id: '$suffix-original.txt',
    text: _originalText,
  );
  final MonacoModel modified = monaco.createModel(
    id: '$suffix-modified.txt',
    text: _modifiedText,
  );
  final MonacoDiffEditor diff = monaco.createDiffEditor(
    original: original,
    modified: modified,
  );
  addTearDown(diff.dispose);
  return (original: original, modified: modified, diff: diff);
}

int _deletedCodeZones(WidgetTester tester) => tester
    .widget<DiffEditorPane>(find.byType(DiffEditorPane))
    .projection
    .deletedCodeZones
    .length;

void main() {
  group('updateOptions pushes computation options into the mounted widget', () {
    testWidgets('a computation option push recomputes in place', (
      WidgetTester tester,
    ) async {
      final ({
        MonacoModel original,
        MonacoModel modified,
        MonacoDiffEditor diff,
      })
      d = _diff('push1');
      int facadeUpdates = 0;
      d.diff.onDidUpdateDiff.addListener(() => facadeUpdates++);
      int widgetUpdates = 0;

      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: _originalText,
            modifiedText: _modifiedText,
            renderSideBySide: false,
            originalController: d.diff.originalController,
            modifiedController: d.diff.modifiedController,
            diffOptionsHandle: d.diff.diffOptionsHandle,
            onDidUpdateDiff: () => widgetUpdates++,
          ),
        ),
      );
      await tester.pump();
      expect(facadeUpdates, 1);
      expect(widgetUpdates, 1);
      expect(_deletedCodeZones(tester), 0);
      final Element element = tester.element(find.byType(SemiDiffEditor));

      // `diffEditorViewModel.ts` re-reads `ignoreTrimWhitespace` in its compute
      // autorun, and `diffEditorWidget.ts` forwards the option change to the
      // shared options object the widget is attached to.
      d.diff.updateOptions(
        diffOptions: d.diff.diffOptions.copyWith(ignoreTrimWhitespace: false),
      );
      await tester.pump();
      await tester.pump();

      // The mounted widget recomputed in place: the host never rebuilt it ...
      expect(tester.element(find.byType(SemiDiffEditor)), same(element));
      expect(_deletedCodeZones(tester), 1);
      // ... and both layers committed exactly one new diff state.
      expect(facadeUpdates, 2);
      expect(widgetUpdates, 2);
    });

    testWidgets('layout-only and editor-only options recompute neither layer', (
      WidgetTester tester,
    ) async {
      final ({
        MonacoModel original,
        MonacoModel modified,
        MonacoDiffEditor diff,
      })
      d = _diff('push2');
      int facadeUpdates = 0;
      d.diff.onDidUpdateDiff.addListener(() => facadeUpdates++);
      int widgetUpdates = 0;

      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: _originalText,
            modifiedText: _modifiedText,
            renderSideBySide: false,
            originalController: d.diff.originalController,
            modifiedController: d.diff.modifiedController,
            diffOptionsHandle: d.diff.diffOptionsHandle,
            onDidUpdateDiff: () => widgetUpdates++,
          ),
        ),
      );
      await tester.pump();
      expect(facadeUpdates, 1);
      expect(widgetUpdates, 1);

      // `renderSideBySide` is layout-only for the computation
      // (`diffEditorViewModel.ts` does not re-read it): the committed diff stays.
      d.diff.updateOptions(
        diffOptions: d.diff.diffOptions.copyWith(renderSideBySide: false),
      );
      await tester.pump();
      await tester.pump();
      expect(facadeUpdates, 1);
      expect(widgetUpdates, 1);
      expect(_deletedCodeZones(tester), 0);

      // The inner editors' own options (`IEditorOptions`) are not diff
      // computation inputs either.
      d.diff.updateOptions(
        options: d.diff.editorOptions.copyWith(readOnly: true),
      );
      await tester.pump();
      await tester.pump();
      expect(facadeUpdates, 1);
      expect(widgetUpdates, 1);
    });

    testWidgets('a content edit commits one diff state in both layers', (
      WidgetTester tester,
    ) async {
      final ({
        MonacoModel original,
        MonacoModel modified,
        MonacoDiffEditor diff,
      })
      d = _diff('push3');
      int facadeUpdates = 0;
      d.diff.onDidUpdateDiff.addListener(() => facadeUpdates++);
      int widgetUpdates = 0;

      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: _originalText,
            modifiedText: _modifiedText,
            renderSideBySide: false,
            originalController: d.diff.originalController,
            modifiedController: d.diff.modifiedController,
            diffOptionsHandle: d.diff.diffOptionsHandle,
            onDidUpdateDiff: () => widgetUpdates++,
          ),
        ),
      );
      await tester.pump();
      expect(facadeUpdates, 1);
      expect(widgetUpdates, 1);

      d.diff.modifiedController.value = _modifiedText.replaceFirst('e', '  eX');
      await tester.pump();
      await tester.pump();
      expect(facadeUpdates, 2);
      expect(widgetUpdates, 2);
      expect(_deletedCodeZones(tester), 1);
    });

    testWidgets('setModel commits one diff state in both layers', (
      WidgetTester tester,
    ) async {
      final ({
        MonacoModel original,
        MonacoModel modified,
        MonacoDiffEditor diff,
      })
      d = _diff('push4');
      int facadeUpdates = 0;
      d.diff.onDidUpdateDiff.addListener(() => facadeUpdates++);
      int widgetUpdates = 0;

      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: _originalText,
            modifiedText: _modifiedText,
            originalController: d.diff.originalController,
            modifiedController: d.diff.modifiedController,
            diffOptionsHandle: d.diff.diffOptionsHandle,
            onDidUpdateDiff: () => widgetUpdates++,
          ),
        ),
      );
      await tester.pump();
      expect(facadeUpdates, 1);
      expect(widgetUpdates, 1);

      // `DiffEditorWidget.setModel` replaces the view model (one computation)
      // and re-points the inner editors' models (`MonacoEditorChange.model`),
      // which triggers exactly one widget rebuild.
      final Monaco monaco = _monaco();
      final MonacoModel a2 = monaco.createModel(
        id: 'push4-a2.txt',
        text: _nextOriginalText,
      );
      final MonacoModel b2 = monaco.createModel(
        id: 'push4-b2.txt',
        text: _nextModifiedText,
      );
      d.diff.setModel(a2, b2);
      await tester.pump();
      await tester.pump();

      expect(d.diff.getModel().original, same(a2));
      expect(d.diff.getModel().modified, same(b2));
      expect(facadeUpdates, 2);
      expect(widgetUpdates, 2);
    });
  });

  group('breadcrumb source follows setModel', () {
    testWidgets('the factory receives the new modified model, not the prop', (
      WidgetTester tester,
    ) async {
      final ({
        MonacoModel original,
        MonacoModel modified,
        MonacoDiffEditor diff,
      })
      d = _diff('br1');
      final List<String> factoryTexts = <String>[];
      setBreadcrumbsSourceFactory((Document document, String languageId) {
        factoryTexts.add(document.getValue());
        return DocumentSymbolBreadcrumbsSource(const <DocumentSymbol>[]);
      });
      addTearDown(() => setBreadcrumbsSourceFactory(null));

      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            // The props stay at the old pair — a host does not rebuild the widget
            // on `setModel`; the source must follow the inner editors' models.
            originalText: _originalText,
            modifiedText: _modifiedText,
            originalController: d.diff.originalController,
            modifiedController: d.diff.modifiedController,
            diffOptionsHandle: d.diff.diffOptionsHandle,
          ),
        ),
      );
      await tester.pump();
      expect(factoryTexts, <String>[_modifiedText]);

      final Monaco monaco = _monaco();
      final MonacoModel a2 = monaco.createModel(
        id: 'br1-a2.txt',
        text: _nextOriginalText,
      );
      final MonacoModel b2 = monaco.createModel(
        id: 'br1-b2.txt',
        text: _nextModifiedText,
      );
      d.diff.setModel(a2, b2);
      await tester.pump();
      await tester.pump();

      // Upstream `_modifiedOutlineSource` derives from
      // `this._editors.modifiedModel.read(reader)`; the resolved source sees the
      // new model's text even though the `modifiedText` prop still has the old
      // text.
      expect(factoryTexts, <String>[_modifiedText, _nextModifiedText]);
      expect(factoryTexts.last, isNot(_modifiedText));
      expect(d.diff.getModel().modified, same(b2));
      expect(d.diff.modifiedController.model, same(b2.document));
    });
  });

  group('updateOptions partitions render-class and layout-class options', () {
    testWidgets(
      'render-class re-renders in place; layout-class goes through the controller',
      (WidgetTester tester) async {
        // Wide enough for the 1000px host (the default surface is 800x600), so
        // the side-by-side layout stays above the 900 breakpoint.
        final view = TestWidgetsFlutterBinding.ensureInitialized()
            .platformDispatcher
            .views
            .first;
        view.physicalSize = const Size(1200, 800);
        view.devicePixelRatio = 1.0;
        addTearDown(() {
          view.resetPhysicalSize();
          view.resetDevicePixelRatio();
        });

        final ({
          MonacoModel original,
          MonacoModel modified,
          MonacoDiffEditor diff,
        })
        d = _diff('push5');
        int facadeUpdates = 0;
        d.diff.onDidUpdateDiff.addListener(() => facadeUpdates++);
        await tester.pumpWidget(
          _host(
            SemiDiffEditor(
              originalText: _originalText,
              modifiedText: _modifiedText,
              renderSideBySide: true,
              useInlineViewWhenSpaceIsLimited: false,
              originalController: d.diff.originalController,
              modifiedController: d.diff.modifiedController,
              // The shared width-based layout state, like the facade's own
              // `createDiffEditor` widget uses it.
              layoutController: d.diff.layoutController,
              diffOptionsHandle: d.diff.diffOptionsHandle,
            ),
          ),
        );
        await tester.pump();
        final Element element = tester.element(find.byType(SemiDiffEditor));
        expect(find.byType(DiffEditorPane), findsNWidgets(2));
        expect(d.diff.layoutController.renderSideBySideOption, isTrue);
        expect(d.diff.layoutController.renderSideBySide, isTrue);
        expect(
          tester
              .widgetList<DiffEditorPane>(find.byType(DiffEditorPane))
              .every((DiffEditorPane pane) => pane.renderIndicators),
          isTrue,
        );
        expect(facadeUpdates, 1);

        // `diffEditor.renderIndicators` is render-only: `diffEditorWidget.ts`
        // forwards it to the shared options object, the mounted widget
        // re-renders without a host rebuild, no diff state is committed and the
        // layout does not move.
        d.diff.updateOptions(
          diffOptions: d.diff.diffOptions.copyWith(renderIndicators: false),
        );
        await tester.pump();
        await tester.pump();
        expect(tester.element(find.byType(SemiDiffEditor)), same(element));
        expect(facadeUpdates, 1);
        expect(d.diff.layoutController.renderSideBySide, isTrue);
        expect(find.byType(DiffEditorPane), findsNWidgets(2));
        expect(
          tester
              .widgetList<DiffEditorPane>(find.byType(DiffEditorPane))
              .every((DiffEditorPane pane) => !pane.renderIndicators),
          isTrue,
        );

        // `diffEditor.renderSideBySide` is layout-class: the facade applies it
        // to the shared `DiffEditorLayoutController` (the widget reads the
        // effective layout from there), not through the handle.
        d.diff.updateOptions(
          diffOptions: d.diff.diffOptions.copyWith(renderSideBySide: false),
        );
        await tester.pump();
        expect(d.diff.layoutController.renderSideBySide, isFalse);
        expect(find.byType(DiffEditorPane), findsOneWidget);
        expect(
          tester
              .widget<DiffEditorPane>(find.byType(DiffEditorPane))
              .renderIndicators,
          isFalse,
        );
        expect(facadeUpdates, 1);
        expect(tester.element(find.byType(SemiDiffEditor)), same(element));

        // The layout option lives on the controller only; the handle still
        // carries the last full options object, but the widget never applies a
        // layout field from it a second time.
        expect(d.diff.layoutController.renderSideBySideOption, isFalse);
      },
    );
  });
}
