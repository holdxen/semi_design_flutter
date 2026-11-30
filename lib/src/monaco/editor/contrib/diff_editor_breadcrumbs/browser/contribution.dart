// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/diff_editor_breadcrumbs/browser/contribution.ts
// (74 lines). Translated 1:1. Do not refactor.
//
// Adaptations: private TS types (`IReader`, factory signature) are carried as
// `Object?`/dynamic; the module-level factory registration is a function.
// ---------------------------------------------------------------------------

import '../../../../base/common/arrays.dart' show compareBy, numberComparator, reverseOrder;
import '../../../../base/common/event.dart' show Emitter;
import '../../../../base/common/lifecycle.dart' show Disposable, DisposableStore;
import '../../../../base/common/observable.dart'
    show autorunWithStore, observableSignalFromEvent;
import '../../../../base/common/cancellation.dart' show CancellationTokenSource;
import '../../../browser/widget/diff_editor/features/hide_unchanged_regions_feature.dart'
    show HideUnchangedRegionsFeature;
import '../../../browser/widget/diff_editor/utils.dart'
    show DisposableCancellationTokenSource;
import '../../../common/core/ranges/line_range.dart' show LineRange;

/// 1:1: `class DiffEditorBreadcrumbsSource`.
class DiffEditorBreadcrumbsSource extends Disposable {
  DiffEditorBreadcrumbsSource(
    this._textModel,
    this._languageFeaturesService,
    this._outlineModelService,
  ) : super() {
    final Object documentSymbolProviderChanged = observableSignalFromEvent(
      'documentSymbolProvider.onDidChange',
      (_languageFeaturesService as dynamic).documentSymbolProvider.onDidChange,
    );

    final Object textModelChanged = observableSignalFromEvent(
      '_textModel.onDidChangeContent',
      Emitter<void>().event,
    );

    register(autorunWithStore((dynamic reader, DisposableStore store) {
      (documentSymbolProviderChanged as dynamic).read(reader);
      (textModelChanged as dynamic).read(reader);
      final CancellationTokenSource src =
          store.add(DisposableCancellationTokenSource());
      () async {
        final Object model = await (_outlineModelService as dynamic)
            .getOrCreate(_textModel, src.token) as Object;
        if (store.isDisposed) return;
        currentModel.set(model, null);
      }();
    }));
  }

  final Object _textModel;
  final Object _languageFeaturesService;
  final Object _outlineModelService;

  static const String ID = 'editor.contrib.diffEditorBreadcrumbs';

  /// 1:1: `private readonly currentModel` (exposed for replay).
  final _CurrentModel currentModel = _CurrentModel();

  /// 1:1: `getBreadcrumbItems`.
  List<Map<String, Object?>> getBreadcrumbItems(
      LineRange startRange, Object? reader) {
    final Object? m = currentModel.read(reader);
    if (m == null) return <Map<String, Object?>>[];
    final List<dynamic> symbols = (m as dynamic).asListOfDocumentSymbols() as List<dynamic>;
    final List<dynamic> filtered = symbols.where((dynamic s) {
      final int start = (s.range as dynamic).startLineNumber as int;
      final int end = (s.range as dynamic).endLineNumber as int;
      return startRange.contains(start) && !startRange.contains(end);
    }).toList();
    filtered.sort(reverseOrder<dynamic>(compareBy<dynamic, int>(
        (dynamic s) => ((s.range as dynamic).endLineNumber as int) -
            ((s.range as dynamic).startLineNumber as int),
        numberComparator)));
    return filtered
        .map((dynamic s) => <String, Object?>{
              'name': s.name,
              'kind': s.kind,
              'startLineNumber': (s.range as dynamic).startLineNumber,
            })
        .toList();
  }

  /// 1:1: `getAt`.
  List<Map<String, Object?>> getAt(num lineNumber, Object? reader) {
    final Object? m = currentModel.read(reader);
    if (m == null) return <Map<String, Object?>>[];
    final List<dynamic> symbols = (m as dynamic).asListOfDocumentSymbols() as List<dynamic>;
    final List<dynamic> filtered = symbols.where((dynamic s) {
      return LineRange(
              (s.range as dynamic).startLineNumber as int,
              (s.range as dynamic).endLineNumber as int)
          .contains(lineNumber.toInt());
    }).toList();
    if (filtered.isEmpty) return <Map<String, Object?>>[];
    filtered.sort(reverseOrder<dynamic>(compareBy<dynamic, int>(
        (dynamic s) => ((s.range as dynamic).endLineNumber as int) -
            ((s.range as dynamic).startLineNumber as int),
        numberComparator)));
    return filtered
        .map((dynamic s) => <String, Object?>{
              'name': s.name,
              'kind': s.kind,
              'startLineNumber': (s.range as dynamic).startLineNumber,
            })
        .toList();
  }
}

/// Small carrier mirroring the observable used for the outline model.
class _CurrentModel {
  Object? _value;
  Object? read(Object? reader) => _value;
  void set(Object? value, Object? tx) => _value = value;
}

/// 1:1: module-level factory registration.
void registerDiffEditorBreadcrumbs() {
  HideUnchangedRegionsFeature.setBreadcrumbsSourceFactory((Object? model) =>
      DiffEditorBreadcrumbsSource(model!, Object(), Object()) as dynamic);
}
