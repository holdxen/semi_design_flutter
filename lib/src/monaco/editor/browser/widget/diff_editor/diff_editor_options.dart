// 1:1 port of
// vscode/src/vs/editor/browser/widget/diff_editor/diffEditorOptions.ts
//
// File-local carriers reproduce the observable (derived,
// derivedConstOnceDefined, observableFromEvent, map/flatten, transaction),
// accessibility service, range mapping and view-model boundaries; replay
// configurators let the harness drive those boundaries and read every derived
// value, observable write, helper decision and validation result.

import '../../../../base/common/uint.dart' show Constants;
import '../../../common/config/diff_editor.dart' show diffEditorDefaultOptions;
import '../../../common/config/editor_options.dart'
    show boolean, clampedFloat, clampedInt, stringSet;

typedef DiffEditorVariant = String;

// ---------------------------------------------------------------------------
// reactive carrier
// ---------------------------------------------------------------------------

class _Reader {
  final Set<Object> deps = <Object>{};

  T read<T>(IObservable<T> observable) => observable.read(this);
}

abstract class IObservable<T> {
  T get();
  T read(_Reader reader);
  IObservable<R> map<R>(Object? owner, R Function(T value, _Reader reader) fn);
}

typedef IObservableWithChange<T> = IObservable<T>;

abstract class ISettableObservable<T> implements IObservable<T> {
  void set(T value, [Object? tx, Map<String, Object?> meta = const <String, Object?>{}]);
}

extension _Flatten<T> on IObservable<IObservable<T>> {
  IObservable<T> flatten() =>
      _Derived<T>((reader) => read(reader).read(reader));
}

final List<Map<String, Object?>> _events = <Map<String, Object?>>[];
final Map<Object, String> _labels = <Object, String>{};
int _txCounter = 0;

void _resetReactivity() {
  _events.clear();
  _labels.clear();
  _txCounter = 0;
}

void _label(Object observable, String name) => _labels[observable] = name;

bool _sameValue(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is num && b is num) return a == b;
  if (a is String && b is String) return a == b;
  if (a is bool && b is bool) return a == b;
  return false;
}

void _recordSet(Object observable, Object? value, Object? tx,
    Map<String, Object?> meta) {
  _events.add(<String, Object?>{
    'kind': 'set',
    'target': _labels[observable] ?? 'unknown',
    'value': _stable(value),
    'inTransaction': tx != null,
    'changedOptions': meta.containsKey('changedOptions')
        ? _stable(meta['changedOptions'])
        : null,
  });
}

class _Obs<T> implements ISettableObservable<T> {
  _Obs(this._value);

  T _value;

  @override
  T get() => _value;

  @override
  T read(_Reader reader) {
    reader.deps.add(this);
    return _value;
  }

  @override
  void set(T value, [Object? tx, Map<String, Object?> meta = const <String, Object?>{}]) {
    if (_sameValue(value, _value)) return;
    _value = value;
    _recordSet(this, value, tx, meta);
  }

  @override
  IObservable<R> map<R>(Object? owner, R Function(T value, _Reader reader) fn) =>
      _Derived<R>((reader) => fn(read(reader), reader));
}

class _Derived<T> implements IObservable<T> {
  _Derived(this._compute);

  final T Function(_Reader reader) _compute;

  @override
  T get() => _compute(_Reader());

  @override
  T read(_Reader reader) {
    reader.deps.add(this);
    return get();
  }

  @override
  IObservable<R> map<R>(Object? owner, R Function(T value, _Reader reader) fn) =>
      _Derived<R>((reader) => fn(read(reader), reader));
}

class _DerivedOnce<T> implements IObservable<T> {
  _DerivedOnce(this._compute);

  final T Function(_Reader reader) _compute;
  bool _hasValue = false;
  T? _value;

  @override
  T get() {
    if (!_hasValue) {
      final T value = _compute(_Reader());
      if (value != null) {
        _value = value;
        _hasValue = true;
      }
      return value;
    }
    return _value as T;
  }

  @override
  T read(_Reader reader) {
    reader.deps.add(this);
    return get();
  }

  @override
  IObservable<R> map<R>(Object? owner, R Function(T value, _Reader reader) fn) =>
      _Derived<R>((reader) => fn(read(reader), reader));
}

ISettableObservable<T> observableValue<T>(Object? owner, T value) =>
    _Obs<T>(value);

IObservable<T> derived<T>(Object? owner, T Function(_Reader reader) compute) =>
    _Derived<T>(compute);

IObservable<T> derivedConstOnceDefined<T>(
        Object? owner, T Function(_Reader reader) compute) =>
    _DerivedOnce<T>(compute);

typedef _EventListener = void Function(Object? event);

class _Event {
  final List<_EventListener> _listeners = <_EventListener>[];

  void Function() call(_EventListener listener) {
    _listeners.add(listener);
    return () {
      final int index = _listeners.indexOf(listener);
      if (index >= 0) _listeners.removeAt(index);
    };
  }

  void fire([Object? event]) {
    for (final _EventListener listener in _listeners.toList()) {
      listener(event);
    }
  }
}

ISettableObservable<T> observableFromEvent<T>(
    Object? owner, _Event event, T Function() getValue) {
  final _Obs<T> obs = _Obs<T>(getValue());
  event((_) => obs.set(getValue()));
  return obs;
}

void transaction(void Function(Object? tx) fn) {
  final int id = ++_txCounter;
  _events.add(<String, Object?>{'kind': 'transactionStart', 'id': id});
  fn(<String, Object?>{'id': id});
  _events.add(<String, Object?>{'kind': 'transactionEnd', 'id': id});
}

// ---------------------------------------------------------------------------
// service, range mapping and view-model carriers
// ---------------------------------------------------------------------------

class IAccessibilityService {
  IAccessibilityService(this._screenReaderOptimized);

  final _Event onDidChangeScreenReaderOptimized = _Event();
  bool _screenReaderOptimized;

  bool isScreenReaderOptimized() => _screenReaderOptimized;
}

class _LineRange {
  const _LineRange(this.startLineNumber, this.endLineNumberExclusive);

  final num startLineNumber;
  final num endLineNumberExclusive;

  num get length => endLineNumberExclusive - startLineNumber;
}

class _RangeCarrier {
  const _RangeCarrier(
    this.startLineNumber,
    this.startColumn,
    this.endLineNumber,
    this.endColumn,
  );

  final num startLineNumber;
  final num startColumn;
  final num endLineNumber;
  final num endColumn;

  bool equalsRange(_RangeCarrier other) =>
      startLineNumber == other.startLineNumber &&
      startColumn == other.startColumn &&
      endLineNumber == other.endLineNumber &&
      endColumn == other.endColumn;
}

class _InnerChange {
  const _InnerChange(this.originalRange, this.modifiedRange);

  final _RangeCarrier originalRange;
  final _RangeCarrier modifiedRange;
}

class LineRangeMapping {
  const LineRangeMapping(this.original, this.modified, this.innerChanges);

  final _LineRange original;
  final _LineRange modified;
  final List<_InnerChange>? innerChanges;
}

bool allowsTrueInlineDiffRendering(LineRangeMapping mapping) {
  final List<_InnerChange>? innerChanges = mapping.innerChanges;
  if (innerChanges == null) return false;
  return innerChanges.every((_InnerChange c) =>
      (c.modifiedRange.startLineNumber == c.modifiedRange.endLineNumber &&
          c.originalRange.startLineNumber == c.originalRange.endLineNumber) ||
      c.originalRange.equalsRange(const _RangeCarrier(1, 1, 1, 1)));
}

class DiffMapping {
  const DiffMapping(this.lineRangeMapping);

  final LineRangeMapping lineRangeMapping;
}

class DiffState {
  const DiffState(this.mappings);

  final List<DiffMapping> mappings;
}

class DiffEditorViewModel {
  DiffEditorViewModel._(this.label, this._diff);

  final String label;
  final ISettableObservable<DiffState?> _diff;

  IObservable<DiffState?> get diff => _diff;

  void setDiff(Object? spec) => _diff.set(_mkDiff(spec));
}

// ---------------------------------------------------------------------------
// ported helpers
// ---------------------------------------------------------------------------

bool isInsertion(LineRangeMapping mapping) => mapping.original.length == 0;

bool isDeletion(LineRangeMapping mapping) => mapping.modified.length == 0;

bool isSimpleDiff(DiffState diff, bool supportsTrueDiffRendering) =>
    diff.mappings.every((DiffMapping m) =>
        isInsertion(m.lineRangeMapping) ||
        isDeletion(m.lineRangeMapping) ||
        (supportsTrueDiffRendering &&
            allowsTrueInlineDiffRendering(m.lineRangeMapping)));

Map<String, Object?> _map(Object? value) {
  if (value is Map<String, Object?>) return value;
  if (value is Map) return value.cast<String, Object?>();
  return <String, Object?>{};
}

bool _asBoolDefault(Object? value) {
  if (value is bool) return value;
  if (value == null) return false;
  return boolean(value, false);
}

Map<String, Object?> _baseDefaults() => <String, Object?>{
      'enableSplitViewResizing': diffEditorDefaultOptions.enableSplitViewResizing,
      'splitViewDefaultRatio': diffEditorDefaultOptions.splitViewDefaultRatio,
      'renderSideBySide': diffEditorDefaultOptions.renderSideBySide,
      'renderMarginRevertIcon': diffEditorDefaultOptions.renderMarginRevertIcon,
      'maxComputationTime': diffEditorDefaultOptions.maxComputationTime,
      'maxFileSize': diffEditorDefaultOptions.maxFileSize,
      'ignoreTrimWhitespace': diffEditorDefaultOptions.ignoreTrimWhitespace,
      'renderIndicators': diffEditorDefaultOptions.renderIndicators,
      'originalEditable': diffEditorDefaultOptions.originalEditable,
      'diffCodeLens': diffEditorDefaultOptions.diffCodeLens,
      'renderOverviewRuler': diffEditorDefaultOptions.renderOverviewRuler,
      'diffWordWrap': diffEditorDefaultOptions.diffWordWrap,
      'diffAlgorithm': diffEditorDefaultOptions.diffAlgorithm,
      'accessibilityVerbose': diffEditorDefaultOptions.accessibilityVerbose,
      'experimental': <String, Object?>{
        'showMoves':
            _map(diffEditorDefaultOptions.experimental)['showMoves'] ?? false,
        'showEmptyDecorations':
            _map(diffEditorDefaultOptions.experimental)['showEmptyDecorations'] ??
                true,
        'useTrueInlineView':
            _map(diffEditorDefaultOptions.experimental)['useTrueInlineView'] ??
                false,
      },
      'hideUnchangedRegions': <String, Object?>{
        'enabled':
            _map(diffEditorDefaultOptions.hideUnchangedRegions)['enabled'] ?? false,
        'contextLineCount': _map(diffEditorDefaultOptions.hideUnchangedRegions)[
                'contextLineCount'] ??
            3,
        'minimumLineCount': _map(diffEditorDefaultOptions.hideUnchangedRegions)[
                'minimumLineCount'] ??
            3,
        'revealLineCount': _map(diffEditorDefaultOptions.hideUnchangedRegions)[
                'revealLineCount'] ??
            20,
      },
      'isInEmbeddedEditor': diffEditorDefaultOptions.isInEmbeddedEditor,
      'onlyShowAccessibleDiffViewer':
          diffEditorDefaultOptions.onlyShowAccessibleDiffViewer,
      'renderSideBySideInlineBreakpoint':
          diffEditorDefaultOptions.renderSideBySideInlineBreakpoint,
      'useInlineViewWhenSpaceIsLimited':
          diffEditorDefaultOptions.useInlineViewWhenSpaceIsLimited,
      'renderGutterMenu': diffEditorDefaultOptions.renderGutterMenu,
      'compactMode': diffEditorDefaultOptions.compactMode,
      'hideOriginalLineNumbers':
          diffEditorDefaultOptions.hideOriginalLineNumbers,
    };

Map<String, Object?> validateDiffEditorOptions(
  Map<String, Object?> options,
  Map<String, Object?> defaults,
) {
  final Map<String, Object?> exp = _map(options['experimental']);
  final Map<String, Object?> hide = _map(options['hideUnchangedRegions']);
  final Map<String, Object?> defaultExp = _map(defaults['experimental']);
  final Map<String, Object?> defaultHide =
      _map(defaults['hideUnchangedRegions']);
  final Object? enabled =
      hide['enabled'] ?? exp['collapseUnchangedRegions'];
  final int max = Constants.MAX_SAFE_SMALL_INTEGER;
  return <String, Object?>{
    'enableSplitViewResizing': boolean(options['enableSplitViewResizing'],
        _asBoolDefault(defaults['enableSplitViewResizing'])),
    'splitViewDefaultRatio':
        clampedFloat(options['splitViewDefaultRatio'], 0.5, 0.1, 0.9),
    'renderSideBySide': boolean(options['renderSideBySide'],
        _asBoolDefault(defaults['renderSideBySide'])),
    'renderMarginRevertIcon': boolean(options['renderMarginRevertIcon'],
        _asBoolDefault(defaults['renderMarginRevertIcon'])),
    'maxComputationTime': clampedInt(options['maxComputationTime'],
        defaults['maxComputationTime'] ?? 5000, 0, max),
    'maxFileSize': clampedInt(
        options['maxFileSize'], defaults['maxFileSize'] ?? 50, 0, max),
    'ignoreTrimWhitespace': boolean(options['ignoreTrimWhitespace'],
        _asBoolDefault(defaults['ignoreTrimWhitespace'])),
    'renderIndicators': boolean(options['renderIndicators'],
        _asBoolDefault(defaults['renderIndicators'])),
    'originalEditable': boolean(options['originalEditable'],
        _asBoolDefault(defaults['originalEditable'])),
    'diffCodeLens': boolean(
        options['diffCodeLens'], _asBoolDefault(defaults['diffCodeLens'])),
    'renderOverviewRuler': boolean(options['renderOverviewRuler'],
        _asBoolDefault(defaults['renderOverviewRuler'])),
    'diffWordWrap': stringSet<String>(
        options['diffWordWrap'],
        (defaults['diffWordWrap'] as String?) ?? 'inherit',
        <String>['off', 'on', 'inherit']),
    'diffAlgorithm': stringSet<String>(
        options['diffAlgorithm'],
        (defaults['diffAlgorithm'] as String?) ?? 'advanced',
        <String>[
          'legacy',
          'advanced',
          'advanced-external',
          'advanced-wasm'
        ],
        <String, String>{'smart': 'legacy', 'experimental': 'advanced'}),
    'accessibilityVerbose': boolean(options['accessibilityVerbose'],
        _asBoolDefault(defaults['accessibilityVerbose'])),
    'experimental': <String, Object?>{
      'showMoves': boolean(
          exp['showMoves'], _asBoolDefault(defaultExp['showMoves'])),
      'showEmptyDecorations': boolean(exp['showEmptyDecorations'],
          _asBoolDefault(defaultExp['showEmptyDecorations'])),
      'useTrueInlineView': boolean(
          exp['useTrueInlineView'], _asBoolDefault(defaultExp['useTrueInlineView'])),
    },
    'hideUnchangedRegions': <String, Object?>{
      'enabled': boolean(enabled, _asBoolDefault(defaultHide['enabled'])),
      'contextLineCount': clampedInt(hide['contextLineCount'],
          defaultHide['contextLineCount'] ?? 3, 0, max),
      'minimumLineCount': clampedInt(hide['minimumLineCount'],
          defaultHide['minimumLineCount'] ?? 3, 0, max),
      'revealLineCount': clampedInt(hide['revealLineCount'],
          defaultHide['revealLineCount'] ?? 20, 0, max),
    },
    'isInEmbeddedEditor': boolean(options['isInEmbeddedEditor'],
        _asBoolDefault(defaults['isInEmbeddedEditor'])),
    'onlyShowAccessibleDiffViewer': boolean(
        options['onlyShowAccessibleDiffViewer'],
        _asBoolDefault(defaults['onlyShowAccessibleDiffViewer'])),
    'renderSideBySideInlineBreakpoint': clampedInt(
        options['renderSideBySideInlineBreakpoint'],
        defaults['renderSideBySideInlineBreakpoint'] ?? 900,
        0,
        max),
    'useInlineViewWhenSpaceIsLimited': boolean(
        options['useInlineViewWhenSpaceIsLimited'],
        _asBoolDefault(defaults['useInlineViewWhenSpaceIsLimited'])),
    'renderGutterMenu': boolean(options['renderGutterMenu'],
        _asBoolDefault(defaults['renderGutterMenu'])),
    'compactMode': boolean(
        options['compactMode'], _asBoolDefault(defaults['compactMode'])),
    'hideOriginalLineNumbers': boolean(options['hideOriginalLineNumbers'],
        _asBoolDefault(defaults['hideOriginalLineNumbers'])),
  };
}

// ---------------------------------------------------------------------------
// ported class
// ---------------------------------------------------------------------------

class DiffEditorOptions {
  DiffEditorOptions(
    Map<String, Object?> options,
    IAccessibilityService accessibilityService,
  ) {
    _diffEditorWidth = observableValue<num>(this, 0);
    _screenReaderMode = observableFromEvent<bool>(
      this,
      accessibilityService.onDidChangeScreenReaderOptimized,
      () => accessibilityService.isScreenReaderOptimized(),
    );

    couldShowInlineViewBecauseOfSize = derived<bool>(this, (reader) =>
        _bool(_readOptions(reader)['renderSideBySide']) &&
        _num(_diffEditorWidth.read(reader)) <=
            _num(_readOptions(reader)['renderSideBySideInlineBreakpoint']));
    renderOverviewRuler = derived<bool>(
        this, (reader) => _bool(_readOptions(reader)['renderOverviewRuler']));
    renderSideBySideInAutomaticMode = derived<bool>(this, (reader) {
      if (compactMode.read(reader) &&
          shouldRenderInlineViewInSmartMode.read(reader)) {
        return false;
      }
      return _num(_diffEditorWidth.read(reader)) >
              _num(_readOptions(reader)['renderSideBySideInlineBreakpoint']) ||
          _screenReaderMode.read(reader);
    });
    renderSideBySide = derived<bool>(this, (reader) {
      if (compactMode.read(reader)) {
        if (shouldRenderInlineViewInSmartMode.read(reader)) {
          return false;
        }
      }
      return _bool(_readOptions(reader)['renderSideBySide']) &&
          _widthBasedLayout.read(reader) == 'auto' &&
          !(_bool(_readOptions(reader)['useInlineViewWhenSpaceIsLimited']) &&
              couldShowInlineViewBecauseOfSize.read(reader) &&
              !_screenReaderMode.read(reader));
    });
    readOnly = derived<Object?>(
        this, (reader) => _readOptions(reader)['readOnly']);
    shouldRenderOldRevertArrows = derived<bool>(this, (reader) {
      if (!_bool(_readOptions(reader)['renderMarginRevertIcon'])) return false;
      if (!renderSideBySide.read(reader)) return false;
      if (_bool(readOnly.read(reader))) return false;
      if (shouldRenderGutterMenu.read(reader)) return false;
      return true;
    });
    shouldRenderGutterMenu = derived<bool>(
        this, (reader) => _bool(_readOptions(reader)['renderGutterMenu']));
    renderIndicators = derived<bool>(
        this, (reader) => _bool(_readOptions(reader)['renderIndicators']));
    enableSplitViewResizing = derived<bool>(this,
        (reader) => _bool(_readOptions(reader)['enableSplitViewResizing']));
    splitViewDefaultRatio = derived<num>(this,
        (reader) => _num(_readOptions(reader)['splitViewDefaultRatio']));
    ignoreTrimWhitespace = derived<bool>(
        this, (reader) => _bool(_readOptions(reader)['ignoreTrimWhitespace']));
    maxComputationTimeMs = derived<num>(
        this, (reader) => _num(_readOptions(reader)['maxComputationTime']));
    showMoves = derived<bool>(this, (reader) =>
        _bool(_map(_readOptions(reader)['experimental'])['showMoves']) &&
        renderSideBySide.read(reader));
    isInEmbeddedEditor = derived<bool>(
        this, (reader) => _bool(_readOptions(reader)['isInEmbeddedEditor']));
    diffWordWrap = derived<Object?>(
        this, (reader) => _readOptions(reader)['diffWordWrap']);
    originalEditable = derived<bool>(
        this, (reader) => _bool(_readOptions(reader)['originalEditable']));
    diffCodeLens = derived<bool>(
        this, (reader) => _bool(_readOptions(reader)['diffCodeLens']));
    accessibilityVerbose = derived<bool>(
        this, (reader) => _bool(_readOptions(reader)['accessibilityVerbose']));
    diffAlgorithm = derived<Object?>(
        this, (reader) => _readOptions(reader)['diffAlgorithm']);
    showEmptyDecorations = derived<bool>(this, (reader) =>
        _bool(_map(_readOptions(reader)['experimental'])['showEmptyDecorations']));
    onlyShowAccessibleDiffViewer = derived<bool>(this,
        (reader) => _bool(_readOptions(reader)['onlyShowAccessibleDiffViewer']));
    compactMode = derived<bool>(
        this, (reader) => _bool(_readOptions(reader)['compactMode']));
    trueInlineDiffRenderingEnabled = derived<bool>(this, (reader) =>
        _bool(_map(_readOptions(reader)['experimental'])['useTrueInlineView']));
    useTrueInlineDiffRendering = derived<bool>(this, (reader) =>
        !renderSideBySide.read(reader) &&
        trueInlineDiffRenderingEnabled.read(reader));
    hideUnchangedRegions = derived<bool>(this, (reader) =>
        _bool(_map(_readOptions(reader)['hideUnchangedRegions'])['enabled']));
    hideUnchangedRegionsRevealLineCount = derived<num>(this, (reader) => _num(
        _map(_readOptions(reader)['hideUnchangedRegions'])['revealLineCount']));
    hideUnchangedRegionsContextLineCount = derived<num>(this, (reader) => _num(
        _map(_readOptions(reader)['hideUnchangedRegions'])['contextLineCount']));
    hideUnchangedRegionsMinimumLineCount = derived<num>(this, (reader) => _num(
        _map(_readOptions(reader)['hideUnchangedRegions'])['minimumLineCount']));

    _model = observableValue<DiffEditorViewModel?>(this, null);
    final IObservable<IObservable<bool?>> smartMode = _model.map(
      this,
      (DiffEditorViewModel? model, _Reader reader) =>
          derivedConstOnceDefined<bool?>(this, (innerReader) {
        final DiffState? diffs = model?.diff.read(innerReader);
        if (diffs == null) return null;
        return isSimpleDiff(diffs, trueInlineDiffRenderingEnabled.read(innerReader));
      }),
    );
    shouldRenderInlineViewInSmartMode = smartMode.flatten().map(
        this, (bool? value, _Reader reader) => value == true);
    inlineViewHideOriginalLineNumbers = derived<bool>(this, (reader) =>
        _bool(_readOptions(reader)['hideOriginalLineNumbers']) ||
        compactMode.read(reader));

    final Map<String, Object?> optionsCopy = <String, Object?>{
      ...options,
      ...validateDiffEditorOptions(options, _baseDefaults()),
    };
    _options = observableValue<Map<String, Object?>>(this, optionsCopy);
  }

  late final ISettableObservable<Map<String, Object?>> _options;

  IObservableWithChange<Map<String, Object?>> get editorOptions => _options;

  late final ISettableObservable<num> _diffEditorWidth;
  final ISettableObservable<String> _widthBasedLayout =
      _Obs<String>('auto');
  late final ISettableObservable<bool> _screenReaderMode;
  late final ISettableObservable<DiffEditorViewModel?> _model;

  late final IObservable<bool> couldShowInlineViewBecauseOfSize;
  late final IObservable<bool> renderOverviewRuler;
  late final IObservable<bool> renderSideBySideInAutomaticMode;
  late final IObservable<bool> renderSideBySide;
  late final IObservable<bool> temporaryInlineMode =
      _widthBasedLayout.map(this, (layout, reader) => layout == 'inline');
  late final IObservable<Object?> readOnly;
  late final IObservable<bool> shouldRenderOldRevertArrows;
  late final IObservable<bool> shouldRenderGutterMenu;
  late final IObservable<bool> renderIndicators;
  late final IObservable<bool> enableSplitViewResizing;
  late final IObservable<num> splitViewDefaultRatio;
  late final IObservable<bool> ignoreTrimWhitespace;
  late final IObservable<num> maxComputationTimeMs;
  late final IObservable<bool> showMoves;
  late final IObservable<bool> isInEmbeddedEditor;
  late final IObservable<Object?> diffWordWrap;
  late final IObservable<bool> originalEditable;
  late final IObservable<bool> diffCodeLens;
  late final IObservable<bool> accessibilityVerbose;
  late final IObservable<Object?> diffAlgorithm;
  late final IObservable<bool> showEmptyDecorations;
  late final IObservable<bool> onlyShowAccessibleDiffViewer;
  late final IObservable<bool> compactMode;
  late final IObservable<bool> trueInlineDiffRenderingEnabled;
  late final IObservable<bool> useTrueInlineDiffRendering;
  late final IObservable<bool> hideUnchangedRegions;
  late final IObservable<num> hideUnchangedRegionsRevealLineCount;
  late final IObservable<num> hideUnchangedRegionsContextLineCount;
  late final IObservable<num> hideUnchangedRegionsMinimumLineCount;
  late final IObservable<bool> shouldRenderInlineViewInSmartMode;
  late final IObservable<bool> inlineViewHideOriginalLineNumbers;

  Map<String, Object?> _readOptions(_Reader reader) =>
      reader.read(_options);

  void updateOptions(Map<String, Object?> changedOptions) {
    final Map<String, Object?> currentOptions = _options.get();
    final Map<String, Object?> newDiffEditorOptions =
        validateDiffEditorOptions(changedOptions, currentOptions);
    final Map<String, Object?> newOptions = <String, Object?>{
      ...currentOptions,
      ...changedOptions,
      ...newDiffEditorOptions,
    };
    transaction((tx) {
      if (currentOptions['renderSideBySide'] !=
              newOptions['renderSideBySide'] ||
          currentOptions['useInlineViewWhenSpaceIsLimited'] !=
              newOptions['useInlineViewWhenSpaceIsLimited'] ||
          currentOptions['renderSideBySideInlineBreakpoint'] !=
              newOptions['renderSideBySideInlineBreakpoint']) {
        _widthBasedLayout.set('auto', tx);
      }
      _options.set(newOptions, tx, <String, Object?>{
        'changedOptions': changedOptions,
      });
    });
  }

  void setWidth(num width, [num? smoothResizeStartWidth]) {
    final Map<String, Object?> options = _options.get();
    transaction((tx) {
      _diffEditorWidth.set(width, tx);
      if (width <= _num(options['renderSideBySideInlineBreakpoint'])) {
        _widthBasedLayout.set('auto', tx);
      } else if (smoothResizeStartWidth != null &&
          _widthBasedLayout.get() == 'auto' &&
          _bool(options['renderSideBySide']) &&
          _bool(options['useInlineViewWhenSpaceIsLimited']) &&
          smoothResizeStartWidth <=
              _num(options['renderSideBySideInlineBreakpoint']) &&
          width > _num(options['renderSideBySideInlineBreakpoint']) &&
          !_screenReaderMode.get() &&
          !(compactMode.get() && shouldRenderInlineViewInSmartMode.get())) {
        _widthBasedLayout.set('inline', tx);
      }
    });
  }

  void resetWidthBasedLayout([Object? tx]) =>
      _widthBasedLayout.set('auto', tx);

  void setModel(DiffEditorViewModel? model) => _model.set(model);
}

bool _bool(Object? value) => value == true;

num _num(Object? value) => value is num ? value : 0;

// ---------------------------------------------------------------------------
// replay configurators
// ---------------------------------------------------------------------------

const List<String> _derivedNames = <String>[
  'couldShowInlineViewBecauseOfSize',
  'renderOverviewRuler',
  'renderSideBySideInAutomaticMode',
  'renderSideBySide',
  'temporaryInlineMode',
  'readOnly',
  'shouldRenderOldRevertArrows',
  'shouldRenderGutterMenu',
  'renderIndicators',
  'enableSplitViewResizing',
  'splitViewDefaultRatio',
  'ignoreTrimWhitespace',
  'maxComputationTimeMs',
  'showMoves',
  'isInEmbeddedEditor',
  'diffWordWrap',
  'originalEditable',
  'diffCodeLens',
  'accessibilityVerbose',
  'diffAlgorithm',
  'showEmptyDecorations',
  'onlyShowAccessibleDiffViewer',
  'compactMode',
  'trueInlineDiffRenderingEnabled',
  'useTrueInlineDiffRendering',
  'hideUnchangedRegions',
  'hideUnchangedRegionsRevealLineCount',
  'hideUnchangedRegionsContextLineCount',
  'hideUnchangedRegionsMinimumLineCount',
  'shouldRenderInlineViewInSmartMode',
  'inlineViewHideOriginalLineNumbers',
];

Object? _stable(Object? value) {
  if (value == null || value is num || value is String || value is bool) {
    return value;
  }
  if (value is DiffEditorViewModel) {
    return <String, Object?>{'label': value.label};
  }
  if (value is DiffState) {
    return <String, Object?>{
      'mappings': value.mappings.map(_stable).toList(),
    };
  }
  if (value is DiffMapping) {
    return <String, Object?>{
      'lineRangeMapping': _stable(value.lineRangeMapping),
    };
  }
  if (value is LineRangeMapping) {
    return <String, Object?>{
      'original': _stable(value.original),
      'modified': _stable(value.modified),
      'innerChanges': value.innerChanges?.map(_stable).toList(),
    };
  }
  if (value is _InnerChange) {
    return <String, Object?>{
      'originalRange': _stable(value.originalRange),
      'modifiedRange': _stable(value.modifiedRange),
    };
  }
  if (value is _LineRange) {
    return <String, Object?>{
      'startLineNumber': value.startLineNumber,
      'endLineNumberExclusive': value.endLineNumberExclusive,
    };
  }
  if (value is _RangeCarrier) {
    return <String, Object?>{
      'startLineNumber': value.startLineNumber,
      'startColumn': value.startColumn,
      'endLineNumber': value.endLineNumber,
      'endColumn': value.endColumn,
    };
  }
  if (value is List) return value.map(_stable).toList();
  if (value is Map) {
    final Map<String, Object?> map = value.cast<String, Object?>();
    final List<String> keys = map.keys.toList()..sort();
    final Map<String, Object?> out = <String, Object?>{};
    for (final String key in keys) {
      if (key.startsWith('_')) continue;
      final Object? item = map[key];
      if (item is Function) continue;
      out[key] = _stable(item);
    }
    return out;
  }
  return value;
}

_LineRange _mkLineRange(Object? spec) {
  final List<Object?> values = (spec as List<Object?>?) ?? <Object?>[0, 0];
  return _LineRange(values[0] as num, values[1] as num);
}

_RangeCarrier _mkRange(Object? spec) {
  final List<Object?> values = (spec as List<Object?>?) ?? <Object?>[0, 0, 0, 0];
  return _RangeCarrier(values[0] as num, values[1] as num, values[2] as num,
      values[3] as num);
}

LineRangeMapping _mkMapping(Map<String, Object?> spec) {
  final Object? inner = spec['innerChanges'];
  final List<_InnerChange>? innerChanges = inner == null
      ? null
      : (inner as List<Object?>)
          .map((Object? c) => _InnerChange(
                _mkRange(_map(c)['originalRange']),
                _mkRange(_map(c)['modifiedRange']),
              ))
          .toList();
  return LineRangeMapping(
    _mkLineRange(spec['original']),
    _mkLineRange(spec['modified']),
    innerChanges,
  );
}

DiffState? _mkDiff(Object? spec) {
  if (spec == null) return null;
  final List<Object?> mappings =
      (_map(spec)['mappings'] as List<Object?>?) ?? <Object?>[];
  return DiffState(mappings
      .map((Object? m) => DiffMapping(_mkMapping(_map(m))))
      .toList());
}

DiffEditorViewModel? _mkModel(Object? spec) {
  if (spec == null) return null;
  final Map<String, Object?> map = _map(spec);
  return DiffEditorViewModel._(
    map['label'] as String? ?? 'model',
    _Obs<DiffState?>(_mkDiff(map['diff'])),
  );
}

Map<String, Object?> _snapshot(String label, DiffEditorOptions instance) {
  final Object? model = instance._model.get();
  final Map<String, Object?> derived = <String, Object?>{};
  for (final String name in _derivedNames) {
    derived[name] = _switchDerived(instance, name);
  }
  final Map<String, Object?> current = <String, Object?>{
    'label': label,
    'options': _stable(instance._options.get()),
    'editorOptionsSame': identical(instance.editorOptions, instance._options),
    'derived': derived,
    'state': <String, Object?>{
      'width': instance._diffEditorWidth.get(),
      'layout': instance._widthBasedLayout.get(),
      'screenReader': instance._screenReaderMode.get(),
      'model': model is DiffEditorViewModel ? model.label : null,
    },
    'events': _events.map(_stable).toList(),
  };
  _events.clear();
  return current;
}

Object? _switchDerived(DiffEditorOptions instance, String name) {
  switch (name) {
    case 'couldShowInlineViewBecauseOfSize':
      return instance.couldShowInlineViewBecauseOfSize.get();
    case 'renderOverviewRuler':
      return instance.renderOverviewRuler.get();
    case 'renderSideBySideInAutomaticMode':
      return instance.renderSideBySideInAutomaticMode.get();
    case 'renderSideBySide':
      return instance.renderSideBySide.get();
    case 'temporaryInlineMode':
      return instance.temporaryInlineMode.get();
    case 'readOnly':
      return instance.readOnly.get();
    case 'shouldRenderOldRevertArrows':
      return instance.shouldRenderOldRevertArrows.get();
    case 'shouldRenderGutterMenu':
      return instance.shouldRenderGutterMenu.get();
    case 'renderIndicators':
      return instance.renderIndicators.get();
    case 'enableSplitViewResizing':
      return instance.enableSplitViewResizing.get();
    case 'splitViewDefaultRatio':
      return instance.splitViewDefaultRatio.get();
    case 'ignoreTrimWhitespace':
      return instance.ignoreTrimWhitespace.get();
    case 'maxComputationTimeMs':
      return instance.maxComputationTimeMs.get();
    case 'showMoves':
      return instance.showMoves.get();
    case 'isInEmbeddedEditor':
      return instance.isInEmbeddedEditor.get();
    case 'diffWordWrap':
      return instance.diffWordWrap.get();
    case 'originalEditable':
      return instance.originalEditable.get();
    case 'diffCodeLens':
      return instance.diffCodeLens.get();
    case 'accessibilityVerbose':
      return instance.accessibilityVerbose.get();
    case 'diffAlgorithm':
      return instance.diffAlgorithm.get();
    case 'showEmptyDecorations':
      return instance.showEmptyDecorations.get();
    case 'onlyShowAccessibleDiffViewer':
      return instance.onlyShowAccessibleDiffViewer.get();
    case 'compactMode':
      return instance.compactMode.get();
    case 'trueInlineDiffRenderingEnabled':
      return instance.trueInlineDiffRenderingEnabled.get();
    case 'useTrueInlineDiffRendering':
      return instance.useTrueInlineDiffRendering.get();
    case 'hideUnchangedRegions':
      return instance.hideUnchangedRegions.get();
    case 'hideUnchangedRegionsRevealLineCount':
      return instance.hideUnchangedRegionsRevealLineCount.get();
    case 'hideUnchangedRegionsContextLineCount':
      return instance.hideUnchangedRegionsContextLineCount.get();
    case 'hideUnchangedRegionsMinimumLineCount':
      return instance.hideUnchangedRegionsMinimumLineCount.get();
    case 'shouldRenderInlineViewInSmartMode':
      return instance.shouldRenderInlineViewInSmartMode.get();
    case 'inlineViewHideOriginalLineNumbers':
      return instance.inlineViewHideOriginalLineNumbers.get();
    default:
      throw StateError('unknown derived $name');
  }
}

void _applyStep(Map<String, Object?> step, DiffEditorOptions instance,
    IAccessibilityService accessibility) {
  if (step.containsKey('setWidth')) {
    final num? smooth = step['smoothResizeStartWidth'] as num?;
    if (smooth == null) {
      instance.setWidth(step['setWidth'] as num);
    } else {
      instance.setWidth(step['setWidth'] as num, smooth);
    }
  }
  if (step.containsKey('updateOptions')) {
    instance.updateOptions(_map(step['updateOptions']));
  }
  if (step.containsKey('resetWidthBasedLayout')) {
    if (step['transaction'] == true) {
      transaction((tx) => instance.resetWidthBasedLayout(tx));
    } else {
      instance.resetWidthBasedLayout();
    }
  }
  if (step.containsKey('setModel')) {
    instance.setModel(_mkModel(step['setModel']));
  }
  if (step.containsKey('setDiff')) {
    final Object? model = instance._model.get();
    if (model is DiffEditorViewModel) model.setDiff(step['setDiff']);
  }
  if (step.containsKey('setScreenReader')) {
    accessibility._screenReaderOptimized = step['setScreenReader'] == true;
    accessibility.onDidChangeScreenReaderOptimized.fire();
  }
}

Map<String, Object?> _runScenario(Map<String, dynamic> config) {
  final IAccessibilityService accessibility =
      IAccessibilityService(config['screenReader'] == true);
  final DiffEditorOptions instance = DiffEditorOptions(
    _map(config['options']),
    accessibility,
  );
  _label(instance._options, '_options');
  _label(instance._diffEditorWidth, '_diffEditorWidth');
  _label(instance._widthBasedLayout, '_widthBasedLayout');
  _label(instance._screenReaderMode, '_screenReaderMode');
  _label(instance._model, '_model');
  final Object? initialModel = instance._model.get();
  if (initialModel is DiffEditorViewModel) {
    _label(initialModel._diff, 'diff');
  }
  _events.clear();

  final List<Object?> snapshots = <Object?>[_snapshot('init', instance)];
  for (final Object? rawStep in config['steps'] as List<Object?>? ?? <Object?>[]) {
    final Map<String, Object?> step = _map(rawStep);
    _applyStep(step, instance, accessibility);
    final Object? model = instance._model.get();
    if (model is DiffEditorViewModel) _label(model._diff, 'diff');
    snapshots.add(_snapshot(step['label'] as String, instance));
  }
  return <String, Object?>{'snapshots': snapshots};
}

Map<String, Object?> _helperResult(Map<String, Object?> spec) {
  final List<Object?> mappings =
      (spec['mappings'] as List<Object?>?) ?? <Object?>[];
  final DiffState diff = _mkDiff(<String, Object?>{'mappings': mappings})!;
  final LineRangeMapping? first = mappings.isEmpty
      ? null
      : _mkMapping(_map(mappings.first));
  return <String, Object?>{
    'name': spec['name'],
    'insertion': first == null ? null : isInsertion(first),
    'deletion': first == null ? null : isDeletion(first),
    'simpleWithoutTrue': isSimpleDiff(diff, false),
    'simpleWithTrue': isSimpleDiff(diff, true),
  };
}

Map<String, Object?> _validationResult(Map<String, Object?> spec) {
  final Map<String, Object?> defaults = _baseDefaults();
  final Map<String, Object?> overrides = _map(spec['defaults']);
  for (final String key in overrides.keys) {
    final Object? value = overrides[key];
    if (value is Map && defaults[key] is Map) {
      (defaults[key] as Map<String, Object?>).addAll(value.cast<String, Object?>());
    } else {
      defaults[key] = value;
    }
  }
  final Map<String, Object?> result =
      validateDiffEditorOptions(_map(spec['options']), defaults);
  return <String, Object?>{
    'name': spec['name'],
    'result': _stable(result),
  };
}

Map<String, Object?> replayScenario(
    String category, Map<String, dynamic> config) {
  _resetReactivity();
  switch (category) {
    case 'meta':
      return <String, Object?>{
        'exports': <Object?>['DiffEditorOptions'],
      };
    case 'scenario':
      return _runScenario(config);
    case 'helpers':
      return <String, Object?>{
        'results': (config['cases'] as List<Object?>)
            .map((Object? c) => _helperResult(_map(c)))
            .toList(),
      };
    case 'validation':
      return <String, Object?>{
        'results': (config['cases'] as List<Object?>)
            .map((Object? c) => _validationResult(_map(c)))
            .toList(),
      };
    default:
      throw StateError('unknown category $category');
  }
}
