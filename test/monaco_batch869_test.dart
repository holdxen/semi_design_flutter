// batch869 replay (record-replay, no hand-written expectations).
// Rendered into test/monaco_batch869_test.dart by tool/ts2dart/_gen_batch869.py.
//
// Replays the REAL 1:1 port of
//   editor/contrib/section_headers/browser/sectionHeaders.ts (220 lines)
// against the official-tree absence of sectionHeaders.test.ts: the truth in
// tool/ts2dart/batch869_truth.json was recorded by driving the real TypeScript
// SectionHeaderDetector (real findSectionHeaders / TextModel / RunOnceScheduler)
// — every expected value below comes from that recording, never hand-written.
//
// Harness fakes mirror EXACTLY the surfaces the TS spike provided:
//   - fake editor (getOption / hasModel / getModel / decorations collection /
//     changeDecorations / five change events)
//   - fake model (line text + token types + version, implementing
//     ISectionHeaderFinderTarget so the REAL Dart findSectionHeaders runs)
//   - fake language configuration service (comments `//`, folding `#region`)
//   - fake worker delegating to the REAL Dart findSectionHeaders, with the
//     optional deferred-completion mode used by the stale-version case.
//
// truth md5 = 432a5306134db0b751dca7ed0669f63b
// ---------------------------------------------------------------------------

// ignore_for_file: avoid_print

import 'dart:async' show Completer;
import 'dart:convert' show jsonEncode;

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/src/monaco/base/common/event.dart'
    show Emitter, Event;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/editor/common/config/editor_options.dart'
    show EditorOption;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show IRange;
import 'package:semi_design_flutter/src/monaco/editor/common/encoded_token_attributes.dart'
    show StandardTokenType;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language_configuration.dart'
    show CommentRule, FoldingMarkers, FoldingRules, LanguageConfiguration;
import 'package:semi_design_flutter/src/monaco/editor/common/languages/language_configuration_registry.dart'
    show
        ILanguageConfigurationServiceForRegistry,
        LanguageConfigurationServiceChangeEvent,
        ResolvedLanguageConfiguration;
import 'package:semi_design_flutter/src/monaco/editor/common/model/text_model.dart'
    show
        IModelDeltaDecoration,
        ModelDecorationMinimapOptions,
        ModelDecorationOptions;
import 'package:semi_design_flutter/src/monaco/editor/common/services/find_section_headers.dart'
    as fsh
    show
        FindSectionHeaderOptions,
        ISectionHeaderFinderTarget,
        SectionHeader,
        findSectionHeaders;
import 'package:semi_design_flutter/src/monaco/editor/contrib/section_headers/browser/section_headers.dart'
    show SectionHeaderDetector;
import 'package:semi_design_flutter/src/monaco/editor/contrib/section_headers/test/browser/section_headers.test.dart'
    as mirror;

// ---------------------------------------------------------------------------
// Harness
// ---------------------------------------------------------------------------

class _Rec {
  final List<Map<String, Object?>> decorationCalls = <Map<String, Object?>>[];
  int collectionClears = 0;
  final List<Map<String, Object?>> workerCalls = <Map<String, Object?>>[];
}

class _FakeLineTokens {
  _FakeLineTokens(String line)
      : _tokenType = line.trimLeft().startsWith('//')
            ? StandardTokenType.comment
            : StandardTokenType.other;

  final int _tokenType;

  int findTokenIndexAtOffset(int offset) => 0;

  int getStandardTokenType(int tokenIndex) => _tokenType;

  String getLanguageId(int tokenIndex) => 'sectionTest';
}

class _FakeTokenization {
  _FakeTokenization(this.model);

  final _FakeModel model;

  _FakeLineTokens getLineTokens(int lineNumber) =>
      _FakeLineTokens(model.getLineContent(lineNumber));
}

class _FakeModel implements fsh.ISectionHeaderFinderTarget {
  _FakeModel(String text) : _lines = text.split('\n');

  List<String> _lines;
  int _version = 1;
  bool _disposed = false;

  Object get uri => 'file:///section.txt';

  Object get tokenization => _FakeTokenization(this);

  @override
  int getLineCount() => _lines.length;

  @override
  String getLineContent(int lineNumber) => _lines[lineNumber - 1];

  String getLanguageId() => 'sectionTest';

  bool isModelDisposed() => _disposed;

  bool isTooLargeForSyncing() => false;

  int getVersionId() => _version;

  Object validateRange(Object range) => range;

  String getLanguageIdAtPosition(int lineNumber, int column) => 'sectionTest';

  void setValue(String text) {
    _lines = text.split('\n');
    _version++;
  }

  void dispose() {
    _disposed = true;
  }
}

class _FakeLanguageConfigurationService
    implements ILanguageConfigurationServiceForRegistry {
  _FakeLanguageConfigurationService()
      : _config = ResolvedLanguageConfiguration(
          'sectionTest',
          LanguageConfiguration(
            comments: CommentRule(
              lineComment: '//',
              blockComment: <String>['/*', '*/'],
            ),
            folding: FoldingRules(
              markers: FoldingMarkers(
                start: RegExp(r'^\s*\/\/\s*#region\b'),
                end: RegExp(r'^\s*\/\/\s*#endregion\b'),
              ),
            ),
          ),
        );

  final ResolvedLanguageConfiguration _config;
  final Emitter<LanguageConfigurationServiceChangeEvent> _onDidChange =
      Emitter<LanguageConfigurationServiceChangeEvent>();

  @override
  Event<LanguageConfigurationServiceChangeEvent> get onDidChange =>
      _onDidChange.event;

  @override
  IDisposable registerConfiguration(String languageId,
      LanguageConfiguration configuration, [int? priority]) {
    throw UnimplementedError();
  }

  @override
  ResolvedLanguageConfiguration getLanguageConfiguration(String languageId) =>
      _config;
}

class _FakeDecorationsCollection {
  _FakeDecorationsCollection(this.rec);

  final _Rec rec;

  void clear() {
    rec.collectionClears++;
  }
}

class _FakeDecorationAccessor {
  _FakeDecorationAccessor(this.editor);

  final _FakeEditor editor;

  List<Object?> deltaDecorations(Object? oldDecorations, Object? newDecorations) {
    final List<Object?> olds =
        oldDecorations == null ? <Object?>[] : (oldDecorations as List).cast<Object?>();
    final List<Object?> news = (newDecorations as List).cast<Object?>();
    final List<Object?> ids = news.map((Object? _) {
      editor.decorationSeq++;
      return 'dec${editor.decorationSeq}';
    }).toList();
    editor.rec.decorationCalls.add(<String, Object?>{
      'oldDecorations': olds,
      'newDecorations': news.map(_decorationFingerprint).toList(),
      'newIds': ids,
    });
    return ids;
  }
}

class _FakeMinimapOptions {
  _FakeMinimapOptions({
    required this.showMarkSectionHeaders,
    required this.showRegionSectionHeaders,
    required this.markSectionHeaderRegex,
  });

  final bool showMarkSectionHeaders;
  final bool showRegionSectionHeaders;
  final String markSectionHeaderRegex;
}

class _FakeEditor {
  _FakeEditor(this.model, this.minimap, this.rec);

  final Object? model;
  final Object minimap;
  final _Rec rec;
  int decorationSeq = 0;

  final Emitter<dynamic> _onDidChangeModelEmitter = Emitter<dynamic>();
  final Emitter<dynamic> _onDidChangeModelLanguageEmitter = Emitter<dynamic>();
  final Emitter<dynamic> _onDidChangeConfigurationEmitter = Emitter<dynamic>();
  final Emitter<dynamic> _onDidChangeModelContentEmitter = Emitter<dynamic>();
  final Emitter<dynamic> _onDidChangeModelTokensEmitter = Emitter<dynamic>();

  late final Event<dynamic> onDidChangeModel = _onDidChangeModelEmitter.event;
  late final Event<dynamic> onDidChangeModelLanguage =
      _onDidChangeModelLanguageEmitter.event;
  late final Event<dynamic> onDidChangeConfiguration =
      _onDidChangeConfigurationEmitter.event;
  late final Event<dynamic> onDidChangeModelContent =
      _onDidChangeModelContentEmitter.event;
  late final Event<dynamic> onDidChangeModelTokens =
      _onDidChangeModelTokensEmitter.event;

  Object? getOption(Object option) {
    if (option == EditorOption.minimap) {
      return minimap;
    }
    throw StateError('unexpected option $option');
  }

  bool hasModel() => model != null;

  Object? getModel() => model;

  Object createDecorationsCollection() => _FakeDecorationsCollection(rec);

  Object? changeDecorations(dynamic callback) {
    return callback(_FakeDecorationAccessor(this));
  }

  void emit(String eventName) {
    switch (eventName) {
      case 'onDidChangeModel':
        _onDidChangeModelEmitter.fire(<String, Object?>{});
        break;
      case 'onDidChangeModelLanguage':
        _onDidChangeModelLanguageEmitter.fire(<String, Object?>{});
        break;
      case 'onDidChangeConfiguration':
        _onDidChangeConfigurationEmitter.fire(<String, Object?>{});
        break;
      case 'onDidChangeModelContent':
        _onDidChangeModelContentEmitter.fire(<String, Object?>{});
        break;
      case 'onDidChangeModelTokens':
        _onDidChangeModelTokensEmitter.fire(<String, Object?>{});
        break;
      default:
        throw StateError('unknown event $eventName');
    }
  }
}

class _FakeWorker {
  _FakeWorker(this.rec, this.model, this.deferWorker);

  final _Rec rec;
  final _FakeModel model;
  final bool deferWorker;

  Completer<Object?>? _deferred;
  List<fsh.SectionHeader>? _deferredHeaders;

  Future<Object?> findSectionHeaders(Object uri, Object options) {
    final fsh.FindSectionHeaderOptions sectionOptions =
        options as fsh.FindSectionHeaderOptions;
    rec.workerCalls.add(_optionsFingerprint(sectionOptions));
    final List<fsh.SectionHeader> headers =
        fsh.findSectionHeaders(model, sectionOptions);
    if (!deferWorker) {
      return Future<Object?>.value(headers);
    }
    final Completer<Object?> completer = Completer<Object?>();
    _deferred = completer;
    _deferredHeaders = headers;
    return completer.future;
  }

  void resolveDeferred() {
    final Completer<Object?>? completer = _deferred;
    if (completer != null) {
      _deferred = null;
      completer.complete(_deferredHeaders);
    }
  }
}

// ---------------------------------------------------------------------------
// Fingerprints — must match tool/ts2dart/_batch869_truth.cjs byte semantics.
// ---------------------------------------------------------------------------

Map<String, Object?> _decorationFingerprint(Object? raw) {
  final IModelDeltaDecoration decoration = raw! as IModelDeltaDecoration;
  final ModelDecorationOptions options =
      decoration.options as ModelDecorationOptions;
  final IRange range = decoration.range;
  final ModelDecorationMinimapOptions? minimap = options.minimap;
  return <String, Object?>{
    'range': <String, Object?>{
      'startLineNumber': range.startLineNumber,
      'startColumn': range.startColumn,
      'endLineNumber': range.endLineNumber,
      'endColumn': range.endColumn,
    },
    'description': options.description,
    'stickiness': options.stickiness,
    'collapseOnReplaceEdit': options.collapseOnReplaceEdit,
    'minimap': minimap == null
        ? null
        : <String, Object?>{
            'color': minimap.color,
            'position': minimap.position,
            'sectionHeaderStyle': minimap.sectionHeaderStyle,
            'sectionHeaderText': minimap.sectionHeaderText,
          },
  };
}

Map<String, Object?> _optionsFingerprint(fsh.FindSectionHeaderOptions options) {
  final FoldingMarkers? markers = options.foldingRules?.markers;
  return <String, Object?>{
    'findRegionSectionHeaders': options.findRegionSectionHeaders,
    'findMarkSectionHeaders': options.findMarkSectionHeaders,
    'markSectionHeaderRegex': options.markSectionHeaderRegex,
    'blockCommentStartToken': options.blockCommentStartToken,
    'blockCommentEndToken': options.blockCommentEndToken,
    'foldingStart': markers?.start.pattern,
    'foldingEnd': markers?.end.pattern,
  };
}

Map<String, Object?> _occurrencesOf(SectionHeaderDetector detector) {
  final List<String> keys = detector.currentOccurrences.keys.toList()..sort();
  final Map<String, Object?> out = <String, Object?>{};
  for (final String key in keys) {
    final dynamic occurrence = detector.currentOccurrences[key];
    final fsh.SectionHeader header =
        occurrence.sectionHeader as fsh.SectionHeader;
    out[occurrence.decorationId as String] = <String, Object?>{
      'range': <String, Object?>{
        'startLineNumber': header.range.startLineNumber,
        'startColumn': header.range.startColumn,
        'endLineNumber': header.range.endLineNumber,
        'endColumn': header.range.endColumn,
      },
      'text': header.text,
      'hasSeparatorLine': header.hasSeparatorLine,
      'shouldBeInComments': header.shouldBeInComments,
    };
  }
  return out;
}

Object? _canonical(Object? value) {
  if (value is Map) {
    final List<String> keys =
        value.keys.map((dynamic k) => k.toString()).toList()..sort();
    return <String, Object?>{
      for (final String key in keys) key: _canonical(value[key]),
    };
  }
  if (value is List) {
    return value.map(_canonical).toList();
  }
  return value;
}

String _json(Object? value) => jsonEncode(_canonical(value));

_FakeMinimapOptions _minimapFor(String key) {
  switch (key) {
    case 'off':
      return _FakeMinimapOptions(
        showMarkSectionHeaders: false,
        showRegionSectionHeaders: false,
        markSectionHeaderRegex: r'MARK:\s*(?<label>.*)$',
      );
    case 'region':
      return _FakeMinimapOptions(
        showMarkSectionHeaders: false,
        showRegionSectionHeaders: true,
        markSectionHeaderRegex: r'MARK:\s*(?<label>.*)$',
      );
    default:
      return _FakeMinimapOptions(
        showMarkSectionHeaders: true,
        showRegionSectionHeaders: false,
        markSectionHeaderRegex: r'MARK:\s*(?<label>.*)$',
      );
  }
}

void _runCase(mirror.SectionHeadersMirrorCase testCase) {
  FakeAsync().run((FakeAsync async) {
    final _Rec rec = _Rec();
    final _FakeModel model = _FakeModel(testCase.text);
    final _FakeEditor editor =
        _FakeEditor(model, _minimapFor(testCase.minimapKey), rec);
    final _FakeLanguageConfigurationService languageConfigurationService =
        _FakeLanguageConfigurationService();
    final _FakeWorker worker = _FakeWorker(rec, model, testCase.deferWorker);
    final SectionHeaderDetector detector =
        SectionHeaderDetector(editor, languageConfigurationService, worker);

    int checkpointIndex = 0;
    int decorationCursor = 0;
    int workerCursor = 0;

    for (final mirror.SectionHeadersStep step in testCase.steps) {
      switch (step.op) {
        case 'elapse':
          async.elapse(Duration(milliseconds: step.ms));
          async.flushMicrotasks();
          break;
        case 'checkpoint':
          final mirror.SectionHeadersCheckpoint expected =
              testCase.checkpoints[checkpointIndex++];
          final String where = '${testCase.name} / ${step.name}';
          expect(detector.computeSectionHeaders.isScheduled(),
              expected.scheduled,
              reason: '$where: scheduled');
          expect(
              _json(rec.decorationCalls.sublist(decorationCursor)),
              _json(expected.decorationCalls),
              reason: '$where: decorationCalls');
          decorationCursor = rec.decorationCalls.length;
          expect(_json(_occurrencesOf(detector)), _json(expected.occurrences),
              reason: '$where: occurrences');
          expect(rec.collectionClears, expected.collectionClears,
              reason: '$where: collectionClears');
          expect(_json(rec.workerCalls.sublist(workerCursor)),
              _json(expected.workerCalls),
              reason: '$where: workerCalls');
          workerCursor = rec.workerCalls.length;
          break;
        case 'emit':
          editor.emit(step.event);
          break;
        case 'setValue':
          model.setValue(step.text);
          break;
        case 'resolveDeferred':
          worker.resolveDeferred();
          break;
        case 'dispose':
          detector.dispose();
          break;
        default:
          throw StateError('unknown step ${step.op}');
      }
    }

    expect(checkpointIndex, testCase.checkpoints.length,
        reason: '${testCase.name}: checkpoint count');
    detector.dispose();
    model.dispose();
  });
}

void main() {
  test('batch869 truth table is pinned', () {
    expect(mirror.batch869TruthMd5, '432a5306134db0b751dca7ed0669f63b');
    expect(mirror.sectionHeadersCases.length, 8);
  });

  for (final mirror.SectionHeadersMirrorCase testCase
      in mirror.sectionHeadersCases) {
    test('batch869 replay: ${testCase.name}', () {
      _runCase(testCase);
    });
  }
}
