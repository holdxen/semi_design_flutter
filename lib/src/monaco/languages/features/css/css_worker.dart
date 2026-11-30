// ---------------------------------------------------------------------------
// Port of monaco-editor/src/languages/features/css/cssWorker.ts (240 lines).
// Translated 1:1. Do not refactor.
//
// Adaptations: the external `vscode-css-languageservice` module is injected via
// [CssLanguageServiceEnvironment] (factory per language id + TextDocument
// carrier factory), so the worker can be replayed headlessly. `worker.IWorkerContext`
// is a narrow carrier.
// ---------------------------------------------------------------------------

import 'dart:async' show Future;

import './register.dart' show LanguageServiceDefaults;

/// 1:1: subset of `worker.IWorkerContext` / mirror model.
class MirrorModel {
  MirrorModel({required this.uri, required this.version, required this.value});
  final Object uri;
  final int version;
  final String value;
  String uriString() => uri.toString();
}

abstract class IWorkerContext {
  List<MirrorModel> getMirrorModels();
}

/// 1:1: erased `cssService.*` types — narrow positional carriers.
class CssPosition {
  CssPosition(this.lineNumber, this.column);
  final int lineNumber;
  final int column;
}

class CssRange {
  CssRange(this.start, this.end);
  final CssPosition start;
  final CssPosition end;
}

class TextDocument {
  TextDocument({required this.uri, required this.languageId, required this.version,
    required this.getText});
  final String uri;
  final String languageId;
  final int version;
  final String Function() getText;

  static TextDocument create(
      String uri, String languageId, int version, String value) =>
      TextDocument(
          uri: uri, languageId: languageId, version: version, getText: () => value);
}

/// 1:1: environment seam for the external css language service module.
class CssLanguageServiceEnvironment {
  CssLanguageServiceEnvironment({
    required this.getCSSLanguageService,
    required this.getLESSLanguageService,
    required this.getSCSSLanguageService,
    required this.newCSSDataProvider,
    required this.createTextDocument,
  });

  final Object Function(Map<String, Object?> options) getCSSLanguageService;
  final Object Function(Map<String, Object?> options) getLESSLanguageService;
  final Object Function(Map<String, Object?> options) getSCSSLanguageService;
  final Object Function(Object data) newCSSDataProvider;
  final TextDocument Function(String uri, String languageId, int version, String value)
      createTextDocument;
}

/// 1:1: `interface ICreateData`.
class ICreateData {
  ICreateData({required this.languageId, required this.options});
  final String languageId;
  final LanguageServiceDefaults options;
}

/// 1:1: `export class CSSWorker`.
class CSSWorker {
  final IWorkerContext _ctx;
  final CssLanguageServiceEnvironment _env;
  late final Object _languageService;
  late final LanguageServiceDefaults _languageSettings;
  late final String _languageId;

  CSSWorker(this._ctx, this._env, ICreateData createData) {
    _languageSettings = createData.options;
    _languageId = createData.languageId;

    final Object? data = _languageSettings.options['data'];
    final Object? useDefaultDataProvider = data is Map
        ? data['useDefaultDataProvider']
        : null;
    final List<Object> customDataProviders = <Object>[];
    if (data is Map && data['dataProviders'] is Map) {
      final Map providers = data['dataProviders'] as Map;
      providers.forEach((Object? id, Object? provider) {
        customDataProviders.add(_env.newCSSDataProvider(provider!));
      });
    }
    final Map<String, Object?> lsOptions = <String, Object?>{
      'customDataProviders': customDataProviders,
      'useDefaultDataProvider': useDefaultDataProvider,
    };

    switch (_languageId) {
      case 'css':
        _languageService = _env.getCSSLanguageService(lsOptions);
        break;
      case 'less':
        _languageService = _env.getLESSLanguageService(lsOptions);
        break;
      case 'scss':
        _languageService = _env.getSCSSLanguageService(lsOptions);
        break;
      default:
        throw StateError('Invalid language id: ' + _languageId);
    }
    (_languageService as dynamic).configure(_languageSettings.options);
  }

  /// 1:1: `getTextDocument(uri)`.
  TextDocument? getTextDocument(String uri) {
    for (final MirrorModel model in _ctx.getMirrorModels()) {
      if (model.uriString() == uri) {
        return _env.createTextDocument(uri, _languageId, model.version, model.value);
      }
    }
    return null;
  }

  Future<List<Object>> doValidation(String uri) async {
    final TextDocument? document = getTextDocument(uri);
    if (document != null) {
      final Object stylesheet = (_languageService as dynamic).parseStylesheet(document);
      return (_languageService as dynamic).doValidation(document, stylesheet) as List<Object>;
    }
    return <Object>[];
  }

  Future<Object?> doComplete(String uri, CssPosition position) async {
    final TextDocument? document = getTextDocument(uri);
    if (document == null) {
      return null;
    }
    final Object stylesheet = (_languageService as dynamic).parseStylesheet(document);
    return (_languageService as dynamic).doComplete(document, position, stylesheet);
  }

  Future<Object?> doHover(String uri, CssPosition position) async {
    final TextDocument? document = getTextDocument(uri);
    if (document == null) {
      return null;
    }
    final Object stylesheet = (_languageService as dynamic).parseStylesheet(document);
    return (_languageService as dynamic).doHover(document, position, stylesheet);
  }

  Future<Object?> findDefinition(String uri, CssPosition position) async {
    final TextDocument? document = getTextDocument(uri);
    if (document == null) {
      return null;
    }
    final Object stylesheet = (_languageService as dynamic).parseStylesheet(document);
    return (_languageService as dynamic).findDefinition(document, position, stylesheet);
  }

  Future<List<Object>> findReferences(String uri, CssPosition position) async {
    final TextDocument? document = getTextDocument(uri);
    if (document == null) {
      return <Object>[];
    }
    final Object stylesheet = (_languageService as dynamic).parseStylesheet(document);
    return (_languageService as dynamic).findReferences(document, position, stylesheet) as List<Object>;
  }

  Future<List<Object>> findDocumentHighlights(String uri, CssPosition position) async {
    final TextDocument? document = getTextDocument(uri);
    if (document == null) {
      return <Object>[];
    }
    final Object stylesheet = (_languageService as dynamic).parseStylesheet(document);
    return (_languageService as dynamic).findDocumentHighlights(document, position, stylesheet) as List<Object>;
  }

  Future<List<Object>> findDocumentSymbols(String uri) async {
    final TextDocument? document = getTextDocument(uri);
    if (document == null) {
      return <Object>[];
    }
    final Object stylesheet = (_languageService as dynamic).parseStylesheet(document);
    return (_languageService as dynamic).findDocumentSymbols(document, stylesheet) as List<Object>;
  }

  Future<List<Object>> doCodeActions(
      String uri, CssRange range, Object context) async {
    final TextDocument? document = getTextDocument(uri);
    if (document == null) {
      return <Object>[];
    }
    final Object stylesheet = (_languageService as dynamic).parseStylesheet(document);
    return (_languageService as dynamic).doCodeActions(document, range, context, stylesheet) as List<Object>;
  }

  Future<List<Object>> findDocumentColors(String uri) async {
    final TextDocument? document = getTextDocument(uri);
    if (document == null) {
      return <Object>[];
    }
    final Object stylesheet = (_languageService as dynamic).parseStylesheet(document);
    return (_languageService as dynamic).findDocumentColors(document, stylesheet) as List<Object>;
  }

  Future<List<Object>> getColorPresentations(
      String uri, Object color, CssRange range) async {
    final TextDocument? document = getTextDocument(uri);
    if (document == null) {
      return <Object>[];
    }
    final Object stylesheet = (_languageService as dynamic).parseStylesheet(document);
    return (_languageService as dynamic).getColorPresentations(document, stylesheet, color, range) as List<Object>;
  }

  Future<List<Object>> getFoldingRanges(String uri, [Map<String, Object?>? context]) async {
    final TextDocument? document = getTextDocument(uri);
    if (document == null) {
      return <Object>[];
    }
    return (_languageService as dynamic).getFoldingRanges(document, context) as List<Object>;
  }

  Future<List<Object>> getSelectionRanges(
      String uri, List<CssPosition> positions) async {
    final TextDocument? document = getTextDocument(uri);
    if (document == null) {
      return <Object>[];
    }
    final Object stylesheet = (_languageService as dynamic).parseStylesheet(document);
    return (_languageService as dynamic).getSelectionRanges(document, positions, stylesheet) as List<Object>;
  }

  Future<Object?> doRename(String uri, CssPosition position, String newName) async {
    final TextDocument? document = getTextDocument(uri);
    if (document == null) {
      return null;
    }
    final Object stylesheet = (_languageService as dynamic).parseStylesheet(document);
    return (_languageService as dynamic).doRename(document, position, newName, stylesheet);
  }

  Future<List<Object>> format(String uri, CssRange? range, Map<String, Object?> options) async {
    final TextDocument? document = getTextDocument(uri);
    if (document == null) {
      return <Object>[];
    }
    final Map<String, Object?> settings = <String, Object?>{
      ..._languageSettings.options['format'] as Map<String, Object?>? ?? <String, Object?>{},
      ...options,
    };
    return (_languageService as dynamic).format(document, range, settings) as List<Object>;
  }
}

/// 1:1: `export function create(ctx, createData)`.
CSSWorker createCssWorker(
    IWorkerContext ctx, CssLanguageServiceEnvironment env, ICreateData createData) =>
    CSSWorker(ctx, env, createData);
