// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/viewModel/viewModelDecorations.ts
// (83 lines). Translated 1:1. Do not refactor.
//
// Adaptations: IViewModelLines / ITextModel / IEditorConfiguration are opaque
// carriers; the inline decorations computer is the ported implementation.
// ---------------------------------------------------------------------------

import '../../../base/common/lifecycle.dart' show IDisposable;
import '../config/editor_options.dart'
    show filterFontDecorations, filterValidationDecorations;
import '../core/range.dart' show Range;
import '../coordinates_converter.dart' show ICoordinatesConverter;
import '../viewModel/inline_decorations.dart'
    show
        IInlineModelDecorationsComputerContext,
        IInlineModelDecoration,
        IInlineModelDecorationOptions,
        IInlineModelDecorationTextDirection,
        IViewDecorationsCollection,
        InlineModelDecorationsComputer;
import '../viewModel/view_model_decoration.dart' show ViewModelDecoration;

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
                _asInlineModelDecorations(
                    _linesCollection.getDecorationsInRange(
                  viewRange,
                  editorId,
                  filterValidationDecorations((configuration as dynamic).options as dynamic),
                  filterFontDecorations((configuration as dynamic).options as dynamic),
                  onlyMinimapDecorations,
                  onlyMarginDecorations,
                )),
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

/// Adapts the erased `IModelDecoration[]` returned by the model/view-model
/// lines layer (`IntervalNode` or provider objects, carried as `Object?`) to
/// the nominal [IInlineModelDecoration] surface read by the inline-decoration
/// computer. TS needs no adapter because `IntervalNode` structurally is an
/// `IModelDecoration`; Dart's nominal typing requires the explicit mapping.
List<IInlineModelDecoration> _asInlineModelDecorations(List<Object?> raw) =>
    raw.map<IInlineModelDecoration>(_asInlineModelDecoration).toList();

IInlineModelDecoration _asInlineModelDecoration(Object? decoration) =>
    decoration is IInlineModelDecoration
        ? decoration
        : _InlineModelDecorationAdapter(decoration);

class _InlineModelDecorationAdapter implements IInlineModelDecoration {
  _InlineModelDecorationAdapter(this._decoration);

  final Object? _decoration;

  @override
  String get id => (_decoration as dynamic).id as String;

  @override
  Range get range => (_decoration as dynamic).range as Range;

  @override
  IInlineModelDecorationOptions get options =>
      _InlineModelDecorationOptionsAdapter(
          (_decoration as dynamic).options);
}

class _InlineModelDecorationOptionsAdapter
    implements
        IInlineModelDecorationOptions,
        IInlineModelDecorationTextDirection {
  _InlineModelDecorationOptionsAdapter(this._options);

  final Object? _options;

  T? _read<T>(T? Function() read) {
    try {
      return read();
    } on NoSuchMethodError {
      return null;
    }
  }

  @override
  String? get inlineClassName =>
      _read<String>(() => (_options as dynamic).inlineClassName as String?);

  @override
  bool? get inlineClassNameAffectsLetterSpacing => _read<bool>(() =>
      (_options as dynamic).inlineClassNameAffectsLetterSpacing as bool?);

  @override
  String? get beforeContentClassName => _read<String>(
      () => (_options as dynamic).beforeContentClassName as String?);

  @override
  String? get afterContentClassName => _read<String>(
      () => (_options as dynamic).afterContentClassName as String?);

  @override
  bool? get affectsFont =>
      _read<bool>(() => (_options as dynamic).affectsFont as bool?);

  @override
  bool? get isWholeLine =>
      _read<bool>(() => (_options as dynamic).isWholeLine as bool?);

  @override
  bool? get visible => _read<bool>(() => (_options as dynamic).visible as bool?);

  @override
  int? get textDirection =>
      _read<int>(() => (_options as dynamic).textDirection as int?);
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
