// Upstream-derived tests for `LanguageConfigurationRegistry.onDidChange`
// (`src/vs/editor/common/languages/languageConfigurationRegistry.ts` at
// VS Code `bfbf12b35b9`).
//
// Upstream (`:296-344`):
//
//   public readonly onDidChange: Event<LanguageConfigurationChangeEvent>
//     = this._onDidChange.event;
//
//   public register(languageId, configuration, priority = 0): IDisposable {
//     ...
//     const disposable = entries.register(configuration, priority);
//     this._onDidChange.fire(new LanguageConfigurationChangeEvent(languageId));
//     return markAsSingleton(toDisposable(() => {
//       disposable.dispose();
//       this._onDidChange.fire(new LanguageConfigurationChangeEvent(languageId));
//     }));
//   }
//
// `LanguageConfigurationService` listens to that event, clears its resolved
// configuration cache for the language and fires its own
// `LanguageConfigurationServiceChangeEvent(languageId)` (`:103-106`), which
// `TextModel` forwards to the tokenization/bracket-pairs parts (`textModel.ts:
// 408-411`). The service layer (`LanguageConfigurationService`, its cache,
// `affects` and bracket overrides) is covered by
// `language_configuration_service_test.dart`; this file pins the
// registry-level event and the returned disposable.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart'
    show MonacoDisposable;

const LanguageConfiguration _configA = LanguageConfiguration(
  wordPattern: r'[a-z]+',
);

const LanguageConfiguration _configB = LanguageConfiguration(
  wordPattern: r'[A-Z]+',
);

void main() {
  group('LanguageConfigurationRegistry.onDidChange', () {
    test('register fires the language id and disposal fires again', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry();
      final List<String> events = <String>[];
      final MonacoDisposable subscription = registry.onDidChange(
        (LanguageConfigurationChangeEvent event) => events.add(event.languageId),
      );
      addTearDown(subscription);

      expect(registry.get('mylang'), isNull);
      expect(registry.hasChangeListeners, isTrue);

      // Upstream `:337`: `onDidChange.fire(new
      // LanguageConfigurationChangeEvent(languageId))` right after adding the
      // entry.
      final MonacoDisposable registration =
          registry.register('mylang', _configA);
      expect(events, <String>['mylang']);
      expect(registry.get('mylang'), same(_configA));
      expect(registry.languageIds, contains('mylang'));

      // Upstream `:341`: the registration disposable fires the same event after
      // removing the entry, so the resolved configuration cache is dropped.
      registration();
      expect(events, <String>['mylang', 'mylang']);
      expect(registry.get('mylang'), isNull);
      expect(registry.languageIds, isNot(contains('mylang')));
    });

    test('a replaced configuration is the active one while both exist', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry();
      final List<String> events = <String>[];
      registry.onDidChange(
        (LanguageConfigurationChangeEvent event) => events.add(event.languageId),
      );

      final MonacoDisposable first =
          registry.register('mylang', _configA);
      final MonacoDisposable second =
          registry.register('mylang', _configB);

      // Upstream resolves multiple registrations for one language by priority
      // and composes their fields (ComposedLanguageConfiguration); at equal
      // priority the later registration wins per field. Both registrations
      // here define only `wordPattern`, so `_configB` fully shadows
      // `_configA` and the registry returns `_configB` itself.
      expect(events, <String>['mylang', 'mylang']);
      expect(registry.get('mylang'), same(_configB));
      expect(registry.languageIds.where((String id) => id == 'mylang'),
          hasLength(1));

      // Disposing the newer registration removes only it: upstream's
      // ComposedLanguageConfiguration falls back to the remaining entry.
      second();
      expect(events, <String>['mylang', 'mylang', 'mylang']);
      expect(registry.get('mylang'), same(_configA));
      expect(registry.languageIds, contains('mylang'));

      first();
      expect(events, hasLength(4));
      expect(registry.get('mylang'), isNull);
      expect(registry.languageIds, isNot(contains('mylang')));
    });

    test('disposing an older registration still fires and keeps the newer', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry();
      int events = 0;
      registry.onDidChange((_) => events++);

      final MonacoDisposable first = registry.register('mylang', _configA);
      final MonacoDisposable second = registry.register('mylang', _configB);
      events = 0;

      // Upstream's registration disposable always fires the change event on
      // dispose, even if the resolved configuration is unchanged because a
      // higher-priority registration remains.
      first();
      expect(events, 1);
      expect(registry.get('mylang'), same(_configB));

      // The already-disposed registration is inert; the newer one still works.
      first();
      expect(events, 1);
      second();
      expect(events, 2);
      expect(registry.get('mylang'), isNull);
    });

    test('disposing the returned handle twice fires only once', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry();
      int events = 0;
      registry.onDidChange((_) => events++);
      final MonacoDisposable registration =
          registry.register('mylang', _configA);
      events = 0;

      registration();
      registration();
      expect(events, 1);
    });

    test('unsubscribing the listener stops further events', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry();
      int events = 0;
      final MonacoDisposable subscription =
          registry.onDidChange((_) => events++);

      registry.register('mylang', _configA);
      expect(events, 1);

      subscription();
      subscription();
      registry.register('mylang', _configB);
      expect(events, 1);
      expect(registry.hasChangeListeners, isFalse);
    });

    test('a listener unsubscribing during notification is handled safely', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry();
      final List<String> first = <String>[];
      final List<String> second = <String>[];
      late MonacoDisposable secondSubscription;
      registry.onDidChange((LanguageConfigurationChangeEvent event) {
        first.add(event.languageId);
        secondSubscription();
      });
      secondSubscription = registry.onDidChange(
        (LanguageConfigurationChangeEvent event) => second.add(event.languageId),
      );

      // Listeners are iterated from a snapshot: the listener registered at
      // notification time still sees this event, mirroring the port's
      // LanguageFeatureRegistry notification, then no longer sees later ones.
      registry.register('mylang', _configA);
      expect(first, <String>['mylang']);
      expect(second, <String>['mylang']);

      registry.register('mylang', _configB);
      expect(first, <String>['mylang', 'mylang']);
      expect(second, <String>['mylang']);
    });
  });
}
