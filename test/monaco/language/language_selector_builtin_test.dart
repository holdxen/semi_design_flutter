// Upstream-derived tests for builtin selector de-prioritisation.
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/common/languageFeatureRegistry.ts:210-244`
//     (`_compareByScoreAndTime`, `isBuiltinSelector`);
//   * `src/vs/editor/common/languageSelector.ts:20-27`
//     (`LanguageFilter.isBuiltin`, `LanguageSelector`).
//
// Upstream `_compareByScoreAndTime` orders matching entries by:
//   1. selector `_score` descending (the port's registration `priority`);
//   2. non-builtin before builtin (`isBuiltinSelector`: a filter's
//      `isBuiltin`; `some(...)` over selector arrays; plain strings are never
//      builtin);
//   3. `_time` descending (later registration first).
//
// The port's `LanguageSelector` models the string/filter arms with
// `LanguageSelector.language`/`.pattern` (plus `isBuiltin`, default `false`,
// matching an omitted flag or a string selector upstream) and the array arm
// with `LanguageSelector.any` (`isBuiltin` = `some` over its filters). See
// `language_selector_array_test.dart` for the array-form cases.
// `LanguageFeatureRegistry.register(isBuiltin:)` is the registration-level
// counterpart of the extension host folding `extension.isBuiltin` into every
// filter (`extHostTypeConverters.ts:188-206`); the two flags are OR'ed for
// one registration.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';

void main() {
  group('LanguageSelector.isBuiltin', () {
    test('defaults to false for language and pattern selectors', () {
      const LanguageSelector byLanguage = LanguageSelector.language('dart');
      final LanguageSelector byPattern = LanguageSelector.pattern(
        RegExp(r'^dart'),
      );
      expect(byLanguage.isBuiltin, isFalse);
      expect(byPattern.isBuiltin, isFalse);
      // The flag never participates in matching.
      expect(byLanguage.matches('dart'), isTrue);
      expect(byLanguage.matches('json'), isFalse);
      expect(byPattern.matches('dart'), isTrue);
      expect(byPattern.matches('dart-extra'), isTrue);
      expect(byPattern.matches('json'), isFalse);
    });

    test('keeps an explicit true flag without changing matching', () {
      const LanguageSelector byLanguage = LanguageSelector.language(
        'dart',
        isBuiltin: true,
      );
      final LanguageSelector byPattern = LanguageSelector.pattern(
        RegExp(r'^dart'),
        isBuiltin: true,
      );
      expect(byLanguage.isBuiltin, isTrue);
      expect(byPattern.isBuiltin, isTrue);
      expect(byLanguage.matches('dart'), isTrue);
      expect(byLanguage.matches('json'), isFalse);
      expect(byPattern.matches('dart-extra'), isTrue);
      expect(byPattern.matches('json'), isFalse);
    });
  });

  group('LanguageFeatureRegistry builtin de-prioritisation', () {
    test(
      'equal priority: an earlier non-builtin provider precedes a later '
      'builtin provider (and vice versa)',
      () {
        // Upstream `_compareByScoreAndTime`: equal score -> builtin step
        // before time. Registration time alone would put the later builtin
        // provider first, so this case proves the middle step.
        final LanguageFeatureRegistry<String> nonBuiltinFirst =
            LanguageFeatureRegistry<String>();
        nonBuiltinFirst.register(
          selector: const LanguageSelector.language('dart'),
          provider: 'non-builtin-early',
          priority: 5,
        );
        nonBuiltinFirst.register(
          selector: const LanguageSelector.language('dart', isBuiltin: true),
          provider: 'builtin-late',
          priority: 5,
        );
        expect(nonBuiltinFirst.providersFor('dart'), <String>[
          'non-builtin-early',
          'builtin-late',
        ]);
        expect(
          nonBuiltinFirst
              .orderedEntriesFor('dart')
              .map((LanguageFeatureEntry<String> e) => e.provider),
          <String>['non-builtin-early', 'builtin-late'],
        );
        expect(
          nonBuiltinFirst
              .orderedEntriesFor('dart')
              .map((LanguageFeatureEntry<String> e) => e.isBuiltin),
          <bool>[false, true],
        );
        expect(nonBuiltinFirst.highestPriorityGroupFor('dart'), <String>[
          'non-builtin-early',
          'builtin-late',
        ]);
        expect(nonBuiltinFirst.topPriorityProvidersFor('dart'), <String>[
          'non-builtin-early',
          'builtin-late',
        ]);

        // The reverse registration order also keeps the non-builtin first.
        final LanguageFeatureRegistry<String> builtinFirst =
            LanguageFeatureRegistry<String>();
        builtinFirst.register(
          selector: const LanguageSelector.language('dart', isBuiltin: true),
          provider: 'builtin-early',
          priority: 5,
        );
        builtinFirst.register(
          selector: const LanguageSelector.language('dart'),
          provider: 'non-builtin-late',
          priority: 5,
        );
        expect(builtinFirst.providersFor('dart'), <String>[
          'non-builtin-late',
          'builtin-early',
        ]);
      },
    );

    test(
      'score/priority precedes the builtin step; later registration breaks '
      'ties inside each builtin class',
      () {
        final LanguageFeatureRegistry<String> registry =
            LanguageFeatureRegistry<String>();
        registry.register(
          selector: const LanguageSelector.language('dart', isBuiltin: true),
          provider: 'builtin-p5-early',
          priority: 5,
        );
        registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: 'non-builtin-p3',
          priority: 3,
        );
        registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: 'non-builtin-p5-early',
          priority: 5,
        );
        registry.register(
          selector: const LanguageSelector.language('dart', isBuiltin: true),
          provider: 'builtin-p5-late',
          priority: 5,
        );
        registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: 'non-builtin-p5-late',
          priority: 5,
        );
        // p5 non-builtin: later first. p5 builtin: later first. The p5
        // builtin provider stays ahead of the p3 non-builtin provider, so
        // score still dominates. p3 non-builtin comes last.
        expect(registry.providersFor('dart'), <String>[
          'non-builtin-p5-late',
          'non-builtin-p5-early',
          'builtin-p5-late',
          'builtin-p5-early',
          'non-builtin-p3',
        ]);
      },
    );

    test(
      'selector-level and registration-level flags are OR-able; default is '
      'non-builtin',
      () {
        final LanguageFeatureRegistry<String> registry =
            LanguageFeatureRegistry<String>();
        registry.register(
          selector: const LanguageSelector.language('dart', isBuiltin: true),
          provider: 'selector-builtin',
        );
        registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: 'register-builtin',
          isBuiltin: true,
        );
        registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: 'non-builtin',
        );
        registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: 'non-builtin-later',
        );
        final List<LanguageFeatureEntry<String>> entries = registry
            .orderedEntriesFor('dart');
        // Equal priority, default 0: non-builtin later first, then the
        // builtin ones by later registration first.
        expect(entries.map((LanguageFeatureEntry<String> e) => e.provider), <
          String
        >[
          'non-builtin-later',
          'non-builtin',
          'register-builtin',
          'selector-builtin',
        ]);
        expect(
          <String, bool>{
            for (final LanguageFeatureEntry<String> e in entries)
              e.provider: e.isBuiltin,
          },
          <String, bool>{
            'selector-builtin': true,
            'register-builtin': true,
            'non-builtin': false,
            'non-builtin-later': false,
          },
        );
      },
    );

    test(
      'highest priority group is bucketed by score alone: builtin only '
      'reorders members',
      () {
        final LanguageFeatureRegistry<String> registry =
            LanguageFeatureRegistry<String>();
        registry.register(
          selector: const LanguageSelector.language('dart', isBuiltin: true),
          provider: 'builtin-p5-early',
          priority: 5,
        );
        registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: 'non-builtin-p5-late',
          priority: 5,
        );
        registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: 'non-builtin-p1',
          priority: 1,
        );
        // Upstream `orderedGroups` compares `_score` only
        // (`languageFeatureRegistry.ts:136-152`): both p5 providers stay in
        // the top group, ordered non-builtin first.
        expect(registry.highestPriorityGroupFor('dart'), <String>[
          'non-builtin-p5-late',
          'builtin-p5-early',
        ]);
        expect(registry.topPriorityProvidersFor('dart'), <String>[
          'non-builtin-p5-late',
          'builtin-p5-early',
        ]);
        expect(registry.providersFor('dart'), <String>[
          'non-builtin-p5-late',
          'builtin-p5-early',
          'non-builtin-p1',
        ]);
      },
    );

    test('pattern selectors honour the builtin flag like upstream filters', () {
      final LanguageFeatureRegistry<String> registry =
          LanguageFeatureRegistry<String>();
      registry.register(
        selector: LanguageSelector.pattern(
          RegExp(r'^dart'),
          isBuiltin: true,
        ),
        provider: 'builtin-pattern-early',
      );
      registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: 'non-builtin-language-late',
      );
      expect(registry.providersFor('dart'), <String>[
        'non-builtin-language-late',
        'builtin-pattern-early',
      ]);
    });

    test('builtin state is per registration and survives disposal', () {
      final LanguageFeatureRegistry<String> registry =
          LanguageFeatureRegistry<String>();
      final MonacoDisposable builtin = registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: 'builtin',
        isBuiltin: true,
      );
      final MonacoDisposable nonBuiltin = registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: 'non-builtin',
        isBuiltin: false,
      );
      expect(registry.orderedEntriesFor('dart').map((e) => e.isBuiltin), <
        bool
      >[false, true]);
      nonBuiltin();
      expect(registry.providersFor('dart'), <String>['builtin']);
      expect(registry.orderedEntriesFor('dart').single.isBuiltin, isTrue);
      builtin();
      expect(registry.providersFor('dart'), isEmpty);
    });
  });
}
