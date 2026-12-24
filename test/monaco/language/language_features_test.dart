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
      // (`languageFeatureRegistry.ts:210-232`): higher score first, then
      // non-builtin before builtin, then a later `_time` first.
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
      // (`languageFeatureRegistry.ts:134-156,210-232`): higher score first,
      // then non-builtin before builtin, then later `_time` first.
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

  group('LanguageFeatureRegistry registration label', () {
    // Upstream `LanguageFeatureRegistry.register(selector, provider)`
    // (`languageFeatureRegistry.ts:66-73`) has no label parameter; the
    // document-symbol label is the provider's own
    // `DocumentSymbolProvider.displayName` (`common/languages.ts:1766-1772`),
    // assigned by the extension host as
    // `(metadata.label) || _extLabel(extension)`
    // (`extHostLanguageFeatures.ts:2314-2319`) and stored on the registered
    // provider object (`mainThreadLanguageFeatures.ts:179-185`). The port's
    // optional `label` is the equivalent storage so a host can supply that
    // label without wrapping the provider.
    test('register stores the label on the ordered entry', () {
      final LanguageFeatureRegistry<String> registry =
          LanguageFeatureRegistry<String>();
      registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: 'labelled',
        label: 'Dart Language Server',
      );
      registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: 'unlabelled',
      );
      final List<LanguageFeatureEntry<String>> entries = registry
          .orderedEntriesFor('dart');
      // Equal priorities: later registration first.
      expect(entries.map((LanguageFeatureEntry<String> e) => e.provider), <
        String
      >['unlabelled', 'labelled']);
      // A missing label stays null (no fallback is invented at registration
      // time); an empty label is stored verbatim, like a non-null upstream
      // `displayName` that `outlineModel.ts:204` does not coalesce.
      expect(entries.map((LanguageFeatureEntry<String> e) => e.label), <
        String?
      >[null, 'Dart Language Server']);

      registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: 'empty',
        label: '',
      );
      expect(
        registry
            .orderedEntriesFor('dart')
            .firstWhere((LanguageFeatureEntry<String> e) => e.provider == 'empty')
            .label,
        '',
      );
    });

    test('the label does not affect selection or ordering', () {
      final LanguageFeatureRegistry<String> registry =
          LanguageFeatureRegistry<String>();
      registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: 'low',
        priority: 1,
        label: 'High Label',
      );
      registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: 'high',
        priority: 5,
        label: 'Low Label',
      );
      // `_compareByScoreAndTime` only reads the score (priority) and the
      // registration time; labels are metadata.
      expect(registry.providersFor('dart'), <String>['high', 'low']);
      expect(registry.topPriorityProvidersFor('dart'), <String>['high']);
    });

    test('orderedEntriesFor only reports matching providers and their '
        'labels', () {
      final LanguageFeatureRegistry<String> registry =
          LanguageFeatureRegistry<String>();
      registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: 'dart',
        label: 'Dart',
      );
      registry.register(
        selector: LanguageSelector.pattern(RegExp(r'^json')),
        provider: 'json',
        label: 'JSON',
      );
      expect(
        registry
            .orderedEntriesFor('dart')
            .map((LanguageFeatureEntry<String> e) => e.label),
        <String?>['Dart'],
      );
      expect(
        registry
            .orderedEntriesFor('jsonc')
            .map((LanguageFeatureEntry<String> e) => e.label),
        <String?>['JSON'],
      );
      expect(registry.orderedEntriesFor('rust'), isEmpty);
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
      // Equal priorities are ordered non-builtin-before-builtin, then
      // later-registration-first, matching upstream
      // `orderedGroups(model)[0]` (`languageFeatureRegistry.ts:210-232`).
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
