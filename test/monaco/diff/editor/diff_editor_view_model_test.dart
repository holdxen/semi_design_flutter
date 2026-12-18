// `DiffEditorViewModel` async semantics, derived from upstream `bfbf12b35b9`
// `src/vs/editor/browser/widget/diffEditor/diffEditorViewModel.ts`:
//
//   * `_isDiffUpToDate` starts `false` and only flips to `true` when an
//     `IDocumentDiffProvider.computeDiff` result is committed;
//   * `waitForDiff()` is `waitForState(this.isDiffUpToDate, s => s)` — it waits
//     for the in-flight computation (and for any recompute scheduled while it
//     is pending);
//   * content changes set `_isDiffUpToDate = false` and schedule a recompute
//     (`RunOnceScheduler(200)` upstream; a coalesced microtask in the port);
//   * the computation autorun re-reads `ignoreTrimWhitespace`,
//     `maxComputationTimeMs` and `showMoves`, so only those option changes
//     invalidate the diff; layout-only options do not;
//   * the provider's `onDidChange` invalidates and recomputes.

import 'dart:async';

import 'package:flutter/foundation.dart' show ChangeNotifier, Listenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/diff/lines_diff_computer.dart'
    show MovedText;
import 'package:semi_design_flutter/src/monaco/diff/range_mapping.dart';

class _EmitNotifier extends ChangeNotifier {
  void emit() => notifyListeners();
}

/// A provider whose computations resolve only when the test says so.
class _ManualProvider implements IDocumentDiffProvider {
  final List<Completer<DocumentDiff>> pending = <Completer<DocumentDiff>>[];
  final List<IDocumentDiffProviderOptions> requests =
      <IDocumentDiffProviderOptions>[];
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
    requests.add(options);
    final Completer<DocumentDiff> completer = Completer<DocumentDiff>();
    pending.add(completer);
    return completer.future;
  }

  void completeNext([DocumentDiff? result]) {
    pending.removeAt(0).complete(result ?? _result());
  }

  void emitChange() => notifier.emit();

  void dispose() => notifier.dispose();
}

DocumentDiff _result() => DocumentDiff(
  identical: false,
  quitEarly: false,
  changes: <DetailedLineRangeMapping>[
    DetailedLineRangeMapping(
      LineRange(2, 2),
      LineRange(2, 3),
      <RangeMapping>[RangeMapping(Range(2, 1, 2, 1), Range(2, 1, 2, 3))],
    ),
  ],
  moves: const <MovedText>[],
);

({Monaco monaco, MonacoModel original, MonacoModel modified}) _models(
  String suffix,
) {
  final Monaco monaco = Monaco();
  addTearDown(monaco.dispose);
  return (
    monaco: monaco,
    original: monaco.createModel(id: '$suffix-original.txt', text: 'a\nc'),
    modified: monaco.createModel(id: '$suffix-modified.txt', text: 'a\nb\nc'),
  );
}

DiffEditorViewModel _viewModel(
  ({Monaco monaco, MonacoModel original, MonacoModel modified}) models,
  _ManualProvider provider, {
  DiffEditorOptions? options,
}) {
  final DiffEditorViewModel viewModel = DiffEditorViewModel(
    model: DiffEditorModel(
      original: models.original,
      modified: models.modified,
    ),
    diffProvider: provider,
    options: options ?? DiffEditorOptions(),
  );
  addTearDown(viewModel.dispose);
  addTearDown(provider.dispose);
  return viewModel;
}

Future<void> _flush() => Future<void>.delayed(Duration.zero);

void main() {
  test('waitForDiff awaits the in-flight provider computation', () async {
    final ({Monaco monaco, MonacoModel original, MonacoModel modified}) models =
        _models('vm1');
    final _ManualProvider provider = _ManualProvider();
    final DiffEditorViewModel viewModel = _viewModel(models, provider);
    int updates = 0;
    viewModel.onDidUpdateDiff.addListener(() => updates++);

    expect(viewModel.isDiffUpToDate, isFalse);
    await _flush();
    expect(provider.pending, hasLength(1));

    bool done = false;
    final Future<void> waiting = viewModel.waitForDiff().then((_) {
      done = true;
    });
    await _flush();
    expect(done, isFalse);
    expect(viewModel.diff, isNull);

    provider.completeNext();
    await waiting;
    expect(done, isTrue);
    expect(viewModel.isDiffUpToDate, isTrue);
    expect(viewModel.diff, isNotNull);
    expect(viewModel.diff!.mappings, hasLength(1));
    expect(updates, 1);

    // Already up to date: the future completes immediately.
    await viewModel.waitForDiff();
    expect(updates, 1);
  });

  test('content change invalidates and waitForDiff waits for the recompute',
      () async {
    final ({Monaco monaco, MonacoModel original, MonacoModel modified}) models =
        _models('vm2');
    final _ManualProvider provider = _ManualProvider();
    final DiffEditorViewModel viewModel = _viewModel(models, provider);
    int updates = 0;
    viewModel.onDidUpdateDiff.addListener(() => updates++);

    await _flush();
    provider.completeNext();
    await viewModel.waitForDiff();
    expect(updates, 1);
    expect(viewModel.isDiffUpToDate, isTrue);

    // `_register(model.modified.onDidChangeContent(...))`: a content change
    // clears `_isDiffUpToDate` and schedules the recompute.
    models.modified.document.setValue('a\nb\nc\nd');
    expect(viewModel.isDiffUpToDate, isFalse);
    await _flush();
    expect(provider.pending, hasLength(1));

    bool done = false;
    final Future<void> waiting = viewModel.waitForDiff().then((_) {
      done = true;
    });
    await _flush();
    expect(done, isFalse);
    provider.completeNext();
    await waiting;
    expect(done, isTrue);
    expect(viewModel.isDiffUpToDate, isTrue);
    expect(updates, 2);
  });

  test('consecutive content changes coalesce into one computation', () async {
    final ({Monaco monaco, MonacoModel original, MonacoModel modified}) models =
        _models('vm3');
    final _ManualProvider provider = _ManualProvider();
    final DiffEditorViewModel viewModel = _viewModel(models, provider);
    int updates = 0;
    viewModel.onDidUpdateDiff.addListener(() => updates++);

    await _flush();
    provider.completeNext();
    await viewModel.waitForDiff();
    expect(updates, 1);

    models.modified.document.setValue('a\nb\nc\nd');
    models.modified.document.setValue('a\nb\nc\nd\ne');
    await _flush();
    // `RunOnceScheduler`: one computation for the whole burst.
    expect(provider.pending, hasLength(1));
    provider.completeNext();
    await viewModel.waitForDiff();
    expect(updates, 2);
  });

  test('only computation options invalidate the diff', () async {
    final ({Monaco monaco, MonacoModel original, MonacoModel modified}) models =
        _models('vm4');
    final _ManualProvider provider = _ManualProvider();
    final DiffEditorOptions initialOptions = DiffEditorOptions();
    final DiffEditorViewModel viewModel = _viewModel(
      models,
      provider,
      options: initialOptions,
    );
    int updates = 0;
    viewModel.onDidUpdateDiff.addListener(() => updates++);

    await _flush();
    provider.completeNext();
    await viewModel.waitForDiff();
    expect(updates, 1);
    expect(provider.requests.single.ignoreTrimWhitespace, isTrue);

    // `diffEditorViewModel.ts` reads `ignoreTrimWhitespace` in the autorun.
    viewModel.updateOptions(
      options: initialOptions.copyWith(ignoreTrimWhitespace: false),
    );
    expect(viewModel.isDiffUpToDate, isFalse);
    await _flush();
    expect(provider.pending, hasLength(1));
    expect(provider.requests.last.ignoreTrimWhitespace, isFalse);
    provider.completeNext();
    await viewModel.waitForDiff();
    expect(updates, 2);

    // Layout-only options re-render without recomputing:
    // `renderSideBySide` is not read by the computation (only by `showMoves`,
    // which stays off here).
    viewModel.updateOptions(
      options: initialOptions.copyWith(
        renderSideBySide: false,
        ignoreTrimWhitespace: false,
      ),
    );
    expect(viewModel.isDiffUpToDate, isTrue);
    await _flush();
    expect(provider.pending, isEmpty);
  });

  test('the provider onDidChange invalidates and recomputes', () async {
    final ({Monaco monaco, MonacoModel original, MonacoModel modified}) models =
        _models('vm5');
    final _ManualProvider provider = _ManualProvider();
    final DiffEditorViewModel viewModel = _viewModel(models, provider);
    int updates = 0;
    viewModel.onDidUpdateDiff.addListener(() => updates++);

    await _flush();
    provider.completeNext();
    await viewModel.waitForDiff();
    expect(updates, 1);

    provider.emitChange();
    expect(viewModel.isDiffUpToDate, isFalse);
    await _flush();
    expect(provider.pending, hasLength(1));
    provider.completeNext();
    await viewModel.waitForDiff();
    expect(updates, 2);
  });

  test('dispose cancels the pending computation and the update event',
      () async {
    final ({Monaco monaco, MonacoModel original, MonacoModel modified}) models =
        _models('vm6');
    final _ManualProvider provider = _ManualProvider();
    final DiffEditorViewModel viewModel = _viewModel(models, provider);
    int updates = 0;
    viewModel.onDidUpdateDiff.addListener(() => updates++);

    await _flush();
    expect(provider.pending, hasLength(1));
    viewModel.dispose();
    // `waitForDiff` on a disposed view model completes instead of hanging.
    await viewModel.waitForDiff();

    provider.completeNext();
    await _flush();
    expect(updates, 0);
    expect(viewModel.isDiffUpToDate, isFalse);
  });

  test('a provider failure surfaces through waitForDiff', () async {
    final ({Monaco monaco, MonacoModel original, MonacoModel modified}) models =
        _models('vm7');
    final _ManualProvider provider = _ManualProvider();
    final DiffEditorViewModel viewModel = _viewModel(models, provider);

    await _flush();
    provider.pending.single.completeError(StateError('provider failed'));
    await expectLater(viewModel.waitForDiff(), throwsStateError);
    expect(viewModel.isDiffUpToDate, isFalse);
  });
}
