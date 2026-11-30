// ---------------------------------------------------------------------------
// Port of monaco-editor/src/languages/features/html/htmlWorker.ts (165 lines).
// Translated 1:1. Do not refactor.
//
// Adaptations: the external `vscode-html-languageservice` module is injected via
// [HtmlLanguageServiceEnvironment]; `worker.IWorkerContext` / mirror model are
// reused from cssWorker.dart. Options use Map carriers (html/register.dart).
// ---------------------------------------------------------------------------

import 'dart:async' show Future;

import '../css/css_worker.dart' show IWorkerContext, MirrorModel;

/// 1:1: erased `htmlService.*` types — narrow positional carriers.
class HtmlPosition {
  HtmlPosition(this.lineNumber, this.column);
  final int lineNumber;
  final int column;
}

class HtmlRange {
  HtmlRange(this.start, this.end);
  final HtmlPosition start;
  final HtmlPosition end;
}

class HtmlTextDocument {
  HtmlTextDocument({
    required this.uri,
    required this.languageId,
    required this.version,
    required this.getText,
  });
  final String uri;
  final String languageId;
  final int version;
  final String Function() getText;
}

/// 1:1: environment seam for the external html language service module.
class HtmlLanguageServiceEnvironment {
  HtmlLanguageServiceEnvironment({
    required this.getLanguageService,
    required this.newHTMLDataProvider,
    required this.createTextDocument,
  });

  final Object Function(Map<String, Object?> options) getLanguageService;
  final Object Function(String id, Object data) newHTMLDataProvider;
  final HtmlTextDocument Function(
      String uri, String languageId, int version, String value) createTextDocument;
}

/// 1:1: `interface ICreateData`.
class ICreateData {
  ICreateData({required this.languageId, required this.languageSettings});
  final String languageId;
  final Map<String, Object?> languageSettings;
}

/// 1:1: `export class HTMLWorker`.
class HTMLWorker {
  final IWorkerContext _ctx;
  final HtmlLanguageServiceEnvironment _env;
  late final Object _languageService;
  late final Map<String, Object?> _languageSettings;
  late final String _languageId;

  HTMLWorker(this._ctx, this._env, ICreateData createData) {
    _languageSettings = createData.languageSettings;
    _languageId = createData.languageId;

    final Object? data = _languageSettings['data'];
    final Object? useDefaultDataProvider =
        data is Map ? data['useDefaultDataProvider'] : null;
    final List<Object> customDataProviders = <Object>[];
    if (data is Map && data['dataProviders'] is Map) {
      final Map providers = data['dataProviders'] as Map;
      providers.forEach((Object? id, Object? provider) {
        customDataProviders.add(_env.newHTMLDataProvider(id as String, provider!));
      });
    }
    _languageService = _env.getLanguageService(<String, Object?>{
      'useDefaultDataProvider': useDefaultDataProvider,
      'customDataProviders': customDataProviders,
    });
  }

  /// 1:1: `_getTextDocument(uri)`.
  HtmlTextDocument? getTextDocument(String uri) {
    for (final MirrorModel model in _ctx.getMirrorModels()) {
      if (model.uriString() == uri) {
        return _env.createTextDocument(
            uri, _languageId, model.version, model.value);
      }
    }
    return null;
  }

  Future<Object?> doComplete(String uri, HtmlPosition position) async {
    final HtmlTextDocument? document = getTextDocument(uri);
    if (document == null) {
      return null;
    }
    final Object htmlDocument =
        (_languageService as dynamic).parseHTMLDocument(document);
    return (_languageService as dynamic)
        .doComplete(document, position, htmlDocument, _languageSettings['suggest']);
  }

  Future<List<Object>> format(
      String uri, HtmlRange range, Map<String, Object?> options) async {
    final HtmlTextDocument? document = getTextDocument(uri);
    if (document == null) {
      return <Object>[];
    }
    final Map<String, Object?> formattingOptions = <String, Object?>{
      ..._languageSettings['format'] as Map<String, Object?>? ?? <String, Object?>{},
      ...options,
    };
    return (_languageService as dynamic).format(document, range, formattingOptions) as List<Object>;
  }

  Future<Object?> doHover(String uri, HtmlPosition position) async {
    final HtmlTextDocument? document = getTextDocument(uri);
    if (document == null) {
      return null;
    }
    final Object htmlDocument =
        (_languageService as dynamic).parseHTMLDocument(document);
    return (_languageService as dynamic).doHover(document, position, htmlDocument);
  }

  Future<List<Object>> findDocumentHighlights(
      String uri, HtmlPosition position) async {
    final HtmlTextDocument? document = getTextDocument(uri);
    if (document == null) {
      return <Object>[];
    }
    final Object htmlDocument =
        (_languageService as dynamic).parseHTMLDocument(document);
    return (_languageService as dynamic).findDocumentHighlights(document, position, htmlDocument) as List<Object>;
  }

  Future<List<Object>> findDocumentLinks(String uri) async {
    final HtmlTextDocument? document = getTextDocument(uri);
    if (document == null) {
      return <Object>[];
    }
    return (_languageService as dynamic).findDocumentLinks(document, null) as List<Object>;
  }

  Future<List<Object>> findDocumentSymbols(String uri) async {
    final HtmlTextDocument? document = getTextDocument(uri);
    if (document == null) {
      return <Object>[];
    }
    final Object htmlDocument =
        (_languageService as dynamic).parseHTMLDocument(document);
    return (_languageService as dynamic).findDocumentSymbols(document, htmlDocument) as List<Object>;
  }

  Future<List<Object>> getFoldingRanges(
      String uri, [Map<String, Object?>? context]) async {
    final HtmlTextDocument? document = getTextDocument(uri);
    if (document == null) {
      return <Object>[];
    }
    return (_languageService as dynamic).getFoldingRanges(document, context) as List<Object>;
  }

  Future<List<Object>> getSelectionRanges(
      String uri, List<HtmlPosition> positions) async {
    final HtmlTextDocument? document = getTextDocument(uri);
    if (document == null) {
      return <Object>[];
    }
    return (_languageService as dynamic).getSelectionRanges(document, positions) as List<Object>;
  }

  Future<Object?> doRename(
      String uri, HtmlPosition position, String newName) async {
    final HtmlTextDocument? document = getTextDocument(uri);
    if (document == null) {
      return null;
    }
    final Object htmlDocument =
        (_languageService as dynamic).parseHTMLDocument(document);
    return (_languageService as dynamic).doRename(document, position, newName, htmlDocument);
  }
}

/// 1:1: `export function create(ctx, createData)`.
HTMLWorker createHtmlWorker(
    IWorkerContext ctx, HtmlLanguageServiceEnvironment env, ICreateData createData) =>
    HTMLWorker(ctx, env, createData);
