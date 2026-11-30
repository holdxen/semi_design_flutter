// ---------------------------------------------------------------------------
// Port of vscode/src/vs/platform/quickinput/browser/quickInput.ts @bfbf12b
// (1397 lines) — **the `QuickInput` abstract base class only** (lines 153-522).
// `QuickPick`, `InputBox`, `QuickWidget` and `QuickInputHoverDelegate` need the
// unported list/toolbar/progressbar widgets and stay pending.
//
// Adaptations (no algorithm/control-flow change):
//   * Everything DOM-shaped goes through the [QuickInputUI] host interface, so
//     the base's state machine is headless-testable. `dom.reset`,
//     `renderQuickInputDescription` and the inline style writes are host
//     methods / `Object`-shaped carriers.
//   * `isIOS` comes from `base/common/platform.dart`.
//   * `observableValue('visible', false)` is the real observable port.
//   * `QuickInputHideReason` / `QuickInputButtonLocation` / `Severity` are the
//     ported int constants.
// ---------------------------------------------------------------------------

import '../../../base/common/async.dart' show TimeoutTimer;
import '../../../base/common/event.dart' show Emitter, Event;
import '../../../base/common/lifecycle.dart'
    show Disposable, DisposableStore, IDisposable;
import '../../../base/common/observable.dart'
    show ISettableObservable, observableValue;
import '../../../base/common/platform.dart' show isIOS;
import '../../../base/common/severity.dart' show Severity;
import '../common/quick_input.dart'
    show
        IQuickInputButton,
        IQuickInputHideEvent,
        QuickInputButtonLocation,
        QuickInputHideReason;
import './quick_input_utils.dart'
    show
        QuickInputActions,
        quickInputButtonToAction,
        quickInputButtonsToActionArrays;

/// 1:1: `QuickInputUI` (only the members the base class reads/writes).
abstract class QuickInputUI {
  Object get containerDomNode;
  Object get title;
  Object get titleBar;
  Object get description1;
  Object get description2;
  Object get widget;
  Object get message;
  Object get countContainer;
  Object get count;
  Object get inputBox;
  Object get progressBar;
  Object get leftActionBar;
  Object get rightActionBar;
  Object get inlineActionBar;
  Object get checkAll;
  Object get list;
  Object get tree;

  Event<void> get onDidAccept;
  Event<void> get onDidCustom;
  Event<IQuickInputButton> get onDidTriggerButton;

  bool get ignoreFocusOut;
  set ignoreFocusOut(bool value);

  /// `Writeable<IKeyMods>` — an opaque carrier.
  Object get keyMods;

  void show(Object controller);
  void setVisibilities(Map<String, bool?> visibilities);
  void setEnabled(bool enabled);
  void setContextKey(String? contextKey);
  void linkOpenerDelegate(String content);
  void hide();
}

/// 1:1: `Visibilities` (`{ title?, description?, ... }`).
typedef Visibilities = Map<String, bool?>;

/// 1:1: `export abstract class QuickInput extends Disposable implements
/// IQuickInput`.
abstract class QuickInput extends Disposable {
  /// 1:1: `protected static readonly noPromptMessage`.
  static const String noPromptMessage =
      "Press 'Enter' to confirm your input or 'Escape' to cancel";

  QuickInput(this.ui) : super() {
    _onDidTriggerButtonEmitter = register(Emitter<IQuickInputButton>());
    _onDidHideEmitter = register(Emitter<IQuickInputHideEvent>());
    _onWillHideEmitter = register(Emitter<IQuickInputHideEvent>());
    _onDisposeEmitter = register(Emitter<void>());
    visibleDisposables = register(DisposableStore());
    _visible = observableValue<bool, void>('visible', false);
    onDidTriggerButton = _onDidTriggerButtonEmitter.event;
    onDidHide = _onDidHideEmitter.event;
    onWillHide = _onWillHideEmitter.event;
    onDispose = _onDisposeEmitter.event;
  }

  final QuickInputUI ui;

  late final Emitter<IQuickInputButton> _onDidTriggerButtonEmitter;
  late final Emitter<IQuickInputHideEvent> _onDidHideEmitter;
  late final Emitter<IQuickInputHideEvent> _onWillHideEmitter;
  late final Emitter<void> _onDisposeEmitter;

  late final ISettableObservable<bool, void> _visible;

  /// Subclass view of `_visible` (TS `protected`; Dart cross-library access
  /// needs a public path).
  ISettableObservable<bool, void> get visibleObservable => _visible;

  /// 1:1: `this._register(...)` for subclasses.
  T registerForSubclass<T extends IDisposable>(T o) => register(o);

  late final DisposableStore visibleDisposables;

  String? _title;
  String? _description;
  int? _steps;
  int? _totalSteps;
  bool _enabled = true;
  String? _contextKey;
  bool _busy = false;
  bool _ignoreFocusOut = false;
  List<IQuickInputButton> _leftButtons = <IQuickInputButton>[];
  List<IQuickInputButton> _rightButtons = <IQuickInputButton>[];
  List<IQuickInputButton> _inlineButtons = <IQuickInputButton>[];
  List<IQuickInputButton> _inputButtons = <IQuickInputButton>[];
  bool buttonsUpdated = false;

  /// 1:1: `protected noValidationMessage`.
  String? noValidationMessage = QuickInput.noPromptMessage;

  String? _validationMessage;
  String? _lastValidationMessage;
  int _severity = Severity.Ignore;
  int? _lastSeverity;

  TimeoutTimer? busyDelay;

  /// 1:1: `abstract type: QuickInputType` (a string enum in the port).
  String get type;

  /// 1:1: `protected get visible()`.
  bool get visible => _visible.get();

  String? get title => _title;
  set title(String? title) {
    _title = title;
    update();
  }

  String? get description => _description;
  set description(String? description) {
    _description = description;
    update();
  }

  int? get step => _steps;
  set step(int? step) {
    _steps = step;
    update();
  }

  int? get totalSteps => _totalSteps;
  set totalSteps(int? totalSteps) {
    _totalSteps = totalSteps;
    update();
  }

  bool get enabled => _enabled;
  set enabled(bool enabled) {
    _enabled = enabled;
    update();
  }

  String? get contextKey => _contextKey;
  set contextKey(String? contextKey) {
    _contextKey = contextKey;
    update();
  }

  bool get busy => _busy;
  set busy(bool busy) {
    _busy = busy;
    update();
  }

  bool get ignoreFocusOut => _ignoreFocusOut;
  set ignoreFocusOut(bool ignoreFocusOut) {
    final bool shouldUpdate = _ignoreFocusOut != ignoreFocusOut && !isIOS;
    _ignoreFocusOut = ignoreFocusOut && !isIOS;
    if (shouldUpdate) {
      update();
    }
  }

  /// 1:1: `protected get titleButtons()`.
  List<Object> get titleButtons => _leftButtons.isEmpty
      ? _rightButtons
      : <Object>[..._leftButtons, _rightButtons];

  /// 1:1: `get buttons()`.
  List<IQuickInputButton> get buttons => <IQuickInputButton>[
        ..._leftButtons,
        ..._rightButtons,
        ..._inlineButtons,
        ..._inputButtons,
      ];

  set buttons(List<IQuickInputButton> buttons) {
    final List<IQuickInputButton> leftButtons = <IQuickInputButton>[];
    final List<IQuickInputButton> rightButtons = <IQuickInputButton>[];
    final List<IQuickInputButton> inlineButtons = <IQuickInputButton>[];
    final List<IQuickInputButton> inputButtons = <IQuickInputButton>[];

    for (final IQuickInputButton button in buttons) {
      if (identical(button, backButton)) {
        leftButtons.add(button);
      } else {
        switch (button.location) {
          case QuickInputButtonLocation.Inline:
            inlineButtons.add(button);
            break;
          case QuickInputButtonLocation.Input:
            inputButtons.add(button);
            break;
          default:
            rightButtons.add(button);
            break;
        }
      }
    }

    _leftButtons = leftButtons;
    _rightButtons = rightButtons;
    _inlineButtons = inlineButtons;
    _inputButtons = inputButtons;
    buttonsUpdated = true;
    update();
  }

  /// Internal accessors used by subclasses (Dart cannot reach `_`-fields from
  /// another library).
  List<IQuickInputButton> get leftButtonsForSubclass => _leftButtons;
  List<IQuickInputButton> get rightButtonsForSubclass => _rightButtons;
  List<IQuickInputButton> get inlineButtonsForSubclass => _inlineButtons;
  List<IQuickInputButton> get inputButtonsForSubclass => _inputButtons;

  String? get validationMessage => _validationMessage;
  set validationMessage(String? validationMessage) {
    _validationMessage = validationMessage;
    update();
  }

  int get severity => _severity;
  set severity(int severity) {
    _severity = severity;
    update();
  }

  /// 1:1: `readonly onDidTriggerButton`.
  late final Event<IQuickInputButton> onDidTriggerButton;

  /// 1:1: `readonly onDidHide`.
  late final Event<IQuickInputHideEvent> onDidHide;

  /// 1:1: `readonly onWillHide`.
  late final Event<IQuickInputHideEvent> onWillHide;

  /// 1:1: `readonly onDispose`.
  late final Event<void> onDispose;

  /// 1:1: `show()`.
  void show() {
    if (visible) {
      return;
    }
    visibleDisposables.add(ui.onDidTriggerButton((IQuickInputButton button) {
      if (buttons.indexOf(button) != -1) {
        _onDidTriggerButtonEmitter.fire(button);
      }
    }));
    ui.show(this);

    // update properties in the controller that get reset in the ui.show() call
    _visible.set(true, null, null);
    // This ensures the message/prompt gets rendered
    _lastValidationMessage = null;
    // This ensures the input box has the right severity applied
    _lastSeverity = null;
    if (buttons.isNotEmpty) {
      // if there are buttons, the ui.show() clears them out of the UI so we
      // should rerender them.
      buttonsUpdated = true;
    }

    update();
  }

  /// 1:1: `hide()`.
  void hide() {
    if (!visible) {
      return;
    }
    ui.hide();
  }

  /// 1:1: `didHide(reason = QuickInputHideReason.Other)`.
  void didHide([int reason = QuickInputHideReason.Other]) {
    _visible.set(false, null, null);
    visibleDisposables.clear();
    _onDidHideEmitter.fire(IQuickInputHideEvent(reason: reason));
  }

  /// 1:1: `willHide(reason = QuickInputHideReason.Other)`.
  void willHide([int reason = QuickInputHideReason.Other]) {
    _onWillHideEmitter.fire(IQuickInputHideEvent(reason: reason));
  }

  /// 1:1: `protected update()`.
  void update() {
    if (!visible) {
      return;
    }
    final String title = getTitle();
    if (title.isNotEmpty && _uiText(ui.title) != title) {
      _setUiText(ui.title, title);
    } else if (title.isEmpty && _uiHtml(ui.title) != '&nbsp;') {
      _setUiText(ui.title, '\u00a0');
    }
    final String description = getDescription();
    if (_uiText(ui.description1) != description) {
      _setUiText(ui.description1, description);
    }
    if (_uiText(ui.description2) != description) {
      _setUiText(ui.description2, description);
    }
    if (busy && busyDelay == null) {
      busyDelay = TimeoutTimer();
      busyDelay!.setIfNotSet(() {
        if (visible) {
          (ui.progressBar as dynamic).infinite();
          _setAttribute(
              (ui.progressBar as dynamic).getContainer(), 'aria-hidden', null);
        }
      }, 800);
    }
    if (!busy && busyDelay != null) {
      (ui.progressBar as dynamic).stop();
      _setAttribute(
          (ui.progressBar as dynamic).getContainer(), 'aria-hidden', 'true');
      busyDelay!.cancel();
      busyDelay = null;
    }
    if (buttonsUpdated) {
      buttonsUpdated = false;
      final QuickInputActions leftActions = quickInputButtonsToActionArrays(
          _leftButtons,
          'left-button',
          (IQuickInputButton button) => _onDidTriggerButtonEmitter.fire(button));
      (ui.leftActionBar as dynamic)
          .setActions(leftActions.primary, leftActions.secondary);
      final QuickInputActions rightActions = quickInputButtonsToActionArrays(
          _rightButtons,
          'right-button',
          (IQuickInputButton button) => _onDidTriggerButtonEmitter.fire(button));
      (ui.rightActionBar as dynamic)
          .setActions(rightActions.primary, rightActions.secondary);
      final QuickInputActions inlineActions = quickInputButtonsToActionArrays(
          _inlineButtons,
          'inline-button',
          (IQuickInputButton button) => _onDidTriggerButtonEmitter.fire(button));
      (ui.inlineActionBar as dynamic)
          .setActions(inlineActions.primary, inlineActions.secondary);
      // Adjust count badge position based on input buttons (each button/toggle
      // is ~22px wide)
      final int inputButtonOffset = _inputButtons.length * 22;
      _setStyle(
          ui.countContainer,
          'right',
          inputButtonOffset > 0 ? '${4 + inputButtonOffset}px' : '4px');
      (ui.inputBox as dynamic).actions = <Object>[
        for (int index = 0; index < _inputButtons.length; index++)
          quickInputButtonToAction(
            _inputButtons[index],
            'id-$index',
            () async => _onDidTriggerButtonEmitter.fire(_inputButtons[index]),
          ),
      ];
    }
    ui.ignoreFocusOut = ignoreFocusOut;
    ui.setEnabled(enabled);
    ui.setContextKey(contextKey);

    final String validationMessage =
        this.validationMessage ?? noValidationMessage!;
    if (_lastValidationMessage != validationMessage) {
      _lastValidationMessage = validationMessage;
      (ui as dynamic).resetMessage();
      if (validationMessage.isNotEmpty) {
        (ui as dynamic).renderQuickInputDescription(
          validationMessage,
          ui.message,
          <String, Object?>{
            'callback': (String content) => ui.linkOpenerDelegate(content),
            'disposables': visibleDisposables,
          },
        );
      }
    }
    if (_lastSeverity != severity) {
      _lastSeverity = severity;
      showMessageDecoration(severity);
    }
  }

  String getTitle() {
    if ((title ?? '').isNotEmpty && step != null) {
      return '$title (${getSteps()})';
    }
    if ((title ?? '').isNotEmpty) {
      return title!;
    }
    if (step != null) {
      return getSteps();
    }
    return '';
  }

  String getDescription() => description ?? '';

  String getSteps() {
    if (step != null && totalSteps != null) {
      return '$step/$totalSteps';
    }
    if (step != null) {
      return '$step';
    }
    return '';
  }

  /// 1:1: `protected showMessageDecoration(severity)`.
  void showMessageDecoration(int severity) {
    (ui.inputBox as dynamic).showDecoration(severity);
    if (severity != Severity.Ignore) {
      final dynamic styles =
          (ui.inputBox as dynamic).stylesForType(severity);
      _setStyle(ui.message, 'color',
          styles.foreground != null ? '${styles.foreground}' : '');
      _setStyle(ui.message, 'backgroundColor',
          styles.background != null ? '${styles.background}' : '');
      _setStyle(ui.message, 'border',
          styles.border != null ? '1px solid ${styles.border}' : '');
      _setStyle(ui.message, 'marginBottom', '-2px');
    } else {
      _setStyle(ui.message, 'color', '');
      _setStyle(ui.message, 'backgroundColor', '');
      _setStyle(ui.message, 'border', '');
      _setStyle(ui.message, 'marginBottom', '');
    }
  }

  @override
  void dispose() {
    hide();
    _onDisposeEmitter.fire(null);

    super.dispose();
  }
}

/// 1:1: `backButton` (identified by reference in `buttons=`).
final IQuickInputButton backButton = IQuickInputButton(
  iconPath: null,
  tooltip: 'Back',
);

String _uiText(Object node) =>
    ((node as dynamic).textContent as String?) ?? '';

String _uiHtml(Object node) => ((node as dynamic).innerHTML as String?) ?? '';

void _setUiText(Object node, String value) {
  (node as dynamic).textContent = value;
}

void _setAttribute(Object node, String name, String? value) {
  if (value == null) {
    (node as dynamic).removeAttribute(name);
  } else {
    (node as dynamic).setAttribute(name, value);
  }
}

void _setStyle(Object node, String property, String value) {
  final dynamic style = (node as dynamic).style;
  switch (property) {
    case 'color':
      style.color = value;
    case 'backgroundColor':
      style.backgroundColor = value;
    case 'border':
      style.border = value;
    case 'marginBottom':
      style.marginBottom = value;
    case 'right':
      style.right = value;
  }
}
