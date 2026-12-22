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
// Also ports `jsonSchemaService.js` `normalizeId` /
// `normalizeResourceForMatching` (both `vscode-uri`
// `URI.parse(...).toString(true)`) and `toDisplayString` (`URI.fsPath`), plus
// `Utils.resolvePath`'s literal-POSIX-path relative resolution and the
// standard `toString()` encoding that precedes `normalizeId`.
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
///
/// [relativePath] is treated as a literal POSIX path, exactly like upstream
/// `Utils.resolvePath(URI.parse(base), relativePath)` (it is *not* parsed as a
/// URI reference): dot segments are collapsed, `?`/`#`/`%` are path
/// characters and are percent-encoded by `.toString()`. For example
/// `./schema.json?x=1` becomes `file:///…/schema.json%3Fx%3D1` and
/// `Schema%20A.json` becomes `file:///…/Schema%2520A.json`; after
/// [normalizeJsonSchemaId] those keys are `…/schema.json%3Fx=1` and
/// `…/Schema%20A.json` respectively (matching upstream `normalizeId`).
String resolveJsonSchemaRelativePath(String relativePath, String resource) {
  final int lastSlash = resource.lastIndexOf('/');
  final String base = lastSlash >= 0
      ? resource.substring(0, lastSlash + 1)
      : '';
  try {
    final _VscodeUriParts? parsed = _parseVscodeUri(base);
    if (parsed == null) return '$base$relativePath';
    String basePath = parsed.path;
    bool slashAdded = false;
    if (basePath.isEmpty || !basePath.startsWith('/')) {
      basePath = '/$basePath';
      slashAdded = true;
    }
    String resolvedPath = _resolvePosixPath(basePath, relativePath);
    if (slashAdded &&
        resolvedPath.startsWith('/') &&
        parsed.authority.isEmpty) {
      resolvedPath = resolvedPath.substring(1);
    }
    return _formatVscodeUri(
      _VscodeUriParts(
        scheme: parsed.scheme,
        authority: parsed.authority,
        path: resolvedPath,
        query: parsed.query,
        fragment: parsed.fragment,
      ),
      skipEncoding: false,
    );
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

// ---------------------------------------------------------------------------
// URI normalization — a port of `vscode-uri`'s `URI.parse` + `toString` as
// used by upstream `jsonSchemaService.js`:
//
//   function normalizeId(id) {
//       try { return vscode_uri_1.URI.parse(id).toString(true); }
//       catch (e) { return id; }
//   }
//   function normalizeResourceForMatching(resource) {
//       try {
//           return vscode_uri_1.URI.parse(resource)
//               .with({ fragment: null, query: null }).toString(true);
//       } catch (e) { return resource; }
//   }
//
// `toString(true)` is `skipEncoding`: components are percent-decoded once at
// parse time and re-emitted with only `#`/`?` encoded (`%23`/`%3F`) in the
// path/query; the fragment is emitted raw. `URI.parse` keeps the scheme's
// case, lowercases nothing itself (formatting lowercases the authority host
// only), lowercases a `file:` drive letter, adds the `//` authority marker
// for `file:`/authority URIs, resolves the implicit `file` scheme for
// scheme-less inputs, and **does not** collapse dot segments or otherwise
// canonicalize paths. Invalid URIs (bad scheme, `//` path without authority,
// relative path with authority) make `normalizeId` return the input
// unchanged (the upstream `catch (e) { return id; }` branch).
// ---------------------------------------------------------------------------

/// Upstream `normalizeId`: `URI.parse(id).toString(true)`, returning [id]
/// unchanged when `URI.parse` rejects it.
///
/// Examples (see the upstream oracle in `test/monaco/languages/json`):
///   * `HTTP://Example.COM/A%20B` → `HTTP://example.com/A B` (scheme case
///     kept, host lowercased, percent-decoded);
///   * `http://example.com/a%2Fb` → `http://example.com/a/b` (reserved
///     percent escapes decode too);
///   * `http://example.com/a%23b` → `http://example.com/a%23b` (`#`/`?`
///     decoded in the path/query are re-encoded);
///   * `http://example.com/a/../b` → unchanged (no dot-segment collapse);
///   * `http://example.com/a?x=1` → query kept; `...?x=1#` → trailing empty
///     fragment dropped; `...#frag` → fragment kept (percent-decoded, raw);
///   * `foo/bar` → `file:///foo/bar` (implicit `file` scheme, leading slash);
///   * `file:///C:/X` → `file:///c:/X` (drive letter lowercase).
String normalizeJsonSchemaId(String id) {
  final _VscodeUriParts? parsed = _parseVscodeUri(id);
  if (parsed == null) return id;
  return _formatVscodeUri(parsed, skipEncoding: true);
}

/// Upstream `normalizeResourceForMatching`: the [normalizeJsonSchemaId]
/// canonicalization with query and fragment removed (used for `fileMatch`
/// glob matching, e.g. a document URI `file:///a%20b/item.json?v=1#x` matches
/// with `file:///a b/item.json`).
String normalizeJsonSchemaResourceForMatching(String resource) {
  final _VscodeUriParts? parsed = _parseVscodeUri(resource);
  if (parsed == null) return resource;
  return _formatVscodeUri(
    _VscodeUriParts(
      scheme: parsed.scheme,
      authority: parsed.authority,
      path: parsed.path,
      query: '',
      fragment: '',
    ),
    skipEncoding: true,
  );
}

/// Upstream `toDisplayString` (`jsonSchemaService.js`): `file:` URIs are
/// shown as a filesystem path (`URI.fsPath`, ignoring query/fragment), anything
/// else (and unparseable input) stays as given.
///
/// `URI.fsPath` = `vscode-uri` `uriToFsPath(uri, false)`: an authority gives
/// `//authority/path`; a drive-letter path (`/C:/…` or `C:/…`) drops the
/// leading `/` and lowercases the drive; every other path is returned as
/// parsed (percent-decoded, dot segments *not* collapsed — Dart's
/// `Uri.toFilePath()` would normalize them). Scheme comparison is
/// case-sensitive like upstream (`FILE:///…` is not shown as a path).
String jsonSchemaDisplayUri(String uri) {
  final _VscodeUriParts? parsed = _parseVscodeUri(uri);
  if (parsed == null || parsed.scheme != 'file') return uri;
  final String path = parsed.path;
  if (parsed.authority.isNotEmpty && path.length > 1) {
    return '//${parsed.authority}$path';
  }
  if (path.length >= 3 &&
      path.codeUnitAt(0) == 0x2F &&
      ((path.codeUnitAt(1) >= 0x41 && path.codeUnitAt(1) <= 0x5A) ||
          (path.codeUnitAt(1) >= 0x61 && path.codeUnitAt(1) <= 0x7A)) &&
      path.codeUnitAt(2) == 0x3A) {
    return '${path[1].toLowerCase()}${path.substring(2)}';
  }
  return path;
}

/// The components of a `vscode-uri` URI after `URI.parse` (percent-decoded,
/// implicit `file` scheme, `_referenceResolution` applied, validated).
class _VscodeUriParts {
  const _VscodeUriParts({
    required this.scheme,
    required this.authority,
    required this.path,
    required this.query,
    required this.fragment,
  });

  final String scheme;
  final String authority;
  final String path;
  final String query;
  final String fragment;
}

// `vscode-uri`'s `_regexp`.
final RegExp _uriRegExp = RegExp(
  r'^(([^:/?#]+?):)?(\/\/([^/?#]*))?([^?#]*)(\?([^#]*))?(#(.*))?',
);

// `vscode-uri`'s `_schemePattern`.
final RegExp _uriSchemePattern = RegExp(r'^\w[\w\d+.\-]*$');

// `vscode-uri`'s `_rEncodedAsHex`.
final RegExp _encodedAsHex = RegExp(r'(%[0-9A-Za-z][0-9A-Za-z])+');

/// `vscode-uri` `URI.parse(value)` (non-strict), returning `null` when its
/// `_validateUri` throws (upstream `normalizeId`/`normalizeResourceForMatching`
/// catch that and return the raw input).
_VscodeUriParts? _parseVscodeUri(String value) {
  final RegExpMatch? match = _uriRegExp.firstMatch(value);
  if (match == null) return null;
  final String rawScheme = match.group(2) ?? '';
  // `_schemeFix(scheme, false)`: a missing scheme becomes `file`.
  final String scheme = rawScheme.isEmpty ? 'file' : rawScheme;
  final String authority = _percentDecode(match.group(4) ?? '');
  String path = _percentDecode(match.group(5) ?? '');
  final String query = _percentDecode(match.group(7) ?? '');
  final String fragment = _percentDecode(match.group(9) ?? '');
  // `_referenceResolution`.
  if (scheme == 'https' || scheme == 'http' || scheme == 'file') {
    if (path.isEmpty) {
      path = '/';
    } else if (!path.startsWith('/')) {
      path = '/$path';
    }
  }
  // `_validateUri`.
  if (scheme.isNotEmpty && !_uriSchemePattern.hasMatch(scheme)) return null;
  if (path.isNotEmpty) {
    if (authority.isNotEmpty) {
      if (!path.startsWith('/')) return null;
    } else if (path.startsWith('//')) {
      return null;
    }
  }
  return _VscodeUriParts(
    scheme: scheme,
    authority: authority,
    path: path,
    query: query,
    fragment: fragment,
  );
}

/// `vscode-uri` `_asFormatted(uri, skipEncoding)`.
String _formatVscodeUri(_VscodeUriParts uri, {required bool skipEncoding}) {
  String encode(String component, bool isPath, bool isAuthority) {
    if (skipEncoding) return _encodeUriComponentMinimal(component);
    return _encodeUriComponentFast(component, isPath, isAuthority);
  }

  String res = '';
  String scheme = uri.scheme;
  String authority = uri.authority;
  String path = uri.path;
  if (scheme.isNotEmpty) res += '$scheme:';
  if (authority.isNotEmpty || scheme == 'file') res += '//';
  if (authority.isNotEmpty) {
    int idx = authority.indexOf('@');
    if (idx != -1) {
      final String userinfo = authority.substring(0, idx);
      authority = authority.substring(idx + 1);
      idx = userinfo.lastIndexOf(':');
      if (idx == -1) {
        res += encode(userinfo, false, false);
      } else {
        res += encode(userinfo.substring(0, idx), false, false);
        res += ':';
        res += encode(userinfo.substring(idx + 1), false, true);
      }
      res += '@';
    }
    authority = authority.toLowerCase();
    idx = authority.lastIndexOf(':');
    if (idx == -1) {
      res += encode(authority, false, true);
    } else {
      res += encode(authority.substring(0, idx), false, true);
      res += authority.substring(idx);
    }
  }
  if (path.isNotEmpty) {
    // Lowercase windows drive letters in `/C:` or `C:`.
    if (path.length >= 3 &&
        path.codeUnitAt(0) == 0x2F &&
        path.codeUnitAt(2) == 0x3A) {
      final int code = path.codeUnitAt(1);
      if (code >= 0x41 && code <= 0x5A) {
        path = '/${String.fromCharCode(code + 0x20)}:${path.substring(3)}';
      }
    } else if (path.length >= 2 && path.codeUnitAt(1) == 0x3A) {
      final int code = path.codeUnitAt(0);
      if (code >= 0x41 && code <= 0x5A) {
        path = '${String.fromCharCode(code + 0x20)}:${path.substring(2)}';
      }
    }
    res += encode(path, true, false);
  }
  if (uri.query.isNotEmpty) {
    res += '?';
    res += encode(uri.query, false, false);
  }
  if (uri.fragment.isNotEmpty) {
    res += '#';
    res += skipEncoding
        ? uri.fragment
        : _encodeUriComponentFast(uri.fragment, false, false);
  }
  return res;
}

/// `vscode-uri` `percentDecode` + `decodeURIComponentGraceful`: one
/// `decodeURIComponent` per run of `%XX` triplets; a run that fails to decode
/// is retried after its first three characters, leaving the invalid triplet
/// as-is. Dart's `Uri.decodeComponent` throws on invalid hex or UTF-8, like
/// JS `decodeURIComponent`.
String _percentDecode(String str) {
  if (!_encodedAsHex.hasMatch(str)) return str;
  return str.replaceAllMapped(
    _encodedAsHex,
    (Match match) => _decodeUriComponentGraceful(match.group(0)!),
  );
}

String _decodeUriComponentGraceful(String str) {
  try {
    return Uri.decodeComponent(str);
  } catch (_) {
    if (str.length > 3) {
      return str.substring(0, 3) +
          _decodeUriComponentGraceful(str.substring(3));
    }
    return str;
  }
}

/// `vscode-uri` `encodeURIComponentMinimal`: `skipEncoding` output leaves
/// almost everything literal and only escapes `#`/`?` (so a decoded path
/// cannot open a query/fragment).
String _encodeUriComponentMinimal(String component) {
  if (!component.contains('#') && !component.contains('?')) return component;
  return component.replaceAll('#', '%23').replaceAll('?', '%3F');
}

/// `vscode-uri` `encodeURIComponentFast`: unreserved characters plus `/` for
/// paths and `[]:` for authorities stay literal; ASCII reserved characters
/// use the `encodeTable` escapes and everything else is UTF-8 percent-encoded
/// through `encodeURIComponent` (Dart `Uri.encodeComponent` matches JS).
String _encodeUriComponentFast(
  String component,
  bool isPath,
  bool isAuthority,
) {
  StringBuffer? res;
  int nativeEncodePos = -1;
  void flushNative(int end) {
    if (nativeEncodePos == -1) return;
    res!.write(Uri.encodeComponent(component.substring(nativeEncodePos, end)));
    nativeEncodePos = -1;
  }

  for (int pos = 0; pos < component.length; pos++) {
    final int code = component.codeUnitAt(pos);
    final bool literal =
        (code >= 0x61 && code <= 0x7A) || // a-z
        (code >= 0x41 && code <= 0x5A) || // A-Z
        (code >= 0x30 && code <= 0x39) || // 0-9
        code == 0x2D || // -
        code == 0x2E || // .
        code == 0x5F || // _
        code == 0x7E || // ~
        (isPath && code == 0x2F) ||
        (isAuthority && code == 0x5B) ||
        (isAuthority && code == 0x5D) ||
        (isAuthority && code == 0x3A);
    if (literal) {
      flushNative(pos);
      if (res != null) res.write(component[pos]);
      continue;
    }
    res ??= StringBuffer(component.substring(0, pos));
    final String? escaped = _uriEncodeTable[code];
    if (escaped != null) {
      flushNative(pos);
      res.write(escaped);
    } else if (nativeEncodePos == -1) {
      nativeEncodePos = pos;
    }
  }
  if (nativeEncodePos != -1) {
    res!.write(Uri.encodeComponent(component.substring(nativeEncodePos)));
  }
  return res?.toString() ?? component;
}

// `vscode-uri` `encodeTable`.
const Map<int, String> _uriEncodeTable = <int, String>{
  0x3A: '%3A', // :
  0x2F: '%2F', // /
  0x3F: '%3F', // ?
  0x23: '%23', // #
  0x5B: '%5B', // [
  0x5D: '%5D', // ]
  0x40: '%40', // @
  0x21: '%21', // !
  0x24: '%24', // $
  0x26: '%26', // &
  0x27: '%27', // '
  0x28: '%28', // (
  0x29: '%29', // )
  0x2A: '%2A', // *
  0x2B: '%2B', // +
  0x2C: '%2C', // ,
  0x3B: '%3B', // ;
  0x3D: '%3D', // =
  0x20: '%20', // space
};

/// `path.posix.resolve(basePath, relativePath)` for the base form
/// `Utils.resolvePath` uses (always an absolute path, so the right-hand side
/// is joined and normalized): collapse `.`/`..` segments and repeated `/`,
/// drop trailing slashes (except `/`), and treat a leading `/` on
/// [relativePath] as absolute.
String _resolvePosixPath(String basePath, String relativePath) {
  final String joined;
  if (relativePath.startsWith('/')) {
    joined = relativePath;
  } else if (basePath.endsWith('/')) {
    joined = '$basePath$relativePath';
  } else {
    joined = '$basePath/$relativePath';
  }
  final List<String> segments = <String>[];
  for (final String segment in joined.split('/')) {
    if (segment.isEmpty || segment == '.') continue;
    if (segment == '..') {
      if (segments.isNotEmpty) segments.removeLast();
      continue;
    }
    segments.add(segment);
  }
  return '/${segments.join('/')}';
}
