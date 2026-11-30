// 1:1 port of vscode/src/vs/editor/common/services/textModelSync/
// textModelSync.impl.ts @bfbf12b (428 lines).
//
// Port notes / Dart-side adaptations (all forced by the language, no semantic
// changes):
//   * `$acceptNewModel` / `$acceptModelChanged` / `$acceptRemovedModel` are the
//     source names. The ported protocol interface (`textModelSync.protocol.dart`)
//     declares them without the `$` prefix, so both spellings exist on
//     `WorkerTextModelSyncServer`: the interface methods forward to the `$`
//     methods (the official test calls `worker.$acceptNewModel`).
//   * `IModelService.getModel` returns the opaque `ITextModelForModelService`
//     carrier, so `_beginModelSync` reads the real `TextModel` members through
//     a `dynamic` view (the TS source relies on the `ITextModel` type).
//   * `MirrorModel` extends `MirrorTextModel` (mirrorTextModel.dart) and reads
//     the base `protected` fields through the Dart-only `mirror*` accessors
//     added to that class (Dart privacy is library-wide).
//   * `RegExp` word definitions are the ported `WordDefinition` carrier
//     (wordHelper.dart), which reproduces JS' stateful global `exec`.
//   * `findMatches` returns `Iterable<RegExpMatch>`; JS mutates `match.index`
//     to an absolute offset. Dart's `RegExpMatch` is immutable, so a small
//     wrapper overrides only `start` / `end` with the absolute offset.
//   * `ICommonModel` additionally declares the structural targets consumed
//     nominally in Dart (`IUnicodeCharacterSearcherTarget`,
//     `ISectionHeaderFinderTarget`); TS typing is structural there.
import '../../../../base/common/async.dart' show IntervalTimer;
import '../../../../base/common/lifecycle.dart' as lifecycle;
import '../../../../base/common/uri.dart' show URI;
import '../../../../base/common/worker/web_worker.dart'
    show IWebWorkerClient, IWebWorkerServer;
import '../../core/position.dart' show IPosition, Position;
import '../../core/range.dart' show IRange, Range;
import '../../core/word_helper.dart'
    show
        IWordAtPosition,
        RegExpExecResult,
        WordDefinition,
        ensureValidWordDefinition,
        getWordAtText;
import '../../languages/default_document_colors_computer.dart'
    show IDocumentColorComputerTarget;
import '../../languages/link_computer.dart' show ILinkComputerTarget;
import '../../model/mirror_text_model.dart'
    show IModelChangedEvent, IModelContentChange, MirrorTextModel;
import '../../model/prefix_sum_computer.dart' show PrefixSumIndexOfResult;
import '../editor_web_worker.dart' show IMirrorModel, IWordRange;
import '../find_section_headers.dart' show ISectionHeaderFinderTarget;
import '../model.dart' show IModelServiceType, ITextModelForModelService;
import '../unicode_text_model_highlighter.dart'
    show IUnicodeCharacterSearcherTarget;
import '../textModelSync/text_model_sync.protocol.dart'
    show IRawModelData, IWorkerTextModelSyncChannelServer, RawModelData;

/// 1:1: `STOP_SYNC_MODEL_DELTA_TIME_MS`
const int STOP_SYNC_MODEL_DELTA_TIME_MS = 60 * 1000;

/// 1:1: `WORKER_TEXT_MODEL_SYNC_CHANNEL`
const String WORKER_TEXT_MODEL_SYNC_CHANNEL = 'workerTextModelSync';

/// 1:1: `export class WorkerTextModelSyncClient extends Disposable`
class WorkerTextModelSyncClient extends lifecycle.Disposable {
  static WorkerTextModelSyncClient create(
      IWebWorkerClient workerClient, IModelServiceType modelService) {
    return WorkerTextModelSyncClient(
      workerClient.getChannel(WORKER_TEXT_MODEL_SYNC_CHANNEL)
          as IWorkerTextModelSyncChannelServer,
      modelService,
    );
  }

  final IWorkerTextModelSyncChannelServer _proxy;
  final IModelServiceType _modelService;
  Map<String, lifecycle.IDisposable> _syncedModels =
      <String, lifecycle.IDisposable>{};
  Map<String, int> _syncedModelsLastUsedTime = <String, int>{};

  WorkerTextModelSyncClient(this._proxy, this._modelService,
      [bool keepIdleModels = false]) {
    if (!keepIdleModels) {
      final IntervalTimer timer = IntervalTimer();
      timer.cancelAndSet(
          () => this._checkStopModelSync(),
          (STOP_SYNC_MODEL_DELTA_TIME_MS / 2).round());
      this.register(timer);
    }
  }

  @override
  void dispose() {
    for (final String modelUrl in _syncedModels.keys.toList()) {
      lifecycle.dispose(_syncedModels[modelUrl]);
    }
    _syncedModels = <String, lifecycle.IDisposable>{};
    _syncedModelsLastUsedTime = <String, int>{};
    super.dispose();
  }

  void ensureSyncedResources(List<URI> resources,
      [bool forceLargeModels = false]) {
    for (final URI resource in resources) {
      final String resourceStr = resource.toString();

      if (_syncedModels[resourceStr] == null) {
        this._beginModelSync(resource, forceLargeModels);
      }
      if (_syncedModels[resourceStr] != null) {
        _syncedModelsLastUsedTime[resourceStr] =
            DateTime.now().millisecondsSinceEpoch;
      }
    }
  }

  void _checkStopModelSync() {
    final int currentTime = DateTime.now().millisecondsSinceEpoch;

    final List<String> toRemove = <String>[];
    for (final String modelUrl in _syncedModelsLastUsedTime.keys) {
      final int elapsedTime = currentTime - _syncedModelsLastUsedTime[modelUrl]!;
      if (elapsedTime > STOP_SYNC_MODEL_DELTA_TIME_MS) {
        toRemove.add(modelUrl);
      }
    }

    for (final String e in toRemove) {
      this._stopModelSync(e);
    }
  }

  void _beginModelSync(URI resource, bool forceLargeModels) {
    final ITextModelForModelService? model = _modelService.getModel(resource);
    if (model == null) {
      return;
    }
    // The ported `IModelService` surface only exposes the opaque carrier; the
    // real model (TextModel) has all members used below.
    final dynamic m = model;
    if (!forceLargeModels && (m.isTooLargeForSyncing() as bool)) {
      return;
    }

    final String modelUrl = resource.toString();

    _proxy.acceptNewModel(RawModelData(
      url: (m.uri as URI).toString(),
      lines: (m.getLinesContent() as List).cast<String>(),
      EOL: m.getEOL() as String,
      versionId: m.getVersionId() as int,
    ));

    final lifecycle.DisposableStore toDispose = lifecycle.DisposableStore();
    toDispose.add(m.onDidChangeContent((dynamic e) {
      _proxy.acceptModelChanged(
          modelUrl.toString(), _ModelChangedEventFromMap(e as Map<String, dynamic>));
    }) as lifecycle.IDisposable);
    toDispose.add(m.onWillDispose(() {
      this._stopModelSync(modelUrl);
    }) as lifecycle.IDisposable);
    toDispose.add(lifecycle.toDisposable(() {
      _proxy.acceptRemovedModel(modelUrl);
    }));

    _syncedModels[modelUrl] = toDispose;
  }

  void _stopModelSync(String modelUrl) {
    final lifecycle.IDisposable? toDispose = _syncedModels[modelUrl];
    _syncedModels.remove(modelUrl);
    _syncedModelsLastUsedTime.remove(modelUrl);
    lifecycle.dispose(toDispose);
  }
}

/// Adapter from the ported `TextModel.onDidChangeContent` map payload to the
/// `IModelChangedEvent` interface used by `MirrorModel.onEvents`.
class _ModelChangedEventFromMap implements IModelChangedEvent {
  _ModelChangedEventFromMap(this._e);

  final Map<String, dynamic> _e;

  @override
  List<IModelContentChange> get changes => (_e['changes'] as List)
      .map<IModelContentChange>(
          (dynamic c) => _ModelContentChangeFromMap(c as Map<String, dynamic>))
      .toList();

  @override
  String get eol => _e['eol'] as String;

  @override
  int get versionId => _e['versionId'] as int;

  @override
  bool get isUndoing => _e['isUndoing'] as bool;

  @override
  bool get isRedoing => _e['isRedoing'] as bool;
}

class _ModelContentChangeFromMap implements IModelContentChange {
  _ModelContentChangeFromMap(this._c);

  final Map<String, dynamic> _c;

  @override
  IRange get range => _c['range'] as IRange;

  @override
  int get rangeOffset => _c['rangeOffset'] as int;

  @override
  int get rangeLength => _c['rangeLength'] as int;

  @override
  String get text => _c['text'] as String;
}

/// 1:1: `export class WorkerTextModelSyncServer implements
/// IWorkerTextModelSyncChannelServer`
class WorkerTextModelSyncServer implements IWorkerTextModelSyncChannelServer {
  final Map<String, MirrorModel> _models;

  WorkerTextModelSyncServer() : _models = <String, MirrorModel>{};

  void bindToServer(IWebWorkerServer workerServer) {
    workerServer.setChannel(WORKER_TEXT_MODEL_SYNC_CHANNEL, this);
  }

  ICommonModel? getModel(String uri) {
    return _models[uri];
  }

  List<ICommonModel> getModels() {
    final List<MirrorModel> all = <MirrorModel>[];
    _models.keys.forEach((String key) => all.add(_models[key]!));
    return all;
  }

  @override
  void acceptNewModel(IRawModelData data) => this.$acceptNewModel(data);

  void $acceptNewModel(IRawModelData data) {
    _models[data.url] =
        MirrorModel(URI.parse(data.url), data.lines, data.EOL, data.versionId);
  }

  @override
  void acceptModelChanged(String strURL, IModelChangedEvent e) =>
      this.$acceptModelChanged(strURL, e);

  void $acceptModelChanged(String uri, IModelChangedEvent e) {
    if (_models[uri] == null) {
      return;
    }
    final MirrorModel model = _models[uri]!;
    model.onEvents(e);
  }

  @override
  void acceptRemovedModel(String strURL) => this.$acceptRemovedModel(strURL);

  void $acceptRemovedModel(String uri) {
    if (_models[uri] == null) {
      return;
    }
    _models.remove(uri);
  }
}

/// 1:1: `export class MirrorModel extends BaseMirrorModel implements
/// ICommonModel`
class MirrorModel extends MirrorTextModel implements ICommonModel {
  MirrorModel(URI uri, List<String> lines, String eol, int versionId)
      : super(uri, lines, eol, versionId);

  @override
  URI get uri => this.mirrorUri;

  @override
  String get eol => this.mirrorEol;

  @override
  String getValue() {
    return this.getText();
  }

  @override
  Iterable<RegExpMatch> findMatches(RegExp regex) {
    final List<RegExpMatch> matches = <RegExpMatch>[];
    for (int i = 0; i < this.mirrorLines.length; i++) {
      final String line = this.mirrorLines[i];
      final int offsetToAdd = this.offsetAt(Position(i + 1, 1));
      final Iterable<RegExpMatch> iteratorOverMatches = regex.allMatches(line);
      for (final RegExpMatch match in iteratorOverMatches) {
        matches.add(_OffsetRegExpMatch(match, offsetToAdd));
      }
    }
    return matches;
  }

  @override
  List<String> getLinesContent() {
    return this.mirrorLines.toList();
  }

  @override
  int getLineCount() {
    return this.mirrorLines.length;
  }

  @override
  String getLineContent(int lineNumber) {
    return this.mirrorLines[lineNumber - 1];
  }

  @override
  Range? getWordAtPosition(IPosition position, WordDefinition wordDefinition) {
    final IWordAtPosition? wordAtText = getWordAtText(
      position.column,
      ensureValidWordDefinition(wordDefinition),
      this.mirrorLines[position.lineNumber - 1],
      0,
    );

    if (wordAtText != null) {
      return Range(position.lineNumber, wordAtText.startColumn,
          position.lineNumber, wordAtText.endColumn);
    }

    return null;
  }

  @override
  IWordAtPosition getWordUntilPosition(
      IPosition position, WordDefinition wordDefinition) {
    final Range? wordAtPosition =
        this.getWordAtPosition(position, wordDefinition);
    if (wordAtPosition == null) {
      return IWordAtPosition(
        word: '',
        startColumn: position.column,
        endColumn: position.column,
      );
    }
    return IWordAtPosition(
      word: this.mirrorLines[position.lineNumber - 1]
          .substring(wordAtPosition.startColumn - 1, position.column - 1),
      startColumn: wordAtPosition.startColumn,
      endColumn: position.column,
    );
  }

  @override
  Iterable<String> words(WordDefinition wordDefinition) sync* {
    final List<String> lines = this.mirrorLines;

    int lineNumber = 0;
    String lineText = '';
    int wordRangesIdx = 0;
    List<IWordRange> wordRanges = <IWordRange>[];

    while (true) {
      if (wordRangesIdx < wordRanges.length) {
        final String value = lineText.substring(
            wordRanges[wordRangesIdx].start, wordRanges[wordRangesIdx].end);
        wordRangesIdx += 1;
        yield value;
      } else {
        if (lineNumber < lines.length) {
          lineText = lines[lineNumber];
          wordRanges = this._wordenize(lineText, wordDefinition);
          wordRangesIdx = 0;
          lineNumber += 1;
        } else {
          break;
        }
      }
    }
  }

  @override
  List<IWordAtPosition> getLineWords(
      int lineNumber, WordDefinition wordDefinition) {
    final String content = this.mirrorLines[lineNumber - 1];
    final List<IWordRange> ranges = this._wordenize(content, wordDefinition);
    final List<IWordAtPosition> words = <IWordAtPosition>[];
    for (final IWordRange range in ranges) {
      words.add(IWordAtPosition(
        word: content.substring(range.start, range.end),
        startColumn: range.start + 1,
        endColumn: range.end + 1,
      ));
    }
    return words;
  }

  List<IWordRange> _wordenize(String content, WordDefinition wordDefinition) {
    final List<IWordRange> result = <IWordRange>[];
    RegExpExecResult? match;

    wordDefinition.lastIndex = 0; // reset lastIndex just to be sure

    while ((match = wordDefinition.exec(content)) != null) {
      if (match!.text.isEmpty) {
        // it did match the empty string
        break;
      }
      result.add(_WordRange(match.index, match.index + match.text.length));
    }
    return result;
  }

  @override
  String getValueInRange(IRange range) {
    range = this._validateRange(range);

    if (range.startLineNumber == range.endLineNumber) {
      return this.mirrorLines[range.startLineNumber - 1]
          .substring(range.startColumn - 1, range.endColumn - 1);
    }

    final String lineEnding = this.mirrorEol;
    final int startLineIndex = range.startLineNumber - 1;
    final int endLineIndex = range.endLineNumber - 1;
    final List<String> resultLines = <String>[];

    resultLines.add(this.mirrorLines[startLineIndex].substring(range.startColumn - 1));
    for (int i = startLineIndex + 1; i < endLineIndex; i++) {
      resultLines.add(this.mirrorLines[i]);
    }
    resultLines.add(this.mirrorLines[endLineIndex].substring(0, range.endColumn - 1));

    return resultLines.join(lineEnding);
  }

  @override
  int offsetAt(IPosition position) {
    position = this._validatePosition(position);
    this.ensureLineStarts();
    return this.mirrorLineStarts!
            .getPrefixSum(position.lineNumber - 2) +
        (position.column - 1);
  }

  @override
  IPosition positionAt(int offset) {
    offset = offset.floor();
    offset = offset < 0 ? 0 : offset;

    this.ensureLineStarts();
    final PrefixSumIndexOfResult out = this.mirrorLineStarts!.getIndexOf(offset);
    final int lineLength = this.mirrorLines[out.index].length;

    // Ensure we return a valid position
    return Position(
      1 + out.index,
      1 + (out.remainder < lineLength ? out.remainder : lineLength),
    );
  }

  IRange _validateRange(IRange range) {
    final IPosition start = this._validatePosition(
        Position(range.startLineNumber, range.startColumn));
    final IPosition end =
        this._validatePosition(Position(range.endLineNumber, range.endColumn));

    if (start.lineNumber != range.startLineNumber ||
        start.column != range.startColumn ||
        end.lineNumber != range.endLineNumber ||
        end.column != range.endColumn) {
      return Range(
        start.lineNumber,
        start.column,
        end.lineNumber,
        end.column,
      );
    }

    return range;
  }

  IPosition _validatePosition(IPosition position) {
    if (!Position.isIPosition(position)) {
      throw StateError('bad position');
    }
    int lineNumber = position.lineNumber;
    int column = position.column;
    bool hasChanged = false;

    if (lineNumber < 1) {
      lineNumber = 1;
      column = 1;
      hasChanged = true;
    } else if (lineNumber > this.mirrorLines.length) {
      lineNumber = this.mirrorLines.length;
      column = this.mirrorLines[lineNumber - 1].length + 1;
      hasChanged = true;
    } else {
      final int maxCharacter = this.mirrorLines[lineNumber - 1].length + 1;
      if (column < 1) {
        column = 1;
        hasChanged = true;
      } else if (column > maxCharacter) {
        column = maxCharacter;
        hasChanged = true;
      }
    }

    if (!hasChanged) {
      return position;
    } else {
      return Position(lineNumber, column);
    }
  }
}

/// `IWordRange` carrier (the source interface is in editorWebWorker.ts).
class _WordRange implements IWordRange {
  @override
  final int start;
  @override
  final int end;
  _WordRange(this.start, this.end);
}

/// JS mutates `match.index` to the absolute document offset; Dart's
/// `RegExpMatch` has no mutable index, so [start] / [end] are offset instead.
// ignore: deprecated_implement
class _OffsetRegExpMatch implements RegExpMatch {
  _OffsetRegExpMatch(this._inner, this._offset);

  final RegExpMatch _inner;
  final int _offset;

  @override
  int get start => _inner.start + _offset;
  @override
  int get end => _inner.end + _offset;
  @override
  String? group(int group) => _inner.group(group);
  @override
  List<String?> groups(List<int> groupIndices) => _inner.groups(groupIndices);
  @override
  int get groupCount => _inner.groupCount;
  @override
  String? operator [](int group) => _inner[group];
  @override
  String? namedGroup(String name) => _inner.namedGroup(name);
  @override
  String get input => _inner.input;
  @override
  Iterable<String> get groupNames => _inner.groupNames;
  @override
  RegExp get pattern => _inner.pattern;
}

/// 1:1: `export interface ICommonModel extends ILinkComputerTarget,
/// IDocumentColorComputerTarget, IMirrorModel`
abstract class ICommonModel
    implements
        ILinkComputerTarget,
        IDocumentColorComputerTarget,
        IMirrorModel,
        IUnicodeCharacterSearcherTarget,
        ISectionHeaderFinderTarget {
  @override
  URI get uri;
  @override
  int get version;
  String get eol;
  @override
  String getValue();

  List<String> getLinesContent();
  @override
  int getLineCount();
  @override
  String getLineContent(int lineNumber);
  List<IWordAtPosition> getLineWords(
      int lineNumber, WordDefinition wordDefinition);
  Iterable<String> words(WordDefinition wordDefinition);
  IWordAtPosition getWordUntilPosition(
      IPosition position, WordDefinition wordDefinition);
  String getValueInRange(IRange range);
  Range? getWordAtPosition(IPosition position, WordDefinition wordDefinition);
  int offsetAt(IPosition position);
  @override
  IPosition positionAt(int offset);
  @override
  Iterable<RegExpMatch> findMatches(RegExp regex);
}
