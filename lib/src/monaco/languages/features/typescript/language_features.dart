// ---------------------------------------------------------------------------
// Port of monaco-editor/src/languages/features/typescript/languageFeatures.ts
// (1266 lines). Translated 1:1. Do not refactor.
//
// Adaptations: the `editor` / `languages` API surfaces (ITextModel, model
// events, markers, Position/Range classes) are not part of the translated
// tree — the editor surface is injected through
// [TsLanguageFeaturesEnvironment] / [TsEditorModel], Position/Range become
// narrow carriers, and the `languages.*` enum constants resolve against the
// already-ported standaloneEnums.dart. `ts.*` data shapes and the worker
// payload use Map carriers with dynamic delegation. The diagnostics debounce
// timer goes through the [TsLanguageFeaturesEnvironment.setTimeout] /
// [TsLanguageFeaturesEnvironment.clearTimeout] seam (default: dart:async).
// ---------------------------------------------------------------------------

import 'dart:async' show Future, Timer;

import '../../../base/common/lifecycle.dart' show IDisposable;
import '../../../base/common/uri.dart' show URI;
import '../../../editor/common/standalone/standalone_enums.dart' as enums
show
    CompletionItemKind,
    CompletionItemTag,
    DocumentHighlightKind,
    InlayHintKind,
    MarkerSeverity,
    MarkerTag,
    SignatureHelpTriggerKind,
    SymbolKind;
import './lib/lib.index.dart' show libFileSet;
import './register.dart'
    show
        Diagnostic,
        DiagnosticRelatedInformation,
        LanguageServiceDefaults,
        typescriptDefaults;

//#region utils copied from typescript to prevent loading the entire typescriptServices ---

/// 1:1: `enum IndentStyle` (module-private).
abstract class IndentStyle {
  static const int None = 0;
  static const int Block = 1;
  static const int Smart = 2;
}

/// 1:1: narrow carrier for `editor.ITextModel` (not in the translated tree).
abstract class TsEditorModel {
  Object get uri;
  int getOffsetAt(Object position); // {lineNumber, column}
  Object getPositionAt(int offset); // {lineNumber, column}
  Map<String, Object?> getWordUntilPosition(Object position);
  bool isDisposed();
  String getLanguageId();
  bool isAttachedToEditor();
  IDisposable onDidChangeContent(void Function() listener);
  IDisposable onDidChangeAttached(void Function() listener);
  Map<String, Object?> getOptions();
}

/// 1:1: narrow carrier for `monaco.Position`.
class TsPosition {
  TsPosition(this.lineNumber, this.column);
  final int lineNumber;
  final int column;
}

/// 1:1: narrow carrier for `monaco.Range`.
class TsRange {
  TsRange(this.startLineNumber, this.startColumn, this.endLineNumber, this.endColumn);
  final int startLineNumber;
  final int startColumn;
  final int endLineNumber;
  final int endColumn;
}

/// 1:1: `(...uris: Uri[]) => Promise<TypeScriptWorker>`.
typedef TsWorkerGetter = Future<Object> Function([List<Object?> uris]);

/// 1:1: environment seam for the `editor.*` API surface used by the adapters.
class TsLanguageFeaturesEnvironment {
  TsLanguageFeaturesEnvironment({
    required this.getModel,
    required this.createModel,
    required this.setModelMarkers,
    required this.onDidCreateModel,
    required this.onWillDisposeModel,
    required this.onDidChangeModelLanguage,
    required this.getModels,
    Object Function(void Function() callback, int milliseconds)? setTimeout,
    void Function(Object handle)? clearTimeout,
  })  : setTimeoutFn = setTimeout ?? _defaultSetTimeout,
        clearTimeoutFn = clearTimeout ?? _defaultClearTimeout;

  final TsEditorModel? Function(Object uri) getModel;
  final TsEditorModel Function(String value, String languageId, Object uri)
      createModel;
  final void Function(
          Object model, String owner, List<Map<String, Object?>> markers)
      setModelMarkers;
  final IDisposable Function(void Function(TsEditorModel model) callback)
      onDidCreateModel;
  final IDisposable Function(void Function(TsEditorModel model) callback)
      onWillDisposeModel;
  final IDisposable Function(void Function(Object event) callback)
      onDidChangeModelLanguage;
  final List<TsEditorModel> Function() getModels;

  /// 1:1: `window.setTimeout(cb, ms)` / `clearTimeout(handle)` seam.
  final Object Function(void Function() callback, int milliseconds) setTimeoutFn;
  final void Function(Object handle) clearTimeoutFn;
}

Object _defaultSetTimeout(void Function() callback, int milliseconds) {
  return Timer(Duration(milliseconds: milliseconds), callback);
}

void _defaultClearTimeout(Object handle) {
  if (handle is Timer) {
    handle.cancel();
  }
}

/// 1:1: `export function flattenDiagnosticMessageText`.
String flattenDiagnosticMessageText(
    Object? diag, String newLine, [int indent = 0]) {
  if (diag is String) {
    return diag;
  } else if (diag == null) {
    return '';
  }
  String result = '';
  if (indent != 0) {
    result += newLine;

    for (int i = 0; i < indent; i++) {
      result += '  ';
    }
  }
  result += (diag as Map)['messageText'] as String;
  indent++;
  final Object? next = (diag as Map)['next'];
  if (next != null) {
    for (final Object? kid in (next as List)) {
      result += flattenDiagnosticMessageText(kid, newLine, indent);
    }
  }
  return result;
}

/// 1:1: `function displayPartsToString`.
String _displayPartsToString(Object? displayParts) {
  if (displayParts != null) {
    return (displayParts as List)
        .map((Object? displayPart) => (displayPart! as Map)['text'] as String)
        .join('');
  }
  return '';
}

//#endregion

/// 1:1: `export abstract class Adapter`.
abstract class Adapter {
  // TS `protected` — visible to subclasses in this library.
  final TsWorkerGetter _worker;

  Adapter(this._worker);

  /// 1:1: `_textSpanToRange(model, span)` — public wrapper for replay.
  Map<String, Object?> textSpanToRange(TsEditorModel model, Object span) =>
      _textSpanToRange(model, span);

  /// 1:1: `_textSpanToRange(model, span)`.
  Map<String, Object?> _textSpanToRange(TsEditorModel model, Object span) {
    final Object p1 = model.getPositionAt((span as Map)['start'] as int);
    final Object p2 =
        model.getPositionAt(((span as Map)['start'] as int) + ((span as Map)['length'] as int));
    final int startLineNumber = (p1 as Map)['lineNumber'] as int;
    final int startColumn = (p1 as Map)['column'] as int;
    final int endLineNumber = (p2 as Map)['lineNumber'] as int;
    final int endColumn = (p2 as Map)['column'] as int;
    return <String, Object?>{
      'startLineNumber': startLineNumber,
      'startColumn': startColumn,
      'endLineNumber': endLineNumber,
      'endColumn': endColumn,
    };
  }
}

// --- lib files

/// 1:1: `export class LibFiles`.
class LibFiles extends Adapter {
  Map<String, String> _libFiles = <String, String>{};
  bool _hasFetchedLibFiles = false;
  Future<void>? _fetchLibFilesPromise;

  /// The editor seam ( getModel / createModel ) rides along with the worker.
  final TsLanguageFeaturesEnvironment env;

  LibFiles(TsWorkerGetter worker, this.env) : super(worker);

  bool isLibFile(Object? uri) {
    if (uri == null) {
      return false;
    }
    final String path = (uri as dynamic).path as String;
    if (path.indexOf('/lib.') == 0) {
      return libFileSet[path.substring(1)] != null;
    }
    return false;
  }

  TsEditorModel? getOrCreateModel(String fileName) {
    final Object uri = URI.parse(fileName);
    final TsEditorModel? model = env.getModel(uri);
    if (model != null) {
      return model;
    }
    if (isLibFile(uri) && _hasFetchedLibFiles) {
      return env.createModel(
          _libFiles[((uri as dynamic).path as String).substring(1)]!, 'typescript', uri);
    }
    final Map<String, Object?>? matchedLibFile =
        typescriptDefaults.getExtraLibs()[fileName] as Map<String, Object?>?;
    if (matchedLibFile != null) {
      return env.createModel(matchedLibFile['content'] as String, 'typescript', uri);
    }
    return null;
  }

  bool _containsLibFile(List<Object?> uris) {
    for (final Object? uri in uris) {
      if (isLibFile(uri)) {
        return true;
      }
    }
    return false;
  }

  Future<void> fetchLibFilesIfNecessary(List<Object?> uris) async {
    if (!_containsLibFile(uris)) {
      // no lib files necessary
      return;
    }
    await _fetchLibFiles();
  }

  Future<void> _fetchLibFiles() {
    if (_fetchLibFilesPromise == null) {
      _fetchLibFilesPromise = _worker()
          .then((Object w) => (w as dynamic).getLibFiles() as Future<Object>)
          .then((Object libFiles) {
        _hasFetchedLibFiles = true;
        _libFiles = (libFiles as Map).cast<String, String>();
      });
    }
    return _fetchLibFilesPromise!;
  }
}

// --- diagnostics --- ---

/// 1:1: `enum DiagnosticCategory` (module-private).
abstract class DiagnosticCategory {
  static const int Warning = 0;
  static const int Error = 1;
  static const int Suggestion = 2;
  static const int Message = 3;
}

/// 1:1: `export class DiagnosticsAdapter extends Adapter`.
class DiagnosticsAdapter extends Adapter {
  final List<IDisposable> _disposables = <IDisposable>[];
  final Map<String, IDisposable> _listener = <String, IDisposable>{};

  final LibFiles _libFiles;
  final LanguageServiceDefaults _defaults;
  final String _selector;
  final TsLanguageFeaturesEnvironment env;

  DiagnosticsAdapter(
    this._libFiles,
    this._defaults,
    this._selector,
    TsWorkerGetter worker,
    this.env,
  ) : super(worker) {
    void onModelAdd(TsEditorModel model) {
      if (model.getLanguageId() != _selector) {
        return;
      }

      void maybeValidate() {
        final bool onlyVisible =
            _defaults.getDiagnosticsOptions()['onlyVisible'] == true;
        if (onlyVisible) {
          if (model.isAttachedToEditor()) {
            _doValidate(model);
          }
        } else {
          _doValidate(model);
        }
      }

      Object? handle;
      final IDisposable changeSubscription =
          model.onDidChangeContent(() {
        if (handle != null) {
          env.clearTimeoutFn(handle!);
        }
        handle = env.setTimeoutFn(maybeValidate, 500);
      });

      final IDisposable visibleSubscription = model.onDidChangeAttached(() {
        final bool onlyVisible =
            _defaults.getDiagnosticsOptions()['onlyVisible'] == true;
        if (onlyVisible) {
          if (model.isAttachedToEditor()) {
            // this model is now attached to an editor
            // => compute diagnostics
            maybeValidate();
          } else {
            // this model is no longer attached to an editor
            // => clear existing diagnostics
            env.setModelMarkers(model, _selector, <Map<String, Object?>>[]);
          }
        }
      });

      _listener[model.uri.toString()] = _Disposable(() {
        changeSubscription.dispose();
        visibleSubscription.dispose();
        if (handle != null) {
          env.clearTimeoutFn(handle!);
        }
      });

      maybeValidate();
    }

    void onModelRemoved(TsEditorModel model) {
      env.setModelMarkers(model, _selector, <Map<String, Object?>>[]);
      final String key = model.uri.toString();
      final IDisposable? listener = _listener[key];
      if (listener != null) {
        listener.dispose();
        _listener.remove(key);
      }
    }

    _disposables.add(env.onDidCreateModel(onModelAdd));
    _disposables.add(env.onWillDisposeModel(onModelRemoved));
    _disposables.add(env.onDidChangeModelLanguage((Object event) {
      onModelRemoved((event as Map)['model'] as TsEditorModel);
      onModelAdd((event as Map)['model'] as TsEditorModel);
    }));

    _disposables.add(_Disposable(() {
      for (final TsEditorModel model in env.getModels()) {
        onModelRemoved(model);
      }
    }));

    void recomputeDiagostics() {
      // redo diagnostics when options change
      for (final TsEditorModel model in env.getModels()) {
        onModelRemoved(model);
        onModelAdd(model);
      }
    }

    _disposables.add(_defaults.onDidChange(recomputeDiagostics) as IDisposable);
    _disposables
        .add(_defaults.onDidExtraLibsChange(recomputeDiagostics) as IDisposable);

    for (final TsEditorModel model in env.getModels()) {
      onModelAdd(model);
    }
  }

  void dispose() {
    for (final IDisposable d in _disposables) {
      d.dispose();
    }
    _disposables.clear();
  }

  Future<void> _doValidate(TsEditorModel model) async {
    final Object worker = await _worker(<Object?>[model.uri]);

    if (model.isDisposed()) {
      // model was disposed in the meantime
      return;
    }

    final List<Future<List<Diagnostic>>> promises = <Future<List<Diagnostic>>>[];
    final Map<String, Object?> options = _defaults.getDiagnosticsOptions();
    final bool noSyntaxValidation = options['noSyntaxValidation'] == true;
    final bool noSemanticValidation = options['noSemanticValidation'] == true;
    final bool noSuggestionDiagnostics =
        options['noSuggestionDiagnostics'] == true;
    if (!noSyntaxValidation) {
      promises.add((worker as dynamic)
          .getSyntacticDiagnostics(model.uri.toString()) as Future<List<Diagnostic>>);
    }
    if (!noSemanticValidation) {
      promises.add((worker as dynamic)
          .getSemanticDiagnostics(model.uri.toString()) as Future<List<Diagnostic>>);
    }
    if (!noSuggestionDiagnostics) {
      promises.add((worker as dynamic)
          .getSuggestionDiagnostics(model.uri.toString()) as Future<List<Diagnostic>>);
    }

    final List<List<Diagnostic>> allDiagnostics = await Future.wait(promises);

    if (model.isDisposed()) {
      // model was disposed in the meantime
      return;
    }

    final List<Object> flattened = <Object>[];
    for (final List<Diagnostic> chunk in allDiagnostics.reversed) {
      flattened.addAll(chunk); // 1:1: `c.concat(p)` reduce
    }
    final List<int> codesToIgnore = ((options['diagnosticCodesToIgnore'] ??
            <int>[]) as List)
        .cast<int>();
    final List<Map<String, Object?>> diagnostics = flattened
        .where((Object d) =>
            codesToIgnore.indexOf((d! as Map)['code'] as int) == -1)
        .cast<Map<String, Object?>>()
        .toList();

    // Fetch lib files if necessary
    final List<Object?> relatedUris = <Object?>[];
    for (final Map<String, Object?> d in diagnostics) {
      for (final Object? relatedInformation
          in ((d['relatedInformation'] ?? <Object>[]) as List)) {
        final Object? file = (relatedInformation! as Map)['file'];
        relatedUris.add(file != null
            ? URI.parse((file! as Map)['fileName'] as String)
            : null);
      }
    }

    await _libFiles.fetchLibFilesIfNecessary(relatedUris);

    if (model.isDisposed()) {
      // model was disposed in the meantime
      return;
    }

    env.setModelMarkers(
        model,
        _selector,
        diagnostics
            .map((Map<String, Object?> d) => _convertDiagnostics(model, d))
            .toList());
  }

  /// 1:1: `_convertDiagnostics(model, diag)` — public wrapper for replay.
  Map<String, Object?> convertDiagnostics(TsEditorModel model, Diagnostic diag) =>
      _convertDiagnostics(model, diag);

  /// 1:1: `_tsDiagnosticCategoryToMarkerSeverity(category)` — public wrapper
  /// for replay.
  int tsDiagnosticCategoryToMarkerSeverity(int category) =>
      _tsDiagnosticCategoryToMarkerSeverity(category);

  Map<String, Object?> _convertDiagnostics(
      TsEditorModel model, Diagnostic diag) {
    final int diagStart = ((diag as Map)['start'] as int?) ?? 0;
    final int diagLength = ((diag as Map)['length'] as int?) ?? 1;
    final Object p1 = model.getPositionAt(diagStart);
    final Object p2 = model.getPositionAt(diagStart + diagLength);
    final int startLineNumber = (p1 as Map)['lineNumber'] as int;
    final int startColumn = (p1 as Map)['column'] as int;
    final int endLineNumber = (p2 as Map)['lineNumber'] as int;
    final int endColumn = (p2 as Map)['column'] as int;

    final List<int> tags = <int>[];
    if ((diag as Map)['reportsUnnecessary'] != null) {
      tags.add(enums.MarkerTag.Unnecessary);
    }
    if ((diag as Map)['reportsDeprecated'] != null) {
      tags.add(enums.MarkerTag.Deprecated);
    }

    return <String, Object?>{
      'severity': _tsDiagnosticCategoryToMarkerSeverity((diag as Map)['category'] as int),
      'startLineNumber': startLineNumber,
      'startColumn': startColumn,
      'endLineNumber': endLineNumber,
      'endColumn': endColumn,
      'message': flattenDiagnosticMessageText((diag as Map)['messageText'], '\n'),
      'code': ((diag as Map)['code'] as num).toString(),
      'tags': tags,
      'relatedInformation':
          _convertRelatedInformation(
              model,
              ((diag as Map)['relatedInformation'] as List?)
                  ?.cast<DiagnosticRelatedInformation>()),
    };
  }

  List<Map<String, Object?>> _convertRelatedInformation(
      TsEditorModel model, List<DiagnosticRelatedInformation>? relatedInformation) {
    if (relatedInformation == null) {
      return <Map<String, Object?>>[];
    }

    final List<Map<String, Object?>> result = <Map<String, Object?>>[];
    for (final Object? info in relatedInformation) {
      TsEditorModel? relatedResource = model;
      if ((info! as Map)['file'] != null) {
        relatedResource =
            _libFiles.getOrCreateModel((info as Map)['file']['fileName'] as String);
      }

      if (relatedResource == null) {
        continue;
      }
      final int infoStart = ((info as Map)['start'] as int?) ?? 0;
      final int infoLength = ((info as Map)['length'] as int?) ?? 1;
      final Object p1 = relatedResource.getPositionAt(infoStart);
      final Object p2 = relatedResource.getPositionAt(infoStart + infoLength);
      final int startLineNumber = (p1 as Map)['lineNumber'] as int;
      final int startColumn = (p1 as Map)['column'] as int;
      final int endLineNumber = (p2 as Map)['lineNumber'] as int;
      final int endColumn = (p2 as Map)['column'] as int;

      result.add(<String, Object?>{
        'resource': relatedResource.uri,
        'startLineNumber': startLineNumber,
        'startColumn': startColumn,
        'endLineNumber': endLineNumber,
        'endColumn': endColumn,
        'message':
            flattenDiagnosticMessageText((info as Map)['messageText'], '\n'),
      });
    }
    return result;
  }

  int _tsDiagnosticCategoryToMarkerSeverity(int category) {
    switch (category) {
      case DiagnosticCategory.Error:
        return enums.MarkerSeverity.Error;
      case DiagnosticCategory.Message:
        return enums.MarkerSeverity.Info;
      case DiagnosticCategory.Warning:
        return enums.MarkerSeverity.Warning;
      case DiagnosticCategory.Suggestion:
        return enums.MarkerSeverity.Hint;
    }
    return enums.MarkerSeverity.Info;
  }
}

// --- suggest ------

/// 1:1: `interface MyCompletionItem` — Map carrier (label/uri/position/offset
/// ride along the `languages.CompletionItem` shape).
typedef MyCompletionItem = Map<String, Object?>;

/// 1:1: `export class SuggestAdapter extends Adapter`.
class SuggestAdapter extends Adapter {
  SuggestAdapter(TsWorkerGetter worker) : super(worker);

  List<String> get triggerCharacters => <String>['.'];

  Future<Map<String, Object?>?> provideCompletionItems(
    TsEditorModel model,
    TsPosition position,
    Map<String, Object?> _context,
    Object? token,
  ) async {
    final Map<String, Object?> wordInfo = model.getWordUntilPosition(position);
    final TsRange wordRange = TsRange(
        position.lineNumber,
        wordInfo['startColumn'] as int,
        position.lineNumber,
        wordInfo['endColumn'] as int);
    final Object resource = model.uri;
    final int offset = model.getOffsetAt(position);

    final Object worker = await _worker(<Object?>[resource]);

    if (model.isDisposed()) {
      return null;
    }

    final Object? info = await (worker as dynamic)
        .getCompletionsAtPosition((resource as dynamic).toString(), offset);

    if (info == null || model.isDisposed()) {
      return null;
    }

    final List<MyCompletionItem> suggestions = <MyCompletionItem>[];
    for (final Object? entry in ((info! as Map)['entries'] as List)) {
      Object range = wordRange;
      if (((entry! as Map)['replacementSpan']) != null) {
        final Object p1 =
            model.getPositionAt((entry as Map)['replacementSpan']['start'] as int);
        final Object p2 = model.getPositionAt(
            ((entry as Map)['replacementSpan']['start'] as int) +
                ((entry as Map)['replacementSpan']['length'] as int));
        range = TsRange((p1 as Map)['lineNumber'] as int, (p1 as Map)['column'] as int,
            (p2 as Map)['lineNumber'] as int, (p2 as Map)['column'] as int);
      }

      final List<int> tags = <int>[];
      final Object? kindModifiers = (entry as Map)['kindModifiers'];
      if (kindModifiers != null &&
          (kindModifiers as String).indexOf('deprecated') != -1) {
        tags.add(enums.CompletionItemTag.Deprecated);
      }

      suggestions.add(<String, Object?>{
        'uri': resource,
        'position': position,
        'offset': offset,
        'range': range,
        'label': (entry as Map)['name'],
        'insertText': (entry as Map)['name'],
        'sortText': (entry as Map)['sortText'],
        'kind': convertKind((entry as Map)['kind'] as String),
        'tags': tags,
      });
    }

    return <String, Object?>{'suggestions': suggestions};
  }

  Future<MyCompletionItem> resolveCompletionItem(
      Map<String, Object?> item, Object? token) async {
    final MyCompletionItem myItem = item;
    final Object resource = myItem['uri']!;
    final TsPosition position = myItem['position']! as TsPosition;
    final int offset = myItem['offset']! as int;

    final Object worker = await _worker(<Object?>[resource]);
    final Object? details = await (worker as dynamic).getCompletionEntryDetails(
        (resource as dynamic).toString(), offset, myItem['label']);
    if (details == null) {
      return myItem;
    }
    return <String, Object?>{
      'uri': resource,
      'position': position,
      'label': (details as Map)['name'],
      'kind': convertKind((details as Map)['kind'] as String),
      'detail': _displayPartsToString((details as Map)['displayParts']),
      'documentation': <String, Object?>{
        'value': createDocumentationString(details),
      },
    };
  }

  /// 1:1: `private static convertKind` — exposed for headless replay.
  static int convertKind(String kind) {
    switch (kind) {
      case Kind.primitiveType:
      case Kind.keyword:
        return enums.CompletionItemKind.Keyword;
      case Kind.variable:
      case Kind.localVariable:
        return enums.CompletionItemKind.Variable;
      case Kind.memberVariable:
      case Kind.memberGetAccessor:
      case Kind.memberSetAccessor:
        return enums.CompletionItemKind.Field;
      case Kind.function:
      case Kind.memberFunction:
      case Kind.constructSignature:
      case Kind.callSignature:
      case Kind.indexSignature:
        return enums.CompletionItemKind.Function;
      case Kind.enum_:
        return enums.CompletionItemKind.Enum;
      case Kind.module:
        return enums.CompletionItemKind.Module;
      case Kind.class_:
        return enums.CompletionItemKind.Class;
      case Kind.interface:
        return enums.CompletionItemKind.Interface;
      case Kind.warning:
        return enums.CompletionItemKind.File;
    }

    return enums.CompletionItemKind.Property;
  }

  /// 1:1: `private static createDocumentationString` — exposed for replay.
  static String createDocumentationString(Object details) {
    String documentationString =
        _displayPartsToString((details as Map)['documentation']);
    final Object? tags = (details as Map)['tags'];
    if (tags != null) {
      for (final Object? tag in (tags as List)) {
        documentationString += '\n\n${tagToString(tag!)}';
      }
    }
    return documentationString;
  }
}

/// 1:1: `function tagToString`.
String tagToString(Object tag) {
  String tagLabel = '*@${(tag as Map)['name']}*';
  if ((tag as Map)['name'] == 'param' && (tag as Map)['text'] != null) {
    final List<Object?> parts = ((tag as Map)['text'] as List).toList();
    final Object? paramName = parts.isNotEmpty ? parts.removeAt(0) : null;
    tagLabel += '`${(paramName! as Map)['text']}`';
    if (parts.isNotEmpty) {
      tagLabel +=
          ' — ${parts.map((Object? r) => (r! as Map)['text'] as String).join(' ')}';
    }
  } else if ((tag as Map)['text'] is List) {
    tagLabel +=
        ' — ${((tag as Map)['text'] as List).map((Object? r) => (r! as Map)['text'] as String).join(' ')}';
  } else if ((tag as Map)['text'] != null) {
    tagLabel += ' — ${(tag as Map)['text']}';
  }
  return tagLabel;
}

/// 1:1: `export class SignatureHelpAdapter`.
class SignatureHelpAdapter extends Adapter {
  SignatureHelpAdapter(TsWorkerGetter worker) : super(worker);

  List<String> get signatureHelpTriggerCharacters => <String>['(', ','];

  /// 1:1: `private static _toSignatureHelpTriggerReason` — exposed for replay.
  static Map<String, Object?> toSignatureHelpTriggerReason(
      Map<String, Object?> context) {
    switch (context['triggerKind']) {
      case enums.SignatureHelpTriggerKind.TriggerCharacter:
        if (context['triggerCharacter'] != null) {
          if (context['isRetrigger'] == true) {
            return <String, Object?>{
              'kind': 'retrigger',
              'triggerCharacter': context['triggerCharacter'],
            };
          } else {
            return <String, Object?>{
              'kind': 'characterTyped',
              'triggerCharacter': context['triggerCharacter'],
            };
          }
        } else {
          return <String, Object?>{'kind': 'invoked'};
        }

      case enums.SignatureHelpTriggerKind.ContentChange:
        return (context['isRetrigger'] == true)
            ? <String, Object?>{'kind': 'retrigger'}
            : <String, Object?>{'kind': 'invoked'};

      case enums.SignatureHelpTriggerKind.Invoke:
      default:
        return <String, Object?>{'kind': 'invoked'};
    }
  }

  Future<Map<String, Object?>?> provideSignatureHelp(
    TsEditorModel model,
    TsPosition position,
    Object? token,
    Map<String, Object?> context,
  ) async {
    final Object resource = model.uri;
    final int offset = model.getOffsetAt(position);
    final Object worker = await _worker(<Object?>[resource]);

    if (model.isDisposed()) {
      return null;
    }

    final Object? info = await (worker as dynamic).getSignatureHelpItems(
        (resource as dynamic).toString(),
        offset,
        <String, Object?>{
          'triggerReason':
              SignatureHelpAdapter.toSignatureHelpTriggerReason(context),
        });

    if (info == null || model.isDisposed()) {
      return null;
    }

    final Map<String, Object?> ret = <String, Object?>{
      'activeSignature': (info! as Map)['selectedItemIndex'],
      'activeParameter': (info as Map)['argumentIndex'],
      'signatures': <Object>[],
    };

    for (final Object? item in ((info as Map)['items'] as List)) {
      final Map<String, Object?> signature = <String, Object?>{
        'label': '',
        'parameters': <Object>[],
      };

      signature['documentation'] = <String, Object?>{
        'value': _displayPartsToString((item! as Map)['documentation']),
      };
      signature['label'] =
          (signature['label']! as String) + _displayPartsToString((item as Map)['prefixDisplayParts']);
      final List<Object> parameters = signature['parameters']! as List<Object>;
      final List<Object> itemParameters =
          ((item as Map)['parameters'] as List).cast<Object>();
      for (int i = 0; i < itemParameters.length; i++) {
        final Object? p = itemParameters[i];
        final String label = _displayPartsToString((p! as Map)['displayParts']);
        final Map<String, Object?> parameter = <String, Object?>{
          'label': label,
          'documentation': <String, Object?>{
            'value': _displayPartsToString((p as Map)['documentation']),
          },
        };
        signature['label'] = (signature['label']! as String) + label;
        parameters.add(parameter);
        if (i < itemParameters.length - 1) {
          signature['label'] = (signature['label']! as String) +
              _displayPartsToString((item as Map)['separatorDisplayParts']);
        }
      }
      signature['label'] = (signature['label']! as String) +
          _displayPartsToString((item as Map)['suffixDisplayParts']);
      (ret['signatures']! as List<Object>).add(signature);
    }

    return <String, Object?>{
      'value': ret,
      'dispose': () {},
    };
  }
}

// --- hover ------

/// 1:1: `export class QuickInfoAdapter`.
class QuickInfoAdapter extends Adapter {
  QuickInfoAdapter(TsWorkerGetter worker) : super(worker);

  Future<Map<String, Object?>?> provideHover(
    TsEditorModel model,
    TsPosition position,
    Object? token,
  ) async {
    final Object resource = model.uri;
    final int offset = model.getOffsetAt(position);
    final Object worker = await _worker(<Object?>[resource]);

    if (model.isDisposed()) {
      return null;
    }

    final Object? info =
        await (worker as dynamic).getQuickInfoAtPosition((resource as dynamic).toString(), offset);

    if (info == null || model.isDisposed()) {
      return null;
    }

    final String documentation =
        _displayPartsToString((info! as Map)['documentation']);
    final Object? infoTags = (info as Map)['tags'];
    final String tags = infoTags != null
        ? (infoTags as List)
            .map((Object? tag) => tagToString(tag!))
            .join('  \n\n')
        : '';
    final String contents = _displayPartsToString((info as Map)['displayParts']);
    return <String, Object?>{
      'range': _textSpanToRange(model, (info as Map)['textSpan']),
      'contents': <Object>[
        <String, Object?>{
          'value': '```typescript\n' + contents + '\n```\n',
        },
        <String, Object?>{
          'value': documentation + (tags.isNotEmpty ? '\n\n' + tags : ''),
        },
      ],
    };
  }
}

// --- occurrences ------

/// 1:1: `export class DocumentHighlightAdapter`.
class DocumentHighlightAdapter extends Adapter {
  DocumentHighlightAdapter(TsWorkerGetter worker) : super(worker);

  Future<List<Map<String, Object?>>?> provideDocumentHighlights(
    TsEditorModel model,
    TsPosition position,
    Object? token,
  ) async {
    final Object resource = model.uri;
    final int offset = model.getOffsetAt(position);
    final Object worker = await _worker(<Object?>[resource]);

    if (model.isDisposed()) {
      return null;
    }

    final Object? entries = await (worker as dynamic).getDocumentHighlights(
        (resource as dynamic).toString(), offset, <String>[(resource as dynamic).toString()]);

    if (entries == null || model.isDisposed()) {
      return null;
    }

    final List<Map<String, Object?>> result = <Map<String, Object?>>[];
    for (final Object? entry in ((entries! as List))) {
      for (final Object? highlightSpans
          in ((entry! as Map)['highlightSpans'] as List)) {
        result.add(<String, Object?>{
          'range': _textSpanToRange(
              model, (highlightSpans! as Map)['textSpan']),
          'kind': (highlightSpans as Map)['kind'] == 'writtenReference'
              ? enums.DocumentHighlightKind.Write
              : enums.DocumentHighlightKind.Text,
        });
      }
    }
    return result;
  }
}

// --- definition ------

/// 1:1: `export class DefinitionAdapter`.
class DefinitionAdapter extends Adapter {
  final LibFiles _libFiles;
  final TsLanguageFeaturesEnvironment env;

  DefinitionAdapter(this._libFiles, TsWorkerGetter worker, this.env)
      : super(worker);

  Future<List<Map<String, Object?>>?> provideDefinition(
    TsEditorModel model,
    TsPosition position,
    Object? token,
  ) async {
    final Object resource = model.uri;
    final int offset = model.getOffsetAt(position);
    final Object worker = await _worker(<Object?>[resource]);

    if (model.isDisposed()) {
      return null;
    }

    final Object? entries = await (worker as dynamic)
        .getDefinitionAtPosition((resource as dynamic).toString(), offset);

    if (entries == null || model.isDisposed()) {
      return null;
    }

    // Fetch lib files if necessary
    await _libFiles.fetchLibFilesIfNecessary(((entries! as List) as List)
        .map<Object?>((Object? entry) =>
            URI.parse((entry! as Map)['fileName'] as String))
        .toList());

    if (model.isDisposed()) {
      return null;
    }

    final List<Map<String, Object?>> result = <Map<String, Object?>>[];
    for (final Object? entry in (entries as List)) {
      final TsEditorModel? refModel =
          _libFiles.getOrCreateModel((entry! as Map)['fileName'] as String);
      if (refModel != null) {
        result.add(<String, Object?>{
          'uri': refModel.uri,
          'range': _textSpanToRange(refModel, (entry as Map)['textSpan']),
        });
      }
    }
    return result;
  }
}

// --- references ------

/// 1:1: `export class ReferenceAdapter`.
class ReferenceAdapter extends Adapter {
  final LibFiles _libFiles;
  final TsLanguageFeaturesEnvironment env;

  ReferenceAdapter(this._libFiles, TsWorkerGetter worker, this.env)
      : super(worker);

  Future<List<Map<String, Object?>>?> provideReferences(
    TsEditorModel model,
    TsPosition position,
    Map<String, Object?> context,
    Object? token,
  ) async {
    final Object resource = model.uri;
    final int offset = model.getOffsetAt(position);
    final Object worker = await _worker(<Object?>[resource]);

    if (model.isDisposed()) {
      return null;
    }

    final Object? entries = await (worker as dynamic)
        .getReferencesAtPosition((resource as dynamic).toString(), offset);

    if (entries == null || model.isDisposed()) {
      return null;
    }

    // Fetch lib files if necessary
    await _libFiles.fetchLibFilesIfNecessary((entries! as List)
        .map<Object?>((Object? entry) =>
            URI.parse((entry! as Map)['fileName'] as String))
        .toList());

    if (model.isDisposed()) {
      return null;
    }

    final List<Map<String, Object?>> result = <Map<String, Object?>>[];
    for (final Object? entry in (entries as List)) {
      final TsEditorModel? refModel =
          _libFiles.getOrCreateModel((entry! as Map)['fileName'] as String);
      if (refModel != null) {
        result.add(<String, Object?>{
          'uri': refModel.uri,
          'range': _textSpanToRange(refModel, (entry as Map)['textSpan']),
        });
      }
    }
    return result;
  }
}

// --- outline ------

/// 1:1: `export class OutlineAdapter`.
class OutlineAdapter extends Adapter {
  OutlineAdapter(TsWorkerGetter worker) : super(worker);

  Future<List<Map<String, Object?>>?> provideDocumentSymbols(
    TsEditorModel model,
    Object? token,
  ) async {
    final Object resource = model.uri;
    final Object worker = await _worker(<Object?>[resource]);

    if (model.isDisposed()) {
      return null;
    }

    final Object? root =
        await (worker as dynamic).getNavigationTree((resource as dynamic).toString());

    if (root == null || model.isDisposed()) {
      return null;
    }

    Map<String, Object?> convert(Object item, [String? containerLabel]) {
      final List<Object> spans =
          ((item as Map)['spans'] as List).cast<Object>();
      final List<Object?>? childItems = ((item as Map)['childItems']) as List<Object?>?;
      return <String, Object?>{
        'name': (item as Map)['text'],
        'detail': '',
        'kind': outlineTypeTable[(item as Map)['kind']] ??
            enums.SymbolKind.Variable,
        'range': _textSpanToRange(model, spans[0]),
        'selectionRange': _textSpanToRange(model, spans[0]),
        'tags': <Object>[],
        'children': childItems
            ?.map((Object? child) => convert(child!, (item as Map)['text'] as String))
            .toList(),
        'containerName': containerLabel,
      };
    }

    // Exclude the root node, as it alwas spans the entire document.
    final List<Object?>? rootChildItems = ((root as Map)['childItems']) as List<Object?>?;
    final List<Map<String, Object?>> result = rootChildItems != null
        ? rootChildItems.map((Object? item) => convert(item!)).toList()
        : <Map<String, Object?>>[];
    return result;
  }
}

/// 1:1: `export class Kind`.
class Kind {
  static const String unknown = '';
  static const String keyword = 'keyword';
  static const String script = 'script';
  static const String module = 'module';
  static const String class_ = 'class';
  static const String interface = 'interface';
  static const String type = 'type';
  static const String enum_ = 'enum';
  static const String variable = 'var';
  static const String localVariable = 'local var';
  static const String function = 'function';
  static const String localFunction = 'local function';
  static const String memberFunction = 'method';
  static const String memberGetAccessor = 'getter';
  static const String memberSetAccessor = 'setter';
  static const String memberVariable = 'property';
  static const String constructorImplementation = 'constructor';
  static const String callSignature = 'call';
  static const String indexSignature = 'index';
  static const String constructSignature = 'construct';
  static const String parameter = 'parameter';
  static const String typeParameter = 'type parameter';
  static const String primitiveType = 'primitive type';
  static const String label = 'label';
  static const String alias = 'alias';
  static const String const_ = 'const';
  static const String let = 'let';
  static const String warning = 'warning';
}

/// 1:1: `let outlineTypeTable` (module-level mutable table).
final Map<String, int> outlineTypeTable = _buildOutlineTypeTable();
Map<String, int> _buildOutlineTypeTable() {
  final Map<String, int> table = <String, int>{};
  table[Kind.module] = enums.SymbolKind.Module;
  table[Kind.class_] = enums.SymbolKind.Class;
  table[Kind.enum_] = enums.SymbolKind.Enum;
  table[Kind.interface] = enums.SymbolKind.Interface;
  table[Kind.memberFunction] = enums.SymbolKind.Method;
  table[Kind.memberVariable] = enums.SymbolKind.Property;
  table[Kind.memberGetAccessor] = enums.SymbolKind.Property;
  table[Kind.memberSetAccessor] = enums.SymbolKind.Property;
  table[Kind.variable] = enums.SymbolKind.Variable;
  table[Kind.const_] = enums.SymbolKind.Variable;
  table[Kind.localVariable] = enums.SymbolKind.Variable;
  table[Kind.variable] = enums.SymbolKind.Variable;
  table[Kind.function] = enums.SymbolKind.Function;
  table[Kind.localFunction] = enums.SymbolKind.Function;
  return table;
}

// --- formatting ----

/// 1:1: `export abstract class FormatHelper extends Adapter`.
abstract class FormatHelper extends Adapter {
  FormatHelper(TsWorkerGetter worker) : super(worker);

  /// 1:1: `protected static _convertOptions`.
  static Map<String, Object?> convertOptions(Map<String, Object?> options) {
    return <String, Object?>{
      'ConvertTabsToSpaces': options['insertSpaces'],
      'TabSize': options['tabSize'],
      'IndentSize': options['tabSize'],
      'IndentStyle': IndentStyle.Smart,
      'NewLineCharacter': '\n',
      'InsertSpaceAfterCommaDelimiter': true,
      'InsertSpaceAfterSemicolonInForStatements': true,
      'InsertSpaceBeforeAndAfterBinaryOperators': true,
      'InsertSpaceAfterKeywordsInControlFlowStatements': true,
      'InsertSpaceAfterFunctionKeywordForAnonymousFunctions': true,
      'InsertSpaceAfterOpeningAndBeforeClosingNonemptyParenthesis': false,
      'InsertSpaceAfterOpeningAndBeforeClosingNonemptyBrackets': false,
      'InsertSpaceAfterOpeningAndBeforeClosingTemplateStringBraces': false,
      'PlaceOpenBraceOnNewLineForControlBlocks': false,
      'PlaceOpenBraceOnNewLineForFunctions': false,
    };
  }

  /// 1:1: `protected _convertTextChanges`.
  Map<String, Object?> _convertTextChanges(TsEditorModel model, Object change) {
    return <String, Object?>{
      'text': (change as Map)['newText'],
      'range': _textSpanToRange(model, (change as Map)['span']),
    };
  }
}

/// 1:1: `export class FormatAdapter`.
class FormatAdapter extends FormatHelper {
  FormatAdapter(TsWorkerGetter worker) : super(worker);

  final bool canFormatMultipleRanges = false;

  Future<List<Map<String, Object?>>?> provideDocumentRangeFormattingEdits(
    TsEditorModel model,
    TsRange range,
    Map<String, Object?> options,
    Object? token,
  ) async {
    final Object resource = model.uri;
    final int startOffset = model.getOffsetAt(<String, Object?>{
      'lineNumber': range.startLineNumber,
      'column': range.startColumn,
    });
    final int endOffset = model.getOffsetAt(<String, Object?>{
      'lineNumber': range.endLineNumber,
      'column': range.endColumn,
    });
    final Object worker = await _worker(<Object?>[resource]);

    if (model.isDisposed()) {
      return null;
    }

    final Object? edits = await (worker as dynamic).getFormattingEditsForRange(
        (resource as dynamic).toString(),
        startOffset,
        endOffset,
        FormatHelper.convertOptions(options));

    if (edits == null || model.isDisposed()) {
      return null;
    }

    return (edits as List)
        .map((Object? edit) => _convertTextChanges(model, edit!))
        .toList();
  }
}

/// 1:1: `export class FormatOnTypeAdapter`.
class FormatOnTypeAdapter extends FormatHelper {
  FormatOnTypeAdapter(TsWorkerGetter worker) : super(worker);

  List<String> get autoFormatTriggerCharacters => <String>[';', '}', '\n'];

  Future<List<Map<String, Object?>>?> provideOnTypeFormattingEdits(
    TsEditorModel model,
    TsPosition position,
    String ch,
    Map<String, Object?> options,
    Object? token,
  ) async {
    final Object resource = model.uri;
    final int offset = model.getOffsetAt(position);
    final Object worker = await _worker(<Object?>[resource]);

    if (model.isDisposed()) {
      return null;
    }

    final Object? edits = await (worker as dynamic).getFormattingEditsAfterKeystroke(
        (resource as dynamic).toString(),
        offset,
        ch,
        FormatHelper.convertOptions(options));

    if (edits == null || model.isDisposed()) {
      return null;
    }

    return (edits as List)
        .map((Object? edit) => _convertTextChanges(model, edit!))
        .toList();
  }
}

// --- code actions ------

/// 1:1: `export class CodeActionAdaptor extends FormatHelper`.
class CodeActionAdaptor extends FormatHelper {
  CodeActionAdaptor(TsWorkerGetter worker) : super(worker);

  Future<Map<String, Object?>?> provideCodeActions(
    TsEditorModel model,
    TsRange range,
    Map<String, Object?> context,
    Object? token,
  ) async {
    final Object resource = model.uri;
    final int start = model.getOffsetAt(<String, Object?>{
      'lineNumber': range.startLineNumber,
      'column': range.startColumn,
    });
    final int end = model.getOffsetAt(<String, Object?>{
      'lineNumber': range.endLineNumber,
      'column': range.endColumn,
    });
    final Map<String, Object?> formatOptions =
        FormatHelper.convertOptions(model.getOptions());
    final List<int> errorCodes = ((context['markers'] as List?) ?? <Object>[])
        .where((Object? m) => (m! as Map)['code'] != null)
        // 1:1: TS `.map(Number)` — accepts both numeric and string codes.
        .map<int>((Object? m) {
      final Object? code = (m! as Map)['code'];
      return code is num ? code.toInt() : int.parse(code! as String);
    }).toList();
    final Object worker = await _worker(<Object?>[resource]);

    if (model.isDisposed()) {
      return null;
    }

    final Object? codeFixes = await (worker as dynamic).getCodeFixesAtPosition(
        (resource as dynamic).toString(), start, end, errorCodes, formatOptions);

    if (codeFixes == null || model.isDisposed()) {
      return <String, Object?>{
        'actions': <Object>[],
        'dispose': () {},
      };
    }

    final List<Map<String, Object?>> actions = <Map<String, Object?>>[];
    for (final Object? fix in (codeFixes as List)) {
      // Removes any 'make a new file'-type code fix
      final List<Object> changes =
          ((fix! as Map)['changes'] as List).cast<Object>();
      final bool hasNewFile =
          changes.any((Object? change) => (change! as Map)['isNewFile'] == true);
      if (hasNewFile) {
        continue;
      }
      actions.add(_tsCodeFixActionToMonacoCodeAction(model, context, fix));
    }

    return <String, Object?>{
      'actions': actions,
      'dispose': () {},
    };
  }

  Map<String, Object?> _tsCodeFixActionToMonacoCodeAction(
      TsEditorModel model, Map<String, Object?> context, Object codeFix) {
    final List<Map<String, Object?>> edits = <Map<String, Object?>>[];
    for (final Object? change in ((codeFix as Map)['changes'] as List)) {
      for (final Object? textChange
          in ((change! as Map)['textChanges'] as List)) {
        edits.add(<String, Object?>{
          'resource': model.uri,
          'versionId': null,
          'textEdit': <String, Object?>{
            'range': _textSpanToRange(model, (textChange! as Map)['span']),
            'text': (textChange as Map)['newText'],
          },
        });
      }
    }

    final Map<String, Object?> action = <String, Object?>{
      'title': (codeFix as Map)['description'],
      'edit': <String, Object?>{'edits': edits},
      'diagnostics': context['markers'],
      'kind': 'quickfix',
    };

    return action;
  }
}

// --- rename ----

/// 1:1: `export class RenameAdapter`.
class RenameAdapter extends Adapter {
  final LibFiles _libFiles;
  final TsLanguageFeaturesEnvironment env;

  RenameAdapter(this._libFiles, TsWorkerGetter worker, this.env) : super(worker);

  Future<Map<String, Object?>?> provideRenameEdits(
    TsEditorModel model,
    TsPosition position,
    String newName,
    Object? token,
  ) async {
    final Object resource = model.uri;
    final String fileName = (resource as dynamic).toString() as String;
    final int offset = model.getOffsetAt(position);
    final Object worker = await _worker(<Object?>[resource]);

    if (model.isDisposed()) {
      return null;
    }

    final Object renameInfo = await (worker as dynamic).getRenameInfo(
        fileName, offset,
        <String, Object?>{'allowRenameOfImportPath': false});
    if ((renameInfo as Map)['canRename'] == false) {
      // use explicit comparison so that the discriminated union gets resolved properly
      return <String, Object?>{
        'edits': <Object>[],
        'rejectReason': (renameInfo as Map)['localizedErrorMessage'],
      };
    }
    if ((renameInfo as Map)['fileToRename'] != null) {
      throw StateError('Renaming files is not supported.');
    }

    final Object? renameLocations = await (worker as dynamic).findRenameLocations(
      fileName,
      offset,
      /*strings*/ false,
      /*comments*/ false,
      /*prefixAndSuffix*/ false,
    );

    if (renameLocations == null || model.isDisposed()) {
      return null;
    }

    final List<Map<String, Object?>> edits = <Map<String, Object?>>[];
    for (final Object? renameLocation in (renameLocations as List)) {
      final TsEditorModel? locationModel =
          _libFiles.getOrCreateModel((renameLocation! as Map)['fileName'] as String);
      if (locationModel != null) {
        edits.add(<String, Object?>{
          'resource': locationModel.uri,
          'versionId': null,
          'textEdit': <String, Object?>{
            'range': _textSpanToRange(
                locationModel, (renameLocation as Map)['textSpan']),
            'text': newName,
          },
        });
      } else {
        throw StateError('Unknown file ${(renameLocation as Map)['fileName']}.');
      }
    }

    return <String, Object?>{'edits': edits};
  }
}

// --- inlay hints ----

/// 1:1: `export class InlayHintsAdapter`.
class InlayHintsAdapter extends Adapter {
  InlayHintsAdapter(TsWorkerGetter worker) : super(worker);

  Future<Map<String, Object?>?> provideInlayHints(
    TsEditorModel model,
    TsRange range,
    Object? token,
  ) async {
    final Object resource = model.uri;
    final String fileName = (resource as dynamic).toString() as String;
    final int start = model.getOffsetAt(<String, Object?>{
      'lineNumber': range.startLineNumber,
      'column': range.startColumn,
    });
    final int end = model.getOffsetAt(<String, Object?>{
      'lineNumber': range.endLineNumber,
      'column': range.endColumn,
    });
    final Object worker = await _worker(<Object?>[resource]);
    if (model.isDisposed()) {
      return null;
    }

    final List<Object> tsHints =
        await ((worker as dynamic).provideInlayHints(fileName, start, end) as Future)
            .then((dynamic v) => (v as List).cast<Object>());
    final List<Map<String, Object?>> hints = tsHints.map((Object? hint) {
      return <String, Object?>{
        ...(hint! as Map),
        'label': (hint as Map)['text'],
        'position': model.getPositionAt((hint as Map)['position'] as int),
        'kind': _convertHintKind((hint as Map)['kind'] as String?),
      };
    }).toList();
    return <String, Object?>{
      'hints': hints,
      'dispose': () {},
    };
  }

  int _convertHintKind(String? kind) {
    switch (kind) {
      case 'Parameter':
        return enums.InlayHintKind.Parameter;
      case 'Type':
        return enums.InlayHintKind.Type;
      default:
        return enums.InlayHintKind.Type;
    }
  }
}

class _Disposable implements IDisposable {
  _Disposable(this._dispose);
  final void Function() _dispose;
  @override
  void dispose() => _dispose();
}
