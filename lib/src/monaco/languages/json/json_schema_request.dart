// JSON Schema request seam: host schema loading and relative URI resolution.
//
// Port of the schema-fetching parts of `vscode-json-languageservice@5.3.11`
// (`jsonLanguageTypes.d.ts` `SchemaRequestService` / `WorkspaceContextService`,
// `jsonSchemaService.js` `JSONSchemaService.loadSchema`,
// `getSchemaFromProperty` and the relative-path branch of
// `resolveExternalLink`), plus the VS Code JSON language server's
// `workspaceContext` (`extensions/json-language-features/server/src/jsonServer.ts`
// `resolveRelativePath`) and Monaco's JSON worker equivalent
// (`src/languages/features/json/jsonWorker.ts` `resolvePath`/`joinPath`).
//
// The port's JSON core is synchronous (`JsonLanguageService.validate`,
// `complete`, `hover`, `documentColors`), while a host schema request is
// asynchronous. The types below are therefore consumed by the async entry
// points (`JsonLanguageService.*Async`, `JsonSchemaResolver.resolveAsync`,
// `SynchronousJsonLanguageExecutor`); the synchronous entry points keep the
// local-association behavior they had before remote loading was added.
//
// Pure Dart: no Flutter, no controller, no `Document`.

import 'dart:async';

/// Host callback that fetches one schema's text.
///
/// Mirrors upstream `SchemaRequestService` (`jsonLanguageTypes.d.ts`): returns
/// the schema's content, or `null`/an empty string for "no content", or throws
/// (rejects) a displayable error. It receives the resolved schema URI (relative
/// `$schema` values are resolved against the document URI before the call).
typedef JsonSchemaRequestService = Future<String?> Function(String uri);

/// Resolves [relativePath] against [resource] (a document or schema URI).
///
/// Mirrors upstream `WorkspaceContextService.resolveRelativePath`; the port's
/// default is [resolveJsonSchemaRelativePath], the same implementation the
/// VS Code JSON server and Monaco JSON worker install.
typedef JsonSchemaRelativePathResolver = String Function(
  String relativePath,
  String resource,
);

/// Default `workspaceContext.resolveRelativePath`:
/// `base = resource.substring(0, resource.lastIndexOf('/') + 1)` followed by
/// `Utils.resolvePath(URI.parse(base), relativePath).toString()`.
///
/// `./schema.json` / `../shared/schema.json` / bare relative names resolve
/// against the document's directory; an absolute path replaces the path while
/// keeping scheme/authority. Non-`//`-scheme values like `file:`/`http:` are
/// passed through unchanged by the callers before this helper is consulted.
String resolveJsonSchemaRelativePath(String relativePath, String resource) {
  final int lastSlash = resource.lastIndexOf('/');
  final String base = lastSlash >= 0
      ? resource.substring(0, lastSlash + 1)
      : '';
  try {
    return Uri.parse(base).resolve(relativePath).toString();
  } catch (_) {
    return '$base$relativePath';
  }
}

/// Whether [value] starts with a URI scheme (upstream `getSchemaFromProperty`'s
/// `/^\w[\w\d+.-]*:/` test). Relative `$schema` values (no scheme) are resolved
/// against the document URI before they are used as a lookup/request key.
bool jsonSchemaHasScheme(String value) {
  return _schemePattern.hasMatch(value);
}

final RegExp _schemePattern = RegExp(r'^\w[\w\d+.\-]*:');

/// Upstream `loadSchema` rejection formatting:
/// `error.toString()`, drop everything up to and including an `Error: ` prefix
/// (upstream's `split('Error: ')[1]`), drop one trailing `.`.
///
/// Dart `Exception('...')` has an `Exception: ` prefix where JavaScript has
/// `Error: `; that prefix is stripped too so a host throwing
/// `Exception('HTTP 404')` produces upstream's `HTTP 404` display text.
String jsonSchemaRequestErrorText(Object error) {
  String raw = error.toString();
  final List<String> errorSplit = raw.split('Error: ');
  if (errorSplit.length > 1) {
    raw = errorSplit[1];
  } else {
    const String exceptionPrefix = 'Exception: ';
    if (raw.startsWith(exceptionPrefix)) {
      raw = raw.substring(exceptionPrefix.length);
    }
  }
  if (raw.endsWith('.')) {
    raw = raw.substring(0, raw.length - 1);
  }
  return raw;
}
