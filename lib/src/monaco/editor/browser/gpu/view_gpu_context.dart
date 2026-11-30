// Port of vscode/src/vs/editor/browser/gpu/viewGpuContext.ts @bfbf12b (325 lines). Translated 1:1. Do not refactor.
//
// Adaptations (platform only, no logic changes):
//   - WebGPU / DOM objects (GPUDevice, GPUCanvasContext, FastDomNode, Window,
//     CSSStyleDeclaration, ...) are carried as `dynamic` values supplied by
//     [ViewGpuContextPlatform]; Dart has no DOM or WebGPU bindings.
//   - Service parameters (IInstantiationService, INotificationService,
//     IConfigurationService, IThemeService) remain positional and are called
//     dynamically, matching the TS decorator-injected signatures.
//   - `observableValue` / `runOnChange` use a minimal recompute-on-read carrier
//     so the pure logic can be replayed headlessly (see truth harness).
//   - `Disposable._store` is library-private, so this class owns a local store
//     and forwards `dispose()` to it, as in the other GPU ports.
// ---------------------------------------------------------------------------

import 'dart:async' show Future;
import 'dart:math' show min;

import '../../../base/browser/dom.dart' as DOM
    show DomElement, addDisposableListener, getActiveWindow;
import '../../../base/browser/fast_dom_node.dart' as fastDomNode
    show createFastDomNode;
import '../../../base/common/color.dart' show ColorFormatCSS;
import '../../../base/common/errors.dart' show BugIndicatingError;
import '../../../base/common/event.dart' show Event, eventRunAndSubscribe;
import '../../../base/common/lifecycle.dart'
    show Disposable, DisposableStore, IDisposable;
import '../../../base/common/strings.dart' as strings;
import '../../common/config/editor_options.dart' show EditorOption;
import './atlas/texture_atlas.dart' show TextureAtlas;
import './css/decoration_css_rule_extractor.dart' show DecorationCssRuleExtractor;
import './css/decoration_style_cache.dart' show DecorationStyleCache;
import './gpu_disposable.dart' show GPULifecycle;
import './gpu_utils.dart' as gpuUtils
    show GpuDomBridge, ensureNonNullable, observeDevicePixelDimensions;
import './rectangle_renderer.dart' show RectangleRenderer;

/// 1:1: `IObservable<T>` carrier. Reads recompute the value, sets notify the
/// `runOnChange` subscribers (matching the headless truth harness).
class ViewGpuContextObservable {
  ViewGpuContextObservable(this._value);

  dynamic _value;
  final List<void Function(dynamic value)> _changeHandlers =
      <void Function(dynamic value)>[];

  dynamic get() => _value;
  dynamic read(dynamic reader) => _value;

  void set(dynamic value, [dynamic transaction]) {
    _value = value;
    for (final void Function(dynamic value) handler in List<void Function(dynamic value)>.of(_changeHandlers)) {
      handler(value);
    }
  }

  /// 1:1: `runOnChange(observable, cb)`.
  IDisposable onChange(void Function(dynamic value) handler) {
    _changeHandlers.add(handler);
    return _removeOnChange(_changeHandlers, handler);
  }
}

IDisposable _removeOnChange(
  List<void Function(dynamic value)> handlers,
  void Function(dynamic value) handler,
) {
  return _AnonymousDisposable(() {
    handlers.remove(handler);
  });
}

class _AnonymousDisposable implements IDisposable {
  const _AnonymousDisposable(this._action);
  final void Function() _action;
  @override
  void dispose() => _action();
}

/// Platform surface used instead of direct DOM / WebGPU / global access.
/// The default implementation delegates to the ported helpers; replay tests
/// install a fake via [configureViewGpuContextPlatformForReplay].
abstract class ViewGpuContextPlatform {
  Object createElement(String tagName);
  Object createFastDomNode(Object domNode);
  Object getActiveWindow();
  num getDevicePixelRatio(Object window);
  IDisposable addDisposableListener(
    Object window,
    String type,
    void Function() handler,
  );
  IDisposable runAndSubscribe(Object event, void Function(dynamic e) handler);
  IDisposable runOnChange(
    ViewGpuContextObservable observable,
    void Function(dynamic value) handler,
  );
  ViewGpuContextObservable observableValue(Object owner, Object initial);
  void observableSet(ViewGpuContextObservable observable, dynamic value,
      [dynamic transaction]);
  dynamic observableGet(ViewGpuContextObservable observable);
  String localize(String key, String message);
  Future<dynamic> requestDevice(void Function(String message) fallback);
  dynamic getWebgpuContext(Object domNode);
  IDisposable observeDevicePixelDimensions(
    Object element,
    gpuUtils.GpuDomBridge bridge,
    void Function(num width, num height) callback,
  );
  gpuUtils.GpuDomBridge createGpuDomBridge();
  Object createDecorationCssRuleExtractor();
  Object createDecorationStyleCache();
  bool affectsConfiguration(Object event, String key);
  bool isFullWidthCharacter(int charCode);
  bool parseCssColor(String value);
  List<String> styleKeys(Object style);
  Object styleValue(Object style, String name);
  Object cssPropertyValue(Object style, String name);
}

ViewGpuContextPlatform? _platformOverride;

/// Replay hook: installs a fake platform. Null restores the default platform.
void configureViewGpuContextPlatformForReplay(ViewGpuContextPlatform? platform) =>
    _platformOverride = platform;

ViewGpuContextPlatform _currentPlatform() =>
    _platformOverride ?? const _DefaultViewGpuContextPlatform();

class _DefaultViewGpuContextPlatform implements ViewGpuContextPlatform {
  const _DefaultViewGpuContextPlatform();

  @override
  Object createElement(String tagName) => DOM.DomElement(tagName);

  @override
  Object createFastDomNode(Object domNode) =>
      fastDomNode.createFastDomNode(domNode as dynamic);

  @override
  Object getActiveWindow() => DOM.getActiveWindow();

  @override
  num getDevicePixelRatio(Object window) =>
      (window as dynamic).devicePixelRatio as num;

  @override
  IDisposable addDisposableListener(
    Object window,
    String type,
    void Function() handler,
  ) =>
      DOM.addDisposableListener(window as dynamic, type, (_) => handler());

  @override
  IDisposable runAndSubscribe(Object event, void Function(dynamic e) handler) =>
      eventRunAndSubscribe(event as Event<dynamic>, handler);

  @override
  IDisposable runOnChange(
    ViewGpuContextObservable observable,
    void Function(dynamic value) handler,
  ) =>
      observable.onChange(handler);

  @override
  ViewGpuContextObservable observableValue(Object owner, Object initial) =>
      ViewGpuContextObservable(initial);

  @override
  void observableSet(ViewGpuContextObservable observable, dynamic value,
          [dynamic transaction]) =>
      observable.set(value, transaction);

  @override
  dynamic observableGet(ViewGpuContextObservable observable) => observable.get();

  @override
  String localize(String key, String message) => message;

  @override
  Future<dynamic> requestDevice(void Function(String message) fallback) =>
      GPULifecycle.requestDevice(fallback);

  @override
  dynamic getWebgpuContext(Object domNode) =>
      (domNode as dynamic).getContext('webgpu') as Object;

  @override
  IDisposable observeDevicePixelDimensions(
    Object element,
    gpuUtils.GpuDomBridge bridge,
    void Function(num width, num height) callback,
  ) =>
      gpuUtils.observeDevicePixelDimensions(element, bridge, callback);

  @override
  gpuUtils.GpuDomBridge createGpuDomBridge() => gpuUtils.GpuDomBridge(
        createResizeObserver: (_) => Object(),
        observe: (Object observer, Object element) {},
        disconnect: (Object observer) {},
      );

  @override
  Object createDecorationCssRuleExtractor() => DecorationCssRuleExtractor();

  @override
  Object createDecorationStyleCache() => DecorationStyleCache();

  @override
  bool affectsConfiguration(Object event, String key) =>
      (event as dynamic).affectsConfiguration(key) as bool;

  @override
  bool isFullWidthCharacter(int charCode) =>
      strings.isFullWidthCharacter(charCode);

  @override
  bool parseCssColor(String value) => ColorFormatCSS.parse(value) != null;

  @override
  List<String> styleKeys(Object style) => style is Map
      ? style.keys.map((Object? key) => '$key').toList()
      : <String>[];

  @override
  Object styleValue(Object style, String name) =>
      style is Map ? (style[name] ?? '') : '';

  @override
  Object cssPropertyValue(Object style, String name) {
    if (style is Map) return style[name] ?? '';
    return (style as dynamic).getPropertyValue(name) as Object;
  }
}

/// 1:1: `export class ViewGpuContext extends Disposable`.
class ViewGpuContext extends Disposable {
  /// 1:1: `readonly maxGpuCols = 2000`.
  final int maxGpuCols = 2000;

  late final Object canvas;
  late final Object ctx;

  /// 1:1: `static device: Promise<GPUDevice>`.
  static Future<dynamic>? device;

  /// 1:1: `static deviceSync: GPUDevice | undefined`.
  static dynamic deviceSync;

  late final Object rectangleRenderer;

  static Object? _decorationCssRuleExtractor;
  static Object? _decorationStyleCache;
  static Object? _atlas;

  /// Replay-only: resets module-level statics between cases.
  static void resetStaticsForReplay() {
    device = null;
    deviceSync = null;
    _atlas = null;
    _decorationCssRuleExtractor = null;
    _decorationStyleCache = null;
  }

  /// 1:1: `static get decorationCssRuleExtractor()`.
  static Object get decorationCssRuleExtractor =>
      _decorationCssRuleExtractor ??=
          _currentPlatform().createDecorationCssRuleExtractor();

  /// 1:1: `static get decorationStyleCache()`.
  static Object get decorationStyleCache =>
      _decorationStyleCache ??= _currentPlatform().createDecorationStyleCache();

  /// 1:1: `static get atlas()`.
  static Object get atlas {
    final Object? atlas = _atlas;
    if (atlas == null) {
      throw BugIndicatingError(
        'Cannot call ViewGpuContext.textureAtlas before device is resolved',
      );
    }
    return atlas;
  }

  /// 1:1: `get atlas()`.
  /// Dart cannot declare a static and an instance getter with the same name;
  /// this is the 1:1 counterpart of the TS instance `get atlas()`.
  Object get atlasInstance => ViewGpuContext.atlas;

  late final ViewGpuContextObservable canvasDevicePixelDimensions;
  late final ViewGpuContextObservable devicePixelRatio;
  late final ViewGpuContextObservable contentLeft;

  final DisposableStore _store = DisposableStore();
  final ViewGpuContextPlatform _platform;
  final dynamic _context;
  final dynamic _instantiationService;
  final dynamic _notificationService;
  final dynamic configurationService;
  final dynamic _themeService;

  ViewGpuContext(
    this._context,
    this._instantiationService,
    this._notificationService,
    this.configurationService,
    this._themeService, [
    ViewGpuContextPlatform? platform,
  ]) : _platform = platform ?? _currentPlatform() {
    // TS field initializers run before the constructor body.
    canvas = _platform.createFastDomNode(_platform.createElement('canvas'));
    (canvas as dynamic).setClassName('editorCanvas');

    // Adjust the canvas size to avoid drawing under the scroll bar
    _register(_platform.runAndSubscribe(
      configurationService.onDidChangeConfiguration as Object,
      (dynamic e) {
        if (e == null ||
            _platform.affectsConfiguration(
                e as Object, 'editor.scrollbar.verticalScrollbarSize')) {
          final dynamic editorOptions = configurationService.getValue('editor');
          final dynamic scrollbar = editorOptions == null ? null : editorOptions.scrollbar;
          final dynamic size =
              scrollbar == null ? null : scrollbar.verticalScrollbarSize;
          final Object verticalScrollbarSize = size ?? 14;
          (canvas as dynamic).domNode.style['boxSizing'] = 'border-box';
          (canvas as dynamic).domNode.style['paddingRight'] =
              '${verticalScrollbarSize}px';
        }
      },
    ));

    ctx = _platform.getWebgpuContext((canvas as dynamic).domNode as Object);
    gpuUtils.ensureNonNullable(ctx);

    // Request the GPU device, we only want to do this a single time per window.
    if (ViewGpuContext.device == null) {
      ViewGpuContext.device = _platform.requestDevice((String message) {
        final List<Object?> choices = <Object?>[
          <String, Object?>{
            'label':
                _platform.localize('editor.dom.render', 'Use DOM-based rendering'),
            'run': () => configurationService.updateValue(
                'editor.experimentalGpuAcceleration', 'off'),
          },
        ];
        _notificationService.prompt(2, message, choices);
      }).then((dynamic ref) {
        ViewGpuContext.deviceSync = ref.object;
        if (_atlas == null) {
          _atlas = _instantiationService.createInstance(
            TextureAtlas,
            <Object?>[
              (ref.object as dynamic).limits.maxTextureDimension2D,
              null,
              ViewGpuContext.decorationStyleCache,
            ],
          );
        }
        return ref.object;
      });
    }

    final ViewGpuContextObservable dprObs = _platform.observableValue(
        this, _platform.getDevicePixelRatio(_platform.getActiveWindow()));
    _register(_platform.addDisposableListener(_platform.getActiveWindow(),
        'resize', () {
      _platform.observableSet(dprObs,
          _platform.getDevicePixelRatio(_platform.getActiveWindow()), null);
    }));
    devicePixelRatio = dprObs;
    _register(_platform.runOnChange(devicePixelRatio, (dynamic _) {
      if (_atlas != null) {
        (_atlas as dynamic).clear();
      }
    }));

    // Clear decoration CSS caches when theme changes as CSS variables may have
    // different values.
    _register(_themeService
        .onDidColorThemeChange(() {
      (ViewGpuContext.decorationCssRuleExtractor as dynamic).clear();
      if (_atlas != null) {
        (_atlas as dynamic).clear();
      }
    }) as IDisposable);

    final ViewGpuContextObservable canvasDevicePixelDimensionsObs =
        _platform.observableValue(this, <String, Object?>{
      'width': (canvas as dynamic).domNode.width,
      'height': (canvas as dynamic).domNode.height,
    });
    _register(_platform.observeDevicePixelDimensions(
      (canvas as dynamic).domNode as Object,
      _platform.createGpuDomBridge(),
      (num width, num height) {
        (canvas as dynamic).domNode.width = width;
        (canvas as dynamic).domNode.height = height;
        _platform.observableSet(canvasDevicePixelDimensionsObs,
            <String, Object?>{'width': width, 'height': height}, null);
      },
    ));
    canvasDevicePixelDimensions = canvasDevicePixelDimensionsObs;

    final ViewGpuContextObservable contentLeftObs =
        _platform.observableValue(this, 0);
    _register(configurationService.onDidChangeConfiguration((dynamic e) {
      _platform.observableSet(
        contentLeftObs,
        (_context.configuration.options.get(EditorOption.layoutInfo) as dynamic)
            .contentLeft,
        null,
      );
    }) as IDisposable);
    contentLeft = contentLeftObs;

    rectangleRenderer = _register(_instantiationService.createInstance(
      RectangleRenderer,
      <Object?>[
        _context,
        contentLeft,
        devicePixelRatio,
        (canvas as dynamic).domNode,
        ctx,
        ViewGpuContext.device,
      ],
    ) as Object);
  }

  T _register<T extends Object>(T disposable) {
    _store.add(disposable as IDisposable);
    return disposable;
  }

  @override
  void dispose() {
    _store.dispose();
    super.dispose();
  }

  /// 1:1: `public canRender(...)`.
  bool canRender(Object options, Object viewportData, int lineNumber) {
    final dynamic data =
        (viewportData as dynamic).getViewLineRenderingData(lineNumber);

    // Check if the line has simple attributes that aren't supported
    if (data.containsRTL == true ||
        (data.maxColumn as num) > maxGpuCols ||
        _requiresDomFullwidthCharacterRendering(options, data.content as String)) {
      return false;
    }

    // Check if all inline decorations are supported
    if ((data.inlineDecorations as List).isNotEmpty) {
      bool supported = true;
      for (final dynamic decoration in data.inlineDecorations as List) {
        if ((decoration.type as num) != 0) {
          supported = false;
          break;
        }
        final List<dynamic> styleRules =
            (ViewGpuContext.decorationCssRuleExtractor as dynamic)
                    .getStyleRules((canvas as dynamic).domNode,
                        decoration.inlineClassName)
                as List<dynamic>;
        supported = supported &&
            styleRules.every((dynamic rule) {
              // Pseudo classes aren't supported currently
              if ((rule.selectorText as String).contains(':')) {
                return false;
              }
              final Object style = rule.style as Object;
              for (final String r in _platform.styleKeys(style)) {
                if (!_supportsCssRule(r, style)) {
                  return false;
                }
              }
              return true;
            });
        if (!supported) {
          break;
        }
      }
      return supported;
    }

    return true;
  }

  /// 1:1: `public canRenderDetailed(...)`.
  List<String> canRenderDetailed(
      Object options, Object viewportData, int lineNumber) {
    final dynamic data =
        (viewportData as dynamic).getViewLineRenderingData(lineNumber);
    final List<String> reasons = <String>[];
    if (data.containsRTL == true) {
      reasons.add('containsRTL');
    }
    if ((data.maxColumn as num) > maxGpuCols) {
      reasons.add('maxColumn > maxGpuCols');
    }
    if (_requiresDomFullwidthCharacterRendering(options, data.content as String)) {
      reasons.add('useTwoCellFullwidthCharacters');
    }
    if ((data.inlineDecorations as List).isNotEmpty) {
      bool supported = true;
      final List<String> problemTypes = <String>[];
      final List<String> problemSelectors = <String>[];
      final List<String> problemRules = <String>[];
      for (final dynamic decoration in data.inlineDecorations as List) {
        if ((decoration.type as num) != 0) {
          problemTypes.add('${decoration.type}');
          supported = false;
          continue;
        }
        final List<dynamic> styleRules =
            (ViewGpuContext.decorationCssRuleExtractor as dynamic)
                    .getStyleRules((canvas as dynamic).domNode,
                        decoration.inlineClassName)
                as List<dynamic>;
        supported = supported &&
            styleRules.every((dynamic rule) {
              // Pseudo classes aren't supported currently
              if ((rule.selectorText as String).contains(':')) {
                problemSelectors.add(rule.selectorText as String);
                return false;
              }
              final Object style = rule.style as Object;
              for (final String r in _platform.styleKeys(style)) {
                if (!_supportsCssRule(r, style)) {
                  problemRules.add('$r: ${_platform.styleValue(style, r)}');
                  return false;
                }
              }
              return true;
            });
        if (!supported) {
          continue;
        }
      }
      if (problemTypes.isNotEmpty) {
        reasons.add('inlineDecorations with unsupported types (' +
            problemTypes.map((String e) => '`$e`').join(', ') +
            ')');
      }
      if (problemRules.isNotEmpty) {
        reasons.add('inlineDecorations with unsupported CSS rules (' +
            problemRules.map((String e) => '`$e`').join(', ') +
            ')');
      }
      if (problemSelectors.isNotEmpty) {
        reasons.add('inlineDecorations with unsupported CSS selectors (' +
            problemSelectors.map((String e) => '`$e`').join(', ') +
            ')');
      }
    }
    return reasons;
  }
}

/// 1:1: `function requiresDomFullwidthCharacterRendering(...)`.
bool _requiresDomFullwidthCharacterRendering(Object options, String content) {
  final dynamic opts = options;
  if (opts.useTwoCellFullwidthCharacters != true) {
    return false;
  }
  final int limit = opts.stopRenderingLineAfter == -1
      ? content.length
      : min(opts.stopRenderingLineAfter as int, content.length);
  for (int offset = 0; offset < limit; offset++) {
    if (_currentPlatform().isFullWidthCharacter(content.codeUnitAt(offset))) {
      return true;
    }
  }
  return false;
}

/// 1:1: `const gpuSupportedDecorationCssRules`.
const List<String> gpuSupportedDecorationCssRules = <String>[
  'color',
  'font-weight',
  'opacity',
  'text-decoration',
  'text-decoration-color',
  'text-decoration-line',
  'text-decoration-style',
  'text-decoration-thickness',
];

/// 1:1: `function supportsCssRule(rule, style)`.
bool _supportsCssRule(String rule, Object style) {
  if (!gpuSupportedDecorationCssRules.contains(rule)) {
    return false;
  }
  // Check for values that aren't supported
  switch (rule) {
    case 'text-decoration':
    case 'text-decoration-line':
      return _currentPlatform().cssPropertyValue(style, rule) == 'line-through';
    case 'text-decoration-color':
      final String value = _currentPlatform().cssPropertyValue(style, rule) as String;
      // Support var(--something, initial/inherit) which falls back to currentcolor
      if (RegExp(r'^var\(--[^,]+,\s*(?:initial|inherit)\)$').hasMatch(value)) {
        return true;
      }
      // Support parsed color values
      return _currentPlatform().parseCssColor(value);
    case 'text-decoration-style':
      return _currentPlatform().cssPropertyValue(style, rule) == 'initial';
    case 'text-decoration-thickness':
      final String value = _currentPlatform().cssPropertyValue(style, rule) as String;
      return value == 'initial' || RegExp(r'^\d+(\.\d+)?px$').hasMatch(value);
    default:
      return true;
  }
}
