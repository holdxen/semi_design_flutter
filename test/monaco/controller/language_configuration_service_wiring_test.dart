// Upstream-derived tests for wiring `LanguageConfigurationService` into
// `MonacoEditorController` (wave127).
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/common/languages/languageConfigurationRegistry.ts:35-121`
//     — `ILanguageConfigurationService` / `LanguageConfigurationService`: the
//     resolved-configuration cache, the service-wide `onDidChange` emitter, and
//     the global (`undefined` language id) vs language-scoped change events
//     (`:80-106`). `LanguageConfigurationServiceChangeEvent.affects`
//     (`:49-55`) is `!languageId ? true : languageId === languageId`.
//   * `src/vs/editor/common/model/textModel.ts:408-411` — the model subscribes
//     to `languageConfigurationService.onDidChange` and forwards the event to
//     the tokenization part.
//   * `src/vs/editor/common/model/tokens/tokenizationTextModelPart.ts:127-131`
//     — `if (e.affects(this._languageId)) fire(onDidChangeLanguageConfiguration)`.
//   * `src/vs/editor/common/viewModel/viewModelImpl.ts:76,88,528-536` — the
//     view model receives `ILanguageConfigurationService` and recreates its
//     `CursorConfiguration` on `onDidChangeLanguageConfiguration`.
//   * `src/vs/editor/common/cursorCommon.ts:157-217` — reads resolved
//     configurations through `languageConfigurationService.
//     getLanguageConfiguration(languageId)`.
//
// The port's controller previously subscribed to the raw
// `LanguageConfigurationRegistry.onDidChange` and filtered an exact
// `event.languageId` equality, so service-level global events (null language
// id, e.g. an `editor.language.brackets` override) never reached the editor's
// consumers. It now subscribes to the injected (or controller-owned)
// `LanguageConfigurationService.onDidChange` and filters with
// `event.affects(_languageId)`.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart'
    show MonacoDisposable;

const LanguageConfiguration _configA = LanguageConfiguration(
  wordPattern: r'[a-z]+',
  brackets: <CharacterPair>[CharacterPair('(', ')')],
);

const LanguageConfiguration _configB = LanguageConfiguration(
  wordPattern: r'[A-Z]+',
  brackets: <CharacterPair>[CharacterPair('{', '}')],
);

const List<CharacterPair> _angleBrackets = <CharacterPair>[
  CharacterPair('<', '>'),
];

List<String> _opens(LanguageConfiguration? configuration) => <String>[
  if (configuration != null)
    for (final CharacterPair pair in configuration.brackets) pair.open,
];

/// Registry that counts resolved-configuration lookups, so tests can prove the
/// service cache is reused and invalidated at the right granularity.
class _CountingRegistry extends LanguageConfigurationRegistry {
  int getCalls = 0;

  @override
  LanguageConfiguration? get(String languageId) {
    getCalls++;
    return super.get(languageId);
  }
}

/// A service whose `onDidChange` stream can be driven with an arbitrary event,
/// including the empty-language-id global form that the public setters never
/// emit (`affects` treats both null and '' as global).
class _ManualChangeService extends LanguageConfigurationService {
  _ManualChangeService({super.registry});

  final List<void Function(LanguageConfigurationServiceChangeEvent)>
  _listeners = <void Function(LanguageConfigurationServiceChangeEvent)>[];

  @override
  MonacoDisposable onDidChange(
    void Function(LanguageConfigurationServiceChangeEvent event) listener,
  ) {
    _listeners.add(listener);
    bool disposed = false;
    return () {
      if (disposed) return;
      disposed = true;
      _listeners.remove(listener);
    };
  }

  void emit(LanguageConfigurationServiceChangeEvent event) {
    for (final void Function(LanguageConfigurationServiceChangeEvent) listener
        in List<void Function(LanguageConfigurationServiceChangeEvent)>.of(
          _listeners,
        )) {
      listener(event);
    }
  }
}

void main() {
  group('MonacoEditorController LanguageConfigurationService wiring', () {
    test(
      'accepts an injected service and reads the resolved cache through it',
      () {
        final _CountingRegistry registry = _CountingRegistry()
          ..register('mylang', _configA);
        final LanguageConfigurationService service =
            LanguageConfigurationService(registry: registry);
        final MonacoEditorController controller = MonacoEditorController(
          text: 'ab',
          languageId: 'mylang',
          languageConfigurationService: service,
        );
        addTearDown(() {
          controller.dispose();
          service.dispose();
        });

        expect(controller.languageConfigurationService, same(service));
        expect(controller.languageConfigurationRegistry, same(registry));
        expect(
          controller.languageConfigurationRegistry,
          same(service.registry),
        );

        // The injected service subscribes to its registry; the controller
        // subscribes to the service (not to the registry directly).
        expect(registry.hasChangeListeners, isTrue);
        expect(service.hasChangeListeners, isTrue);

        registry.getCalls = 0;
        final LanguageConfiguration? first = controller.languageConfiguration;
        expect(first, isNotNull);
        expect(registry.getCalls, 1);

        // The second read is served from the service's resolved cache: no
        // registry lookup and the same instance is returned.
        final LanguageConfiguration? second = controller.languageConfiguration;
        expect(identical(second, first), isTrue);
        expect(registry.getCalls, 1);
        expect(
          identical(
            service.getLanguageConfiguration('mylang').underlyingConfig,
            first,
          ),
          isTrue,
        );
      },
    );

    test('an injected service stays caller-owned after controller dispose', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()..register('mylang', _configA);
      final LanguageConfigurationService service = LanguageConfigurationService(
        registry: registry,
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'ab',
        languageId: 'mylang',
        languageConfigurationService: service,
      );
      addTearDown(service.dispose);

      expect(service.hasChangeListeners, isTrue);
      controller.dispose();

      // The controller dropped its own subscription but did not dispose the
      // shared service (upstream's `ILanguageConfigurationService` is a
      // singleton; its listeners live for the service's lifetime).
      expect(service.hasChangeListeners, isFalse);
      expect(registry.hasChangeListeners, isTrue);

      int events = 0;
      service.onDidChange((_) => events++);
      registry.register('mylang', _configB);
      expect(events, 1);
      expect(
        _opens(service.getLanguageConfiguration('mylang').underlyingConfig),
        <String>['{'],
      );

      service.dispose();
      expect(registry.hasChangeListeners, isFalse);
    });

    test('without an injected service the controller wraps its registry, owns '
        'the wrapper, and still invalidates its cache on registry changes', () {
      final _CountingRegistry registry = _CountingRegistry()
        ..register('mylang', _configA);
      int events = 0;
      final MonacoEditorController controller = MonacoEditorController(
        text: 'ab',
        languageId: 'mylang',
        languageConfigurations: registry,
      );
      addTearDown(controller.dispose);
      controller.addLanguageConfigurationChangeListener(() => events++);

      final LanguageConfigurationService service =
          controller.languageConfigurationService;
      expect(controller.languageConfigurationRegistry, same(registry));
      expect(service.registry, same(registry));
      expect(service.hasChangeListeners, isTrue);
      // The service wraps the registry; only the service subscribes to it.
      expect(registry.hasChangeListeners, isTrue);

      registry.getCalls = 0;
      final LanguageConfiguration? first = controller.languageConfiguration;
      expect(first, isNotNull);
      expect(_opens(first), <String>['(']);
      expect(registry.getCalls, 1);
      expect(identical(controller.languageConfiguration, first), isTrue);
      expect(registry.getCalls, 1);

      // A registry change propagates through the service, fires the
      // controller listener and drops only this language's cached entry.
      registry.register('mylang', _configB);
      expect(events, 1);
      final LanguageConfiguration? second = controller.languageConfiguration;
      expect(second, isNotNull);
      expect(_opens(second), <String>['{']);
      expect(identical(second, first), isFalse);
      expect(registry.getCalls, 2);
      expect(identical(controller.languageConfiguration, second), isTrue);
      expect(registry.getCalls, 2);

      // Disposing the controller disposes the service it created, which
      // detaches the registry subscription (as before wave127).
      controller.dispose();
      expect(registry.hasChangeListeners, isFalse);
      expect(service.hasChangeListeners, isFalse);
    });

    test('global events reach every language; language-scoped events only '
        'the affected language', () {
      final _CountingRegistry registry = _CountingRegistry()
        ..register('mylang', _configA)
        ..register('other', _configA);
      final LanguageConfigurationService service = LanguageConfigurationService(
        registry: registry,
      );
      final MonacoEditorController controllerA = MonacoEditorController(
        text: 'ab',
        languageId: 'mylang',
        languageConfigurationService: service,
      );
      final MonacoEditorController controllerB = MonacoEditorController(
        text: 'ab',
        languageId: 'other',
        languageConfigurationService: service,
      );
      addTearDown(() {
        controllerA.dispose();
        controllerB.dispose();
        service.dispose();
      });
      int eventsA = 0;
      int eventsB = 0;
      controllerA.addLanguageConfigurationChangeListener(() => eventsA++);
      controllerB.addLanguageConfigurationChangeListener(() => eventsB++);

      registry.getCalls = 0;
      final LanguageConfiguration? a0 = controllerA.languageConfiguration;
      final LanguageConfiguration? b0 = controllerB.languageConfiguration;
      expect(_opens(a0), <String>['(']);
      expect(_opens(b0), <String>['(']);
      expect(registry.getCalls, 2);
      // Repeated reads stay on the service cache (no registry lookup).
      expect(identical(controllerA.languageConfiguration, a0), isTrue);
      expect(identical(controllerB.languageConfiguration, b0), isTrue);
      expect(registry.getCalls, 2);

      // `editor.language.brackets` global override: `LanguageConfigurationService
      // .setGlobalBracketsOverride` clears the whole cache and fires the
      // `languageId: null` global event (`languageConfigurationRegistry.ts:80-
      // 92`). Both editors are affected via `event.affects(languageId)`.
      service.setGlobalBracketsOverride(_angleBrackets);
      expect(eventsA, 1);
      expect(eventsB, 1);
      final LanguageConfiguration? a1 = controllerA.languageConfiguration;
      final LanguageConfiguration? b1 = controllerB.languageConfiguration;
      expect(_opens(a1), <String>['<']);
      expect(_opens(b1), <String>['<']);
      // The global override cleared every cached configuration, so both
      // languages re-resolve through the registry once.
      expect(registry.getCalls, 4);
      expect(identical(controllerA.languageConfiguration, a1), isTrue);
      expect(identical(controllerB.languageConfiguration, b1), isTrue);
      expect(registry.getCalls, 4);

      // A language-scoped override fires a `languageId: 'mylang'` event: only
      // that language's cache entry is dropped and only its editor recomputes
      // (`languageConfigurationRegistry.ts:94-99`).
      final List<CharacterPair> curly = <CharacterPair>[
        CharacterPair('{', '}'),
      ];
      service.setBracketsOverride('mylang', curly);
      expect(eventsA, 2);
      expect(eventsB, 1);
      final LanguageConfiguration? a2 = controllerA.languageConfiguration;
      expect(_opens(a2), <String>['{']);
      expect(registry.getCalls, 5);
      // `other` was untouched: no recomputation and the same cached object.
      final LanguageConfiguration? b2 = controllerB.languageConfiguration;
      expect(identical(b2, b1), isTrue);
      expect(registry.getCalls, 5);

      // A change to an unrelated language is dropped by `affects`.
      final _CountingRegistry otherRegistry = _CountingRegistry();
      final LanguageConfigurationService scopedService =
          LanguageConfigurationService(registry: otherRegistry);
      final MonacoEditorController scopedController = MonacoEditorController(
        text: 'ab',
        languageId: 'mylang',
        languageConfigurationService: scopedService,
      );
      addTearDown(() {
        scopedController.dispose();
        scopedService.dispose();
      });
      int scopedEvents = 0;
      scopedController.addLanguageConfigurationChangeListener(
        () => scopedEvents++,
      );
      otherRegistry.register('other', _configA);
      expect(scopedEvents, 0);
      otherRegistry.register('mylang', _configA);
      expect(scopedEvents, 1);
    });

    test('a language-scoped brackets override replaces the registered pairs '
        'through the service cache', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()..register('mylang', _configA);
      final LanguageConfigurationService service = LanguageConfigurationService(
        registry: registry,
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'ab',
        languageId: 'mylang',
        languageConfigurationService: service,
      );
      addTearDown(() {
        controller.dispose();
        service.dispose();
      });
      int events = 0;
      controller.addLanguageConfigurationChangeListener(() => events++);

      final LanguageConfiguration? before = controller.languageConfiguration;
      expect(_opens(before), <String>['(']);

      service.setBracketsOverride('mylang', _angleBrackets);
      expect(events, 1);
      final LanguageConfiguration? after = controller.languageConfiguration;
      expect(_opens(after), <String>['<']);
      expect(after!.wordPattern, _configA.wordPattern);
      expect(identical(after, before), isFalse);
      // The override is part of the cached resolved configuration.
      expect(identical(controller.languageConfiguration, after), isTrue);
      expect(
        identical(
          service.getLanguageConfiguration('mylang').underlyingConfig,
          after,
        ),
        isTrue,
      );

      // Setting the same override again is a no-op upstream (no event).
      service.setBracketsOverride('mylang', <CharacterPair>[
        CharacterPair('<', '>'),
      ]);
      expect(events, 1);

      // Removing the override falls back to the registered brackets.
      service.setBracketsOverride('mylang', null);
      expect(events, 2);
      final LanguageConfiguration? restored = controller.languageConfiguration;
      expect(_opens(restored), <String>['(']);
    });

    test('the controller filters service events with affects(), so an empty '
        'language id is global too', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()..register('mylang', _configA);
      final _ManualChangeService service = _ManualChangeService(
        registry: registry,
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'ab',
        languageId: 'mylang',
        languageConfigurationService: service,
      );
      addTearDown(() {
        controller.dispose();
        service.dispose();
      });
      int events = 0;
      controller.addLanguageConfigurationChangeListener(() => events++);

      // `affects`: null (undefined upstream) is global.
      service.emit(const LanguageConfigurationServiceChangeEvent(null));
      expect(events, 1);

      // An empty language id is falsy upstream (`!this.languageId`), so it is
      // global as well rather than an ordinary equality match.
      service.emit(const LanguageConfigurationServiceChangeEvent(''));
      expect(events, 2);

      // A different language does not affect this editor.
      service.emit(const LanguageConfigurationServiceChangeEvent('other'));
      expect(events, 2);

      // The editor's own language does.
      service.emit(const LanguageConfigurationServiceChangeEvent('mylang'));
      expect(events, 3);
    });

    test('a controller mixing registry and service only accepts the service\'s '
        'own registry', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry();
      final LanguageConfigurationRegistry other =
          LanguageConfigurationRegistry();
      final LanguageConfigurationService service = LanguageConfigurationService(
        registry: registry,
      );
      addTearDown(service.dispose);

      expect(
        () => MonacoEditorController(
          text: 'ab',
          languageConfigurations: other,
          languageConfigurationService: service,
        ),
        throwsArgumentError,
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'ab',
        languageConfigurations: registry,
        languageConfigurationService: service,
      );
      addTearDown(controller.dispose);
      expect(controller.languageConfigurationRegistry, same(registry));
    });

    test('a controller with no explicit registry or tokenization provider '
        'still uses the shared default registry through a service', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'ab',
        languageId: 'plaintext',
      );
      addTearDown(controller.dispose);

      expect(
        controller.languageConfigurationRegistry,
        same(defaultLanguageConfigurations),
      );
      expect(
        controller.languageConfigurationService.registry,
        same(defaultLanguageConfigurations),
      );
      expect(controller.tokenizationRegistry, isNull);
      expect(controller.languageConfiguration, isNull);

      int events = 0;
      controller.addLanguageConfigurationChangeListener(() => events++);
      final MonacoDisposable registration = defaultLanguageConfigurations
          .register('wave127-legacy', _configA);
      addTearDown(registration);

      // A new language does not affect the active `plaintext` language.
      expect(events, 0);
      expect(controller.languageConfiguration, isNull);

      controller.languageId = 'wave127-legacy';
      expect(controller.languageConfiguration, isNotNull);
      expect(_opens(controller.languageConfiguration), <String>['(']);

      final MonacoDisposable secondRegistration = defaultLanguageConfigurations
          .register('wave127-legacy', _configB);
      addTearDown(secondRegistration);
      expect(events, 1);
      expect(_opens(controller.languageConfiguration), <String>['{']);

      registration();
      expect(events, 2);
      // The later registration is still live, so the resolved configuration
      // falls back to it and is still non-null.
      expect(_opens(controller.languageConfiguration), <String>['{']);

      secondRegistration();
      expect(events, 3);
      expect(controller.languageConfiguration, isNull);
    });
  });
}
