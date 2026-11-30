// ---------------------------------------------------------------------------
// Generated 1:1 from vscode/src/vs/editor/test/browser/view_model/
// modelLineProjection.test.ts @bfbf12b (batch847, record-replay).
// Do not edit by hand — regenerate with tool/ts2dart/_gen_batch847.py.
//
// The official test bodies were executed against the REAL TypeScript
// `ViewModelLinesFromProjectedModel` (viewModelLines.ts), the REAL
// `ModelLineProjection` (modelLineProjection.ts) and the REAL `TextModel`,
// wiring the real `TestConfiguration`, `MonospaceLineBreaksComputerFactory` and
// the real global `TokenizationRegistry` (with real
// `EncodedTokenizationResult`s). `createTextModel` was reimplemented on top of
// the real `TextModel` (the official helper depends on the sinon-based
// `TestInstantiationService`).
//
// Every test-visible call on the `lines` collection (`owner: "lines"`), on the
// test's projection objects (`owner: "projection"`) and on the `TextModel`
// (`owner: "model"`) is recorded as one step `{owner, method, args, result,
// target?}`. Calls made internally while such a top-level call runs are not
// recorded. This file rebuilds the same environment from the recorded setup
// metadata and replays exactly those steps on the REAL ported Dart classes,
// comparing every normalized result 1:1.
//
// Dart-side adaptations (all forced by the port's signatures):
//   * `createTextModel` is replaced by a direct `TextModel(...)` construction
//     with the batch844/846 fake language services (TS resolves the same
//     default creation options).
//   * `MonospaceLineBreaksComputerFactory(breakBeforeChars, breakAfterChars)`
//     matches the TS constructor order (recorded per case).
//   * `FontInfo`/`FontInfoOptions` are rebuilt from the recorded resolved
//     `TestConfiguration` font fields (constructor args recorded from real TS).
//   * The suite-2 tokenizer is implemented in Dart as a
//     `TokenizationSupportForSyntaxTokenBackend` that returns, in order, the
//     `EncodedTokenizationResult.tokens` recorded from the real TS tokenizer.
//     The observed `(line, hasEOL)` call sequence is compared with the recorded
//     one.
//   * `IViewLineTokens` is normalized via `getCount`/`getEndOffset`/
//     `getForeground`; `ViewLineData.inlineDecorations` offsets are
//     `range.startColumn - 1` / `range.endColumn - 1` (exactly what the test
//     asserts).
//   * `TextModel.deltaDecorations` returns model-local ids, so its result is
//     normalized to `["ids", length]` (the official test ignores the ids).
//   * Each replayed suite-2 case registers its tokenization under a unique
//     language id suffix, because the ported `TokenizationTextModelPart` keeps
//     its token backend (and its global `TokenizationRegistry` listener) alive
//     after `TextModel.dispose()`; the id is otherwise inert here.
//
// Skipped: none — all 6 official cases are replayed.
// ---------------------------------------------------------------------------

// ignore_for_file: avoid_print, non_constant_identifier_names

import 'dart:convert' show jsonDecode, jsonEncode;
import 'dart:typed_data' show Uint32List;

import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/src/monaco/base/common/event.dart' show Event;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/editor/common/config/font_info.dart'
    show FontInfo, FontInfoOptions;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/languages.dart'
    show EncodedTokenizationResult, TokenizationRegistry;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language.dart'
    show ILanguageServiceType;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language_configuration.dart'
    show LanguageConfiguration;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language_configuration_registry.dart'
    show
        ILanguageConfigurationServiceForRegistry,
        LanguageConfigurationServiceChangeEvent,
        ResolvedLanguageConfiguration;
import 'package:semi_design_flutter/src/monaco/editor/common/model/text_model.dart'
    show IModelDecorationOptions, IModelDeltaDecoration, InjectedTextOptions, TextModel;
import 'package:semi_design_flutter/src/monaco/editor/common/model/text_model_tokens.dart'
    show
        IBackgroundTokenizationStoreForTokenModel,
        IStateForTokenization,
        ITextModelForTokenModel;
import 'package:semi_design_flutter/src/monaco/editor/common/model/tokens/tokenizer_syntax_token_backend.dart'
    show
        IBackgroundTokenizerForSyntaxTokenBackend,
        TokenizationSupportForSyntaxTokenBackend;
import 'package:semi_design_flutter/src/monaco/editor/common/model_line_projection_data.dart'
    show ModelLineProjectionData;
import 'package:semi_design_flutter/src/monaco/editor/common/tokens/line_tokens.dart'
    show ILanguageIdCodec;
import 'package:semi_design_flutter/src/monaco/editor/common/view_model/model_line_projection.dart'
    show createModelLineProjection;
import 'package:semi_design_flutter/src/monaco/editor/common/view_model/monospace_line_breaks_computer.dart'
    show MonospaceLineBreaksComputerFactory;
import 'package:semi_design_flutter/src/monaco/editor/common/view_model/view_model_lines.dart'
    show ViewModelLinesFromProjectedModel;
import 'package:semi_design_flutter/src/monaco/editor/common/view_model.dart'
    show ViewLineData;
import 'package:semi_design_flutter/src/monaco/platform/instantiation/common/instantiation.dart'
    show IInstantiationServiceType;
import 'package:semi_design_flutter/src/monaco/platform/undo_redo/common/undo_redo_service.dart'
    show UndoRedoService;

// ---------------------------------------------------------------------------
// Fake services (same minimal surface as the batch844/846 TextModel replay).
// ---------------------------------------------------------------------------
class _Noop implements IDisposable {
  const _Noop();
  @override
  void dispose() {}
}

IDisposable _noopEvent(dynamic listener,
        [dynamic thisArgs, dynamic disposables]) =>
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
  void requestBasicLanguageFeatures(String languageId) {}
  @override
  void requestRichLanguageFeatures(String languageId) {}
  @override
  Event<String> get onDidRequestBasicLanguageFeatures => _noopEvent;
  @override
  Event<String> get onDidRequestRichLanguageFeatures => _noopEvent;
  @override
  Event<void> get onDidChange => _noopEvent;
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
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

// ---------------------------------------------------------------------------
// Tokenization replay: returns the real TS `EncodedTokenizationResult.tokens`.
// ---------------------------------------------------------------------------
class _NullTokenState implements IStateForTokenization {
  @override
  IStateForTokenization clone() => this;
  @override
  bool equals(Object other) => identical(this, other);
}

class _RecordedTokenizationSupport
    implements TokenizationSupportForSyntaxTokenBackend {
  _RecordedTokenizationSupport(this.calls);

  final List<Object?> calls;
  final List<List<Object?>> observed = <List<Object?>>[];
  int _index = 0;

  @override
  IStateForTokenization getInitialState() => _NullTokenState();

  @override
  EncodedTokenizationResult tokenizeEncoded(
      String text, bool hasEOL, IStateForTokenization state) {
    observed.add(<Object?>[text, hasEOL]);
    if (_index >= calls.length) {
      throw StateError('unexpected extra tokenizeEncoded call');
    }
    final Map<String, Object?> c =
        (calls[_index++] as Map).cast<String, Object?>();
    final List<int> raw = (c['tokens'] as List)
        .map<int>((Object? e) => (e as num).toInt())
        .toList();
    return EncodedTokenizationResult(
        Uint32List.fromList(raw), const <Object?>[], state);
  }

  @override
  bool get backgroundTokenizerShouldOnlyVerifyTokens => false;

  @override
  IBackgroundTokenizerForSyntaxTokenBackend? createBackgroundTokenizer(
          ITextModelForTokenModel textModel,
          IBackgroundTokenizationStoreForTokenModel store) =>
      null;
}

// ---------------------------------------------------------------------------
// Test helper model (`createModel(text)` from the official test).
// ---------------------------------------------------------------------------
class _FakeTokenization {
  dynamic getLineTokens(int lineNumber) => null;
}

class _FakeSimpleModel {
  _FakeSimpleModel(this.text);
  final String text;

  dynamic get tokenization => _FakeTokenization();

  String getLineContent(int lineNumber) => text;
  int getLineLength(int lineNumber) => text.length;
  int getLineMinColumn(int lineNumber) => 1;
  int getLineMaxColumn(int lineNumber) => text.length + 1;

  String getValueInRange(Object range, [int? eol]) {
    final Map<String, Object?> r = (range as Map).cast<String, Object?>();
    final int startColumn = (r['startColumn'] as num).toInt();
    final int endColumn = (r['endColumn'] as num).toInt();
    return text.substring(startColumn - 1, endColumn - 1);
  }
}

// ---------------------------------------------------------------------------
// Normalization helpers.
// ---------------------------------------------------------------------------
int _asInt(Object? v) => (v as num).toInt();

Object? _norm(Object? v) {
  if (v == null) return null;
  if (v is bool || v is String) return v;
  if (v is num) {
    if (v is double) {
      if (v.isNaN) return 'NaN';
      if (v == double.infinity) return 'Infinity';
      if (v == double.negativeInfinity) return '-Infinity';
    }
    return v;
  }
  if (v is Position) return <Object?>['P', v.lineNumber, v.column];
  if (v is Range) {
    return <Object?>[
      'R', v.startLineNumber, v.startColumn, v.endLineNumber, v.endColumn,
    ];
  }
  if (v is List) return v.map(_norm).toList();
  return v.toString();
}

Position _positionFrom(Object? v) {
  final List<Object?> l = v as List<Object?>;
  return Position(_asInt(l[1]), _asInt(l[2]));
}

Range _rangeFrom(Object? v) {
  final List<Object?> l = v as List<Object?>;
  return Range(_asInt(l[1]), _asInt(l[2]), _asInt(l[3]), _asInt(l[4]));
}

Object? _argValue(Object? a) {
  if (a is List) {
    if (a.isNotEmpty && a[0] == 'R') return _rangeFrom(a);
    if (a.isNotEmpty && a[0] == 'P') return _positionFrom(a);
    return a.map(_argValue).toList();
  }
  return a;
}

Object? _viewLineDataNorm(ViewLineData? v) {
  if (v == null) return null;
  final dynamic tokens = v.tokens;
  final List<Object?> tokenArr = <Object?>[];
  if (tokens != null) {
    final int count = tokens.getCount() as int;
    for (int i = 0; i < count; i++) {
      tokenArr.add(<Object?>[tokens.getEndOffset(i), tokens.getForeground(i)]);
    }
  }
  List<Object?>? decNorm;
  final List<Object?>? decs = v.inlineDecorations;
  if (decs != null) {
    decNorm = decs.map<Object?>((Object? d) {
      final Range r = (d as dynamic).range as Range;
      return <Object?>[r.startColumn - 1, r.endColumn - 1];
    }).toList();
  }
  return <String, Object?>{
    'content': v.content,
    'continuesWithWrappedLine': v.continuesWithWrappedLine,
    'minColumn': v.minColumn,
    'maxColumn': v.maxColumn,
    'startVisibleColumn': v.startVisibleColumn,
    'tokens': tokenArr,
    'inlineDecorations': decNorm,
  };
}

FontInfo _fontInfoFrom(Map<String, Object?> m) => FontInfo(
      FontInfoOptions(
        pixelRatio: (m['pixelRatio'] as num).toDouble(),
        fontFamily: m['fontFamily'] as String,
        fontWeight: m['fontWeight'] as String,
        fontSize: (m['fontSize'] as num).toDouble(),
        fontFeatureSettings: m['fontFeatureSettings'] as String,
        fontVariationSettings: m['fontVariationSettings'] as String,
        lineHeight: (m['lineHeight'] as num).toDouble(),
        letterSpacing: (m['letterSpacing'] as num).toDouble(),
        isMonospace: m['isMonospace'] as bool,
        typicalHalfwidthCharacterWidth:
            (m['typicalHalfwidthCharacterWidth'] as num).toDouble(),
        typicalFullwidthCharacterWidth:
            (m['typicalFullwidthCharacterWidth'] as num).toDouble(),
        canUseHalfwidthRightwardsArrow:
            m['canUseHalfwidthRightwardsArrow'] as bool,
        spaceWidth: (m['spaceWidth'] as num).toDouble(),
        middotWidth: (m['middotWidth'] as num).toDouble(),
        wsmiddotWidth: (m['wsmiddotWidth'] as num).toDouble(),
        maxDigitWidth: (m['maxDigitWidth'] as num).toDouble(),
      ),
      m['isTrusted'] as bool,
    );

ModelLineProjectionData _projectionDataFrom(Map<String, Object?> m) {
  List<int>? ints(Object? raw) => raw == null
      ? null
      : (raw as List).map<int>((Object? e) => (e as num).toInt()).toList();
  List<Map<String, dynamic>>? options(Object? raw) => raw == null
      ? null
      : (raw as List)
          .map<Map<String, dynamic>>(
              (Object? e) => Map<String, dynamic>.from(e as Map))
          .toList();
  return ModelLineProjectionData(
    ints(m['injectionOffsets']),
    options(m['injectionOptions']),
    ints(m['breakOffsets'])!,
    (m['breakOffsetsVisibleColumn'] as List)
        .map<num>((Object? e) => e as num)
        .toList(),
    m['wrappedTextIndentLength'] as num,
  );
}

// ---------------------------------------------------------------------------
// Replay.
// ---------------------------------------------------------------------------
class _Runner {
  _Runner(this.name, this.caseSeq, this.data, this.mismatches);

  final String name;
  final int caseSeq;
  final Map<String, Object?> data;
  final List<String> mismatches;

  /// The ported `TokenizationTextModelPart` keeps its token backend alive past
  /// `TextModel.dispose()` (TS disposes it through the observable's store).
  /// A unique language id per replayed case keeps the leaked
  /// `TokenizationRegistry` listener of an earlier case from touching its
  /// disposed model; the language id is otherwise inert here (`_Codec` encodes
  /// every id to 1 and the fake language configuration is language-agnostic).
  String _langId(String recorded) => '$recorded#$caseSeq';

  final Map<int, Object?> objects = <int, Object?>{};
  final List<Map<String, Object?>> _lineDefs = <Map<String, Object?>>[];
  late final UndoRedoService _undoRedoService;
  TextModel? _model;
  ViewModelLinesFromProjectedModel? _lines;
  bool _modelDisposed = false;
  bool _linesDisposed = false;

  void run() {
    final Map<String, Object?> setup =
        (data['setup'] as Map).cast<String, Object?>();
    _undoRedoService =
        UndoRedoService(_DialogService(), _NotificationService());

    IDisposable? registration;
    _RecordedTokenizationSupport? support;
    final Object? tokenization = setup['tokenization'];
    String? tokenizationLanguageId;
    if (tokenization != null) {
      final Map<String, Object?> t =
          (tokenization as Map).cast<String, Object?>();
      tokenizationLanguageId = t['languageId'] as String;
      support = _RecordedTokenizationSupport(t['calls'] as List<Object?>);
      registration = TokenizationRegistry.register(
          _langId(tokenizationLanguageId), support);
    }

    for (final Object? raw in setup['models'] as List<Object?>) {
      final Map<String, Object?> m = (raw as Map).cast<String, Object?>();
      final String recordedLanguageId = m['languageId'] as String;
      final TextModel model = TextModel(
        m['text'] as String,
        tokenizationLanguageId == recordedLanguageId
            ? _langId(recordedLanguageId)
            : recordedLanguageId,
        TextModel.DEFAULT_CREATION_OPTIONS,
        undoRedoService: _undoRedoService,
        languageService: _languageService,
        languageConfigurationService: _languageConfigurationService,
        instantiationService: _instantiationService,
      );
      objects[_asInt(m['id'])] = model;
      _model = model;
    }

    for (final Object? raw in setup['fakeModels'] as List<Object?>) {
      final Map<String, Object?> m = (raw as Map).cast<String, Object?>();
      objects[_asInt(m['id'])] = _FakeSimpleModel(m['text'] as String);
    }

    for (final Object? raw in setup['projections'] as List<Object?>) {
      final Map<String, Object?> m = (raw as Map).cast<String, Object?>();
      final ModelLineProjectionData pdata =
          _projectionDataFrom((m['data'] as Map).cast<String, Object?>());
      objects[_asInt(m['id'])] = createModelLineProjection(pdata, true);
    }

    final Object? forceLine = setup['forceTokenization'];
    if (forceLine != null && _model != null) {
      _model!.tokenization.forceTokenization(_asInt(forceLine));
    }

    for (final Object? raw in setup['lines'] as List<Object?>) {
      _lineDefs.add((raw as Map).cast<String, Object?>());
    }

    final List<Object?> steps = data['steps'] as List<Object?>;
    for (int i = 0; i < steps.length; i++) {
      final Map<String, Object?> step =
          (steps[i] as Map).cast<String, Object?>();
      Object? actual;
      try {
        actual = _invoke(step);
      } catch (e) {
        mismatches.add('$name [$i] ${step['owner']}.${step['method']} threw: $e');
        continue;
      }
      final Object? actualNorm = _resultNorm(step, actual);
      final Object? expectedNorm = step['result'];
      if (jsonEncode(actualNorm) != jsonEncode(expectedNorm)) {
        mismatches.add('$name [$i] ${step['owner']}.${step['method']} result: '
            'expected ${jsonEncode(expectedNorm)} got ${jsonEncode(actualNorm)}');
      }
    }

    if (support != null) {
      final List<Object?> expected = ((tokenization! as Map)['calls'] as List)
          .map<Object?>((Object? raw) {
        final Map<String, Object?> c = (raw as Map).cast<String, Object?>();
        return <Object?>[c['line'], c['hasEOL']];
      }).toList();
      final List<Object?> actual = support.observed
          .map<Object?>((List<Object?> o) => <Object?>[o[0], o[1]])
          .toList();
      if (jsonEncode(actual) != jsonEncode(expected)) {
        mismatches.add('$name tokenizeEncoded calls: '
            'expected ${jsonEncode(expected)} got ${jsonEncode(actual)}');
      }
    }

    // Dispose the language registration before the model: the ported
    // TokenizationRegistry listener reaches the model during `handleChange`,
    // and the official test's teardown order is not observable.
    registration?.dispose();
    if (!_linesDisposed && _lines != null) {
      _lines!.dispose();
    }
    if (!_modelDisposed && _model != null) {
      _model!.dispose();
    }
  }

  /// Lines are built lazily on their first replayed call: in the injected-text
  /// case the test applies `model.deltaDecorations(...)` BEFORE constructing
  /// the lines collection, so the decorations must be in place first.
  void _ensureLines() {
    for (final Map<String, Object?> d in _lineDefs) {
      final int id = _asInt(d['id']);
      if (objects.containsKey(id)) continue;
      final TextModel model = objects[_asInt(d['modelId'])]! as TextModel;
      final FontInfo fontInfo =
          _fontInfoFrom((d['fontInfo'] as Map).cast<String, Object?>());
      final MonospaceLineBreaksComputerFactory factory =
          MonospaceLineBreaksComputerFactory(
              d['breakBeforeChars'] as String, d['breakAfterChars'] as String);
      final ViewModelLinesFromProjectedModel lines =
          ViewModelLinesFromProjectedModel(
        _asInt(d['editorId']),
        model,
        factory,
        factory,
        fontInfo,
        _asInt(d['tabSize']),
        d['wrappingStrategy'] as String,
        _asInt(d['wrappingColumn']),
        _asInt(d['wrappingIndent']),
        d['wordBreak'] as String,
        d['wrapOnEscapedLineFeeds'] as bool,
        d['useTwoCellFullwidthCharacters'] as bool,
      );
      objects[id] = lines;
      _lines = lines;
    }
  }

  Object? _resultNorm(Map<String, Object?> step, Object? actual) {
    final String owner = step['owner'] as String;
    final String method = step['method'] as String;
    if (owner == 'lines') {
      if (method == 'dispose') return null;
      if (method == 'getViewLineData') {
        return _viewLineDataNorm(actual as ViewLineData?);
      }
      if (method == 'getViewLinesData') {
        return (actual as List<ViewLineData?>)
            .map<Object?>(_viewLineDataNorm)
            .toList();
      }
    }
    if (owner == 'model') {
      if (method == 'dispose') return null;
      if (method == 'deltaDecorations') {
        return <Object?>['ids', (actual as List<Object?>).length];
      }
    }
    return _norm(actual);
  }

  List<Object?> _args(Map<String, Object?> step) =>
      (step['args'] as List).cast<Object?>();

  Object? _invoke(Map<String, Object?> step) {
    final String owner = step['owner'] as String;
    final String method = step['method'] as String;
    final List<Object?> args = _args(step);

    if (owner == 'projection') {
      final dynamic p = objects[_asInt(step['target'])];
      switch (method) {
        case 'getViewLineCount':
          return p.getViewLineCount();
        case 'getViewLineContent':
          return p.getViewLineContent(
              _projectionArg(args[0]), _asInt(args[1]), _asInt(args[2]));
        case 'getViewLineLength':
          return p.getViewLineLength(
              _projectionArg(args[0]), _asInt(args[1]), _asInt(args[2]));
        case 'getViewLineMinColumn':
          return p.getViewLineMinColumn(
              _projectionArg(args[0]), _asInt(args[1]), _asInt(args[2]));
        case 'getViewLineMaxColumn':
          return p.getViewLineMaxColumn(
              _projectionArg(args[0]), _asInt(args[1]), _asInt(args[2]));
        case 'getViewLineContinuesWithWrappedLine':
          return p.getViewLineContinuesWithWrappedLine(_asInt(args[0]));
        case 'getModelColumnOfViewPosition':
          return p.getModelColumnOfViewPosition(_asInt(args[0]), _asInt(args[1]));
        case 'getViewPositionOfModelPosition':
          return p.getViewPositionOfModelPosition(
              _asInt(args[0]), _asInt(args[1]));
        case 'getViewLineNumberOfModelPosition':
          return p.getViewLineNumberOfModelPosition(
              _asInt(args[0]), _asInt(args[1]));
        default:
          throw StateError('unknown projection method: $method');
      }
    }

    if (owner == 'lines') {
      _ensureLines();
      final ViewModelLinesFromProjectedModel lines =
          objects[_asInt(step['target'])]! as ViewModelLinesFromProjectedModel;
      switch (method) {
        case 'dispose':
          _linesDisposed = true;
          lines.dispose();
          return null;
        case 'setHiddenAreas':
          return lines.setHiddenAreas(
              (_argValue(args[0]) as List).cast<Range>());
        case 'modelPositionIsVisible':
          return lines.modelPositionIsVisible(_asInt(args[0]), _asInt(args[1]));
        case 'getViewLineCount':
          return lines.getViewLineCount();
        case 'getViewLinesIndentGuides':
          return lines.getViewLinesIndentGuides(
              _asInt(args[0]), _asInt(args[1]));
        case 'getViewLineContent':
          return lines.getViewLineContent(_asInt(args[0]));
        case 'getViewLineMinColumn':
          return lines.getViewLineMinColumn(_asInt(args[0]));
        case 'getViewLineMaxColumn':
          return lines.getViewLineMaxColumn(_asInt(args[0]));
        case 'getViewLineContinuesWithWrappedLine':
          return lines.getViewLineContinuesWithWrappedLine(_asInt(args[0]));
        case 'getViewLineData':
          return lines.getViewLineData(_asInt(args[0]));
        case 'getViewLinesData':
          return lines.getViewLinesData(_asInt(args[0]), _asInt(args[1]),
              (args[2] as List).map<bool>((Object? e) => e as bool).toList());
        case 'convertViewPositionToModelPosition':
          return lines.convertViewPositionToModelPosition(
              _asInt(args[0]), _asInt(args[1]));
        case 'convertModelPositionToViewPosition':
          return lines.convertModelPositionToViewPosition(
              _asInt(args[0]), _asInt(args[1]));
        default:
          throw StateError('unknown lines method: $method');
      }
    }

    if (owner == 'model') {
      final TextModel model = _model!;
      switch (method) {
        case 'getLineCount':
          return model.getLineCount();
        case 'getLineMinColumn':
          return model.getLineMinColumn(_asInt(args[0]));
        case 'getLineMaxColumn':
          return model.getLineMaxColumn(_asInt(args[0]));
        case 'validatePosition':
          return model.validatePosition(_positionFrom(args[0]));
        case 'deltaDecorations':
          _modelDisposed = false;
          return model.deltaDecorations(
            (args[0] as List).map<String>((Object? e) => e as String).toList(),
            (args[1] as List).map<IModelDeltaDecoration>((Object? raw) {
              final Map<String, Object?> m =
                  (raw as Map).cast<String, Object?>();
              return IModelDeltaDecoration(
                _rangeFrom(m['range']),
                IModelDecorationOptions(
                  description: (m['description'] as String?) ?? '',
                  after: _injectedTextFrom(m['after']),
                  before: _injectedTextFrom(m['before']),
                  showIfCollapsed: m['showIfCollapsed'] as bool? ?? false,
                ),
              );
            }).toList(),
          );
        case 'dispose':
          _modelDisposed = true;
          model.dispose();
          return null;
        default:
          throw StateError('unknown model method: $method');
      }
    }

    throw StateError('unknown owner: $owner');
  }

  Object? _projectionArg(Object? a) {
    if (a is List) {
      if (a.isNotEmpty && a[0] == 'fakeModel') {
        return objects[_asInt(a[1])];
      }
      return _argValue(a);
    }
    return a;
  }

  InjectedTextOptions? _injectedTextFrom(Object? raw) {
    if (raw == null) return null;
    final Map<String, Object?> m = (raw as Map).cast<String, Object?>();
    return InjectedTextOptions(
      content: m['content'] as String,
      inlineClassName: m['inlineClassName'] as String?,
    );
  }
}

final List<String> mismatches = <String>[];
int totalSteps = 0;
int _caseSeq = 0;

void runAll() {
  final Map<String, Object?> truth =
      jsonDecode(_truthJson) as Map<String, Object?>;
  final List<Object?> cases = truth['cases'] as List<Object?>;
  mismatches.clear();
  totalSteps = 0;
  _caseSeq = 0;
  for (final Object? raw in cases) {
    final List<Object?> pair = raw as List<Object?>;
    final String name = pair[0] as String;
    final Map<String, Object?> data =
        (pair[1] as Map).cast<String, Object?>();
    totalSteps += (data['steps'] as List).length;
    _Runner(name, _caseSeq++, data, mismatches).run();
  }
}

const String _truthJson = r'''
{
 "source": "modelLineProjection.test.ts",
 "cases": [
  [
   "Editor ViewModel - SplitLinesCollection :: SplitLine",
   {
    "setup": {
     "models": [],
     "lines": [],
     "fakeModels": [
      {
       "id": 2,
       "text": "My First LineMy Second LineAnd another one"
      },
      {
       "id": 4,
       "text": "My First LineMy Second LineAnd another one"
      }
     ],
     "projections": [
      {
       "id": 1,
       "data": {
        "injectionOffsets": null,
        "injectionOptions": null,
        "breakOffsets": [
         13,
         27,
         42
        ],
        "breakOffsetsVisibleColumn": [
         13,
         27,
         42
        ],
        "wrappedTextIndentLength": 0
       }
      },
      {
       "id": 3,
       "data": {
        "injectionOffsets": null,
        "injectionOptions": null,
        "breakOffsets": [
         13,
         27,
         42
        ],
        "breakOffsetsVisibleColumn": [
         13,
         27,
         42
        ],
        "wrappedTextIndentLength": 4
       }
      }
     ],
     "tokenization": null,
     "forceTokenization": null
    },
    "steps": [
     {
      "owner": "projection",
      "method": "getViewLineCount",
      "args": [],
      "result": 3,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewLineContent",
      "args": [
       [
        "fakeModel",
        2
       ],
       1,
       0
      ],
      "result": "My First Line",
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewLineContent",
      "args": [
       [
        "fakeModel",
        2
       ],
       1,
       1
      ],
      "result": "My Second Line",
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewLineContent",
      "args": [
       [
        "fakeModel",
        2
       ],
       1,
       2
      ],
      "result": "And another one",
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        2
       ],
       1,
       0
      ],
      "result": 14,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        2
       ],
       1,
       1
      ],
      "result": 15,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        2
       ],
       1,
       2
      ],
      "result": 16,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewLineContinuesWithWrappedLine",
      "args": [
       0
      ],
      "result": true,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewLineContinuesWithWrappedLine",
      "args": [
       1
      ],
      "result": true,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewLineContinuesWithWrappedLine",
      "args": [
       2
      ],
      "result": false,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       0,
       1
      ],
      "result": 1,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       0,
       2
      ],
      "result": 2,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       0,
       3
      ],
      "result": 3,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       0,
       4
      ],
      "result": 4,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       0,
       5
      ],
      "result": 5,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       0,
       6
      ],
      "result": 6,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       0,
       7
      ],
      "result": 7,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       0,
       8
      ],
      "result": 8,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       0,
       9
      ],
      "result": 9,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       0,
       10
      ],
      "result": 10,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       0,
       11
      ],
      "result": 11,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       0,
       12
      ],
      "result": 12,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       0,
       13
      ],
      "result": 13,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       0,
       14
      ],
      "result": 14,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       1,
       1
      ],
      "result": 14,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       1,
       2
      ],
      "result": 15,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       1,
       3
      ],
      "result": 16,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       1,
       4
      ],
      "result": 17,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       1,
       5
      ],
      "result": 18,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       1,
       6
      ],
      "result": 19,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       1,
       7
      ],
      "result": 20,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       1,
       8
      ],
      "result": 21,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       1,
       9
      ],
      "result": 22,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       1,
       10
      ],
      "result": 23,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       1,
       11
      ],
      "result": 24,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       1,
       12
      ],
      "result": 25,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       1,
       13
      ],
      "result": 26,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       1,
       14
      ],
      "result": 27,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       1,
       15
      ],
      "result": 28,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       2,
       1
      ],
      "result": 28,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       2,
       2
      ],
      "result": 29,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       2,
       3
      ],
      "result": 30,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       2,
       4
      ],
      "result": 31,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       2,
       5
      ],
      "result": 32,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       2,
       6
      ],
      "result": 33,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       2,
       7
      ],
      "result": 34,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       2,
       8
      ],
      "result": 35,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       2,
       9
      ],
      "result": 36,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       2,
       10
      ],
      "result": 37,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       2,
       11
      ],
      "result": 38,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       2,
       12
      ],
      "result": 39,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       2,
       13
      ],
      "result": 40,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       2,
       14
      ],
      "result": 41,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       2,
       15
      ],
      "result": 42,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       2,
       16
      ],
      "result": 43,
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       1
      ],
      "result": [
       "P",
       0,
       1
      ],
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       2
      ],
      "result": [
       "P",
       0,
       2
      ],
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       3
      ],
      "result": [
       "P",
       0,
       3
      ],
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       4
      ],
      "result": [
       "P",
       0,
       4
      ],
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       5
      ],
      "result": [
       "P",
       0,
       5
      ],
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       6
      ],
      "result": [
       "P",
       0,
       6
      ],
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       7
      ],
      "result": [
       "P",
       0,
       7
      ],
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       8
      ],
      "result": [
       "P",
       0,
       8
      ],
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       9
      ],
      "result": [
       "P",
       0,
       9
      ],
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       10
      ],
      "result": [
       "P",
       0,
       10
      ],
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       11
      ],
      "result": [
       "P",
       0,
       11
      ],
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       12
      ],
      "result": [
       "P",
       0,
       12
      ],
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       13
      ],
      "result": [
       "P",
       0,
       13
      ],
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       14
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       15
      ],
      "result": [
       "P",
       1,
       2
      ],
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       16
      ],
      "result": [
       "P",
       1,
       3
      ],
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       17
      ],
      "result": [
       "P",
       1,
       4
      ],
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       18
      ],
      "result": [
       "P",
       1,
       5
      ],
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       19
      ],
      "result": [
       "P",
       1,
       6
      ],
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       20
      ],
      "result": [
       "P",
       1,
       7
      ],
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       21
      ],
      "result": [
       "P",
       1,
       8
      ],
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       22
      ],
      "result": [
       "P",
       1,
       9
      ],
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       23
      ],
      "result": [
       "P",
       1,
       10
      ],
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       24
      ],
      "result": [
       "P",
       1,
       11
      ],
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       25
      ],
      "result": [
       "P",
       1,
       12
      ],
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       26
      ],
      "result": [
       "P",
       1,
       13
      ],
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       27
      ],
      "result": [
       "P",
       1,
       14
      ],
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       28
      ],
      "result": [
       "P",
       2,
       1
      ],
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       29
      ],
      "result": [
       "P",
       2,
       2
      ],
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       30
      ],
      "result": [
       "P",
       2,
       3
      ],
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       31
      ],
      "result": [
       "P",
       2,
       4
      ],
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       32
      ],
      "result": [
       "P",
       2,
       5
      ],
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       33
      ],
      "result": [
       "P",
       2,
       6
      ],
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       34
      ],
      "result": [
       "P",
       2,
       7
      ],
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       35
      ],
      "result": [
       "P",
       2,
       8
      ],
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       36
      ],
      "result": [
       "P",
       2,
       9
      ],
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       37
      ],
      "result": [
       "P",
       2,
       10
      ],
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       38
      ],
      "result": [
       "P",
       2,
       11
      ],
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       39
      ],
      "result": [
       "P",
       2,
       12
      ],
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       40
      ],
      "result": [
       "P",
       2,
       13
      ],
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       41
      ],
      "result": [
       "P",
       2,
       14
      ],
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       42
      ],
      "result": [
       "P",
       2,
       15
      ],
      "target": 1
     },
     {
      "owner": "projection",
      "method": "getViewLineCount",
      "args": [],
      "result": 3,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineContent",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       0
      ],
      "result": "My First Line",
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineContent",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       1
      ],
      "result": "    My Second Line",
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineContent",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       2
      ],
      "result": "    And another one",
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       0
      ],
      "result": 14,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       1
      ],
      "result": 19,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       2
      ],
      "result": 20,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineCount",
      "args": [],
      "result": 3,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       0
      ],
      "result": 14,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       0,
       1
      ],
      "result": 1,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       0
      ],
      "result": 14,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       0,
       2
      ],
      "result": 2,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       0
      ],
      "result": 14,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       0,
       3
      ],
      "result": 3,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       0
      ],
      "result": 14,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       0,
       4
      ],
      "result": 4,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       0
      ],
      "result": 14,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       0,
       5
      ],
      "result": 5,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       0
      ],
      "result": 14,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       0,
       6
      ],
      "result": 6,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       0
      ],
      "result": 14,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       0,
       7
      ],
      "result": 7,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       0
      ],
      "result": 14,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       0,
       8
      ],
      "result": 8,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       0
      ],
      "result": 14,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       0,
       9
      ],
      "result": 9,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       0
      ],
      "result": 14,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       0,
       10
      ],
      "result": 10,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       0
      ],
      "result": 14,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       0,
       11
      ],
      "result": 11,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       0
      ],
      "result": 14,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       0,
       12
      ],
      "result": 12,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       0
      ],
      "result": 14,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       0,
       13
      ],
      "result": 13,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       0
      ],
      "result": 14,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       0,
       14
      ],
      "result": 14,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       0
      ],
      "result": 14,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineCount",
      "args": [],
      "result": 3,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       1
      ],
      "result": 19,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       1,
       1
      ],
      "result": 14,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       1
      ],
      "result": 19,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       1,
       2
      ],
      "result": 14,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       1
      ],
      "result": 19,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       1,
       3
      ],
      "result": 14,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       1
      ],
      "result": 19,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       1,
       4
      ],
      "result": 14,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       1
      ],
      "result": 19,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       1,
       5
      ],
      "result": 14,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       1
      ],
      "result": 19,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       1,
       6
      ],
      "result": 15,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       1
      ],
      "result": 19,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       1,
       7
      ],
      "result": 16,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       1
      ],
      "result": 19,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       1,
       8
      ],
      "result": 17,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       1
      ],
      "result": 19,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       1,
       9
      ],
      "result": 18,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       1
      ],
      "result": 19,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       1,
       10
      ],
      "result": 19,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       1
      ],
      "result": 19,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       1,
       11
      ],
      "result": 20,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       1
      ],
      "result": 19,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       1,
       12
      ],
      "result": 21,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       1
      ],
      "result": 19,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       1,
       13
      ],
      "result": 22,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       1
      ],
      "result": 19,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       1,
       14
      ],
      "result": 23,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       1
      ],
      "result": 19,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       1,
       15
      ],
      "result": 24,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       1
      ],
      "result": 19,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       1,
       16
      ],
      "result": 25,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       1
      ],
      "result": 19,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       1,
       17
      ],
      "result": 26,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       1
      ],
      "result": 19,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       1,
       18
      ],
      "result": 27,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       1
      ],
      "result": 19,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       1,
       19
      ],
      "result": 28,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       1
      ],
      "result": 19,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineCount",
      "args": [],
      "result": 3,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       2
      ],
      "result": 20,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       2,
       1
      ],
      "result": 28,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       2
      ],
      "result": 20,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       2,
       2
      ],
      "result": 28,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       2
      ],
      "result": 20,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       2,
       3
      ],
      "result": 28,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       2
      ],
      "result": 20,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       2,
       4
      ],
      "result": 28,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       2
      ],
      "result": 20,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       2,
       5
      ],
      "result": 28,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       2
      ],
      "result": 20,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       2,
       6
      ],
      "result": 29,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       2
      ],
      "result": 20,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       2,
       7
      ],
      "result": 30,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       2
      ],
      "result": 20,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       2,
       8
      ],
      "result": 31,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       2
      ],
      "result": 20,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       2,
       9
      ],
      "result": 32,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       2
      ],
      "result": 20,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       2,
       10
      ],
      "result": 33,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       2
      ],
      "result": 20,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       2,
       11
      ],
      "result": 34,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       2
      ],
      "result": 20,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       2,
       12
      ],
      "result": 35,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       2
      ],
      "result": 20,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       2,
       13
      ],
      "result": 36,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       2
      ],
      "result": 20,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       2,
       14
      ],
      "result": 37,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       2
      ],
      "result": 20,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       2,
       15
      ],
      "result": 38,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       2
      ],
      "result": 20,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       2,
       16
      ],
      "result": 39,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       2
      ],
      "result": 20,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       2,
       17
      ],
      "result": 40,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       2
      ],
      "result": 20,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       2,
       18
      ],
      "result": 41,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       2
      ],
      "result": 20,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       2,
       19
      ],
      "result": 42,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       2
      ],
      "result": 20,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getModelColumnOfViewPosition",
      "args": [
       2,
       20
      ],
      "result": 43,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineMaxColumn",
      "args": [
       [
        "fakeModel",
        4
       ],
       1,
       2
      ],
      "result": 20,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewLineCount",
      "args": [],
      "result": 3,
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       1
      ],
      "result": [
       "P",
       0,
       1
      ],
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       2
      ],
      "result": [
       "P",
       0,
       2
      ],
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       3
      ],
      "result": [
       "P",
       0,
       3
      ],
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       4
      ],
      "result": [
       "P",
       0,
       4
      ],
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       5
      ],
      "result": [
       "P",
       0,
       5
      ],
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       6
      ],
      "result": [
       "P",
       0,
       6
      ],
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       7
      ],
      "result": [
       "P",
       0,
       7
      ],
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       8
      ],
      "result": [
       "P",
       0,
       8
      ],
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       9
      ],
      "result": [
       "P",
       0,
       9
      ],
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       10
      ],
      "result": [
       "P",
       0,
       10
      ],
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       11
      ],
      "result": [
       "P",
       0,
       11
      ],
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       12
      ],
      "result": [
       "P",
       0,
       12
      ],
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       13
      ],
      "result": [
       "P",
       0,
       13
      ],
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       14
      ],
      "result": [
       "P",
       1,
       5
      ],
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       15
      ],
      "result": [
       "P",
       1,
       6
      ],
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       16
      ],
      "result": [
       "P",
       1,
       7
      ],
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       17
      ],
      "result": [
       "P",
       1,
       8
      ],
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       18
      ],
      "result": [
       "P",
       1,
       9
      ],
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       19
      ],
      "result": [
       "P",
       1,
       10
      ],
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       20
      ],
      "result": [
       "P",
       1,
       11
      ],
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       21
      ],
      "result": [
       "P",
       1,
       12
      ],
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       22
      ],
      "result": [
       "P",
       1,
       13
      ],
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       23
      ],
      "result": [
       "P",
       1,
       14
      ],
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       24
      ],
      "result": [
       "P",
       1,
       15
      ],
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       25
      ],
      "result": [
       "P",
       1,
       16
      ],
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       26
      ],
      "result": [
       "P",
       1,
       17
      ],
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       27
      ],
      "result": [
       "P",
       1,
       18
      ],
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       28
      ],
      "result": [
       "P",
       2,
       5
      ],
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       29
      ],
      "result": [
       "P",
       2,
       6
      ],
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       30
      ],
      "result": [
       "P",
       2,
       7
      ],
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       31
      ],
      "result": [
       "P",
       2,
       8
      ],
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       32
      ],
      "result": [
       "P",
       2,
       9
      ],
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       33
      ],
      "result": [
       "P",
       2,
       10
      ],
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       34
      ],
      "result": [
       "P",
       2,
       11
      ],
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       35
      ],
      "result": [
       "P",
       2,
       12
      ],
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       36
      ],
      "result": [
       "P",
       2,
       13
      ],
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       37
      ],
      "result": [
       "P",
       2,
       14
      ],
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       38
      ],
      "result": [
       "P",
       2,
       15
      ],
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       39
      ],
      "result": [
       "P",
       2,
       16
      ],
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       40
      ],
      "result": [
       "P",
       2,
       17
      ],
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       41
      ],
      "result": [
       "P",
       2,
       18
      ],
      "target": 3
     },
     {
      "owner": "projection",
      "method": "getViewPositionOfModelPosition",
      "args": [
       0,
       42
      ],
      "result": [
       "P",
       2,
       19
      ],
      "target": 3
     }
    ]
   }
  ],
  [
   "Editor ViewModel - SplitLinesCollection :: Invalid line numbers",
   {
    "setup": {
     "models": [
      {
       "id": 5,
       "text": "int main() {\n\tprintf(\"Hello world!\");\n}\nint main() {\n\tprintf(\"Hello world!\");\n}",
       "languageId": "plaintext"
      }
     ],
     "lines": [
      {
       "id": 6,
       "modelId": 5,
       "editorId": 1,
       "tabSize": 4,
       "wrappingStrategy": "simple",
       "wrappingColumn": -1,
       "wrappingIndent": 1,
       "wordBreak": "normal",
       "wrapOnEscapedLineFeeds": false,
       "useTwoCellFullwidthCharacters": false,
       "fontInfo": {
        "pixelRatio": 1,
        "fontFamily": "mockFont",
        "fontWeight": "normal",
        "fontSize": 14,
        "fontFeatureSettings": "\"liga\" off, \"calt\" off",
        "fontVariationSettings": "normal",
        "lineHeight": 19,
        "letterSpacing": 1.5,
        "isMonospace": true,
        "typicalHalfwidthCharacterWidth": 10,
        "typicalFullwidthCharacterWidth": 20,
        "canUseHalfwidthRightwardsArrow": true,
        "spaceWidth": 10,
        "middotWidth": 10,
        "wsmiddotWidth": 10,
        "maxDigitWidth": 10,
        "isTrusted": true
       },
       "breakBeforeChars": "([{‘“〈《「『【〔（［｛｢£¥＄￡￥+＋",
       "breakAfterChars": " \t})]?|/&.,;¢°′″‰℃、。｡､￠，．：；？！％・･ゝゞヽヾーァィゥェォッャュョヮヵヶぁぃぅぇぉっゃゅょゎゕゖㇰㇱㇲㇳㇴㇵㇶㇷㇸㇹㇺㇻㇼㇽㇾㇿ々〻ｧｨｩｪｫｬｭｮｯｰ”〉》」』】〕）］｝｣"
      }
     ],
     "fakeModels": [],
     "projections": [],
     "tokenization": null,
     "forceTokenization": null
    },
    "steps": [
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 6,
      "target": 6
     },
     {
      "owner": "lines",
      "method": "getViewLinesIndentGuides",
      "args": [
       -1,
       -1
      ],
      "result": [
       0
      ],
      "target": 6
     },
     {
      "owner": "lines",
      "method": "getViewLinesIndentGuides",
      "args": [
       0,
       0
      ],
      "result": [
       0
      ],
      "target": 6
     },
     {
      "owner": "lines",
      "method": "getViewLinesIndentGuides",
      "args": [
       1,
       1
      ],
      "result": [
       0
      ],
      "target": 6
     },
     {
      "owner": "lines",
      "method": "getViewLinesIndentGuides",
      "args": [
       2,
       2
      ],
      "result": [
       1
      ],
      "target": 6
     },
     {
      "owner": "lines",
      "method": "getViewLinesIndentGuides",
      "args": [
       3,
       3
      ],
      "result": [
       0
      ],
      "target": 6
     },
     {
      "owner": "lines",
      "method": "getViewLinesIndentGuides",
      "args": [
       4,
       4
      ],
      "result": [
       0
      ],
      "target": 6
     },
     {
      "owner": "lines",
      "method": "getViewLinesIndentGuides",
      "args": [
       5,
       5
      ],
      "result": [
       1
      ],
      "target": 6
     },
     {
      "owner": "lines",
      "method": "getViewLinesIndentGuides",
      "args": [
       6,
       6
      ],
      "result": [
       0
      ],
      "target": 6
     },
     {
      "owner": "lines",
      "method": "getViewLinesIndentGuides",
      "args": [
       7,
       7
      ],
      "result": [
       0
      ],
      "target": 6
     },
     {
      "owner": "lines",
      "method": "getViewLinesIndentGuides",
      "args": [
       0,
       7
      ],
      "result": [
       0,
       1,
       0,
       0,
       1,
       0
      ],
      "target": 6
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       -1
      ],
      "result": "int main() {",
      "target": 6
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       0
      ],
      "result": "int main() {",
      "target": 6
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       1
      ],
      "result": "int main() {",
      "target": 6
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       2
      ],
      "result": "\tprintf(\"Hello world!\");",
      "target": 6
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       3
      ],
      "result": "}",
      "target": 6
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       4
      ],
      "result": "int main() {",
      "target": 6
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       5
      ],
      "result": "\tprintf(\"Hello world!\");",
      "target": 6
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       6
      ],
      "result": "}",
      "target": 6
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       7
      ],
      "result": "}",
      "target": 6
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       -1
      ],
      "result": 1,
      "target": 6
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       0
      ],
      "result": 1,
      "target": 6
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 6
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       2
      ],
      "result": 1,
      "target": 6
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       3
      ],
      "result": 1,
      "target": 6
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       4
      ],
      "result": 1,
      "target": 6
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       5
      ],
      "result": 1,
      "target": 6
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       6
      ],
      "result": 1,
      "target": 6
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       7
      ],
      "result": 1,
      "target": 6
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       -1
      ],
      "result": 13,
      "target": 6
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       0
      ],
      "result": 13,
      "target": 6
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 6
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       2
      ],
      "result": 25,
      "target": 6
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       3
      ],
      "result": 2,
      "target": 6
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       4
      ],
      "result": 13,
      "target": 6
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       5
      ],
      "result": 25,
      "target": 6
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       6
      ],
      "result": 2,
      "target": 6
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       7
      ],
      "result": 2,
      "target": 6
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       -1,
       1
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 6
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       0,
       1
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 6
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       1,
       1
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 6
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       2,
       1
      ],
      "result": [
       "P",
       2,
       1
      ],
      "target": 6
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       3,
       1
      ],
      "result": [
       "P",
       3,
       1
      ],
      "target": 6
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       4,
       1
      ],
      "result": [
       "P",
       4,
       1
      ],
      "target": 6
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       5,
       1
      ],
      "result": [
       "P",
       5,
       1
      ],
      "target": 6
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       6,
       1
      ],
      "result": [
       "P",
       6,
       1
      ],
      "target": 6
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       7,
       1
      ],
      "result": [
       "P",
       6,
       1
      ],
      "target": 6
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       8,
       1
      ],
      "result": [
       "P",
       6,
       1
      ],
      "target": 6
     },
     {
      "owner": "lines",
      "method": "dispose",
      "args": [],
      "result": null,
      "target": 6
     },
     {
      "owner": "model",
      "method": "dispose",
      "args": [],
      "result": null
     }
    ]
   }
  ],
  [
   "Editor ViewModel - SplitLinesCollection :: issue #3662",
   {
    "setup": {
     "models": [
      {
       "id": 7,
       "text": "int main() {\n\tprintf(\"Hello world!\");\n}\nint main() {\n\tprintf(\"Hello world!\");\n}",
       "languageId": "plaintext"
      }
     ],
     "lines": [
      {
       "id": 8,
       "modelId": 7,
       "editorId": 1,
       "tabSize": 4,
       "wrappingStrategy": "simple",
       "wrappingColumn": -1,
       "wrappingIndent": 1,
       "wordBreak": "normal",
       "wrapOnEscapedLineFeeds": false,
       "useTwoCellFullwidthCharacters": false,
       "fontInfo": {
        "pixelRatio": 1,
        "fontFamily": "mockFont",
        "fontWeight": "normal",
        "fontSize": 14,
        "fontFeatureSettings": "\"liga\" off, \"calt\" off",
        "fontVariationSettings": "normal",
        "lineHeight": 19,
        "letterSpacing": 1.5,
        "isMonospace": true,
        "typicalHalfwidthCharacterWidth": 10,
        "typicalFullwidthCharacterWidth": 20,
        "canUseHalfwidthRightwardsArrow": true,
        "spaceWidth": 10,
        "middotWidth": 10,
        "wsmiddotWidth": 10,
        "maxDigitWidth": 10,
        "isTrusted": true
       },
       "breakBeforeChars": "([{‘“〈《「『【〔（［｛｢£¥＄￡￥+＋",
       "breakAfterChars": " \t})]?|/&.,;¢°′″‰℃、。｡､￠，．：；？！％・･ゝゞヽヾーァィゥェォッャュョヮヵヶぁぃぅぇぉっゃゅょゎゕゖㇰㇱㇲㇳㇴㇵㇶㇷㇸㇹㇺㇻㇼㇽㇾㇿ々〻ｧｨｩｪｫｬｭｮｯｰ”〉》」』】〕）］｝｣"
      }
     ],
     "fakeModels": [],
     "projections": [],
     "tokenization": null,
     "forceTokenization": null
    },
    "steps": [
     {
      "owner": "lines",
      "method": "setHiddenAreas",
      "args": [
       [
        [
         "R",
         1,
         1,
         3,
         1
        ],
        [
         "R",
         5,
         1,
         6,
         1
        ]
       ]
      ],
      "result": true,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "model",
      "method": "getLineCount",
      "args": [],
      "result": 6
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       0,
       0
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       0,
       1
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       0,
       2
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "model",
      "method": "getLineMinColumn",
      "args": [
       1
      ],
      "result": 1
     },
     {
      "owner": "model",
      "method": "getLineMaxColumn",
      "args": [
       1
      ],
      "result": 13
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       1,
       0
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       1,
       1
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       1,
       2
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       1,
       3
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       1,
       4
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       1,
       5
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       1,
       6
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       1,
       7
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       1,
       8
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       1,
       9
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       1,
       10
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       1,
       11
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       1,
       12
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       1,
       13
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       1,
       14
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "model",
      "method": "getLineMinColumn",
      "args": [
       2
      ],
      "result": 1
     },
     {
      "owner": "model",
      "method": "getLineMaxColumn",
      "args": [
       2
      ],
      "result": 25
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       2,
       0
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       2,
       1
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       2,
       2
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       2,
       3
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       2,
       4
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       2,
       5
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       2,
       6
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       2,
       7
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       2,
       8
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       2,
       9
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       2,
       10
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       2,
       11
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       2,
       12
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       2,
       13
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       2,
       14
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       2,
       15
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       2,
       16
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       2,
       17
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       2,
       18
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       2,
       19
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       2,
       20
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       2,
       21
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       2,
       22
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       2,
       23
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       2,
       24
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       2,
       25
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       2,
       26
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "model",
      "method": "getLineMinColumn",
      "args": [
       3
      ],
      "result": 1
     },
     {
      "owner": "model",
      "method": "getLineMaxColumn",
      "args": [
       3
      ],
      "result": 2
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       3,
       0
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       3,
       1
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       3,
       2
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       3,
       3
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "model",
      "method": "getLineMinColumn",
      "args": [
       4
      ],
      "result": 1
     },
     {
      "owner": "model",
      "method": "getLineMaxColumn",
      "args": [
       4
      ],
      "result": 13
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       4,
       0
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       4,
       1
      ],
      "result": [
       "P",
       1,
       1
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       4,
       2
      ],
      "result": [
       "P",
       1,
       2
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       4,
       3
      ],
      "result": [
       "P",
       1,
       3
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       4,
       4
      ],
      "result": [
       "P",
       1,
       4
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       4,
       5
      ],
      "result": [
       "P",
       1,
       5
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       4,
       6
      ],
      "result": [
       "P",
       1,
       6
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       4,
       7
      ],
      "result": [
       "P",
       1,
       7
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       4,
       8
      ],
      "result": [
       "P",
       1,
       8
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       4,
       9
      ],
      "result": [
       "P",
       1,
       9
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       4,
       10
      ],
      "result": [
       "P",
       1,
       10
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       4,
       11
      ],
      "result": [
       "P",
       1,
       11
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       4,
       12
      ],
      "result": [
       "P",
       1,
       12
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       4,
       13
      ],
      "result": [
       "P",
       1,
       13
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       4,
       14
      ],
      "result": [
       "P",
       1,
       13
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "model",
      "method": "getLineMinColumn",
      "args": [
       5
      ],
      "result": 1
     },
     {
      "owner": "model",
      "method": "getLineMaxColumn",
      "args": [
       5
      ],
      "result": 25
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       5,
       0
      ],
      "result": [
       "P",
       1,
       13
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       5,
       1
      ],
      "result": [
       "P",
       1,
       13
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       5,
       2
      ],
      "result": [
       "P",
       1,
       13
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       5,
       3
      ],
      "result": [
       "P",
       1,
       13
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       5,
       4
      ],
      "result": [
       "P",
       1,
       13
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       5,
       5
      ],
      "result": [
       "P",
       1,
       13
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       5,
       6
      ],
      "result": [
       "P",
       1,
       13
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       5,
       7
      ],
      "result": [
       "P",
       1,
       13
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       5,
       8
      ],
      "result": [
       "P",
       1,
       13
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       5,
       9
      ],
      "result": [
       "P",
       1,
       13
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       5,
       10
      ],
      "result": [
       "P",
       1,
       13
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       5,
       11
      ],
      "result": [
       "P",
       1,
       13
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       5,
       12
      ],
      "result": [
       "P",
       1,
       13
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       5,
       13
      ],
      "result": [
       "P",
       1,
       13
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       5,
       14
      ],
      "result": [
       "P",
       1,
       13
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       5,
       15
      ],
      "result": [
       "P",
       1,
       13
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       5,
       16
      ],
      "result": [
       "P",
       1,
       13
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       5,
       17
      ],
      "result": [
       "P",
       1,
       13
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       5,
       18
      ],
      "result": [
       "P",
       1,
       13
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       5,
       19
      ],
      "result": [
       "P",
       1,
       13
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       5,
       20
      ],
      "result": [
       "P",
       1,
       13
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       5,
       21
      ],
      "result": [
       "P",
       1,
       13
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       5,
       22
      ],
      "result": [
       "P",
       1,
       13
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       5,
       23
      ],
      "result": [
       "P",
       1,
       13
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       5,
       24
      ],
      "result": [
       "P",
       1,
       13
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       5,
       25
      ],
      "result": [
       "P",
       1,
       13
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       5,
       26
      ],
      "result": [
       "P",
       1,
       13
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "model",
      "method": "getLineMinColumn",
      "args": [
       6
      ],
      "result": 1
     },
     {
      "owner": "model",
      "method": "getLineMaxColumn",
      "args": [
       6
      ],
      "result": 2
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       6,
       0
      ],
      "result": [
       "P",
       1,
       13
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       6,
       1
      ],
      "result": [
       "P",
       1,
       13
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       6,
       2
      ],
      "result": [
       "P",
       1,
       13
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       6,
       3
      ],
      "result": [
       "P",
       1,
       13
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       7,
       0
      ],
      "result": [
       "P",
       1,
       13
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       7,
       1
      ],
      "result": [
       "P",
       1,
       13
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertModelPositionToViewPosition",
      "args": [
       7,
       2
      ],
      "result": [
       "P",
       1,
       13
      ],
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       0
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       0
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       0,
       0
      ],
      "result": [
       "P",
       4,
       1
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        1
       ]
      ],
      "result": [
       "P",
       4,
       1
      ]
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       0,
       1
      ],
      "result": [
       "P",
       4,
       1
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        1
       ]
      ],
      "result": [
       "P",
       4,
       1
      ]
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       0,
       2
      ],
      "result": [
       "P",
       4,
       2
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        2
       ]
      ],
      "result": [
       "P",
       4,
       2
      ]
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       0,
       3
      ],
      "result": [
       "P",
       4,
       3
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        3
       ]
      ],
      "result": [
       "P",
       4,
       3
      ]
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       0,
       4
      ],
      "result": [
       "P",
       4,
       4
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        4
       ]
      ],
      "result": [
       "P",
       4,
       4
      ]
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       0,
       5
      ],
      "result": [
       "P",
       4,
       5
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        5
       ]
      ],
      "result": [
       "P",
       4,
       5
      ]
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       0,
       6
      ],
      "result": [
       "P",
       4,
       6
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        6
       ]
      ],
      "result": [
       "P",
       4,
       6
      ]
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       0,
       7
      ],
      "result": [
       "P",
       4,
       7
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        7
       ]
      ],
      "result": [
       "P",
       4,
       7
      ]
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       0,
       8
      ],
      "result": [
       "P",
       4,
       8
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        8
       ]
      ],
      "result": [
       "P",
       4,
       8
      ]
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       0,
       9
      ],
      "result": [
       "P",
       4,
       9
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        9
       ]
      ],
      "result": [
       "P",
       4,
       9
      ]
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       0,
       10
      ],
      "result": [
       "P",
       4,
       10
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        10
       ]
      ],
      "result": [
       "P",
       4,
       10
      ]
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       0,
       11
      ],
      "result": [
       "P",
       4,
       11
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        11
       ]
      ],
      "result": [
       "P",
       4,
       11
      ]
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       0,
       12
      ],
      "result": [
       "P",
       4,
       12
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        12
       ]
      ],
      "result": [
       "P",
       4,
       12
      ]
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       0,
       13
      ],
      "result": [
       "P",
       4,
       13
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        13
       ]
      ],
      "result": [
       "P",
       4,
       13
      ]
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       0,
       14
      ],
      "result": [
       "P",
       4,
       13
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        13
       ]
      ],
      "result": [
       "P",
       4,
       13
      ]
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       1
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       1,
       0
      ],
      "result": [
       "P",
       4,
       1
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        1
       ]
      ],
      "result": [
       "P",
       4,
       1
      ]
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       1,
       1
      ],
      "result": [
       "P",
       4,
       1
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        1
       ]
      ],
      "result": [
       "P",
       4,
       1
      ]
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       1,
       2
      ],
      "result": [
       "P",
       4,
       2
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        2
       ]
      ],
      "result": [
       "P",
       4,
       2
      ]
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       1,
       3
      ],
      "result": [
       "P",
       4,
       3
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        3
       ]
      ],
      "result": [
       "P",
       4,
       3
      ]
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       1,
       4
      ],
      "result": [
       "P",
       4,
       4
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        4
       ]
      ],
      "result": [
       "P",
       4,
       4
      ]
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       1,
       5
      ],
      "result": [
       "P",
       4,
       5
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        5
       ]
      ],
      "result": [
       "P",
       4,
       5
      ]
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       1,
       6
      ],
      "result": [
       "P",
       4,
       6
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        6
       ]
      ],
      "result": [
       "P",
       4,
       6
      ]
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       1,
       7
      ],
      "result": [
       "P",
       4,
       7
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        7
       ]
      ],
      "result": [
       "P",
       4,
       7
      ]
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       1,
       8
      ],
      "result": [
       "P",
       4,
       8
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        8
       ]
      ],
      "result": [
       "P",
       4,
       8
      ]
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       1,
       9
      ],
      "result": [
       "P",
       4,
       9
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        9
       ]
      ],
      "result": [
       "P",
       4,
       9
      ]
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       1,
       10
      ],
      "result": [
       "P",
       4,
       10
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        10
       ]
      ],
      "result": [
       "P",
       4,
       10
      ]
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       1,
       11
      ],
      "result": [
       "P",
       4,
       11
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        11
       ]
      ],
      "result": [
       "P",
       4,
       11
      ]
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       1,
       12
      ],
      "result": [
       "P",
       4,
       12
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        12
       ]
      ],
      "result": [
       "P",
       4,
       12
      ]
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       1,
       13
      ],
      "result": [
       "P",
       4,
       13
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        13
       ]
      ],
      "result": [
       "P",
       4,
       13
      ]
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       1,
       14
      ],
      "result": [
       "P",
       4,
       13
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        13
       ]
      ],
      "result": [
       "P",
       4,
       13
      ]
     },
     {
      "owner": "lines",
      "method": "getViewLineMinColumn",
      "args": [
       2
      ],
      "result": 1,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       2
      ],
      "result": 13,
      "target": 8
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       2,
       0
      ],
      "result": [
       "P",
       4,
       1
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        1
       ]
      ],
      "result": [
       "P",
       4,
       1
      ]
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       2,
       1
      ],
      "result": [
       "P",
       4,
       1
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        1
       ]
      ],
      "result": [
       "P",
       4,
       1
      ]
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       2,
       2
      ],
      "result": [
       "P",
       4,
       2
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        2
       ]
      ],
      "result": [
       "P",
       4,
       2
      ]
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       2,
       3
      ],
      "result": [
       "P",
       4,
       3
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        3
       ]
      ],
      "result": [
       "P",
       4,
       3
      ]
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       2,
       4
      ],
      "result": [
       "P",
       4,
       4
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        4
       ]
      ],
      "result": [
       "P",
       4,
       4
      ]
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       2,
       5
      ],
      "result": [
       "P",
       4,
       5
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        5
       ]
      ],
      "result": [
       "P",
       4,
       5
      ]
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       2,
       6
      ],
      "result": [
       "P",
       4,
       6
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        6
       ]
      ],
      "result": [
       "P",
       4,
       6
      ]
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       2,
       7
      ],
      "result": [
       "P",
       4,
       7
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        7
       ]
      ],
      "result": [
       "P",
       4,
       7
      ]
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       2,
       8
      ],
      "result": [
       "P",
       4,
       8
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        8
       ]
      ],
      "result": [
       "P",
       4,
       8
      ]
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       2,
       9
      ],
      "result": [
       "P",
       4,
       9
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        9
       ]
      ],
      "result": [
       "P",
       4,
       9
      ]
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       2,
       10
      ],
      "result": [
       "P",
       4,
       10
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        10
       ]
      ],
      "result": [
       "P",
       4,
       10
      ]
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       2,
       11
      ],
      "result": [
       "P",
       4,
       11
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        11
       ]
      ],
      "result": [
       "P",
       4,
       11
      ]
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       2,
       12
      ],
      "result": [
       "P",
       4,
       12
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        12
       ]
      ],
      "result": [
       "P",
       4,
       12
      ]
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       2,
       13
      ],
      "result": [
       "P",
       4,
       13
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        13
       ]
      ],
      "result": [
       "P",
       4,
       13
      ]
     },
     {
      "owner": "lines",
      "method": "convertViewPositionToModelPosition",
      "args": [
       2,
       14
      ],
      "result": [
       "P",
       4,
       13
      ],
      "target": 8
     },
     {
      "owner": "model",
      "method": "validatePosition",
      "args": [
       [
        "P",
        4,
        13
       ]
      ],
      "result": [
       "P",
       4,
       13
      ]
     },
     {
      "owner": "lines",
      "method": "dispose",
      "args": [],
      "result": null,
      "target": 8
     },
     {
      "owner": "model",
      "method": "dispose",
      "args": [],
      "result": null
     }
    ]
   }
  ],
  [
   "SplitLinesCollection :: getViewLinesData - no wrapping",
   {
    "setup": {
     "models": [
      {
       "id": 9,
       "text": "class Nice {\n\tfunction hi() {\n\t\tconsole.log(\"Hello world\");\n\t}\n\tfunction hello() {\n\t\tconsole.log(\"Hello world, this is a somewhat longer line\");\n\t}\n}",
       "languageId": "modelModeTest1"
      }
     ],
     "lines": [
      {
       "id": 10,
       "modelId": 9,
       "editorId": 1,
       "tabSize": 4,
       "wrappingStrategy": "simple",
       "wrappingColumn": -1,
       "wrappingIndent": 2,
       "wordBreak": "normal",
       "wrapOnEscapedLineFeeds": false,
       "useTwoCellFullwidthCharacters": false,
       "fontInfo": {
        "pixelRatio": 1,
        "fontFamily": "mockFont",
        "fontWeight": "normal",
        "fontSize": 14,
        "fontFeatureSettings": "\"liga\" off, \"calt\" off",
        "fontVariationSettings": "normal",
        "lineHeight": 19,
        "letterSpacing": 1.5,
        "isMonospace": true,
        "typicalHalfwidthCharacterWidth": 10,
        "typicalFullwidthCharacterWidth": 20,
        "canUseHalfwidthRightwardsArrow": true,
        "spaceWidth": 10,
        "middotWidth": 10,
        "wsmiddotWidth": 10,
        "maxDigitWidth": 10,
        "isTrusted": true
       },
       "breakBeforeChars": "([{‘“〈《「『【〔（［｛｢£¥＄￡￥+＋",
       "breakAfterChars": " \t})]?|/&.,;¢°′″‰℃、。｡､￠，．：；？！％・･ゝゞヽヾーァィゥェォッャュョヮヵヶぁぃぅぇぉっゃゅょゎゕゖㇰㇱㇲㇳㇴㇵㇶㇷㇸㇹㇺㇻㇼㇽㇾㇿ々〻ｧｨｩｪｫｬｭｮｯｰ”〉》」』】〕）］｝｣"
      }
     ],
     "fakeModels": [],
     "projections": [],
     "tokenization": {
      "languageId": "modelModeTest1",
      "calls": [
       {
        "line": "class Nice {",
        "hasEOL": true,
        "tokens": [
         0,
         32768,
         5,
         65536,
         6,
         98304,
         10,
         131072
        ]
       },
       {
        "line": "\tfunction hi() {",
        "hasEOL": true,
        "tokens": [
         0,
         163840,
         1,
         196608,
         9,
         229376,
         10,
         262144,
         12,
         294912
        ]
       },
       {
        "line": "\t\tconsole.log(\"Hello world\");",
        "hasEOL": true,
        "tokens": [
         0,
         327680,
         2,
         360448,
         9,
         393216,
         10,
         425984,
         13,
         458752,
         14,
         491520,
         27,
         524288
        ]
       },
       {
        "line": "\t}",
        "hasEOL": true,
        "tokens": [
         0,
         557056
        ]
       },
       {
        "line": "\tfunction hello() {",
        "hasEOL": true,
        "tokens": [
         0,
         589824,
         1,
         622592,
         9,
         655360,
         10,
         688128,
         15,
         720896
        ]
       },
       {
        "line": "\t\tconsole.log(\"Hello world, this is a somewhat longer line\");",
        "hasEOL": true,
        "tokens": [
         0,
         753664,
         2,
         786432,
         9,
         819200,
         10,
         851968,
         13,
         884736,
         14,
         917504,
         59,
         950272
        ]
       },
       {
        "line": "\t}",
        "hasEOL": true,
        "tokens": [
         0,
         983040
        ]
       },
       {
        "line": "}",
        "hasEOL": true,
        "tokens": [
         0,
         1015808
        ]
       }
      ]
     },
     "forceTokenization": 8
    },
    "steps": [
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 8,
      "target": 10
     },
     {
      "owner": "lines",
      "method": "modelPositionIsVisible",
      "args": [
       1,
       1
      ],
      "result": true,
      "target": 10
     },
     {
      "owner": "lines",
      "method": "modelPositionIsVisible",
      "args": [
       2,
       1
      ],
      "result": true,
      "target": 10
     },
     {
      "owner": "lines",
      "method": "modelPositionIsVisible",
      "args": [
       3,
       1
      ],
      "result": true,
      "target": 10
     },
     {
      "owner": "lines",
      "method": "modelPositionIsVisible",
      "args": [
       4,
       1
      ],
      "result": true,
      "target": 10
     },
     {
      "owner": "lines",
      "method": "modelPositionIsVisible",
      "args": [
       5,
       1
      ],
      "result": true,
      "target": 10
     },
     {
      "owner": "lines",
      "method": "modelPositionIsVisible",
      "args": [
       6,
       1
      ],
      "result": true,
      "target": 10
     },
     {
      "owner": "lines",
      "method": "modelPositionIsVisible",
      "args": [
       7,
       1
      ],
      "result": true,
      "target": 10
     },
     {
      "owner": "lines",
      "method": "modelPositionIsVisible",
      "args": [
       8,
       1
      ],
      "result": true,
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       1
      ],
      "result": {
       "content": "class Nice {",
       "continuesWithWrappedLine": false,
       "minColumn": 1,
       "maxColumn": 13,
       "startVisibleColumn": 0,
       "tokens": [
        [
         5,
         1
        ],
        [
         6,
         2
        ],
        [
         10,
         3
        ],
        [
         12,
         4
        ]
       ],
       "inlineDecorations": null
      },
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       1
      ],
      "result": "class Nice {",
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       2
      ],
      "result": {
       "content": "\tfunction hi() {",
       "continuesWithWrappedLine": false,
       "minColumn": 1,
       "maxColumn": 17,
       "startVisibleColumn": 0,
       "tokens": [
        [
         1,
         5
        ],
        [
         9,
         6
        ],
        [
         10,
         7
        ],
        [
         12,
         8
        ],
        [
         16,
         9
        ]
       ],
       "inlineDecorations": null
      },
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       2
      ],
      "result": "\tfunction hi() {",
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       3
      ],
      "result": {
       "content": "\t\tconsole.log(\"Hello world\");",
       "continuesWithWrappedLine": false,
       "minColumn": 1,
       "maxColumn": 30,
       "startVisibleColumn": 0,
       "tokens": [
        [
         2,
         10
        ],
        [
         9,
         11
        ],
        [
         10,
         12
        ],
        [
         13,
         13
        ],
        [
         14,
         14
        ],
        [
         27,
         15
        ],
        [
         29,
         16
        ]
       ],
       "inlineDecorations": null
      },
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       3
      ],
      "result": "\t\tconsole.log(\"Hello world\");",
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       4
      ],
      "result": {
       "content": "\t}",
       "continuesWithWrappedLine": false,
       "minColumn": 1,
       "maxColumn": 3,
       "startVisibleColumn": 0,
       "tokens": [
        [
         2,
         17
        ]
       ],
       "inlineDecorations": null
      },
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       4
      ],
      "result": "\t}",
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       5
      ],
      "result": {
       "content": "\tfunction hello() {",
       "continuesWithWrappedLine": false,
       "minColumn": 1,
       "maxColumn": 20,
       "startVisibleColumn": 0,
       "tokens": [
        [
         1,
         18
        ],
        [
         9,
         19
        ],
        [
         10,
         20
        ],
        [
         15,
         21
        ],
        [
         19,
         22
        ]
       ],
       "inlineDecorations": null
      },
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       5
      ],
      "result": "\tfunction hello() {",
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       6
      ],
      "result": {
       "content": "\t\tconsole.log(\"Hello world, this is a somewhat longer line\");",
       "continuesWithWrappedLine": false,
       "minColumn": 1,
       "maxColumn": 62,
       "startVisibleColumn": 0,
       "tokens": [
        [
         2,
         23
        ],
        [
         9,
         24
        ],
        [
         10,
         25
        ],
        [
         13,
         26
        ],
        [
         14,
         27
        ],
        [
         59,
         28
        ],
        [
         61,
         29
        ]
       ],
       "inlineDecorations": null
      },
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       6
      ],
      "result": "\t\tconsole.log(\"Hello world, this is a somewhat longer line\");",
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       7
      ],
      "result": {
       "content": "\t}",
       "continuesWithWrappedLine": false,
       "minColumn": 1,
       "maxColumn": 3,
       "startVisibleColumn": 0,
       "tokens": [
        [
         2,
         30
        ]
       ],
       "inlineDecorations": null
      },
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       7
      ],
      "result": "\t}",
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       8
      ],
      "result": {
       "content": "}",
       "continuesWithWrappedLine": false,
       "minColumn": 1,
       "maxColumn": 2,
       "startVisibleColumn": 0,
       "tokens": [
        [
         1,
         31
        ]
       ],
       "inlineDecorations": null
      },
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       8
      ],
      "result": "}",
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       1,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "class Nice {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 13,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          10,
          3
         ],
         [
          12,
          4
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       2,
       [
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "class Nice {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 13,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          10,
          3
         ],
         [
          12,
          4
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       3,
       [
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "class Nice {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 13,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          10,
          3
         ],
         [
          12,
          4
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 30,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          27,
          15
         ],
         [
          29,
          16
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       4,
       [
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "class Nice {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 13,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          10,
          3
         ],
         [
          12,
          4
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 30,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          27,
          15
         ],
         [
          29,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       5,
       [
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "class Nice {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 13,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          10,
          3
         ],
         [
          12,
          4
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 30,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          27,
          15
         ],
         [
          29,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       6,
       [
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "class Nice {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 13,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          10,
          3
         ],
         [
          12,
          4
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 30,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          27,
          15
         ],
         [
          29,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello world, this is a somewhat longer line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 62,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          59,
          28
         ],
         [
          61,
          29
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       7,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "class Nice {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 13,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          10,
          3
         ],
         [
          12,
          4
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 30,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          27,
          15
         ],
         [
          29,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello world, this is a somewhat longer line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 62,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          59,
          28
         ],
         [
          61,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       8,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "class Nice {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 13,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          10,
          3
         ],
         [
          12,
          4
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 30,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          27,
          15
         ],
         [
          29,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello world, this is a somewhat longer line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 62,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          59,
          28
         ],
         [
          61,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 2,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          31
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       2,
       2,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       2,
       3,
       [
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 30,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          27,
          15
         ],
         [
          29,
          16
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       2,
       4,
       [
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 30,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          27,
          15
         ],
         [
          29,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       2,
       5,
       [
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 30,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          27,
          15
         ],
         [
          29,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       2,
       6,
       [
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 30,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          27,
          15
         ],
         [
          29,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello world, this is a somewhat longer line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 62,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          59,
          28
         ],
         [
          61,
          29
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       2,
       7,
       [
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 30,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          27,
          15
         ],
         [
          29,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello world, this is a somewhat longer line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 62,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          59,
          28
         ],
         [
          61,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       2,
       8,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 30,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          27,
          15
         ],
         [
          29,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello world, this is a somewhat longer line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 62,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          59,
          28
         ],
         [
          61,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 2,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          31
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       3,
       3,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 30,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          27,
          15
         ],
         [
          29,
          16
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       3,
       4,
       [
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 30,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          27,
          15
         ],
         [
          29,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       3,
       5,
       [
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 30,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          27,
          15
         ],
         [
          29,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       3,
       6,
       [
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 30,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          27,
          15
         ],
         [
          29,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello world, this is a somewhat longer line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 62,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          59,
          28
         ],
         [
          61,
          29
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       3,
       7,
       [
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 30,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          27,
          15
         ],
         [
          29,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello world, this is a somewhat longer line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 62,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          59,
          28
         ],
         [
          61,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       3,
       8,
       [
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 30,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          27,
          15
         ],
         [
          29,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello world, this is a somewhat longer line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 62,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          59,
          28
         ],
         [
          61,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 2,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          31
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       4,
       4,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       4,
       5,
       [
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       4,
       6,
       [
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello world, this is a somewhat longer line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 62,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          59,
          28
         ],
         [
          61,
          29
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       4,
       7,
       [
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello world, this is a somewhat longer line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 62,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          59,
          28
         ],
         [
          61,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       4,
       8,
       [
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello world, this is a somewhat longer line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 62,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          59,
          28
         ],
         [
          61,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 2,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          31
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       5,
       5,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       5,
       6,
       [
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello world, this is a somewhat longer line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 62,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          59,
          28
         ],
         [
          61,
          29
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       5,
       7,
       [
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello world, this is a somewhat longer line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 62,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          59,
          28
         ],
         [
          61,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       5,
       8,
       [
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello world, this is a somewhat longer line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 62,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          59,
          28
         ],
         [
          61,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 2,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          31
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       6,
       6,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello world, this is a somewhat longer line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 62,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          59,
          28
         ],
         [
          61,
          29
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       6,
       7,
       [
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello world, this is a somewhat longer line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 62,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          59,
          28
         ],
         [
          61,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       6,
       8,
       [
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello world, this is a somewhat longer line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 62,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          59,
          28
         ],
         [
          61,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 2,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          31
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       7,
       7,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       7,
       8,
       [
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 2,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          31
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       8,
       8,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 2,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          31
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "setHiddenAreas",
      "args": [
       [
        [
         "R",
         2,
         1,
         4,
         1
        ]
       ]
      ],
      "result": true,
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 5,
      "target": 10
     },
     {
      "owner": "lines",
      "method": "modelPositionIsVisible",
      "args": [
       1,
       1
      ],
      "result": true,
      "target": 10
     },
     {
      "owner": "lines",
      "method": "modelPositionIsVisible",
      "args": [
       2,
       1
      ],
      "result": false,
      "target": 10
     },
     {
      "owner": "lines",
      "method": "modelPositionIsVisible",
      "args": [
       3,
       1
      ],
      "result": false,
      "target": 10
     },
     {
      "owner": "lines",
      "method": "modelPositionIsVisible",
      "args": [
       4,
       1
      ],
      "result": false,
      "target": 10
     },
     {
      "owner": "lines",
      "method": "modelPositionIsVisible",
      "args": [
       5,
       1
      ],
      "result": true,
      "target": 10
     },
     {
      "owner": "lines",
      "method": "modelPositionIsVisible",
      "args": [
       6,
       1
      ],
      "result": true,
      "target": 10
     },
     {
      "owner": "lines",
      "method": "modelPositionIsVisible",
      "args": [
       7,
       1
      ],
      "result": true,
      "target": 10
     },
     {
      "owner": "lines",
      "method": "modelPositionIsVisible",
      "args": [
       8,
       1
      ],
      "result": true,
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       1
      ],
      "result": {
       "content": "class Nice {",
       "continuesWithWrappedLine": false,
       "minColumn": 1,
       "maxColumn": 13,
       "startVisibleColumn": 0,
       "tokens": [
        [
         5,
         1
        ],
        [
         6,
         2
        ],
        [
         10,
         3
        ],
        [
         12,
         4
        ]
       ],
       "inlineDecorations": null
      },
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       1
      ],
      "result": "class Nice {",
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       2
      ],
      "result": {
       "content": "\tfunction hello() {",
       "continuesWithWrappedLine": false,
       "minColumn": 1,
       "maxColumn": 20,
       "startVisibleColumn": 0,
       "tokens": [
        [
         1,
         18
        ],
        [
         9,
         19
        ],
        [
         10,
         20
        ],
        [
         15,
         21
        ],
        [
         19,
         22
        ]
       ],
       "inlineDecorations": null
      },
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       2
      ],
      "result": "\tfunction hello() {",
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       3
      ],
      "result": {
       "content": "\t\tconsole.log(\"Hello world, this is a somewhat longer line\");",
       "continuesWithWrappedLine": false,
       "minColumn": 1,
       "maxColumn": 62,
       "startVisibleColumn": 0,
       "tokens": [
        [
         2,
         23
        ],
        [
         9,
         24
        ],
        [
         10,
         25
        ],
        [
         13,
         26
        ],
        [
         14,
         27
        ],
        [
         59,
         28
        ],
        [
         61,
         29
        ]
       ],
       "inlineDecorations": null
      },
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       3
      ],
      "result": "\t\tconsole.log(\"Hello world, this is a somewhat longer line\");",
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       4
      ],
      "result": {
       "content": "\t}",
       "continuesWithWrappedLine": false,
       "minColumn": 1,
       "maxColumn": 3,
       "startVisibleColumn": 0,
       "tokens": [
        [
         2,
         30
        ]
       ],
       "inlineDecorations": null
      },
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       4
      ],
      "result": "\t}",
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       5
      ],
      "result": {
       "content": "}",
       "continuesWithWrappedLine": false,
       "minColumn": 1,
       "maxColumn": 2,
       "startVisibleColumn": 0,
       "tokens": [
        [
         1,
         31
        ]
       ],
       "inlineDecorations": null
      },
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       5
      ],
      "result": "}",
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       1,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "class Nice {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 13,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          10,
          3
         ],
         [
          12,
          4
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       2,
       [
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "class Nice {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 13,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          10,
          3
         ],
         [
          12,
          4
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       3,
       [
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "class Nice {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 13,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          10,
          3
         ],
         [
          12,
          4
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello world, this is a somewhat longer line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 62,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          59,
          28
         ],
         [
          61,
          29
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       4,
       [
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "class Nice {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 13,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          10,
          3
         ],
         [
          12,
          4
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello world, this is a somewhat longer line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 62,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          59,
          28
         ],
         [
          61,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       5,
       [
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "class Nice {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 13,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          10,
          3
         ],
         [
          12,
          4
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello world, this is a somewhat longer line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 62,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          59,
          28
         ],
         [
          61,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 2,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          31
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       2,
       2,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       2,
       3,
       [
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello world, this is a somewhat longer line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 62,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          59,
          28
         ],
         [
          61,
          29
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       2,
       4,
       [
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello world, this is a somewhat longer line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 62,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          59,
          28
         ],
         [
          61,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       2,
       5,
       [
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello world, this is a somewhat longer line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 62,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          59,
          28
         ],
         [
          61,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 2,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          31
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       3,
       3,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello world, this is a somewhat longer line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 62,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          59,
          28
         ],
         [
          61,
          29
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       3,
       4,
       [
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello world, this is a somewhat longer line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 62,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          59,
          28
         ],
         [
          61,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       3,
       5,
       [
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello world, this is a somewhat longer line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 62,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          59,
          28
         ],
         [
          61,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 2,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          31
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       4,
       4,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       4,
       5,
       [
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 2,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          31
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       5,
       5,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 2,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          31
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 10
     }
    ]
   }
  ],
  [
   "SplitLinesCollection :: getViewLinesData - with wrapping",
   {
    "setup": {
     "models": [
      {
       "id": 11,
       "text": "class Nice {\n\tfunction hi() {\n\t\tconsole.log(\"Hello world\");\n\t}\n\tfunction hello() {\n\t\tconsole.log(\"Hello world, this is a somewhat longer line\");\n\t}\n}",
       "languageId": "modelModeTest1"
      }
     ],
     "lines": [
      {
       "id": 12,
       "modelId": 11,
       "editorId": 1,
       "tabSize": 4,
       "wrappingStrategy": "simple",
       "wrappingColumn": 30,
       "wrappingIndent": 2,
       "wordBreak": "normal",
       "wrapOnEscapedLineFeeds": false,
       "useTwoCellFullwidthCharacters": false,
       "fontInfo": {
        "pixelRatio": 1,
        "fontFamily": "mockFont",
        "fontWeight": "normal",
        "fontSize": 14,
        "fontFeatureSettings": "\"liga\" off, \"calt\" off",
        "fontVariationSettings": "normal",
        "lineHeight": 19,
        "letterSpacing": 1.5,
        "isMonospace": true,
        "typicalHalfwidthCharacterWidth": 10,
        "typicalFullwidthCharacterWidth": 20,
        "canUseHalfwidthRightwardsArrow": true,
        "spaceWidth": 10,
        "middotWidth": 10,
        "wsmiddotWidth": 10,
        "maxDigitWidth": 10,
        "isTrusted": true
       },
       "breakBeforeChars": "([{‘“〈《「『【〔（［｛｢£¥＄￡￥+＋",
       "breakAfterChars": " \t})]?|/&.,;¢°′″‰℃、。｡､￠，．：；？！％・･ゝゞヽヾーァィゥェォッャュョヮヵヶぁぃぅぇぉっゃゅょゎゕゖㇰㇱㇲㇳㇴㇵㇶㇷㇸㇹㇺㇻㇼㇽㇾㇿ々〻ｧｨｩｪｫｬｭｮｯｰ”〉》」』】〕）］｝｣"
      }
     ],
     "fakeModels": [],
     "projections": [],
     "tokenization": {
      "languageId": "modelModeTest1",
      "calls": [
       {
        "line": "class Nice {",
        "hasEOL": true,
        "tokens": [
         0,
         32768,
         5,
         65536,
         6,
         98304,
         10,
         131072
        ]
       },
       {
        "line": "\tfunction hi() {",
        "hasEOL": true,
        "tokens": [
         0,
         163840,
         1,
         196608,
         9,
         229376,
         10,
         262144,
         12,
         294912
        ]
       },
       {
        "line": "\t\tconsole.log(\"Hello world\");",
        "hasEOL": true,
        "tokens": [
         0,
         327680,
         2,
         360448,
         9,
         393216,
         10,
         425984,
         13,
         458752,
         14,
         491520,
         27,
         524288
        ]
       },
       {
        "line": "\t}",
        "hasEOL": true,
        "tokens": [
         0,
         557056
        ]
       },
       {
        "line": "\tfunction hello() {",
        "hasEOL": true,
        "tokens": [
         0,
         589824,
         1,
         622592,
         9,
         655360,
         10,
         688128,
         15,
         720896
        ]
       },
       {
        "line": "\t\tconsole.log(\"Hello world, this is a somewhat longer line\");",
        "hasEOL": true,
        "tokens": [
         0,
         753664,
         2,
         786432,
         9,
         819200,
         10,
         851968,
         13,
         884736,
         14,
         917504,
         59,
         950272
        ]
       },
       {
        "line": "\t}",
        "hasEOL": true,
        "tokens": [
         0,
         983040
        ]
       },
       {
        "line": "}",
        "hasEOL": true,
        "tokens": [
         0,
         1015808
        ]
       }
      ]
     },
     "forceTokenization": 8
    },
    "steps": [
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 12,
      "target": 12
     },
     {
      "owner": "lines",
      "method": "modelPositionIsVisible",
      "args": [
       1,
       1
      ],
      "result": true,
      "target": 12
     },
     {
      "owner": "lines",
      "method": "modelPositionIsVisible",
      "args": [
       2,
       1
      ],
      "result": true,
      "target": 12
     },
     {
      "owner": "lines",
      "method": "modelPositionIsVisible",
      "args": [
       3,
       1
      ],
      "result": true,
      "target": 12
     },
     {
      "owner": "lines",
      "method": "modelPositionIsVisible",
      "args": [
       4,
       1
      ],
      "result": true,
      "target": 12
     },
     {
      "owner": "lines",
      "method": "modelPositionIsVisible",
      "args": [
       5,
       1
      ],
      "result": true,
      "target": 12
     },
     {
      "owner": "lines",
      "method": "modelPositionIsVisible",
      "args": [
       6,
       1
      ],
      "result": true,
      "target": 12
     },
     {
      "owner": "lines",
      "method": "modelPositionIsVisible",
      "args": [
       7,
       1
      ],
      "result": true,
      "target": 12
     },
     {
      "owner": "lines",
      "method": "modelPositionIsVisible",
      "args": [
       8,
       1
      ],
      "result": true,
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       1
      ],
      "result": {
       "content": "class Nice {",
       "continuesWithWrappedLine": false,
       "minColumn": 1,
       "maxColumn": 13,
       "startVisibleColumn": 0,
       "tokens": [
        [
         5,
         1
        ],
        [
         6,
         2
        ],
        [
         10,
         3
        ],
        [
         12,
         4
        ]
       ],
       "inlineDecorations": null
      },
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       1
      ],
      "result": "class Nice {",
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       2
      ],
      "result": {
       "content": "\tfunction hi() {",
       "continuesWithWrappedLine": false,
       "minColumn": 1,
       "maxColumn": 17,
       "startVisibleColumn": 0,
       "tokens": [
        [
         1,
         5
        ],
        [
         9,
         6
        ],
        [
         10,
         7
        ],
        [
         12,
         8
        ],
        [
         16,
         9
        ]
       ],
       "inlineDecorations": null
      },
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       2
      ],
      "result": "\tfunction hi() {",
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       3
      ],
      "result": {
       "content": "\t\tconsole.log(\"Hello ",
       "continuesWithWrappedLine": true,
       "minColumn": 1,
       "maxColumn": 22,
       "startVisibleColumn": 0,
       "tokens": [
        [
         2,
         10
        ],
        [
         9,
         11
        ],
        [
         10,
         12
        ],
        [
         13,
         13
        ],
        [
         14,
         14
        ],
        [
         21,
         15
        ]
       ],
       "inlineDecorations": null
      },
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       3
      ],
      "result": "\t\tconsole.log(\"Hello ",
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       4
      ],
      "result": {
       "content": "            world\");",
       "continuesWithWrappedLine": false,
       "minColumn": 13,
       "maxColumn": 21,
       "startVisibleColumn": 27,
       "tokens": [
        [
         18,
         15
        ],
        [
         20,
         16
        ]
       ],
       "inlineDecorations": null
      },
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       4
      ],
      "result": "            world\");",
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       5
      ],
      "result": {
       "content": "\t}",
       "continuesWithWrappedLine": false,
       "minColumn": 1,
       "maxColumn": 3,
       "startVisibleColumn": 0,
       "tokens": [
        [
         2,
         17
        ]
       ],
       "inlineDecorations": null
      },
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       5
      ],
      "result": "\t}",
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       6
      ],
      "result": {
       "content": "\tfunction hello() {",
       "continuesWithWrappedLine": false,
       "minColumn": 1,
       "maxColumn": 20,
       "startVisibleColumn": 0,
       "tokens": [
        [
         1,
         18
        ],
        [
         9,
         19
        ],
        [
         10,
         20
        ],
        [
         15,
         21
        ],
        [
         19,
         22
        ]
       ],
       "inlineDecorations": null
      },
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       6
      ],
      "result": "\tfunction hello() {",
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       7
      ],
      "result": {
       "content": "\t\tconsole.log(\"Hello ",
       "continuesWithWrappedLine": true,
       "minColumn": 1,
       "maxColumn": 22,
       "startVisibleColumn": 0,
       "tokens": [
        [
         2,
         23
        ],
        [
         9,
         24
        ],
        [
         10,
         25
        ],
        [
         13,
         26
        ],
        [
         14,
         27
        ],
        [
         21,
         28
        ]
       ],
       "inlineDecorations": null
      },
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       7
      ],
      "result": "\t\tconsole.log(\"Hello ",
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       8
      ],
      "result": {
       "content": "            world, this is a ",
       "continuesWithWrappedLine": true,
       "minColumn": 13,
       "maxColumn": 30,
       "startVisibleColumn": 27,
       "tokens": [
        [
         29,
         28
        ]
       ],
       "inlineDecorations": null
      },
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       8
      ],
      "result": "            world, this is a ",
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       9
      ],
      "result": {
       "content": "            somewhat longer ",
       "continuesWithWrappedLine": true,
       "minColumn": 13,
       "maxColumn": 29,
       "startVisibleColumn": 44,
       "tokens": [
        [
         28,
         28
        ]
       ],
       "inlineDecorations": null
      },
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       9
      ],
      "result": "            somewhat longer ",
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       10
      ],
      "result": {
       "content": "            line\");",
       "continuesWithWrappedLine": false,
       "minColumn": 13,
       "maxColumn": 20,
       "startVisibleColumn": 60,
       "tokens": [
        [
         17,
         28
        ],
        [
         19,
         29
        ]
       ],
       "inlineDecorations": null
      },
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       10
      ],
      "result": "            line\");",
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       11
      ],
      "result": {
       "content": "\t}",
       "continuesWithWrappedLine": false,
       "minColumn": 1,
       "maxColumn": 3,
       "startVisibleColumn": 0,
       "tokens": [
        [
         2,
         30
        ]
       ],
       "inlineDecorations": null
      },
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       11
      ],
      "result": "\t}",
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       12
      ],
      "result": {
       "content": "}",
       "continuesWithWrappedLine": false,
       "minColumn": 1,
       "maxColumn": 2,
       "startVisibleColumn": 0,
       "tokens": [
        [
         1,
         31
        ]
       ],
       "inlineDecorations": null
      },
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       12
      ],
      "result": "}",
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       1,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "class Nice {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 13,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          10,
          3
         ],
         [
          12,
          4
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       2,
       [
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "class Nice {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 13,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          10,
          3
         ],
         [
          12,
          4
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       3,
       [
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "class Nice {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 13,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          10,
          3
         ],
         [
          12,
          4
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       4,
       [
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "class Nice {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 13,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          10,
          3
         ],
         [
          12,
          4
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       5,
       [
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "class Nice {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 13,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          10,
          3
         ],
         [
          12,
          4
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       6,
       [
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "class Nice {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 13,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          10,
          3
         ],
         [
          12,
          4
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       7,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "class Nice {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 13,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          10,
          3
         ],
         [
          12,
          4
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       8,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "class Nice {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 13,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          10,
          3
         ],
         [
          12,
          4
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       9,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "class Nice {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 13,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          10,
          3
         ],
         [
          12,
          4
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       10,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "class Nice {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 13,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          10,
          3
         ],
         [
          12,
          4
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       11,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "class Nice {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 13,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          10,
          3
         ],
         [
          12,
          4
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       12,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "class Nice {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 13,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          10,
          3
         ],
         [
          12,
          4
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 2,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          31
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       2,
       2,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       2,
       3,
       [
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       2,
       4,
       [
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       2,
       5,
       [
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       2,
       6,
       [
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       2,
       7,
       [
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       2,
       8,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       2,
       9,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       2,
       10,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       2,
       11,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       2,
       12,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 2,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          31
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       3,
       3,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       3,
       4,
       [
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       3,
       5,
       [
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       3,
       6,
       [
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       3,
       7,
       [
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       3,
       8,
       [
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       3,
       9,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       3,
       10,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       3,
       11,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       3,
       12,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 2,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          31
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       4,
       4,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       4,
       5,
       [
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       4,
       6,
       [
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       4,
       7,
       [
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       4,
       8,
       [
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       4,
       9,
       [
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       4,
       10,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       4,
       11,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       4,
       12,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 2,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          31
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       5,
       5,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       5,
       6,
       [
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       5,
       7,
       [
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       5,
       8,
       [
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       5,
       9,
       [
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       5,
       10,
       [
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       5,
       11,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       5,
       12,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 2,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          31
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       6,
       6,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       6,
       7,
       [
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       6,
       8,
       [
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       6,
       9,
       [
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       6,
       10,
       [
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       6,
       11,
       [
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       6,
       12,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 2,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          31
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       7,
       7,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       7,
       8,
       [
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       7,
       9,
       [
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       7,
       10,
       [
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       7,
       11,
       [
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       7,
       12,
       [
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 2,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          31
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       8,
       8,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       8,
       9,
       [
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       8,
       10,
       [
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       8,
       11,
       [
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       8,
       12,
       [
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 2,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          31
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       9,
       9,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       9,
       10,
       [
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       9,
       11,
       [
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       9,
       12,
       [
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 2,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          31
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       10,
       10,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       10,
       11,
       [
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       10,
       12,
       [
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 2,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          31
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       11,
       11,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       11,
       12,
       [
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 2,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          31
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       12,
       12,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 2,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          31
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "setHiddenAreas",
      "args": [
       [
        [
         "R",
         2,
         1,
         4,
         1
        ]
       ]
      ],
      "result": true,
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 8,
      "target": 12
     },
     {
      "owner": "lines",
      "method": "modelPositionIsVisible",
      "args": [
       1,
       1
      ],
      "result": true,
      "target": 12
     },
     {
      "owner": "lines",
      "method": "modelPositionIsVisible",
      "args": [
       2,
       1
      ],
      "result": false,
      "target": 12
     },
     {
      "owner": "lines",
      "method": "modelPositionIsVisible",
      "args": [
       3,
       1
      ],
      "result": false,
      "target": 12
     },
     {
      "owner": "lines",
      "method": "modelPositionIsVisible",
      "args": [
       4,
       1
      ],
      "result": false,
      "target": 12
     },
     {
      "owner": "lines",
      "method": "modelPositionIsVisible",
      "args": [
       5,
       1
      ],
      "result": true,
      "target": 12
     },
     {
      "owner": "lines",
      "method": "modelPositionIsVisible",
      "args": [
       6,
       1
      ],
      "result": true,
      "target": 12
     },
     {
      "owner": "lines",
      "method": "modelPositionIsVisible",
      "args": [
       7,
       1
      ],
      "result": true,
      "target": 12
     },
     {
      "owner": "lines",
      "method": "modelPositionIsVisible",
      "args": [
       8,
       1
      ],
      "result": true,
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       1
      ],
      "result": {
       "content": "class Nice {",
       "continuesWithWrappedLine": false,
       "minColumn": 1,
       "maxColumn": 13,
       "startVisibleColumn": 0,
       "tokens": [
        [
         5,
         1
        ],
        [
         6,
         2
        ],
        [
         10,
         3
        ],
        [
         12,
         4
        ]
       ],
       "inlineDecorations": null
      },
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       1
      ],
      "result": "class Nice {",
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       2
      ],
      "result": {
       "content": "\tfunction hello() {",
       "continuesWithWrappedLine": false,
       "minColumn": 1,
       "maxColumn": 20,
       "startVisibleColumn": 0,
       "tokens": [
        [
         1,
         18
        ],
        [
         9,
         19
        ],
        [
         10,
         20
        ],
        [
         15,
         21
        ],
        [
         19,
         22
        ]
       ],
       "inlineDecorations": null
      },
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       2
      ],
      "result": "\tfunction hello() {",
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       3
      ],
      "result": {
       "content": "\t\tconsole.log(\"Hello ",
       "continuesWithWrappedLine": true,
       "minColumn": 1,
       "maxColumn": 22,
       "startVisibleColumn": 0,
       "tokens": [
        [
         2,
         23
        ],
        [
         9,
         24
        ],
        [
         10,
         25
        ],
        [
         13,
         26
        ],
        [
         14,
         27
        ],
        [
         21,
         28
        ]
       ],
       "inlineDecorations": null
      },
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       3
      ],
      "result": "\t\tconsole.log(\"Hello ",
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       4
      ],
      "result": {
       "content": "            world, this is a ",
       "continuesWithWrappedLine": true,
       "minColumn": 13,
       "maxColumn": 30,
       "startVisibleColumn": 27,
       "tokens": [
        [
         29,
         28
        ]
       ],
       "inlineDecorations": null
      },
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       4
      ],
      "result": "            world, this is a ",
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       5
      ],
      "result": {
       "content": "            somewhat longer ",
       "continuesWithWrappedLine": true,
       "minColumn": 13,
       "maxColumn": 29,
       "startVisibleColumn": 44,
       "tokens": [
        [
         28,
         28
        ]
       ],
       "inlineDecorations": null
      },
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       5
      ],
      "result": "            somewhat longer ",
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       6
      ],
      "result": {
       "content": "            line\");",
       "continuesWithWrappedLine": false,
       "minColumn": 13,
       "maxColumn": 20,
       "startVisibleColumn": 60,
       "tokens": [
        [
         17,
         28
        ],
        [
         19,
         29
        ]
       ],
       "inlineDecorations": null
      },
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       6
      ],
      "result": "            line\");",
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       7
      ],
      "result": {
       "content": "\t}",
       "continuesWithWrappedLine": false,
       "minColumn": 1,
       "maxColumn": 3,
       "startVisibleColumn": 0,
       "tokens": [
        [
         2,
         30
        ]
       ],
       "inlineDecorations": null
      },
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       7
      ],
      "result": "\t}",
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       8
      ],
      "result": {
       "content": "}",
       "continuesWithWrappedLine": false,
       "minColumn": 1,
       "maxColumn": 2,
       "startVisibleColumn": 0,
       "tokens": [
        [
         1,
         31
        ]
       ],
       "inlineDecorations": null
      },
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       8
      ],
      "result": "}",
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       1,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "class Nice {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 13,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          10,
          3
         ],
         [
          12,
          4
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       2,
       [
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "class Nice {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 13,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          10,
          3
         ],
         [
          12,
          4
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       3,
       [
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "class Nice {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 13,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          10,
          3
         ],
         [
          12,
          4
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       4,
       [
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "class Nice {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 13,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          10,
          3
         ],
         [
          12,
          4
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       5,
       [
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "class Nice {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 13,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          10,
          3
         ],
         [
          12,
          4
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       6,
       [
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "class Nice {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 13,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          10,
          3
         ],
         [
          12,
          4
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       7,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "class Nice {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 13,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          10,
          3
         ],
         [
          12,
          4
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       8,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "class Nice {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 13,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          10,
          3
         ],
         [
          12,
          4
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 2,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          31
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       2,
       2,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       2,
       3,
       [
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       2,
       4,
       [
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       2,
       5,
       [
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       2,
       6,
       [
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       2,
       7,
       [
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       2,
       8,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 2,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          31
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       3,
       3,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       3,
       4,
       [
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       3,
       5,
       [
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       3,
       6,
       [
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       3,
       7,
       [
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       3,
       8,
       [
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 2,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          31
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       4,
       4,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       4,
       5,
       [
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       4,
       6,
       [
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       4,
       7,
       [
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       4,
       8,
       [
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 2,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          31
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       5,
       5,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       5,
       6,
       [
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       5,
       7,
       [
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       5,
       8,
       [
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 2,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          31
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       6,
       6,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       6,
       7,
       [
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       6,
       8,
       [
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 2,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          31
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       7,
       7,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       7,
       8,
       [
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 2,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          31
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       8,
       8,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 2,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          31
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 12
     }
    ]
   }
  ],
  [
   "SplitLinesCollection :: getViewLinesData - with wrapping and injected text",
   {
    "setup": {
     "models": [
      {
       "id": 13,
       "text": "class Nice {\n\tfunction hi() {\n\t\tconsole.log(\"Hello world\");\n\t}\n\tfunction hello() {\n\t\tconsole.log(\"Hello world, this is a somewhat longer line\");\n\t}\n}",
       "languageId": "modelModeTest1"
      }
     ],
     "lines": [
      {
       "id": 14,
       "modelId": 13,
       "editorId": 1,
       "tabSize": 4,
       "wrappingStrategy": "simple",
       "wrappingColumn": 30,
       "wrappingIndent": 2,
       "wordBreak": "normal",
       "wrapOnEscapedLineFeeds": false,
       "useTwoCellFullwidthCharacters": false,
       "fontInfo": {
        "pixelRatio": 1,
        "fontFamily": "mockFont",
        "fontWeight": "normal",
        "fontSize": 14,
        "fontFeatureSettings": "\"liga\" off, \"calt\" off",
        "fontVariationSettings": "normal",
        "lineHeight": 19,
        "letterSpacing": 1.5,
        "isMonospace": true,
        "typicalHalfwidthCharacterWidth": 10,
        "typicalFullwidthCharacterWidth": 20,
        "canUseHalfwidthRightwardsArrow": true,
        "spaceWidth": 10,
        "middotWidth": 10,
        "wsmiddotWidth": 10,
        "maxDigitWidth": 10,
        "isTrusted": true
       },
       "breakBeforeChars": "([{‘“〈《「『【〔（［｛｢£¥＄￡￥+＋",
       "breakAfterChars": " \t})]?|/&.,;¢°′″‰℃、。｡､￠，．：；？！％・･ゝゞヽヾーァィゥェォッャュョヮヵヶぁぃぅぇぉっゃゅょゎゕゖㇰㇱㇲㇳㇴㇵㇶㇷㇸㇹㇺㇻㇼㇽㇾㇿ々〻ｧｨｩｪｫｬｭｮｯｰ”〉》」』】〕）］｝｣"
      }
     ],
     "fakeModels": [],
     "projections": [],
     "tokenization": {
      "languageId": "modelModeTest1",
      "calls": [
       {
        "line": "class Nice {",
        "hasEOL": true,
        "tokens": [
         0,
         32768,
         5,
         65536,
         6,
         98304,
         10,
         131072
        ]
       },
       {
        "line": "\tfunction hi() {",
        "hasEOL": true,
        "tokens": [
         0,
         163840,
         1,
         196608,
         9,
         229376,
         10,
         262144,
         12,
         294912
        ]
       },
       {
        "line": "\t\tconsole.log(\"Hello world\");",
        "hasEOL": true,
        "tokens": [
         0,
         327680,
         2,
         360448,
         9,
         393216,
         10,
         425984,
         13,
         458752,
         14,
         491520,
         27,
         524288
        ]
       },
       {
        "line": "\t}",
        "hasEOL": true,
        "tokens": [
         0,
         557056
        ]
       },
       {
        "line": "\tfunction hello() {",
        "hasEOL": true,
        "tokens": [
         0,
         589824,
         1,
         622592,
         9,
         655360,
         10,
         688128,
         15,
         720896
        ]
       },
       {
        "line": "\t\tconsole.log(\"Hello world, this is a somewhat longer line\");",
        "hasEOL": true,
        "tokens": [
         0,
         753664,
         2,
         786432,
         9,
         819200,
         10,
         851968,
         13,
         884736,
         14,
         917504,
         59,
         950272
        ]
       },
       {
        "line": "\t}",
        "hasEOL": true,
        "tokens": [
         0,
         983040
        ]
       },
       {
        "line": "}",
        "hasEOL": true,
        "tokens": [
         0,
         1015808
        ]
       }
      ]
     },
     "forceTokenization": 8
    },
    "steps": [
     {
      "owner": "model",
      "method": "deltaDecorations",
      "args": [
       [],
       [
        {
         "range": [
          "R",
          1,
          9,
          1,
          9
         ],
         "description": "example",
         "after": {
          "content": "very very long injected text that causes a line break",
          "inlineClassName": "myClassName"
         },
         "before": null,
         "showIfCollapsed": true
        }
       ]
      ],
      "result": [
       "ids",
       1
      ]
     },
     {
      "owner": "lines",
      "method": "getViewLineCount",
      "args": [],
      "result": 14,
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLineMaxColumn",
      "args": [
       1
      ],
      "result": 24,
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       1
      ],
      "result": {
       "content": "class Nivery very long ",
       "continuesWithWrappedLine": true,
       "minColumn": 1,
       "maxColumn": 24,
       "startVisibleColumn": 0,
       "tokens": [
        [
         5,
         1
        ],
        [
         6,
         2
        ],
        [
         8,
         3
        ],
        [
         23,
         1
        ]
       ],
       "inlineDecorations": [
        [
         8,
         23
        ]
       ]
      },
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       1
      ],
      "result": "class Nivery very long ",
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       2
      ],
      "result": {
       "content": "    injected text that causes ",
       "continuesWithWrappedLine": true,
       "minColumn": 5,
       "maxColumn": 31,
       "startVisibleColumn": 23,
       "tokens": [
        [
         30,
         1
        ]
       ],
       "inlineDecorations": [
        [
         4,
         30
        ]
       ]
      },
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       2
      ],
      "result": "    injected text that causes ",
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       3
      ],
      "result": {
       "content": "    a line breakce {",
       "continuesWithWrappedLine": false,
       "minColumn": 5,
       "maxColumn": 21,
       "startVisibleColumn": 49,
       "tokens": [
        [
         16,
         1
        ],
        [
         18,
         3
        ],
        [
         20,
         4
        ]
       ],
       "inlineDecorations": [
        [
         4,
         16
        ]
       ]
      },
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       3
      ],
      "result": "    a line breakce {",
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       4
      ],
      "result": {
       "content": "\tfunction hi() {",
       "continuesWithWrappedLine": false,
       "minColumn": 1,
       "maxColumn": 17,
       "startVisibleColumn": 0,
       "tokens": [
        [
         1,
         5
        ],
        [
         9,
         6
        ],
        [
         10,
         7
        ],
        [
         12,
         8
        ],
        [
         16,
         9
        ]
       ],
       "inlineDecorations": null
      },
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       4
      ],
      "result": "\tfunction hi() {",
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       5
      ],
      "result": {
       "content": "\t\tconsole.log(\"Hello ",
       "continuesWithWrappedLine": true,
       "minColumn": 1,
       "maxColumn": 22,
       "startVisibleColumn": 0,
       "tokens": [
        [
         2,
         10
        ],
        [
         9,
         11
        ],
        [
         10,
         12
        ],
        [
         13,
         13
        ],
        [
         14,
         14
        ],
        [
         21,
         15
        ]
       ],
       "inlineDecorations": null
      },
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       5
      ],
      "result": "\t\tconsole.log(\"Hello ",
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       6
      ],
      "result": {
       "content": "            world\");",
       "continuesWithWrappedLine": false,
       "minColumn": 13,
       "maxColumn": 21,
       "startVisibleColumn": 27,
       "tokens": [
        [
         18,
         15
        ],
        [
         20,
         16
        ]
       ],
       "inlineDecorations": null
      },
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       6
      ],
      "result": "            world\");",
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       7
      ],
      "result": {
       "content": "\t}",
       "continuesWithWrappedLine": false,
       "minColumn": 1,
       "maxColumn": 3,
       "startVisibleColumn": 0,
       "tokens": [
        [
         2,
         17
        ]
       ],
       "inlineDecorations": null
      },
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       7
      ],
      "result": "\t}",
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       8
      ],
      "result": {
       "content": "\tfunction hello() {",
       "continuesWithWrappedLine": false,
       "minColumn": 1,
       "maxColumn": 20,
       "startVisibleColumn": 0,
       "tokens": [
        [
         1,
         18
        ],
        [
         9,
         19
        ],
        [
         10,
         20
        ],
        [
         15,
         21
        ],
        [
         19,
         22
        ]
       ],
       "inlineDecorations": null
      },
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       8
      ],
      "result": "\tfunction hello() {",
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       9
      ],
      "result": {
       "content": "\t\tconsole.log(\"Hello ",
       "continuesWithWrappedLine": true,
       "minColumn": 1,
       "maxColumn": 22,
       "startVisibleColumn": 0,
       "tokens": [
        [
         2,
         23
        ],
        [
         9,
         24
        ],
        [
         10,
         25
        ],
        [
         13,
         26
        ],
        [
         14,
         27
        ],
        [
         21,
         28
        ]
       ],
       "inlineDecorations": null
      },
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       9
      ],
      "result": "\t\tconsole.log(\"Hello ",
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       10
      ],
      "result": {
       "content": "            world, this is a ",
       "continuesWithWrappedLine": true,
       "minColumn": 13,
       "maxColumn": 30,
       "startVisibleColumn": 27,
       "tokens": [
        [
         29,
         28
        ]
       ],
       "inlineDecorations": null
      },
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       10
      ],
      "result": "            world, this is a ",
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       11
      ],
      "result": {
       "content": "            somewhat longer ",
       "continuesWithWrappedLine": true,
       "minColumn": 13,
       "maxColumn": 29,
       "startVisibleColumn": 44,
       "tokens": [
        [
         28,
         28
        ]
       ],
       "inlineDecorations": null
      },
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       11
      ],
      "result": "            somewhat longer ",
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLineData",
      "args": [
       12
      ],
      "result": {
       "content": "            line\");",
       "continuesWithWrappedLine": false,
       "minColumn": 13,
       "maxColumn": 20,
       "startVisibleColumn": 60,
       "tokens": [
        [
         17,
         28
        ],
        [
         19,
         29
        ]
       ],
       "inlineDecorations": null
      },
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLineContent",
      "args": [
       12
      ],
      "result": "            line\");",
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       1,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "class Nivery very long ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 24,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          8,
          3
         ],
         [
          23,
          1
         ]
        ],
        "inlineDecorations": [
         [
          8,
          23
         ]
        ]
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       2,
       [
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "class Nivery very long ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 24,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          8,
          3
         ],
         [
          23,
          1
         ]
        ],
        "inlineDecorations": [
         [
          8,
          23
         ]
        ]
       },
       {
        "content": "    injected text that causes ",
        "continuesWithWrappedLine": true,
        "minColumn": 5,
        "maxColumn": 31,
        "startVisibleColumn": 23,
        "tokens": [
         [
          30,
          1
         ]
        ],
        "inlineDecorations": [
         [
          4,
          30
         ]
        ]
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       3,
       [
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "class Nivery very long ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 24,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          8,
          3
         ],
         [
          23,
          1
         ]
        ],
        "inlineDecorations": [
         [
          8,
          23
         ]
        ]
       },
       {
        "content": "    injected text that causes ",
        "continuesWithWrappedLine": true,
        "minColumn": 5,
        "maxColumn": 31,
        "startVisibleColumn": 23,
        "tokens": [
         [
          30,
          1
         ]
        ],
        "inlineDecorations": [
         [
          4,
          30
         ]
        ]
       },
       {
        "content": "    a line breakce {",
        "continuesWithWrappedLine": false,
        "minColumn": 5,
        "maxColumn": 21,
        "startVisibleColumn": 49,
        "tokens": [
         [
          16,
          1
         ],
         [
          18,
          3
         ],
         [
          20,
          4
         ]
        ],
        "inlineDecorations": [
         [
          4,
          16
         ]
        ]
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       4,
       [
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "class Nivery very long ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 24,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          8,
          3
         ],
         [
          23,
          1
         ]
        ],
        "inlineDecorations": [
         [
          8,
          23
         ]
        ]
       },
       {
        "content": "    injected text that causes ",
        "continuesWithWrappedLine": true,
        "minColumn": 5,
        "maxColumn": 31,
        "startVisibleColumn": 23,
        "tokens": [
         [
          30,
          1
         ]
        ],
        "inlineDecorations": [
         [
          4,
          30
         ]
        ]
       },
       {
        "content": "    a line breakce {",
        "continuesWithWrappedLine": false,
        "minColumn": 5,
        "maxColumn": 21,
        "startVisibleColumn": 49,
        "tokens": [
         [
          16,
          1
         ],
         [
          18,
          3
         ],
         [
          20,
          4
         ]
        ],
        "inlineDecorations": [
         [
          4,
          16
         ]
        ]
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       5,
       [
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "class Nivery very long ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 24,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          8,
          3
         ],
         [
          23,
          1
         ]
        ],
        "inlineDecorations": [
         [
          8,
          23
         ]
        ]
       },
       {
        "content": "    injected text that causes ",
        "continuesWithWrappedLine": true,
        "minColumn": 5,
        "maxColumn": 31,
        "startVisibleColumn": 23,
        "tokens": [
         [
          30,
          1
         ]
        ],
        "inlineDecorations": [
         [
          4,
          30
         ]
        ]
       },
       {
        "content": "    a line breakce {",
        "continuesWithWrappedLine": false,
        "minColumn": 5,
        "maxColumn": 21,
        "startVisibleColumn": 49,
        "tokens": [
         [
          16,
          1
         ],
         [
          18,
          3
         ],
         [
          20,
          4
         ]
        ],
        "inlineDecorations": [
         [
          4,
          16
         ]
        ]
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       6,
       [
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "class Nivery very long ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 24,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          8,
          3
         ],
         [
          23,
          1
         ]
        ],
        "inlineDecorations": [
         [
          8,
          23
         ]
        ]
       },
       {
        "content": "    injected text that causes ",
        "continuesWithWrappedLine": true,
        "minColumn": 5,
        "maxColumn": 31,
        "startVisibleColumn": 23,
        "tokens": [
         [
          30,
          1
         ]
        ],
        "inlineDecorations": [
         [
          4,
          30
         ]
        ]
       },
       {
        "content": "    a line breakce {",
        "continuesWithWrappedLine": false,
        "minColumn": 5,
        "maxColumn": 21,
        "startVisibleColumn": 49,
        "tokens": [
         [
          16,
          1
         ],
         [
          18,
          3
         ],
         [
          20,
          4
         ]
        ],
        "inlineDecorations": [
         [
          4,
          16
         ]
        ]
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       7,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "class Nivery very long ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 24,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          8,
          3
         ],
         [
          23,
          1
         ]
        ],
        "inlineDecorations": [
         [
          8,
          23
         ]
        ]
       },
       {
        "content": "    injected text that causes ",
        "continuesWithWrappedLine": true,
        "minColumn": 5,
        "maxColumn": 31,
        "startVisibleColumn": 23,
        "tokens": [
         [
          30,
          1
         ]
        ],
        "inlineDecorations": [
         [
          4,
          30
         ]
        ]
       },
       {
        "content": "    a line breakce {",
        "continuesWithWrappedLine": false,
        "minColumn": 5,
        "maxColumn": 21,
        "startVisibleColumn": 49,
        "tokens": [
         [
          16,
          1
         ],
         [
          18,
          3
         ],
         [
          20,
          4
         ]
        ],
        "inlineDecorations": [
         [
          4,
          16
         ]
        ]
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       8,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "class Nivery very long ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 24,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          8,
          3
         ],
         [
          23,
          1
         ]
        ],
        "inlineDecorations": [
         [
          8,
          23
         ]
        ]
       },
       {
        "content": "    injected text that causes ",
        "continuesWithWrappedLine": true,
        "minColumn": 5,
        "maxColumn": 31,
        "startVisibleColumn": 23,
        "tokens": [
         [
          30,
          1
         ]
        ],
        "inlineDecorations": [
         [
          4,
          30
         ]
        ]
       },
       {
        "content": "    a line breakce {",
        "continuesWithWrappedLine": false,
        "minColumn": 5,
        "maxColumn": 21,
        "startVisibleColumn": 49,
        "tokens": [
         [
          16,
          1
         ],
         [
          18,
          3
         ],
         [
          20,
          4
         ]
        ],
        "inlineDecorations": [
         [
          4,
          16
         ]
        ]
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       9,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "class Nivery very long ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 24,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          8,
          3
         ],
         [
          23,
          1
         ]
        ],
        "inlineDecorations": [
         [
          8,
          23
         ]
        ]
       },
       {
        "content": "    injected text that causes ",
        "continuesWithWrappedLine": true,
        "minColumn": 5,
        "maxColumn": 31,
        "startVisibleColumn": 23,
        "tokens": [
         [
          30,
          1
         ]
        ],
        "inlineDecorations": [
         [
          4,
          30
         ]
        ]
       },
       {
        "content": "    a line breakce {",
        "continuesWithWrappedLine": false,
        "minColumn": 5,
        "maxColumn": 21,
        "startVisibleColumn": 49,
        "tokens": [
         [
          16,
          1
         ],
         [
          18,
          3
         ],
         [
          20,
          4
         ]
        ],
        "inlineDecorations": [
         [
          4,
          16
         ]
        ]
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       10,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "class Nivery very long ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 24,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          8,
          3
         ],
         [
          23,
          1
         ]
        ],
        "inlineDecorations": [
         [
          8,
          23
         ]
        ]
       },
       {
        "content": "    injected text that causes ",
        "continuesWithWrappedLine": true,
        "minColumn": 5,
        "maxColumn": 31,
        "startVisibleColumn": 23,
        "tokens": [
         [
          30,
          1
         ]
        ],
        "inlineDecorations": [
         [
          4,
          30
         ]
        ]
       },
       {
        "content": "    a line breakce {",
        "continuesWithWrappedLine": false,
        "minColumn": 5,
        "maxColumn": 21,
        "startVisibleColumn": 49,
        "tokens": [
         [
          16,
          1
         ],
         [
          18,
          3
         ],
         [
          20,
          4
         ]
        ],
        "inlineDecorations": [
         [
          4,
          16
         ]
        ]
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       11,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "class Nivery very long ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 24,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          8,
          3
         ],
         [
          23,
          1
         ]
        ],
        "inlineDecorations": [
         [
          8,
          23
         ]
        ]
       },
       {
        "content": "    injected text that causes ",
        "continuesWithWrappedLine": true,
        "minColumn": 5,
        "maxColumn": 31,
        "startVisibleColumn": 23,
        "tokens": [
         [
          30,
          1
         ]
        ],
        "inlineDecorations": [
         [
          4,
          30
         ]
        ]
       },
       {
        "content": "    a line breakce {",
        "continuesWithWrappedLine": false,
        "minColumn": 5,
        "maxColumn": 21,
        "startVisibleColumn": 49,
        "tokens": [
         [
          16,
          1
         ],
         [
          18,
          3
         ],
         [
          20,
          4
         ]
        ],
        "inlineDecorations": [
         [
          4,
          16
         ]
        ]
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       12,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "class Nivery very long ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 24,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          8,
          3
         ],
         [
          23,
          1
         ]
        ],
        "inlineDecorations": [
         [
          8,
          23
         ]
        ]
       },
       {
        "content": "    injected text that causes ",
        "continuesWithWrappedLine": true,
        "minColumn": 5,
        "maxColumn": 31,
        "startVisibleColumn": 23,
        "tokens": [
         [
          30,
          1
         ]
        ],
        "inlineDecorations": [
         [
          4,
          30
         ]
        ]
       },
       {
        "content": "    a line breakce {",
        "continuesWithWrappedLine": false,
        "minColumn": 5,
        "maxColumn": 21,
        "startVisibleColumn": 49,
        "tokens": [
         [
          16,
          1
         ],
         [
          18,
          3
         ],
         [
          20,
          4
         ]
        ],
        "inlineDecorations": [
         [
          4,
          16
         ]
        ]
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       2,
       2,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "    injected text that causes ",
        "continuesWithWrappedLine": true,
        "minColumn": 5,
        "maxColumn": 31,
        "startVisibleColumn": 23,
        "tokens": [
         [
          30,
          1
         ]
        ],
        "inlineDecorations": [
         [
          4,
          30
         ]
        ]
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       2,
       3,
       [
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "    injected text that causes ",
        "continuesWithWrappedLine": true,
        "minColumn": 5,
        "maxColumn": 31,
        "startVisibleColumn": 23,
        "tokens": [
         [
          30,
          1
         ]
        ],
        "inlineDecorations": [
         [
          4,
          30
         ]
        ]
       },
       {
        "content": "    a line breakce {",
        "continuesWithWrappedLine": false,
        "minColumn": 5,
        "maxColumn": 21,
        "startVisibleColumn": 49,
        "tokens": [
         [
          16,
          1
         ],
         [
          18,
          3
         ],
         [
          20,
          4
         ]
        ],
        "inlineDecorations": [
         [
          4,
          16
         ]
        ]
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       2,
       4,
       [
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "    injected text that causes ",
        "continuesWithWrappedLine": true,
        "minColumn": 5,
        "maxColumn": 31,
        "startVisibleColumn": 23,
        "tokens": [
         [
          30,
          1
         ]
        ],
        "inlineDecorations": [
         [
          4,
          30
         ]
        ]
       },
       {
        "content": "    a line breakce {",
        "continuesWithWrappedLine": false,
        "minColumn": 5,
        "maxColumn": 21,
        "startVisibleColumn": 49,
        "tokens": [
         [
          16,
          1
         ],
         [
          18,
          3
         ],
         [
          20,
          4
         ]
        ],
        "inlineDecorations": [
         [
          4,
          16
         ]
        ]
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       2,
       5,
       [
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "    injected text that causes ",
        "continuesWithWrappedLine": true,
        "minColumn": 5,
        "maxColumn": 31,
        "startVisibleColumn": 23,
        "tokens": [
         [
          30,
          1
         ]
        ],
        "inlineDecorations": [
         [
          4,
          30
         ]
        ]
       },
       {
        "content": "    a line breakce {",
        "continuesWithWrappedLine": false,
        "minColumn": 5,
        "maxColumn": 21,
        "startVisibleColumn": 49,
        "tokens": [
         [
          16,
          1
         ],
         [
          18,
          3
         ],
         [
          20,
          4
         ]
        ],
        "inlineDecorations": [
         [
          4,
          16
         ]
        ]
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       2,
       6,
       [
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "    injected text that causes ",
        "continuesWithWrappedLine": true,
        "minColumn": 5,
        "maxColumn": 31,
        "startVisibleColumn": 23,
        "tokens": [
         [
          30,
          1
         ]
        ],
        "inlineDecorations": [
         [
          4,
          30
         ]
        ]
       },
       {
        "content": "    a line breakce {",
        "continuesWithWrappedLine": false,
        "minColumn": 5,
        "maxColumn": 21,
        "startVisibleColumn": 49,
        "tokens": [
         [
          16,
          1
         ],
         [
          18,
          3
         ],
         [
          20,
          4
         ]
        ],
        "inlineDecorations": [
         [
          4,
          16
         ]
        ]
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       2,
       7,
       [
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "    injected text that causes ",
        "continuesWithWrappedLine": true,
        "minColumn": 5,
        "maxColumn": 31,
        "startVisibleColumn": 23,
        "tokens": [
         [
          30,
          1
         ]
        ],
        "inlineDecorations": [
         [
          4,
          30
         ]
        ]
       },
       {
        "content": "    a line breakce {",
        "continuesWithWrappedLine": false,
        "minColumn": 5,
        "maxColumn": 21,
        "startVisibleColumn": 49,
        "tokens": [
         [
          16,
          1
         ],
         [
          18,
          3
         ],
         [
          20,
          4
         ]
        ],
        "inlineDecorations": [
         [
          4,
          16
         ]
        ]
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       2,
       8,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "    injected text that causes ",
        "continuesWithWrappedLine": true,
        "minColumn": 5,
        "maxColumn": 31,
        "startVisibleColumn": 23,
        "tokens": [
         [
          30,
          1
         ]
        ],
        "inlineDecorations": [
         [
          4,
          30
         ]
        ]
       },
       {
        "content": "    a line breakce {",
        "continuesWithWrappedLine": false,
        "minColumn": 5,
        "maxColumn": 21,
        "startVisibleColumn": 49,
        "tokens": [
         [
          16,
          1
         ],
         [
          18,
          3
         ],
         [
          20,
          4
         ]
        ],
        "inlineDecorations": [
         [
          4,
          16
         ]
        ]
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       2,
       9,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "    injected text that causes ",
        "continuesWithWrappedLine": true,
        "minColumn": 5,
        "maxColumn": 31,
        "startVisibleColumn": 23,
        "tokens": [
         [
          30,
          1
         ]
        ],
        "inlineDecorations": [
         [
          4,
          30
         ]
        ]
       },
       {
        "content": "    a line breakce {",
        "continuesWithWrappedLine": false,
        "minColumn": 5,
        "maxColumn": 21,
        "startVisibleColumn": 49,
        "tokens": [
         [
          16,
          1
         ],
         [
          18,
          3
         ],
         [
          20,
          4
         ]
        ],
        "inlineDecorations": [
         [
          4,
          16
         ]
        ]
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       2,
       10,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "    injected text that causes ",
        "continuesWithWrappedLine": true,
        "minColumn": 5,
        "maxColumn": 31,
        "startVisibleColumn": 23,
        "tokens": [
         [
          30,
          1
         ]
        ],
        "inlineDecorations": [
         [
          4,
          30
         ]
        ]
       },
       {
        "content": "    a line breakce {",
        "continuesWithWrappedLine": false,
        "minColumn": 5,
        "maxColumn": 21,
        "startVisibleColumn": 49,
        "tokens": [
         [
          16,
          1
         ],
         [
          18,
          3
         ],
         [
          20,
          4
         ]
        ],
        "inlineDecorations": [
         [
          4,
          16
         ]
        ]
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       2,
       11,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "    injected text that causes ",
        "continuesWithWrappedLine": true,
        "minColumn": 5,
        "maxColumn": 31,
        "startVisibleColumn": 23,
        "tokens": [
         [
          30,
          1
         ]
        ],
        "inlineDecorations": [
         [
          4,
          30
         ]
        ]
       },
       {
        "content": "    a line breakce {",
        "continuesWithWrappedLine": false,
        "minColumn": 5,
        "maxColumn": 21,
        "startVisibleColumn": 49,
        "tokens": [
         [
          16,
          1
         ],
         [
          18,
          3
         ],
         [
          20,
          4
         ]
        ],
        "inlineDecorations": [
         [
          4,
          16
         ]
        ]
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       2,
       12,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "    injected text that causes ",
        "continuesWithWrappedLine": true,
        "minColumn": 5,
        "maxColumn": 31,
        "startVisibleColumn": 23,
        "tokens": [
         [
          30,
          1
         ]
        ],
        "inlineDecorations": [
         [
          4,
          30
         ]
        ]
       },
       {
        "content": "    a line breakce {",
        "continuesWithWrappedLine": false,
        "minColumn": 5,
        "maxColumn": 21,
        "startVisibleColumn": 49,
        "tokens": [
         [
          16,
          1
         ],
         [
          18,
          3
         ],
         [
          20,
          4
         ]
        ],
        "inlineDecorations": [
         [
          4,
          16
         ]
        ]
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       3,
       3,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "    a line breakce {",
        "continuesWithWrappedLine": false,
        "minColumn": 5,
        "maxColumn": 21,
        "startVisibleColumn": 49,
        "tokens": [
         [
          16,
          1
         ],
         [
          18,
          3
         ],
         [
          20,
          4
         ]
        ],
        "inlineDecorations": [
         [
          4,
          16
         ]
        ]
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       3,
       4,
       [
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "    a line breakce {",
        "continuesWithWrappedLine": false,
        "minColumn": 5,
        "maxColumn": 21,
        "startVisibleColumn": 49,
        "tokens": [
         [
          16,
          1
         ],
         [
          18,
          3
         ],
         [
          20,
          4
         ]
        ],
        "inlineDecorations": [
         [
          4,
          16
         ]
        ]
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       3,
       5,
       [
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "    a line breakce {",
        "continuesWithWrappedLine": false,
        "minColumn": 5,
        "maxColumn": 21,
        "startVisibleColumn": 49,
        "tokens": [
         [
          16,
          1
         ],
         [
          18,
          3
         ],
         [
          20,
          4
         ]
        ],
        "inlineDecorations": [
         [
          4,
          16
         ]
        ]
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       3,
       6,
       [
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "    a line breakce {",
        "continuesWithWrappedLine": false,
        "minColumn": 5,
        "maxColumn": 21,
        "startVisibleColumn": 49,
        "tokens": [
         [
          16,
          1
         ],
         [
          18,
          3
         ],
         [
          20,
          4
         ]
        ],
        "inlineDecorations": [
         [
          4,
          16
         ]
        ]
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       3,
       7,
       [
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "    a line breakce {",
        "continuesWithWrappedLine": false,
        "minColumn": 5,
        "maxColumn": 21,
        "startVisibleColumn": 49,
        "tokens": [
         [
          16,
          1
         ],
         [
          18,
          3
         ],
         [
          20,
          4
         ]
        ],
        "inlineDecorations": [
         [
          4,
          16
         ]
        ]
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       3,
       8,
       [
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "    a line breakce {",
        "continuesWithWrappedLine": false,
        "minColumn": 5,
        "maxColumn": 21,
        "startVisibleColumn": 49,
        "tokens": [
         [
          16,
          1
         ],
         [
          18,
          3
         ],
         [
          20,
          4
         ]
        ],
        "inlineDecorations": [
         [
          4,
          16
         ]
        ]
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       3,
       9,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "    a line breakce {",
        "continuesWithWrappedLine": false,
        "minColumn": 5,
        "maxColumn": 21,
        "startVisibleColumn": 49,
        "tokens": [
         [
          16,
          1
         ],
         [
          18,
          3
         ],
         [
          20,
          4
         ]
        ],
        "inlineDecorations": [
         [
          4,
          16
         ]
        ]
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       3,
       10,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "    a line breakce {",
        "continuesWithWrappedLine": false,
        "minColumn": 5,
        "maxColumn": 21,
        "startVisibleColumn": 49,
        "tokens": [
         [
          16,
          1
         ],
         [
          18,
          3
         ],
         [
          20,
          4
         ]
        ],
        "inlineDecorations": [
         [
          4,
          16
         ]
        ]
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       3,
       11,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "    a line breakce {",
        "continuesWithWrappedLine": false,
        "minColumn": 5,
        "maxColumn": 21,
        "startVisibleColumn": 49,
        "tokens": [
         [
          16,
          1
         ],
         [
          18,
          3
         ],
         [
          20,
          4
         ]
        ],
        "inlineDecorations": [
         [
          4,
          16
         ]
        ]
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       3,
       12,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "    a line breakce {",
        "continuesWithWrappedLine": false,
        "minColumn": 5,
        "maxColumn": 21,
        "startVisibleColumn": 49,
        "tokens": [
         [
          16,
          1
         ],
         [
          18,
          3
         ],
         [
          20,
          4
         ]
        ],
        "inlineDecorations": [
         [
          4,
          16
         ]
        ]
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       4,
       4,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       4,
       5,
       [
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       4,
       6,
       [
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       4,
       7,
       [
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       4,
       8,
       [
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       4,
       9,
       [
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       4,
       10,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       4,
       11,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       4,
       12,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       5,
       5,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       5,
       6,
       [
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       5,
       7,
       [
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       5,
       8,
       [
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       5,
       9,
       [
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       5,
       10,
       [
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       5,
       11,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       5,
       12,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       6,
       6,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       6,
       7,
       [
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       6,
       8,
       [
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       6,
       9,
       [
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       6,
       10,
       [
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       6,
       11,
       [
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       6,
       12,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       7,
       7,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       7,
       8,
       [
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       7,
       9,
       [
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       7,
       10,
       [
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       7,
       11,
       [
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       7,
       12,
       [
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       8,
       8,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       8,
       9,
       [
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       8,
       10,
       [
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       8,
       11,
       [
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       8,
       12,
       [
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       9,
       9,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       9,
       10,
       [
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       9,
       11,
       [
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       9,
       12,
       [
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       10,
       10,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       10,
       11,
       [
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       10,
       12,
       [
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       11,
       11,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       11,
       12,
       [
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       12,
       12,
       [
        true
       ]
      ],
      "result": [
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     },
     {
      "owner": "lines",
      "method": "getViewLinesData",
      "args": [
       1,
       14,
       [
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true,
        true
       ]
      ],
      "result": [
       {
        "content": "class Nivery very long ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 24,
        "startVisibleColumn": 0,
        "tokens": [
         [
          5,
          1
         ],
         [
          6,
          2
         ],
         [
          8,
          3
         ],
         [
          23,
          1
         ]
        ],
        "inlineDecorations": [
         [
          8,
          23
         ]
        ]
       },
       {
        "content": "    injected text that causes ",
        "continuesWithWrappedLine": true,
        "minColumn": 5,
        "maxColumn": 31,
        "startVisibleColumn": 23,
        "tokens": [
         [
          30,
          1
         ]
        ],
        "inlineDecorations": [
         [
          4,
          30
         ]
        ]
       },
       {
        "content": "    a line breakce {",
        "continuesWithWrappedLine": false,
        "minColumn": 5,
        "maxColumn": 21,
        "startVisibleColumn": 49,
        "tokens": [
         [
          16,
          1
         ],
         [
          18,
          3
         ],
         [
          20,
          4
         ]
        ],
        "inlineDecorations": [
         [
          4,
          16
         ]
        ]
       },
       {
        "content": "\tfunction hi() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 17,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          5
         ],
         [
          9,
          6
         ],
         [
          10,
          7
         ],
         [
          12,
          8
         ],
         [
          16,
          9
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          10
         ],
         [
          9,
          11
         ],
         [
          10,
          12
         ],
         [
          13,
          13
         ],
         [
          14,
          14
         ],
         [
          21,
          15
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 21,
        "startVisibleColumn": 27,
        "tokens": [
         [
          18,
          15
         ],
         [
          20,
          16
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          17
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\tfunction hello() {",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 20,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          18
         ],
         [
          9,
          19
         ],
         [
          10,
          20
         ],
         [
          15,
          21
         ],
         [
          19,
          22
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t\tconsole.log(\"Hello ",
        "continuesWithWrappedLine": true,
        "minColumn": 1,
        "maxColumn": 22,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          23
         ],
         [
          9,
          24
         ],
         [
          10,
          25
         ],
         [
          13,
          26
         ],
         [
          14,
          27
         ],
         [
          21,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            world, this is a ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 30,
        "startVisibleColumn": 27,
        "tokens": [
         [
          29,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            somewhat longer ",
        "continuesWithWrappedLine": true,
        "minColumn": 13,
        "maxColumn": 29,
        "startVisibleColumn": 44,
        "tokens": [
         [
          28,
          28
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "            line\");",
        "continuesWithWrappedLine": false,
        "minColumn": 13,
        "maxColumn": 20,
        "startVisibleColumn": 60,
        "tokens": [
         [
          17,
          28
         ],
         [
          19,
          29
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "\t}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 3,
        "startVisibleColumn": 0,
        "tokens": [
         [
          2,
          30
         ]
        ],
        "inlineDecorations": null
       },
       {
        "content": "}",
        "continuesWithWrappedLine": false,
        "minColumn": 1,
        "maxColumn": 2,
        "startVisibleColumn": 0,
        "tokens": [
         [
          1,
          31
         ]
        ],
        "inlineDecorations": null
       }
      ],
      "target": 14
     }
    ]
   }
  ]
 ],
 "skipped": []
}
''';

void main() {
  test('official modelLineProjection suites replayed against TS trace', () {
    runAll();
    print('batch847: cases=${(jsonDecode(_truthJson) as Map)['cases'].length}, '
        'steps=$totalSteps');
    expect(
      mismatches,
      isEmpty,
      reason: mismatches.take(10).join('\n'),
    );
  });
}
