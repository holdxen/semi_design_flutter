// ---------------------------------------------------------------------------
// Port of monaco-editor/src/languages/features/json/jsonWorker.ts (235 lines).
// Translated 1:1. Do not refactor.
//
// Adaptations: the external `vscode-json-languageservice` module is injected via
// [JsonLanguageServiceEnvironment] (getLanguageService / TextDocument factory /
// ClientCapabilities.LATEST); the TS global `fetch` has no Dart equivalent, so
// its availability is decided by [JsonLanguageServiceEnvironment.fetch] when
// initializing the module-level `defaultSchemaRequestService`. `worker.IWorkerContext`
// / mirror model / TextDocument carrier are reused from cssWorker.dart. The
// `vscode-uri` helpers resolve against the already-ported URI
// (base/common/uri.dart). `DiagnosticsOptions` uses a Map carrier
// (json/register.dart).
// ---------------------------------------------------------------------------

import 'dart:async' show Future;

import '../../../base/common/uri.dart' show URI, UriChange;
import '../css/css_worker.dart' show IWorkerContext, MirrorModel, TextDocument;

/// 1:1: module-level `defaultSchemaRequestService`. TS assigns it at load time
/// when the global `fetch` exists; Dart has no global `fetch`, so the guard is
/// decided by the injected fetch (`null` = `typeof fetch === 'undefined'`).
Future<String> Function(String url)? defaultSchemaRequestService;

/// 1:1: the module-load assignment `if (typeof fetch !== 'undefined') { ... }`.
/// Dart interfaces share no constructor body with implementations, so both
/// [JsonLanguageServiceEnvironment] and headless harnesses call this explicitly.
void initDefaultSchemaRequestService(Future<Object?>? Function(String)? fetch) {
  if (fetch != null) {
    defaultSchemaRequestService = (String url) async {
      final Object response = (await fetch(url)) as Object;
      return (await ((response as dynamic).text() as Future)) as String;
    };
  }
}

/// 1:1: erased `jsonService.Position` — narrow positional carrier.
class JsonPosition {
  JsonPosition(this.line, this.character);
  final int line;
  final int character;
}

class JsonRange {
  JsonRange(this.start, this.end);
  final JsonPosition start;
  final JsonPosition end;
}

/// 1:1: environment seam for the external json language service module.
class JsonLanguageServiceEnvironment {
  JsonLanguageServiceEnvironment({
    required this.getLanguageService,
    required this.createTextDocument,
    required this.clientCapabilitiesLatest,
    this.fetch,
  }) {
    // 1:1: `if (typeof fetch !== 'undefined') { defaultSchemaRequestService = ... }`
    initDefaultSchemaRequestService(fetch);
  }

  final Object Function(Map<String, Object?> options) getLanguageService;
  final TextDocument Function(
      String uri, String languageId, int version, String value) createTextDocument;
  /// 1:1: `jsonService.ClientCapabilities.LATEST`.
  final Object clientCapabilitiesLatest;
  /// TS global `fetch`; `null` emulates `typeof fetch === 'undefined'`.
  final Future<Object?>? Function(String)? fetch;
}

/// 1:1: `interface ICreateData`.
class ICreateData {
  ICreateData({
    required this.languageId,
    required this.languageSettings,
    required this.enableSchemaRequest,
  });
  final String languageId;
  final Map<String, Object?> languageSettings;
  final bool enableSchemaRequest;
}

/// 1:1: `export class JSONWorker`.
class JSONWorker {
  final IWorkerContext _ctx;
  final JsonLanguageServiceEnvironment _env;
  late final Object _languageService;
  late final Map<String, Object?> _languageSettings;
  late final String _languageId;

  JSONWorker(this._ctx, this._env, ICreateData createData) {
    _languageSettings = createData.languageSettings;
    _languageId = createData.languageId;
    _languageService = _env.getLanguageService(<String, Object?>{
      'workspaceContext': <String, Object?>{
        'resolveRelativePath': (String relativePath, String resource) {
          final String base =
              resource.substring(0, resource.lastIndexOf('/') + 1);
          return resolvePath(base, relativePath);
        },
      },
      'schemaRequestService':
          createData.enableSchemaRequest ? defaultSchemaRequestService : null,
      'clientCapabilities': _env.clientCapabilitiesLatest,
    });
    (_languageService as dynamic).configure(_languageSettings);
  }

  Future<List<Object>> doValidation(String uri) async {
    final TextDocument? document = getTextDocument(uri);
    if (document != null) {
      final Object jsonDocument =
          (_languageService as dynamic).parseJSONDocument(document);
      return (_languageService as dynamic)
          .doValidation(document, jsonDocument, _languageSettings) as List<Object>;
    }
    return <Object>[];
  }

  Future<Object?> doComplete(String uri, JsonPosition position) async {
    final TextDocument? document = getTextDocument(uri);
    if (document == null) {
      return null;
    }
    final Object jsonDocument =
        (_languageService as dynamic).parseJSONDocument(document);
    return (_languageService as dynamic)
        .doComplete(document, position, jsonDocument);
  }

  Future<Object> doResolve(Object item) async {
    return (_languageService as dynamic).doResolve(item);
  }

  Future<Object?> doHover(String uri, JsonPosition position) async {
    final TextDocument? document = getTextDocument(uri);
    if (document == null) {
      return null;
    }
    final Object jsonDocument =
        (_languageService as dynamic).parseJSONDocument(document);
    return (_languageService as dynamic).doHover(document, position, jsonDocument);
  }

  Future<List<Object>> format(
      String uri, JsonRange? range, Map<String, Object?> options) async {
    final TextDocument? document = getTextDocument(uri);
    if (document == null) {
      return <Object>[];
    }
    // 1:1: TS passes `range! /* TODO */`.
    return (_languageService as dynamic).format(document, range, options)
        as List<Object>;
  }

  Future<bool> resetSchema(String uri) async {
    return (_languageService as dynamic).resetSchema(uri) as bool;
  }

  Future<List<Object>> findDocumentSymbols(String uri) async {
    final TextDocument? document = getTextDocument(uri);
    if (document == null) {
      return <Object>[];
    }
    final Object jsonDocument =
        (_languageService as dynamic).parseJSONDocument(document);
    return (_languageService as dynamic)
        .findDocumentSymbols2(document, jsonDocument) as List<Object>;
  }

  Future<List<Object>> findDocumentColors(String uri) async {
    final TextDocument? document = getTextDocument(uri);
    if (document == null) {
      return <Object>[];
    }
    final Object jsonDocument =
        (_languageService as dynamic).parseJSONDocument(document);
    return (_languageService as dynamic)
        .findDocumentColors(document, jsonDocument) as List<Object>;
  }

  Future<List<Object>> getColorPresentations(
      String uri, Object color, JsonRange range) async {
    final TextDocument? document = getTextDocument(uri);
    if (document == null) {
      return <Object>[];
    }
    final Object jsonDocument =
        (_languageService as dynamic).parseJSONDocument(document);
    return (_languageService as dynamic)
        .getColorPresentations(document, jsonDocument, color, range) as List<Object>;
  }

  Future<List<Object>> getFoldingRanges(
      String uri,
      [Map<String, Object?>? context]) async {
    final TextDocument? document = getTextDocument(uri);
    if (document == null) {
      return <Object>[];
    }
    return (_languageService as dynamic)
        .getFoldingRanges(document, context) as List<Object>;
  }

  Future<List<Object>> getSelectionRanges(
      String uri, List<JsonPosition> positions) async {
    final TextDocument? document = getTextDocument(uri);
    if (document == null) {
      return <Object>[];
    }
    final Object jsonDocument =
        (_languageService as dynamic).parseJSONDocument(document);
    return (_languageService as dynamic)
        .getSelectionRanges(document, positions, jsonDocument) as List<Object>;
  }

  Future<Object?> parseJSONDocument(String uri) async {
    final TextDocument? document = getTextDocument(uri);
    if (document == null) {
      return null;
    }
    return (_languageService as dynamic).parseJSONDocument(document);
  }

  Future<List<Object>> getMatchingSchemas(String uri) async {
    final TextDocument? document = getTextDocument(uri);
    if (document == null) {
      return <Object>[];
    }
    final Object jsonDocument =
        (_languageService as dynamic).parseJSONDocument(document);
    return (_languageService as dynamic)
        .getMatchingSchemas(document, jsonDocument) as List<Object>;
  }

  /// 1:1: `_getTextDocument(uri)` — exposed for headless replay.
  TextDocument? getTextDocument(String uri) {
    for (final MirrorModel model in _ctx.getMirrorModels()) {
      if (model.uriString() == uri) {
        return _env.createTextDocument(
            uri, _languageId, model.version, model.value);
      }
    }
    return null;
  }
}

// URI path utilities, will (hopefully) move to vscode-uri

const int _slash = 0x2f; // '/'.charCodeAt(0)
const int _dot = 0x2e; // '.'.charCodeAt(0)

bool isAbsolutePath(String path) {
  return path.codeUnitAt(0) == _slash;
}

String resolvePath(String uriString, String path) {
  if (isAbsolutePath(path)) {
    final URI uri = URI.parse(uriString);
    final List<String> parts = path.split('/');
    return uri.withChanges(UriChange(path: normalizePath(parts))).toString();
  }
  return joinPath(uriString, <String>[path]);
}

String normalizePath(List<String> parts) {
  final List<String> newParts = <String>[];
  for (final String part in parts) {
    if (part.isEmpty || (part.length == 1 && part.codeUnitAt(0) == _dot)) {
      // ignore
    } else if (part.length == 2 &&
        part.codeUnitAt(0) == _dot &&
        part.codeUnitAt(1) == _dot) {
      // 1:1: JS `pop()` on an empty array is a no-op; Dart `removeLast()` throws.
      if (newParts.isNotEmpty) {
        newParts.removeLast();
      }
    } else {
      newParts.add(part);
    }
  }
  if (parts.length > 1 && parts[parts.length - 1].isEmpty) {
    newParts.add('');
  }
  String res = newParts.join('/');
  if (parts[0].isEmpty) {
    res = '/' + res;
  }
  return res;
}

String joinPath(String uriString, [List<String> paths = const <String>[]]) {
  final URI uri = URI.parse(uriString);
  final List<String> parts = uri.path.split('/');
  for (final String path in paths) {
    parts.addAll(path.split('/'));
  }
  return uri.withChanges(UriChange(path: normalizePath(parts))).toString();
}

/// 1:1: `export function create(ctx, createData)` — the external jsonService
/// module rides along as the injected environment.
JSONWorker createJsonWorker(IWorkerContext ctx,
        JsonLanguageServiceEnvironment env, ICreateData createData) =>
    JSONWorker(ctx, env, createData);
