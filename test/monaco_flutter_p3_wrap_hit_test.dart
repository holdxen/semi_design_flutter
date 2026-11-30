// P3 acceptance — hit testing on wrapped rows.
//
// A wrapped line occupies several rows. A pointer in row N of that line must
// resolve to a column *inside that slice*, not to a column counted from the
// start of the model line. `RealRenderTarget.modelColumnForRowOffset` is the
// engine-backed implementation of that rule.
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
    show TextModel;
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

EngineViewModelHost _host(String text) {
  final TextModel model = TextModel(
    text,
    'plaintext',
    TextModel.DEFAULT_CREATION_OPTIONS,
    undoRedoService: UndoRedoService(_NoopDialog(), _NoopNotif()),
    languageService: _LanguageService(),
    languageConfigurationService:
        LanguageConfigurationService(_NoopConfig(), _NoopLangForConfig()),
    instantiationService: _InstantiationService(),
  );
  return EngineViewModelHost.create(
    model: model,
    fontInfo: _fontInfo(),
    languageConfigurationService:
        LanguageConfigurationService(_NoopConfig(), _NoopLangForConfig()),
  );
}
void main() {
  group('P3 wrap hit testing — column inside a row', () {
    test('an unwrapped row maps x directly to a model column', () {
      final EngineViewModelHost host = _host('abcdef');
      addTearDown(host.dispose);
      final EditorRenderTarget target = host.renderer;
      target.charWidth = 8; // 8 px per character

      // Row 1 covers columns 1..7; x=0 is column 1.
      expect(target.modelColumnForRowOffset(1, 0), 1);
      expect(target.modelColumnForRowOffset(1, 8), 2);
      expect(target.modelColumnForRowOffset(1, 32), 5);
    });

    test('x is clamped to the row column range', () {
      final EngineViewModelHost host = _host('abc');
      addTearDown(host.dispose);
      final EditorRenderTarget target = host.renderer;
      target.charWidth = 8;

      final EditorRenderLine row = target.renderLine(1);
      expect(target.modelColumnForRowOffset(1, -100),
          greaterThanOrEqualTo(row.minColumn));
      expect(target.modelColumnForRowOffset(1, 9999),
          lessThanOrEqualTo(row.maxColumn));
    });

    test('the row bounds agree with the reported column range', () {
      final EngineViewModelHost host = _host('hello\nworld');
      addTearDown(host.dispose);
      final EditorRenderTarget target = host.renderer;
      target.charWidth = 8;

      for (int row = 1; row <= target.getLineCount(); row++) {
        final EditorRenderLine line = target.renderLine(row);
        expect(line.minColumn, greaterThanOrEqualTo(1));
        expect(line.maxColumn, greaterThan(line.minColumn));
        final int left = target.modelColumnForRowOffset(row, 0);
        expect(left, line.minColumn,
            reason: 'x=0 must resolve to the slice start');
      }
    });
  });

  group('P3 wrap hit testing — font metrics stay in step', () {
    test('a font size change rebuilds the target with new metrics', () {
      // Regression: the engine view model bakes the font metrics in at
      // construction, so `charWidth` stayed at its initial value after
      // `setOptions`, silently scaling every hit test by the old font size.
      final MonacoEditorController c = MonacoEditorController(
        text: 'x' * 100,
        adoption: EngineAdoptionConfig.resolve(
          adoption: EngineAdoption.hybrid,
          features: <EngineFeature>{
            EngineFeature.model,
            EngineFeature.viewModel,
          },
        ),
        options: const MonacoEditorOptions(fontSize: 10),
      );
      addTearDown(c.dispose);

      final double smallWidth = c.renderTarget!.charWidth;
      final int smallColumn = c.renderTarget!.modelColumnForRowOffset(1, 48);
      expect(smallWidth, 10 * 0.6, reason: 'fontSize * 0.6');

      c.setOptions(const MonacoEditorOptions(fontSize: 30));

      final double largeWidth = c.renderTarget!.charWidth;
      final int largeColumn = c.renderTarget!.modelColumnForRowOffset(1, 48);
      expect(largeWidth, 30 * 0.6);
      expect(largeWidth, greaterThan(smallWidth));

      // The same pixel offset lands on a *later* column in a smaller font.
      expect(smallColumn, greaterThan(largeColumn),
          reason: '48px covers more characters at fontSize 10 than at 30');
    });

    test('a non-geometry option change keeps the same target', () {
      final MonacoEditorController c = MonacoEditorController(
        text: 'abc',
        adoption: EngineAdoptionConfig.resolve(
          adoption: EngineAdoption.hybrid,
          features: <EngineFeature>{
            EngineFeature.model,
            EngineFeature.viewModel,
          },
        ),
      );
      addTearDown(c.dispose);

      final EditorRenderTarget first = c.renderTarget!;
      c.setOptions(const MonacoEditorOptions(readOnly: true));
      expect(identical(c.renderTarget, first), isTrue,
          reason: 'readOnly does not affect geometry; no rebuild needed');
    });
  });

  group('P3 wrap hit testing — controller wiring', () {
    test('a P2 controller exposes the engine hit-test target', () {
      final MonacoEditorController c = MonacoEditorController(
        text: 'alpha\nbeta',
        adoption: EngineAdoptionConfig.resolve(
          adoption: EngineAdoption.hybrid,
          features: <EngineFeature>{
            EngineFeature.model,
            EngineFeature.viewModel,
          },
        ),
      );
      addTearDown(c.dispose);

      final EditorRenderTarget? target = c.renderTarget;
      expect(target, isNotNull);
      expect(target!.getLineCount(), 2);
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
