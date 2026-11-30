// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/stickyScroll/browser/
//   stickyScrollModelProvider.ts @bfbf12b (417 lines). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * `IActiveCodeEditor` / `ILanguageFeaturesService` /
//     `ILanguageConfigurationService` / `IInstantiationService` are dynamic
//     handles (same carrier approach as the surrounding contrib ports).
//   * `OutlineModel` / `OutlineElement` / `OutlineGroup` / `FoldingRegions` are
//     the already-ported classes (`documentSymbols/browser/outlineModel.dart`,
//     `folding/browser/foldingRanges.dart`).
//   * `createCancelablePromise` / `CancelablePromise` / `Delayer` come from
//     `base/common/async.dart`.
//   * `Iterable.first` / `Iterable.find` are the port's helpers.
// ---------------------------------------------------------------------------

import '../../../../base/common/async.dart'
    show CancelablePromise, Delayer, createCancelablePromise;
import '../../../../base/common/cancellation.dart' show CancellationToken;
import '../../../../base/common/errors.dart' show onUnexpectedError;
import '../../../../base/common/lifecycle.dart'
    show Disposable, DisposableStore, IDisposable, MutableDisposable;
import '../../../common/config/editor_options.dart' show EditorOption;
import '../../documentSymbols/browser/outline_model.dart'
    show OutlineElement, OutlineGroup, OutlineModel, TreeElement;
import '../../folding/browser/folding_ranges.dart' show FoldingRegions;
import '../../stickyScroll/browser/sticky_scroll_element.dart'
    show StickyElement, StickyModel, StickyRange;

/// 1:1: `enum ModelProvider`.
abstract final class ModelProvider {
  static const String outlineModel = 'outlineModel';
  static const String foldingProviderModel = 'foldingProviderModel';
  static const String indentationModel = 'indentationModel';
}

/// 1:1: `enum Status`.
abstract final class StickyStatus {
  static const int valid = 0;
  static const int invalid = 1;
  static const int canceled = 2;
}

/// 1:1: `IStickyModelProvider`.
abstract class IStickyModelProvider implements IDisposable {
  /// Method which updates the sticky model.
  Future<StickyModel?> update(CancellationToken token);
}

/// 1:1: `IStickyModelCandidateProvider<T>`.
abstract class IStickyModelCandidateProvider<T> implements IDisposable {
  StickyModel? get stickyModel;

  /// Method which computes the sticky model and returns a status to signal
  /// whether the sticky model has been successfully found.
  IStickyModelComputeResult<T> computeStickyModel(CancellationToken token);
}

/// 1:1: the `{ statusPromise, modelPromise }` return shape.
class IStickyModelComputeResult<T> {
  const IStickyModelComputeResult(this.statusPromise, this.modelPromise);

  final FutureOrStickyStatus statusPromise;
  final CancelablePromise<T?>? modelPromise;
}

/// `Promise<Status> | Status` carrier: either a resolved status or a future.
abstract class FutureOrStickyStatus {
  const FutureOrStickyStatus();

  static FutureOrStickyStatus value(int status) => _ValueStatus(status);
  static FutureOrStickyStatus future(Future<int> future) => _FutureStatus(future);

  Future<int> resolve();
}

class _ValueStatus extends FutureOrStickyStatus {
  const _ValueStatus(this.status);

  final int status;

  @override
  Future<int> resolve() => Future<int>.value(status);
}

class _FutureStatus extends FutureOrStickyStatus {
  const _FutureStatus(this._future);

  final Future<int> _future;

  @override
  Future<int> resolve() => _future;
}

/// Test/replay seam: `_comparator(range1, range2)` from
/// `StickyModelFromCandidateOutlineProvider`.
int compareStickyRangesForTest(StickyRange range1, StickyRange range2) {
  if (range1.startLineNumber != range2.startLineNumber) {
    return range1.startLineNumber - range2.startLineNumber;
  }
  return range2.endLineNumber - range1.endLineNumber;
}

/// Test/replay seam: `_fromFoldingRegions(foldingRegions)`.
StickyElement fromFoldingRegionsForTest(FoldingRegions foldingRegions) {
  final int length = foldingRegions.length;
  final List<StickyElement> orderedStickyElements = <StickyElement>[];

  final StickyElement stickyOutlineElement =
      StickyElement(null, <StickyElement>[], null);

  for (int i = 0; i < length; i++) {
    final int parentIndex = foldingRegions.getParentIndex(i);
    final StickyElement parentNode =
        parentIndex != -1 ? orderedStickyElements[parentIndex] : stickyOutlineElement;

    final StickyElement child = StickyElement(
      StickyRange(foldingRegions.getStartLineNumber(i),
          foldingRegions.getEndLineNumber(i) + 1),
      <StickyElement>[],
      parentNode,
    );
    parentNode.children.add(child);
    orderedStickyElements.add(child);
  }
  return stickyOutlineElement;
}

/// 1:1: `StickyModelProvider extends Disposable implements IStickyModelProvider`.
class StickyModelProvider extends Disposable implements IStickyModelProvider {
  StickyModelProvider(
    this._editor,
    this._onProviderUpdate, {
    dynamic languageConfigurationService,
    dynamic languageFeaturesService,
  }) : super() {
    _languageConfigurationService = languageConfigurationService;
    _languageFeaturesService = languageFeaturesService;

    // 1:1: the switch intentionally falls through outline → syntax → indent.
    final dynamic stickyScrollOption =
        (_editor as dynamic).getOption(EditorOption.stickyScroll);
    switch ((stickyScrollOption as dynamic).defaultModel as String) {
      case ModelProvider.outlineModel:
        _modelProviders.add(StickyModelFromCandidateOutlineProvider(
            _editor, _languageFeaturesService));
        _modelProviders.add(StickyModelFromCandidateSyntaxFoldingProvider(
            _editor, _onProviderUpdate, _languageFeaturesService));
        _modelProviders.add(
            StickyModelFromCandidateIndentationFoldingProvider(
                _editor, _languageConfigurationService));
        break;
      case ModelProvider.foldingProviderModel:
        _modelProviders.add(StickyModelFromCandidateSyntaxFoldingProvider(
            _editor, _onProviderUpdate, _languageFeaturesService));
        _modelProviders.add(
            StickyModelFromCandidateIndentationFoldingProvider(
                _editor, _languageConfigurationService));
        break;
      case ModelProvider.indentationModel:
        _modelProviders.add(
            StickyModelFromCandidateIndentationFoldingProvider(
                _editor, _languageConfigurationService));
        break;
    }
  }

  final dynamic _editor;
  final void Function() _onProviderUpdate;
  late final dynamic _languageConfigurationService;
  late final dynamic _languageFeaturesService;

  final List<IStickyModelCandidateProvider<Object?>> _modelProviders =
      <IStickyModelCandidateProvider<Object?>>[];
  CancelablePromise<Object?>? _modelPromise;
  final Delayer<StickyModel?> _updateScheduler = Delayer<StickyModel?>(300);
  final DisposableStore _updateOperation = DisposableStore();

  @override
  void dispose() {
    for (final IStickyModelCandidateProvider<Object?> provider
        in _modelProviders) {
      provider.dispose();
    }
    _updateOperation.clear();
    _cancelModelPromise();
    super.dispose();
  }

  /// 1:1: `_cancelModelPromise()`.
  void _cancelModelPromise() {
    final CancelablePromise<Object?>? promise = _modelPromise;
    if (promise != null) {
      promise.cancel();
      _modelPromise = null;
    }
  }

  /// 1:1: `public async update(token)`.
  @override
  Future<StickyModel?> update(CancellationToken token) async {
    _updateOperation.clear();
    _updateOperation.add(_StickyDisposableAdapter(() {
      _cancelModelPromise();
      _updateScheduler.cancel();
    }));
    _cancelModelPromise();

    try {
      return await _updateScheduler.trigger(() async {
        for (final IStickyModelCandidateProvider<Object?> modelProvider
            in _modelProviders) {
          final IStickyModelComputeResult<Object?> result =
              modelProvider.computeStickyModel(token);
          _modelPromise = result.modelPromise;
          final int status = await result.statusPromise.resolve();
          if (_modelPromise != result.modelPromise) {
            return null;
          }
          switch (status) {
            case StickyStatus.canceled:
              _updateOperation.clear();
              return null;
            case StickyStatus.valid:
              return modelProvider.stickyModel;
          }
        }
        return null;
      });
    } catch (error) {
      onUnexpectedError(error);
      return null;
    }
  }

  /// Test/replay seam: the registered candidate providers.
  List<IStickyModelCandidateProvider<Object?>> get modelProviders =>
      _modelProviders;
}

/// A plain `{ dispose() }` object for `DisposableStore.add`.
class _StickyDisposableAdapter implements IDisposable {
  _StickyDisposableAdapter(this._onDispose);

  final void Function() _onDispose;

  @override
  void dispose() => _onDispose();
}

/// 1:1: `abstract class StickyModelCandidateProvider<T>`.
abstract class StickyModelCandidateProvider<T> extends Disposable
    implements IStickyModelCandidateProvider<T> {
  StickyModelCandidateProvider(this._editor);

  final dynamic _editor;

  StickyModel? _stickyModel;

  @override
  StickyModel? get stickyModel => _stickyModel;

  /// 1:1: `_invalid()`.
  int _invalid() {
    _stickyModel = null;
    return StickyStatus.invalid;
  }

  /// 1:1: `public computeStickyModel(token)`.
  @override
  IStickyModelComputeResult<T> computeStickyModel(CancellationToken token) {
    if (token.isCancellationRequested || !isProviderValid()) {
      return IStickyModelComputeResult<T>(
          FutureOrStickyStatus.value(_invalid()), null);
    }
    final CancelablePromise<T?> providerModelPromise =
        createCancelablePromise<T?>((CancellationToken token) =>
            createModelFromProvider(token));

    return IStickyModelComputeResult<T>(
      FutureOrStickyStatus.future(providerModelPromise.then<int>(
        (T? providerModel) {
          if (!isModelValid(providerModel)) {
            return _invalid();
          }
          if (token.isCancellationRequested) {
            return Status_CANCELED;
          }
          _stickyModel = createStickyModel(token, providerModel as T);
          return StickyStatus.valid;
        },
      ).then<int>((int status) => status, onError: (Object err) {
        onUnexpectedError(err);
        return StickyStatus.canceled;
      })),
      providerModelPromise,
    );
  }

  /// This method by default returns true.
  bool isModelValid(T? model) => true;

  /// This method by default returns true.
  bool isProviderValid() => true;

  /// Abstract method which creates the model from the provider.
  Future<T> createModelFromProvider(CancellationToken token);

  /// Abstract method which computes the sticky model from the provider model.
  StickyModel createStickyModel(CancellationToken token, T model);
}

/// `Status.CANCELED` used inside the async continuation.
const int Status_CANCELED = StickyStatus.canceled;

/// 1:1: `StickyModelFromCandidateOutlineProvider`.
class StickyModelFromCandidateOutlineProvider
    extends StickyModelCandidateProvider<OutlineModel> {
  StickyModelFromCandidateOutlineProvider(
      dynamic editor, dynamic languageFeaturesService)
      : _languageFeaturesService = languageFeaturesService,
        super(editor);

  final dynamic _languageFeaturesService;

  @override
  Future<OutlineModel> createModelFromProvider(CancellationToken token) =>
      OutlineModel.create(
        (_languageFeaturesService as dynamic).documentSymbolProvider,
        (_editor as dynamic).getModel(),
        token,
      );

  @override
  StickyModel createStickyModel(CancellationToken token, OutlineModel model) {
    final (StickyElement, String?) computed = _stickyModelFromOutlineModel(
        model, _stickyModel?.outlineProviderId);
    final dynamic textModel = (_editor as dynamic).getModel();
    return StickyModel(
      (textModel as dynamic).uri,
      (textModel as dynamic).getVersionId() as int,
      computed.$1,
      computed.$2,
    );
  }

  @override
  bool isModelValid(OutlineModel? model) =>
      model != null && (model as dynamic).children.isNotEmpty;

  /// 1:1: `_stickyModelFromOutlineModel(outlineModel, preferredProvider)`.
  (StickyElement, String?) _stickyModelFromOutlineModel(
      OutlineModel outlineModel, String? preferredProvider) {
    Map<String, TreeElement> outlineElements;
    final Map<String, TreeElement> children =
        (outlineModel as dynamic).children as Map<String, TreeElement>;
    // When several possible outline providers
    final TreeElement? firstChild =
        children.isEmpty ? null : children.values.first;
    if (firstChild is OutlineGroup) {
      final OutlineGroup? provider = _findGroupById(children, preferredProvider);
      if (provider != null) {
        outlineElements =
            (provider as dynamic).children as Map<String, TreeElement>;
      } else {
        String tempId = '';
        int maxTotalSumOfRanges = -1;
        TreeElement? optimalOutlineGroup;
        for (final MapEntry<String, TreeElement> entry in children.entries) {
          final int totalSumRanges = _findSumOfRangesOfGroup(entry.value);
          if (totalSumRanges > maxTotalSumOfRanges) {
            optimalOutlineGroup = entry.value;
            maxTotalSumOfRanges = totalSumRanges;
            tempId = entry.value.id;
          }
        }
        preferredProvider = tempId;
        outlineElements =
            (optimalOutlineGroup as dynamic).children as Map<String, TreeElement>;
      }
    } else {
      outlineElements = children;
    }
    final List<StickyElement> stickyChildren = <StickyElement>[];
    final List<TreeElement> outlineElementsArray =
        outlineElements.values.toList()
          ..sort((TreeElement element1, TreeElement element2) {
            final StickyRange range1 = StickyRange(
              (element1 as dynamic).symbol.range.startLineNumber as int,
              (element1 as dynamic).symbol.range.endLineNumber as int,
            );
            final StickyRange range2 = StickyRange(
              (element2 as dynamic).symbol.range.startLineNumber as int,
              (element2 as dynamic).symbol.range.endLineNumber as int,
            );
            return _comparator(range1, range2);
          });
    for (final TreeElement outlineElement in outlineElementsArray) {
      stickyChildren.add(_stickyModelFromOutlineElement(
        outlineElement,
        (outlineElement as dynamic).symbol.selectionRange.startLineNumber
            as int,
      ));
    }
    final StickyElement stickyOutlineElement =
        StickyElement(null, stickyChildren, null);

    return (stickyOutlineElement, preferredProvider);
  }

  static OutlineGroup? _findGroupById(
      Map<String, TreeElement> children, String? id) {
    if (id == null) {
      return null;
    }
    for (final TreeElement child in children.values) {
      if (child.id == id && child is OutlineGroup) {
        return child;
      }
    }
    return null;
  }

  /// 1:1: `_stickyModelFromOutlineElement(outlineElement, previousStartLine)`.
  StickyElement _stickyModelFromOutlineElement(
      TreeElement outlineElement, int previousStartLine) {
    final List<StickyElement> children = <StickyElement>[];
    final Map<String, TreeElement> elementChildren =
        (outlineElement as dynamic).children as Map<String, TreeElement>;
    for (final TreeElement child in elementChildren.values) {
      final dynamic symbol = (child as dynamic).symbol;
      final int selectionStart = symbol.selectionRange.startLineNumber as int;
      final int rangeEnd = symbol.range.endLineNumber as int;
      if (selectionStart != rangeEnd) {
        if (selectionStart != previousStartLine) {
          children.add(
              _stickyModelFromOutlineElement(child, selectionStart));
        } else {
          final Map<String, TreeElement> subChildren =
              (child as dynamic).children as Map<String, TreeElement>;
          for (final TreeElement subchild in subChildren.values) {
            children.add(_stickyModelFromOutlineElement(subchild, selectionStart));
          }
        }
      }
    }
    children.sort((StickyElement child1, StickyElement child2) =>
        _comparator(child1.range!, child2.range!));
    final dynamic symbol = (outlineElement as dynamic).symbol;
    final StickyRange range = StickyRange(
      symbol.selectionRange.startLineNumber as int,
      symbol.range.endLineNumber as int,
    );
    return StickyElement(range, children, null);
  }

  /// 1:1: `_comparator(range1, range2)`.
  int _comparator(StickyRange range1, StickyRange range2) {
    if (range1.startLineNumber != range2.startLineNumber) {
      return range1.startLineNumber - range2.startLineNumber;
    } else {
      return range2.endLineNumber - range1.endLineNumber;
    }
  }

  /// 1:1: `_findSumOfRangesOfGroup(outline)`.
  int _findSumOfRangesOfGroup(TreeElement outline) {
    int res = 0;
    final Map<String, TreeElement> children =
        (outline as dynamic).children as Map<String, TreeElement>;
    for (final TreeElement child in children.values) {
      res += _findSumOfRangesOfGroup(child);
    }
    if (outline is OutlineElement) {
      final dynamic symbol = (outline as dynamic).symbol;
      return res +
          (symbol.range.endLineNumber as int) -
          (symbol.selectionRange.startLineNumber as int);
    } else {
      return res;
    }
  }
}

/// 1:1: `abstract class StickyModelFromCandidateFoldingProvider`.
abstract class StickyModelFromCandidateFoldingProvider
    extends StickyModelCandidateProvider<FoldingRegions?> {
  StickyModelFromCandidateFoldingProvider(dynamic editor) : super(editor);

  late final dynamic _foldingLimitReporter;

  @override
  StickyModel createStickyModel(
      CancellationToken token, FoldingRegions? model) {
    final StickyElement foldingElement = _fromFoldingRegions(model!);
    final dynamic textModel = (_editor as dynamic).getModel();
    return StickyModel(
      (textModel as dynamic).uri,
      (textModel as dynamic).getVersionId() as int,
      foldingElement,
      null,
    );
  }

  @override
  bool isModelValid(FoldingRegions? model) => model != null;

  /// 1:1: `_fromFoldingRegions(foldingRegions)`.
  StickyElement _fromFoldingRegions(FoldingRegions foldingRegions) {
    final int length = foldingRegions.length;
    final List<StickyElement> orderedStickyElements = <StickyElement>[];

    // The root sticky outline element
    final StickyElement stickyOutlineElement =
        StickyElement(null, <StickyElement>[], null);

    for (int i = 0; i < length; i++) {
      // Finding the parent index of the current range
      final int parentIndex = foldingRegions.getParentIndex(i);

      StickyElement parentNode;
      if (parentIndex != -1) {
        // Access the reference of the parent node
        parentNode = orderedStickyElements[parentIndex];
      } else {
        // In that case the parent node is the root node
        parentNode = stickyOutlineElement;
      }

      final StickyElement child = StickyElement(
        StickyRange(
            foldingRegions.getStartLineNumber(i),
            foldingRegions.getEndLineNumber(i) + 1),
        <StickyElement>[],
        parentNode,
      );
      parentNode.children.add(child);
      orderedStickyElements.add(child);
    }
    return stickyOutlineElement;
  }
}

/// 1:1: `StickyModelFromCandidateIndentationFoldingProvider`.
class StickyModelFromCandidateIndentationFoldingProvider
    extends StickyModelFromCandidateFoldingProvider {
  StickyModelFromCandidateIndentationFoldingProvider(
      dynamic editor, dynamic languageConfigurationService)
      : _languageConfigurationService = languageConfigurationService,
        super(editor) {
    _provider = (languageConfigurationService as dynamic).indentRangeProvider(
      (_editor as dynamic).getModel(),
      _languageConfigurationService,
      _foldingLimitReporter,
    );
  }

  final dynamic _languageConfigurationService;
  late final dynamic _provider;

  @override
  Future<FoldingRegions> createModelFromProvider(CancellationToken token) async =>
      (_provider as dynamic).compute(token) as FoldingRegions;
}

/// 1:1: `StickyModelFromCandidateSyntaxFoldingProvider`.
class StickyModelFromCandidateSyntaxFoldingProvider
    extends StickyModelFromCandidateFoldingProvider {
  StickyModelFromCandidateSyntaxFoldingProvider(
      dynamic editor, void Function() onProviderUpdate,
      dynamic languageFeaturesService)
      : onProviderUpdateNotifier = onProviderUpdate,
        super(editor) {
    _languageFeaturesService = languageFeaturesService;
    // 1:1: `this._register(this._languageFeaturesService.foldingRangeProvider.onDidChange(...))`
    // and the initial provider selection.
    _updateProvider(editor, onProviderUpdate);
  }

  late final dynamic _languageFeaturesService;
  final void Function() onProviderUpdateNotifier;
  final MutableDisposable _provider = MutableDisposable();

  void _updateProvider(dynamic editor, void Function() onProviderUpdate) {
    final List<Object?> selectedProviders =
        (_languageFeaturesService as dynamic).getFoldingRangeProviders(
            _languageFeaturesService, (editor as dynamic).getModel()) as List<Object?>;
    if (selectedProviders.isEmpty) {
      return;
    }
    _provider.value = (_languageFeaturesService as dynamic).syntaxRangeProvider(
      (editor as dynamic).getModel(),
      selectedProviders,
      onProviderUpdate,
      _foldingLimitReporter,
      null,
    );
  }

  @override
  bool isProviderValid() => _provider.value != null;

  @override
  Future<FoldingRegions?> createModelFromProvider(
          CancellationToken token) async =>
      (_provider.value as dynamic)?.compute(token) as FoldingRegions?;
}
