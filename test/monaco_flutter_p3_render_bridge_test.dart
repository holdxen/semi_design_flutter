// P3 acceptance — the render bridge.
//
// The painter must be able to draw a row without touching `TextModel`: one call
// per view line yields the wrapped content slice, its column bounds, its tokens,
// and whether the next row continues the same model line.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';
import 'package:semi_design_flutter/src/monaco/base/common/event.dart' show Event;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/editor/common/config/font_info.dart'
    show FontInfo, FontInfoOptions;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language.dart'
    show ILanguageServiceType;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language_configuration_registry.dart'
    show LanguageConfigurationService, LanguageServiceForConfig;
import 'package:semi_design_flutter/src/monaco/editor/common/model/text_model.dart'
    show IIdentifiedSingleEditOperation, TextModel;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/text_model_edit_source.dart'
    show EditSources;
import 'package:semi_design_flutter/src/monaco/editor/common/tokens/line_tokens.dart'
    show ILanguageIdCodec;
import 'package:semi_design_flutter/src/monaco/platform/instantiation/common/instantiation.dart'
    show IInstantiationServiceType;
import 'package:semi_design_flutter/src/monaco/platform/undo_redo/common/undo_redo_service.dart'
    show UndoRedoService;

FontInfo _fontInfo() => FontInfo(
      FontInfoOptions(
        pixelRatio: 1,
        fontFamily: 'monospace',
        fontWeight: 'normal',
        fontSize: 12,
        fontFeatureSettings: 'normal',
        fontVariationSettings: 'normal',
        lineHeight: 16,
        letterSpacing: 0,
        isMonospace: true,
        typicalHalfwidthCharacterWidth: 8,
        typicalFullwidthCharacterWidth: 16,
        canUseHalfwidthRightwardsArrow: true,
        spaceWidth: 8,
        middotWidth: 8,
        wsmiddotWidth: 8,
        maxDigitWidth: 8,
      ),
      true,
    );

class _NoopConfig {
  IDisposable onDidChangeConfiguration(void Function(Object) l) =>
      _noopEvent(l);
  Object? getValue(String key, Map<String, Object?> o) => null;
  Object? inspect(String key, Map<String, Object?> o) => null;
}

class _NoopLangForConfig implements LanguageServiceForConfig {
  @override
  bool isRegisteredLanguageId(String id) => true;
}

IDisposable _noopEvent(dynamic l, [dynamic a, dynamic b]) => _Noop();

class _Noop implements IDisposable {
  @override
  void dispose() {}
}

class _Codec implements ILanguageIdCodec {
  @override
  int encodeLanguageId(String languageId) => 1;
  @override
  String decodeLanguageId(int languageId) => 'plaintext';
}

class _LanguageService implements ILanguageServiceType {
  @override
  ILanguageIdCodec get languageIdCodec => _Codec();
  @override
  dynamic noSuchMethod(Invocation i) => null;
  @override
  Event<String> get onDidRequestBasicLanguageFeatures => _noopEvent;
  @override
  Event<String> get onDidRequestRichLanguageFeatures => _noopEvent;
  @override
  Event<void> get onDidChange => _noopEvent;
  @override
  void requestBasicLanguageFeatures(String languageId) {}
  @override
  void requestRichLanguageFeatures(String languageId) {}
}

class _InstantiationService implements IInstantiationServiceType {
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

TextModel _model(String text) => TextModel(
      text,
      'plaintext',
      TextModel.DEFAULT_CREATION_OPTIONS,
      undoRedoService: UndoRedoService(_NoopDialog(), _NoopNotif()),
      languageService: _LanguageService(),
      languageConfigurationService:
          LanguageConfigurationService(_NoopConfig(), _NoopLangForConfig()),
      instantiationService: _InstantiationService(),
    );

EngineViewModelHost _host(TextModel model) => EngineViewModelHost.create(
      model: model,
      fontInfo: _fontInfo(),
      languageConfigurationService:
          LanguageConfigurationService(_NoopConfig(), _NoopLangForConfig()),
    );

void main() {
  group('P3 render bridge — row data', () {
    test('renders one row per model line without wrapping', () {
      final EngineViewModelHost host = _host(_model('alpha\nbeta\ngamma'));
      addTearDown(host.dispose);

      expect(host.renderer.getLineCount(), 3);

      final EditorRenderLine first = host.renderer.renderLine(1);
      expect(first.content, 'alpha');
      expect(first.modelLineNumber, 1);
      expect(first.minColumn, 1);
      expect(first.maxColumn, 6);
      expect(first.continuesWithWrappedLine, isFalse);

      final EditorRenderLine third = host.renderer.renderLine(3);
      expect(third.content, 'gamma');
      expect(third.modelLineNumber, 3);
    });

    test('column bounds match each line length', () {
      final EngineViewModelHost host = _host(_model('a\nlonger\n\nz'));
      addTearDown(host.dispose);

      // `maxColumn` is `lineLength + 1` (the caret position past the last
      // character), matching the engine's `getLineMaxColumn`.
      expect(host.renderer.renderLine(1).maxColumn, 2); // 'a'      -> 1..2
      expect(host.renderer.renderLine(2).maxColumn, 7); // 'longer' -> 1..7
      expect(host.renderer.renderLine(3).maxColumn, 1); // ''       -> 1..1
      expect(host.renderer.renderLine(4).maxColumn, 2); // 'z'      -> 1..2
    });

    test('an empty line still yields a renderable row', () {
      final EngineViewModelHost host = _host(_model('a\n\nb'));
      addTearDown(host.dispose);

      final EditorRenderLine empty = host.renderer.renderLine(2);
      expect(empty.content, '');
      expect(empty.modelLineNumber, 2);
    });

    test('tokens are exposed for the painter', () {
      final EngineViewModelHost host = _host(_model('plain text'));
      addTearDown(host.dispose);

      // The plaintext tokenization still yields a token array; the painter uses
      // it to colour the row, so it must not be null.
      expect(host.renderer.renderLine(1).tokens, isNotNull);
    });

    test('rows follow edits', () {
      final TextModel model = _model('one');
      final EngineViewModelHost host = _host(model);
      addTearDown(host.dispose);

      expect(host.renderer.getLineCount(), 1);

      model.applyEdits(
        <Object?>[
          IIdentifiedSingleEditOperation(Range(1, 4, 1, 4), text: '\ntwo'),
        ],
        false,
        EditSources.applyEdits(),
      );

      expect(host.renderer.getLineCount(), 2);
      expect(host.renderer.renderLine(2).content, 'two');
    });
  });
}

class _NoopDialog {
  Future<Map<String, Object?>> confirm(Object? o) async =>
      <String, Object?>{'confirmed': true};
}

class _NoopNotif {
  void error(Object? e) {}
  void warn(Object? m) {}
  void info(Object? m) {}
  void notify(Object? m) {}
}
