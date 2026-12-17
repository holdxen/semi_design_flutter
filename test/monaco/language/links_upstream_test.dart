// Upstream-derived tests for `contrib/links` (`getLinks.ts` / MON-F-39).
//
// Reference: `src/vs/editor/contrib/links/browser/getLinks.ts`
//  * `getLinks` asks every matching provider in parallel, in reversed priority
//    order, isolates provider errors and returns `LinksList.Empty` when the
//    token was cancelled;
//  * `LinksList._union` sorts merged links by range start and drops an older
//    link that intersects or touches a newer (higher-priority) one;
//  * `Link.resolve` lazily resolves a target-less link through the provider's
//    `resolveLink`.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/document_link.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

MonacoDocumentLink _link(
  int startLine,
  int startColumn,
  int endLine,
  int endColumn, {
  String? target,
  String? tooltip,
}) => MonacoDocumentLink(
  range: Range(startLine, startColumn, endLine, endColumn),
  target: target,
  tooltip: tooltip,
);

List<String> _targets(List<MonacoDocumentLink> links) => <String>[
  for (final MonacoDocumentLink link in links) link.target ?? '<none>',
];

class _StaticProvider implements DocumentLinkProvider {
  _StaticProvider(this.links, {this.onProvide});

  final List<MonacoDocumentLink>? links;
  final Future<void> Function(CancellationToken token)? onProvide;

  @override
  Future<List<MonacoDocumentLink>?> provideDocumentLinks(
    Document model,
    CancellationToken token,
  ) async {
    if (onProvide != null) await onProvide!(token);
    return links;
  }
}

class _FailingProvider implements DocumentLinkProvider {
  @override
  Future<List<MonacoDocumentLink>?> provideDocumentLinks(
    Document model,
    CancellationToken token,
  ) async => throw StateError('provider failed');
}

class _ResolvingProvider implements DocumentLinkProvider, DocumentLinkResolver {
  _ResolvingProvider(this.links, {this.resolver});

  final List<MonacoDocumentLink> links;
  final Future<MonacoDocumentLink?> Function(
    MonacoDocumentLink,
    CancellationToken,
  )?
  resolver;

  @override
  Future<List<MonacoDocumentLink>?> provideDocumentLinks(
    Document model,
    CancellationToken token,
  ) async => links;

  @override
  Future<MonacoDocumentLink?> resolveDocumentLink(
    MonacoDocumentLink link,
    CancellationToken token,
  ) async => resolver != null ? resolver!(link, token) : null;
}

void main() {
  late MonacoEditorController controller;

  setUp(() {
    controller = MonacoEditorController(text: 'abc\ndef', languageId: 'plain');
  });

  tearDown(() {
    controller.dispose();
  });

  test('merges every provider sorted by range start and skips null/failing providers', () async {
    final DocumentLinkService service = DocumentLinkService();
    service.registry.register(
      selector: const LanguageSelector.language('plain'),
      provider: _StaticProvider(<MonacoDocumentLink>[
        _link(2, 1, 2, 3, target: 'second'),
      ]),
    );
    service.registry.register(
      selector: const LanguageSelector.language('plain'),
      provider: _StaticProvider(<MonacoDocumentLink>[
        _link(1, 1, 1, 3, target: 'first'),
      ]),
    );
    service.registry.register(
      selector: const LanguageSelector.language('plain'),
      provider: _StaticProvider(null),
    );
    service.registry.register(
      selector: const LanguageSelector.language('plain'),
      provider: _FailingProvider(),
    );
    final List<MonacoDocumentLink> links = await service.provideLinks(
      controller: controller,
    );
    expect(_targets(links), <String>['first', 'second']);
    // Links are passed through untouched (tooltip/target preserved).
    expect(links.first.range, Range(1, 1, 1, 3));
  });

  test(
    'a higher-priority provider wins intersecting links (reversed merge order)',
    () async {
      final DocumentLinkService service = DocumentLinkService();
      service.registry.register(
        selector: const LanguageSelector.language('plain'),
        priority: 0,
        provider: _StaticProvider(<MonacoDocumentLink>[
          _link(1, 1, 1, 5, target: 'low'),
        ]),
      );
      service.registry.register(
        selector: const LanguageSelector.language('plain'),
        priority: 10,
        provider: _StaticProvider(<MonacoDocumentLink>[
          _link(1, 2, 1, 4, target: 'high'),
        ]),
      );
      final List<MonacoDocumentLink> links = await service.provideLinks(
        controller: controller,
      );
      expect(_targets(links), <String>['high']);
    },
  );

  test('touching ranges are treated as duplicates (upstream areIntersectingOrTouching)', () async {
    final DocumentLinkService service = DocumentLinkService();
    service.registry.register(
      selector: const LanguageSelector.language('plain'),
      priority: 0,
      provider: _StaticProvider(<MonacoDocumentLink>[
        _link(1, 1, 1, 3, target: 'low'),
      ]),
    );
    service.registry.register(
      selector: const LanguageSelector.language('plain'),
      priority: 10,
      provider: _StaticProvider(<MonacoDocumentLink>[
        _link(1, 3, 1, 5, target: 'high'),
      ]),
    );
    final List<MonacoDocumentLink> links = await service.provideLinks(
      controller: controller,
    );
    // The new link touches the old one, so the old one is removed.
    expect(_targets(links), <String>['high']);
  });

  test(
    'providers are queried in parallel and only for the current language',
    () async {
      final DocumentLinkService service = DocumentLinkService();
      final Completer<void> bothStarted = Completer<void>();
      int started = 0;
      int otherLanguageCalls = 0;
      Future<void> gate(CancellationToken token) async {
        started++;
        if (started == 2 && !bothStarted.isCompleted) bothStarted.complete();
        await bothStarted.future;
      }

      service.registry.register(
        selector: const LanguageSelector.language('plain'),
        provider: _StaticProvider(<MonacoDocumentLink>[
          _link(1, 1, 1, 2, target: 'a'),
        ], onProvide: gate),
      );
      service.registry.register(
        selector: const LanguageSelector.language('plain'),
        provider: _StaticProvider(<MonacoDocumentLink>[
          _link(2, 1, 2, 2, target: 'b'),
        ], onProvide: gate),
      );
      service.registry.register(
        selector: const LanguageSelector.language('other'),
        provider: _StaticProvider(
          <MonacoDocumentLink>[_link(1, 1, 1, 2, target: 'other')],
          onProvide: (CancellationToken _) async {
            otherLanguageCalls++;
          },
        ),
      );
      final List<MonacoDocumentLink> links = await service
          .provideLinks(controller: controller)
          .timeout(const Duration(seconds: 2));
      expect(
        started,
        2,
        reason: 'both providers must start before either finishes',
      );
      expect(otherLanguageCalls, 0);
      expect(_targets(links), <String>['a', 'b']);
    },
  );

  test('cancellation before and during the query yields an empty list', () async {
    final DocumentLinkService service = DocumentLinkService();
    int calls = 0;
    final Completer<void> release = Completer<void>();
    service.registry.register(
      selector: const LanguageSelector.language('plain'),
      provider: _StaticProvider(
        <MonacoDocumentLink>[_link(1, 1, 1, 2, target: 'a')],
        onProvide: (CancellationToken token) async {
          calls++;
          await release.future;
        },
      ),
    );

    final CancellationTokenSource preCancelled = CancellationTokenSource()
      ..cancel();
    expect(
      await service.provideLinks(
        controller: controller,
        token: preCancelled.token,
      ),
      isEmpty,
    );
    expect(
      calls,
      0,
      reason: 'cancelled before start must not invoke providers',
    );

    final CancellationTokenSource cts = CancellationTokenSource();
    final Future<List<MonacoDocumentLink>> future = service.provideLinks(
      controller: controller,
      token: cts.token,
    );
    await Future<void>.delayed(Duration.zero);
    expect(calls, 1);
    cts.cancel();
    release.complete();
    // Upstream disposes a partially fetched result and returns LinksList.Empty
    // when the token was cancelled while providers were running.
    expect(await future, isEmpty);
  });

  test(
    'resolveLink resolves target-less links and respects cancellation/errors',
    () async {
      final DocumentLinkService service = DocumentLinkService();
      final MonacoDocumentLink unresolved = _link(1, 1, 1, 3, tooltip: 'raw');
      final _ResolvingProvider provider = _ResolvingProvider(
        <MonacoDocumentLink>[unresolved],
        resolver: (MonacoDocumentLink link, CancellationToken token) async =>
            MonacoDocumentLink(
              range: link.range,
              target: 'https://resolved.example',
              tooltip: link.tooltip,
            ),
      );
      service.registry.register(
        selector: const LanguageSelector.language('plain'),
        provider: provider,
      );

      // A link that already has a target is not resolved.
      final MonacoDocumentLink already = _link(1, 1, 1, 3, target: 'https://x');
      expect(
        await service.resolveLink(link: already, languageId: 'plain'),
        same(already),
      );
      final MonacoDocumentLink? resolved = await service.resolveLink(
        link: unresolved,
        languageId: 'plain',
      );
      expect(resolved?.target, 'https://resolved.example');
      expect(resolved?.tooltip, 'raw');

      // No resolver for the language -> unresolved.
      expect(
        await service.resolveLink(link: unresolved, languageId: 'other'),
        isNull,
      );

      // A throwing resolver is isolated.
      final DocumentLinkService failing = DocumentLinkService();
      failing.registry.register(
        selector: const LanguageSelector.language('plain'),
        provider: _ResolvingProvider(
          <MonacoDocumentLink>[unresolved],
          resolver: (MonacoDocumentLink _, CancellationToken __) async =>
              throw StateError('resolve failed'),
        ),
      );
      expect(
        await failing.resolveLink(link: unresolved, languageId: 'plain'),
        isNull,
      );

      // Cancelled token -> no resolution.
      final CancellationTokenSource cts = CancellationTokenSource()..cancel();
      expect(
        await service.resolveLink(
          link: unresolved,
          languageId: 'plain',
          token: cts.token,
        ),
        isNull,
      );
    },
  );

  test('an empty provider set returns no links', () async {
    final DocumentLinkService service = DocumentLinkService();
    expect(await service.provideLinks(controller: controller), isEmpty);
  });
}
