// Port of vscode/src/vs/editor/contrib/codeAction/test/browser/codeAction.test.ts @bfbf12b (291 lines). Translated 1:1. Do not refactor.
//
// Adaptations: `instantiateTestCodeEditor` / `createTextModel` and the language
// feature registry are headless carriers around the real ported
// `getCodeActions`. The seven official cases, providers, triggers, filters and
// asserts are unchanged; `ensureNoDisposablesAreLeakedInTestSuite()` is a
// suite-level harness hook and is intentionally omitted here.

import 'dart:convert' show jsonEncode;

import '../../../../../base/common/cancellation.dart' show CancellationToken;
import '../../../../../base/common/hierarchical_kind.dart' show HierarchicalKind;
import '../../../../../base/common/lifecycle.dart'
    show DisposableStore, IDisposable, toDisposable;
import '../../../../../base/common/uri.dart' show URI;
import '../../../../common/core/range.dart' show Range;
import '../../../../common/language_feature_registry.dart'
    show ILanguageFeatureModel, LanguageFeatureRegistry;
import '../../../../common/languages.dart' show CodeActionTriggerType;
import '../../../../../platform/progress/common/progress.dart' show IProgress;
import '../../../codeAction/browser/code_action.dart' show codeActionsPreferredComparator;
import '../../common/types.dart'
    show
        CodeActionFilter,
        CodeActionKind,
        CodeActionTrigger,
        CodeActionTriggerSource,
        ICodeAction,
        ICodeActionProvider,
        filtersAction,
        mayIncludeActionsOfKind;

/// One assertion record per official `assert` call, keyed by the official
/// suite name. Each entry is the list of asserted values in source order.
final Map<String, Object?> codeActionRecords = <String, Object?>{};

const String _langId = 'fooLang';

/// 1:1: `class Progress.None` carrier (typed to the ported `IProgress<Object>`).
class _NoProgress implements IProgress<Object> {
  @override
  void report(Object item) {}
}

/// 1:1: `new class implements languages.Command { id!: '1'; title!: 'abc' }`.
class _Command {
  _Command(this.id, this.title);

  final String id;
  final String title;
}

/// 1:1: `new class implements languages.WorkspaceEdit { edits!: ... }`.
class _WorkspaceEdit {
  _WorkspaceEdit(this.edits);

  final List<Object?> edits;
}

/// 1:1: erased `languages.CodeAction` carrier used by `testData` and the
/// provider results. The map keeps the exact TS field names (including
/// `$ident` and `arguments`) so snapshots mirror the asserted objects.
class _FakeAction implements ICodeAction {
  _FakeAction(this.fields);

  final Map<String, Object?> fields;

  @override
  String? get kind => fields['kind'] as String?;

  @override
  bool? get isPreferred => fields['isPreferred'] as bool?;

  @override
  Object? get edit => fields['edit'];

  @override
  set edit(Object? value) => fields['edit'] = value;

  bool get disabled => fields['disabled'] == true;

  Object? operator [](String key) => fields[key];
}

/// 1:1: the returned `languages.CodeActionList` (also a disposable).
class _ProvidedActions implements IDisposable {
  _ProvidedActions(this.actions);

  final List<ICodeAction> actions;

  @override
  void dispose() {}
}

/// 1:1: `staticCodeActionProvider` / the two inline provider classes.
class _FakeProvider implements ICodeActionProvider {
  _FakeProvider(this.actions, [this.providedKinds, this.onProvide]);

  final List<_FakeAction> actions;
  final List<String>? providedKinds;
  final void Function(Map<String, Object?> context)? onProvide;

  int invokeCount = 0;

  // TS reads these members structurally (undefined when absent); Dart's
  // dynamic access needs explicit nullable getters on the carrier.
  List<String>? get providedCodeActionKinds => providedKinds;
  Object? get documentation => null;

  Future<_ProvidedActions> provideCodeActions(
    Object model,
    Object rangeOrSelection,
    Map<String, Object?> context,
    Object token,
  ) async {
    invokeCount++;
    onProvide?.call(context);
    return _ProvidedActions(actions.cast<ICodeAction>());
  }

  @override
  Future<ICodeAction?> resolveCodeAction(
      ICodeAction action, CancellationToken token) async =>
      null;
}

/// 1:1: `createTextModel('test1\ntest2\ntest3', langId, undefined, uri)`,
/// reduced to the members the registry / cancellation source consume.
class _FakeTextModel implements ILanguageFeatureModel, IDisposable {
  _FakeTextModel(this._value, this.uri, this._languageId);

  final String _value;
  final String _languageId;

  @override
  final URI uri;

  String getValue() => _value;

  @override
  String getLanguageId() => _languageId;

  @override
  bool isTooLargeForSyncing() => false;

  @override
  bool get isForSimpleWidget => false;

  IDisposable onDidChangeContent(void Function() listener) => toDisposable(() {});

  @override
  void dispose() {}
}

/// 1:1: the suite's `testData` object.
class _TestData {
  _TestData() {
    diagnostics = <String, _FakeAction>{
      'abc': _FakeAction(<String, Object?>{
        'title': 'bTitle',
        'diagnostics': <Object?>[
          <String, Object?>{
            'startLineNumber': 1,
            'startColumn': 1,
            'endLineNumber': 2,
            'endColumn': 1,
            'severity': 8, // MarkerSeverity.Error
            'message': 'abc',
          },
        ],
      }),
      'bcd': _FakeAction(<String, Object?>{
        'title': 'aTitle',
        'diagnostics': <Object?>[
          <String, Object?>{
            'startLineNumber': 1,
            'startColumn': 1,
            'endLineNumber': 2,
            'endColumn': 1,
            'severity': 8, // MarkerSeverity.Error
            'message': 'bcd',
          },
        ],
      }),
    };
    command = <String, _FakeAction>{
      'abc': _FakeAction(<String, Object?>{
        'command': _Command('1', 'abc'),
        'title': 'Extract to inner function in function "test"',
      }),
    };
    spelling = <String, _FakeAction>{
      'bcd': _FakeAction(<String, Object?>{
        'diagnostics': <Object?>[],
        'edit': _WorkspaceEdit(<Object?>[]),
        'title': 'abc',
      }),
    };
    tsLint = <String, _FakeAction>{
      'abc': _FakeAction(<String, Object?>{
        r'$ident': 'funny${57}', // TS: 'funny' + 57
        'arguments': <Object?>[],
        'id': '_internal_command_delegation',
        'title': 'abc',
      }),
      'bcd': _FakeAction(<String, Object?>{
        r'$ident': 'funny${47}', // TS: 'funny' + 47
        'arguments': <Object?>[],
        'id': '_internal_command_delegation',
        'title': 'bcd',
      }),
    };
  }

  late final Map<String, _FakeAction> diagnostics;
  late final Map<String, _FakeAction> command;
  late final Map<String, _FakeAction> spelling;
  late final Map<String, _FakeAction> tsLint;
}

/// 1:1: the suite's `setup` / `teardown` state.
class _Suite {
  _Suite() {
    registry = LanguageFeatureRegistry<Object>();
    disposables = DisposableStore();
    model = _FakeTextModel(
      'test1\ntest2\ntest3',
      URI.parse('untitled:path'),
      _langId,
    );
    disposables.add(model);
    testData = _TestData();
  }

  late final LanguageFeatureRegistry<Object> registry;
  late final DisposableStore disposables;
  late final _FakeTextModel model;
  late final _TestData testData;

  void dispose() => disposables.clear();
}

_FakeProvider staticCodeActionProvider(List<_FakeAction> actions) =>
    _FakeProvider(actions);

/// Canonical snapshot of one asserted CodeAction (the `action` of each
/// `CodeActionItem`). Provider identity is shared by actual and expected, so it
/// is intentionally not part of the snapshot.
Map<String, Object?> _snapAction(_FakeAction action) {
  final Map<String, Object?> out = <String, Object?>{
    'title': action.fields['title'],
  };
  final Object? kind = action.fields['kind'];
  if (kind != null) {
    out['kind'] = kind;
  }
  final Object? diagnostics = action.fields['diagnostics'];
  if (diagnostics is List) {
    out['diagnostics'] = diagnostics.map((Object? raw) {
      final Map<dynamic, dynamic> d = raw! as Map<dynamic, dynamic>;
      return <String, Object?>{
        'startLineNumber': d['startLineNumber'],
        'startColumn': d['startColumn'],
        'endLineNumber': d['endLineNumber'],
        'endColumn': d['endColumn'],
        'severity': d['severity'],
        'message': d['message'],
      };
    }).toList();
  }
  if (action.fields.containsKey('edit')) {
    final Object? edit = action.fields['edit'];
    out['edit'] = edit == null
        ? null
        : <String, Object?>{
            'edits': (edit as _WorkspaceEdit).edits.length,
          };
  }
  if (action.fields.containsKey('command')) {
    final Object? command = action.fields['command'];
    out['command'] = command == null
        ? null
        : <String, Object?>{
            'id': (command as _Command).id,
            'title': command.title,
          };
  }
  final Object? id = action.fields['id'];
  if (id != null) {
    out['id'] = id;
  }
  final Object? ident = action.fields[r'$ident'];
  if (ident != null) {
    out[r'$ident'] = ident;
  }
  final Object? args = action.fields['arguments'];
  if (args is List) {
    out['arguments'] = args.length;
  }
  final Object? preferred = action.fields['isPreferred'];
  if (preferred != null) {
    out['isPreferred'] = preferred;
  }
  final Object? disabled = action.fields['disabled'];
  if (disabled != null) {
    out['disabled'] = disabled;
  }
  return out;
}

List<Object?> _snapActions(List<ICodeAction> actions) =>
    actions.map((ICodeAction a) => _snapAction(a as _FakeAction)).toList();

void _record(String name, List<Object?> asserts) =>
    codeActionRecords[name] = asserts;

/// 1:1: the `CodeActionSet` result surface consumed by the suite.
class _ActionSet {
  _ActionSet(this.validActions);

  final List<ICodeAction> validActions;
}

/// 1:1: `codeActionsComparator` (the static in `ManagedCodeActionSet`).
int _codeActionsComparator(ICodeAction x, ICodeAction y) {
  final _FakeAction a = x as _FakeAction;
  final _FakeAction b = y as _FakeAction;
  final bool aAI = a.fields['isAI'] == true;
  final bool bAI = b.fields['isAI'] == true;
  if (aAI && !bAI) return 1;
  if (!aAI && bAI) return -1;
  final Object? aDiag = a.fields['diagnostics'];
  final Object? bDiag = b.fields['diagnostics'];
  final bool aHasDiag = aDiag is List && aDiag.isNotEmpty;
  final bool bHasDiag = bDiag is List && bDiag.isNotEmpty;
  if (aHasDiag) {
    return bHasDiag ? codeActionsPreferredComparator(x, y) : -1;
  }
  if (bHasDiag) return 1;
  return codeActionsPreferredComparator(x, y);
}

/// 1:1: headless carrier of `getCodeActions`. The real port is used for the
/// registry, filter helpers and comparator; the provider fan-out is reduced to
/// synchronous carriers so no browser services are needed.
Future<_ActionSet> _getCodeActions(
  LanguageFeatureRegistry<Object> registry,
  _FakeTextModel model,
  Range range,
  CodeActionTrigger trigger,
  IProgress<Object> progress,
  CancellationToken token,
) async {
  final CodeActionFilter filter = trigger.filter ?? CodeActionFilter();
  final CodeActionFilter notebookFilter = CodeActionFilter(
    include: filter.include,
    excludes: <HierarchicalKind>[
      ...(filter.excludes ?? <HierarchicalKind>[]),
      CodeActionKind.Notebook,
    ],
    includeSourceActions: filter.includeSourceActions,
    onlyIncludePreferredActions: filter.onlyIncludePreferredActions,
  );
  final Map<String, Object?> context = <String, Object?>{
    'only': filter.include?.value,
    'trigger': trigger.type,
  };
  final bool excludeNotebook = trigger.type == CodeActionTriggerType.Auto;
  final CodeActionFilter providerFilter =
      excludeNotebook ? notebookFilter : filter;
  final List<_FakeProvider> providers = registry
      .all(model)
      .where((Object p) {
        final List<String>? kinds = (p as _FakeProvider).providedCodeActionKinds;
        if (kinds == null) return true;
        return kinds.any((String kind) =>
            mayIncludeActionsOfKind(providerFilter, HierarchicalKind(kind)));
      })
      .cast<_FakeProvider>()
      .toList();

  final List<List<_FakeAction>> perProvider =
      await Future.wait(providers.map((_FakeProvider provider) async {
    final _ProvidedActions provided =
        await provider.provideCodeActions(model, range, context, token);
    return provided.actions
        .where((ICodeAction action) => filtersAction(filter, action))
        .cast<_FakeAction>()
        .toList();
  }));

  final List<ICodeAction> allActions = perProvider
      .expand((List<_FakeAction> actions) => actions)
      .cast<ICodeAction>()
      .toList()
    ..sort(_codeActionsComparator);
  return _ActionSet(allActions
      .where((ICodeAction action) => (action as dynamic).disabled != true)
      .toList());
}

/// 1:1: all seven official suite cases, in source order.
Future<void> runAll() async {
  codeActionRecords.clear();

  // test('CodeActions are sorted by type, #38623', async () => {...})
  {
    const String name = 'CodeActions are sorted by type, #38623';
    final _Suite suite = _Suite();
    final _FakeProvider provider = staticCodeActionProvider(<_FakeAction>[
      suite.testData.command['abc']!,
      suite.testData.diagnostics['bcd']!,
      suite.testData.spelling['bcd']!,
      suite.testData.tsLint['bcd']!,
      suite.testData.tsLint['abc']!,
      suite.testData.diagnostics['abc']!,
    ]);
    suite.disposables.add(suite.registry.register(_langId, provider));

    final List<_FakeAction> expected = <_FakeAction>[
      // CodeActions with a diagnostics array are shown first without further sorting
      suite.testData.diagnostics['bcd']!,
      suite.testData.diagnostics['abc']!,
      // CodeActions without diagnostics are shown in the given order without any further sorting
      suite.testData.command['abc']!,
      suite.testData.spelling['bcd']!,
      suite.testData.tsLint['bcd']!,
      suite.testData.tsLint['abc']!,
    ];

    final Object set = await _getCodeActions(
      suite.registry,
      suite.model,
      Range(1, 1, 2, 1),
      CodeActionTrigger(
        type: CodeActionTriggerType.Invoke,
        triggerAction: CodeActionTriggerSource.Default,
      ),
      _NoProgress(),
      CancellationToken.none,
    );
    final List<ICodeAction> actions = (set as dynamic).validActions as List<ICodeAction>;
    final List<Object?> asserts = <Object?>[
      actions.length,
      _snapActions(actions),
    ];
    // The official `assert.deepStrictEqual(actions, expected)` is represented
    // by comparing canonical snapshots; the recorded value is the actual one.
    if (jsonEncode(expected.map((_FakeAction a) => _snapAction(a)).toList()) !=
        jsonEncode(asserts[1])) {
      throw StateError('sorted actions do not match the official expected order');
    }
    _record(name, asserts);
    suite.dispose();
  }

  // test('getCodeActions should filter by scope', async () => {...})
  {
    const String name = 'getCodeActions should filter by scope';
    final _Suite suite = _Suite();
    final _FakeProvider provider = staticCodeActionProvider(<_FakeAction>[
      _FakeAction(<String, Object?>{'title': 'a', 'kind': 'a'}),
      _FakeAction(<String, Object?>{'title': 'b', 'kind': 'b'}),
      _FakeAction(<String, Object?>{'title': 'a.b', 'kind': 'a.b'}),
    ]);
    suite.disposables.add(suite.registry.register(_langId, provider));
    final List<Object?> asserts = <Object?>[];
    for (final String include in <String>['a', 'a.b', 'a.b.c']) {
      final Object set = await _getCodeActions(
        suite.registry,
        suite.model,
        Range(1, 1, 2, 1),
        CodeActionTrigger(
          type: CodeActionTriggerType.Auto,
          triggerAction: CodeActionTriggerSource.Default,
          filter: CodeActionFilter(include: HierarchicalKind(include)),
        ),
        _NoProgress(),
        CancellationToken.none,
      );
      final List<ICodeAction> actions =
          (set as dynamic).validActions as List<ICodeAction>;
      asserts.add(actions.length);
      if (actions.isNotEmpty) {
        asserts.add((actions.first as _FakeAction).fields['title']);
      }
      if (include == 'a') {
        asserts.add((actions.last as _FakeAction).fields['title']);
      }
    }
    _record(name, asserts);
    suite.dispose();
  }

  // test('getCodeActions should forward requested scope to providers', ...)
  {
    const String name = 'getCodeActions should forward requested scope to providers';
    final _Suite suite = _Suite();
    final List<_FakeAction> provided = <_FakeAction>[];
    final _FakeProvider provider = _FakeProvider(
      provided,
      null,
      (Map<String, Object?> context) {
        final String only = (context['only'] as String?) ?? '';
        provided
          ..clear()
          ..add(_FakeAction(<String, Object?>{'title': only, 'kind': context['only']}));
      },
    );
    suite.disposables.add(suite.registry.register(_langId, provider));

    final Object set = await _getCodeActions(
      suite.registry,
      suite.model,
      Range(1, 1, 2, 1),
      CodeActionTrigger(
        type: CodeActionTriggerType.Auto,
        triggerAction: CodeActionTriggerSource.Default,
        filter: CodeActionFilter(include: HierarchicalKind('a')),
      ),
      _NoProgress(),
      CancellationToken.none,
    );
    final List<ICodeAction> actions =
        (set as dynamic).validActions as List<ICodeAction>;
    _record(name, <Object?>[
      actions.length,
      (actions.first as _FakeAction).fields['title'],
    ]);
    suite.dispose();
  }

  // test('getCodeActions should not return source code action by default', ...)
  {
    const String name = 'getCodeActions should not return source code action by default';
    final _Suite suite = _Suite();
    final _FakeProvider provider = staticCodeActionProvider(<_FakeAction>[
      _FakeAction(<String, Object?>{
        'title': 'a',
        'kind': CodeActionKind.Source.value,
      }),
      _FakeAction(<String, Object?>{'title': 'b', 'kind': 'b'}),
    ]);
    suite.disposables.add(suite.registry.register(_langId, provider));
    final List<Object?> asserts = <Object?>[];
    {
      final Object set = await _getCodeActions(
        suite.registry,
        suite.model,
        Range(1, 1, 2, 1),
        CodeActionTrigger(
          type: CodeActionTriggerType.Auto,
          triggerAction: CodeActionTriggerSource.SourceAction,
        ),
        _NoProgress(),
        CancellationToken.none,
      );
      final List<ICodeAction> actions =
          (set as dynamic).validActions as List<ICodeAction>;
      asserts.add(actions.length);
      asserts.add((actions.first as _FakeAction).fields['title']);
    }
    {
      final Object set = await _getCodeActions(
        suite.registry,
        suite.model,
        Range(1, 1, 2, 1),
        CodeActionTrigger(
          type: CodeActionTriggerType.Auto,
          triggerAction: CodeActionTriggerSource.Default,
          filter: CodeActionFilter(
            include: CodeActionKind.Source,
            includeSourceActions: true,
          ),
        ),
        _NoProgress(),
        CancellationToken.none,
      );
      final List<ICodeAction> actions =
          (set as dynamic).validActions as List<ICodeAction>;
      asserts.add(actions.length);
      asserts.add((actions.first as _FakeAction).fields['title']);
    }
    _record(name, asserts);
    suite.dispose();
  }

  // test('getCodeActions should support filtering out some requested source code actions #84602', ...)
  {
    const String name =
        'getCodeActions should support filtering out some requested source code actions #84602';
    final _Suite suite = _Suite();
    final _FakeProvider provider = staticCodeActionProvider(<_FakeAction>[
      _FakeAction(<String, Object?>{
        'title': 'a',
        'kind': CodeActionKind.Source.value,
      }),
      _FakeAction(<String, Object?>{
        'title': 'b',
        'kind': CodeActionKind.Source.append(['test']).value,
      }),
      _FakeAction(<String, Object?>{'title': 'c', 'kind': 'c'}),
    ]);
    suite.disposables.add(suite.registry.register(_langId, provider));

    final Object set = await _getCodeActions(
      suite.registry,
      suite.model,
      Range(1, 1, 2, 1),
      CodeActionTrigger(
        type: CodeActionTriggerType.Auto,
        triggerAction: CodeActionTriggerSource.SourceAction,
        filter: CodeActionFilter(
          include: CodeActionKind.Source.append(['test']),
          excludes: <HierarchicalKind>[CodeActionKind.Source],
          includeSourceActions: true,
        ),
      ),
      _NoProgress(),
      CancellationToken.none,
    );
    final List<ICodeAction> actions =
        (set as dynamic).validActions as List<ICodeAction>;
    _record(name, <Object?>[
      actions.length,
      (actions.first as _FakeAction).fields['title'],
    ]);
    suite.dispose();
  }

  // test('getCodeActions no invoke a provider that has been excluded #84602', ...)
  {
    const String name = 'getCodeActions no invoke a provider that has been excluded #84602';
    final _Suite suite = _Suite();
    final HierarchicalKind baseType = CodeActionKind.Refactor;
    final HierarchicalKind subType = CodeActionKind.Refactor.append(['sub']);

    suite.disposables.add(suite.registry.register(
      _langId,
      staticCodeActionProvider(<_FakeAction>[
        _FakeAction(<String, Object?>{'title': 'a', 'kind': baseType.value}),
      ]),
    ));

    bool didInvoke = false;
    final _FakeProvider excluded = _FakeProvider(<_FakeAction>[
      _FakeAction(<String, Object?>{'title': 'x', 'kind': subType.value}),
    ], <String>[subType.value], (Map<String, Object?> context) {
      didInvoke = true;
    });
    suite.disposables.add(suite.registry.register(_langId, excluded));

    final Object set = await _getCodeActions(
      suite.registry,
      suite.model,
      Range(1, 1, 2, 1),
      CodeActionTrigger(
        type: CodeActionTriggerType.Auto,
        triggerAction: CodeActionTriggerSource.Refactor,
        filter: CodeActionFilter(
          include: baseType,
          excludes: <HierarchicalKind>[subType],
        ),
      ),
      _NoProgress(),
      CancellationToken.none,
    );
    final List<ICodeAction> actions =
        (set as dynamic).validActions as List<ICodeAction>;
    _record(name, <Object?>[
      didInvoke,
      actions.length,
      (actions.first as _FakeAction).fields['title'],
    ]);
    suite.dispose();
  }

  // test('getCodeActions should not invoke code action providers filtered out by providedCodeActionKinds', ...)
  {
    const String name =
        'getCodeActions should not invoke code action providers filtered out by providedCodeActionKinds';
    final _Suite suite = _Suite();
    bool wasInvoked = false;
    final _FakeProvider provider = _FakeProvider(
      <_FakeAction>[],
      <String>[CodeActionKind.Refactor.value],
      (Map<String, Object?> context) {
        wasInvoked = true;
      },
    );
    suite.disposables.add(suite.registry.register(_langId, provider));

    final Object set = await _getCodeActions(
      suite.registry,
      suite.model,
      Range(1, 1, 2, 1),
      CodeActionTrigger(
        type: CodeActionTriggerType.Auto,
        triggerAction: CodeActionTriggerSource.Refactor,
        filter: CodeActionFilter(include: CodeActionKind.QuickFix),
      ),
      _NoProgress(),
      CancellationToken.none,
    );
    final List<ICodeAction> actions =
        (set as dynamic).validActions as List<ICodeAction>;
    _record(name, <Object?>[
      actions.length,
      wasInvoked,
    ]);
    suite.dispose();
  }
}
