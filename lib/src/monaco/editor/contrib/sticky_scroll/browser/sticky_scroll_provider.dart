// 1:1 port of vs/editor/contrib/stickyScroll/browser/stickyScrollProvider.ts @bfbf12b (252 lines).
// External collaborators (editor, services, model provider, scheduler, events)
// are injected through [StickyScrollProviderEnvironment] so the candidate
// selection algorithm can be replayed headlessly; algorithms are unchanged.

import '../../../../base/common/arrays.dart' show binarySearch;
import '../../stickyScroll/browser/sticky_scroll_element.dart'
    show StickyElement, StickyModel, StickyRange;

/// 1:1: `export class StickyLineCandidate`.
class StickyLineCandidate {
  StickyLineCandidate(
    this.startLineNumber,
    this.endLineNumber,
    this.top,
    this.height,
  );

  final int startLineNumber;
  final int endLineNumber;
  final int top;
  final int height;

  @override
  bool operator ==(Object other) =>
      other is StickyLineCandidate &&
      other.startLineNumber == startLineNumber &&
      other.endLineNumber == endLineNumber &&
      other.top == top &&
      other.height == height;

  @override
  int get hashCode =>
      Object.hash(startLineNumber, endLineNumber, top, height);

  @override
  String toString() =>
      'StickyLineCandidate($startLineNumber, $endLineNumber, $top, $height)';
}

/// 1:1 seam surface for the injected collaborators.
typedef SspRegister = Object Function(Object disposable);
typedef SspNewScheduler = Object Function(void Function() callback, int delay);
typedef SspSchedule = void Function(Object scheduler);
typedef SspNewDisposableStore = Object Function();
typedef SspStoreClear = void Function(Object store);
typedef SspStoreAdd = Object Function(Object store, Object disposable);
typedef SspOnDidChangeConfiguration = Object Function(
    Object editor, void Function(Object event) handler);
typedef SspEventHasChanged = bool Function(Object event, Object option);
typedef SspGetOption = Object Function(Object editor, Object option);
typedef SspOptionEnabled = bool Function(Object option);
typedef SspOnDidChangeModel = Object Function(
    Object editor, void Function() handler);
typedef SspOnDidChangeHiddenAreas = Object Function(
    Object editor, void Function() handler);
typedef SspOnDidChangeModelContent = Object Function(
    Object editor, void Function() handler);
typedef SspOnDidChangeSymbols = Object Function(
    Object service, void Function() handler);
typedef SspToDisposable = Object Function(void Function() fn);
typedef SspFire = void Function(Object emitter);
typedef SspNewEmitter = Object Function();
typedef SspDispose = void Function(Object disposable);
typedef SspDisposeTokenSource = void Function(Object source, bool cancel);
typedef SspNewTokenSource = Object Function();
typedef SspTokenIsCancelled = bool Function(Object token);
typedef SspHasModel = bool Function(Object editor);
typedef SspGetModel = Object Function(Object editor);
typedef SspNewModelProvider = Object Function(
    Object editor,
    void Function() onDidUpdate,
    Object languageConfigurationService,
    Object languageFeaturesService);
typedef SspModelProviderUpdate = Future<Object?> Function(
    Object provider, Object token);
typedef SspModelVersion = int Function(Object model);
typedef SspModelElement = Object? Function(Object model);
typedef SspIsTooLarge = bool Function(Object model);
typedef SspGetLineHeight = int Function(Object editor, Object position);
typedef SspNewPosition = Object Function(int lineNumber, int column);
typedef SspNewRange = Object Function(
    int startLineNumber, int startColumn, int endLineNumber, int endColumn);
typedef SspIsValidRange = bool Function(Object model, Object range);
typedef SspGetHiddenAreas = List<Object>? Function(Object editor);
typedef SspHiddenStart = int Function(Object hiddenRange);
typedef SspHiddenEnd = int Function(Object hiddenRange);

/// 1:1: injected environment.
class StickyScrollProviderEnvironment {
  StickyScrollProviderEnvironment({
    required this.register,
    required this.newScheduler,
    required this.schedule,
    required this.newDisposableStore,
    required this.storeClear,
    required this.storeAdd,
    required this.onDidChangeConfiguration,
    required this.eventHasChanged,
    required this.getOption,
    required this.optionEnabled,
    required this.onDidChangeModel,
    required this.onDidChangeHiddenAreas,
    required this.onDidChangeModelContent,
    required this.onDidChangeSymbols,
    required this.toDisposable,
    required this.fire,
    required this.newEmitter,
    required this.dispose,
    required this.disposeTokenSource,
    required this.newTokenSource,
    required this.tokenIsCancelled,
    required this.hasModel,
    required this.getModel,
    required this.newModelProvider,
    required this.modelProviderUpdate,
    required this.modelVersion,
    required this.modelElement,
    required this.isTooLarge,
    required this.getLineHeight,
    required this.newPosition,
    required this.newRange,
    required this.isValidRange,
    required this.getHiddenAreas,
    required this.hiddenStart,
    required this.hiddenEnd,
  });

  final SspRegister register;
  final SspNewScheduler newScheduler;
  final SspSchedule schedule;
  final SspNewDisposableStore newDisposableStore;
  final SspStoreClear storeClear;
  final SspStoreAdd storeAdd;
  final SspOnDidChangeConfiguration onDidChangeConfiguration;
  final SspEventHasChanged eventHasChanged;
  final SspGetOption getOption;
  final SspOptionEnabled optionEnabled;
  final SspOnDidChangeModel onDidChangeModel;
  final SspOnDidChangeHiddenAreas onDidChangeHiddenAreas;
  final SspOnDidChangeModelContent onDidChangeModelContent;
  final SspOnDidChangeSymbols onDidChangeSymbols;
  final SspToDisposable toDisposable;
  final SspFire fire;
  final SspNewEmitter newEmitter;
  final SspDispose dispose;
  final SspDisposeTokenSource disposeTokenSource;
  final SspNewTokenSource newTokenSource;
  final SspTokenIsCancelled tokenIsCancelled;
  final SspHasModel hasModel;
  final SspGetModel getModel;
  final SspNewModelProvider newModelProvider;
  final SspModelProviderUpdate modelProviderUpdate;
  final SspModelVersion modelVersion;
  final SspModelElement modelElement;
  final SspIsTooLarge isTooLarge;
  final SspGetLineHeight getLineHeight;
  final SspNewPosition newPosition;
  final SspNewRange newRange;
  final SspIsValidRange isValidRange;
  final SspGetHiddenAreas getHiddenAreas;
  final SspHiddenStart hiddenStart;
  final SspHiddenEnd hiddenEnd;
}

/// Overridable environment global.
StickyScrollProviderEnvironment stickyScrollProviderEnvironment =
    _defaultEnvironment();

StickyScrollProviderEnvironment _defaultEnvironment() {
  throw UnsupportedError('stickyScrollProviderEnvironment must be supplied');
}

/// 1:1: `StickyLineCandidateProvider` with the injected environment.
class StickyLineCandidateProvider {
  StickyLineCandidateProvider(
    this._editor,
    this._languageFeaturesService,
    this._languageConfigurationService,
    this._env,
  ) {
    _onDidChangeStickyScroll = _env.register(_env.newEmitter());
    onDidChangeStickyScroll = _onDidChangeStickyScroll;
    _sessionStore = _env.register(_env.newDisposableStore());
    _updateSoon = _env.register(
        _env.newScheduler(() => update(), 50));
    _env.register(_env.onDidChangeConfiguration(_editor, (Object event) {
      if (_env.eventHasChanged(event, _stickyScrollOption)) {
        readConfiguration();
      }
    }));
    readConfiguration();
  }

  /// 1:1: `static readonly ID = 'store.contrib.stickyScrollController'`.
  // ignore: constant_identifier_names
  static const String ID = 'store.contrib.stickyScrollController';

  final Object _editor;
  final Object _languageFeaturesService;
  final Object _languageConfigurationService;
  final StickyScrollProviderEnvironment _env;
  final Object _stickyScrollOption = Object();

  late final Object _onDidChangeStickyScroll;
  late final Object onDidChangeStickyScroll;
  late final Object _updateSoon;
  late final Object _sessionStore;

  StickyModel? _model;
  Object? _cts;
  Object? _stickyModelProvider;

  /// 1:1: `readConfiguration()`.
  void readConfiguration() {
    final StickyScrollProviderEnvironment env = _env;
    env.storeClear(_sessionStore);
    final Object options = env.getOption(_editor, _stickyScrollOption);
    if (!env.optionEnabled(options)) {
      return;
    }
    env.storeAdd(_sessionStore, env.onDidChangeModel(_editor, () {
      _model = null;
      updateStickyModelProvider();
      env.fire(_onDidChangeStickyScroll);
      update();
    }));
    env.storeAdd(_sessionStore,
        env.onDidChangeHiddenAreas(_editor, () => update()));
    env.storeAdd(_sessionStore,
        env.onDidChangeModelContent(_editor, () => env.schedule(_updateSoon)));
    env.storeAdd(
      _sessionStore,
      env.onDidChangeSymbols(
        _languageFeaturesService,
        () => update(),
      ),
    );
    env.storeAdd(
      _sessionStore,
      env.toDisposable(() {
        if (_stickyModelProvider != null) {
          env.dispose(_stickyModelProvider!);
        }
        _stickyModelProvider = null;
      }),
    );
    updateStickyModelProvider();
    update();
  }

  /// 1:1: `getVersionId()`.
  int? getVersionId() => _model == null ? null : _env.modelVersion(_model!);

  /// 1:1: `updateStickyModelProvider()`.
  void updateStickyModelProvider() {
    final StickyScrollProviderEnvironment env = _env;
    if (_stickyModelProvider != null) {
      env.dispose(_stickyModelProvider!);
    }
    _stickyModelProvider = null;
    if (env.hasModel(_editor)) {
      _stickyModelProvider = env.newModelProvider(
        _editor,
        () => env.schedule(_updateSoon),
        _languageConfigurationService,
        _languageFeaturesService,
      );
    }
  }

  /// 1:1: `update()`.
  Future<void> update() async {
    final StickyScrollProviderEnvironment env = _env;
    if (_cts != null) {
      env.disposeTokenSource(_cts!, true);
    }
    _cts = env.newTokenSource();
    await updateStickyModel(_cts!);
    env.fire(_onDidChangeStickyScroll);
  }

  /// 1:1: `updateStickyModel(token)`.
  Future<void> updateStickyModel(Object token) async {
    final StickyScrollProviderEnvironment env = _env;
    if (!env.hasModel(_editor) ||
        _stickyModelProvider == null ||
        env.isTooLarge(env.getModel(_editor))) {
      _model = null;
      return;
    }
    final Object? model = await env.modelProviderUpdate(_stickyModelProvider!, token);
    if (!env.tokenIsCancelled(token) && model != null) {
      _model = model as StickyModel;
    }
  }

  /// 1:1: `getCandidateStickyLinesIntersecting(range)`.
  List<StickyLineCandidate> getCandidateStickyLinesIntersecting(
      StickyRange range) {
    final StickyScrollProviderEnvironment env = _env;
    final StickyElement? element =
        _model == null ? null : env.modelElement(_model!) as StickyElement?;
    if (element == null) {
      return <StickyLineCandidate>[];
    }
    final List<StickyLineCandidate> candidates = <StickyLineCandidate>[];
    getCandidateStickyLinesIntersectingFromStickyModel(
      range,
      element,
      candidates,
      0,
      0,
      -1,
    );
    return filterHiddenRanges(candidates);
  }

  /// 1:1: `getCandidateStickyLinesIntersectingFromStickyModel(...)`.
  void getCandidateStickyLinesIntersectingFromStickyModel(
    StickyRange range,
    StickyElement outlineModel,
    List<StickyLineCandidate> result,
    int depth,
    int top,
    int lastStartLineNumber,
  ) {
    final StickyScrollProviderEnvironment env = _env;
    final Object? textModel =
        env.hasModel(_editor) ? env.getModel(_editor) : null;
    if (textModel == null) {
      return;
    }
    if (outlineModel.children.isEmpty) {
      return;
    }
    int lastLine = lastStartLineNumber;
    final List<int> childrenStartLines = <int>[];
    for (final StickyElement child in outlineModel.children) {
      if (child.range != null) {
        childrenStartLines.add(child.range!.startLineNumber);
      }
    }
    final int lowerBound = updateIndex(binarySearch<int>(
        childrenStartLines, range.startLineNumber, (int a, int b) => a - b));
    final int upperBound = updateIndex(binarySearch<int>(
        childrenStartLines, range.endLineNumber, (int a, int b) => a - b));

    for (int i = lowerBound; i <= upperBound; i++) {
      if (i < 0 || i >= outlineModel.children.length) {
        continue;
      }
      final StickyElement child = outlineModel.children[i];
      final StickyRange? childRange = child.range;
      if (childRange == null) {
        continue;
      }
      final int startLineNumber = childRange.startLineNumber;
      final int endLineNumber = childRange.endLineNumber;
      if (endLineNumber > startLineNumber + 1 &&
          range.startLineNumber <= endLineNumber + 1 &&
          startLineNumber - 1 <= range.endLineNumber &&
          startLineNumber != lastLine &&
          env.isValidRange(
            textModel,
            env.newRange(startLineNumber, 1, endLineNumber, 1),
          )) {
        lastLine = startLineNumber;
        final int lineHeight =
            env.getLineHeight(_editor, env.newPosition(startLineNumber, 1));
        result.add(StickyLineCandidate(
            startLineNumber, endLineNumber - 1, top, lineHeight));
        getCandidateStickyLinesIntersectingFromStickyModel(
          range,
          child,
          result,
          depth + 1,
          top + lineHeight,
          startLineNumber,
        );
      }
    }
  }

  /// 1:1: `filterHiddenRanges(candidates)`.
  List<StickyLineCandidate> filterHiddenRanges(
      List<StickyLineCandidate> stickyLineCandidates) {
    final StickyScrollProviderEnvironment env = _env;
    final List<Object>? hiddenRanges = env.getHiddenAreas(_editor);
    if (hiddenRanges == null) {
      return stickyLineCandidates;
    }
    return stickyLineCandidates.where((StickyLineCandidate candidate) {
      return !hiddenRanges.any((Object hiddenRange) =>
          candidate.startLineNumber >= env.hiddenStart(hiddenRange) &&
          candidate.endLineNumber <= env.hiddenEnd(hiddenRange) + 1);
    }).toList();
  }

  /// 1:1: `updateIndex(index)`.
  int updateIndex(int index) {
    if (index == -1) {
      return 0;
    } else if (index < 0) {
      return -index - 2;
    }
    return index;
  }

  /// 1:1: `dispose()` inherited from Disposable (host surface).
  void dispose() {
    // The environment's registered disposables are owned by the host.
  }
}
