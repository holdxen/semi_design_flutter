import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

void main() {
  group('LanguageFeatureRegistry', () {
    test('selects by language id and pattern with priority order', () {
      final LanguageFeatureRegistry<String> registry =
          LanguageFeatureRegistry<String>();
      final MonacoDisposable d1 = registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: 'exact',
        priority: 1,
      );
      registry.register(
        selector: LanguageSelector.pattern(RegExp(r'^dart')),
        provider: 'pattern',
        priority: 5,
      );
      expect(registry.providersFor('dart'), <String>['pattern', 'exact']);
      expect(registry.providersFor('dart-extra'), <String>['pattern']);
      expect(registry.providersFor('json'), isEmpty);
      d1();
      d1(); // idempotent
      expect(registry.providersFor('dart'), <String>['pattern']);
    });

    test('onDidChange notifies on register and disposal', () {
      final LanguageFeatureRegistry<String> registry =
          LanguageFeatureRegistry<String>();
      int notifications = 0;
      final MonacoDisposable stop =
          registry.onDidChange(() => notifications++);

      final MonacoDisposable dispose = registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: 'p',
      );
      expect(notifications, 1);

      dispose();
      expect(notifications, 2);
      dispose(); // idempotent: no second notification
      expect(notifications, 2);

      stop();
      registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: 'q',
      );
      expect(notifications, 2);
    });

    test('highestPriorityGroupFor orders equal priorities '
        'later-registration-first', () {
      // Upstream `LanguageFeatureRegistry._compareByScoreAndTime`
      // (`languageFeatureRegistry.ts:206-227`): higher score first, then a
      // later `_time` first.
      final LanguageFeatureRegistry<String> registry =
          LanguageFeatureRegistry<String>();
      registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: 'early',
        priority: 5,
      );
      registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: 'late',
        priority: 5,
      );
      registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: 'low',
        priority: 1,
      );
      expect(registry.highestPriorityGroupFor('dart'), <String>[
        'late',
        'early',
      ]);
    });

    test('providersFor orders equal priorities later-registration-first', () {
      // Upstream `LanguageFeatureRegistry.ordered(model)` uses the same
      // `_compareByScoreAndTime` comparator as `orderedGroups(model)[0]`
      // (`languageFeatureRegistry.ts:134-156,206-227`): higher score first,
      // then later `_time` first.
      final LanguageFeatureRegistry<String> registry =
          LanguageFeatureRegistry<String>();
      registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: 'early',
        priority: 5,
      );
      registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: 'late',
        priority: 5,
      );
      registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: 'low',
        priority: 1,
      );
      registry.register(
        selector: LanguageSelector.pattern(RegExp(r'^dart')),
        provider: 'latest-pattern',
        priority: 5,
      );
      expect(registry.providersFor('dart'), <String>[
        'latest-pattern',
        'late',
        'early',
        'low',
      ]);
      expect(registry.providersFor('dart-extra'), <String>['latest-pattern']);
      expect(registry.providersFor('json'), isEmpty);
    });
  });

  group('LanguageFeatureRegistry.topPriorityProvidersFor', () {
    test('returns every provider sharing the highest priority, later '
        'registration first', () {
      final LanguageFeatureRegistry<String> registry =
          LanguageFeatureRegistry<String>();
      registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: 'low',
        priority: 1,
      );
      registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: 'top-first',
        priority: 5,
      );
      registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: 'mid',
        priority: 3,
      );
      registry.register(
        selector: LanguageSelector.pattern(RegExp(r'^dart')),
        provider: 'top-second',
        priority: 5,
      );
      registry.register(
        selector: const LanguageSelector.language('json'),
        provider: 'json-top',
        priority: 99,
      );
      // Equal priorities are ordered later-registration-first, matching
      // upstream `orderedGroups(model)[0]` (`languageFeatureRegistry.ts:
      // 206-227`).
      expect(registry.topPriorityProvidersFor('dart'), <String>[
        'top-second',
        'top-first',
      ]);
      expect(registry.topPriorityProvidersFor('dart-extra'), <String>[
        'top-second',
      ]);
      expect(registry.topPriorityProvidersFor('json'), <String>['json-top']);
      expect(registry.topPriorityProvidersFor('rust'), isEmpty);
    });

    test('keeps only the matching highest group after disposal', () {
      final LanguageFeatureRegistry<String> registry =
          LanguageFeatureRegistry<String>();
      final MonacoDisposable disposeHigh = registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: 'high',
        priority: 5,
      );
      registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: 'low',
        priority: 1,
      );
      expect(registry.topPriorityProvidersFor('dart'), <String>['high']);
      disposeHigh();
      expect(registry.topPriorityProvidersFor('dart'), <String>['low']);
    });
  });

  group('CancellationToken', () {
    test('cancellation propagates to the token', () {
      final CancellationTokenSource source = CancellationTokenSource();
      expect(source.token.isCancelled, isFalse);
      source.cancel();
      expect(source.token.isCancelled, isTrue);
      expect(() => source.token.throwIfCancelled(), throwsStateError);
    });
  });

  group('MarkerService', () {
    test('replaces markers per owner and filters by severity', () {
      final MarkerService service = MarkerService();
      final Object modelA = Object();
      final Object modelB = Object();
      int notifications = 0;
      service.addListener(() => notifications++);
      final List<MarkerData> markers = <MarkerData>[
        MarkerData(
          range: Range(1, 1, 1, 2),
          severity: MarkerSeverity.error,
          message: 'first',
        ),
        MarkerData(
          range: Range(2, 1, 2, 2),
          severity: MarkerSeverity.warning,
          message: 'second',
        ),
      ];
      service.setMarkers(modelA, 'lint', markers);
      expect(service.markersFor(modelA), hasLength(2));
      expect(service.markersFor(modelA, severity: MarkerSeverity.error), hasLength(1));

      service.setMarkers(modelA, 'lint', markers.sublist(0, 1));
      expect(service.markersFor(modelA), hasLength(1));
      expect(service.ownersFor(modelA), <String>['lint']);

      service.setMarkers(modelB, 'lint', markers);
      expect(service.markersFor(modelA), hasLength(1));
      service.removeAll(modelA);
      expect(service.markersFor(modelA), isEmpty);
      expect(service.markersFor(modelB), hasLength(2));
      expect(notifications, greaterThan(0));
      service.dispose();
    });
  });
}
