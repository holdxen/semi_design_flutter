import '../../../src/monaco/base/common/event.dart' show Event;
import '../../../src/monaco/base/common/lifecycle.dart' show IDisposable;
import '../../../src/monaco/editor/common/core/position.dart' show Position;
import '../../../src/monaco/editor/common/core/range.dart' show Range;
import '../../../src/monaco/editor/common/languages/language.dart'
    show ILanguageServiceType;
import '../../../src/monaco/editor/common/tokens/line_tokens.dart'
    show ILanguageIdCodec;
import '../../../src/monaco/editor/common/languages/language_configuration.dart'
    show LanguageConfiguration;
import '../../../src/monaco/editor/common/languages/language_configuration_registry.dart'
    show
        ILanguageConfigurationServiceForRegistry,
        LanguageConfigurationServiceChangeEvent,
        ResolvedLanguageConfiguration;
import '../../../src/monaco/editor/common/model.dart'
    show EndOfLinePreference, ValidAnnotatedEditOperation;
import '../../../src/monaco/editor/common/model/text_model.dart' show TextModel;
import '../../../src/monaco/editor/common/text_model_edit_source.dart'
    show EditSources;
import '../../../src/monaco/platform/instantiation/common/instantiation.dart'
    show IInstantiationServiceType;
import '../../../src/monaco/platform/undo_redo/common/undo_redo_service.dart'
    show UndoRedoService;
import 'engine_binding.dart';

/// [EngineBinding] backed by the **ported `TextModel`** (PieceTree buffer,
/// EOL normalization, line/offset conversion). Edits go through
/// `TextModel.applyEdits`, so the buffer is updated incrementally instead of
/// rebuilding the whole document on every keystroke.
///
/// Language services are stubbed: the widget layer drives tokenization with the
/// ported Monarch lexer (`MonarchHighlighter`), not the model's tokenization
/// stack yet.
class TextModelEngineBinding implements EngineBinding {
  TextModelEngineBinding(String initialText)
      : _model = TextModel(
          initialText,
          'plaintext',
          TextModel.DEFAULT_CREATION_OPTIONS,
          undoRedoService:
              UndoRedoService(_DialogService(), _NotificationService()),
          languageService: _languageService,
          languageConfigurationService: _languageConfigurationService,
          instantiationService: _instantiationService,
        ) {
    if (_model.getEOL() != '\n') _model.setEOL(0 /* EndOfLineSequence.LF */);
  }

  final TextModel _model;

  /// The underlying engine model.
  ///
  /// Exposed for P1 adoption: when `EngineFeature.model` is active the
  /// controller routes decorations and undo through this model instead of its
  /// own bookkeeping. Not part of the frozen contract in `engineContractMembers`
  /// beyond `TextModel.*`, which already covers every member read here.
  TextModel get model => _model;

  @override
  String get text => _model.getValue(EndOfLinePreference.LF);

  @override
  int get lineCount => _model.getLineCount();

  @override
  String lineAt(int lineNumber) => _model.getLineContent(lineNumber);

  @override
  int lineLength(int lineNumber) => lineAt(lineNumber).length;

  @override
  void setText(String text) => _model.setValue(text);

  @override
  void replaceRange(int startOffset, int endOffset, String text) {
    final String doc = this.text;
    final int start = startOffset.clamp(0, doc.length);
    final int end = endOffset.clamp(0, doc.length);
    if (start == end && text.isEmpty) return;
    final Position startPosition = _positionAt(start);
    final Position endPosition = _positionAt(end);
    _model.applyEdits(
      <Object?>[
        ValidAnnotatedEditOperation(
          null,
          Range(startPosition.lineNumber, startPosition.column,
              endPosition.lineNumber, endPosition.column),
          text,
          false,
          false,
          false,
        ),
      ],
      false,
      EditSources.applyEdits(),
    );
  }

  Position _positionAt(int offset) {
    int remaining = offset;
    for (int line = 1; line <= lineCount; line++) {
      final int length = lineLength(line);
      if (remaining <= length) return Position(line, remaining + 1);
      remaining -= length + 1;
    }
    final int last = lineCount;
    return Position(last, lineLength(last) + 1);
  }

  @override
  void dispose() => _model.dispose();
}

// ---------------------------------------------------------------------------
// Minimal service shims (same shape as the TextModel batch tests).
// ---------------------------------------------------------------------------

class _Noop implements IDisposable {
  const _Noop();
  @override
  void dispose() {}
}

IDisposable _noopEvent(dynamic listener, [dynamic thisArgs, dynamic disposables]) =>
    const _Noop();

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
  dynamic noSuchMethod(Invocation invocation) => null;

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

class _LanguageConfigurationService
    implements ILanguageConfigurationServiceForRegistry {
  @override
  Event<LanguageConfigurationServiceChangeEvent> get onDidChange => _noopEvent;

  @override
  IDisposable registerConfiguration(
          String languageId, LanguageConfiguration configuration,
          [int? priority]) =>
      const _Noop();

  @override
  ResolvedLanguageConfiguration getLanguageConfiguration(String languageId) =>
      ResolvedLanguageConfiguration(languageId, LanguageConfiguration());
}

class _InstantiationService implements IInstantiationServiceType {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _DialogService {
  Future<Map<String, Object?>> confirm(Object? options) async =>
      <String, Object?>{'confirmed': true};
  Future<Object?> show(Object? options) async => null;
}

class _NotificationService {
  void error(Object? e) {}
  void warn(Object? m) {}
  void info(Object? m) {}
  void notify(Object? m) {}
}

final _LanguageService _languageService = _LanguageService();
final _LanguageConfigurationService _languageConfigurationService =
    _LanguageConfigurationService();
final _InstantiationService _instantiationService = _InstantiationService();