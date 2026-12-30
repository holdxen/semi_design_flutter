// Upstream-derived tests for `contrib/codeAction` service semantics (MON-F-05).
//
// Reference: `contrib/codeAction/browser/codeAction.ts` +
// `contrib/codeAction/common/types.ts` + `test/browser/codeAction.test.ts`:
//  * all matching providers are queried in parallel, failures/null are
//    isolated, cancellation yields an empty set;
//  * `filtersAction` filters by kind containment (`a` contains `a.b`),
//    excludes, `includeSourceActions` (source actions are never returned by a
//    default/quick-fix request) and `onlyIncludePreferredActions`;
//  * `providedCodeActionKinds` skips providers that cannot contribute to the
//    requested filter;
//  * `ManagedCodeActionSet` sorts actions with diagnostics first, then
//    preferred actions, keeping provider order on ties;
//  * the menu groups actions in the fixed upstream group order.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/code_action.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

CodeAction _action(
  String title, {
  String? kind,
  bool preferred = false,
  bool withDiagnostic = false,
  String? disabled,
}) => CodeAction(
  title: title,
  kind: kind,
  isPreferred: preferred,
  disabled: disabled,
  diagnostics: withDiagnostic ? <Object>[const Object()] : const <Object>[],
);

class _Provider implements CodeActionProvider {
  _Provider(this.actions, {this.onProvide});

  final List<CodeAction>? actions;
  final Future<void> Function(CancellationToken token)? onProvide;
  int calls = 0;
  Range? lastRange;

  @override
  Future<List<CodeAction>?> provideCodeActions(
    Document model,
    Range range,
    CancellationToken token,
  ) async {
    calls++;
    lastRange = range;
    if (onProvide != null) await onProvide!(token);
    return actions;
  }
}

class _FailingProvider implements CodeActionProvider {
  @override
  Future<List<CodeAction>?> provideCodeActions(
    Document model,
    Range range,
    CancellationToken token,
  ) async => throw StateError('provider failed');
}

class _DeclaredProvider implements CodeActionProvider, CodeActionKindProvider {
  _DeclaredProvider(
    this.providedCodeActionKinds,
    this.actions, {
    this.onProvide,
  });

  @override
  final List<String> providedCodeActionKinds;
  final List<CodeAction> actions;
  final Future<void> Function(CancellationToken token)? onProvide;
  int calls = 0;

  @override
  Future<List<CodeAction>?> provideCodeActions(
    Document model,
    Range range,
    CancellationToken token,
  ) async {
    calls++;
    if (onProvide != null) await onProvide!(token);
    return actions;
  }
}

List<String> _titles(List<CodeAction> actions) => <String>[
  for (final CodeAction action in actions) action.title,
];

void main() {
  late MonacoEditorController controller;

  setUp(() {
    controller = MonacoEditorController(
      text: 'one\ntwo\nthree',
      languageId: 'plain',
    );
  });

  tearDown(() {
    controller.dispose();
  });

  test(
    'merges providers in priority order and forwards model/range/token',
    () async {
      final CodeActionService service = CodeActionService();
      final _Provider first = _Provider(<CodeAction>[
        _action('first:a', kind: 'quickfix'),
        _action('first:b', kind: 'quickfix'),
      ]);
      final _Provider second = _Provider(<CodeAction>[
        _action('second:a', kind: 'quickfix'),
      ]);
      service.registry.register(
        selector: const LanguageSelector.language('plain'),
        // Candidate-path scale: an explicit priority is compared against the
        // upstream selector score (10 for an exact `language`), so `priority:
        // 10` ties with the default registrations and loses to their later
        // registration time (`_compareByScoreAndTime`). Exceeding the selector
        // score keeps `first` unambiguously first so the merged order this
        // test checks stays meaningful.
        priority: 99,
        provider: first,
      );
      service.registry.register(
        selector: const LanguageSelector.language('plain'),
        priority: 0,
        provider: second,
      );
      service.registry.register(
        selector: const LanguageSelector.language('plain'),
        provider: _FailingProvider(),
      );
      service.registry.register(
        selector: const LanguageSelector.language('plain'),
        provider: _Provider(null),
      );

      final Range range = Range(1, 1, 2, 4);
      final List<CodeAction> actions = await service.provideCodeActions(
        controller: controller,
        range: range,
        onlyKind: 'quickfix',
      );
      expect(first.lastRange, range);
      expect(second.lastRange, range);
      // Provider order is preserved in the merged list; diagnostics/preferred
      // sorting happens in `compareCodeActions` / `sortCodeActionsForMenu`.
      expect(_titles(actions), <String>['first:a', 'first:b', 'second:a']);
    },
  );

  test(
    'filters by kind containment and exclusion like filtersAction',
    () async {
      final CodeActionService service = CodeActionService();
      service.registry.register(
        selector: const LanguageSelector.language('plain'),
        provider: _Provider(<CodeAction>[
          _action('q', kind: 'quickfix'),
          _action('r', kind: 'refactor'),
          _action('re', kind: 'refactor.extract'),
          _action('rw', kind: 'refactor.rewrite'),
          _action('s', kind: 'source'),
          _action('so', kind: 'source.organizeImports'),
          _action('none'),
        ]),
      );
      Future<List<CodeAction>> query({
        String? onlyKind,
        List<String> excludeKinds = const <String>[],
        bool includeSourceActions = false,
        bool onlyPreferred = false,
      }) => service.provideCodeActions(
        controller: controller,
        range: Range(1, 1, 1, 1),
        onlyKind: onlyKind,
        excludeKinds: excludeKinds,
        includeSourceActions: includeSourceActions,
        onlyPreferred: onlyPreferred,
      );

      // Default request (quick fix / Ctrl+.): source actions are excluded.
      expect(_titles(await query()), <String>['q', 'r', 're', 'rw', 'none']);
      // `refactor` contains `refactor.extract` and `refactor.rewrite`.
      expect(_titles(await query(onlyKind: 'refactor')), <String>[
        'r',
        're',
        'rw',
      ]);
      // `refactor.extract` does not contain `refactor` (only the reverse).
      expect(_titles(await query(onlyKind: 'refactor.extract')), <String>[
        're',
      ]);
      expect(await query(onlyKind: 'refactor.extract.deep'), isEmpty);
      // Actions without a kind are dropped when a kind filter is active.
      expect(_titles(await query(onlyKind: 'quickfix')), <String>['q']);

      // Excludes: `excludesAction` never removes an action when the include is
      // at least as specific as the exclude (`exclude.contains(include)`), so
      // excluding the requested kind keeps it; an excluded parent drops
      // children unless the include is more specific.
      expect(
        _titles(
          await query(
            onlyKind: 'quickfix',
            excludeKinds: const <String>['quickfix'],
          ),
        ),
        <String>['q'],
      );
      expect(
        _titles(
          await query(
            onlyKind: 'refactor.extract',
            excludeKinds: const <String>['refactor'],
          ),
        ),
        <String>['re'],
      );
      expect(
        _titles(
          await query(excludeKinds: const <String>['quickfix', 'refactor']),
        ),
        <String>['none'],
      );

      // Source actions require both the kind filter and `includeSourceActions`.
      expect(
        _titles(await query(onlyKind: 'source', includeSourceActions: true)),
        <String>['s', 'so'],
      );
      expect(_titles(await query(includeSourceActions: true)), <String>[
        'q',
        'r',
        're',
        'rw',
        's',
        'so',
        'none',
      ]);
      expect(
        _titles(
          await query(
            onlyKind: 'source.organizeImports',
            includeSourceActions: true,
          ),
        ),
        <String>['so'],
      );

      // onlyIncludePreferredActions drops non-preferred actions.
      expect(_titles(await query(onlyPreferred: true)), isEmpty);
    },
  );

  test('onlyPreferred keeps preferred actions only', () async {
    final CodeActionService service = CodeActionService();
    service.registry.register(
      selector: const LanguageSelector.language('plain'),
      provider: _Provider(<CodeAction>[
        _action('plain', kind: 'quickfix'),
        _action('preferred', kind: 'quickfix', preferred: true),
      ]),
    );
    final List<CodeAction> actions = await service.provideCodeActions(
      controller: controller,
      range: Range(1, 1, 1, 1),
      onlyPreferred: true,
    );
    expect(_titles(actions), <String>['preferred']);
  });

  test('providedCodeActionKinds skips providers that cannot match the filter', () async {
    final CodeActionService service = CodeActionService();
    final _DeclaredProvider refactorOnly = _DeclaredProvider(
      const <String>['refactor'],
      <CodeAction>[_action('refactor action', kind: 'refactor.extract')],
    );
    final _DeclaredProvider sourceOnly = _DeclaredProvider(
      const <String>['source'],
      <CodeAction>[_action('source action', kind: 'source.organizeImports')],
    );
    final _DeclaredProvider quickFixOnly = _DeclaredProvider(
      const <String>['quickfix'],
      <CodeAction>[_action('quickfix action', kind: 'quickfix')],
    );
    service.registry.register(
      selector: const LanguageSelector.language('plain'),
      provider: refactorOnly,
    );
    service.registry.register(
      selector: const LanguageSelector.language('plain'),
      provider: sourceOnly,
    );
    service.registry.register(
      selector: const LanguageSelector.language('plain'),
      provider: quickFixOnly,
    );

    // Quick fix request: only the quickfix provider is invoked.
    expect(
      _titles(
        await service.provideCodeActions(
          controller: controller,
          range: Range(1, 1, 1, 1),
          onlyKind: 'quickfix',
        ),
      ),
      <String>['quickfix action'],
    );
    expect(refactorOnly.calls, 0);
    expect(sourceOnly.calls, 0);
    expect(quickFixOnly.calls, 1);

    // Source request: only the source provider is invoked.
    expect(
      _titles(
        await service.provideCodeActions(
          controller: controller,
          range: Range(1, 1, 1, 1),
          onlyKind: 'source',
          includeSourceActions: true,
        ),
      ),
      <String>['source action'],
    );
    expect(sourceOnly.calls, 1);
    expect(refactorOnly.calls, 0);

    // Default request (no include): source/source-only provider is skipped,
    // refactor provider may contain quickfix? `refactor` does not intersect an
    // empty filter, so it is invoked and its actions pass through. Equal
    // priorities are ordered later-registration-first, matching upstream
    // `LanguageFeatureRegistry.ordered(model)` (`languageFeatureRegistry.ts:
    // 206-227`), so the quickfix provider (registered last) comes first.
    expect(
      _titles(
        await service.provideCodeActions(
          controller: controller,
          range: Range(1, 1, 1, 1),
        ),
      ),
      <String>['quickfix action', 'refactor action'],
    );
    expect(refactorOnly.calls, 1);
    expect(sourceOnly.calls, 1);
    expect(quickFixOnly.calls, 2);

    // Requesting a more specific kind still invokes a provider that declared
    // its parent (`refactor` may include `refactor.extract`).
    expect(
      _titles(
        await service.provideCodeActions(
          controller: controller,
          range: Range(1, 1, 1, 1),
          onlyKind: 'refactor.extract',
        ),
      ),
      <String>['refactor action'],
    );
    expect(refactorOnly.calls, 2);
  });

  test(
    'cancellation before and during the query returns an empty list',
    () async {
      final CodeActionService service = CodeActionService();
      final Completer<void> release = Completer<void>();
      final _Provider provider = _Provider(
        <CodeAction>[_action('a', kind: 'quickfix')],
        onProvide: (CancellationToken token) async {
          await release.future;
        },
      );
      service.registry.register(
        selector: const LanguageSelector.language('plain'),
        provider: provider,
      );
      final CancellationTokenSource preCancelled = CancellationTokenSource()
        ..cancel();
      expect(
        await service.provideCodeActions(
          controller: controller,
          range: Range(1, 1, 1, 1),
          token: preCancelled.token,
        ),
        isEmpty,
      );
      expect(provider.calls, 0);

      final CancellationTokenSource cts = CancellationTokenSource();
      final Future<List<CodeAction>> pending = service.provideCodeActions(
        controller: controller,
        range: Range(1, 1, 1, 1),
        token: cts.token,
      );
      await Future<void>.delayed(Duration.zero);
      expect(provider.calls, 1);
      cts.cancel();
      release.complete();
      expect(await pending, isEmpty);
    },
  );

  test('compareCodeActions sorts diagnostics first then preferred, preserving order', () {
    final List<CodeAction> actions = <CodeAction>[
      _action('plain', kind: 'quickfix'),
      _action('preferred', kind: 'quickfix', preferred: true),
      _action('diag-plain', kind: 'quickfix', withDiagnostic: true),
      _action(
        'diag-preferred',
        kind: 'quickfix',
        preferred: true,
        withDiagnostic: true,
      ),
    ];
    final List<CodeAction> sorted = List<CodeAction>.of(actions)
      ..sort(compareCodeActions);
    expect(_titles(sorted), <String>[
      'diag-preferred',
      'diag-plain',
      'preferred',
      'plain',
    ]);
  });

  test('sortCodeActionsForMenu follows upstream group order and group-internal sorting', () {
    final List<CodeAction> actions = <CodeAction>[
      _action('plain refactor', kind: 'refactor'),
      _action('source', kind: 'source.organizeImports'),
      _action('extract', kind: 'refactor.extract'),
      _action('quickfix plain', kind: 'quickfix'),
      _action('quickfix preferred', kind: 'quickfix', preferred: true),
      _action('extract diag', kind: 'refactor.extract', withDiagnostic: true),
      _action('surround', kind: 'surround.with'),
      _action('inline', kind: 'refactor.inline'),
      _action('rewrite', kind: 'refactor.rewrite'),
      _action('move', kind: 'refactor.move'),
      _action('uncategorized', kind: 'custom.thing'),
    ];
    expect(_titles(sortCodeActionsForMenu(actions)), <String>[
      'quickfix preferred',
      'quickfix plain',
      'extract diag',
      'extract',
      'inline',
      'rewrite',
      'move',
      'surround',
      'source',
      'plain refactor',
      'uncategorized',
    ]);
    expect(codeActionGroupRank('quickfix'), 0);
    expect(codeActionGroupRank('quickfix.foo'), 0);
    expect(codeActionGroupRank('refactor.extract'), 1);
    expect(codeActionGroupRank('refactor'), 7);
    expect(codeActionGroupRank(null), 7);
    expect(codeActionGroupRank('source'), 6);
  });

  test('free functions match upstream kind helpers', () {
    expect(codeActionKindContains('refactor', 'refactor'), isTrue);
    expect(codeActionKindContains('refactor', 'refactor.extract'), isTrue);
    expect(codeActionKindContains('refactor.extract', 'refactor'), isFalse);
    expect(codeActionKindContains('a', 'ab'), isFalse);
    expect(
      filtersCodeAction(const CodeAction(title: 't', kind: 'source.fixAll')),
      isFalse,
    );
    expect(
      filtersCodeAction(
        const CodeAction(title: 't', kind: 'source.fixAll'),
        includeSourceActions: true,
      ),
      isTrue,
    );
  });
}
