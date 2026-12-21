// Upstream-derived tests for the model/editor-level language-configuration
// change notification (host wiring, wave121).
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/common/model/textModel.ts:408-411`:
//       this._register(this._languageConfigurationService.onDidChange(e => {
//         this._bracketPairs.handleLanguageConfigurationServiceChange(e);
//         this._tokenizationTextModelPart.handleLanguageConfigurationServiceChange(e);
//       }));
//   * `src/vs/editor/common/model/tokens/tokenizationTextModelPart.ts:127-131`:
//       handleLanguageConfigurationServiceChange(e) {
//         if (e.affects(this._languageId)) {
//           this._onDidChangeLanguageConfiguration.fire({});
//         }
//       }
//   * `src/vs/editor/common/viewModel/viewModelImpl.ts:528-533`: the view model
//     subscribes to `model.onDidChangeLanguageConfiguration` (and re-creates
//     its `CursorConfiguration`); `common/model.ts:1365` exposes the event.
//
// The port's editor controller owns the `LanguageConfigurationRegistry`; the
// view's `TextModel` lives in the projection (`ViewModel.model`). The
// controller adopts that model in `attachViewModel`, mirrors
// `TextModel.setLanguage` in its language setter, and filters the registry
// event by `e.affects(languageId)` before notifying view consumers through
// `addLanguageConfigurationChangeListener`.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_model.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

const LanguageConfiguration _configA = LanguageConfiguration(
  wordPattern: r'[a-z]+',
);

const LanguageConfiguration _configB = LanguageConfiguration(
  wordPattern: r'[A-Z]+',
);

void main() {
  group('MonacoEditorController language-configuration notification', () {
    test('exposes the registry passed to the constructor', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry();
      final MonacoEditorController controller = MonacoEditorController(
        text: 'ab',
        languageId: 'mylang',
        languageConfigurations: registry,
      );
      addTearDown(controller.dispose);
      expect(controller.languageConfigurationRegistry, same(registry));

      // Without an explicit registry the shared default is exposed.
      final MonacoEditorController defaultController = MonacoEditorController(
        text: 'ab',
      );
      addTearDown(defaultController.dispose);
      expect(
        defaultController.languageConfigurationRegistry,
        same(defaultLanguageConfigurations),
      );
    });

    test('listeners see only the current language, on register and dispose', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry();
      final MonacoEditorController controller = MonacoEditorController(
        text: 'ab',
        languageId: 'mylang',
        languageConfigurations: registry,
      );
      addTearDown(controller.dispose);

      int events = 0;
      void listener() => events++;
      controller.addLanguageConfigurationChangeListener(listener);

      // `e.affects(languageId)`: another language's registration is filtered.
      registry.register('other', _configA);
      expect(events, 0);

      final registration = registry.register('mylang', _configA);
      expect(events, 1);

      // The registration disposable fires again upstream (`:341`), so the
      // resolved configuration cache and observers are invalidated.
      registration();
      expect(events, 2);

      registry.register('mylang', _configB);
      expect(events, 3);

      controller.removeLanguageConfigurationChangeListener(listener);
      registry.register('mylang', _configA);
      expect(events, 3);
    });

    test('the language id setter rescopes which changes are forwarded', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry();
      final MonacoEditorController controller = MonacoEditorController(
        text: 'ab',
        languageId: 'mylang',
        languageConfigurations: registry,
      );
      addTearDown(controller.dispose);

      int events = 0;
      controller.addLanguageConfigurationChangeListener(() => events++);

      registry.register('mylang', _configA);
      expect(events, 1);

      controller.languageId = 'other';
      // The old language no longer affects the editor.
      registry.register('mylang', _configB);
      expect(events, 1);
      registry.register('other', _configA);
      expect(events, 2);
    });

    test('dispose detaches the registry subscription and drops listeners', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry();
      final MonacoEditorController controller = MonacoEditorController(
        text: 'ab',
        languageId: 'mylang',
        languageConfigurations: registry,
      );

      int events = 0;
      controller.addLanguageConfigurationChangeListener(() => events++);
      registry.register('mylang', _configA);
      expect(events, 1);
      expect(registry.hasChangeListeners, isTrue);

      controller.dispose();
      expect(registry.hasChangeListeners, isFalse);
      registry.register('mylang', _configB);
      expect(events, 1);
    });

    test(
      'attachViewModel syncs the model language and binds its tokenization part',
      () {
        final LanguageConfigurationRegistry registry =
            LanguageConfigurationRegistry();
        final MonacoEditorController controller = MonacoEditorController(
          text: 'ab',
          languageId: 'mylang',
          languageConfigurations: registry,
        );
        addTearDown(controller.dispose);

        final TextModel model = TextModel.wrap(controller.model);
        final ViewModel viewModel = ViewModel(model);
        addTearDown(viewModel.dispose);
        expect(model.languageId, 'plaintext');

        controller.attachViewModel(viewModel);
        // Upstream `TextModel` is the editor's model, so its language id is
        // the editor's language id (`TextModel.setLanguage`).
        expect(model.languageId, 'mylang');

        int events = 0;
        model.tokenization.addLanguageConfigurationChangeListener(() {
          events++;
        });
        registry.register('mylang', _configA);
        expect(events, 1);
        registry.register('other', _configA);
        expect(events, 1);

        // Detaching unbinds; re-attaching rebinds (binding itself does not
        // fire the model-level event).
        controller.attachViewModel(null);
        registry.register('mylang', _configB);
        expect(events, 1);
        controller.attachViewModel(viewModel);
        expect(events, 1);
        registry.register('mylang', _configA);
        expect(events, 2);
      },
    );

    test('the language setter updates an attached view model language', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry();
      final MonacoEditorController controller = MonacoEditorController(
        text: 'ab',
        languageId: 'mylang',
        languageConfigurations: registry,
      );
      addTearDown(controller.dispose);

      final TextModel model = TextModel.wrap(controller.model);
      final ViewModel viewModel = ViewModel(model);
      addTearDown(viewModel.dispose);
      controller.attachViewModel(viewModel);

      int events = 0;
      model.tokenization.addLanguageConfigurationChangeListener(() {
        events++;
      });
      registry.register('mylang', _configA);
      expect(events, 1);

      controller.languageId = 'other';
      expect(model.languageId, 'other');
      registry.register('mylang', _configB);
      expect(events, 1);
      registry.register('other', _configA);
      expect(events, 2);
    });

    test('setModel detaches the previous projection before the view rebinds', () {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry();
      final Document first = Document.create('one');
      final Document second = Document.create('two');
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      final MonacoEditorController controller = MonacoEditorController(
        model: first,
        languageId: 'mylang',
        languageConfigurations: registry,
      );
      addTearDown(controller.dispose);

      final TextModel firstModel = TextModel.wrap(first);
      final ViewModel firstViewModel = ViewModel(firstModel);
      addTearDown(firstViewModel.dispose);
      controller.attachViewModel(firstViewModel);
      int firstEvents = 0;
      firstModel.tokenization.addLanguageConfigurationChangeListener(() {
        firstEvents++;
      });
      registry.register('mylang', _configA);
      expect(firstEvents, 1);

      // The old projection's tokenization part is no longer bound.
      controller.setModel(second);
      registry.register('mylang', _configB);
      expect(firstEvents, 1);

      final TextModel secondModel = TextModel.wrap(second);
      final ViewModel secondViewModel = ViewModel(secondModel);
      addTearDown(secondViewModel.dispose);
      controller.attachViewModel(secondViewModel);
      expect(secondModel.languageId, 'mylang');
      int secondEvents = 0;
      secondModel.tokenization.addLanguageConfigurationChangeListener(() {
        secondEvents++;
      });
      registry.register('mylang', _configA);
      expect(secondEvents, 1);
    });
  });
}
