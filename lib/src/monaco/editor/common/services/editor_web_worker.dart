// 1:1 port of vscode/src/vs/editor/common/services/editorWebWorker.ts
// @bfbf12b (608 lines). Translated 1:1; no semantics were changed.
//
// Port notes / Dart-side adaptations:
//   * `DiffAlgorithmName` is the erased `String` typedef from editorWorker.dart.
//   * `IDiffComputationResult` is declared here: `editorWorker.ts` declares it,
//     but the earlier `editorWorker.dart` port (which predates any consumer)
//     only kept the interfaces actually used at that time. The shape is 1:1.
//   * `protected _getModel` -> public `getModel` and
//     `protected _resolveLinesDiffComputer` -> public
//     `resolveLinesDiffComputer`: Dart privacy is library-wide, so the official
//     `SlowBackendWorker` test subclass could not override / call them otherwise.
//     `$computeDiff` resolves through the (overridable) instance method exactly
//     like the TS source does.
//   * The official tests stub
//     `DefaultLinesDiffComputer.prototype.computeDiff[WithRawChanges]` with
//     sinon; Dart cannot patch prototypes. `defaultLinesDiffComputerFactory`
//     below is the swappable seam used by `resolveLinesDiffComputer` and by the
//     `computeRawChanges` path in `computeStringDiffWithMetadata`. It defaults
//     to `linesDiffComputers.getDefault()`, i.e. exactly the TS behaviour.
//   * `TextEdit` (languages.dart) is read-only in Dart, while the TS merge step
//     mutates the sorted edit objects (`edits[i].range = ...; edits[i].text +=
//     ...`). The port copies the inputs into mutable local carriers first; the
//     returned edits are identical (the TS side-effects on the caller's literal
//     objects are not observed by the official tests).
//   * `RegExp` word definitions use the ported `WordDefinition` carrier
//     (wordHelper.dart), which reproduces JS' stateful global `exec` loop.
//   * `IUnicodeHighlightsResult` lives in editorWorker.dart; the ported
//     UnicodeTextModelHighlighter carries a local copy (it was ported first), so
//     the result is converted field-for-field.
//   * `typeof importScripts === 'function'` has no Dart analogue (no global
//     worker bootstrap in this port); the `monaco` base-API assignment is only
//     reachable inside a Web Worker in the source.
import 'dart:async' show FutureOr;

import '../../../base/common/diff/diff.dart' show stringDiff;
import '../../../base/common/errors.dart' show BugIndicatingError;
import '../../../base/common/lifecycle.dart' show IDisposable;
import '../../../base/common/stopwatch.dart' show StopWatch;
import '../../../base/common/strings.dart' show isHighSurrogate;
import '../../../base/common/uri.dart' show URI;
import '../core/edits/string_edit.dart'
    show ISerializedStringReplacement, StringEdit;
import '../core/edits/text_edit.dart' as coreEdits;
import '../core/position.dart' show IPosition, Position;
import '../core/range.dart' show IRange, Range;
import '../core/text/abstract_text.dart' show StringText;
import '../core/text/position_to_offset.dart' show ensureDependenciesAreSet;
import '../core/word_helper.dart' show IWordAtPosition, WordDefinition;
import '../diff/default_lines_diff_computer/default_lines_diff_computer.dart'
    show DefaultLinesDiffComputer;
import '../diff/document_diff_provider.dart'
    show IDocumentDiffProviderOptions;
import '../diff/legacy_lines_diff_computer.dart'
    show DiffComputer, IDiffComputerOpts, LineChange;
import '../diff/lines_diff_computer.dart'
    show ILinesDiffComputer, ILinesDiffComputerOptions, LinesDiff, MovedText;
import '../diff/lines_diff_computers.dart' show linesDiffComputers;
import '../diff/lines_diff_with_fallback.dart'
    show
        ILinesDiffWithFallback,
        LinesDiffWithFallbackComputer,
        resolveLinesDiffComputerWithFallback;
import '../diff/range_mapping.dart'
    show DetailedLineRangeMapping, RangeMapping;
import '../languages.dart' show TextEdit;
import '../languages/default_document_colors_computer.dart'
    show IColorInformation, computeDefaultDocumentColors;
import '../languages/link_computer.dart' show ILink, computeLinks;
import '../languages/supports/inplace_replace_support.dart'
    show BasicInplaceReplace, IInplaceReplaceSupportResult;
import '../model/mirror_text_model.dart'
    show IModelChangedEvent, IMirrorTextModel;
import './find_section_headers.dart'
    show FindSectionHeaderOptions, SectionHeader, findSectionHeaders;
import 'text_model_sync/text_model_sync.impl.dart'
    show ICommonModel, WorkerTextModelSyncServer;
import 'text_model_sync/text_model_sync.protocol.dart'
    show IRawModelData, IWorkerTextModelSyncChannelServer;
import './unicode_text_model_highlighter.dart' as unicode;
import './editor_worker.dart'
    show
        DiffAlgorithmName,
        ICharChange,
        ILineChange,
        IStringDiffOptions,
        IStringEditFromDiff,
        ITextMove,
        IUnicodeHighlightsResult;

/// 1:1: `export interface IMirrorModel extends IMirrorTextModel`
abstract class IMirrorModel implements IMirrorTextModel {
  URI get uri;
  @override
  int get version;
  String getValue();
}

/// 1:1: `export interface IWorkerContext<H = {}>`
abstract class IWorkerContext<H> {
  H get host;
  List<IMirrorModel> getMirrorModels();
}

/// 1:1: `export interface IWordRange`
abstract class IWordRange {
  int get start;
  int get end;
}

/// 1:1: `export interface IDiffComputationResult` (source: editorWorker.ts).
class IDiffComputationResult {
  IDiffComputationResult({
    required this.quitEarly,
    required this.changes,
    required this.identical,
    required this.moves,
    this.validity,
    this.fallback,
  });

  final bool quitEarly;
  final List<ILineChange> changes;
  final bool identical;
  final List<ITextMove> moves;

  /// Only set if verification was requested.
  final String? validity;

  /// Set if the result of the built-in algorithm was used instead.
  final String? fallback;
}

/// Swappable factory for the built-in `advanced` diff computer. The official
/// tests replace this with a subclass (their `sinon.stub` on
/// `DefaultLinesDiffComputer.prototype`).
DefaultLinesDiffComputer Function() defaultLinesDiffComputerFactory =
    () => linesDiffComputers.getDefault() as DefaultLinesDiffComputer;

/// 1:1: `export class EditorWorker implements IDisposable,
/// IWorkerTextModelSyncChannelServer, IWebWorkerServerRequestHandler`
///
/// `IWebWorkerServerRequestHandler` is a marker typedef (`Object`) in the Dart
/// port, so it cannot be implemented nominally; all request handlers below keep
/// the source names.
class EditorWorker implements IDisposable, IWorkerTextModelSyncChannelServer {
  final WorkerTextModelSyncServer _workerTextModelSyncServer =
      WorkerTextModelSyncServer();

  final Object? _foreignModule;

  EditorWorker([this._foreignModule = null]);

  @override
  void dispose() {}

  Future<String> $ping() async {
    return 'pong';
  }

  /// Source: `protected _getModel` — public so subclasses outside this library
  /// can call it (see the official `WorkerWithModels.getModel` helper).
  ICommonModel? getModel(String uri) {
    return _workerTextModelSyncServer.getModel(uri);
  }

  List<ICommonModel> getModels() {
    return _workerTextModelSyncServer.getModels();
  }

  @override
  void acceptNewModel(IRawModelData data) => this.$acceptNewModel(data);

  void $acceptNewModel(IRawModelData data) {
    _workerTextModelSyncServer.$acceptNewModel(data);
  }

  @override
  void acceptModelChanged(String strURL, IModelChangedEvent e) =>
      this.$acceptModelChanged(strURL, e);

  void $acceptModelChanged(String uri, IModelChangedEvent e) {
    _workerTextModelSyncServer.$acceptModelChanged(uri, e);
  }

  @override
  void acceptRemovedModel(String strURL) => this.$acceptRemovedModel(strURL);

  void $acceptRemovedModel(String uri) {
    _workerTextModelSyncServer.$acceptRemovedModel(uri);
  }

  Future<IUnicodeHighlightsResult> $computeUnicodeHighlights(
      String url, unicode.UnicodeHighlighterOptions options,
      [IRange? range]) async {
    final ICommonModel? model = getModel(url);
    if (model == null) {
      return IUnicodeHighlightsResult(
        ranges: <IRange>[],
        hasMore: false,
        ambiguousCharacterCount: 0,
        invisibleCharacterCount: 0,
        nonBasicAsciiCharacterCount: 0,
      );
    }
    final unicode.IUnicodeHighlightsResult local =
        unicode.UnicodeTextModelHighlighter.computeUnicodeHighlights(
            _UnicodeCharacterSearcherTargetAdapter(model), options, range);
    return IUnicodeHighlightsResult(
      ranges: local.ranges,
      hasMore: local.hasMore,
      nonBasicAsciiCharacterCount: local.nonBasicAsciiCharacterCount,
      invisibleCharacterCount: local.invisibleCharacterCount,
      ambiguousCharacterCount: local.ambiguousCharacterCount,
    );
  }

  Future<List<SectionHeader>> $findSectionHeaders(
      String url, FindSectionHeaderOptions options) async {
    final ICommonModel? model = getModel(url);
    if (model == null) {
      return <SectionHeader>[];
    }
    return findSectionHeaders(model, options);
  }

  // ---- BEGIN diff -----------------------------------------------------------

  Future<IDiffComputationResult?> $computeDiff(
      String originalUrl, String modifiedUrl,
      IDocumentDiffProviderOptions options, DiffAlgorithmName algorithm,
      [bool verify = false]) async {
    final ICommonModel? original = getModel(originalUrl);
    final ICommonModel? modified = getModel(modifiedUrl);
    if (original == null || modified == null) {
      return null;
    }

    final LinesDiffWithFallbackComputer computeDiff =
        await resolveLinesDiffComputerWithFallback(
            algorithm, (DiffAlgorithmName a) => this.resolveLinesDiffComputer(a));
    // Read the models only after the await, so the diff and the identity check
    // below see the same model state.
    final ILinesDiffComputerOptions diffOptions = ILinesDiffComputerOptions(
      ignoreTrimWhitespace: options.ignoreTrimWhitespace,
      maxComputationTimeMs: options.maxComputationTimeMs,
      computeMoves: options.computeMoves,
      extendToSubwords: options.extendToSubwords,
    );
    final ILinesDiffWithFallback computed = computeDiff(
        original.getLinesContent(),
        modified.getLinesContent(),
        diffOptions,
        verify);
    return EditorWorker._toDiffComputationResult(original, modified, computed);
  }

  /// Source: `protected _resolveLinesDiffComputer` — public so the official
  /// `SlowBackendWorker` override is possible (see file header).
  FutureOr<ILinesDiffComputer> resolveLinesDiffComputer(
      DiffAlgorithmName algorithm) {
    return _resolveLinesDiffComputerTopLevel(algorithm);
  }

  static IDiffComputationResult _toDiffComputationResult(
      ICommonModel originalTextModel,
      ICommonModel modifiedTextModel,
      ILinesDiffWithFallback computed) {
    final LinesDiff result = computed.result;
    final String? validity = computed.validity;
    final String? fallback = computed.fallback;

    final bool identical = (result.changes.isNotEmpty
        ? false
        : EditorWorker._modelsAreIdentical(
            originalTextModel, modifiedTextModel));

    List<ILineChange> getLineChanges(
        List<DetailedLineRangeMapping> changes) {
      return changes.map<ILineChange>((DetailedLineRangeMapping m) => (
            m.original.startLineNumber,
            m.original.endLineNumberExclusive,
            m.modified.startLineNumber,
            m.modified.endLineNumberExclusive,
            m.innerChanges?.map<ICharChange>((RangeMapping r) => (
                  r.originalRange.startLineNumber,
                  r.originalRange.startColumn,
                  r.originalRange.endLineNumber,
                  r.originalRange.endColumn,
                  r.modifiedRange.startLineNumber,
                  r.modifiedRange.startColumn,
                  r.modifiedRange.endLineNumber,
                  r.modifiedRange.endColumn,
                )).toList(),
          )).toList();
    }

    return IDiffComputationResult(
      identical: identical,
      quitEarly: result.hitTimeout,
      validity: validity,
      fallback: fallback,
      changes: getLineChanges(result.changes),
      moves: result.moves.map<ITextMove>((MovedText m) => (
            m.lineRangeMapping.original.startLineNumber,
            m.lineRangeMapping.original.endLineNumberExclusive,
            m.lineRangeMapping.modified.startLineNumber,
            m.lineRangeMapping.modified.endLineNumberExclusive,
            getLineChanges(m.changes),
          )).toList(),
    );
  }

  static bool _modelsAreIdentical(
      ICommonModel original, ICommonModel modified) {
    final int originalLineCount = original.getLineCount();
    final int modifiedLineCount = modified.getLineCount();
    if (originalLineCount != modifiedLineCount) {
      return false;
    }
    for (int line = 1; line <= originalLineCount; line++) {
      final String originalLine = original.getLineContent(line);
      final String modifiedLine = modified.getLineContent(line);
      if (originalLine != modifiedLine) {
        return false;
      }
    }
    return true;
  }

  Future<List<LineChange>?> $computeDirtyDiff(
      String originalUrl, String modifiedUrl, bool ignoreTrimWhitespace) async {
    final ICommonModel? original = getModel(originalUrl);
    final ICommonModel? modified = getModel(modifiedUrl);
    if (original == null || modified == null) {
      return null;
    }

    final List<String> originalLines = original.getLinesContent();
    final List<String> modifiedLines = modified.getLinesContent();
    final DiffComputer diffComputer = DiffComputer(
        originalLines,
        modifiedLines,
        IDiffComputerOpts(
          shouldComputeCharChanges: false,
          shouldPostProcessCharChanges: false,
          shouldIgnoreTrimWhitespace: ignoreTrimWhitespace,
          shouldMakePrettyDiff: true,
          maxComputationTime: 1000,
        ));
    return diffComputer.computeDiff().changes;
  }

  Future<({List<ISerializedStringReplacement> edit, bool isCoarse})>
      $computeStringDiff(String original, String modified,
          IStringDiffOptions options, DiffAlgorithmName algorithm) async {
    final IStringEditFromDiff result = await computeStringDiffWithMetadata(
        original, modified, options, algorithm);
    return (
      edit: (result.edit as StringEdit).toJson(),
      isCoarse: result.isCoarse,
    );
  }

  // ---- END diff -------------------------------------------------------------

  // ---- BEGIN minimal edits --------------------------------------------------

  static const int _diffLimit = 100000;

  Future<List<TextEdit>> $computeMoreMinimalEdits(
      String modelUrl, List<TextEdit> edits, bool pretty) async {
    final ICommonModel? model = getModel(modelUrl);
    if (model == null) {
      return edits;
    }

    final List<TextEdit> result = <TextEdit>[];
    int? lastEol;

    final List<_MutableTextEdit> sorted = edits
        .map<_MutableTextEdit>((TextEdit e) => _MutableTextEdit(
            Range.lift(e.range) ?? e.range, e.text, e.eol))
        .toList();
    sorted.sort((_MutableTextEdit a, _MutableTextEdit b) {
      // `range` is non-null in the Dart TextEdit contract; the source's
      // `a.range ? ... : 1` branch (eol-only edits last) is unreachable here.
      return Range.compareRangesUsingStarts(a.range, b.range);
    });

    // merge adjacent edits
    int writeIndex = 0;
    for (int readIndex = 1; readIndex < sorted.length; readIndex++) {
      if (Range.getEndPositionStatic(sorted[writeIndex].range)
          .equals(Range.getStartPositionStatic(sorted[readIndex].range))) {
        sorted[writeIndex].range = Range.fromPositions(
            Range.getStartPositionStatic(sorted[writeIndex].range),
            end: Range.getEndPositionStatic(sorted[readIndex].range));
        sorted[writeIndex].text += sorted[readIndex].text;
      } else {
        writeIndex++;
        sorted[writeIndex] = sorted[readIndex];
      }
    }
    sorted.length = writeIndex + 1;

    for (final _MutableTextEdit edit in sorted) {
      final IRange range = edit.range;
      String text = edit.text;
      final int? eol = edit.eol;

      if (eol != null) {
        lastEol = eol;
      }

      if (Range.isEmptyStatic(range) && text.isEmpty) {
        // empty change
        continue;
      }

      final String original = model.getValueInRange(range);
      text = text.replaceAll(RegExp(r'\r\n|\n|\r'), model.eol);

      if (original == text) {
        // noop
        continue;
      }

      // make sure diff won't take too long
      if ((text.length > original.length ? text.length : original.length) >
          EditorWorker._diffLimit) {
        result.add(_MutableTextEdit(range, text, null));
        continue;
      }

      // compute diff between original and edit.text
      final List<dynamic> changes = stringDiff(original, text, pretty);
      final int editOffset =
          model.offsetAt(Range.lift(range)!.getStartPosition());
      final List<TextEdit> newEdits = <TextEdit>[];
      bool useOriginalEdit = false;

      for (final dynamic change in changes) {
        final int originalEnd =
            (change.originalStart as int) + (change.originalLength as int);
        final IPosition start = model
            .positionAt(editOffset + (change.originalStart as int));
        final IPosition end = model.positionAt(editOffset + originalEnd);
        final String startLineContent =
            model.getLineContent(start.lineNumber);
        final String endLineContent = model.getLineContent(end.lineNumber);
        final bool startFollowsHighSurrogate = start.column > 1 &&
            isHighSurrogate(startLineContent.codeUnitAt(start.column - 2));
        final bool endFollowsHighSurrogate = end.column > 1 &&
            end.column <= endLineContent.length &&
            isHighSurrogate(endLineContent.codeUnitAt(end.column - 2));
        if (startFollowsHighSurrogate || endFollowsHighSurrogate) {
          useOriginalEdit = true;
          break;
        }

        final TextEdit newEdit = _MutableTextEdit(
          Range(start.lineNumber, start.column, end.lineNumber, end.column),
          text.substring((change.modifiedStart as int),
              (change.modifiedStart as int) + (change.modifiedLength as int)),
          null,
        );

        if (model.getValueInRange(newEdit.range) != newEdit.text) {
          newEdits.add(newEdit);
        }
      }

      if (useOriginalEdit) {
        result.add(_MutableTextEdit(range, text, null));
      } else {
        result.addAll(newEdits);
      }
    }

    if (lastEol != null) {
      result.add(_MutableTextEdit(
          Range(0, 0, 0, 0), '', lastEol));
    }

    return result;
  }

  List<TextEdit> $computeHumanReadableDiff(String modelUrl,
      List<TextEdit> edits, ILinesDiffComputerOptions options) {
    final ICommonModel? model = getModel(modelUrl);
    if (model == null) {
      return edits;
    }

    final List<TextEdit> result = <TextEdit>[];
    int? lastEol;

    final List<_MutableTextEdit> sorted = edits
        .map<_MutableTextEdit>((TextEdit e) => _MutableTextEdit(
            Range.lift(e.range) ?? e.range, e.text, e.eol))
        .toList();
    sorted.sort((_MutableTextEdit a, _MutableTextEdit b) {
      // `range` is non-null in the Dart TextEdit contract; the source's
      // `a.range ? ... : 1` branch (eol-only edits last) is unreachable here.
      return Range.compareRangesUsingStarts(a.range, b.range);
    });

    for (final _MutableTextEdit edit in sorted) {
      final IRange range = edit.range;
      String text = edit.text;
      final int? eol = edit.eol;

      if (eol != null) {
        lastEol = eol;
      }

      if (Range.isEmptyStatic(range) && text.isEmpty) {
        // empty change
        continue;
      }

      final String original = model.getValueInRange(range);
      text = text.replaceAll(RegExp(r'\r\n|\n|\r'), model.eol);

      if (original == text) {
        // noop
        continue;
      }

      // make sure diff won't take too long
      if ((text.length > original.length ? text.length : original.length) >
          EditorWorker._diffLimit) {
        result.add(_MutableTextEdit(range, text, null));
        continue;
      }

      // compute diff between original and edit.text

      final List<String> originalLines =
          original.split(RegExp(r'\r\n|\n|\r'));
      final List<String> modifiedLines = text.split(RegExp(r'\r\n|\n|\r'));

      final LinesDiff diff = linesDiffComputers
          .getDefault()
          .computeDiff(originalLines, modifiedLines, options);

      final IPosition start = Range.lift(range)!.getStartPosition();

      IPosition addPositions(IPosition pos1, IPosition pos2) {
        return Position(
          pos1.lineNumber + pos2.lineNumber - 1,
          pos2.lineNumber == 1
              ? pos1.column + pos2.column - 1
              : pos2.column,
        );
      }

      List<String> getText(List<String> lines, Range range) {
        final List<String> result = <String>[];
        for (int i = range.startLineNumber; i <= range.endLineNumber; i++) {
          final String line = lines[i - 1];
          if (i == range.startLineNumber && i == range.endLineNumber) {
            result.add(
                line.substring(range.startColumn - 1, range.endColumn - 1));
          } else if (i == range.startLineNumber) {
            result.add(line.substring(range.startColumn - 1));
          } else if (i == range.endLineNumber) {
            result.add(line.substring(0, range.endColumn - 1));
          } else {
            result.add(line);
          }
        }
        return result;
      }

      for (final DetailedLineRangeMapping c in diff.changes) {
        if (c.innerChanges != null) {
          for (final RangeMapping x in c.innerChanges!) {
            result.add(_MutableTextEdit(
              Range.fromPositions(
                addPositions(start, x.originalRange.getStartPosition()),
                end: addPositions(
                    start, x.originalRange.getEndPosition()),
              ),
              getText(modifiedLines, x.modifiedRange).join(model.eol),
              null,
            ));
          }
        } else {
          throw BugIndicatingError(
              'The experimental diff algorithm always produces inner changes');
        }
      }
    }

    if (lastEol != null) {
      result.add(_MutableTextEdit(Range(0, 0, 0, 0), '', lastEol));
    }

    return result;
  }

  // ---- END minimal edits -----------------------------------------------------

  Future<List<ILink>?> $computeLinks(String modelUrl) async {
    final ICommonModel? model = getModel(modelUrl);
    if (model == null) {
      return null;
    }

    return computeLinks(model);
  }

  // --- BEGIN default document colors -----------------------------------------

  Future<List<IColorInformation>?> $computeDefaultDocumentColors(
      String modelUrl) async {
    final ICommonModel? model = getModel(modelUrl);
    if (model == null) {
      return null;
    }
    return computeDefaultDocumentColors(model);
  }

  // ---- BEGIN suggest --------------------------------------------------------

  static const int _suggestionsLimit = 10000;

  Future<({List<String> words, num duration})?> $textualSuggest(
      List<String> modelUrls,
      String? leadingWord,
      String wordDef,
      String wordDefFlags) async {
    final StopWatch sw = StopWatch();
    final WordDefinition wordDefRegExp =
        _wordDefinitionFromFlags(wordDef, wordDefFlags);
    final Set<String> seen = <String>{};

    outer:
    for (final String url in modelUrls) {
      final ICommonModel? model = getModel(url);
      if (model == null) {
        continue;
      }

      for (final String word in model.words(wordDefRegExp)) {
        if (word == leadingWord || !_jsNumber(word).isNaN) {
          continue;
        }
        seen.add(word);
        if (seen.length > EditorWorker._suggestionsLimit) {
          break outer;
        }
      }
    }

    return (words: seen.toList(), duration: sw.elapsed());
  }

  // ---- END suggest ----------------------------------------------------------

  //#region -- word ranges --

  Future<Map<String, List<IRange>>> $computeWordRanges(String modelUrl,
      IRange range, String wordDef, String wordDefFlags) async {
    final ICommonModel? model = getModel(modelUrl);
    if (model == null) {
      return <String, List<IRange>>{};
    }
    final WordDefinition wordDefRegExp =
        _wordDefinitionFromFlags(wordDef, wordDefFlags);
    final Map<String, List<IRange>> result = <String, List<IRange>>{};
    for (int line = range.startLineNumber; line < range.endLineNumber; line++) {
      final List<IWordAtPosition> words =
          model.getLineWords(line, wordDefRegExp);
      for (final IWordAtPosition word in words) {
        if (!_jsNumber(word.word).isNaN) {
          continue;
        }
        List<IRange>? array = result[word.word];
        if (array == null) {
          array = <IRange>[];
          result[word.word] = array;
        }
        array.add(Range(
          line,
          word.startColumn,
          line,
          word.endColumn,
        ));
      }
    }
    return result;
  }

  //#endregion

  Future<IInplaceReplaceSupportResult?> $navigateValueSet(
      String modelUrl, IRange range, bool up, String wordDef,
      String wordDefFlags) async {
    final ICommonModel? model = getModel(modelUrl);
    if (model == null) {
      return null;
    }

    final WordDefinition wordDefRegExp =
        _wordDefinitionFromFlags(wordDef, wordDefFlags);

    if (range.startColumn == range.endColumn) {
      range = Range(
        range.startLineNumber,
        range.startColumn,
        range.endLineNumber,
        range.endColumn + 1,
      );
    }

    final String selectionText = model.getValueInRange(range);

    final Range? wordRange = model.getWordAtPosition(
        Position(range.startLineNumber, range.startColumn), wordDefRegExp);
    if (wordRange == null) {
      return null;
    }
    final String word = model.getValueInRange(wordRange);
    final IInplaceReplaceSupportResult? result =
        BasicInplaceReplace.INSTANCE
            .navigateValueSet(range, selectionText, wordRange, word, up);
    return result;
  }

  // ---- BEGIN foreign module support -----------------------------------------

  // foreign method request
  Future<Object?> $fmr(String method, List<Object?> args) {
    final Object? handler = _member(_foreignModule, method);
    if (handler is! Function) {
      return Future<Object?>.error(
          StateError('Missing requestHandler or method: ' + method));
    }

    return Future<Object?>.sync(() {
      try {
        return Function.apply(handler, args) as Object?;
      } catch (e) {
        return Future<Object?>.error(e);
      }
    });
  }

  // ---- END foreign module support -------------------------------------------
}

/// Dart-only bridge: `ICommonModel` is structurally (not nominally) a
/// `IUnicodeCharacterSearcherTarget` in TS.
class _UnicodeCharacterSearcherTargetAdapter
    implements unicode.IUnicodeCharacterSearcherTarget {
  _UnicodeCharacterSearcherTargetAdapter(this._model);

  final ICommonModel _model;

  @override
  int getLineCount() => _model.getLineCount();

  @override
  String getLineContent(int lineNumber) => _model.getLineContent(lineNumber);
}

/// Mutable `TextEdit` carrier used for the source's in-place sort/merge.
class _MutableTextEdit implements TextEdit {
  _MutableTextEdit(this.range, this.text, this.eol);

  @override
  IRange range;
  @override
  String text;
  @override
  int? eol;
}

/// 1:1: `resolveLinesDiffComputer(algorithm)` (module-private in the source).
FutureOr<ILinesDiffComputer> resolveLinesDiffComputer(
    DiffAlgorithmName algorithm) {
  switch (algorithm) {
    case 'legacy':
      return linesDiffComputers.getLegacy();
    case 'advanced':
      return defaultLinesDiffComputerFactory();
    case 'advanced-external':
      return linesDiffComputers.getAdvancedExternal();
    case 'advanced-wasm':
      return linesDiffComputers.getAdvancedWasm();
  }
  // The TS switch has no default and would return `undefined`; all callers pass
  // one of the four literals.
  throw ArgumentError('Unknown diff algorithm: $algorithm');
}

/// Alias used from [EditorWorker.resolveLinesDiffComputer]: inside the class an
/// unqualified call would bind to the same-named instance method.
final FutureOr<ILinesDiffComputer> Function(DiffAlgorithmName)
    _resolveLinesDiffComputerTopLevel = resolveLinesDiffComputer;

/// 1:1: `export async function computeStringDiff`
Future<StringEdit> computeStringDiff(String original, String modified,
    IStringDiffOptions options, DiffAlgorithmName algorithm) async {
  return (await computeStringDiffWithMetadata(
          original, modified, options, algorithm))
      .edit as StringEdit;
}

/// 1:1: `export async function computeStringDiffWithMetadata`
Future<IStringEditFromDiff> computeStringDiffWithMetadata(
    String original,
    String modified,
    IStringDiffOptions options,
    DiffAlgorithmName algorithm) async {
  ensureDependenciesAreSet();

  final StringText originalText = StringText(original);
  final List<String> originalLines = originalText.getLines();
  final StringText modifiedText = StringText(modified);
  final List<String> modifiedLines = modifiedText.getLines();

  final ILinesDiffComputerOptions diffOptions = ILinesDiffComputerOptions(
    ignoreTrimWhitespace: false,
    maxComputationTimeMs: options.maxComputationTimeMs,
    computeMoves: false,
    extendToSubwords: false,
  );
  if (options.computeRawChanges == true) {
    if (algorithm != 'advanced') {
      throw BugIndicatingError(
          'Raw character changes require the built-in advanced diff algorithm.');
    }
    final ({LinesDiff diff, List<RangeMapping> rawChanges}) result =
        defaultLinesDiffComputerFactory()
            .computeDiffWithRawChanges(originalLines, modifiedLines, diffOptions);
    final StringEdit edit = originalText.getTransformer().getStringEdit(
        coreEdits.TextEdit(result.rawChanges
            .map((RangeMapping change) => change.toTextEdit(modifiedText))
            .toList()));
    return _StringEditFromDiff(edit, result.diff.hitTimeout);
  }

  final ILinesDiffComputer diffAlgorithm =
      await resolveLinesDiffComputer(algorithm);
  final LinesDiff result =
      diffAlgorithm.computeDiff(originalLines, modifiedLines, diffOptions);

  final coreEdits.TextEdit textEdit =
      DetailedLineRangeMapping.toTextEdit(result.changes, modifiedText);
  final StringEdit strEdit =
      originalText.getTransformer().getStringEdit(textEdit);

  return _StringEditFromDiff(strEdit, result.hitTimeout);
}

/// Concrete `IStringEditFromDiff` carrier.
class _StringEditFromDiff implements IStringEditFromDiff {
  _StringEditFromDiff(this.edit, this.isCoarse);

  @override
  final StringEdit edit;

  @override
  final bool isCoarse;
}

/// `RegExp(wordDef, wordDefFlags)` from the source (flags -> Dart RegExp).
WordDefinition _wordDefinitionFromFlags(String source, String flags) {
  return WordDefinition(RegExp(
    source,
    caseSensitive: !flags.contains('i'),
    multiLine: flags.contains('m'),
    dotAll: flags.contains('s'),
    unicode: flags.contains('u'),
  ));
}

/// JS `Number(str)` (enough for the `isNaN(Number(word))` numeric-word filter).
num _jsNumber(String str) {
  final String trimmed = str.trim();
  if (trimmed.isEmpty) {
    return 0;
  }
  return num.tryParse(trimmed) ?? double.nan;
}

Object? _member(Object? target, String name) {
  // JS `target[name]` for the foreign-module lookup (no reflection in Dart).
  if (target is Map) {
    return target[name];
  }
  return null;
}
