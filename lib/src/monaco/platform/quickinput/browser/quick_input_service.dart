// Port of vscode/src/vs/platform/quickinput/browser/quickInputService.ts @bfbf12b (268 lines). Translated 1:1. Do not refactor.
// Adaptations:
//   - `HTMLElement`, the QuickInputController/QuickAccessController instances and
//     all injected services (instantiation/contextKey/layout/configuration/
//     opener/theme) are carried as `dynamic` so replay tests can drive them
//     without a browser or a DI container.
//   - Browser/service calls (`createInstance`, `getWindow`, `RawContextKey.bindTo`,
//     `asCssVariable`, `getListStyles`, the theme-service subscription) are
//     injectable hooks; defaults use the existing 1:1 Dart modules.
//   - Dart forbids top-level executable statements; the TS side-effect imports
//     have no Dart equivalent, so nothing is registered at import time.
//   - TS private/protected members are public here where the replay test needs
//     to observe them; the behaviour is unchanged.

import '../../../base/common/cancellation.dart' show CancellationToken;
import '../../../base/common/event.dart' show Emitter, Event;
import '../../../base/common/lifecycle.dart' show Disposable, IDisposable;
import '../../../base/common/observable.dart'
    show
        IObservable,
        IReaderWithStore,
        ISettableObservable,
        autorun,
        observableValue;
import '../../theme/browser/default_styles.dart'
    show
        defaultButtonStyles,
        defaultCountBadgeStyles,
        defaultInputBoxStyles,
        defaultKeybindingLabelStyles,
        defaultProgressBarStyles,
        defaultToggleStyles,
        getListStyles;
import '../../theme/common/color_registry.dart'
    show
        activeContrastBorder,
        asCssVariable,
        pickerGroupBorder,
        pickerGroupForeground,
        quickInputBackground,
        quickInputForeground,
        quickInputListFocusBackground,
        quickInputListFocusForeground,
        quickInputListFocusIconForeground,
        quickInputTitleBackground,
        widgetBorder,
        widgetShadow;
import '../common/quick_input.dart' show QuickInputAlignment;

/// 1:1: constructor identity passed to `instantiationService.createInstance`.
class QuickInputServiceCtor {
  const QuickInputServiceCtor(this.name);

  final String name;
}

const QuickInputServiceCtor quickInputControllerCtor =
    QuickInputServiceCtor('QuickInputController');
const QuickInputServiceCtor quickAccessControllerCtor =
    QuickInputServiceCtor('QuickAccessController');
const QuickInputServiceCtor quickInputHoverDelegateCtor =
    QuickInputServiceCtor('QuickInputHoverDelegate');

/// 1:1: `autorun(fn)`; injectable so replay can record observable reads.
IDisposable Function(void Function(IReaderWithStore reader) fn)
    quickInputServiceAutorun = autorun;

/// Observes `_register` calls (replay records the registration order).
T Function<T extends IDisposable>(T disposable)
    quickInputServiceTrackRegistration =
    <T extends IDisposable>(T disposable) => disposable;

/// 1:1: `instantiationService.createInstance(ctor, args)`.
Object Function(Object ctor, [List<Object?> args])
    quickInputServiceCreateInstance = (Object ctor, [List<Object?> args = const <Object?>[]]) {
  throw UnimplementedError('QuickInputService.createInstance hook is not installed');
};

/// 1:1: `getWindow(node)`.
Object? Function(Object? node) quickInputServiceGetWindow =
    (Object? node) => null;

/// 1:1: `new RawContextKey<boolean>(id, false).bindTo(contextKeyService)`.
Object Function(String id, bool defaultValue, dynamic contextKeyService)
    quickInputServiceBindContextKey =
    (String id, bool defaultValue, dynamic contextKeyService) {
  throw UnimplementedError('QuickInputService.bindContextKey hook is not installed');
};

/// 1:1: `themeService.getColorTheme()`.
Object Function(dynamic themeService) quickInputServiceGetColorTheme =
    (dynamic themeService) => themeService.getColorTheme() as Object;

/// 1:1: `themeService.onDidColorThemeChange(listener)` (Themable's registration).
IDisposable Function(dynamic themeService, void Function(dynamic theme) listener)
    quickInputServiceOnDidColorThemeChange =
    (dynamic themeService, void Function(dynamic theme) listener) =>
        themeService.onDidColorThemeChange(listener) as IDisposable;

/// 1:1: `asCssVariable(color)`.
String Function(String color) quickInputServiceAsCssVariable = asCssVariable;

/// 1:1: style constants from `theme/browser/defaultStyles.ts`.
Map<String, Object?> quickInputServiceDefaultButtonStyles = defaultButtonStyles;
Map<String, Object?> quickInputServiceDefaultCountBadgeStyles =
    defaultCountBadgeStyles;
Map<String, Object?> quickInputServiceDefaultInputBoxStyles =
    defaultInputBoxStyles;
Map<String, Object?> quickInputServiceDefaultKeybindingLabelStyles =
    defaultKeybindingLabelStyles;
Map<String, Object?> quickInputServiceDefaultProgressBarStyles =
    defaultProgressBarStyles;
Map<String, Object?> quickInputServiceDefaultToggleStyles = defaultToggleStyles;
Map<String, Object?> Function(Map<String, Object?> override)
    quickInputServiceGetListStyles = getListStyles;

/// 1:1: `export class QuickInputService extends Themable implements IQuickInputService`.
/// Themable's theme/themeService are carried as `dynamic` because Dart service
/// interfaces declare library-private brands that foreign libraries cannot
/// implement; the superclass behaviour is reproduced inline below.
class QuickInputService extends Disposable {
  T _reg<T extends IDisposable>(T disposable) =>
      register(quickInputServiceTrackRegistration(disposable));

  QuickInputService(
    this.instantiationService,
    this.contextKeyService,
    this.themeService,
    this.layoutService,
    this.configurationService,
    this.openerService,
  ) {
    theme = quickInputServiceGetColorTheme(themeService);
    // 1:1: Themable's super-constructor registration, then the two emitters.
    themeListener = quickInputServiceOnDidColorThemeChange(
      themeService,
      (dynamic t) {
        theme = t;
        updateStyles();
      },
    );
    _onShow = _reg(Emitter<void>());
    _onHide = _reg(Emitter<void>());
  }

  /// 1:1: `declare readonly _serviceBrand: undefined` (type-only in TS).
  Object? get serviceBrand => null;

  final dynamic instantiationService;
  final dynamic contextKeyService;
  final dynamic themeService;
  final dynamic layoutService;
  final dynamic configurationService;
  final dynamic openerService;

  /// 1:1: `Themable.theme`.
  dynamic theme;

  /// 1:1: Themable's theme-change registration (observable for replay).
  late final IDisposable themeListener;

  final ISettableObservable<QuickInputAlignment, Object?> _alignment =
      observableValue<QuickInputAlignment, Object?>('alignment', 'top');

  late final Emitter<void> _onShow;
  late final Emitter<void> _onHide;

  /// 1:1: `readonly alignment: IObservable<QuickInputAlignment> = this._alignment`.
  IObservable<QuickInputAlignment> get alignment => _alignment;

  /// 1:1: `readonly onShow` / `readonly onHide`.
  Event<void> get onShow => _onShow.event;
  Event<void> get onHide => _onHide.event;

  /// 1:1: `get backButton(): IQuickInputButton`.
  dynamic get backButton => controller.backButton;

  dynamic _controller;

  /// 1:1: `private get controller()` — lazy, registered on first access.
  dynamic get controller {
    if (_controller == null) {
      _controller = _reg(createController());
    }
    return _controller;
  }

  /// 1:1: `private get hasController()`.
  bool get hasController => _controller != null;

  /// 1:1: TS private `_controller` / `_quickAccess`, exposed for replay.
  dynamic get quickInputController => _controller;
  bool get hasQuickAccess => _quickAccess != null;

  /// 1:1: `get currentQuickInput()`.
  dynamic get currentQuickInput => controller.currentQuickInput;

  dynamic _quickAccess;

  /// 1:1: `get quickAccess()` — lazy, registered on first access.
  dynamic get quickAccess {
    if (_quickAccess == null) {
      _quickAccess = _reg(quickInputServiceCreateInstance(
        quickAccessControllerCtor,
      ) as IDisposable);
    }
    return _quickAccess;
  }

  /// 1:1: `private readonly contexts = new Map<string, IContextKey<boolean>>()`.
  final Map<String, Object?> contexts = <String, Object?>{};

  /// 1:1: `protected createController(host, options)`.
  dynamic createController([
    dynamic host,
    Map<String, Object?>? options,
  ]) {
    host ??= layoutService;
    final Map<String, Object?> defaultOptions = <String, Object?>{
      'idPrefix': 'quickInput_',
      'container': host.activeContainer,
      'ignoreFocusOut': () => false,
      'backKeybindingLabel': () => null,
      'setContextKey': (String? id) => setContextKey(id),
      'linkOpenerDelegate': (Object content) {
        openerService.open(content, <String, Object?>{
          'allowCommands': true,
          'fromUserGesture': true,
        });
      },
      'returnFocus': () => host.focus(),
      'styles': computeStyles(),
      'hoverDelegate': _reg(quickInputServiceCreateInstance(
        quickInputHoverDelegateCtor,
      ) as IDisposable),
    };

    final Map<String, Object?> merged = Map<String, Object?>.from(defaultOptions);
    if (options != null) {
      merged.addAll(options);
    }

    final dynamic controller = _reg(quickInputServiceCreateInstance(
      quickInputControllerCtor,
      <Object?>[merged],
    ) as IDisposable);

    controller.layout(
      host.activeContainerDimension,
      host.activeContainerOffset.quickPickTop,
    );

    // Layout changes
    _reg(host.onDidLayoutActiveContainer((dynamic dimension) {
      if (quickInputServiceGetWindow(host.activeContainer) ==
          quickInputServiceGetWindow(controller.container)) {
        controller.layout(
          dimension,
          host.activeContainerOffset.quickPickTop,
        );
      }
    }));
    _reg(host.onDidChangeActiveContainer(() {
      if (controller.isVisible()) {
        return;
      }
      controller.layout(
        host.activeContainerDimension,
        host.activeContainerOffset.quickPickTop,
      );
    }));

    // Context keys
    _reg(controller.onShow(() {
      resetContextKeys();
      _onShow.fire(null);
    }));
    _reg(controller.onHide(() {
      resetContextKeys();
      _onHide.fire(null);
    }));

    // Mirror alignment from controller
    _reg(quickInputServiceAutorun((IReaderWithStore reader) {
      _alignment.set(
        controller.alignment.read(reader) as QuickInputAlignment,
        null,
        null,
      );
    }));

    return controller;
  }

  /// 1:1: `private setContextKey(id?)`.
  void setContextKey([String? id]) {
    Object? key;
    if (id != null && id.isNotEmpty) {
      key = contexts[id];
      if (key == null) {
        key = quickInputServiceBindContextKey(id, false, contextKeyService);
        contexts[id] = key;
      }
    }

    if (key != null && (key as dynamic).get() == true) {
      return; // already active context
    }

    resetContextKeys();

    if (key != null) {
      (key as dynamic).set(true);
    }
  }

  /// 1:1: `private resetContextKeys()`.
  void resetContextKeys() {
    contexts.forEach((String id, Object? context) {
      if (context != null && (context as dynamic).get() == true) {
        (context as dynamic).reset();
      }
    });
  }

  /// 1:1: `withQuickInputAnchor<T>(...)`.
  Future<T> withQuickInputAnchor<T>(
    Object? anchor,
    String? anchorPosition,
    Future<T> Function() operation,
  ) async {
    return await controller.withQuickInputAnchor(
          anchor,
          anchorPosition,
          operation,
        ) as T;
  }

  /// 1:1: `pick<T, O>(...)`.
  Future<Object?> pick(
    Object picks, [
    Object? options,
    Object? token,
  ]) =>
      controller.pick(picks, options, token ?? CancellationToken.none)
          as Future<Object?>;

  /// 1:1: `input(options = {}, token = CancellationToken.None)`.
  Future<String?> input([
    Map<String, Object?>? options,
    Object? token,
  ]) =>
      controller.input(options ?? <String, Object?>{},
          token ?? CancellationToken.none) as Future<String?>;

  /// 1:1: `createQuickPick<T>(options = { useSeparators: false })`.
  dynamic createQuickPick([Object? options]) => controller.createQuickPick(
        options ?? <String, Object?>{'useSeparators': false},
      );

  /// 1:1: `createInputBox()`.
  dynamic createInputBox() => controller.createInputBox();

  /// 1:1: `createQuickWidget()`.
  dynamic createQuickWidget() => controller.createQuickWidget();

  /// 1:1: `createQuickTree<T>()`.
  dynamic createQuickTree() => controller.createQuickTree();

  /// 1:1: `focus()`.
  void focus() {
    controller.focus();
  }

  /// 1:1: `toggle()`.
  void toggle() {
    controller.toggle();
  }

  /// 1:1: `navigate(next, quickNavigate?)`.
  void navigate(bool next, [Object? quickNavigate]) {
    controller.navigate(next, quickNavigate);
  }

  /// 1:1: `accept(keyMods?)`.
  Future<void> accept([Object? keyMods]) =>
      controller.accept(keyMods) as Future<void>;

  /// 1:1: `back()`.
  Future<void> back() => controller.back() as Future<void>;

  /// 1:1: `cancel(reason?)`.
  Future<void> cancel([int? reason]) =>
      controller.cancel(reason) as Future<void>;

  /// 1:1: `setAlignment(alignment)`.
  void setAlignment(Object alignment) {
    controller.setAlignment(alignment);
  }

  /// 1:1: `toggleHover()`.
  void toggleHover() {
    if (hasController) {
      controller.toggleHover();
    }
  }

  /// 1:1: `override updateStyles()`.
  void updateStyles() {
    if (hasController) {
      controller.applyStyles(computeStyles());
    }
  }

  /// 1:1: `private computeStyles(): IQuickInputStyles`.
  Map<String, Object?> computeStyles() => <String, Object?>{
        'widget': <String, Object?>{
          'quickInputBackground': quickInputServiceAsCssVariable(quickInputBackground),
          'quickInputForeground': quickInputServiceAsCssVariable(quickInputForeground),
          'quickInputTitleBackground':
              quickInputServiceAsCssVariable(quickInputTitleBackground),
          'widgetBorder': quickInputServiceAsCssVariable(widgetBorder),
          'widgetShadow': quickInputServiceAsCssVariable(widgetShadow),
        },
        'inputBox': quickInputServiceDefaultInputBoxStyles,
        'toggle': quickInputServiceDefaultToggleStyles,
        'countBadge': quickInputServiceDefaultCountBadgeStyles,
        'button': quickInputServiceDefaultButtonStyles,
        'progressBar': quickInputServiceDefaultProgressBarStyles,
        'keybindingLabel': quickInputServiceDefaultKeybindingLabelStyles,
        'list': quickInputServiceGetListStyles(<String, Object?>{
          'listBackground': quickInputBackground,
          'listFocusBackground': quickInputListFocusBackground,
          'listFocusForeground': quickInputListFocusForeground,
          'listActiveSelectionBackground': quickInputListFocusBackground,
          'listActiveSelectionForeground': quickInputListFocusForeground,
          'listActiveSelectionIconForeground':
              quickInputListFocusIconForeground,
          'listFocusAndSelectionBackground': quickInputListFocusBackground,
          'listFocusAndSelectionForeground': quickInputListFocusForeground,
          // Look like focused when inactive.
          'listInactiveFocusForeground': quickInputListFocusForeground,
          'listInactiveSelectionIconForeground':
              quickInputListFocusIconForeground,
          'listInactiveFocusBackground': quickInputListFocusBackground,
          'listInactiveSelectionBackground': quickInputListFocusBackground,
          'listInactiveSelectionForeground': quickInputListFocusForeground,
          'listFocusOutline': activeContrastBorder,
          'listInactiveFocusOutline': activeContrastBorder,
          'treeStickyScrollBackground': quickInputBackground,
        }),
        'pickerGroup': <String, Object?>{
          'pickerGroupBorder': quickInputServiceAsCssVariable(pickerGroupBorder),
          'pickerGroupForeground':
              quickInputServiceAsCssVariable(pickerGroupForeground),
        },
      };
}
