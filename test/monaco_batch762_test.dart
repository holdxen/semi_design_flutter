// 1:1 replay of editor/contrib/inline_completions/browser/view/inline_edits/components/gutterIndicatorMenu.ts (300 lines)
// against truth produced by tool/ts2dart/_batch762_truth.cjs (real TS + fake
// DOM / editor / menu / action / services).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/view/inline_edits/components/gutter_indicator_menu.dart'
    as target;

final Map<String, Object?> _truth = (jsonDecode(
      File('tool/ts2dart/batch762_truth.json').readAsStringSync(),
    ) as Map)
    .cast<String, Object?>();

/// JS numbers and Dart ints/doubles must compare equal.
bool _jsTruthy(Object? value) {
  if (value == null || value == false) return false;
  if (value is num && value == 0) return false;
  if (value is String && value.isEmpty) return false;
  return true;
}

Object? _norm(Object? value) {
  if (value is num) return value.toDouble();
  if (value is target.GutterThemeIcon ||
      value is target.GutterIcon ||
      value is target.GutterKeybinding ||
      value is target.GutterColor ||
      value is target.GutterMarker) {
    return (value as dynamic).name as String;
  }
  if (value is List) return value.map(_norm).toList();
  if (value is Map) {
    if (value['__kind'] is String && value['name'] is String) return value['name'];
    return value.map<String, Object?>(
      (Object? key, Object? v) =>
          MapEntry<String, Object?>(key.toString(), _norm(v)),
    );
  }
  return value;
}

// ---------------------------------------------------------------------------
// Recorded fakes. Every test case installs a fresh state.
// ---------------------------------------------------------------------------
class _State {
  _State() {
    keybindingService = target.GutterKeybindingService((String commandId) {
      final Object? result = lookup(commandId);
      keybindingLookups.add(<Object?>[commandId, _norm(result)]);
      return result;
    });
    commandService = target.GutterCommandService(
      (String commandId, List<Object?> args) {
        commandExecs.add(<Object?>[
          commandId,
          args.map(_norm).toList(),
        ]);
        return 'exec:$commandId';
      },
    );
  }

  int nextId = 1;
  final List<target.GutterNode> nodes = <target.GutterNode>[];
  final List<Object?> derivedReads = <Object?>[];
  final List<Object?> localizes = <Object?>[];
  final List<Object?> cssVars = <Object?>[];
  final List<Object?> iconRenders = <Object?>[];
  final List<Object?> themeIconChecks = <Object?>[];
  final List<Object?> keybindingLabels = <Object?>[];
  final List<Object?> labelSets = <Object?>[];
  final List<Object?> actionBars = <Object?>[];
  final List<Object?> actionBarPushActions = <Object?>[];
  int contextEvents = 0;
  final List<Object?> keybindingLookups = <Object?>[];
  final List<Object?> hovers = <Object?>[];
  final List<Object?> clicks = <Object?>[];
  final List<Object?> keydowns = <Object?>[];
  final List<Object?> activeSets = <Object?>[];
  final List<Object?> closeCalls = <Object?>[];
  final List<Object?> commandExecs = <Object?>[];
  final List<Object?> setModelIdCalls = <Object?>[];
  final List<target.GutterLiveElement> liveElements =
      <target.GutterLiveElement>[];
  final List<Object?> disposals = <Object?>[];
  final List<Object?> editorOptionReads = <Object?>[];

  Object? Function(String commandId) lookup = (String commandId) => null;
  late final target.GutterKeybindingService keybindingService;
  late final target.GutterCommandService commandService;
  late final target.GutterContextKeyService contextKeyService;
}

class _KeybindingLabel implements target.GutterDisposable {
  _KeybindingLabel(this.id, this.elementId, this._state);

  final String id;
  final String elementId;
  final _State _state;

  void set(Object? value) => _state.labelSets.add(<Object?>[id, _norm(value)]);

  @override
  void dispose() => _state.disposals.add('keybindingLabel:$id');
}

class _ActionBar implements target.GutterDisposable {
  _ActionBar(this.id, this.elementId, this._state, Object? options) {
    _state.actionBars.add(<Object?>[id, elementId, _norm(options)]);
  }

  final String id;
  final String elementId;
  final _State _state;

  void push(List<Object?> actions, Object? options) {
    _state.actionBars.add(<Object?>[
      'push',
      id,
      _norm(options),
      actions
          .map((Object? a) {
            final Map<String, Object?> action = (a as Map).cast<String, Object?>();
            return <String, Object?>{
              'id': _norm(action['id']),
              'label': _norm(action['label']),
              'enabled': _norm(action['enabled']),
              if (action['class'] != null) 'class': _norm(action['class']),
              'tooltip': _norm(action['tooltip']),
            };
          })
          .toList(),
    ]);
    _state.actionBarPushActions.addAll(actions);
  }

  @override
  void dispose() => _state.disposals.add('actionBar:$id');
}

class _Editor extends target.GutterObservableCodeEditor {
  _Editor(super.option, this._state);

  final _State _state;

  @override
  target.GutterObservable getOption(Object? key) {
    _state.editorOptionReads.add('inlineSuggest');
    return super.getOption(key);
  }
}

Map<String, target.GutterThemeIcon> _codicons() {
  final Map<String, target.GutterThemeIcon> result =
      <String, target.GutterThemeIcon>{};
  for (final String name in <String>[
    'check',
    'close',
    'expandAll',
    'collapseAll',
    'bellSlash',
    'gear',
    'symbolEvent',
    'circle',
  ]) {
    result[name] = target.GutterThemeIcon('codicon-$name');
  }
  return result;
}

target.GutterIndicatorMenuEnvironment _install(_State state) {
  final Map<String, target.GutterThemeIcon> codicons = _codicons();
  state.contextKeyService = target.GutterContextKeyService(target.GutterEvent());
  return target.GutterIndicatorMenuEnvironment(
    createNode: (String tag, Map<String, Object?> attrs, Object? children) {
      final target.GutterNode node = target.GutterNode(tag, attrs, children);
      node.id = 'e${state.nextId++}';
      state.nodes.add(node);
      return node;
    },
    renderIcon: (Object? icon) {
      final String name = _norm(icon) as String;
      state.iconRenders.add(name);
      return target.GutterIcon('rendered:$name');
    },
    isThemeIcon: (Object? icon) {
      final bool yes = icon is target.GutterThemeIcon;
      state.themeIconChecks.add(<Object?>[_norm(icon), yes]);
      return yes;
    },
    localize: (String key, String message) {
      state.localizes.add(<Object?>[key, message]);
      return '$message!';
    },
    asCssVariable: (Object? color) {
      final String name = _norm(color) as String;
      state.cssVars.add(name);
      return 'var($name)';
    },
    createKeybindingLabel: (Object element, Object os,
        Map<String, Object?> options) {
      final String id = 'kb${state.keybindingLabels.length}';
      final String elementId = (element as target.GutterNode).id;
      state.keybindingLabels.add(<Object?>[
        id,
        elementId,
        _norm(os),
        _norm(options),
      ]);
      return _KeybindingLabel(id, elementId, state);
    },
    createActionBar: (Object element, Object? options) {
      final String id = 'ab${state.actionBars.length}';
      final String elementId = (element as target.GutterNode).id;
      return _ActionBar(id, elementId, state, options);
    },
    assignNodeId: (target.GutterNode node) {},
    resolveNode: target.resolveGutterNode,
    contextKeyService: state.contextKeyService,
    keybindingService: state.keybindingService,
    commandService: state.commandService,
    os: target.GutterMarker('Linux'),
    nativeHoverDelegate: target.GutterMarker('native'),
    defaultKeybindingLabelStyles: const <String, Object?>{
      '__kind': 'styles',
      'name': 'defaultKeybindingLabelStyles',
    },
    codicons: codicons,
    commandIds: target.GutterCommandIds(),
    recordDerivedRead: (String name) => state.derivedReads.add(name),
    recordSet: (Object? value) => state.activeSets.add(<Object?>[_norm(value)]),
    recordDisposal: (String name) => state.disposals.add(name),
    recordLiveElement: (target.GutterLiveElement live) =>
        state.liveElements.add(live),
    recordContextEvent: () => state.contextEvents++,
  );
}

String _nodeText(target.GutterNode node) {
  final List<String> parts = <String>[];
  for (final Object? child in node.children) {
    if (child is target.GutterNode) {
      parts.add(_nodeText(child));
    } else if (child is target.GutterIcon) {
      parts.add(child.name);
    } else if (child is String || child is num) {
      parts.add('$child');
    }
  }
  return parts.join();
}

Map<String, Object?> _describeNode(target.GutterNode node) {
  final List<String> styleKeys = node.style.keys.toList()..sort();
  return <String, Object?>{
    'id': node.id,
    'tag': node.tag,
    'classes': node.classes.map(_norm).toList(),
    'style': <String, Object?>{
      for (final String key in styleKeys) key: _norm(node.style[key]),
    },
    'idAttr': _norm(node.idAttr),
    'tabIndex': _norm(node.tabIndex),
    'listeners': node.listeners.toList(),
    'children': node.children
        .map((Object? child) {
          if (child is target.GutterNode) return <Object?>['el', child.id];
          if (child is target.GutterIcon) {
            return <Object?>['icon', child.name];
          }
          return <Object?>['text', _norm(child)];
        })
        .toList(),
    'text': _nodeText(node),
    'active': node.activeObs == null
        ? null
        : _jsTruthy(_norm(node.activeObs!.get())),
  };
}

Map<String, Object?> _snapshot(_State state, target.GutterLiveElement live,
        [Map<String, Object?> extra = const <String, Object?>{}]) =>
    <String, Object?>{
      'nodes': state.nodes
          .where((target.GutterNode node) => node.resolved)
          .map(_describeNode)
          .toList(),
      'rootId': live.rootId,
      'derivedReads': state.derivedReads,
      'localizes': state.localizes,
      'cssVars': state.cssVars,
      'iconRenders': state.iconRenders,
      'themeIconChecks': state.themeIconChecks,
      'keybindingLabels': state.keybindingLabels,
      'labelSets': state.labelSets,
      'actionBars': state.actionBars,
      'contextEvents': state.contextEvents,
      'keybindingLookups': state.keybindingLookups,
      'hovers': state.hovers,
      'clicks': state.clicks,
      'keydowns': state.keydowns,
      'activeSets': state.activeSets,
      'closeCalls': state.closeCalls,
      'commandExecs': state.commandExecs,
      'setModelIdCalls': state.setModelIdCalls,
      'liveElements': state.liveElements
          .map((target.GutterLiveElement l) => <String, Object?>{
                'rootId': l.rootId,
                'disposed': l.disposed,
              })
          .toList(),
      'disposals': state.disposals,
      'editorOptionReads': state.editorOptionReads,
      ...extra,
    };

target.GutterCommand _command(String id, String title,
        [List<Object?>? args, String? tooltip]) =>
    target.GutterCommand(id, title, args, tooltip);

target.GutterExtensionCommand _ext(String id, String title,
        [List<Object?>? args, Object? icon]) =>
    target.GutterExtensionCommand(_command(id, title, args), icon);

target.InlineSuggestionGutterMenuData _data({
  String displayName = 'Inline Suggestion',
  List<List<target.GutterExtensionCommand>> extensionCommands =
      const <List<target.GutterExtensionCommand>>[],
  bool extensionCommandsOnly = false,
  target.GutterCommand? action,
  target.GutterAlternativeAction? alternativeAction,
}) =>
    target.InlineSuggestionGutterMenuData(
      action,
      displayName,
      extensionCommands,
      alternativeAction,
      null,
      null,
      extensionCommandsOnly,
    );

target.GutterIndicatorMenuContent _content(
  _State state, {
  bool showCollapsed = false,
  target.InlineSuggestionGutterMenuData? data,
}) {
  final target.GutterObservable option = target.observableValue(
    'editor',
    target.GutterInlineSuggestOptions(
      target.GutterInlineSuggestEditOptions(showCollapsed),
    ),
    'inlineSuggest',
  );
  return target.GutterIndicatorMenuContent(
    _Editor(option, state),
    data ?? _data(),
    (bool focusEditor, [String? commandId]) =>
        state.closeCalls.add(<Object?>[focusEditor, commandId]),
    state.contextKeyService,
    state.keybindingService,
    state.commandService,
  );
}

target.GutterNode _findOption(_State state, String title) {
  for (final target.GutterNode node in state.nodes) {
    if (!node.resolved || !node.classes.contains('monaco-menu-option')) continue;
    if (node.children.isEmpty) continue;
    final Object? label = node.children[1];
    final String text = label is target.GutterNode ? _nodeText(label) : '';
    if (text == '$title!' || text == title) return node;
  }
  throw StateError('no option with title $title');
}

class _KeyEvent {
  _KeyEvent(this.key);

  final String? key;
}

void _fire(_State state, target.GutterNode node, String type, [String? key]) {
  if (type == 'onmouseenter' || type == 'onmouseleave') {
    state.hovers.add(<Object?>[node.id, null]);
  } else if (type == 'onclick') {
    state.clicks.add(<Object?>[node.id, null]);
  } else {
    state.keydowns.add(<Object?>[node.id, key]);
  }
  final Object? handler = node.attrs[type];
  if (handler == null) throw StateError('no handler $type on ${node.id}');
  if (type == 'onkeydown') {
    (handler as void Function(Object?))(_KeyEvent(key));
  } else {
    (handler as void Function())();
  }
}

Map<String, Object?> _runCase(String name, _State state) {
  switch (name) {
    case 'defaultMenu':
      state.lookup = (String id) => target.GutterKeybinding('kb:$id');
      final target.GutterLiveElement live = _content(state).toDisposableLiveElement();
      return _snapshot(state, live, <String, Object?>{
        'treeText': _nodeText(state.nodes.firstWhere(
          (target.GutterNode n) => n.id == live.rootId,
        )),
      });

    case 'showCollapsedTrue':
      state.lookup = (String id) => target.GutterKeybinding('kb:$id');
      final target.GutterLiveElement live =
          _content(state, showCollapsed: true).toDisposableLiveElement();
      return _snapshot(state, live, <String, Object?>{
        'treeText': _nodeText(state.nodes.firstWhere(
          (target.GutterNode n) => n.id == live.rootId,
        )),
      });

    case 'noKeybindings':
      final target.GutterLiveElement live = _content(state).toDisposableLiveElement();
      return _snapshot(state, live, <String, Object?>{
        'treeText': _nodeText(state.nodes.firstWhere(
          (target.GutterNode n) => n.id == live.rootId,
        )),
      });

    case 'extensionCommandGroups':
      state.lookup = (String id) => target.GutterKeybinding('kb:$id');
      final target.GutterLiveElement live = _content(
        state,
        data: _data(extensionCommands: <List<target.GutterExtensionCommand>>[
          <target.GutterExtensionCommand>[_ext('ext.one', 'First')],
          <target.GutterExtensionCommand>[
            _ext('ext.two', 'Second', <Object?>['arg'],
                target.GutterThemeIcon('codicon-custom')),
            _ext('ext.three', 'Third'),
          ],
        ]),
      ).toDisposableLiveElement();
      return _snapshot(state, live, <String, Object?>{
        'treeText': _nodeText(state.nodes.firstWhere(
          (target.GutterNode n) => n.id == live.rootId,
        )),
      });

    case 'extensionCommandsOnly':
      state.lookup = (String id) => target.GutterKeybinding('kb:$id');
      final target.GutterLiveElement live = _content(
        state,
        data: _data(
          extensionCommandsOnly: true,
          extensionCommands: <List<target.GutterExtensionCommand>>[
            <target.GutterExtensionCommand>[_ext('ext.only.a', 'Only A')],
            <target.GutterExtensionCommand>[
              _ext('ext.only.b', 'Only B', null,
                  target.GutterThemeIcon('codicon-b')),
            ],
          ],
        ),
      ).toDisposableLiveElement();
      return _snapshot(state, live, <String, Object?>{
        'treeText': _nodeText(state.nodes.firstWhere(
          (target.GutterNode n) => n.id == live.rootId,
        )),
      });

    case 'extensionCommandsOnlyEmpty':
      final target.GutterLiveElement live = _content(
        state,
        data: _data(
          extensionCommandsOnly: true,
          extensionCommands: <List<target.GutterExtensionCommand>>[
            <target.GutterExtensionCommand>[],
            <target.GutterExtensionCommand>[],
          ],
        ),
      ).toDisposableLiveElement();
      return _snapshot(state, live, <String, Object?>{
        'treeText': _nodeText(state.nodes.firstWhere(
          (target.GutterNode n) => n.id == live.rootId,
        )),
      });

    case 'alternativeAction':
      state.lookup = (String id) => target.GutterKeybinding('kb:$id');
      final target.GutterLiveElement live = _content(
        state,
        data: _data(
          displayName: 'Copilot',
          alternativeAction: target.GutterAlternativeAction(
            _command('alt.id', 'Try Alternative'),
            target.GutterThemeIcon('codicon-sparkle'),
          ),
        ),
      ).toDisposableLiveElement();
      return _snapshot(state, live, <String, Object?>{
        'treeText': _nodeText(state.nodes.firstWhere(
          (target.GutterNode n) => n.id == live.rootId,
        )),
      });

    case 'actionBarFooter':
      state.lookup = (String id) => target.GutterKeybinding('kb:$id');
      final target.GutterLiveElement live = _content(
        state,
        data: _data(
          action: _command('footer.action', 'More', <Object?>['x'], 'More tips'),
        ),
      ).toDisposableLiveElement();
      return _snapshot(state, live, <String, Object?>{
        'treeText': _nodeText(state.nodes.firstWhere(
          (target.GutterNode n) => n.id == live.rootId,
        )),
      });

    case 'optionActions':
      state.lookup = (String id) => target.GutterKeybinding('kb:$id');
      final target.GutterLiveElement live = _content(
        state,
        data: _data(
          action: _command('footer.action', 'More', <Object?>['x']),
        ),
      ).toDisposableLiveElement();
      _fire(state, _findOption(state, 'Snooze'), 'onclick');
      _fire(state, _findOption(state, 'Settings'), 'onkeydown', 'Enter');
      _fire(state, _findOption(state, 'Reject'), 'onkeydown', 'a');
      if (state.actionBarPushActions.isNotEmpty) {
        final Map<String, Object?> action =
            (state.actionBarPushActions.first as Map).cast<String, Object?>();
        (action['run'] as void Function())();
      }
      return _snapshot(state, live, <String, Object?>{
        'treeText': _nodeText(state.nodes.firstWhere(
          (target.GutterNode n) => n.id == live.rootId,
        )),
      });

    case 'extensionCommandActions':
      state.lookup = (String id) => target.GutterKeybinding('kb:$id');
      final target.GutterLiveElement live = _content(
        state,
        data: _data(extensionCommands: <List<target.GutterExtensionCommand>>[
          <target.GutterExtensionCommand>[
            _ext('ext.act', 'Ext Action', <Object?>['a', 7]),
          ],
        ]),
      ).toDisposableLiveElement();
      _fire(state, _findOption(state, 'Ext Action'), 'onclick');
      return _snapshot(state, live, <String, Object?>{
        'treeText': _nodeText(state.nodes.firstWhere(
          (target.GutterNode n) => n.id == live.rootId,
        )),
      });

    case 'hoverAndActive':
      state.lookup = (String id) => target.GutterKeybinding('kb:$id');
      final target.GutterLiveElement live = _content(state).toDisposableLiveElement();
      final target.GutterNode reject = _findOption(state, 'Reject');
      final target.GutterNode snooze = _findOption(state, 'Snooze');
      _fire(state, reject, 'onmouseenter');
      final List<Object?> afterEnter = <Object?>[
        _jsTruthy(reject.activeObs!.get()),
        _jsTruthy(snooze.activeObs!.get()),
      ];
      _fire(state, reject, 'onmouseleave');
      final List<Object?> afterLeave = <Object?>[
        _jsTruthy(reject.activeObs!.get()),
        _jsTruthy(snooze.activeObs!.get()),
      ];
      _fire(state, snooze, 'onmouseenter');
      final List<Object?> afterSecond = <Object?>[
        _jsTruthy(reject.activeObs!.get()),
        _jsTruthy(snooze.activeObs!.get()),
      ];
      return _snapshot(state, live, <String, Object?>{
        'treeText': _nodeText(state.nodes.firstWhere(
          (target.GutterNode n) => n.id == live.rootId,
        )),
        'afterEnter': afterEnter,
        'afterLeave': afterLeave,
        'afterSecond': afterSecond,
        'activeAtSnapshot': <Object?>[
          _describeNode(reject)['active'],
          _describeNode(snooze)['active'],
        ],
      });

    case 'keybindingChange':
      bool useAlt = false;
      state.lookup = (String id) => target.GutterKeybinding(
            useAlt ? 'alt:$id' : 'kb:$id',
          );
      final target.GutterLiveElement live = _content(state).toDisposableLiveElement();
      final List<Object?> before = List<Object?>.from(state.labelSets);
      useAlt = true;
      target.gutterIndicatorMenuEnvironment.fireContextEvent();
      return _snapshot(state, live, <String, Object?>{
        'before': before,
        'after': List<Object?>.from(state.labelSets),
        'treeText': _nodeText(state.nodes.firstWhere(
          (target.GutterNode n) => n.id == live.rootId,
        )),
      });

    case 'disposeLiveElement':
      state.lookup = (String id) => target.GutterKeybinding('kb:$id');
      final target.GutterLiveElement live = _content(
        state,
        data: _data(action: _command('footer.action', 'More')),
      ).toDisposableLiveElement();
      live.dispose();
      live.dispose();
      return _snapshot(state, live, <String, Object?>{
        'treeText': _nodeText(state.nodes.firstWhere(
          (target.GutterNode n) => n.id == live.rootId,
        )),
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

    test('case: $name', () {
      final _State state = _State();
      target.gutterIndicatorMenuEnvironment = _install(state);
      final Object? actual = _norm(_runCase(name, state));
      expect(actual, equals(expected), reason: name);
    });
  }
}
