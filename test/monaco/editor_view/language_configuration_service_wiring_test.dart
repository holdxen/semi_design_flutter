// Upstream-derived tests for `LanguageConfigurationService` wiring through the
// mounted `SemiCodeEditor` (wave127).
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/common/languages/languageConfigurationRegistry.ts:35-121`
//     — the service wraps the registry, caches resolved configurations and
//     re-emits changes through `onDidChange`; a global
//     `editor.language.brackets` change fires the event with `languageId`
//     undefined (`:80-92`) and `affects` is true for every language (`:49-55`).
//   * `src/vs/editor/common/model/textModel.ts:408-411` — the model forwards
//     the service event to the tokenization part and bracket pairs.
//   * `src/vs/editor/common/model/tokens/tokenizationTextModelPart.ts:127-131`
//     — `if (e.affects(this._languageId)) fire(onDidChangeLanguageConfiguration)`.
//   * `src/vs/editor/common/viewModel/viewModelImpl.ts:528-536`,
//     `src/vs/editor/contrib/folding/browser/folding.ts:250`,
//     `src/vs/editor/contrib/bracketMatching/browser/bracketMatching.ts:159-163`,
//     `src/vs/editor/contrib/sectionHeaders/browser/sectionHeaders.ts:55-63` —
//     the view's `onDidChangeModelLanguageConfiguration` consumers; the
//     section-header contribution subscribes to the service event directly and
//     calls `e.affects(editorLanguageId)`.
//
// The port's mounted editor listens through
// `MonacoEditorController.addLanguageConfigurationChangeListener`; the
// controller now filters the service event with `affects`, so a global override
// recomputes indentation/folding/bracket-matching/section headers even though
// it names no language. The widget-owned controller path creates and disposes
// its own `LanguageConfigurationService`.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/content_decorations_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';

import 'upstream_feature_support.dart';

const LanguageConfiguration _configA = LanguageConfiguration(
  wordPattern: r'[a-z]+',
  brackets: <CharacterPair>[CharacterPair('(', ')')],
);

const List<CharacterPair> _squareBrackets = <CharacterPair>[
  CharacterPair('[', ']'),
];

SemiCodeEditorStateOf _state(WidgetTester tester) =>
    tester.state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor));

List<EditorDecoration> _bracketMatches(WidgetTester tester) {
  final EditorLayerStackView stack = tester.widget<EditorLayerStackView>(
    find.byKey(const ValueKey<String>('editor-underlays')),
  );
  final EditorContentDecorationsLayer layer = stack.layers
      .whereType<EditorContentDecorationsLayer>()
      .single;
  return layer.decorations
      .where(
        (EditorDecoration decoration) =>
            decoration.kind == EditorDecorationKind.bracketMatch,
      )
      .toList();
}

Future<void> _pumpSettled(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 1));
  await tester.pump();
}

void main() {
  testWidgets(
    'a service-level global brackets override (null language id) recomputes '
    'the mounted editor without a rebuild',
    (WidgetTester tester) async {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()..register('mylang', _configA);
      final LanguageConfigurationService service = LanguageConfigurationService(
        registry: registry,
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo(bar)',
        languageId: 'mylang',
        languageConfigurationService: service,
      );
      addTearDown(() {
        controller.dispose();
        service.dispose();
      });
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 4)),
      ]);

      await tester.pumpWidget(
        featureHost(SemiCodeEditor(controller: controller)),
      );
      await _pumpSettled(tester);
      final SemiCodeEditorStateOf state = _state(tester);
      expect(controller.languageConfigurationService, same(service));
      expect(_bracketMatches(tester), hasLength(2));
      // The zero-ms section-header run installed by the initial build settled.
      expect(state.minimapSectionHeadersScheduledForTest, isFalse);

      final TextModel textModel = state.textModelForTest;
      int modelConfigEvents = 0;
      textModel.tokenization.addLanguageConfigurationChangeListener(() {
        modelConfigEvents++;
      });

      // `editor.language.brackets` global override: the service clears the
      // cache and fires the null-language-id event. Upstream's section-header
      // contribution (`sectionHeaders.ts:55-63`) checks
      // `e.affects(editorLanguageId)`, which is true for a global event; the
      // model-level `handleLanguageConfigurationServiceChange` does the same.
      service.setGlobalBracketsOverride(_squareBrackets);
      expect(state.minimapSectionHeadersScheduledForTest, isTrue);
      expect(modelConfigEvents, 1);
      expect(_opens(state.controllerForTest.languageConfiguration), <String>[
        '[',
      ]);

      // The view's `setState` + the section-header `schedule(0)` apply on the
      // next frame: bracket matching re-reads `languageConfiguration` and the
      // registered `(` / `)` pair is no longer declared by the override.
      await tester.pump();
      expect(_bracketMatches(tester), isEmpty);
      await _pumpSettled(tester);
      expect(state.minimapSectionHeadersScheduledForTest, isFalse);

      // A language-scoped change for another language is ignored by both the
      // controller and the model.
      registry.register('other', _configA);
      expect(modelConfigEvents, 1);
      expect(state.minimapSectionHeadersScheduledForTest, isFalse);

      // Clearing the global override restores the registered brackets through
      // another global event.
      service.setGlobalBracketsOverride(null);
      expect(state.minimapSectionHeadersScheduledForTest, isTrue);
      expect(modelConfigEvents, 2);
      await tester.pump();
      expect(_bracketMatches(tester), hasLength(2));
      await _pumpSettled(tester);
    },
  );

  testWidgets(
    'the widget-owned controller creates a service wrapping the default '
    'registry and disposes it with the editor',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        featureHost(
          const SemiCodeEditor(text: 'foo(bar)', languageId: 'javascript'),
        ),
      );
      await _pumpSettled(tester);
      final SemiCodeEditorStateOf state = _state(tester);
      final MonacoEditorController controller = state.controllerForTest;
      final LanguageConfigurationService service =
          controller.languageConfigurationService;

      expect(
        controller.languageConfigurationRegistry,
        same(defaultLanguageConfigurations),
      );
      expect(service.registry, same(defaultLanguageConfigurations));
      expect(service.hasChangeListeners, isTrue);
      expect(defaultLanguageConfigurations.hasChangeListeners, isTrue);
      expect(controller.languageConfiguration, isNotNull);
      expect(_opens(controller.languageConfiguration), contains('('));

      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 4)),
      ]);
      await tester.pump();
      expect(_bracketMatches(tester), hasLength(2));

      // The owned controller listens to the owned service; a global event
      // reaches the mounted view's language-configuration consumers.
      service.setGlobalBracketsOverride(_squareBrackets);
      expect(state.minimapSectionHeadersScheduledForTest, isTrue);
      expect(_opens(controller.languageConfiguration), <String>['[']);
      await tester.pump();
      expect(_bracketMatches(tester), isEmpty);
      await _pumpSettled(tester);

      // Disposing the widget disposes the owned controller and, with it, the
      // service and its default-registry subscription.
      await tester.pumpWidget(featureHost(const SizedBox.shrink()));
      await tester.pump();
      expect(service.hasChangeListeners, isFalse);
      expect(defaultLanguageConfigurations.hasChangeListeners, isFalse);
    },
  );
}

List<String> _opens(LanguageConfiguration? configuration) => <String>[
  if (configuration != null)
    for (final CharacterPair pair in configuration.brackets) pair.open,
];
