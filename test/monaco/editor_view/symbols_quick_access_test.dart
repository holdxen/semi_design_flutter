// Upstream-derived tests for the `#` workspace-symbol quick-access picker.
//
// Reference: VS Code `bfbf12b35b9`
//  * `src/vs/workbench/contrib/search/browser/symbolsQuickAccess.ts`
//    (`SymbolsQuickAccessProvider`: prefix `#`, `TYPING_SEARCH_DELAY = 200`,
//    `TREAT_AS_GLOBAL_SYMBOL_TYPES`, `defaultFilterValue`, `getSymbolPicks` /
//    `doGetSymbolPicks` two-part query scoring, container label, highlights /
//    strikethrough, side button, `compareSymbols`, `openSymbol`);
//  * `src/vs/workbench/contrib/search/browser/searchQuickAccess.contribution.ts`
//    (registration constants: placeholder, context key `inWorkspaceSymbolsPicker`,
//    help entry, `workbench.action.showAllSymbols`);
//  * `src/vs/platform/quickinput/browser/pickerQuickAccess.ts`
//    (`canAcceptInBackground`, no-results pick when the trimmed filter is
//    non-empty, `TriggerAction.CLOSE_PICKER` for the side button, hide on
//    accept unless in background);
//  * `src/vs/base/common/fuzzyScorer.ts` (`prepareQuery` / `pieceToQuery`:
//    symbol query = first piece, container query = remaining pieces, full
//    query optional first attempt).
//
// The port has no workbench quick input / editor group / opener services: the
// provider returns pick rows and host-executable open requests for the host
// (SemiCodeEditor's quick-access overlay) to render and execute.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/symbols_quick_access.dart';
import 'package:semi_design_flutter/src/monaco/language/document_symbol.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/navigation.dart';
import 'package:semi_design_flutter/src/monaco/language/workspace_symbol.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

WorkspaceSymbol ws(
  String name, {
  String? kind,
  String? containerName,
  String? uri = 'file:///a.dart',
  int sl = 1,
  int sc = 1,
  int el = 1,
  int ec = 4,
  bool hasRange = true,
  Set<String> tags = const <String>{},
}) => WorkspaceSymbol(
  name: name,
  kind: kind,
  containerName: containerName,
  location: MonacoLocation(uri: uri, range: Range(sl, sc, el, ec)),
  hasRange: hasRange,
  tags: tags,
);

class _Symbols implements WorkspaceSymbolProvider {
  _Symbols([this.result]);

  List<WorkspaceSymbol>? result;
  int calls = 0;
  String? lastQuery;
  CancellationToken? lastToken;

  @override
  Future<List<WorkspaceSymbol>?> provideWorkspaceSymbols(
    String query,
    CancellationToken token,
  ) async {
    calls++;
    lastQuery = query;
    lastToken = token;
    return result;
  }
}

class _ResolvingSymbols extends _Symbols
    implements WorkspaceSymbolResolveProvider {
  _ResolvingSymbols(super.result, this.resolved);

  WorkspaceSymbol? resolved;
  int resolveCalls = 0;
  WorkspaceSymbol? lastResolveArgument;
  CancellationToken? lastResolveToken;

  @override
  Future<WorkspaceSymbol?> resolveWorkspaceSymbol(
    WorkspaceSymbol symbol,
    CancellationToken token,
  ) async {
    resolveCalls++;
    lastResolveArgument = symbol;
    lastResolveToken = token;
    return resolved;
  }
}

class _CapabilityResolvingSymbols extends _ResolvingSymbols
    implements WorkspaceSymbolResolveCapability {
  _CapabilityResolvingSymbols(
    super.result,
    super.resolved, {
    required this.supportsWorkspaceSymbolResolve,
  });

  @override
  final bool supportsWorkspaceSymbolResolve;
}

/// A provider over a fixed symbol list with `skipSorting`-free defaults.
SymbolsQuickAccessProvider _provider(
  List<WorkspaceSymbol> symbols, {
  WorkspaceSymbolProvider? symbolProvider,
  SymbolsQuickAccessConfiguration configuration =
      const SymbolsQuickAccessConfiguration(),
  SymbolsQuickAccessUriLabel? uriLabel,
  int typingSearchDelayMs = 0,
  String? Function()? defaultFilterValue,
}) {
  final WorkspaceSymbolProvider p = symbolProvider ?? _Symbols(symbols);
  return SymbolsQuickAccessProvider(
    queryWorkspaceSymbols: (String query, CancellationToken token) async =>
        <WorkspaceSymbolItem>[
          for (final WorkspaceSymbol symbol in symbols)
            WorkspaceSymbolItem(symbol: symbol, provider: p),
        ],
    configuration: configuration,
    uriLabel: uriLabel,
    typingSearchDelayMs: typingSearchDelayMs,
    defaultFilterValueProvider: defaultFilterValue,
  );
}

Future<List<SymbolsQuickAccessPick>> _picks(
  List<WorkspaceSymbol> symbols,
  String filter, {
  SymbolsQuickAccessQueryOptions options =
      const SymbolsQuickAccessQueryOptions(),
  WorkspaceSymbolProvider? symbolProvider,
  SymbolsQuickAccessConfiguration configuration =
      const SymbolsQuickAccessConfiguration(),
  SymbolsQuickAccessUriLabel? uriLabel,
}) => _provider(
  symbols,
  symbolProvider: symbolProvider,
  configuration: configuration,
  uriLabel: uriLabel,
).getPicks(filter, options: options);

void main() {
  group('registration constants (searchQuickAccess.contribution.ts)', () {
    test('prefix, delay, placeholder, help anchor and context key', () {
      expect(SymbolsQuickAccessProvider.prefix, '#');
      expect(symbolsQuickAccessPrefix, '#');
      expect(SymbolsQuickAccessProvider.typingSearchDelay, 200);
      expect(symbolsQuickAccessTypingSearchDelayMs, 200);
      expect(
        symbolsQuickAccessPlaceholder,
        'Type the name of a symbol to open.',
      );
      expect(symbolsQuickAccessHelpDescription, 'Go to Symbol in Workspace');
      expect(symbolsQuickAccessCommandId, 'workbench.action.showAllSymbols');
      expect(symbolsQuickAccessContextKey, 'inWorkspaceSymbolsPicker');
      expect(symbolsQuickAccessNoResultsLabel, 'No matching workspace symbols');
      expect(
        SymbolsQuickAccessProvider.noResultsLabel,
        symbolsQuickAccessNoResultsLabel,
      );
      expect(SymbolsQuickAccessProvider.canAcceptInBackground, isTrue);
    });

    test('TREAT_AS_GLOBAL_SYMBOL_TYPES covers class/enum/file/interface/'
        'namespace/package/module only', () {
      expect(symbolsQuickAccessGlobalSymbolKinds, <String>{
        'class',
        'enum',
        'file',
        'interface',
        'namespace',
        'package',
        'module',
      });
      for (final String kind in symbolsQuickAccessGlobalSymbolKinds) {
        expect(
          SymbolsQuickAccessProvider.treatsAsGlobal(kind),
          isTrue,
          reason: kind,
        );
      }
      expect(SymbolsQuickAccessProvider.treatsAsGlobal('method'), isFalse);
      expect(SymbolsQuickAccessProvider.treatsAsGlobal('function'), isFalse);
      expect(SymbolsQuickAccessProvider.treatsAsGlobal('enumMember'), isFalse);
      expect(SymbolsQuickAccessProvider.treatsAsGlobal(null), isFalse);
      // Port kinds are normalized (`enum-member`, `typeParameter` variants).
      expect(SymbolsQuickAccessProvider.treatsAsGlobal('class'), isTrue);
      expect(SymbolsQuickAccessProvider.treatsAsGlobal('Class'), isTrue);
    });
  });

  group('configuration (SymbolsQuickAccessProvider.configuration)', () {
    test('defaults match the workbench settings: pinned previews, right', () {
      const SymbolsQuickAccessConfiguration config =
          SymbolsQuickAccessConfiguration();
      expect(config.enablePreview, isTrue);
      expect(config.enablePreviewFromQuickOpen, isFalse);
      expect(config.openSideBySideDirection, 'right');
      expect(config.supportsSplitting, isTrue);
      // `!enablePreviewFromQuickOpen || !enablePreview`
      expect(config.openEditorPinned, isTrue);
      expect(
        SymbolsQuickAccessConfiguration.fromExtraOptions(
          const <String, Object?>{},
        ),
        config,
      );
    });

    test(
      'preview-from-quick-open and enablePreview decide openEditorPinned',
      () {
        final SymbolsQuickAccessConfiguration previewFromQuickOpen =
            SymbolsQuickAccessConfiguration.fromExtraOptions(
              const <String, Object?>{
                'workbench.editor.enablePreviewFromQuickOpen': true,
              },
            );
        expect(previewFromQuickOpen.openEditorPinned, isFalse);
        // enablePreview=false pins regardless of enablePreviewFromQuickOpen.
        expect(
          SymbolsQuickAccessConfiguration.fromExtraOptions(
            const <String, Object?>{
              'workbench.editor.enablePreview': false,
              'workbench.editor.enablePreviewFromQuickOpen': true,
            },
          ).openEditorPinned,
          isTrue,
        );
        expect(
          SymbolsQuickAccessConfiguration.fromExtraOptions(
            const <String, Object?>{
              'workbench.editor.enablePreviewFromQuickOpen': false,
            },
          ).openEditorPinned,
          isTrue,
        );
      },
    );

    test(
      'openSideBySideDirection reads right/down and ignores other values',
      () {
        expect(
          SymbolsQuickAccessConfiguration.fromExtraOptions(
            const <String, Object?>{
              'workbench.editor.openSideBySideDirection': 'down',
            },
          ).openSideBySideDirection,
          'down',
        );
        expect(
          SymbolsQuickAccessConfiguration.fromExtraOptions(
            const <String, Object?>{
              'workbench.editor.openSideBySideDirection': 'left',
            },
          ).openSideBySideDirection,
          'right',
        );
        expect(
          SymbolsQuickAccessConfiguration.fromExtraOptions(
            const <String, Object?>{},
            supportsSplitting: false,
          ).supportsSplitting,
          isFalse,
        );
      },
    );
  });

  group('getPicks: filtering and scoring', () {
    test(
      'an empty filter lists every symbol, sorted by name then kind icon',
      () async {
        final List<SymbolsQuickAccessPick> picks = await _picks(
          <WorkspaceSymbol>[
            ws('zeta', kind: 'function'),
            ws('beta', kind: 'function'),
            ws('Alpha', kind: 'function'),
            ws('alpha', kind: 'function'),
          ],
          '',
        );
        // `compareSymbols`: lower-cased name via localeCompare, then the kind
        // icon id; equal names and icon ids keep provider order (stable sort).
        expect(picks.map((SymbolsQuickAccessPick p) => p.label), <String>[
          'Alpha',
          'alpha',
          'beta',
          'zeta',
        ]);
        expect(
          picks.every((SymbolsQuickAccessPick p) => p.score == null),
          isTrue,
        );
      },
    );

    test(
      'the kind icon is the tie-breaker on equal lower-cased names',
      () async {
        // `class` -> symbol-class sorts before `function` -> symbol-function;
        // a name match uses the lower-cased `localeCompare` and the icon id.
        final List<SymbolsQuickAccessPick> picks = await _picks(
          <WorkspaceSymbol>[
            ws('Foo', kind: 'function'),
            ws('Foo', kind: 'class', uri: 'file:///b.dart'),
          ],
          '',
        );
        expect(picks.map((SymbolsQuickAccessPick p) => p.iconId), <String>[
          'symbol-class',
          'symbol-function',
        ]);
      },
    );

    test('a symbol query filters on a fuzzy subsequence and orders by score', () async {
      final List<SymbolsQuickAccessPick> picks = await _picks(<WorkspaceSymbol>[
        ws('zzz'),
        ws('BarFoo'),
        ws('FooBar'),
        ws('foo'),
      ], 'foo');
      expect(
        picks.map((SymbolsQuickAccessPick p) => p.label),
        containsAll(<String>['FooBar', 'foo', 'BarFoo']),
      );
      expect(picks, hasLength(3));
      expect(
        picks.map((SymbolsQuickAccessPick p) => p.label),
        isNot(contains('zzz')),
      );
      // `quickOutlineMatchScore` prefers the word-boundary / prefix match over
      // a suffix-only match of the same length.
      final List<String> labels = picks
          .map((SymbolsQuickAccessPick p) => p.label)
          .toList();
      expect(labels.indexOf('FooBar'), lessThan(labels.indexOf('BarFoo')));
    });

    test('no subsequence match yields no picks', () async {
      final List<SymbolsQuickAccessPick> picks = await _picks(<WorkspaceSymbol>[
        ws('alpha'),
        ws('beta'),
      ], 'xqz');
      expect(picks, isEmpty);
    });

    test('the query is normalized: quotes, wildcards, ellipsis and trailing #', () async {
      for (final String filter in <String>[
        '"foo"',
        '*foo*',
        'foo\u2026',
        'foo#',
      ]) {
        final List<SymbolsQuickAccessPick> picks = await _picks(
          <WorkspaceSymbol>[ws('foo')],
          filter,
        );
        expect(picks, hasLength(1), reason: filter);
        expect(picks.single.label, 'foo');
      }
      // A filter that normalizes to nothing scores NO_SCORE (upstream
      // `fuzzyScore('') === undefined`), so even a matching symbol is dropped.
      expect(await _picks(<WorkspaceSymbol>[ws('foo')], '*'), isEmpty);
      expect(await _picks(<WorkspaceSymbol>[ws('foo')], '"'), isEmpty);
    });

    test('the first space-separated piece scores the symbol and the rest the '
        'container label', () async {
      final List<SymbolsQuickAccessPick> picks = await _picks(
        <WorkspaceSymbol>[
          ws('alpha', kind: 'function', containerName: 'Beta'),
          ws('alpha', kind: 'function', containerName: 'Gamma'),
        ],
        'alpha gam',
        uriLabel: (String uri) => 'src/a.dart',
      );
      expect(picks, hasLength(1));
      expect(picks.single.description, 'Gamma • src/a.dart');
      expect(picks.single.label, 'alpha');
      // Container matches are relative to the container label.
      expect(picks.single.highlights!.description, <SymbolsQuickAccessMatch>[
        const SymbolsQuickAccessMatch(0, 3),
      ]);
    });

    test('a two-part container mismatch drops the symbol', () async {
      final List<SymbolsQuickAccessPick> picks = await _picks(<WorkspaceSymbol>[
        ws('alpha', containerName: 'Beta'),
      ], 'alpha zzz');
      expect(picks, isEmpty);
    });

    test('a full-query label match consumes the query and skips the container '
        'query', () async {
      // Label `change log` matches the whole query; the second piece (`log`)
      // would not match the container `Other`, but the container query is
      // skipped because the full query was consumed.
      final List<SymbolsQuickAccessPick> picks = await _picks(
        <WorkspaceSymbol>[
          ws('change log', containerName: 'Other'),
          ws('change log', containerName: 'Log'),
        ],
        'change log',
        uriLabel: (String uri) => 'x',
      );
      expect(picks, hasLength(2));
      expect(
        picks.every((SymbolsQuickAccessPick p) => p.highlights != null),
        isTrue,
      );
      expect(
        picks.first.highlights!.description,
        isNull,
        reason: 'the container query was skipped',
      );
      // The label matches come from the full query (`change log` normalized).
      expect(picks.first.highlights!.label, <SymbolsQuickAccessMatch>[
        const SymbolsQuickAccessMatch(0, 6),
        const SymbolsQuickAccessMatch(7, 10),
      ]);
    });

    test(
      'container description: containerName • path, or just the path',
      () async {
        final List<SymbolsQuickAccessPick> picks = await _picks(
          <WorkspaceSymbol>[
            ws('a', containerName: 'Cls'),
            ws('b'),
            WorkspaceSymbol(
              name: 'c',
              location: MonacoLocation(range: Range(1, 1, 1, 1)),
            ),
            ws('d', uri: ''),
          ],
          '',
          uriLabel: (String uri) => 'lib/x.dart',
        );
        final Map<String, SymbolsQuickAccessPick> byName =
            <String, SymbolsQuickAccessPick>{
              for (final SymbolsQuickAccessPick p in picks) p.label: p,
            };
        expect(byName['a']!.description, 'Cls • lib/x.dart');
        expect(byName['b']!.description, 'lib/x.dart');
        expect(byName['c']!.description, isNull);
        // Upstream `if (symbolUri)` treats the empty uri like a missing one.
        expect(byName['d']!.description, isNull);
        expect(byName['d']!.resource, '');
        expect(byName['a']!.resource, 'file:///a.dart');
        expect(byName['a']!.ariaLabel, 'a');
      },
    );

    test(
      'default uri label is the uri path (no workspace root in the port)',
      () async {
        final List<SymbolsQuickAccessPick> picks = await _picks(
          <WorkspaceSymbol>[ws('a', uri: 'file:///src/mod/a.dart')],
          '',
        );
        expect(picks.single.description, '/src/mod/a.dart');
        expect(
          symbolsQuickAccessDefaultUriLabel('file:///a/b.dart'),
          '/a/b.dart',
        );
      },
    );

    test('skipLocal drops non-global symbols that have a container', () async {
      final List<WorkspaceSymbol> symbols = <WorkspaceSymbol>[
        ws('localMethod', kind: 'method', containerName: 'Cls'),
        ws('localVariable', kind: 'variable', containerName: 'Cls'),
        ws('topLevel', kind: 'method'),
        ws('globalClass', kind: 'class', containerName: 'Cls'),
        ws('globalEnum', kind: 'enum', containerName: 'Cls'),
      ];
      final List<SymbolsQuickAccessPick> all = await _picks(symbols, '');
      expect(all, hasLength(5));
      final List<SymbolsQuickAccessPick> filtered = await _picks(
        symbols,
        '',
        options: const SymbolsQuickAccessQueryOptions(skipLocal: true),
      );
      expect(filtered.map((SymbolsQuickAccessPick p) => p.label), <String>[
        'globalClass',
        'globalEnum',
        'topLevel',
      ]);
    });

    test('skipSorting keeps the provider order', () async {
      final List<WorkspaceSymbol> symbols = <WorkspaceSymbol>[
        ws('zeta'),
        ws('alpha'),
        ws('beta'),
      ];
      final List<SymbolsQuickAccessPick> picks = await _picks(
        symbols,
        '',
        options: const SymbolsQuickAccessQueryOptions(skipSorting: true),
      );
      expect(picks.map((SymbolsQuickAccessPick p) => p.label), <String>[
        'zeta',
        'alpha',
        'beta',
      ]);
    });

    test(
      'deprecated symbols are struck through and lose their highlights',
      () async {
        final List<SymbolsQuickAccessPick> picks = await _picks(
          <WorkspaceSymbol>[
            ws(
              'old',
              kind: 'class',
              tags: <String>{documentSymbolTagDeprecated},
            ),
            ws('new', kind: 'class'),
          ],
          '',
        );
        expect(picks, hasLength(2));
        final SymbolsQuickAccessPick old = picks.firstWhere(
          (SymbolsQuickAccessPick p) => p.label == 'old',
        );
        final SymbolsQuickAccessPick fresh = picks.firstWhere(
          (SymbolsQuickAccessPick p) => p.label == 'new',
        );
        expect(old.strikethrough, isTrue);
        expect(old.highlights, isNull);
        expect(fresh.strikethrough, isFalse);
        expect(fresh.highlights, isNotNull);
      },
    );

    test(
      'label highlights are greedy subsequence ranges (contiguous merged)',
      () async {
        final List<SymbolsQuickAccessPick> picks = await _picks(
          <WorkspaceSymbol>[ws('FooBar')],
          'fb',
        );
        expect(picks.single.highlights!.label, <SymbolsQuickAccessMatch>[
          const SymbolsQuickAccessMatch(0, 1),
          const SymbolsQuickAccessMatch(3, 4),
        ]);
        // A contiguous query merges into one match.
        final List<SymbolsQuickAccessPick> contiguous = await _picks(
          <WorkspaceSymbol>[ws('FooBar')],
          'oob',
        );
        expect(contiguous.single.highlights!.label, <SymbolsQuickAccessMatch>[
          const SymbolsQuickAccessMatch(1, 4),
        ]);
      },
    );

    test(
      'wave172: exact scoreFuzzy2 highlights use the DP alignment and scores '
      'are upstream integers (RED-before differences)',
      () async {
        // Upstream oracle (Node execution of `fuzzyScorer.ts`):
        // `scoreFuzzy2('f_bar_foo', prepareQuery('foo'))` = -6 with DP
        // highlight range [6,9) (the contiguous `foo` suffix). The old greedy
        // highlight scan matched the first `f` at 0: ranges [0,1),[7,9).
        final List<SymbolsQuickAccessPick> highlights = await _picks(
          <WorkspaceSymbol>[ws('f_bar_foo')],
          'foo',
        );
        expect(highlights.single.score, -6);
        expect(highlights.single.highlights!.label, <SymbolsQuickAccessMatch>[
          const SymbolsQuickAccessMatch(6, 9),
        ]);
        // `scoreFuzzy2('FooBar', prepareQuery('fb'))` = 0, DP ranges
        // [0,1),[3,4) (the old greedy scan happened to agree on this one).
        final List<SymbolsQuickAccessPick> camel = await _picks(
          <WorkspaceSymbol>[ws('FooBar')],
          'fb',
        );
        expect(camel.single.score, 0);
        expect(camel.single.highlights!.label, <SymbolsQuickAccessMatch>[
          const SymbolsQuickAccessMatch(0, 1),
          const SymbolsQuickAccessMatch(3, 4),
        ]);

        // Ordering flip vs the old approximation: upstream `te` scores
        // TextEditor = 8 > TEdit = 5 (old DP approximation: 23 vs 24, i.e.
        // TEdit sorted first). Compare by exact upstream scores, then name.
        final List<SymbolsQuickAccessPick> ordered = await _picks(
          <WorkspaceSymbol>[ws('TEdit'), ws('TextEditor')],
          'te',
        );
        expect(ordered.map((SymbolsQuickAccessPick p) => p.label), <String>[
          'TextEditor',
          'TEdit',
        ]);
        expect(ordered[0].score, 8);
        expect(ordered[1].score, 5);
      },
    );

    test(
      'icon id/class follow SymbolKinds.toIcon with symbol-property fallback',
      () async {
        final List<SymbolsQuickAccessPick> picks = await _picks(
          <WorkspaceSymbol>[
            ws('a', kind: 'class'),
            ws('b', kind: 'enumMember'),
            ws('c', kind: 'unknownKind'),
          ],
          '',
        );
        final Map<String, SymbolsQuickAccessPick> byName =
            <String, SymbolsQuickAccessPick>{
              for (final SymbolsQuickAccessPick p in picks) p.label: p,
            };
        expect(byName['a']!.iconId, 'symbol-class');
        expect(byName['a']!.iconClass, 'codicon codicon-symbol-class');
        expect(byName['b']!.iconId, 'symbol-enum-member');
        expect(byName['c']!.iconId, 'symbol-property');
        expect(byName['c']!.iconClass, 'codicon codicon-symbol-property');
      },
    );

    test('the row side button follows supportsSplitting and openSideBySideDirection', () async {
      final List<SymbolsQuickAccessPick> right = await _picks(<WorkspaceSymbol>[
        ws('a'),
      ], '');
      expect(right.single.buttons, hasLength(1));
      expect(right.single.buttons!.single.iconId, 'split-horizontal');
      expect(
        right.single.buttons!.single.iconClass,
        'codicon codicon-split-horizontal',
      );
      expect(right.single.buttons!.single.tooltip, 'Open to the Side');

      final List<SymbolsQuickAccessPick> down = await _picks(
        <WorkspaceSymbol>[ws('a')],
        '',
        configuration: const SymbolsQuickAccessConfiguration(
          openSideBySideDirection: 'down',
        ),
      );
      expect(down.single.buttons!.single.iconId, 'split-vertical');
      expect(
        down.single.buttons!.single.iconClass,
        'codicon codicon-split-vertical',
      );
      expect(down.single.buttons!.single.tooltip, 'Open to the Bottom');

      final List<SymbolsQuickAccessPick> noSplit = await _picks(
        <WorkspaceSymbol>[ws('a')],
        '',
        configuration: const SymbolsQuickAccessConfiguration(
          supportsSplitting: false,
        ),
      );
      expect(noSplit.single.buttons, isNull);
    });

    test('the workspace query receives the symbol-query piece only', () async {
      final List<String> queries = <String>[];
      final SymbolsQuickAccessProvider provider = SymbolsQuickAccessProvider(
        queryWorkspaceSymbols: (String query, CancellationToken token) async {
          queries.add(query);
          return <WorkspaceSymbolItem>[
            WorkspaceSymbolItem(
              symbol: ws('alpha', containerName: 'Beta'),
              provider: _Symbols(),
            ),
          ];
        },
        typingSearchDelayMs: 0,
      );
      final List<SymbolsQuickAccessPick> picks = await provider.getPicks(
        'alpha bet',
      );
      expect(picks, isNotEmpty);
      // `getWorkspaceSymbols(symbolQuery.original, token)`: only the first
      // piece is sent to the workspace symbol providers.
      expect(queries, <String>['alpha']);
    });
  });

  group('getPicks: cancellation and typing delay', () {
    test(
      'an already-cancelled token yields no picks and skips the query',
      () async {
        int queries = 0;
        final SymbolsQuickAccessProvider provider = SymbolsQuickAccessProvider(
          queryWorkspaceSymbols: (String query, CancellationToken token) async {
            queries++;
            return <WorkspaceSymbolItem>[];
          },
          typingSearchDelayMs: 0,
        );
        final CancellationTokenSource source = CancellationTokenSource()
          ..cancel();
        final List<SymbolsQuickAccessPick> picks = await provider.getPicks(
          'foo',
          token: source.token,
        );
        expect(picks, isEmpty);
        expect(queries, 0);
      },
    );

    test(
      'cancellation observed after the workspace query yields no picks',
      () async {
        final CancellationTokenSource source = CancellationTokenSource();
        final SymbolsQuickAccessProvider provider = SymbolsQuickAccessProvider(
          queryWorkspaceSymbols: (String query, CancellationToken token) async {
            source.cancel();
            return <WorkspaceSymbolItem>[
              WorkspaceSymbolItem(symbol: ws('foo'), provider: _Symbols()),
            ];
          },
          typingSearchDelayMs: 0,
        );
        final List<SymbolsQuickAccessPick> picks = await provider.getPicks(
          'foo',
          token: source.token,
        );
        expect(picks, isEmpty);
      },
    );

    test(
      'a trigger superseded before its delay resolves to no picks',
      () async {
        int queries = 0;
        final SymbolsQuickAccessProvider provider = SymbolsQuickAccessProvider(
          queryWorkspaceSymbols: (String query, CancellationToken token) async {
            queries++;
            return <WorkspaceSymbolItem>[
              WorkspaceSymbolItem(symbol: ws(query), provider: _Symbols()),
            ];
          },
          typingSearchDelayMs: 20,
        );
        final Future<List<SymbolsQuickAccessPick>> first = provider.getPicks(
          'a',
        );
        final Future<List<SymbolsQuickAccessPick>> second = provider.getPicks(
          'b',
          options: const SymbolsQuickAccessQueryOptions(delayMs: 0),
        );
        expect((await second).single.label, 'b');
        expect(await first, isEmpty);
        expect(queries, 1);
      },
    );

    test('the typing delay is 200ms by default', () {
      final SymbolsQuickAccessProvider provider = SymbolsQuickAccessProvider(
        queryWorkspaceSymbols: (String query, CancellationToken token) async =>
            <WorkspaceSymbolItem>[],
      );
      expect(provider.typingSearchDelayMs, 200);
    });
  });

  group('no-results pick (PickerQuickAccessProvider.applyPicks)', () {
    test(
      'shows the no-results row only for a non-empty filter (or hidden input)',
      () {
        final SymbolsQuickAccessProvider provider = _provider(
          <WorkspaceSymbol>[],
        );
        final List<SymbolsQuickAccessPick> empty = provider.applyNoResultsPick(
          const <SymbolsQuickAccessPick>[],
          '',
        );
        expect(empty, isEmpty);
        final List<SymbolsQuickAccessPick> noResults = provider
            .applyNoResultsPick(const <SymbolsQuickAccessPick>[], 'zzz');
        expect(noResults, hasLength(1));
        expect(noResults.single.isNoResults, isTrue);
        expect(
          noResults.single,
          same(SymbolsQuickAccessProvider.noResultsPick),
        );
        expect(noResults.single.label, 'No matching workspace symbols');
        expect(noResults.single.symbol, isNull);
        expect(noResults.single.provider, isNull);
        expect(noResults.single.description, isNull);
        expect(noResults.single.buttons, isNull);
        expect(noResults.single.highlights, isNull);
        expect(
          provider.applyNoResultsPick(
            const <SymbolsQuickAccessPick>[],
            '',
            hideInput: true,
          ),
          hasLength(1),
        );
        final List<SymbolsQuickAccessPick> some = <SymbolsQuickAccessPick>[
          SymbolsQuickAccessPick(
            symbol: ws('foo'),
            provider: _Symbols(),
            label: 'foo',
          ),
        ];
        expect(
          identical(provider.applyNoResultsPick(some, 'foo'), some),
          isTrue,
        );
      },
    );
  });

  group('acceptPick / openSymbol request', () {
    test(
      'default configuration pins the editor and collapses the start range',
      () async {
        final WorkspaceSymbol value = ws('foo', sl: 2, sc: 3, el: 2, ec: 8);
        final _Symbols source = _Symbols(<WorkspaceSymbol>[value]);
        final SymbolsQuickAccessProvider provider = _provider(<WorkspaceSymbol>[
          value,
        ], symbolProvider: source);
        final SymbolsQuickAccessPick pick = (await provider.getPicks(''))
            .single;
        final SymbolsQuickAccessOpenRequest? request = await provider
            .acceptPick(pick);
        expect(request, isNotNull);
        expect(request!.symbol.name, 'foo');
        expect(request.uri, 'file:///a.dart');
        expect(request.openWithOpener, isFalse);
        expect(request.toSide, isFalse);
        expect(request.pinned, isTrue);
        expect(request.preserveFocus, isFalse);
        expect(request.selection, Range(2, 3, 2, 3));
        expect(request.sideDirection, 'right');
      },
    );

    test(
      'alt opens to side; ctrlCmd pins and opens to side when openEditorPinned',
      () async {
        final WorkspaceSymbol value = ws('foo');
        final SymbolsQuickAccessProvider provider = _provider(<WorkspaceSymbol>[
          value,
        ]);
        final SymbolsQuickAccessPick pick = (await provider.getPicks(''))
            .single;

        final SymbolsQuickAccessOpenRequest? alt = await provider.acceptPick(
          pick,
          keyMods: const SymbolsQuickAccessKeyMods(alt: true),
        );
        expect(alt!.toSide, isTrue);
        expect(alt.pinned, isTrue); // openEditorPinned default
        final SymbolsQuickAccessOpenRequest? ctrl = await provider.acceptPick(
          pick,
          keyMods: const SymbolsQuickAccessKeyMods(ctrlCmd: true),
        );
        expect(ctrl!.toSide, isTrue);
        expect(ctrl.pinned, isTrue);
        final SymbolsQuickAccessOpenRequest? shift = await provider.acceptPick(
          pick,
          keyMods: const SymbolsQuickAccessKeyMods(shift: true),
        );
        // Shift attach has no chat widget in the port; it falls back to accept
        // (no side/pin change).
        expect(shift!.toSide, isFalse);
        expect(shift.pinned, isTrue);
      },
    );

    test(
      'openEditorPinned=false: ctrlCmd pins without opening to side',
      () async {
        const SymbolsQuickAccessConfiguration config =
            SymbolsQuickAccessConfiguration(enablePreviewFromQuickOpen: true);
        final SymbolsQuickAccessProvider provider = _provider(<WorkspaceSymbol>[
          ws('foo'),
        ], configuration: config);
        final SymbolsQuickAccessPick pick = (await provider.getPicks(''))
            .single;
        final SymbolsQuickAccessOpenRequest? ctrl = await provider.acceptPick(
          pick,
          keyMods: const SymbolsQuickAccessKeyMods(ctrlCmd: true),
        );
        expect(ctrl!.toSide, isFalse);
        expect(ctrl.pinned, isTrue);
        // alt still opens to side; plain accept is not pinned.
        final SymbolsQuickAccessOpenRequest? alt = await provider.acceptPick(
          pick,
          keyMods: const SymbolsQuickAccessKeyMods(alt: true),
        );
        expect(alt!.toSide, isTrue);
        expect(alt.pinned, isFalse);
        final SymbolsQuickAccessOpenRequest? plain = await provider.acceptPick(
          pick,
        );
        expect(plain!.toSide, isFalse);
        expect(plain.pinned, isFalse);
      },
    );

    test(
      'supportsSplitting=false disables alt / ctrlCmd side and the button',
      () async {
        final SymbolsQuickAccessProvider provider = _provider(
          <WorkspaceSymbol>[ws('foo')],
          configuration: const SymbolsQuickAccessConfiguration(
            supportsSplitting: false,
          ),
        );
        final SymbolsQuickAccessPick pick = (await provider.getPicks(''))
            .single;
        expect(pick.buttons, isNull);
        final SymbolsQuickAccessOpenRequest? alt = await provider.acceptPick(
          pick,
          keyMods: const SymbolsQuickAccessKeyMods(alt: true),
        );
        expect(alt!.toSide, isFalse);
        final SymbolsQuickAccessTriggerResult trigger = await provider
            .triggerPickButton(pick, 0);
        expect(trigger.action, SymbolsQuickAccessTriggerAction.noAction);
        expect(trigger.request, isNull);
      },
    );

    test(
      'accept in the background preserves focus and forces the pin',
      () async {
        final SymbolsQuickAccessProvider provider = _provider(
          <WorkspaceSymbol>[ws('foo')],
          configuration: const SymbolsQuickAccessConfiguration(
            enablePreviewFromQuickOpen: true,
          ),
        );
        final SymbolsQuickAccessPick pick = (await provider.getPicks(''))
            .single;
        final SymbolsQuickAccessOpenRequest? request = await provider
            .acceptPick(pick, inBackground: true);
        expect(request!.preserveFocus, isTrue);
        expect(request.pinned, isTrue);
        expect(request.toSide, isFalse);
      },
    );

    test(
      'http(s) symbols open with the opener service and carry no selection',
      () async {
        for (final String uri in <String>[
          'http://example.com/a',
          'https://example.com/b',
        ]) {
          final SymbolsQuickAccessProvider provider = _provider(
            <WorkspaceSymbol>[ws('link', uri: uri, sl: 2, sc: 2, el: 2, ec: 4)],
          );
          final SymbolsQuickAccessPick pick = (await provider.getPicks(''))
              .single;
          final SymbolsQuickAccessOpenRequest? request = await provider
              .acceptPick(
                pick,
                keyMods: const SymbolsQuickAccessKeyMods(
                  alt: true,
                  ctrlCmd: true,
                ),
              );
          expect(request!.openWithOpener, isTrue);
          expect(request.uri, uri);
          expect(request.toSide, isFalse);
          expect(request.pinned, isFalse);
          expect(request.selection, isNull);
          expect(request.symbol.name, 'link');
        }
      },
    );

    test('a uri-only (hasRange=false) symbol has no selection', () async {
      final SymbolsQuickAccessProvider provider = _provider(<WorkspaceSymbol>[
        ws('foo', hasRange: false),
      ]);
      final SymbolsQuickAccessPick pick = (await provider.getPicks('')).single;
      final SymbolsQuickAccessOpenRequest? request = await provider.acceptPick(
        pick,
      );
      expect(request!.selection, isNull);
    });

    test('accept resolves the symbol through the producing provider', () async {
      final WorkspaceSymbol original = ws('foo', sl: 1, sc: 1, el: 1, ec: 4);
      final WorkspaceSymbol resolved = ws(
        'foo',
        sl: 9,
        sc: 2,
        el: 9,
        ec: 6,
        uri: 'file:///resolved.dart',
      );
      final _ResolvingSymbols source = _ResolvingSymbols(<WorkspaceSymbol>[
        original,
      ], resolved);
      final SymbolsQuickAccessProvider provider = _provider(<WorkspaceSymbol>[
        original,
      ], symbolProvider: source);
      final SymbolsQuickAccessPick pick = (await provider.getPicks('')).single;
      expect(pick.provider, same(source));
      final SymbolsQuickAccessOpenRequest? request = await provider.acceptPick(
        pick,
      );
      expect(source.resolveCalls, 1);
      expect(source.lastResolveArgument, same(original));
      expect(request!.symbol, same(resolved));
      expect(request.uri, 'file:///resolved.dart');
      expect(request.selection, Range(9, 2, 9, 2));
    });

    test('a null resolve result falls back to the unresolved symbol', () async {
      final WorkspaceSymbol original = ws('foo');
      final _ResolvingSymbols source = _ResolvingSymbols(<WorkspaceSymbol>[
        original,
      ], null);
      final SymbolsQuickAccessProvider provider = _provider(<WorkspaceSymbol>[
        original,
      ], symbolProvider: source);
      final SymbolsQuickAccessPick pick = (await provider.getPicks('')).single;
      final SymbolsQuickAccessOpenRequest? request = await provider.acceptPick(
        pick,
      );
      expect(source.resolveCalls, 1);
      expect(request!.symbol, same(original));
      expect(request.uri, 'file:///a.dart');
    });

    test('a capability-disabled resolve provider is not called and not toSide-resolved', () async {
      final WorkspaceSymbol original = ws('foo');
      final _CapabilityResolvingSymbols source = _CapabilityResolvingSymbols(
        <WorkspaceSymbol>[original],
        ws('resolved', uri: 'file:///resolved.dart'),
        supportsWorkspaceSymbolResolve: false,
      );
      final SymbolsQuickAccessProvider provider = _provider(<WorkspaceSymbol>[
        original,
      ], symbolProvider: source);
      final SymbolsQuickAccessPick pick = (await provider.getPicks('')).single;
      final SymbolsQuickAccessOpenRequest? request = await provider.acceptPick(
        pick,
      );
      expect(source.resolveCalls, 0);
      expect(request!.symbol, same(original));
      expect(request.uri, 'file:///a.dart');
    });

    test('cancellation during resolve yields no open request', () async {
      final CancellationTokenSource sourceToken = CancellationTokenSource();
      // Resolve returns and the token is cancelled before the post-await
      // check: the upstream `if (token.isCancellationRequested) return;` holds.
      final _CancellingResolvingSymbols cancelling =
          _CancellingResolvingSymbols(<WorkspaceSymbol>[
            ws('foo'),
          ], sourceToken);
      final SymbolsQuickAccessProvider provider2 = _provider(<WorkspaceSymbol>[
        ws('foo'),
      ], symbolProvider: cancelling);
      final SymbolsQuickAccessPick pick2 = (await provider2.getPicks(''))
          .single;
      final SymbolsQuickAccessOpenRequest? request = await provider2.acceptPick(
        pick2,
        token: sourceToken.token,
      );
      expect(cancelling.resolveCalls, 1);
      expect(request, isNull);
    });

    test('accepting the no-results pick does nothing', () async {
      final SymbolsQuickAccessProvider provider = _provider(
        <WorkspaceSymbol>[],
      );
      final SymbolsQuickAccessPick noResults = provider
          .applyNoResultsPick(const <SymbolsQuickAccessPick>[], 'zzz')
          .single;
      expect(await provider.acceptPick(noResults), isNull);
      expect(
        await provider.triggerPickButton(noResults, 0),
        isA<SymbolsQuickAccessTriggerResult>(),
      );
    });

    test(
      'triggerPickButton opens to side and asks the picker to close',
      () async {
        final SymbolsQuickAccessProvider provider = _provider(<WorkspaceSymbol>[
          ws('foo'),
        ]);
        final SymbolsQuickAccessPick pick = (await provider.getPicks(''))
            .single;
        final SymbolsQuickAccessTriggerResult result = await provider
            .triggerPickButton(pick, 0);
        expect(result.action, SymbolsQuickAccessTriggerAction.closePicker);
        expect(result.request!.toSide, isTrue);
        expect(result.request!.pinned, isTrue);
        // Out-of-range button index is a no-op.
        final SymbolsQuickAccessTriggerResult missing = await provider
            .triggerPickButton(pick, 5);
        expect(missing.action, SymbolsQuickAccessTriggerAction.noAction);
        expect(missing.request, isNull);
      },
    );

    test('fromService queries every registered provider (upstream '
        'WorkspaceSymbolProviderRegistry.all()) and resolves through its '
        'cached provider wrapper', () async {
      final WorkspaceSymbolService service = WorkspaceSymbolService();
      final _ResolvingSymbols source = _ResolvingSymbols(<WorkspaceSymbol>[
        ws('foo', sl: 1, sc: 1, el: 1, ec: 4),
      ], ws('foo', sl: 3, sc: 1, el: 3, ec: 4));
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: source,
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo',
        languageId: 'dart',
      );
      addTearDown(controller.dispose);
      final SymbolsQuickAccessProvider provider =
          SymbolsQuickAccessProvider.fromService(
            service: service,
            controller: controller,
            typingSearchDelayMs: 0,
          );
      // `defaultFilterValue` falls back to the active editor selection /
      // word at the collapsed caret.
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      expect(provider.defaultFilterValue, 'foo');

      final List<SymbolsQuickAccessPick> picks = await provider.getPicks('fo');
      expect(picks.single.label, 'foo');
      expect(
        picks.single.provider,
        isA<WorkspaceSymbolResolvingCachedProvider>(),
      );
      final SymbolsQuickAccessOpenRequest? request = await provider.acceptPick(
        picks.single,
      );
      expect(source.resolveCalls, 1);
      expect(request!.selection, Range(3, 1, 3, 1));
      expect(request.pinned, isTrue);

      // Upstream `WorkspaceSymbolProviderRegistry.all()` has no selectors:
      // an editor of another language is asked the same providers, whatever
      // language they were registered for (wave160 closed the earlier
      // language-scoped deviation).
      final MonacoEditorController other = MonacoEditorController(
        text: 'foo',
        languageId: 'json',
      );
      addTearDown(other.dispose);
      final SymbolsQuickAccessProvider otherProvider =
          SymbolsQuickAccessProvider.fromService(
            service: service,
            controller: other,
            typingSearchDelayMs: 0,
          );
      final List<SymbolsQuickAccessPick> otherPicks = await otherProvider
          .getPicks('fo');
      expect(otherPicks.single.label, 'foo');
      expect(
        otherPicks.single.provider,
        same(picks.single.provider),
        reason: 'one cached wrapper per registered provider',
      );
    });
  });

  group('SymbolsQuickAccessController (picker state)', () {
    test(
      'show uses the default filter value and previews the active row',
      () async {
        final SymbolsQuickAccessProvider provider = _provider(<WorkspaceSymbol>[
          ws('alpha'),
          ws('beta'),
        ], defaultFilterValue: () => 'al');
        final SymbolsQuickAccessController controller =
            SymbolsQuickAccessController(provider: provider);
        addTearDown(controller.dispose);
        int notifications = 0;
        controller.addListener(() => notifications++);
        controller.show();
        expect(controller.visible, isTrue);
        expect(controller.filter, 'al');
        await Future<void>.delayed(Duration.zero);
        expect(controller.busy, isFalse);
        expect(
          controller.picks.map((SymbolsQuickAccessPick p) => p.label),
          <String>['alpha'],
        );
        expect(controller.activePick!.label, 'alpha');
        expect(notifications, greaterThanOrEqualTo(2));
      },
    );

    test('setFilter trims the input and applies the no-results row', () async {
      final SymbolsQuickAccessProvider provider = _provider(<WorkspaceSymbol>[
        ws('alpha'),
        ws('beta'),
      ]);
      final SymbolsQuickAccessController controller =
          SymbolsQuickAccessController(provider: provider);
      addTearDown(controller.dispose);
      controller.show(filter: '');
      await Future<void>.delayed(Duration.zero);
      // An empty filter passes every symbol (no scoring), sorted by name.
      expect(
        controller.picks.map((SymbolsQuickAccessPick p) => p.label),
        <String>['alpha', 'beta'],
      );
      await controller.setFilter('  zzz  ');
      expect(controller.filter, 'zzz');
      expect(controller.busy, isFalse);
      expect(controller.picks, hasLength(1));
      expect(controller.picks.single.isNoResults, isTrue);
      expect(controller.activePick!.isNoResults, isTrue);
      await controller.setFilter('  al  ');
      expect(controller.filter, 'al');
      expect(controller.picks.single.label, 'alpha');
    });

    test('a slow earlier query cannot overwrite a later filter', () async {
      final Completer<List<WorkspaceSymbol>> slow =
          Completer<List<WorkspaceSymbol>>();
      final SymbolsQuickAccessProvider provider = SymbolsQuickAccessProvider(
        queryWorkspaceSymbols: (String query, CancellationToken token) async {
          if (query == 'a') {
            return slow.future.then(
              (List<WorkspaceSymbol> symbols) => <WorkspaceSymbolItem>[
                for (final WorkspaceSymbol s in symbols)
                  WorkspaceSymbolItem(symbol: s, provider: _Symbols()),
              ],
            );
          }
          return <WorkspaceSymbolItem>[
            WorkspaceSymbolItem(symbol: ws('beta'), provider: _Symbols()),
          ];
        },
        typingSearchDelayMs: 0,
      );
      final SymbolsQuickAccessController controller =
          SymbolsQuickAccessController(provider: provider);
      addTearDown(controller.dispose);
      controller.show(filter: 'a');
      await controller.setFilter('b');
      expect(controller.picks.single.label, 'beta');
      slow.complete(<WorkspaceSymbol>[ws('alpha')]);
      await Future<void>.delayed(Duration.zero);
      expect(controller.picks.single.label, 'beta');
      expect(controller.busy, isFalse);
    });

    test(
      'a provider failure leaves an empty (then no-results) picker, not busy',
      () async {
        final SymbolsQuickAccessProvider provider = SymbolsQuickAccessProvider(
          queryWorkspaceSymbols: (String query, CancellationToken token) async {
            throw StateError('workspace symbols failed');
          },
          typingSearchDelayMs: 0,
        );
        final SymbolsQuickAccessController controller =
            SymbolsQuickAccessController(provider: provider);
        addTearDown(controller.dispose);
        controller.show(filter: '');
        await controller.setFilter('foo');
        expect(controller.busy, isFalse);
        expect(controller.picks.single.isNoResults, isTrue);
      },
    );

    test(
      'hide clears the rows, cancels the query and ignores late results',
      () async {
        final Completer<List<WorkspaceSymbol>> pending =
            Completer<List<WorkspaceSymbol>>();
        final SymbolsQuickAccessProvider provider = SymbolsQuickAccessProvider(
          queryWorkspaceSymbols:
              (String query, CancellationToken token) async =>
                  <WorkspaceSymbolItem>[
                    for (final WorkspaceSymbol s in await pending.future)
                      WorkspaceSymbolItem(symbol: s, provider: _Symbols()),
                  ],
          typingSearchDelayMs: 0,
        );
        final SymbolsQuickAccessController controller =
            SymbolsQuickAccessController(provider: provider);
        addTearDown(controller.dispose);
        controller.show(filter: 'a');
        await Future<void>.delayed(Duration.zero);
        expect(controller.busy, isTrue);
        controller.hide();
        expect(controller.visible, isFalse);
        expect(controller.busy, isFalse);
        expect(controller.picks, isEmpty);
        expect(controller.activePick, isNull);
        pending.complete(<WorkspaceSymbol>[ws('alpha')]);
        await Future<void>.delayed(Duration.zero);
        expect(controller.picks, isEmpty);
      },
    );

    test('accept hides the picker unless accepted in the background', () async {
      final SymbolsQuickAccessProvider provider = _provider(<WorkspaceSymbol>[
        ws('foo'),
      ]);
      final SymbolsQuickAccessController controller =
          SymbolsQuickAccessController(provider: provider);
      addTearDown(controller.dispose);
      controller.show(filter: '');
      await Future<void>.delayed(Duration.zero);
      final SymbolsQuickAccessPick pick = controller.picks.single;

      final SymbolsQuickAccessOpenRequest? background = await controller
          .acceptPick(pick, inBackground: true);
      expect(background!.preserveFocus, isTrue);
      expect(
        controller.visible,
        isTrue,
        reason: 'background accept keeps the picker',
      );

      final SymbolsQuickAccessOpenRequest? foreground = await controller
          .acceptPick(pick);
      expect(foreground!.preserveFocus, isFalse);
      expect(controller.visible, isFalse);
      expect(controller.picks, isEmpty);
    });

    test(
      'accepting a no-results row keeps the picker open and returns null',
      () async {
        final SymbolsQuickAccessProvider provider = _provider(
          <WorkspaceSymbol>[],
        );
        final SymbolsQuickAccessController controller =
            SymbolsQuickAccessController(provider: provider);
        addTearDown(controller.dispose);
        controller.show(filter: '');
        await Future<void>.delayed(Duration.zero);
        expect(controller.picks, isEmpty, reason: 'empty filter with no picks');
        // Show the no-results row as the picker would after typing a filter.
        await controller.setFilter('zzz');
        expect(controller.picks.single.isNoResults, isTrue);
        expect(await controller.acceptPick(controller.picks.single), isNull);
        expect(controller.visible, isTrue);
        expect(controller.picks.single.isNoResults, isTrue);
      },
    );

    test('triggering the side button closes the picker and returns the side request', () async {
      final SymbolsQuickAccessProvider provider = _provider(<WorkspaceSymbol>[
        ws('foo'),
      ]);
      final SymbolsQuickAccessController controller =
          SymbolsQuickAccessController(provider: provider);
      addTearDown(controller.dispose);
      controller.show(filter: '');
      await Future<void>.delayed(Duration.zero);
      final SymbolsQuickAccessOpenRequest? request = await controller
          .triggerPickButton(controller.picks.single, 0);
      expect(request!.toSide, isTrue);
      expect(controller.visible, isFalse);
    });

    test('setActivePick only accepts a row in the current list', () async {
      final SymbolsQuickAccessProvider provider = _provider(<WorkspaceSymbol>[
        ws('alpha'),
        ws('beta'),
      ]);
      final SymbolsQuickAccessController controller =
          SymbolsQuickAccessController(provider: provider);
      addTearDown(controller.dispose);
      controller.show(filter: '');
      await Future<void>.delayed(Duration.zero);
      final SymbolsQuickAccessPick second = controller.picks[1];
      controller.setActivePick(second);
      expect(controller.activePick, same(second));
      controller.setActivePick(
        SymbolsQuickAccessPick(
          symbol: ws('other'),
          provider: _Symbols(),
          label: 'other',
        ),
      );
      expect(controller.activePick, same(second));
      controller.setActivePick(null);
      expect(controller.activePick, isNull);
    });

    test('refresh re-runs the current filter', () async {
      final List<WorkspaceSymbol> source = <WorkspaceSymbol>[ws('alpha')];
      final SymbolsQuickAccessProvider provider = SymbolsQuickAccessProvider(
        queryWorkspaceSymbols: (String query, CancellationToken token) async =>
            <WorkspaceSymbolItem>[
              for (final WorkspaceSymbol s in source)
                WorkspaceSymbolItem(symbol: s, provider: _Symbols()),
            ],
        typingSearchDelayMs: 0,
      );
      final SymbolsQuickAccessController controller =
          SymbolsQuickAccessController(provider: provider);
      addTearDown(controller.dispose);
      controller.show(filter: 'al');
      await controller.refresh();
      expect(controller.picks.single.label, 'alpha');
      source.add(ws('alphaTwo'));
      await controller.refresh();
      expect(
        controller.picks.map((SymbolsQuickAccessPick p) => p.label),
        <String>['alpha', 'alphaTwo'],
      );
    });
  });

  group('defaultFilterValue (getSelectionSearchString)', () {
    test('null editor -> null; collapsed caret -> word; selection -> text', () {
      expect(symbolsQuickAccessDefaultFilterValue(null), isNull);
      final MonacoEditorController controller = MonacoEditorController(
        text: 'alpha beta',
        languageId: 'dart',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 3)),
      ]);
      expect(symbolsQuickAccessDefaultFilterValue(controller), 'alpha');
      controller.setSelections(<Selection>[Selection(1, 7, 1, 11)]);
      expect(symbolsQuickAccessDefaultFilterValue(controller), 'beta');
      // A selection across two lines does not seed (upstream 'single').
      final MonacoEditorController twoLines = MonacoEditorController(
        text: 'alpha\nbeta',
        languageId: 'dart',
      );
      addTearDown(twoLines.dispose);
      twoLines.setSelections(<Selection>[Selection(1, 1, 2, 1)]);
      expect(symbolsQuickAccessDefaultFilterValue(twoLines), isNull);
    });

    test('provider.defaultFilterValue delegates to the host callback', () {
      expect(_provider(<WorkspaceSymbol>[]).defaultFilterValue, isNull);
      expect(
        _provider(
          <WorkspaceSymbol>[],
          defaultFilterValue: () => 'seed',
        ).defaultFilterValue,
        'seed',
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'alpha beta',
        languageId: 'dart',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[Selection(1, 7, 1, 11)]);
      final SymbolsQuickAccessProvider provider = SymbolsQuickAccessProvider(
        queryWorkspaceSymbols: (String query, CancellationToken token) async =>
            <WorkspaceSymbolItem>[],
        defaultFilterValueProvider: () =>
            symbolsQuickAccessDefaultFilterValue(controller),
      );
      expect(provider.defaultFilterValue, 'beta');
    });
  });
}

class _CancellingResolvingSymbols extends _Symbols
    implements WorkspaceSymbolResolveProvider {
  _CancellingResolvingSymbols(super.result, this.source);

  final CancellationTokenSource source;
  int resolveCalls = 0;

  @override
  Future<WorkspaceSymbol?> resolveWorkspaceSymbol(
    WorkspaceSymbol symbol,
    CancellationToken token,
  ) async {
    resolveCalls++;
    source.cancel();
    return ws('resolved');
  }
}
