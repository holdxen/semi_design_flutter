// 1:1 replay of inlineCompletions/browser/controller/commands.ts against TS truth.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/key_codes.dart'
    show KeyCode, KeyMod;
import 'package:semi_design_flutter/src/monaco/editor/browser/editor_extensions.dart'
    show EditorAction;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/controller/command_ids.dart'
    as ids;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/controller/commands.dart'
    as cmds;
import 'package:semi_design_flutter/src/monaco/editor/common/services/language_features.dart'
    show ILanguageFeaturesService;
import 'package:semi_design_flutter/src/monaco/platform/clipboard/common/clipboard_service.dart'
    show IClipboardService;
import 'package:semi_design_flutter/src/monaco/platform/configuration/common/configuration.dart'
    show IConfigurationService;
import 'package:semi_design_flutter/src/monaco/platform/contextkey/common/contextkey.dart'
    show ContextKeyExpression;
import 'package:semi_design_flutter/src/monaco/platform/actions/common/actions.dart'
    show MenuId;
import 'package:semi_design_flutter/src/monaco/platform/instantiation/common/instantiation.dart'
    show ServiceIdentifier, ServicesAccessor;
import 'package:semi_design_flutter/src/monaco/platform/keybinding/common/keybindings_registry.dart'
    show KeybindingsRegistry;
import 'package:semi_design_flutter/src/monaco/platform/notification/common/notification.dart'
    show INotificationService;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch738_truth.json').readAsStringSync())
        as Map<String, Object?>;

Object? _norm(Object? value) {
  if (value is List) return value.map(_norm).toList();
  if (value is Map) {
    return value.map((k, v) => MapEntry<String, Object?>('$k', _norm(v)));
  }
  if (value is num) return value.toDouble();
  return value;
}

String? _ser(Object? expr) =>
    expr is ContextKeyExpression ? expr.serialize() : null;

class _State {
  final List<Object?> calls = <Object?>[];
  final Map<String, Object?> config = <String, Object?>{
    'editor.inlineSuggest.edits.showCollapsed': true,
    'editor.inlineSuggest.showToolbar': 'onHover',
  };
  Object? state;
  Object? controller;
  Object? model;
  Object? editor;
  List<Object?> providers = <Object?>[];
}

class _Editor {
  _Editor(this.calls, this.model);

  final List<Object?> calls;
  Object? model;

  Object? getModel() => model;
  void focus() => calls.add(<Object?>['focus']);

  @override
  dynamic noSuchMethod(Invocation invocation) {
    final String name = invocation.memberName
        .toString()
        .replaceFirst('Symbol("', '')
        .replaceFirst('")', '');
    if (name == 'focus' && invocation.isMethod) {
      focus();
      return null;
    }
    return super.noSuchMethod(invocation);
  }
}

class _NotificationService {
  _NotificationService(this.calls);
  final List<Object?> calls;

  void notify(Object message) {
    final dynamic m = message;
    calls.add(<Object?>['notify', m['severity'], m['message']]);
  }
}

class _ConfigurationService {
  _ConfigurationService(this.state);
  final _State state;

  T? getValue<T>(String key) => state.config[key] as T?;

  void updateValue(String key, Object? value) {
    state.config[key] = value;
    state.calls.add(<Object?>['updateValue', key, value]);
  }
}

class _ClipboardService {
  _ClipboardService(this.calls);
  final List<Object?> calls;

  Future<void> writeText(String text) async {
    calls.add(<Object?>['writeText', text]);
  }
}

class _AllProviders {
  _AllProviders(this.state);
  final _State state;

  List<Object?> all(Object? model) => state.providers;
}

class _LanguageFeaturesService {
  _LanguageFeaturesService(this.state);
  final _State state;

  _AllProviders get inlineCompletionsProvider => _AllProviders(state);
}

String _serviceName(ServiceIdentifier id) {
  if (identical(id, INotificationService)) return 'INotificationService';
  if (identical(id, ILanguageFeaturesService)) return 'ILanguageFeaturesService';
  if (identical(id, IConfigurationService)) return 'IConfigurationService';
  if (identical(id, IClipboardService)) return 'IClipboardService';
  return id.serviceId;
}

class _Accessor implements ServicesAccessor {
  _Accessor(this.state);

  final _State state;

  @override
  Object? get(ServiceIdentifier id) {
    final String name = _serviceName(id);
    state.calls.add(<Object?>['getService', name]);
    switch (name) {
      case 'INotificationService':
        return _NotificationService(state.calls);
      case 'ILanguageFeaturesService':
        return _LanguageFeaturesService(state);
      case 'IConfigurationService':
        return _ConfigurationService(state);
      case 'IClipboardService':
        return _ClipboardService(state.calls);
      default:
        return null;
    }
  }
}

late _State st;
late _Accessor accessor;

Map<String, Object?> _makeController({
  Object? state,
  String documentValue = 'alpha\nbeta',
  Object? inlineCompletion,
}) {
  st.state = state;
  final _Editor editor = _Editor(st.calls, null);
  final Map<String, Object?> model = <String, Object?>{
    'state': <String, Object?>{'get': () => st.state},
    'next': () => st.calls.add(<Object?>['next']),
    'previous': () => st.calls.add(<Object?>['previous']),
    'trigger': (Object tx, Map<String, Object?> opts) async {
      final Object? provider = opts['provider'];
      st.calls.add(<Object?>[
        'trigger',
        'tx-async',
        <String, Object?>{
          'provider': provider == null ? null : (provider as Map)['id'],
          'explicit': opts['explicit'],
          'changeHint': opts['changeHint'],
        },
      ]);
    },
    'acceptNextWord': () async =>
        st.calls.add(<Object?>['acceptNextWord']),
    'acceptNextLine': () async =>
        st.calls.add(<Object?>['acceptNextLine']),
    'accept': (Object? editor, [Object? alternative]) =>
        st.calls.add(<Object?>['accept', alternative == true]),
    'stop': (String reason, Object tx) =>
        st.calls.add(<Object?>['stop', reason, 'tx-sync']),
    'extractReproSample': () => <String, Object?>{
      'documentValue': documentValue,
      'inlineCompletion': inlineCompletion ?? <String, Object?>{
        'text': 'gamma',
        'range': <String, Object?>{'start': 1, 'end': 2},
      },
    },
  };
  editor.model = model;
  st.model = model;
  st.editor = editor;
  final Map<String, Object?> controller = <String, Object?>{
    'editor': editor,
    'model': <String, Object?>{'get': () => model},
    'playAccessibilitySignal': (Object tx) =>
        st.calls.add(<Object?>['playAccessibilitySignal', 'tx-async']),
    'jump': () => st.calls.add(<Object?>['jump']),
  };
  st.controller = controller;
  return controller;
}

void setUpFakes() {
  st = _State();
  accessor = _Accessor(st);
  cmds.inlineCompletionsGetController = (Object editor) => st.controller;
  cmds.inlineCompletionsGetControllerInFocusedEditorOrParent =
      (Object accessor) => st.controller;
  cmds.inlineCompletionsTransaction = (void Function(Object tx) fn) {
    st.calls.add(<Object?>['transaction']);
    fn(const <String, Object?>{'id': 'tx-sync'});
  };
  cmds.inlineCompletionsAsyncTransaction =
      (Future<void> Function(Object tx) fn) async {
    st.calls.add(<Object?>['asyncTransaction']);
    await fn(const <String, Object?>{'id': 'tx-async'});
    st.calls.add(<Object?>['asyncEnd']);
  };
}

void _replay(String name, List<List<Object?>> actual) {
  final List<List<Object?>> found = (_truth['cases'] as List<Object?>)
      .cast<List<Object?>>()
      .where((List<Object?> c) => c[0] == name)
      .toList();
  expect(found.length, 1, reason: 'truth case $name');
  final List<Object?> truthAsserts =
      ((found.first[1] as Map<String, Object?>)['asserts'] as List<Object?>)
          .cast<List<Object?>>();
  expect(actual.length, truthAsserts.length, reason: '$name assert count');
  for (int i = 0; i < truthAsserts.length; i++) {
    final List<Object?> ta = truthAsserts[i] as List<Object?>;
    final String label = ta[0] as String;
    final String expected = ta[1] as String;
    final Object? value = actual[i][1];
    if (label == 'val') {
      expect(value.toString(), expected, reason: '$name/$label');
    } else {
      Object? expectedValue = jsonDecode(expected);
      if (name == 'moduleRegistration') {
        // The Dart side reads the real registry; only id/weight/when are
        // observable there (primary/secondary are covered by action truth).
        final Map<String, Object?> m = expectedValue as Map<String, Object?>;
        expectedValue = <String, Object?>{
          ...m,
          'keybindings': (m['keybindings'] as List<Object?>)
              .cast<List<Object?>>()
              .map((List<Object?> e) => <Object?>[e[0], e[1], e[4]])
              .toList(),
        };
      }
      expect(_norm(value), equals(_norm(expectedValue)),
          reason: '$name/$label');
    }
  }
}

Map<String, Object?> _actionSnapshot(EditorAction action) {
  final dynamic opts = action.options;
  final Object? rawKb = opts.kbOpts;
  final List<Object?> kbs =
      rawKb == null ? <Object?>[] : (rawKb is List ? rawKb : <Object?>[rawKb]);
  final Object? rawMenus = opts.menuOpts;
  final List<Object?> menus = rawMenus is List ? rawMenus : <Object?>[];
  final dynamic metadata = opts.metadata;
  final Object? args = metadata == null ? null : metadata.args;
  return <String, Object?>{
    'id': action.id,
    'label': action.label,
    'alias': (action as dynamic).alias,
    'precondition': _ser(opts.precondition),
    'primary': kbs
        .map((Object? k) => k == null ? null : (k as dynamic).primary)
        .toList(),
    'weight': kbs
        .map((Object? k) => k == null ? null : (k as dynamic).weight)
        .toList(),
    'kbExpr': kbs
        .map((Object? k) => _ser(k == null ? null : (k as dynamic).kbExpr))
        .toList(),
    'menus': menus.map((Object? m) {
      final dynamic menu = m!;
      return <Object?>[
        menu.menuId.id,
        menu.title,
        menu.group,
        menu.order,
        _ser(menu.when),
      ];
    }).toList(),
    'description': metadata == null ? null : metadata.description,
    'args': args == null
        ? null
        : (args as List<Object?>)
            .map((Object? a) {
              final dynamic arg = a!;
              return <Object?>[arg.name, arg.isOptional, arg.description];
            })
            .toList(),
  };
}

Map<String, Object?> _moduleSnapshot() {
  cmds.ensureRegistered();
  cmds.ensureRegistered();
  final List<Object?> items = KeybindingsRegistry.getDefaultKeybindings();
  final List<Object?> kbs = <Object?>[];
  for (final String id in <String>[
    ids.inlineSuggestCommitId,
    ids.inlineSuggestCommitAlternativeActionId,
    ids.hideInlineCompletionId,
  ]) {
    final Object? item = items.cast<Object?>().firstWhere(
          (Object? i) => (i as dynamic).command == id,
          orElse: () => null,
        );
    kbs.add(<Object?>[
      id,
      item == null ? null : (item as dynamic).weight1,
      _ser(item == null ? null : (item as dynamic).when),
    ]);
  }
  final dynamic desc = cmds.ToggleAlwaysShowInlineSuggestionToolbar().desc;
  final Object? toggled = desc.toggled;
  return <String, Object?>{
    'uri': cmds.providerIdSchemaUri,
    'actions': <EditorAction>[
      cmds.ShowNextInlineSuggestionAction(),
      cmds.ShowPreviousInlineSuggestionAction(),
      cmds.TriggerInlineSuggestionAction(),
      cmds.AcceptNextWordOfInlineCompletion(),
      cmds.AcceptNextLineOfInlineCompletion(),
      cmds.AcceptInlineCompletion(),
      cmds.AcceptInlineCompletionAlternativeAction(),
      cmds.JumpToNextInlineEdit(),
      cmds.HideInlineCompletion(),
      cmds.ToggleInlineCompletionShowCollapsed(),
      cmds.DevExtractReproSample(),
    ].map(_actionSnapshot).toList(),
    'action2': <String, Object?>{
      'id': desc.id,
      'title': desc.title,
      'f1': desc.f1,
      'precondition': _ser(desc.precondition),
      'toggled': _ser(toggled),
      'menu': (desc.menu as List<Object?>)
          .map((Object? m) => <Object?>[
                ((m as Map)['id'] as MenuId).id,
                m['group'],
                m['order'],
              ])
          .toList(),
    },
    'keybindings': kbs,
    'staticIds': <Object?>[
      cmds.ShowNextInlineSuggestionAction.ID,
      cmds.HideInlineCompletion.ID,
      cmds.ToggleInlineCompletionShowCollapsed.ID,
      cmds.ToggleAlwaysShowInlineSuggestionToolbar.ID,
    ],
    'schema': cmds.argsValidator.getJSONSchema(),
  };
}

void main() {
  setUp(setUpFakes);

  test('moduleRegistration', () {
    _replay('moduleRegistration', <List<Object?>>[
      <Object?>['json', _moduleSnapshot()],
    ]);
  });

  test('providerMatcher', () {
    Object provider(String? id, String? extensionId) => id == null
        ? <String, Object?>{}
        : <String, Object?>{
            'providerId': <String, Object?>{
              'toStringWithoutVersion': () => id,
              'extensionId': extensionId,
            },
          };
    _replay('providerMatcher', <List<Object?>>[
      <Object?>['vals', <Object?>[
        cmds.inlineCompletionProviderGetMatcher(provider(null, null)),
        cmds.inlineCompletionProviderGetMatcher(
            provider('myExt.myProvider', 'myExt')),
        cmds.inlineCompletionProviderGetMatcher(
            provider('other', 'publisher.name')),
      ].map((Object? r) => (r as List<Object?>).map((Object? s) => s.toString()).toList()).toList()],
    ]);
  });

  test('triggerNoArgs', () async {
    _makeController();
    await cmds.TriggerInlineSuggestionAction().run(accessor, st.editor as Object, null);
    _replay('triggerNoArgs', <List<Object?>>[
      <Object?>['json', st.calls],
    ]);
  });

  test('triggerExplicitFalseAndChangeHint', () async {
    _makeController();
    await cmds.TriggerInlineSuggestionAction().run(
        accessor, st.editor as Object, <String, Object?>{
      'explicit': false,
      'changeHintData': <String, Object?>{'line': 3},
    });
    _replay('triggerExplicitFalseAndChangeHint', <List<Object?>>[
      <Object?>['json', st.calls],
    ]);
  });

  test('triggerProviderMatch', () async {
    _makeController();
    st.providers = <Object?>[
      <String, Object?>{
        'id': 'wrong',
        'providerId': <String, Object?>{
          'toStringWithoutVersion': () => 'wrong',
          'extensionId': 'wrong',
        },
      },
      <String, Object?>{
        'id': 'right',
        'providerId': <String, Object?>{
          'toStringWithoutVersion': () => 'myExt.provider',
          'extensionId': 'myExt',
        },
      },
    ];
    await cmds.TriggerInlineSuggestionAction().run(
        accessor, st.editor as Object, <String, Object?>{'providerId': 'myExt:*'});
    _replay('triggerProviderMatch', <List<Object?>>[
      <Object?>['json', st.calls],
    ]);
  });

  test('triggerProviderNoMatch', () async {
    _makeController();
    st.providers = <Object?>[
      <String, Object?>{
        'id': 'only',
        'providerId': <String, Object?>{
          'toStringWithoutVersion': () => 'only',
          'extensionId': 'only',
        },
      },
    ];
    await cmds.TriggerInlineSuggestionAction()
        .run(accessor, st.editor as Object, <String, Object?>{'providerId': 'missing'});
    _replay('triggerProviderNoMatch', <List<Object?>>[
      <Object?>['json', st.calls],
    ]);
  });

  test('triggerNotifyNoResult', () async {
    _makeController(state: null);
    await cmds.TriggerInlineSuggestionAction().run(
        accessor, st.editor as Object, <String, Object?>{'showNoResultNotification': true});
    _replay('triggerNotifyNoResult', <List<Object?>>[
      <Object?>['json', st.calls],
    ]);
  });

  test('triggerNotifySuppressedByState', () async {
    _makeController(state: <String, Object?>{'kind': 'ghostText'});
    await cmds.TriggerInlineSuggestionAction().run(
        accessor, st.editor as Object, <String, Object?>{'showNoResultNotification': true});
    _replay('triggerNotifySuppressedByState', <List<Object?>>[
      <Object?>['json', st.calls],
    ]);
  });

  test('triggerInvalidArgsThrow', () async {
    _makeController();
    String? error;
    try {
      await cmds.TriggerInlineSuggestionAction()
          .run(accessor, st.editor as Object, 'not-an-object');
    } catch (e) {
      error = e.toString().replaceFirst('Exception: ', '');
    }
    _replay('triggerInvalidArgsThrow', <List<Object?>>[
      <Object?>['json', <String, Object?>{'error': error, 'calls': st.calls}],
    ]);
  });

  test('navigationAndAcceptance', () async {
    _makeController();
    await cmds.ShowNextInlineSuggestionAction().run(accessor, st.editor as Object, null);
    await cmds.ShowPreviousInlineSuggestionAction().run(accessor, st.editor as Object, null);
    await cmds.AcceptNextWordOfInlineCompletion().run(accessor, st.editor as Object, null);
    await cmds.AcceptNextLineOfInlineCompletion().run(accessor, st.editor as Object, null);
    await cmds.AcceptInlineCompletion().run(accessor, st.editor as Object, null);
    await cmds.AcceptInlineCompletionAlternativeAction()
        .run(accessor, st.editor as Object, null);
    await cmds.JumpToNextInlineEdit().run(accessor, st.editor as Object, null);
    await cmds.HideInlineCompletion().run(accessor, st.editor as Object, null);
    _replay('navigationAndAcceptance', <List<Object?>>[
      <Object?>['json', st.calls],
    ]);
  });

  test('noControllerActions', () async {
    st.controller = null;
    final _Editor editor = _Editor(st.calls, null);
    for (final EditorAction Function() ctor in <EditorAction Function()>[
      cmds.ShowNextInlineSuggestionAction.new,
      cmds.ShowPreviousInlineSuggestionAction.new,
      cmds.AcceptNextWordOfInlineCompletion.new,
      cmds.AcceptNextLineOfInlineCompletion.new,
      cmds.AcceptInlineCompletion.new,
      cmds.AcceptInlineCompletionAlternativeAction.new,
      cmds.JumpToNextInlineEdit.new,
      cmds.HideInlineCompletion.new,
    ]) {
      final Object? result = ctor().run(accessor, editor, null);
      if (result is Future<void>) await result;
    }
    _replay('noControllerActions', <List<Object?>>[
      <Object?>['json', st.calls],
    ]);
  });

  test('toggleCollapsed', () async {
    final cmds.ToggleInlineCompletionShowCollapsed action =
        cmds.ToggleInlineCompletionShowCollapsed();
    await action.run(accessor, _Editor(st.calls, null), null);
    await action.run(accessor, _Editor(st.calls, null), null);
    st.config['editor.inlineSuggest.edits.showCollapsed'] = null;
    await action.run(accessor, _Editor(st.calls, null), null);
    _replay('toggleCollapsed', <List<Object?>>[
      <Object?>[
        'json',
        <String, Object?>{
          'calls': st.calls,
          'config': <String, Object?>{
            for (final MapEntry<String, Object?> e in st.config.entries)
              if (e.value != null) e.key: e.value,
          },
        },
      ],
    ]);
  });

  test('toggleToolbar', () async {
    final cmds.ToggleAlwaysShowInlineSuggestionToolbar action =
        cmds.ToggleAlwaysShowInlineSuggestionToolbar();
    await action.run(accessor);
    await action.run(accessor);
    st.config['editor.inlineSuggest.showToolbar'] = 'unknown';
    await action.run(accessor);
    _replay('toggleToolbar', <List<Object?>>[
      <Object?>['json', <String, Object?>{'calls': st.calls, 'config': st.config}],
    ]);
  });

  test('devExtractRepro', () async {
    _makeController(
      documentValue: 'first\nsecond',
      inlineCompletion: <String, Object?>{'text': 'a"b', 'n': 1},
    );
    final Object? result = await cmds.DevExtractReproSample()
        .run(accessor, st.editor as Object, null);
    final String repro = (result as Map)['reproCase'] as String;
    _replay('devExtractRepro', <List<Object?>>[
      <Object?>['json', <String, Object?>{'result': result, 'calls': st.calls}],
      <Object?>['val', repro],
    ]);
  });

  test('devExtractReproNoModel', () async {
    final Object? result = await cmds.DevExtractReproSample()
        .run(accessor, _Editor(st.calls, null), null);
    _replay('devExtractReproNoModel', <List<Object?>>[
      <Object?>[
        'json',
        <String, Object?>{'result': result, 'calls': st.calls},
      ],
    ]);
  });

  test('keyboard constants match TS truth', () {
    expect(KeyMod.Alt | KeyCode.BracketRight, 606);
    expect(KeyMod.Alt | KeyCode.BracketLeft, 604);
    expect(KeyMod.CtrlCmd | KeyCode.RightArrow, 2065);
    expect(KeyMod.Shift | KeyCode.Tab, 1026);
    expect(KeyMod.Shift | KeyCode.Escape, 1033);
  });
}
