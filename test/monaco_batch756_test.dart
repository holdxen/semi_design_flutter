// 1:1 replay of platform/quickinput/browser/quickInputService.ts (268 lines)
// against truth produced by tool/ts2dart/_batch756_truth.cjs (real TS + fake
// DOM / services / controller / quick-access / observable modules).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/cancellation.dart'
    show CancellationToken;
import 'package:semi_design_flutter/src/monaco/base/common/event.dart'
    show Emitter;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/base/common/observable.dart'
    show
        IObservableWithChange,
        IReaderWithStore,
        ISettableObservable,
        autorun,
        observableValue;
import 'package:semi_design_flutter/src/monaco/platform/quickinput/browser/quick_input_service.dart'
    as target;

final Map<String, Object?> _truth = (jsonDecode(
      File('tool/ts2dart/batch756_truth.json').readAsStringSync(),
    ) as Map)
    .cast<String, Object?>();

/// JS numbers and Dart ints/doubles must compare equal.
Object? _norm(Object? value) {
  if (value is num) return value.toDouble();
  if (value is List) return value.map(_norm).toList();
  if (value is Map) {
    return value.map<String, Object?>(
      (Object? key, Object? v) =>
          MapEntry<String, Object?>(key.toString(), _norm(v)),
    );
  }
  return value;
}

Object? _nameOf(Object? o) {
  if (o is Map) return o['name'] ?? o['id'];
  if (o == null) return null;
  try {
    final Object? v = (o as dynamic).name;
    return v is String ? v : null;
  } catch (_) {
    return null;
  }
}

Object? _tokenOf(Object? token) => token is CancellationToken ? 'none' : token;

// ---------------------------------------------------------------------------
// Recorded fakes
// ---------------------------------------------------------------------------

class _State {
  int nextEmitter = 1;
  final List<Object?> registrations = <Object?>[];
  final List<Object?> createInstances = <Object?>[];
  Map<String, Object?>? controllerOptions;
  final List<Object?> layouts = <Object?>[];
  final List<Object?> hostEvents = <Object?>[];
  final List<Object?> hostFocusCalls = <Object?>[];
  final List<Object?> controllerEvents = <Object?>[];
  final List<Object?> calls = <Object?>[];
  final List<Object?> callbacks = <Object?>[];
  final List<Object?> getWindowCalls = <Object?>[];
  final List<Object?> keyBindings = <Object?>[];
  final List<Object?> keyOps = <Object?>[];
  final List<Object?> serviceEvents = <Object?>[];
  final List<Object?> autorunRuns = <Object?>[];
  final List<Object?> cssVariables = <Object?>[];
  final List<Object?> applyStyles = <Object?>[];
  final List<Object?> openerCalls = <Object?>[];
  final List<Object?> themeCalls = <Object?>[];
  final List<void Function(dynamic)> layoutCbs = <void Function(dynamic)>[];
  final List<void Function()> changeCbs = <void Function()>[];
  final List<void Function()> showCbs = <void Function()>[];
  final List<void Function()> hideCbs = <void Function()>[];
  final Map<String, _KeyState> keys = <String, _KeyState>{};
  void Function(dynamic theme)? themeListener;
  bool controllerVisible = false;

  Map<String, Object?> snapshot(
    target.QuickInputService service, [
    Map<String, Object?> extra = const <String, Object?>{},
  ]) {
    final dynamic controller = service.quickInputController;
    final List<String> ids = service.contexts.keys.toList()..sort();
    final Map<String, Object?> state = <String, Object?>{
      'hasController': service.hasController,
      'hasQuickAccess': service.hasQuickAccess,
      'alignment': service.alignment.get(),
      'backButton': controller == null ? null : _nameOf(controller.backButton),
      'currentQuickInput': controller == null
          ? null
          : _nameOf(controller.currentQuickInput),
      'contextKeys': ids
          .map((String id) => <Object?>[id, keys[id]?.value])
          .toList(),
    };
    state.addAll(extra);
    return <String, Object?>{
      'state': state,
      'registrations': registrations,
      'createInstances': createInstances,
      'controllerOptions': controllerOptions,
      'layouts': layouts,
      'hostEvents': hostEvents,
      'hostFocusCalls': hostFocusCalls,
      'controllerEvents': controllerEvents,
      'calls': calls,
      'callbacks': callbacks,
      'getWindowCalls': getWindowCalls,
      'keyBindings': keyBindings,
      'keyOps': keyOps,
      'serviceEvents': serviceEvents,
      'autorunRuns': autorunRuns,
      'cssVariables': cssVariables,
      'applyStyles': applyStyles,
      'openerCalls': openerCalls,
      'themeCalls': themeCalls,
    };
  }
}

class _NamedDisposable implements IDisposable {
  _NamedDisposable(this.kind, [this.name]);

  final String kind;
  final String? name;

  @override
  void dispose() {}
}

class _KeyState {
  _KeyState(this.s, this.key, this.defaultValue) : value = defaultValue;

  final _State s;
  final String key;
  final bool defaultValue;
  // Mirrors the truth fake: reset() assigns an undefined JS value.
  Object? value;
  final List<Object?> sets = <Object?>[];
  int resets = 0;

  Object? get() => value;

  void set(bool v) {
    value = v;
    sets.add(v);
    s.keyOps.add(<Object?>['set', key, v]);
  }

  void reset() {
    value = null;
    resets++;
    s.keyOps.add(<Object?>['reset', key]);
  }
}

class _Named {
  _Named(this.name);

  final String name;
}

class _Container {
  _Container(this.name, this.window);

  final String name;
  final String window;
}

class _Dimension {
  _Dimension(this.width, this.height);

  final int width;
  final int height;
}

class _Offset {
  _Offset(this.quickPickTop);

  final int quickPickTop;
}

class _FakeHost {
  _FakeHost(this.s, [
    this.name = 'host',
    this.containerName = 'hostContainer',
    this.window = 'w1',
    this.width = 100,
    this.height = 200,
    this.quickPickTop = 12,
  ]);

  final _State s;
  final String name;
  final String containerName;
  final String window;
  final int width;
  final int height;
  final int quickPickTop;

  _Container get activeContainer => _Container(containerName, window);

  _Dimension get activeContainerDimension => _Dimension(width, height);

  _Offset get activeContainerOffset => _Offset(quickPickTop);

  void focus() => s.hostFocusCalls.add('$name:focus');

  IDisposable onDidLayoutActiveContainer(void Function(dynamic) cb) {
    s.hostEvents.add('onDidLayoutActiveContainer');
    s.layoutCbs.add(cb);
    return _NamedDisposable('hostLayoutListener');
  }

  IDisposable onDidChangeActiveContainer(void Function() cb) {
    s.hostEvents.add('onDidChangeActiveContainer');
    s.changeCbs.add(cb);
    return _NamedDisposable('hostChangeListener');
  }
}

class _FakeController implements IDisposable {
  _FakeController(this.s, this.options)
      : alignment = observableValue<String, Object?>(
            'controllerAlignment', 'top') {
    container = _Container('controllerContainer', 'w1');
    backButton = _Named('backButton');
    currentQuickInput = _Named('currentQuickInput');
  }

  final _State s;
  final String kind = 'controller';
  final String name = 'controller';
  final Map<String, Object?> options;
  final ISettableObservable<String, Object?> alignment;
  late final _Container container;
  late final _Named backButton;
  late final _Named currentQuickInput;

  void layout(dynamic dimension, Object? quickPickTop) {
    s.layouts.add(<Object?>[
      (dimension as _Dimension).width,
      dimension.height,
      quickPickTop,
    ]);
  }

  bool isVisible() {
    s.controllerEvents.add('isVisible');
    return s.controllerVisible;
  }

  IDisposable onShow(void Function() cb) {
    s.controllerEvents.add('onShow');
    s.showCbs.add(cb);
    return _NamedDisposable('controllerShowListener');
  }

  IDisposable onHide(void Function() cb) {
    s.controllerEvents.add('onHide');
    s.hideCbs.add(cb);
    return _NamedDisposable('controllerHideListener');
  }

  Future<Object?> withQuickInputAnchor(
    Object? anchor,
    Object? anchorPosition,
    Future<Object?> Function() operation,
  ) async {
    s.calls.add(<Object?>['withQuickInputAnchor', anchor, anchorPosition]);
    return operation();
  }

  Future<Object?> pick(Object picks, Object? options, Object? token) async {
    final Object? normPicks = picks is List ? picks : 'promise';
    s.calls.add(<Object?>['pick', normPicks, options, _tokenOf(token)]);
    return 'picked';
  }

  Future<String?> input(Object? options, Object? token) async {
    s.calls.add(<Object?>['input', options, _tokenOf(token)]);
    return 'inputResult';
  }

  Object createQuickPick(Object? options) {
    s.calls.add(<Object?>['createQuickPick', options]);
    return <String, Object?>{'name': 'quickPick', 'options': options};
  }

  Object createInputBox() {
    s.calls.add(<Object?>['createInputBox']);
    return <String, Object?>{'name': 'inputBox'};
  }

  Object createQuickWidget() {
    s.calls.add(<Object?>['createQuickWidget']);
    return <String, Object?>{'name': 'quickWidget'};
  }

  Object createQuickTree() {
    s.calls.add(<Object?>['createQuickTree']);
    return <String, Object?>{'name': 'quickTree'};
  }

  void focus() => s.calls.add(<Object?>['focus']);
  void toggle() => s.calls.add(<Object?>['toggle']);

  void navigate(bool next, Object? quickNavigate) =>
      s.calls.add(<Object?>['navigate', next, quickNavigate]);

  Future<void> accept(Object? keyMods) async {
    s.calls.add(<Object?>['accept', keyMods]);
  }

  Future<void> back() async {
    s.calls.add(<Object?>['back']);
  }

  Future<void> cancel(Object? reason) async {
    s.calls.add(<Object?>['cancel', reason]);
  }

  void setAlignment(Object alignment) {
    s.calls.add(<Object?>['setAlignment', alignment]);
    this.alignment.set(alignment as String, null, null);
  }

  void toggleHover() => s.calls.add(<Object?>['toggleHover']);

  void applyStyles(Object styles) {
    s.applyStyles.add(_normStyles(styles as Map<String, Object?>));
  }

  @override
  void dispose() {}
}

class _FakeThemeService {
  _FakeThemeService(this.s);

  final _State s;

  IDisposable onDidColorThemeChange(void Function(dynamic) cb) {
    s.themeListener = cb;
    return _NamedDisposable('themeListener');
  }
}

class _FakeInstantiation {
  _FakeInstantiation(this.s);

  final _State s;

  Object createInstance(Object ctor, [List<Object?> args = const <Object?>[]]) {
    final String name = (ctor as target.QuickInputServiceCtor).name;
    s.createInstances.add(<Object?>[name]);
    if (name == 'QuickInputController') {
      final Map<String, Object?> options = args[0] as Map<String, Object?>;
      s.controllerOptions = _normOptions(options);
      return _FakeController(s, options);
    }
    if (name == 'QuickAccessController') {
      return _NamedDisposable('quickAccess', 'quickAccess');
    }
    if (name == 'QuickInputHoverDelegate') {
      return _NamedDisposable('hoverDelegate', 'hoverDelegate');
    }
    return _NamedDisposable(name, name);
  }
}

class _FakeOpener {
  _FakeOpener(this.s);

  final _State s;

  void open(Object content, Object options) {
    s.openerCalls.add(<Object?>[content, options]);
  }
}

// ---------------------------------------------------------------------------
// Normalizers and hook installation
// ---------------------------------------------------------------------------

Map<String, Object?> _normStyles(Map<String, Object?> styles) =>
    <String, Object?>{
      'widget': Map<String, Object?>.from(
          styles['widget'] as Map<String, Object?>),
      'inputBox': _nameOf(styles['inputBox']),
      'toggle': _nameOf(styles['toggle']),
      'countBadge': _nameOf(styles['countBadge']),
      'button': _nameOf(styles['button']),
      'progressBar': _nameOf(styles['progressBar']),
      'keybindingLabel': _nameOf(styles['keybindingLabel']),
      'list': styles['list'] is Map
          ? <String, Object?>{
              'id': (styles['list'] as Map<String, Object?>)['id'],
              'options': Map<String, Object?>.from(
                  (styles['list'] as Map<String, Object?>)['options']
                      as Map<String, Object?>),
            }
          : null,
      'pickerGroup': Map<String, Object?>.from(
          styles['pickerGroup'] as Map<String, Object?>),
    };

Map<String, Object?> _normOptions(Map<String, Object?> options) {
  Object? fn(Object? v) => v is Function ? 'fn' : v;
  return <String, Object?>{
    'idPrefix': options['idPrefix'],
    'container': _nameOf(options['container']),
    'ignoreFocusOut': fn(options['ignoreFocusOut']),
    'backKeybindingLabel': fn(options['backKeybindingLabel']),
    'setContextKey': fn(options['setContextKey']),
    'linkOpenerDelegate': fn(options['linkOpenerDelegate']),
    'returnFocus': fn(options['returnFocus']),
    'styles': _normStyles(options['styles'] as Map<String, Object?>),
    'hoverDelegate': _nameOf(options['hoverDelegate']),
  };
}

class _RecordingReader implements IReaderWithStore {
  _RecordingReader(this.reads, this.inner);

  final List<Object?> reads;
  final IReaderWithStore inner;

  @override
  T readObservable<T>(IObservableWithChange<T, Object?> observable) {
    reads.add(observable.debugName.replaceFirst(RegExp(r'#\d+$'), ''));
    return inner.readObservable(observable);
  }

  @override
  Object get store => inner.store;

  @override
  Object get delayedStore => inner.delayedStore;
}

String _registrationKind(_State s, IDisposable d) {
  if (d is _FakeController) return d.kind;
  if (d is _NamedDisposable) return d.kind;
  if (d is Emitter) return 'emitter:${s.nextEmitter++}';
  if (d.runtimeType.toString().contains('AutorunObserver')) return 'autorun';
  return 'disposable';
}

void _installHooks(_State s) {
  target.quickInputServiceAutorun =
      (void Function(IReaderWithStore reader) fn) => autorun((reader) {
            final List<Object?> reads = <Object?>[];
            fn(_RecordingReader(reads, reader));
            s.autorunRuns.add(reads);
          });
  target.quickInputServiceTrackRegistration =
      <T extends IDisposable>(T disposable) {
    s.registrations.add(_registrationKind(s, disposable));
    return disposable;
  };
  target.quickInputServiceCreateInstance =
      (Object ctor, [List<Object?> args = const <Object?>[]]) =>
          _FakeInstantiation(s).createInstance(ctor, args);
  target.quickInputServiceGetWindow = (Object? node) {
    final _Container container = node as _Container;
    s.getWindowCalls.add(container.name);
    return container.window;
  };
  target.quickInputServiceBindContextKey =
      (String id, bool defaultValue, dynamic contextKeyService) {
    s.keyBindings.add(<Object?>[id, defaultValue]);
    final _KeyState key = _KeyState(s, id, defaultValue);
    s.keys[id] = key;
    return key;
  };
  target.quickInputServiceGetColorTheme = (dynamic themeService) {
    s.themeCalls.add('getColorTheme');
    return 'theme1';
  };
  target.quickInputServiceOnDidColorThemeChange =
      (dynamic themeService, void Function(dynamic theme) listener) =>
          _FakeThemeService(s).onDidColorThemeChange(listener);
  target.quickInputServiceAsCssVariable = (String color) {
    s.cssVariables.add(color);
    return 'var(--vscode-${color.replaceAll('.', '-')})';
  };
  target.quickInputServiceDefaultButtonStyles = <String, Object?>{
    'id': 'defaultButtonStyles',
  };
  target.quickInputServiceDefaultCountBadgeStyles = <String, Object?>{
    'id': 'defaultCountBadgeStyles',
  };
  target.quickInputServiceDefaultInputBoxStyles = <String, Object?>{
    'id': 'defaultInputBoxStyles',
  };
  target.quickInputServiceDefaultKeybindingLabelStyles = <String, Object?>{
    'id': 'defaultKeybindingLabelStyles',
  };
  target.quickInputServiceDefaultProgressBarStyles = <String, Object?>{
    'id': 'defaultProgressBarStyles',
  };
  target.quickInputServiceDefaultToggleStyles = <String, Object?>{
    'id': 'defaultToggleStyles',
  };
  target.quickInputServiceGetListStyles =
      (Map<String, Object?> override) => <String, Object?>{
        'id': 'list',
        'options': Map<String, Object?>.from(override),
      };
}

Map<String, Object?> _makeService(
  _State s, [
  _FakeHost? host,
]) {
  final _FakeHost h = host ?? _FakeHost(s);
  final target.QuickInputService service = target.QuickInputService(
    _FakeInstantiation(s),
    <String, Object?>{'name': 'contextKeyService'},
    _FakeThemeService(s),
    h,
    <String, Object?>{'name': 'configurationService'},
    _FakeOpener(s),
  );
  service.onShow((_) => s.serviceEvents.add('show'));
  service.onHide((_) => s.serviceEvents.add('hide'));
  return <String, Object?>{'service': service, 'host': h};
}

dynamic _touchController(target.QuickInputService service) {
  service.backButton.toString();
  return service.quickInputController;
}

// ---------------------------------------------------------------------------
// Cases
// ---------------------------------------------------------------------------

Future<Map<String, Object?>> _runCase(String name, _State s) async {
  switch (name) {
    case 'constructorLazy':
      return s.snapshot(_makeService(s)['service'] as target.QuickInputService);

    case 'controllerLazy':
      final target.QuickInputService service =
          _makeService(s)['service'] as target.QuickInputService;
      _touchController(service);
      return s.snapshot(service);

    case 'quickAccessLazy':
      final target.QuickInputService service =
          _makeService(s)['service'] as target.QuickInputService;
      service.quickAccess.toString();
      service.quickAccess.toString();
      return s.snapshot(service);

    case 'pickDelegates':
      final target.QuickInputService service =
          _makeService(s)['service'] as target.QuickInputService;
      final Object? result = await service.pick(
        <Object?>['a', 'b'],
        <String, Object?>{'canPickMany': false},
        'token1',
      );
      return s.snapshot(service, <String, Object?>{'result': result});

    case 'pickPromiseAndDefaults':
      final target.QuickInputService service =
          _makeService(s)['service'] as target.QuickInputService;
      final Object? result = await service.pick(
        Future<List<Object?>>.value(<Object?>['p']),
        <String, Object?>{'canPickMany': true},
      );
      await service.pick(<Object?>['x']);
      return s.snapshot(service, <String, Object?>{'result': result});

    case 'inputDefaultsAndCustom':
      final target.QuickInputService service =
          _makeService(s)['service'] as target.QuickInputService;
      final String? first = await service.input();
      final String? second = await service.input(
        <String, Object?>{'password': true},
        'token2',
      );
      return s.snapshot(service, <String, Object?>{
        'first': first,
        'second': second,
      });

    case 'createFactories':
      final target.QuickInputService service =
          _makeService(s)['service'] as target.QuickInputService;
      service.createQuickPick();
      service.createQuickPick(<String, Object?>{'useSeparators': true});
      service.createInputBox();
      service.createQuickWidget();
      service.createQuickTree();
      return s.snapshot(service);

    case 'navigationDelegates':
      final target.QuickInputService service =
          _makeService(s)['service'] as target.QuickInputService;
      await service.withQuickInputAnchor<int>(
        'anchor',
        'top',
        () => Future<int>.value(42),
      );
      service.focus();
      service.toggle();
      service.navigate(true, <String, Object?>{'quickNavigate': true});
      await service.accept(<String, Object?>{'ctrlKey': true});
      await service.back();
      await service.cancel(2);
      service.setAlignment('center');
      return s.snapshot(service, <String, Object?>{
        'alignmentAfterSet': service.alignment.get(),
      });

    case 'toggleHoverWithoutController':
      final target.QuickInputService service =
          _makeService(s)['service'] as target.QuickInputService;
      service.toggleHover();
      service.updateStyles();
      return s.snapshot(service);

    case 'toggleHoverWithController':
      final target.QuickInputService service =
          _makeService(s)['service'] as target.QuickInputService;
      _touchController(service);
      service.toggleHover();
      return s.snapshot(service);

    case 'updateStylesWithController':
      final target.QuickInputService service =
          _makeService(s)['service'] as target.QuickInputService;
      _touchController(service);
      service.updateStyles();
      return s.snapshot(service);

    case 'themeChangeWithoutController':
      final target.QuickInputService service =
          _makeService(s)['service'] as target.QuickInputService;
      s.themeListener!(<String, Object?>{'name': 'theme2'});
      return s.snapshot(service, <String, Object?>{
        'themeName': _nameOf(service.theme),
      });

    case 'themeChangeWithController':
      final target.QuickInputService service =
          _makeService(s)['service'] as target.QuickInputService;
      _touchController(service);
      s.themeListener!(<String, Object?>{'name': 'theme3'});
      return s.snapshot(service, <String, Object?>{
        'themeName': _nameOf(service.theme),
      });

    case 'contextKeysSetAndReset':
      final target.QuickInputService service =
          _makeService(s)['service'] as target.QuickInputService;
      service.setContextKey('a');
      service.setContextKey('a');
      service.setContextKey('b');
      service.resetContextKeys();
      service.setContextKey();
      return s.snapshot(service);

    case 'contextKeysOnShowHide':
      final target.QuickInputService service =
          _makeService(s)['service'] as target.QuickInputService;
      service.setContextKey('a');
      _touchController(service);
      for (final void Function() cb in s.showCbs) {
        cb();
      }
      service.setContextKey('b');
      for (final void Function() cb in s.hideCbs) {
        cb();
      }
      return s.snapshot(service);

    case 'layoutEvents':
      final target.QuickInputService service =
          _makeService(s)['service'] as target.QuickInputService;
      _touchController(service);
      for (final void Function(dynamic) cb in s.layoutCbs) {
        cb(_Dimension(300, 400));
      }
      for (final void Function() cb in s.changeCbs) {
        cb();
      }
      return s.snapshot(service);

    case 'layoutEventsSkipped':
      final _FakeHost host = _FakeHost(
        s,
        'host',
        'hostContainer',
        'w2',
        10,
        20,
        99,
      );
      final target.QuickInputService service =
          _makeService(s, host)['service'] as target.QuickInputService;
      _touchController(service);
      s.controllerVisible = true;
      for (final void Function(dynamic) cb in s.layoutCbs) {
        cb(_Dimension(1, 2));
      }
      for (final void Function() cb in s.changeCbs) {
        cb();
      }
      s.controllerVisible = false;
      return s.snapshot(service);

    case 'alignmentMirror':
      final target.QuickInputService service =
          _makeService(s)['service'] as target.QuickInputService;
      final dynamic controller = _touchController(service);
      (controller.alignment as ISettableObservable<String, Object?>)
          .set('center', null, null);
      final Object? afterMirror = service.alignment.get();
      service.setAlignment('custom');
      return s.snapshot(service, <String, Object?>{'afterMirror': afterMirror});

    case 'defaultControllerOptionCallbacks':
      final target.QuickInputService service =
          _makeService(s)['service'] as target.QuickInputService;
      final dynamic controller = _touchController(service);
      final Map<String, Object?> options =
          controller.options as Map<String, Object?>;
      final List<Object?> records = <Object?>[];
      records.add(<Object?>[
        'ignoreFocusOut',
        (options['ignoreFocusOut'] as bool Function())()
      ]);
      records.add(<Object?>[
        'backKeybindingLabel',
        (options['backKeybindingLabel'] as Object? Function())()
      ]);
      (options['setContextKey'] as void Function(String?))('opt');
      (options['linkOpenerDelegate'] as void Function(Object))('command:open');
      (options['returnFocus'] as void Function())();
      return s.snapshot(service, <String, Object?>{'callbackResults': records});

    case 'customControllerOptions':
      final Map<String, Object?> built = _makeService(s);
      final target.QuickInputService service =
          built['service'] as target.QuickInputService;
      final _FakeHost customHost = _FakeHost(
        s,
        'customHost',
        'hostContainer',
        'w9',
        100,
        200,
        77,
      );
      service.createController(customHost, <String, Object?>{
        'idPrefix': 'custom_',
        'ignoreFocusOut': () => true,
      });
      return s.snapshot(service);

    case 'computeStylesDirect':
      final target.QuickInputService service =
          _makeService(s)['service'] as target.QuickInputService;
      return s.snapshot(service, <String, Object?>{
        'styles': _normStyles(service.computeStyles()),
      });

    default:
      throw StateError('unknown truth case: $name');
  }
}

void main() {
  final List<Object?> cases = _truth['cases']! as List<Object?>;
  for (final Object? raw in cases) {
    final List<Object?> entry = raw as List<Object?>;
    final String name = entry[0] as String;
    final Object? expected = _norm(jsonDecode(
      (((entry[1] as Map<String, Object?>)['asserts'] as List<Object?>)[0]
              as List<Object?>)[1] as String,
    ));

    test('case: $name', () async {
      final _State state = _State();
      _installHooks(state);
      final Map<String, Object?> actual =
          _norm(await _runCase(name, state)) as Map<String, Object?>;
      expect(actual, equals(expected), reason: name);
    });
  }
}
