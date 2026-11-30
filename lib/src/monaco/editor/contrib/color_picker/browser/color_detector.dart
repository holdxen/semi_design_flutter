// Port of vscode/src/vs/editor/contrib/color_picker/browser/colorDetector.ts @bfbf12b (322 lines). Translated 1:1. Do not refactor.
//
// Adaptations (no algorithm/control-flow change):
//   - `ICodeEditor`, `ITextModel`, `IConfigurationService`, `ILanguageFeaturesService`,
//     `ILanguageFeatureDebounceService` and all decoration carriers are opaque
//     dynamic objects supplied by the host.
//   - `createCancelablePromise`, `TimeoutTimer`, `StopWatch`, `getColors`,
//     `DynamicCssRules` and `onUnexpectedError` go through the injectable
//     [ColorDetectorEnvironment] so the flow can be replayed headlessly.
//   - Erased carriers (`IColorData`, `IModelDeltaDecoration`,
//     `ModelDecorationOptions.EMPTY`) become local classes/constants.
//   - Registration/lazy init: the source has no top-level registration
//     statements; Dart top-level initializers (the injected marker and the
//     environment) are lazy by language semantics.
//   - `truthSnapshot`/`*ForReplay` members expose internal state for replay only.
// ---------------------------------------------------------------------------

import '../../../../base/common/async.dart' as async;
import '../../../../base/common/cancellation.dart' show CancellationToken;
import '../../../../base/common/color.dart' show RGBA;
import '../../../../base/common/errors.dart' as errors;
import '../../../../base/common/event.dart' show Emitter, Event;
import '../../../../base/common/lifecycle.dart'
    show Disposable, DisposableStore, IDisposable, toDisposable;
import '../../../../base/common/stopwatch.dart' show StopWatch;
import '../../../../base/common/strings.dart' show noBreakWhitespace;
import '../../../browser/editor_dom.dart' as editor_dom;
import '../../../common/config/editor_options.dart' show EditorOption;
import '../../../common/core/position.dart' show Position;
import '../../../common/core/range.dart' show Range;
import './color.dart' as color;

/// 1:1: `export const ColorDecorationInjectedTextMarker = Object.create({})`.
/// Dart top-level finals are lazily initialized on first access.
final Object ColorDecorationInjectedTextMarker = Object();

/// 1:1: erased `ModelDecorationOptions.EMPTY` sentinel.
class ModelDecorationOptions {
  static const Object EMPTY = Object();
}

/// 1:1: `CancelablePromise<IColorData[]>` factory seam.
typedef ColorDetectorComputeCallback = Future<List<Object?>> Function(
    CancellationToken token);

/// 1:1: timeout seam (`cancelAndSet` / `cancel`).
abstract class ColorDetectorTimeoutTimer {
  void cancelAndSet(void Function() runner, num timeout);

  void cancel();
}

class ColorDetectorRealTimeoutTimer implements ColorDetectorTimeoutTimer {
  final async.TimeoutTimer _timer = async.TimeoutTimer();

  @override
  void cancelAndSet(void Function() runner, num timeout) =>
      _timer.cancelAndSet(runner, timeout.toInt());

  @override
  void cancel() => _timer.cancel();
}

/// 1:1: `StopWatch` seam.
abstract class ColorDetectorStopWatch {
  num elapsed();
}

class ColorDetectorRealStopWatch implements ColorDetectorStopWatch {
  final StopWatch _stopWatch = StopWatch(false);

  @override
  num elapsed() => _stopWatch.elapsed();
}

/// 1:1: `DynamicCssRules` seam.
abstract class ColorDetectorRuleFactory implements IDisposable {
  Object createClassNameRef(Map<String, Object?> options);
}

class ColorDetectorRealRuleFactory implements ColorDetectorRuleFactory {
  late final editor_dom.DynamicCssRules _rules;

  ColorDetectorRealRuleFactory(Object editor) {
    _rules = editor_dom.DynamicCssRules(editor);
  }

  @override
  Object createClassNameRef(Map<String, Object?> options) =>
      _rules.createClassNameRef(options);

  @override
  void dispose() => _rules.dispose();
}

/// 1:1: module environment (host may inject headless fakes).
class ColorDetectorEnvironment {
  ColorDetectorEnvironment({
    required this.createCancelablePromise,
    required this.createTimeoutTimer,
    required this.createStopWatch,
    required this.getColors,
    required this.createRuleFactory,
    required this.onUnexpectedError,
  });

  factory ColorDetectorEnvironment.defaultEnvironment() =>
      ColorDetectorEnvironment(
        createCancelablePromise: (callback) =>
            async.createCancelablePromise<List<Object?>>(callback),
        createTimeoutTimer: () => ColorDetectorRealTimeoutTimer(),
        createStopWatch: () => ColorDetectorRealStopWatch(),
        getColors: (Object provider, Object model, CancellationToken token,
                String defaultEnablement) async =>
            (await color.getColors(provider as dynamic, model, token,
                    defaultEnablement))
                .cast<Object?>(),
        createRuleFactory: (Object editor) =>
            ColorDetectorRealRuleFactory(editor),
        onUnexpectedError: (Object? error) {
          errors.onUnexpectedError(error);
        },
      );

  final async.CancelablePromise<List<Object?>> Function(
      ColorDetectorComputeCallback callback) createCancelablePromise;

  final ColorDetectorTimeoutTimer Function() createTimeoutTimer;

  final ColorDetectorStopWatch Function() createStopWatch;

  final Future<List<Object?>> Function(Object provider, Object model,
      CancellationToken token, String defaultEnablement) getColors;

  final ColorDetectorRuleFactory Function(Object editor) createRuleFactory;

  final void Function(Object? error) onUnexpectedError;
}

/// 1:1: module environment (mutable seam used by truth replay).
ColorDetectorEnvironment colorDetectorEnvironment =
    ColorDetectorEnvironment.defaultEnvironment();

/// 1:1: erased `IEditorDecorationsCollection` carrier.
abstract class IColorDetectorDecorationsCollection {
  void set(List<Object?> decorations);

  void clear();

  bool has(Object decoration);

  /// Replay aid: mirrors the fake collection's stored decorations.
  List<Object?> truthSnapshot();
}

/// 1:1: JS-style number rendering used by `rgba(...)` template strings.
String _jsNumber(num value) {
  if (value is int) return value.toString();
  final double asDouble = value.toDouble();
  if (asDouble == asDouble.roundToDouble() && asDouble.abs() < 1e21) {
    return asDouble.round().toString();
  }
  return asDouble.toString();
}

/// 1:1: describe an erased `IColorData` carrier for replay.
Map<String, Object?> _describeColorData(Object? data) {
  if (data == null) return <String, Object?>{};
  final dynamic d = data;
  final dynamic range = d.colorInfo.range;
  final dynamic c = d.colorInfo.color;
  final RGBA rgba = RGBA(
    ((c.red as num) * 255).round(),
    ((c.green as num) * 255).round(),
    ((c.blue as num) * 255).round(),
    c.alpha as num,
  );
  return <String, Object?>{
    'range': <Object?>[
      range.startLineNumber,
      range.startColumn,
      range.endLineNumber,
      range.endColumn,
    ],
    'rgba': 'rgba(${_jsNumber(rgba.r)}, ${_jsNumber(rgba.g)}, '
        '${_jsNumber(rgba.b)}, ${_jsNumber(rgba.a)})',
    'provider': d.provider,
  };
}

/// 1:1: `export class ColorDetector extends Disposable implements IEditorContribution`.
class ColorDetector extends Disposable {
  static const String ID = 'editor.contrib.colorDetector';

  static const int RECOMPUTE_TIME = 1000; // ms

  static const double colorDecoratorInnerWidthInEm = 0.8;
  static const double colorDecoratorMarginInEm = 0.2;

  late final DisposableStore _localToDispose;
  async.CancelablePromise<List<Object?>>? _computePromise;
  ColorDetectorTimeoutTimer? _timeoutTimer;
  late final dynamic _debounceInformation;

  List<String> _decorationsIds = <String>[];
  final Map<String, Object?> _colorDatas = <String, Object?>{};

  late final IColorDetectorDecorationsCollection _colorDecoratorIds;

  bool _isColorDecoratorsEnabled = false;
  String _defaultColorDecoratorsEnablement = 'auto';

  late final ColorDetectorRuleFactory _ruleFactory;

  late final DecoratorLimitReporter _decoratorLimitReporter;

  late final DisposableStore _colorDecorationClassRefs;

  bool _hasDecoratorSizeProperties = false;

  /// Replay aid: mirrors TS `Disposable._isDisposed`.
  bool _disposedForReplay = false;

  ColorDetector(
    this._editor,
    this._configurationService,
    this._languageFeaturesService,
    Object languageFeatureDebounceService,
  ) : super() {
    _localToDispose = register(DisposableStore());
    _decoratorLimitReporter = register(DecoratorLimitReporter());
    _colorDecorationClassRefs = register(DisposableStore());

    _colorDecoratorIds = (_editor as dynamic).createDecorationsCollection()
        as IColorDetectorDecorationsCollection;
    _ruleFactory = register(colorDetectorEnvironment.createRuleFactory(_editor));
    // `for` is a Dart keyword; invoke the TS service method by name.
    _debounceInformation = (languageFeatureDebounceService as dynamic)
        .noSuchMethod(Invocation.method(Symbol('for'), <Object?>[
      (_languageFeaturesService as dynamic).colorProvider,
      'Document Colors',
      <String, Object?>{'min': ColorDetector.RECOMPUTE_TIME},
    ]));
    register((_editor as dynamic).onDidChangeModel(() {
      _isColorDecoratorsEnabled = isEnabled();
      updateColors();
    }));
    register((_editor as dynamic).onDidChangeModelLanguage(() =>
        updateColors()));
    register((_languageFeaturesService as dynamic).colorProvider.onDidChange(
        () => updateColors()));
    register((_editor as dynamic).onDidChangeConfiguration((Object e) {
      final bool prevIsEnabled = _isColorDecoratorsEnabled;
      _isColorDecoratorsEnabled = isEnabled();
      _defaultColorDecoratorsEnablement =
          (_editor as dynamic).getOption(EditorOption.defaultColorDecorators)
              as String;
      final bool updatedColorDecoratorsSetting =
          prevIsEnabled != _isColorDecoratorsEnabled ||
              (e as dynamic).hasChanged(EditorOption.colorDecoratorsLimit) as bool;
      final bool updatedDefaultColorDecoratorsSetting =
          (e as dynamic).hasChanged(EditorOption.defaultColorDecorators) as bool;
      if (updatedColorDecoratorsSetting ||
          updatedDefaultColorDecoratorsSetting) {
        if (_isColorDecoratorsEnabled) {
          updateColors();
        } else {
          removeAllDecorations();
        }
      }
    }));

    _timeoutTimer = null;
    _computePromise = null;
    _isColorDecoratorsEnabled = isEnabled();
    _defaultColorDecoratorsEnablement =
        (_editor as dynamic).getOption(EditorOption.defaultColorDecorators)
            as String;
    updateColors();
  }

  final Object _editor;
  final Object _configurationService;
  final Object _languageFeaturesService;

  bool isEnabled() {
    final Object? model = (_editor as dynamic).getModel();
    if (model == null) {
      return false;
    }
    final String languageId = (model as dynamic).getLanguageId() as String;
    // handle deprecated settings. [languageId].colorDecorators.enable
    final Object? deprecatedConfig =
        (_configurationService as dynamic).getValue(languageId);
    if (deprecatedConfig != null && deprecatedConfig is Map) {
      final Object? colorDecorators = deprecatedConfig['colorDecorators'];
      if (colorDecorators is Map &&
          colorDecorators['enable'] != null &&
          colorDecorators['enable'] == false) {
        return colorDecorators['enable'] as bool;
      }
    }

    return (_editor as dynamic).getOption(EditorOption.colorDecorators) as bool;
  }

  /// 1:1: `public get limitReporter()`.
  DecoratorLimitReporter get limitReporter => _decoratorLimitReporter;

  /// 1:1: `static get(editor)`.
  static ColorDetector? get(Object editor) =>
      (editor as dynamic).getContribution(ID) as ColorDetector?;

  @override
  void dispose() {
    _disposedForReplay = true;
    stop();
    removeAllDecorations();
    super.dispose();
  }

  void updateColors() {
    stop();

    if (!_isColorDecoratorsEnabled) {
      removeAllDecorations();
      return;
    }
    final Object? model = (_editor as dynamic).getModel();

    if (model == null ||
        !((_languageFeaturesService as dynamic).colorProvider.has(model)
            as bool)) {
      return;
    }

    final IDisposable contentListener =
        (_editor as dynamic).onDidChangeModelContent(() {
          if (_timeoutTimer == null) {
            _timeoutTimer = colorDetectorEnvironment.createTimeoutTimer();
            _timeoutTimer!.cancelAndSet(() {
              _timeoutTimer = null;
              beginCompute();
            }, _debounceInformation.get(model) as num);
          }
        }) as IDisposable;
    _localToDispose.add(contentListener);
    beginCompute();
  }

  Future<void> beginCompute() async {
    _computePromise = colorDetectorEnvironment.createCancelablePromise(
        (CancellationToken token) async {
      final Object? model = (_editor as dynamic).getModel();
      if (model == null) {
        return <Object?>[];
      }
      final ColorDetectorStopWatch sw =
          colorDetectorEnvironment.createStopWatch();
      final List<Object?> colors =
          await colorDetectorEnvironment.getColors(
        (_languageFeaturesService as dynamic).colorProvider,
        model,
        token,
        _defaultColorDecoratorsEnablement,
      );
      _debounceInformation.update(model, sw.elapsed());
      return colors;
    });
    try {
      final List<Object?> colors = await _computePromise!;
      updateDecorations(colors);
      updateColorDecorators(colors);
      _computePromise = null;
    } catch (e) {
      colorDetectorEnvironment.onUnexpectedError(e);
    }
  }

  void stop() {
    if (_timeoutTimer != null) {
      _timeoutTimer!.cancel();
      _timeoutTimer = null;
    }
    if (_computePromise != null) {
      _computePromise!.cancel();
      _computePromise = null;
    }
    _localToDispose.clear();
  }

  void updateDecorations(List<Object?> colorDatas) {
    final List<Object?> decorations = colorDatas.map((Object? c) {
      final dynamic d = c;
      final dynamic range = d.colorInfo.range;
      return <String, Object?>{
        'range': <Object?>[
          range.startLineNumber,
          range.startColumn,
          range.endLineNumber,
          range.endColumn,
        ],
        'options': ModelDecorationOptions.EMPTY,
      };
    }).toList();

    (_editor as dynamic).changeDecorations((Object changeAccessor) {
      _decorationsIds =
          (changeAccessor as dynamic).deltaDecorations(_decorationsIds, decorations)
              as List<String>;
      _colorDatas.clear();
      for (int i = 0; i < _decorationsIds.length; i++) {
        _colorDatas[_decorationsIds[i]] = colorDatas[i];
      }
    });
  }

  void updateColorDecorators(List<Object?> colorData) {
    _colorDecorationClassRefs.clear();

    final List<Object?> decorations = <Object?>[];
    final double widthInEm = ColorDetector.colorDecoratorInnerWidthInEm +
        2 * ColorDetector.colorDecoratorMarginInEm;

    final int limit =
        (_editor as dynamic).getOption(EditorOption.colorDecoratorsLimit) as int;

    for (int i = 0; i < colorData.length && decorations.length < limit; i++) {
      final dynamic d = colorData[i];
      final dynamic c = d.colorInfo.color;
      final RGBA rgba = RGBA(
        ((c.red as num) * 255).round(),
        ((c.green as num) * 255).round(),
        ((c.blue as num) * 255).round(),
        c.alpha as num,
      );
      final String color = 'rgba(${_jsNumber(rgba.r)}, ${_jsNumber(rgba.g)}, '
          '${_jsNumber(rgba.b)}, ${_jsNumber(rgba.a)})';

      final Object ref = _colorDecorationClassRefs.add(
        _ruleFactory.createClassNameRef(<String, Object?>{
          'backgroundColor': color,
        }) as IDisposable,
      );
      final String className = (ref as dynamic).className as String;

      final dynamic range = d.colorInfo.range;
      decorations.add(<String, Object?>{
        'range': <Object?>[
          range.startLineNumber,
          range.startColumn,
          range.endLineNumber,
          range.endColumn,
        ],
        'options': <String, Object?>{
          'description': 'colorDetector',
          'before': <String, Object?>{
            'content': noBreakWhitespace,
            'inlineClassName': '$className colorpicker-color-decoration',
            'inlineClassNameAffectsLetterSpacing': true,
            'attachedData': ColorDecorationInjectedTextMarker,
            'widthInEm': widthInEm,
          },
        },
      });
    }
    final Object? limited = limit < colorData.length ? limit : false;
    _decoratorLimitReporter.update(colorData.length, limited);

    if (decorations.isNotEmpty) {
      ensureDecoratorSizeProperties();
    }
    _colorDecoratorIds.set(decorations);
  }

  /// 1:1: `ensureDecoratorSizeProperties()`.
  void ensureDecoratorSizeProperties() {
    if (_hasDecoratorSizeProperties) {
      return;
    }
    _hasDecoratorSizeProperties = true;
    final Object editorDomNode = (_editor as dynamic).getContainerDomNode();
    (editorDomNode as dynamic).style.setProperty(
        '--vscode-colorPicker-colorDecoratorWidth',
        '${ColorDetector.colorDecoratorInnerWidthInEm}em');
    (editorDomNode as dynamic).style.setProperty(
        '--vscode-colorPicker-colorDecoratorMargin',
        '${ColorDetector.colorDecoratorMarginInEm}em');
    register(toDisposable(() {
      (editorDomNode as dynamic).style
          .removeProperty('--vscode-colorPicker-colorDecoratorWidth');
      (editorDomNode as dynamic).style
          .removeProperty('--vscode-colorPicker-colorDecoratorMargin');
    }));
  }

  void removeAllDecorations() {
    (_editor as dynamic).removeDecorations(_decorationsIds);
    _decorationsIds = <String>[];
    _colorDecoratorIds.clear();
    _colorDecorationClassRefs.clear();
  }

  /// 1:1: `getColorData(position)`.
  Object? getColorData(Position position) {
    final Object? model = (_editor as dynamic).getModel();
    if (model == null) {
      return null;
    }

    final List<Object?> decorations =
        ((model as dynamic).getDecorationsInRange(
                Range.fromPositions(position, end: position)) as List<Object?>?)
            ?.where((Object? d) => _colorDatas.containsKey((d as dynamic).id))
            .toList() ??
        <Object?>[];

    if (decorations.isEmpty) {
      return null;
    }

    return _colorDatas[(decorations[0] as dynamic).id as String];
  }

  /// 1:1: `isColorDecoration(decoration)`.
  bool isColorDecoration(Object decoration) =>
      _colorDecoratorIds.has(decoration);

  /// Replay aid: mirrors the TS snapshot of detector state.
  Map<String, Object?> truthSnapshot() => <String, Object?>{
        'enabled': _isColorDecoratorsEnabled,
        'defaultEnablement': _defaultColorDecoratorsEnablement,
        'decorationIds': _decorationsIds.toList(),
        'colorDatas': _colorDatas.entries
            .map((MapEntry<String, Object?> entry) => <Object?>[
                  entry.key,
                  _describeColorData(entry.value),
                ])
            .toList(),
        'colorDecoratorIds': _colorDecoratorIds.truthSnapshot(),
        'hasDecoratorSizeProperties': _hasDecoratorSizeProperties,
        'limitReporter': <String, Object?>{
          'computed': _decoratorLimitReporter.computed,
          'limited': _decoratorLimitReporter.limited,
        },
        'disposed': _disposedForReplay,
      };

  /// Replay aid: the decoration collection instance (for identity checks).
  IColorDetectorDecorationsCollection get colorDecoratorIdsForReplay =>
      _colorDecoratorIds;
}

/// 1:1: `export class DecoratorLimitReporter extends Disposable`.
class DecoratorLimitReporter extends Disposable {
  late final Emitter<void> _onDidChange;

  DecoratorLimitReporter() : super() {
    _onDidChange = register(Emitter<void>());
  }

  /// 1:1: `public readonly onDidChange: Event<void>`.
  Event<void> get onDidChange => _onDidChange.event;

  int _computed = 0;
  Object? _limited = false;

  /// Replay aid: number of `fire()` calls.
  int fireCountForReplay = 0;

  int get computed => _computed;
  Object? get limited => _limited;

  void update(int computed, Object? limited) {
    if (computed != _computed || limited != _limited) {
      _computed = computed;
      _limited = limited;
      fireCountForReplay++;
      _onDidChange.fire(null);
    }
  }
}
