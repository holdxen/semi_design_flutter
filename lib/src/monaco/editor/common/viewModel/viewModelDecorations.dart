// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/viewModel/viewModelDecorations.ts
// (83 lines). Translated 1:1. Do not refactor.
//
// Adaptations: IViewModelLines / ITextModel / IEditorConfiguration are opaque
// carriers; the inline decorations computer is the ported implementation.
// ---------------------------------------------------------------------------

import '../../../base/common/lifecycle.dart' show IDisposable;
import '../config/editorOptions.dart'
    show filterFontDecorations, filterValidationDecorations;
import '../core/range.dart' show Range;
import '../coordinatesConverter.dart' show ICoordinatesConverter;
import 'inlineDecorations.dart'
    show
        IInlineModelDecorationsComputerContext,
        IInlineModelDecoration,
        IViewDecorationsCollection,
        InlineModelDecorationsComputer;
import 'viewModelDecoration.dart' show ViewModelDecoration;

/// 1:1: `IViewModelLines` subset used here (opaque carrier).
abstract class IViewModelLines {
  List<IInlineModelDecoration> getDecorationsInRange(
    Range viewRange,
    int editorId,
    bool filterValidationDecorations,
    bool filterFontDecorations,
    bool onlyMinimapDecorations,
    bool onlyMarginDecorations,
  );
  int getViewLineMinColumn(int lineNumber);
  int getViewLineMaxColumn(int lineNumber);
}

/// 1:1: `export class ViewModelDecorations implements IDisposable`.
class ViewModelDecorations implements IDisposable {
  ViewModelDecorations(
    this.editorId,
    Object model,
    this.configuration,
    this._linesCollection,
    Object coordinatesConverter, [
    Object? injectedComputer,
  ])  : _inlineDecorationsComputer = injectedComputer ?? InlineModelDecorationsComputer(
          _Context(
            (Range viewRange, bool onlyMinimapDecorations,
                    bool onlyMarginDecorations) =>
                _linesCollection.getDecorationsInRange(
                  viewRange,
                  editorId,
                  filterValidationDecorations((configuration as dynamic).options as dynamic),
                  filterFontDecorations((configuration as dynamic).options as dynamic),
                  onlyMinimapDecorations,
                  onlyMarginDecorations,
                ),
          ),
          model,
          coordinatesConverter as ICoordinatesConverter,
        ) {
    _cachedModelDecorationsResolver = null;
    _cachedModelDecorationsResolverViewRange = null;
  }

  final int editorId;
  final Object configuration;
  /// Opaque carrier: `viewModelLines.dart` declares its own `IViewModelLines`
  /// (distinct nominal type), so the collection is dispatched dynamically.
  final dynamic _linesCollection;
  final dynamic _inlineDecorationsComputer;

  IViewDecorationsCollection? _cachedModelDecorationsResolver;
  Range? _cachedModelDecorationsResolverViewRange;

  void _clearCachedModelDecorationsResolver() {
    _cachedModelDecorationsResolver = null;
    _cachedModelDecorationsResolverViewRange = null;
  }

  @override
  void dispose() {
    _inlineDecorationsComputer.reset();
    _clearCachedModelDecorationsResolver();
  }

  void reset() {
    _inlineDecorationsComputer.reset();
    _clearCachedModelDecorationsResolver();
  }

  void onModelDecorationsChanged() {
    _inlineDecorationsComputer.onModelDecorationsChanged();
    _clearCachedModelDecorationsResolver();
  }

  void onLineMappingChanged() {
    _inlineDecorationsComputer.onLineMappingChanged();
    _clearCachedModelDecorationsResolver();
  }

  List<ViewModelDecoration> getMinimapDecorationsInRange(Range range) =>
      _inlineDecorationsComputer.getDecorations(range, true, false).decorations;

  IViewDecorationsCollection getDecorationsViewportData(Range viewRange) {
    bool cacheIsValid = _cachedModelDecorationsResolver != null;
    cacheIsValid =
        cacheIsValid && viewRange.equalsRange(_cachedModelDecorationsResolverViewRange);
    if (!cacheIsValid) {
      _cachedModelDecorationsResolver =
          _inlineDecorationsComputer.getDecorations(viewRange, false, false);
      _cachedModelDecorationsResolverViewRange = viewRange;
    }
    return _cachedModelDecorationsResolver!;
  }

  IViewDecorationsCollection getDecorationsOnLine(
    int lineNumber, [
    bool onlyMinimapDecorations = false,
    bool onlyMarginDecorations = false,
  ]) {
    final Range range = Range(
      lineNumber,
      _linesCollection.getViewLineMinColumn(lineNumber),
      lineNumber,
      _linesCollection.getViewLineMaxColumn(lineNumber),
    );
    return _inlineDecorationsComputer.getDecorations(
        range, onlyMinimapDecorations, onlyMarginDecorations);
  }
}

class _Context implements IInlineModelDecorationsComputerContext {
  _Context(this._get);
  final List<IInlineModelDecoration> Function(
      Range viewRange, bool onlyMinimapDecorations, bool onlyMarginDecorations)
      _get;
  @override
  List<IInlineModelDecoration> getModelDecorations(Range viewRange,
          bool onlyMinimapDecorations, bool onlyMarginDecorations) =>
      _get(viewRange, onlyMinimapDecorations, onlyMarginDecorations);
}
