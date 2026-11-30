// P2 acceptance — the ViewModel takes over geometry.
//
// `EngineViewModelHost` builds a real engine `ViewModel` over a `TextModel`
// without any DOM. These tests assert the numbers the component layer will read:
// view-line counts, line content in view coordinates, and column bounds.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/config/font_info.dart'
    show FontInfo, FontInfoOptions;
import 'package:semi_design_flutter/src/monaco/editor/common/model/text_model.dart'
    show IIdentifiedSingleEditOperation, TextModel;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/text_model_edit_source.dart'
    show EditSources;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language_configuration_registry.dart'
    show LanguageConfigurationService, LanguageServiceForConfig;
import 'package:semi_design_flutter/src/monaco/base/common/event.dart' show Event;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language.dart'
    show ILanguageServiceType;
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

class _Noop implements IDisposable {
  @override
  void dispose() {}
}

IDisposable _noopEvent(dynamic l, [dynamic a, dynamic b]) => _Noop();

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
      languageConfigurationService: LanguageConfigurationService(
          _NoopConfig(), _NoopLangForConfig()),
      instantiationService: _InstantiationService(),
    );

LanguageConfigurationService _langConfig() =>
    LanguageConfigurationService(_NoopConfig(), _NoopLangForConfig());

void main() {
  group('P2 ViewModel — real geometry over a TextModel', () {
    test('view line count tracks model line count without wrapping', () {
      final TextModel model = _model('alpha\nbeta\ngamma');
      final EngineViewModelHost host = EngineViewModelHost.create(
        model: model,
        fontInfo: _fontInfo(),
        languageConfigurationService: _langConfig(),
      );
      addTearDown(host.dispose);

      expect(host.target.getLineCount(), 3);
      expect(host.target.getLineContent(1), 'alpha');
      expect(host.target.getLineContent(3), 'gamma');

      // Column bounds: line 1 is 5 chars, so columns run 1..6.
      expect(host.target.getLineMinColumn(1), 1);
      expect(host.target.getLineMaxColumn(1), 6);
    });

    test('edits are visible through the view model immediately', () {
      final TextModel model = _model('one');
      final EngineViewModelHost host = EngineViewModelHost.create(
        model: model,
        fontInfo: _fontInfo(),
        languageConfigurationService: _langConfig(),
      );
      addTearDown(host.dispose);

      expect(host.target.getLineCount(), 1);

      model.applyEdits(
        <Object?>[
          IIdentifiedSingleEditOperation(Range(1, 4, 1, 4), text: '\ntwo'),
        ],
        false,
        EditSources.applyEdits(),
      );

      // The view model subscribes to model content changes.
      expect(host.target.getLineCount(), 2);
      expect(host.target.getLineContent(2), 'two');
    });

    test('visible ranges cover the whole document', () {
      final TextModel model = _model('a\nb\nc');
      final EngineViewModelHost host = EngineViewModelHost.create(
        model: model,
        fontInfo: _fontInfo(),
        languageConfigurationService: _langConfig(),
      );
      addTearDown(host.dispose);

      final List<Range> visible = host.target.getVisibleRanges();
      expect(visible, isNotEmpty);
      expect(visible.first.startLineNumber, greaterThanOrEqualTo(1));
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
