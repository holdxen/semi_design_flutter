// `MonacoDiffEditor` dynamic-model API, derived from upstream `bfbf12b35b9`
// `src/vs/editor/browser/widget/diffEditor/diffEditorWidget.ts`:
//
//   * `getModel()` returns the current `IDiffEditorModel`;
//   * `setModel(model)` swaps both inner editors' models
//     (`_editors.original.setModel(vm.model.original)` /
//     `_editors.modified.setModel(vm.model.modified)`), replaces the
//     `DiffEditorViewModel` (`createViewModel(model)`) and fires
//     `onDidChangeModel` (`Event.fromObservableLight(this._diffModel)`);
//   * `setDiffModel(viewModel)` adopts a `RefCounted<IDiffEditorViewModel>`;
//   * `onDidUpdateDiff` is `Event.fromObservableLight(this._diffValue)` and
//     fires whenever the view model commits a new diff;
//   * `waitForDiff()` awaits `DiffEditorViewModel.waitForDiff()`
//     (`waitForState(isDiffUpToDate)`);
//   * `updateOptions` re-reads the options the computation depends on
//     (`diffEditorViewModel.ts` autorun) — layout-only changes do not
//     recompute.
//
// The hosting `SemiDiffEditor` follows `setModel` through the inner editors'
// `MonacoEditorChange.model` notification (its panes are real inner editors over
// the model documents).

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart'
    show MonacoEditorView, SemiDiffEditor;
import 'package:semi_design_flutter/src/monaco/diff/lines_diff_computer.dart'
    show MovedText;
import 'package:semi_design_flutter/src/monaco/diff/range_mapping.dart'
    show DetailedLineRangeMapping, RangeMapping;

Widget _host(Widget child, {double width = 1200, double height = 420}) =>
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

Monaco _monaco() {
  final Monaco monaco = Monaco();
  addTearDown(monaco.dispose);
  return monaco;
}

({MonacoModel original, MonacoModel modified, MonacoDiffEditor diff}) _diff(
  String suffix, {
  String originalText = 'a\nc',
  String modifiedText = 'a\nb\nc',
}) {
  final Monaco monaco = _monaco();
  final MonacoModel original = monaco.createModel(
    id: '$suffix-original.txt',
    text: originalText,
  );
  final MonacoModel modified = monaco.createModel(
    id: '$suffix-modified.txt',
    text: modifiedText,
  );
  final MonacoDiffEditor diff = monaco.createDiffEditor(
    original: original,
    modified: modified,
  );
  addTearDown(diff.dispose);
  return (original: original, modified: modified, diff: diff);
}

Future<void> _flush() => Future<void>.delayed(Duration.zero);

class _EmitNotifier extends ChangeNotifier {
  void emit() => notifyListeners();
}

/// A provider whose computations resolve only when the test says so.
class _ManualProvider implements IDocumentDiffProvider {
  final List<Completer<DocumentDiff>> pending = <Completer<DocumentDiff>>[];
  final _EmitNotifier notifier = _EmitNotifier();

  @override
  Listenable get onDidChange => notifier;

  @override
  Future<DocumentDiff> computeDiff(
    DiffTextModel original,
    DiffTextModel modified,
    IDocumentDiffProviderOptions options, [
    CancellationToken? cancellationToken,
  ]) {
    final Completer<DocumentDiff> completer = Completer<DocumentDiff>();
    pending.add(completer);
    return completer.future;
  }

  void completeNext([DocumentDiff? result]) {
    pending.removeAt(0).complete(
      result ??
          DocumentDiff(
            identical: false,
            quitEarly: false,
            changes: <DetailedLineRangeMapping>[
              DetailedLineRangeMapping(
                LineRange(2, 2),
                LineRange(2, 3),
                <RangeMapping>[
                  RangeMapping(Range(2, 1, 2, 1), Range(2, 1, 2, 3)),
                ],
              ),
            ],
            moves: const <MovedText>[],
          ),
    );
  }

  void dispose() => notifier.dispose();
}

void main() {
  group('getModel / setModel', () {
    test('setModel swaps both models, their controllers and the view model',
        () async {
      final ({MonacoModel original, MonacoModel modified, MonacoDiffEditor diff})
      d = _diff('f1');
      int modelChanges = 0;
      d.diff.onDidChangeModel.addListener(() => modelChanges++);
      int diffUpdates = 0;
      d.diff.onDidUpdateDiff.addListener(() => diffUpdates++);

      expect(d.diff.getModel().original, same(d.original));
      expect(d.diff.getModel().modified, same(d.modified));
      await d.diff.waitForDiff();
      expect(diffUpdates, 1);
      expect(d.diff.getLineChanges(), hasLength(1));

      final Monaco monaco = _monaco();
      final MonacoModel a2 = monaco.createModel(id: 'f1-next-o.txt', text: 'x\ny');
      final MonacoModel b2 = monaco.createModel(id: 'f1-next-m.txt', text: 'x\nz');

      d.diff.setModel(a2, b2);
      expect(modelChanges, 1);
      expect(d.diff.getModel().original, same(a2));
      expect(d.diff.getModel().modified, same(b2));
      // `_editors.original.setModel` / `_editors.modified.setModel`.
      expect(d.diff.originalController.model, same(a2.document));
      expect(d.diff.modifiedController.model, same(b2.document));
      expect(d.diff.originalController.value, 'x\ny');
      expect(d.diff.modifiedController.value, 'x\nz');
      // The synchronous result readers read the inner editors' new documents.
      expect(d.diff.getLineChanges(), hasLength(1));
      expect(d.diff.getDiffComputationResult()!.changes2.single.original.startLineNumber, 2);

      await d.diff.waitForDiff();
      expect(diffUpdates, 2);
      expect(modelChanges, 1);
    });

    test('setModel with the same pair is a no-op', () async {
      final ({MonacoModel original, MonacoModel modified, MonacoDiffEditor diff})
      d = _diff('f2');
      int modelChanges = 0;
      d.diff.onDidChangeModel.addListener(() => modelChanges++);
      await d.diff.waitForDiff();
      d.diff.setModel(d.original, d.modified);
      expect(modelChanges, 0);
      expect(d.diff.getModel().original, same(d.original));
    });
  });

  group('onDidUpdateDiff', () {
    test('fires for the initial computation and for a content edit', () async {
      final ({MonacoModel original, MonacoModel modified, MonacoDiffEditor diff})
      d = _diff('f3');
      int updates = 0;
      d.diff.onDidUpdateDiff.addListener(() => updates++);
      expect(updates, 0);
      await d.diff.waitForDiff();
      expect(updates, 1);

      // An edit inside the modified inner editor is
      // `model.modified.onDidChangeContent` upstream, which invalidates the
      // diff and schedules the recompute.
      expect(d.diff.modifiedController.model, same(d.modified.document));
      int docChanges = 0;
      d.modified.document.addContentListener((_) => docChanges++);
      d.diff.modifiedController.value = 'a\nb\nc\nd';
      await _flush();
      // The document's content event reaches the view model, which invalidates
      // the diff synchronously.
      expect(docChanges, 1);
      expect(d.diff.getLineChanges(), isNotEmpty);
      await d.diff.waitForDiff();
      expect(updates, 2);
      // The insertion of `b` and the appended `d` line.
      expect(d.diff.getLineChanges(), isNotEmpty);
    });

    test('updateOptions recomputes only for computation options', () async {
      final ({MonacoModel original, MonacoModel modified, MonacoDiffEditor diff})
      d = _diff('f4');
      int updates = 0;
      d.diff.onDidUpdateDiff.addListener(() => updates++);
      await d.diff.waitForDiff();
      expect(updates, 1);

      // `diffEditorViewModel.ts` reads `ignoreTrimWhitespace`,
      // `maxComputationTimeMs` and `showMoves` in its autorun.
      d.diff.updateOptions(
        diffOptions: d.diff.diffOptions.copyWith(ignoreTrimWhitespace: false),
      );
      await d.diff.waitForDiff();
      expect(updates, 2);

      // Layout-only option: re-render, no recompute.
      d.diff.updateOptions(
        diffOptions: d.diff.diffOptions.copyWith(renderSideBySide: false),
      );
      await d.diff.waitForDiff();
      expect(updates, 2);
    });

    test('a diffAlgorithm change reaches the provider and recomputes', () async {
      final ({MonacoModel original, MonacoModel modified, MonacoDiffEditor diff})
      d = _diff('f5');
      int updates = 0;
      d.diff.onDidUpdateDiff.addListener(() => updates++);
      await d.diff.waitForDiff();
      expect(updates, 1);

      // `diffProviderFactoryService.ts` creates one provider per algorithm; the
      // port's provider keeps the algorithm as a mutable option and fires
      // `onDidChange`.
      d.diff.updateOptions(
        diffOptions: d.diff.diffOptions.copyWith(
          diffAlgorithm: DiffAlgorithm.legacy,
        ),
      );
      await d.diff.waitForDiff();
      expect(updates, 2);
    });
  });

  group('setDiffModel', () {
    test('adopts a caller-owned view model and waits for its computation',
        () async {
      final ({MonacoModel original, MonacoModel modified, MonacoDiffEditor diff})
      d = _diff('f6');
      int modelChanges = 0;
      d.diff.onDidChangeModel.addListener(() => modelChanges++);
      int updates = 0;
      d.diff.onDidUpdateDiff.addListener(() => updates++);
      await d.diff.waitForDiff();

      final _ManualProvider provider = _ManualProvider();
      addTearDown(provider.dispose);
      final DiffEditorViewModel viewModel = DiffEditorViewModel(
        model: DiffEditorModel(
          original: d.diff.original,
          modified: d.diff.modified,
        ),
        diffProvider: provider,
        options: d.diff.diffOptions,
      );
      addTearDown(viewModel.dispose);
      d.diff.setDiffModel(viewModel);
      // `_diffModelSrc.set` fires `onDidChangeModel`.
      expect(modelChanges, 1);

      bool done = false;
      final Future<void> waiting = d.diff.waitForDiff().then((_) {
        done = true;
      });
      await _flush();
      expect(done, isFalse);
      expect(provider.pending, hasLength(1));
      provider.completeNext();
      await waiting;
      expect(done, isTrue);
      expect(updates, 2);
      // The adopted models are the facade's own models here.
      expect(d.diff.getModel().original, same(d.original));
      expect(d.diff.getModel().modified, same(d.modified));
    });

    test('rejects view models that are not built over MonacoModel', () async {
      final ({MonacoModel original, MonacoModel modified, MonacoDiffEditor diff})
      d = _diff('f7');
      final _ManualProvider provider = _ManualProvider();
      addTearDown(provider.dispose);
      final FakeTextModel fakeOriginal = FakeTextModel(
        d.original.document,
        'x',
      );
      final FakeTextModel fakeModified = FakeTextModel(
        d.modified.document,
        'y',
      );
      final DiffEditorViewModel viewModel = DiffEditorViewModel(
        model: DiffEditorModel(original: fakeOriginal, modified: fakeModified),
        diffProvider: provider,
        options: d.diff.diffOptions,
      );
      addTearDown(viewModel.dispose);
      expect(
        () => d.diff.setDiffModel(viewModel),
        throwsArgumentError,
      );
    });
  });

  testWidgets('a hosting SemiDiffEditor follows MonacoDiffEditor.setModel',
      (WidgetTester tester) async {
    final Monaco monaco = _monaco();
    final MonacoModel a1 = monaco.createModel(id: 'w-a1.txt', text: 'a\nc');
    final MonacoModel b1 = monaco.createModel(
      id: 'w-b1.txt',
      text: 'a\nb\nc',
    );
    final MonacoDiffEditor diff = monaco.createDiffEditor(
      original: a1,
      modified: b1,
    );
    await tester.pumpWidget(
      _host(
        SemiDiffEditor(
          originalText: 'a\nc',
          modifiedText: 'a\nb\nc',
          originalController: diff.originalController,
          modifiedController: diff.modifiedController,
        ),
      ),
    );
    await tester.pump();

    List<MonacoEditorView> panes() => tester
        .widgetList<MonacoEditorView>(find.byType(MonacoEditorView))
        .toList();
    Set<Document> renderedDocuments() =>
        panes().map((MonacoEditorView view) => view.document).toSet();
    expect(renderedDocuments(), contains(b1.document));

    final MonacoModel a2 = monaco.createModel(id: 'w-a2.txt', text: 'x\ny');
    final MonacoModel b2 = monaco.createModel(id: 'w-b2.txt', text: 'x\nz');
    diff.setModel(a2, b2);
    // The inner controllers report `MonacoEditorChange.model`; the widget
    // coalesces the rebuild into the next frame.
    await tester.pump();
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(diff.getModel().original, same(a2));
    expect(diff.originalController.model, same(a2.document));
    expect(diff.modifiedController.model, same(b2.document));
    // The pane projections were rebuilt over the new model documents: the
    // rendered modified pane now shows `b2`, not the previous `b1`.
    expect(renderedDocuments(), contains(b2.document));
    expect(renderedDocuments(), isNot(contains(b1.document)));
    await diff.waitForDiff();
    expect(diff.getLineChanges(), hasLength(1));
  });
}

/// A non-`MonacoModel` `DiffTextModel`, used to check the documented
/// `setDiffModel` contract.
class FakeTextModel implements DiffTextModel {
  FakeTextModel(this.document, this.id);

  @override
  final Document document;

  @override
  final String id;

  @override
  bool get isDisposed => false;
}
