// Upstream-derived tests for the LanguageConfigurationService layer and the
// registry's priority/composition semantics (wave125).
//
// Reference: VS Code `src/vs/editor/common/languages/languageConfigurationRegistry.ts`
// at commit `bfbf12b35b9` (1.148.0). At this HEAD the service lives in the
// same file as the registry (there is no separate
// `languageConfigurationService.ts`):
//   * `:35-47`  ILanguageConfigurationService (`onDidChange`, `register`,
//               `getLanguageConfiguration`)
//   * `:49-55`  `LanguageConfigurationServiceChangeEvent.affects`:
//                 return !this.languageId ? true : this.languageId === languageId;
//   * `:59-121` `LanguageConfigurationService`: `_registry` + Emitter, the
//               resolved `configurations` cache, configuration-change handler
//               (`:80-101`), registry listener (`:103-106`), `register`
//               (`:109-111`), `getLanguageConfiguration` (`:113-120`)
//   * `:123-144` `computeConfig`: resolves the registry config, applies
//               customized brackets, combines
//   * `:146-176` `customizedLanguageConfigKeys` (`editor.language.brackets`,
//               `editor.language.colorizedBracketPairs`),
//               `getCustomizedLanguageConfig`, `validateBracketPairs`
//   * `:187-240` `ComposedLanguageConfiguration`: priority/order sort, resolved
//               cache, `_resolved = null` on add/remove
//   * `:242-273` `combineLanguageConfigurations` (per-field,
//               `entry.field || result.field`)
//   * `:275-290` `LanguageConfigurationContribution.cmp`: priority first,
//               then registration order
//   * `:292-300` `LanguageConfigurationChangeEvent` / registry `onDidChange`
//   * `:329-348` `LanguageConfigurationRegistry.register` /
//               `getLanguageConfiguration`
//   * `src/vs/editor/test/common/modes/languageConfiguration.test.ts:90-104`
//               upstream "language configurations priorities" test
//
// Upstream has no direct unit test for the concrete
// `LanguageConfigurationService` (only `TestLanguageConfigurationService`,
// which forwards registry events); the event/cache assertions below are
// derived from the implementation lines cited above.
// `editor.language.colorizedBracketPairs` is not modeled in the port because
// `LanguageConfiguration` has no such field; `editor.language.brackets` is.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart'
    show MonacoDisposable;

const LanguageConfiguration _configA = LanguageConfiguration(
  wordPattern: r'[a-z]+',
  comments: CommentRule(lineComment: '//'),
);

const LanguageConfiguration _configB = LanguageConfiguration(
  wordPattern: r'[A-Z]+',
  comments: CommentRule(lineComment: '#'),
);

const CharacterPair _angle = CharacterPair('<', '>');
const CharacterPair _paren = CharacterPair('(', ')');

List<String> _opens(LanguageConfiguration configuration) =>
    configuration.brackets.map((CharacterPair pair) => pair.open).toList();

List<String?> _languageIds(
  List<LanguageConfigurationServiceChangeEvent> events,
) => events
    .map((LanguageConfigurationServiceChangeEvent event) => event.languageId)
    .toList();

/// Counts service cache misses: `LanguageConfigurationService` calls
/// `registry.get` only when it has no cached `ResolvedLanguageConfiguration`.
class _CountingRegistry extends LanguageConfigurationRegistry {
  int getCalls = 0;

  @override
  LanguageConfiguration? get(String languageId) {
    getCalls++;
    return super.get(languageId);
  }
}

void main() {
  group('LanguageConfigurationServiceChangeEvent.affects', () {
    test('a language-scoped change affects only that language', () {
      const LanguageConfigurationServiceChangeEvent event =
          LanguageConfigurationServiceChangeEvent('alpha');
      expect(event.affects('alpha'), isTrue);
      expect(event.affects('beta'), isFalse);
      expect(event.affects(''), isFalse);
    });

    test('a global change (undefined language id) affects every language', () {
      const LanguageConfigurationServiceChangeEvent event =
          LanguageConfigurationServiceChangeEvent(null);
      expect(event.affects('alpha'), isTrue);
      expect(event.affects('beta'), isTrue);
      expect(event.affects('plaintext'), isTrue);
    });

    test(
      'an empty language id is global, like upstream `!this.languageId`',
      () {
        const LanguageConfigurationServiceChangeEvent event =
            LanguageConfigurationServiceChangeEvent('');
        expect(event.affects('alpha'), isTrue);
      },
    );
  });

  group('LanguageConfigurationService.onDidChange', () {
    test(
      'register and disposal relay the language id to service listeners',
      () {
        final LanguageConfigurationRegistry registry =
            LanguageConfigurationRegistry();
        final LanguageConfigurationService service =
            LanguageConfigurationService(registry: registry);
        addTearDown(service.dispose);
        final List<LanguageConfigurationServiceChangeEvent> events =
            <LanguageConfigurationServiceChangeEvent>[];
        // Query the service from inside the notification: upstream deletes
        // the affected cache entry before firing (`:103-106`), so a listener
        // must not observe the stale resolved configuration.
        final List<String?> observedWordPatterns = <String?>[];
        final MonacoDisposable subscription = service.onDidChange((
          LanguageConfigurationServiceChangeEvent event,
        ) {
          events.add(event);
          observedWordPatterns.add(
            service
                .getLanguageConfiguration('alpha')
                .underlyingConfig
                .wordPattern,
          );
        });
        addTearDown(subscription);

        // Upstream `:103-106`: registry event -> cache delete -> service event.
        final MonacoDisposable registration = service.register(
          'alpha',
          _configA,
        );
        addTearDown(registration);
        expect(_languageIds(events), <String?>['alpha']);
        expect(observedWordPatterns, <String?>[_configA.wordPattern]);
        // The same fresh configuration is cached for later readers.
        expect(
          service
              .getLanguageConfiguration('alpha')
              .underlyingConfig
              .wordPattern,
          _configA.wordPattern,
        );

        // Upstream `:339-342` fires again when the registration is disposed.
        registration();
        expect(_languageIds(events), <String?>['alpha', 'alpha']);
        expect(observedWordPatterns, <String?>[_configA.wordPattern, null]);
        expect(
          service
              .getLanguageConfiguration('alpha')
              .underlyingConfig
              .wordPattern,
          isNull,
        );
      },
    );

    test('listeners filter unrelated languages with affects(languageId)', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry();
      final LanguageConfigurationService service = LanguageConfigurationService(
        registry: registry,
      );
      addTearDown(service.dispose);
      final List<LanguageConfigurationServiceChangeEvent> alphaEvents =
          <LanguageConfigurationServiceChangeEvent>[];
      final MonacoDisposable subscription = service.onDidChange((
        LanguageConfigurationServiceChangeEvent event,
      ) {
        if (event.affects('alpha')) alphaEvents.add(event);
      });
      addTearDown(subscription);

      final MonacoDisposable beta = service.register('beta', _configA);
      addTearDown(beta);
      expect(alphaEvents, isEmpty);

      final MonacoDisposable alpha = service.register('alpha', _configA);
      addTearDown(alpha);
      expect(_languageIds(alphaEvents), <String?>['alpha']);

      final MonacoDisposable betaAgain = service.register('beta', _configB);
      addTearDown(betaAgain);
      expect(alphaEvents, hasLength(1));
    });

    test(
      'unsubscribing stops events and removal during notification is safe',
      () {
        final LanguageConfigurationRegistry registry =
            LanguageConfigurationRegistry();
        final LanguageConfigurationService service =
            LanguageConfigurationService(registry: registry);
        addTearDown(service.dispose);
        final List<String?> first = <String?>[];
        final List<String?> second = <String?>[];
        late MonacoDisposable secondSubscription;
        final MonacoDisposable firstSubscription = service.onDidChange((
          LanguageConfigurationServiceChangeEvent event,
        ) {
          first.add(event.languageId);
          secondSubscription();
        });
        secondSubscription = service.onDidChange(
          (LanguageConfigurationServiceChangeEvent event) =>
              second.add(event.languageId),
        );
        addTearDown(firstSubscription);

        // Snapshot iteration, like the registry: the listener registered at
        // notification time still sees this event, then no later ones.
        final MonacoDisposable registration = service.register(
          'alpha',
          _configA,
        );
        addTearDown(registration);
        expect(first, <String?>['alpha']);
        expect(second, <String?>['alpha']);

        registration();
        expect(first, <String?>['alpha', 'alpha']);
        expect(second, <String?>['alpha']);

        // A plain unsubscribed listener receives nothing further.
        final MonacoDisposable thirdSubscription = service.onDidChange((
          LanguageConfigurationServiceChangeEvent event,
        ) {
          second.add(event.languageId);
        });
        thirdSubscription();
        thirdSubscription();
        final MonacoDisposable beta = registry.register('beta', _configA);
        addTearDown(beta);
        expect(second, <String?>['alpha']);
        expect(first, <String?>['alpha', 'alpha', 'beta']);
      },
    );

    test('dispose detaches from the registry and makes onDidChange inert', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry();
      final LanguageConfigurationService service = LanguageConfigurationService(
        registry: registry,
      );
      final List<String?> events = <String?>[];
      final MonacoDisposable subscription = service.onDidChange((
        LanguageConfigurationServiceChangeEvent event,
      ) {
        events.add(event.languageId);
      });
      final MonacoDisposable registration = registry.register(
        'alpha',
        _configA,
      );
      addTearDown(registration);
      expect(events, <String?>['alpha']);
      expect(service.hasChangeListeners, isTrue);

      service.dispose();
      service.dispose();
      expect(service.hasChangeListeners, isFalse);

      // The registry subscription was removed with the service (`:103` is
      // registered with `this._register`).
      final MonacoDisposable secondAlpha = registry.register('alpha', _configB);
      addTearDown(secondAlpha);
      expect(events, <String?>['alpha']);

      // A disposed VS Code Emitter returns `Disposable.None` from `event`.
      final MonacoDisposable lateSubscription = service.onDidChange((
        LanguageConfigurationServiceChangeEvent event,
      ) {
        events.add(event.languageId);
      });
      lateSubscription();
      final MonacoDisposable beta = registry.register('beta', _configB);
      addTearDown(beta);
      expect(events, <String?>['alpha']);
      expect(service.hasChangeListeners, isFalse);
      subscription();
    });
  });

  group('LanguageConfigurationService.getLanguageConfiguration', () {
    test('caches ResolvedLanguageConfiguration and invalidates on changes', () {
      final _CountingRegistry registry = _CountingRegistry();
      final LanguageConfigurationService service = LanguageConfigurationService(
        registry: registry,
      );
      addTearDown(service.dispose);

      // Unknown language: upstream `:131-136` returns an empty resolved config
      // and caches it (`:114-118`).
      expect(registry.getCalls, 0);
      final ResolvedLanguageConfiguration empty = service
          .getLanguageConfiguration('alpha');
      expect(registry.getCalls, 1);
      expect(empty.languageId, 'alpha');
      expect(empty.underlyingConfig.wordPattern, isNull);
      expect(empty.underlyingConfig.brackets, isEmpty);

      // Cache hit: same instance, no registry call.
      expect(service.getLanguageConfiguration('alpha'), same(empty));
      expect(registry.getCalls, 1);

      // Registry change (`:103-106`): the cache entry is dropped before the
      // event; the next call recomputes.
      final MonacoDisposable registration = service.register('alpha', _configA);
      addTearDown(registration);
      expect(registry.getCalls, 1);
      final ResolvedLanguageConfiguration resolved = service
          .getLanguageConfiguration('alpha');
      expect(registry.getCalls, 2);
      expect(resolved, isNot(same(empty)));
      expect(resolved.underlyingConfig.wordPattern, _configA.wordPattern);

      // Disposal invalidates again and falls back to the empty configuration.
      registration();
      final ResolvedLanguageConfiguration afterDispose = service
          .getLanguageConfiguration('alpha');
      expect(registry.getCalls, 3);
      expect(afterDispose, isNot(same(resolved)));
      expect(afterDispose.underlyingConfig.wordPattern, isNull);
    });

    test(
      'resolves the registry composition under the requested language id',
      () {
        final LanguageConfigurationRegistry registry =
            LanguageConfigurationRegistry();
        final LanguageConfigurationService service =
            LanguageConfigurationService(registry: registry);
        addTearDown(service.dispose);
        final MonacoDisposable low = service.register('alpha', _configA);
        final MonacoDisposable high = service.register(
          'alpha',
          const LanguageConfiguration(wordPattern: r'[0-9]+'),
          10,
        );
        addTearDown(low);
        addTearDown(high);

        final ResolvedLanguageConfiguration resolved = service
            .getLanguageConfiguration('alpha');
        expect(resolved.languageId, 'alpha');
        expect(resolved.underlyingConfig.wordPattern, r'[0-9]+');
        // Lower-priority `comments` survives: fields compose (`:242-273`).
        expect(resolved.underlyingConfig.comments!.lineComment, '//');
      },
    );
  });

  group('LanguageConfigurationService brackets overrides', () {
    test('a global override clears all caches and fires a global event', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()
            ..register('alpha', _configA)
            ..register('beta', _configB);
      final LanguageConfigurationService service = LanguageConfigurationService(
        registry: registry,
      );
      addTearDown(service.dispose);
      final ResolvedLanguageConfiguration alphaBefore = service
          .getLanguageConfiguration('alpha');
      final ResolvedLanguageConfiguration betaBefore = service
          .getLanguageConfiguration('beta');
      final ResolvedLanguageConfiguration unknownBefore = service
          .getLanguageConfiguration('unknown');
      expect(_opens(alphaBefore.underlyingConfig), isEmpty);

      final List<LanguageConfigurationServiceChangeEvent> events =
          <LanguageConfigurationServiceChangeEvent>[];
      final MonacoDisposable subscription = service.onDidChange(events.add);
      addTearDown(subscription);

      service.setGlobalBracketsOverride(<CharacterPair>[_angle]);

      // Upstream `:80-92`: globalConfigChanged -> `configurations.clear()`,
      // then `LanguageConfigurationServiceChangeEvent(undefined)`.
      expect(events, hasLength(1));
      expect(events.single.languageId, isNull);
      expect(events.single.affects('alpha'), isTrue);
      expect(events.single.affects('beta'), isTrue);
      expect(events.single.affects('unknown'), isTrue);

      final ResolvedLanguageConfiguration alphaAfter = service
          .getLanguageConfiguration('alpha');
      final ResolvedLanguageConfiguration betaAfter = service
          .getLanguageConfiguration('beta');
      final ResolvedLanguageConfiguration unknownAfter = service
          .getLanguageConfiguration('unknown');
      expect(alphaAfter, isNot(same(alphaBefore)));
      expect(betaAfter, isNot(same(betaBefore)));
      expect(unknownAfter, isNot(same(unknownBefore)));
      expect(_opens(alphaAfter.underlyingConfig), <String>['<']);
      expect(_opens(betaAfter.underlyingConfig), <String>['<']);
      // Other fields of the registry composition are preserved (`:140-143`
      // combines the registry config with the customized brackets only).
      expect(alphaAfter.underlyingConfig.wordPattern, _configA.wordPattern);
      expect(betaAfter.underlyingConfig.comments!.lineComment, '#');
      // Unregistered languages hit upstream `:131-136`'s early return before
      // customized settings are applied.
      expect(unknownAfter.underlyingConfig.brackets, isEmpty);

      // The cache is hit again until the next change.
      expect(service.getLanguageConfiguration('alpha'), same(alphaAfter));
    });

    test(
      'clearing a global override restores brackets and fires global event',
      () {
        const LanguageConfiguration bracketConfig = LanguageConfiguration(
          brackets: <CharacterPair>[CharacterPair('{', '}')],
        );
        final LanguageConfigurationRegistry registry =
            LanguageConfigurationRegistry()..register('alpha', bracketConfig);
        final LanguageConfigurationService service =
            LanguageConfigurationService(registry: registry);
        addTearDown(service.dispose);

        service.setGlobalBracketsOverride(<CharacterPair>[_angle]);
        expect(
          _opens(service.getLanguageConfiguration('alpha').underlyingConfig),
          <String>['<'],
        );

        final List<LanguageConfigurationServiceChangeEvent> events =
            <LanguageConfigurationServiceChangeEvent>[];
        final MonacoDisposable subscription = service.onDidChange(events.add);
        addTearDown(subscription);

        service.setGlobalBracketsOverride(null);
        expect(events, hasLength(1));
        expect(events.single.languageId, isNull);
        expect(
          _opens(service.getLanguageConfiguration('alpha').underlyingConfig),
          <String>['{'],
        );
      },
    );

    test('re-setting an equal global override is a no-op', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()..register('alpha', _configA);
      final LanguageConfigurationService service = LanguageConfigurationService(
        registry: registry,
      );
      addTearDown(service.dispose);

      service.setGlobalBracketsOverride(<CharacterPair>[_angle]);
      final ResolvedLanguageConfiguration cached = service
          .getLanguageConfiguration('alpha');

      final List<LanguageConfigurationServiceChangeEvent> events =
          <LanguageConfigurationServiceChangeEvent>[];
      final MonacoDisposable subscription = service.onDidChange(events.add);
      addTearDown(subscription);

      // A fresh list with equal pairs is the same configuration value.
      service.setGlobalBracketsOverride(<CharacterPair>[
        const CharacterPair('<', '>'),
      ]);
      expect(events, isEmpty);
      expect(service.getLanguageConfiguration('alpha'), same(cached));
    });

    test(
      'a language-scoped override invalidates and fires only that language',
      () {
        final LanguageConfigurationRegistry registry =
            LanguageConfigurationRegistry()
              ..register(
                'alpha',
                const LanguageConfiguration(
                  brackets: <CharacterPair>[CharacterPair('{', '}')],
                  wordPattern: r'[a-z]+',
                ),
              )
              ..register(
                'beta',
                const LanguageConfiguration(
                  brackets: <CharacterPair>[CharacterPair('(', ')')],
                ),
              );
        final LanguageConfigurationService service =
            LanguageConfigurationService(registry: registry);
        addTearDown(service.dispose);
        final ResolvedLanguageConfiguration alphaBefore = service
            .getLanguageConfiguration('alpha');
        final ResolvedLanguageConfiguration betaBefore = service
            .getLanguageConfiguration('beta');
        expect(_opens(alphaBefore.underlyingConfig), <String>['{']);
        expect(_opens(betaBefore.underlyingConfig), <String>['(']);

        final List<LanguageConfigurationServiceChangeEvent> events =
            <LanguageConfigurationServiceChangeEvent>[];
        final MonacoDisposable subscription = service.onDidChange(events.add);
        addTearDown(subscription);

        service.setBracketsOverride('alpha', <CharacterPair>[_angle]);

        // Upstream `:94-99`: localConfigChanged -> `configurations.delete(id)`
        // -> `LanguageConfigurationServiceChangeEvent(languageId)`.
        expect(events, hasLength(1));
        expect(events.single.languageId, 'alpha');
        expect(events.single.affects('alpha'), isTrue);
        expect(events.single.affects('beta'), isFalse);

        final ResolvedLanguageConfiguration alphaAfter = service
            .getLanguageConfiguration('alpha');
        expect(alphaAfter, isNot(same(alphaBefore)));
        expect(_opens(alphaAfter.underlyingConfig), <String>['<']);
        // Other registered fields are preserved by the override combination.
        expect(alphaAfter.underlyingConfig.wordPattern, r'[a-z]+');
        // Only `alpha`'s cache entry was dropped.
        expect(service.getLanguageConfiguration('beta'), same(betaBefore));
        expect(_opens(betaBefore.underlyingConfig), <String>['(']);
      },
    );

    test(
      'optional predicate controls whether a language-scoped override fires',
      () {
        final Set<String> registered = <String>{'alpha'};
        final LanguageConfigurationRegistry registry =
            LanguageConfigurationRegistry();
        final LanguageConfigurationService service =
            LanguageConfigurationService(
              registry: registry,
              isRegisteredLanguageId: registered.contains,
            );
        addTearDown(service.dispose);
        final List<LanguageConfigurationServiceChangeEvent> events =
            <LanguageConfigurationServiceChangeEvent>[];
        final MonacoDisposable subscription = service.onDidChange(events.add);
        addTearDown(subscription);

        // Registered without a configuration: upstream `:137-143` applies the
        // customized brackets to the empty base configuration.
        final ResolvedLanguageConfiguration cached = service
            .getLanguageConfiguration('alpha');
        expect(cached.underlyingConfig.brackets, isEmpty);
        service.setBracketsOverride('alpha', <CharacterPair>[_angle]);
        expect(events, hasLength(1));
        expect(events.single.languageId, 'alpha');
        final ResolvedLanguageConfiguration after = service
            .getLanguageConfiguration('alpha');
        expect(after, isNot(same(cached)));
        expect(_opens(after.underlyingConfig), <String>['<']);

        // Registering beta in the predicate makes its local override emit.
        registered.add('beta');
        service.setBracketsOverride('beta', <CharacterPair>[_paren]);
        expect(events, hasLength(2));
        expect(events.last.languageId, 'beta');
        expect(
          _opens(service.getLanguageConfiguration('beta').underlyingConfig),
          <String>['('],
        );
      },
    );

    test(
      'local override beats global and falls back to global when removed',
      () {
        final LanguageConfigurationRegistry registry =
            LanguageConfigurationRegistry()
              ..register('alpha', _configA)
              ..register('beta', _configB);
        final LanguageConfigurationService service =
            LanguageConfigurationService(registry: registry);
        addTearDown(service.dispose);

        service.setGlobalBracketsOverride(<CharacterPair>[_angle]);
        service.setBracketsOverride('alpha', <CharacterPair>[_paren]);
        expect(
          _opens(service.getLanguageConfiguration('alpha').underlyingConfig),
          <String>['('],
        );
        expect(
          _opens(service.getLanguageConfiguration('beta').underlyingConfig),
          <String>['<'],
        );
        expect(service.bracketsOverrideFor('alpha')!.single.open, '(');
        expect(service.bracketsOverrideFor('beta')!.single.open, '<');
        final ResolvedLanguageConfiguration betaCached = service
            .getLanguageConfiguration('beta');

        final List<LanguageConfigurationServiceChangeEvent> events =
            <LanguageConfigurationServiceChangeEvent>[];
        final MonacoDisposable subscription = service.onDidChange(events.add);
        addTearDown(subscription);

        service.setBracketsOverride('alpha', null);
        expect(events, hasLength(1));
        expect(events.single.languageId, 'alpha');
        expect(service.bracketsOverrideFor('alpha')!.single.open, '<');
        expect(
          _opens(service.getLanguageConfiguration('alpha').underlyingConfig),
          <String>['<'],
        );
        expect(service.getLanguageConfiguration('beta'), same(betaCached));
      },
    );

    test('a local override for an unregistered language emits nothing and applies once registered', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry();
      final LanguageConfigurationService service = LanguageConfigurationService(
        registry: registry,
      );
      addTearDown(service.dispose);
      final List<LanguageConfigurationServiceChangeEvent> events =
          <LanguageConfigurationServiceChangeEvent>[];
      final MonacoDisposable subscription = service.onDidChange(events.add);
      addTearDown(subscription);

      // Cache an (unregistered) empty resolution first: upstream's local
      // branch only drops the cache inside the `isRegisteredLanguageId` check.
      final ResolvedLanguageConfiguration cached = service
          .getLanguageConfiguration('gamma');

      // Upstream `:94-99` only clears/fires for a registered language.
      service.setBracketsOverride('gamma', <CharacterPair>[_angle]);
      expect(events, isEmpty);
      // The override is stored and the unregistered cache entry is untouched.
      expect(service.bracketsOverrideFor('gamma'), hasLength(1));
      expect(service.getLanguageConfiguration('gamma'), same(cached));

      final MonacoDisposable registration = service.register('gamma', _configA);
      addTearDown(registration);
      expect(events, hasLength(1));
      expect(events.single.languageId, 'gamma');
      final ResolvedLanguageConfiguration resolved = service
          .getLanguageConfiguration('gamma');
      expect(resolved, isNot(same(cached)));
      expect(_opens(resolved.underlyingConfig), <String>['<']);
      expect(resolved.underlyingConfig.wordPattern, _configA.wordPattern);
    });

    test('rejects an empty language id for a scoped override', () {
      final LanguageConfigurationService service =
          LanguageConfigurationService();
      addTearDown(service.dispose);
      expect(
        () => service.setBracketsOverride('', <CharacterPair>[_angle]),
        throwsArgumentError,
      );
    });
  });

  group('LanguageConfigurationRegistry priority and composition', () {
    test('higher priority wins comments (upstream priorities test)', () {
      final LanguageConfigurationService service =
          LanguageConfigurationService();
      addTearDown(service.dispose);
      const String id = 'testLang1';

      // Upstream `languageConfiguration.test.ts:90-104`: register comment '1'
      // at priority 100 and '2' at priority 10, then expect '1'.
      final MonacoDisposable d1 = service.register(
        id,
        const LanguageConfiguration(comments: CommentRule(lineComment: '1')),
        100,
      );
      final MonacoDisposable d2 = service.register(
        id,
        const LanguageConfiguration(comments: CommentRule(lineComment: '2')),
        10,
      );
      addTearDown(d1);
      addTearDown(d2);
      expect(
        service
            .getLanguageConfiguration(id)
            .underlyingConfig
            .comments!
            .lineComment,
        '1',
      );

      // Disposing the winner invalidates the cache and falls back to the
      // lower-priority comment.
      d1();
      expect(
        service
            .getLanguageConfiguration(id)
            .underlyingConfig
            .comments!
            .lineComment,
        '2',
      );
      d2();
      expect(
        service.getLanguageConfiguration(id).underlyingConfig.comments,
        isNull,
      );
    });

    test('priority beats registration order in both directions', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry();
      final MonacoDisposable highFirst = registry.register(
        'x',
        const LanguageConfiguration(comments: CommentRule(lineComment: 'high')),
        10,
      );
      final MonacoDisposable lowAfter = registry.register(
        'x',
        const LanguageConfiguration(comments: CommentRule(lineComment: 'low')),
        0,
      );
      addTearDown(highFirst);
      addTearDown(lowAfter);
      expect(registry.get('x')!.comments!.lineComment, 'high');

      final MonacoDisposable lowFirst = registry.register(
        'y',
        const LanguageConfiguration(comments: CommentRule(lineComment: 'low')),
        0,
      );
      final MonacoDisposable highAfter = registry.register(
        'y',
        const LanguageConfiguration(comments: CommentRule(lineComment: 'high')),
        10,
      );
      addTearDown(lowFirst);
      addTearDown(highAfter);
      expect(registry.get('y')!.comments!.lineComment, 'high');
    });

    test('registrations compose per field; higher entries replace whole fields', () {
      const LanguageConfiguration low = LanguageConfiguration(
        comments: CommentRule(
          lineComment: '//',
          blockComment: BlockCommentConfig(start: '/*', end: '*/'),
        ),
        wordPattern: r'[a-z]+',
        indentationRules: IndentationRules(
          increaseIndentPattern: r'\{$',
          decreaseIndentPattern: r'^\}',
        ),
        brackets: <CharacterPair>[CharacterPair('{', '}')],
      );
      const LanguageConfiguration high = LanguageConfiguration(
        comments: CommentRule(lineComment: '#'),
        brackets: <CharacterPair>[CharacterPair('[', ']')],
        onEnterRules: <OnEnterRule>[
          OnEnterRule(
            afterPattern: r'$',
            beforePattern: r'^',
            action: OnEnterAction.indent,
          ),
        ],
        autoClosingPairs: <CharacterPair>[CharacterPair('(', ')')],
      );
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry();
      final LanguageConfigurationService service = LanguageConfigurationService(
        registry: registry,
      );
      addTearDown(service.dispose);
      final MonacoDisposable lowRegistration = service.register(
        'alpha',
        low,
        0,
      );
      final MonacoDisposable highRegistration = service.register(
        'alpha',
        high,
        10,
      );
      addTearDown(lowRegistration);
      addTearDown(highRegistration);

      final LanguageConfiguration resolved = service
          .getLanguageConfiguration('alpha')
          .underlyingConfig;
      // Higher-priority fields replace the corresponding lower fields...
      expect(resolved.comments!.lineComment, '#');
      // ...as a whole: upstream `entry.comments || result.comments` does not
      // merge nested comment rules.
      expect(resolved.comments!.blockComment, isNull);
      expect(_opens(resolved), <String>['[']);
      expect(resolved.onEnterRules, hasLength(1));
      expect(
        resolved.effectiveAutoClosingPairs
            .map((CharacterPair pair) => pair.open)
            .toList(),
        <String>['('],
      );
      // Fields only the lower registration defines survive.
      expect(resolved.wordPattern, r'[a-z]+');
      expect(resolved.indentationRules, same(low.indentationRules));

      // Disposing the higher registration falls back to the lower fields.
      highRegistration();
      final LanguageConfiguration fallback = service
          .getLanguageConfiguration('alpha')
          .underlyingConfig;
      expect(fallback.comments!.lineComment, '//');
      expect(fallback.comments!.blockComment!.start, '/*');
      expect(_opens(fallback), <String>['{']);
      expect(fallback.onEnterRules, isEmpty);
      // With no explicit auto-closing list, the restored lower brackets are the
      // effective auto-closing pairs.
      expect(
        fallback.effectiveAutoClosingPairs
            .map((CharacterPair pair) => pair.open)
            .toList(),
        <String>['{'],
      );
    });

    test(
      'an explicit empty list from a higher entry overrides a lower list',
      () {
        final LanguageConfigurationRegistry registry =
            LanguageConfigurationRegistry();
        final MonacoDisposable lower = registry.register(
          'x',
          const LanguageConfiguration(
            brackets: <CharacterPair>[CharacterPair('{', '}')],
            autoClosingPairs: <CharacterPair>[CharacterPair('{', '}')],
            onEnterRules: <OnEnterRule>[
              OnEnterRule(
                afterPattern: r'$',
                beforePattern: r'^',
                action: OnEnterAction.indent,
              ),
            ],
          ),
        );
        final MonacoDisposable higher = registry.register(
          'x',
          const LanguageConfiguration(
            brackets: <CharacterPair>[],
            autoClosingPairs: <CharacterPair>[],
            onEnterRules: <OnEnterRule>[],
          ),
          10,
        );
        addTearDown(lower);
        addTearDown(higher);

        final LanguageConfiguration resolved = registry.get('x')!;
        expect(resolved.brackets, isEmpty);
        expect(resolved.onEnterRules, isEmpty);
        // `effectiveAutoClosingPairs` honours the explicit empty auto-closing
        // list and does not fall back to brackets.
        expect(resolved.effectiveAutoClosingPairs, isEmpty);

        // Disposing the higher entry restores the lower lists.
        higher();
        final LanguageConfiguration fallback = registry.get('x')!;
        expect(_opens(fallback), <String>['{']);
        expect(fallback.effectiveAutoClosingPairs, hasLength(1));
        expect(fallback.onEnterRules, hasLength(1));
      },
    );

    test('equal priority lets later registration win per field and disposal fall back', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry();
      final LanguageConfigurationService service = LanguageConfigurationService(
        registry: registry,
      );
      addTearDown(service.dispose);
      final MonacoDisposable d1 = service.register('x', _configA);
      final MonacoDisposable d2 = service.register('x', _configB);
      addTearDown(d1);
      addTearDown(d2);

      expect(
        service
            .getLanguageConfiguration('x')
            .underlyingConfig
            .comments!
            .lineComment,
        '#',
      );
      expect(
        service.getLanguageConfiguration('x').underlyingConfig.wordPattern,
        _configB.wordPattern,
      );
      // `_configB` defines every field `_configA` declares, so the composed
      // value equals the winner and the port returns that registration object
      // itself (identity-preserving shortcut around the combine step).
      expect(
        service.getLanguageConfiguration('x').underlyingConfig,
        same(_configB),
      );
      d2();
      expect(
        service
            .getLanguageConfiguration('x')
            .underlyingConfig
            .comments!
            .lineComment,
        '//',
      );
      expect(
        service.getLanguageConfiguration('x').underlyingConfig.wordPattern,
        _configA.wordPattern,
      );
      d1();
      expect(
        service.getLanguageConfiguration('x').underlyingConfig.comments,
        isNull,
      );
    });

    test(
      'registry caches the resolved composition until a registration changes',
      () {
        final LanguageConfigurationRegistry registry =
            LanguageConfigurationRegistry();
        final MonacoDisposable low = registry.register('x', _configA, 0);
        final MonacoDisposable high = registry.register(
          'x',
          const LanguageConfiguration(wordPattern: r'[0-9]+'),
          10,
        );
        addTearDown(low);
        addTearDown(high);

        final LanguageConfiguration first = registry.get('x')!;
        final LanguageConfiguration second = registry.get('x')!;
        expect(second, same(first)); // cached composed config
        // [getLanguageConfiguration] is the upstream-named accessor for [get].
        expect(registry.getLanguageConfiguration('x'), same(first));
        expect(first.wordPattern, r'[0-9]+');
        expect(first.comments!.lineComment, '//');

        // Adding a registration clears `_resolved` (`:208`).
        final MonacoDisposable added = registry.register(
          'x',
          const LanguageConfiguration(wordPattern: r'[A-Z]+'),
          20,
        );
        addTearDown(added);
        final LanguageConfiguration third = registry.get('x')!;
        expect(third, isNot(same(first)));
        expect(third.wordPattern, r'[A-Z]+');
        expect(third.comments!.lineComment, '//');

        // Disposal also clears `_resolved` (`:213`); fields fall back.
        added();
        final LanguageConfiguration fourth = registry.get('x')!;
        expect(fourth, isNot(same(third)));
        expect(fourth.wordPattern, r'[0-9]+');
      },
    );
  });
}
