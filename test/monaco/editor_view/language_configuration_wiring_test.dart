// Upstream-derived tests for the host wiring of
// `LanguageConfigurationRegistry.onDidChange` into the mounted editor
// (wave121).
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/common/model/textModel.ts:408-411` — `TextModel`
//     subscribes to `languageConfigurationService.onDidChange` and forwards
//     the event to the tokenization part (and bracket pairs).
//   * `src/vs/editor/common/model/tokens/tokenizationTextModelPart.ts:127-131`
//     — fires `onDidChangeLanguageConfiguration` when `e.affects(languageId)`;
//     it does not reset the token store.
//   * `src/vs/editor/common/viewModel/viewModelImpl.ts:528-533` — the view
//     model listens to the model event.
//   * `src/vs/editor/contrib/folding/browser/folding.ts:250` —
//     `onDidChangeModelLanguageConfiguration` -> `onFoldingStrategyChanged()`.
//   * `src/vs/editor/contrib/bracketMatching/browser/bracketMatching.ts:159-163`
//     — `_lastBracketsData = []` + `_updateBracketsSoon.schedule()`.
//   * `src/vs/editor/contrib/sectionHeaders/browser/sectionHeaders.ts:55-63`
//     — `languageConfigurationService.onDidChange` -> rebuild options, `stop()`,
//     `computeSectionHeaders.schedule(0)`.
//   * `src/vs/editor/contrib/linkedEditing/browser/linkedEditing.ts:140`
//     — refreshes its cached language word pattern (wave124: LinkedEditingSession
//     now caches the word definition and subscribes while enabled).
//
// The port's projection (`ViewModel.model`) is a `TextModel` created by the
// view, so `MonacoEditorController.attachViewModel` is the place that mirrors
// `TextModel`'s registry subscription; the controller's language-configuration
// listener is the counterpart of `editor.onDidChangeModelLanguageConfiguration`.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/content_decorations_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model_tokens.dart'
    show ModelTokensChangedEvent;
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';

import 'upstream_feature_support.dart';

const LanguageConfiguration _configA = LanguageConfiguration(
  wordPattern: r'[a-z]+',
);

const LanguageConfiguration _configB = LanguageConfiguration(
  wordPattern: r'[A-Z]+',
);

/// A marker pair that turns `// #region` / `// #endregion` into folds.
const LanguageConfiguration _regionConfiguration = LanguageConfiguration(
  foldingRules: FoldingRules(
    markers: FoldingMarkers(
      start: r'^\s*//\s*#region\b',
      end: r'^\s*//\s*#endregion\b',
    ),
  ),
);

class _TagState extends TokenizerState {
  const _TagState();

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) => other is _TagState;

  @override
  bool operator ==(Object other) => other is _TagState;

  @override
  int get hashCode => (_TagState).hashCode;
}

class _TagTokenizer extends TokenizationSupport {
  const _TagTokenizer();

  @override
  String get languageId => 'mylang';

  @override
  String get tokenPostfix => 'my';

  @override
  TokenizerState get initialState => const _TagState();

  @override
  TokenizationLineResult tokenizeLine(String line, TokenizerState state) {
    return TokenizationLineResult(
      tokens: <TokenizedToken>[
        TokenizedToken(startIndex: 0, endIndex: line.length, type: 'tag'),
      ],
      endState: state,
    );
  }
}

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

void main() {
  testWidgets(
    'a mounted editor binds its projection tokenization to the controller '
    'registry and scopes notifications to the current language',
    (WidgetTester tester) async {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      monaco.tokenizers.register('mylang', const _TagTokenizer());
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()
            ..register('mylang', _configA);
      final MonacoEditorController controller = MonacoEditorController(
        text: 'ab\ncd',
        languageId: 'mylang',
        languageConfigurations: registry,
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        featureHost(SemiCodeEditor(controller: controller, monaco: monaco)),
      );
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump();

      final SemiCodeEditorStateOf state = _state(tester);
      final textModel = state.textModelForTest;
      // The projection model carries the editor's language id (upstream the
      // editor's model *is* the `TextModel`; the port wraps the Document in a
      // fresh one), so the tokenization part's `e.affects(languageId)` check
      // sees the edited language.
      expect(textModel.languageId, 'mylang');
      expect(controller.languageConfigurationRegistry, same(registry));

      // The registry binding from `_rebuildViewModel` resolved the support.
      final before = textModel.getLineTokens(1);
      expect(before.tokens.single.type, 'tag');

      int configEvents = 0;
      textModel.tokenization.addLanguageConfigurationChangeListener(() {
        configEvents++;
      });
      final List<ModelTokensChangedEvent> tokenEvents =
          <ModelTokensChangedEvent>[];
      textModel.tokenization.addTokenChangeListener(tokenEvents.add);

      // `handleLanguageConfigurationServiceChange`: `e.affects` matches, so
      // the model-level event fires; the token store is not reset (upstream
      // tokens come from the TokenizationRegistry support).
      registry.register('mylang', _configB);
      expect(configEvents, 1);
      expect(tokenEvents, isEmpty);
      expect(identical(textModel.getLineTokens(1), before), isTrue);

      // The same notification reaches the view's consumers: section headers
      // schedule(0) (`sectionHeaders.ts:55-63`). Let that zero-ms run settle.
      expect(state.minimapSectionHeadersScheduledForTest, isTrue);
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump();
      expect(state.minimapSectionHeadersScheduledForTest, isFalse);

      // Another language's configuration change does not reach the model or
      // schedule the view's language-configuration handlers.
      registry.register('other', _configA);
      expect(configEvents, 1);
      expect(state.minimapSectionHeadersScheduledForTest, isFalse);

      // A tokenizer-registry change still resets the store and fires
      // `onDidChangeTokens` (unchanged upstream path).
      monaco.tokenizers.register('mylang', const _TagTokenizer());
      expect(tokenEvents, hasLength(1));

      // Changing the editor language keeps the projection model and the
      // tokenization language-configuration filter in sync.
      controller.languageId = 'other';
      await tester.pump();
      expect(textModel.languageId, 'other');
      registry.register('mylang', _configA);
      expect(configEvents, 1);
      registry.register('other', _configA);
      expect(configEvents, 2);
    },
  );

  testWidgets(
    'disposing the editor detaches the projection tokenization and the '
    'controller listener',
    (WidgetTester tester) async {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()
            ..register('mylang', _configA);
      final MonacoEditorController controller = MonacoEditorController(
        text: 'ab',
        languageId: 'mylang',
        languageConfigurations: registry,
      );
      // The controller is external: the widget must remove its own listener
      // without disposing the controller.
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        featureHost(SemiCodeEditor(controller: controller)),
      );
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump();
      final textModel = _state(tester).textModelForTest;

      int configEvents = 0;
      textModel.tokenization.addLanguageConfigurationChangeListener(() {
        configEvents++;
      });
      registry.register('mylang', _configB);
      expect(configEvents, 1);

      await tester.pumpWidget(featureHost(const SizedBox.shrink()));
      await tester.pump();

      // The projection's tokenization part was unbound from the registry.
      registry.register('mylang', _configA);
      expect(configEvents, 1);

      // The controller keeps the registry subscription for its own lifetime;
      // disposing it releases that subscription.
      expect(registry.hasChangeListeners, isTrue);
      controller.dispose();
      expect(registry.hasChangeListeners, isFalse);
    },
  );

  testWidgets(
    'swapping controllers rebinds language-configuration notifications to the '
    'new registry',
    (WidgetTester tester) async {
      final LanguageConfigurationRegistry first =
          LanguageConfigurationRegistry()
            ..register('mylang', _configA);
      final LanguageConfigurationRegistry second =
          LanguageConfigurationRegistry()
            ..register('mylang', _configB);
      final MonacoEditorController firstController =
          MonacoEditorController(
            text: 'ab',
            languageId: 'mylang',
            languageConfigurations: first,
          );
      final MonacoEditorController secondController =
          MonacoEditorController(
            text: 'ab',
            languageId: 'mylang',
            languageConfigurations: second,
          );
      addTearDown(firstController.dispose);
      addTearDown(secondController.dispose);

      await tester.pumpWidget(
        featureHost(SemiCodeEditor(controller: firstController)),
      );
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump();
      await tester.pumpWidget(
        featureHost(SemiCodeEditor(controller: secondController)),
      );
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump();

      final textModel = _state(tester).textModelForTest;
      int configEvents = 0;
      textModel.tokenization.addLanguageConfigurationChangeListener(() {
        configEvents++;
      });

      // The previous controller's registry is detached from the projection.
      first.register('mylang', _configA);
      expect(configEvents, 0);
      second.register('mylang', _configA);
      expect(configEvents, 1);
    },
  );

  testWidgets(
    'a language-configuration change recomputes indentation folding without '
    'a rebuild',
    (WidgetTester tester) async {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()
            ..register('javascript', const LanguageConfiguration());
      final MonacoEditorController controller = MonacoEditorController(
        text: '// #region A\nconst x = 1;\nconst y = 2;\n// #endregion\n',
        languageId: 'javascript',
        options: MonacoEditorOptions(
          foldingStrategy: MonacoFoldingStrategy.indentation,
        ),
        languageConfigurations: registry,
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        featureHost(SemiCodeEditor(controller: controller)),
      );
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump();
      final Finder toggleAtOne = find.byKey(
        const ValueKey<String>('monaco-fold-toggle-1'),
      );
      // The initial configuration has no folding markers and the lines do not
      // form an indentation block.
      expect(toggleAtOne, findsNothing);

      // `editor.onDidChangeModelLanguageConfiguration` ->
      // `onFoldingStrategyChanged`: the new `foldingRules.markers` produces a
      // fold range from line 1 through line 4; the zero-ms indentation refresh
      // applies it without the widget rebuilding.
      registry.register('javascript', _regionConfiguration);
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump();
      expect(toggleAtOne, findsOneWidget);
    },
  );

  testWidgets(
    'a language-configuration change updates bracket matching without a '
    'rebuild',
    (WidgetTester tester) async {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()
            ..register(
              'javascript',
              const LanguageConfiguration(
                brackets: <CharacterPair>[CharacterPair('(', ')')],
              ),
            );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo(bar)',
        languageId: 'javascript',
        languageConfigurations: registry,
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 4)),
      ]);

      await tester.pumpWidget(
        featureHost(SemiCodeEditor(controller: controller)),
      );
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump();
      expect(_bracketMatches(tester), hasLength(2));

      // `brackets` no longer declares the `(` / `)` pair: the cached-matching
      // upstream listener would clear `_lastBracketsData` and reschedule; the
      // port recomputes `_decorations()` after the notification, so the pair
      // disappears on the next frame without a rebuild.
      registry.register(
        'javascript',
        const LanguageConfiguration(
          brackets: <CharacterPair>[CharacterPair('{', '}')],
        ),
      );
      await tester.pump();
      expect(_bracketMatches(tester), isEmpty);

      // Registering a configuration that declares the pair again restores the
      // highlight (also without a rebuild).
      registry.register(
        'javascript',
        const LanguageConfiguration(
          brackets: <CharacterPair>[CharacterPair('(', ')')],
        ),
      );
      await tester.pump();
      expect(_bracketMatches(tester), hasLength(2));
    },
  );
}
