// Minimal URI and path math for CSS / SCSS / LESS document-link targets.
//
// Port of the `vscode-uri@3.0.8` + `path-browserify@1.0.1` subset that
// `vscode-css-languageservice@6.2.14` uses for document links:
//
//   * `services/cssNavigation.js`:
//       `resolveModuleReference` (`dirname`, `joinPath`),
//       `resolvePathToModule` (`joinPath`, `dirname`),
//       `resolveReference` (`joinPath` for `importAliases`),
//       `getModuleNameFromPath`;
//   * `services/scssNavigation.js`:
//       `toPathVariations` (`URI.parse`, `Utils.basename`, `Utils.dirname`,
//       `Utils.joinPath`, `toString(true)`);
//   * `utils/resources.js`: `dirname` / `joinPath` over `URI.parse(...).
//       toString(true)`.
//   * VS Code `extensions/css-language-features/server/src/utils/
//       documentContext.ts` (`getDocumentContext`): `Utils.dirname`,
//       `Utils.resolvePath`, `toString(true)`.
//
// Fidelity notes (all pinned by
// `test/monaco/languages/css/reference/upstream_css_document_links_reference.json`):
//   * `CssUri.parse` is non-strict: a value without a scheme is a `file` URI,
//     and the `http` / `https` / `file` schemes force a leading `/` on the
//     path (`_schemeFix` + `_referenceResolution`).
//   * parse percent-decodes every component (`%20` -> space); `toString(true)`
//     (`skipEncoding`) then only re-encodes `#` and `?` in the path, so
//     non-ASCII and spaces stay readable while `a.css?v=1#top` becomes
//     `a.css%3Fv=1%23top` when treated as a path segment.
//   * `joinPath` (posix `path.join` + `normalize`) resolves `.` / `..`,
//     collapses repeated slashes and preserves a trailing slash; `resolvePath`
//     (posix `path.resolve`) removes trailing slashes and applies
//     `vscode-uri`'s "abstract path" leading-slash add/strip dance, which is
//     what lets a relative target under `untitled:` resolve to
//     `untitled:base.css`.
//   * `dirname` uses posix `path.dirname` semantics (trailing separators
//     ignored, `'/'` for a top-level segment, unchanged for empty/`'/'`).
//
// Not ported (unused by CSS links): `fsPath`, Windows drive/UNC handling,
// `UriError` exceptions on `with()` (CSS link resolution only builds paths
// through the helpers above), `extname`.
//
// Pure Dart: no Flutter, no controller, no `Document`.

/// URI components (`vscode-uri` `URI`).
class CssUri {
  const CssUri({
    this.scheme = '',
    this.authority = '',
    this.path = '',
    this.query = '',
    this.fragment = '',
  });

  final String scheme;
  final String authority;
  final String path;
  final String query;
  final String fragment;

  /// `URI.parse(value, false)` (`_regexp` + `_schemeFix` +
  /// `_referenceResolution` + per-component percent-decoding).
  factory CssUri.parse(String value) {
    final Match? match = _uriPattern.firstMatch(value);
    if (match == null) {
      // `new Uri('', '', '', '', '', false)` -> scheme 'file', path '/'.
      return const CssUri(scheme: 'file', path: '/');
    }
    String scheme = match.group(2) ?? '';
    if (scheme.isEmpty) scheme = 'file';
    String path = _percentDecode(match.group(5) ?? '');
    switch (scheme) {
      case 'https':
      case 'http':
      case 'file':
        if (path.isEmpty) {
          path = '/';
        } else if (path[0] != '/') {
          path = '/$path';
        }
        break;
    }
    return CssUri(
      scheme: scheme,
      authority: _percentDecode(match.group(4) ?? ''),
      path: path,
      query: _percentDecode(match.group(7) ?? ''),
      fragment: _percentDecode(match.group(9) ?? ''),
    );
  }

  /// `URI.with({ path })`: the other components are kept, the new path goes
  /// through `_referenceResolution` for `http` / `https` / `file`.
  CssUri withPath(String newPath) {
    String path = newPath;
    switch (scheme) {
      case 'https':
      case 'http':
      case 'file':
        if (path.isEmpty) {
          path = '/';
        } else if (path[0] != '/') {
          path = '/$path';
        }
        break;
    }
    return CssUri(
      scheme: scheme,
      authority: authority,
      path: path,
      query: query,
      fragment: fragment,
    );
  }

  /// `URI.toString(skipEncoding)`. [skipEncoding] is what every CSS link
  /// helper passes (`toString(true)`); the full encoder is kept for parity.
  @override
  String toString({bool skipEncoding = false}) {
    final StringBuffer buffer = StringBuffer();
    if (scheme.isNotEmpty) {
      buffer
        ..write(scheme)
        ..write(':');
    }
    if (authority.isNotEmpty || scheme == 'file') {
      buffer.write('//');
    }
    if (authority.isNotEmpty) {
      String auth = authority;
      final int at = auth.indexOf('@');
      if (at != -1) {
        final String userinfo = auth.substring(0, at);
        auth = auth.substring(at + 1);
        final int colon = userinfo.lastIndexOf(':');
        if (colon == -1) {
          buffer.write(
            _encode(
              userinfo,
              skipEncoding: skipEncoding,
              isPath: false,
              isAuthority: false,
            ),
          );
        } else {
          buffer
            ..write(
              _encode(
                userinfo.substring(0, colon),
                skipEncoding: skipEncoding,
                isPath: false,
                isAuthority: false,
              ),
            )
            ..write(':')
            ..write(
              _encode(
                userinfo.substring(colon + 1),
                skipEncoding: skipEncoding,
                isPath: false,
                isAuthority: true,
              ),
            );
        }
        buffer.write('@');
      }
      auth = auth.toLowerCase();
      final int colon = auth.lastIndexOf(':');
      if (colon == -1) {
        buffer.write(
          _encode(
            auth,
            skipEncoding: skipEncoding,
            isPath: false,
            isAuthority: true,
          ),
        );
      } else {
        buffer
          ..write(
            _encode(
              auth.substring(0, colon),
              skipEncoding: skipEncoding,
              isPath: false,
              isAuthority: true,
            ),
          )
          ..write(auth.substring(colon));
      }
    }
    if (path.isNotEmpty) {
      String p = path;
      // Lower-case windows drive letters in `/C:/...` and `C:/...` (as
      // `_asFormatted` does), keeping the rest untouched.
      if (p.length >= 3 && p.codeUnitAt(0) == 0x2F && p.codeUnitAt(2) == 0x3A) {
        final int code = p.codeUnitAt(1);
        if (code >= 0x41 && code <= 0x5A) {
          p = '/${String.fromCharCode(code + 32)}:${p.substring(3)}';
        }
      } else if (p.length >= 2 && p.codeUnitAt(1) == 0x3A) {
        final int code = p.codeUnitAt(0);
        if (code >= 0x41 && code <= 0x5A) {
          p = '${String.fromCharCode(code + 32)}:${p.substring(2)}';
        }
      }
      buffer.write(
        _encode(
          p,
          skipEncoding: skipEncoding,
          isPath: true,
          isAuthority: false,
        ),
      );
    }
    if (query.isNotEmpty) {
      buffer
        ..write('?')
        ..write(
          _encode(
            query,
            skipEncoding: skipEncoding,
            isPath: false,
            isAuthority: false,
          ),
        );
    }
    if (fragment.isNotEmpty) {
      buffer
        ..write('#')
        ..write(
          skipEncoding
              ? fragment
              : _encode(
                  fragment,
                  skipEncoding: false,
                  isPath: false,
                  isAuthority: false,
                ),
        );
    }
    return buffer.toString();
  }
}

/// `vscode-uri` `Utils` + posix path helpers used by the CSS link service.
abstract final class CssUriUtils {
  /// `Utils.joinPath(uri, ...paths)` -> `uri.with({ path: posix.join(...) })`.
  static CssUri joinPath(CssUri uri, List<String> paths) {
    return uri.withPath(_posixJoin(<String>[uri.path, ...paths]));
  }

  /// `Utils.resolvePath(uri, ...paths)` -> `uri.with({ path: posix.resolve(...) })`.
  static CssUri resolvePath(CssUri uri, String path) {
    String base = uri.path;
    bool slashAdded = false;
    if (base.isEmpty || base[0] != '/') {
      base = '/$base';
      slashAdded = true;
    }
    String resolved = _posixResolve(base, path);
    if (slashAdded &&
        resolved.isNotEmpty &&
        resolved[0] == '/' &&
        uri.authority.isEmpty) {
      resolved = resolved.substring(1);
    }
    return uri.withPath(resolved);
  }

  /// `Utils.dirname(uri)` (posix `path.dirname`, `'.'` -> `''`).
  static CssUri dirname(CssUri uri) {
    if (uri.path.isEmpty || uri.path == '/') return uri;
    String path = _posixDirname(uri.path);
    if (path == '.') path = '';
    return uri.withPath(path);
  }

  /// `Utils.basename(uri)` (posix `path.basename`).
  static String basename(CssUri uri) => _posixBasename(uri.path);
}

// ---------------------------------------------------------------------------
// Percent decoding / encoding (`vscode-uri` `percentDecode`,
// `encodeURIComponentMinimal`, `encodeURIComponentFast`).
// ---------------------------------------------------------------------------

final RegExp _uriPattern = RegExp(
  r'^(([^:/?#]+?):)?(\/\/([^/?#]*))?([^?#]*)(\?([^#]*))?(#(.*))?',
);
final RegExp _encodedAsHex = RegExp(r'(%[0-9A-Za-z][0-9A-Za-z])+');

String _percentDecode(String value) {
  if (!_encodedAsHex.hasMatch(value)) return value;
  return value.replaceAllMapped(_encodedAsHex, (Match match) {
    final String encoded = match.group(0)!;
    try {
      return Uri.decodeComponent(encoded);
    } catch (_) {
      return _decodeGraceful(encoded);
    }
  });
}

String _decodeGraceful(String value) {
  try {
    return Uri.decodeComponent(value);
  } catch (_) {
    if (value.length > 3) {
      return value.substring(0, 3) + _decodeGraceful(value.substring(3));
    }
    return value;
  }
}

const Map<int, String> _encodeTable = <int, String>{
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

String _encode(
  String uriComponent, {
  required bool skipEncoding,
  required bool isPath,
  required bool isAuthority,
}) {
  if (skipEncoding) {
    // `encodeURIComponentMinimal`: only '#' and '?' are escaped.
    String? result;
    for (int pos = 0; pos < uriComponent.length; pos++) {
      final int code = uriComponent.codeUnitAt(pos);
      if (code == 0x23 || code == 0x3F) {
        result ??= uriComponent.substring(0, pos);
        result += _encodeTable[code]!;
      } else if (result != null) {
        result += uriComponent[pos];
      }
    }
    return result ?? uriComponent;
  }
  String? result;
  int nativeEncodePos = -1;
  for (int pos = 0; pos < uriComponent.length; pos++) {
    final int code = uriComponent.codeUnitAt(pos);
    final bool unreserved =
        (code >= 0x61 && code <= 0x7A) ||
        (code >= 0x41 && code <= 0x5A) ||
        (code >= 0x30 && code <= 0x39) ||
        code == 0x2D ||
        code == 0x2E ||
        code == 0x5F ||
        code == 0x7E ||
        (isPath && code == 0x2F) ||
        (isAuthority && code == 0x5B) ||
        (isAuthority && code == 0x5D) ||
        (isAuthority && code == 0x3A);
    if (unreserved) {
      if (nativeEncodePos != -1) {
        result =
            (result ?? '') +
            Uri.encodeComponent(uriComponent.substring(nativeEncodePos, pos));
        nativeEncodePos = -1;
      }
      if (result != null) result += uriComponent[pos];
    } else {
      result ??= uriComponent.substring(0, pos);
      final String? escaped = _encodeTable[code];
      if (escaped != null) {
        if (nativeEncodePos != -1) {
          result += Uri.encodeComponent(
            uriComponent.substring(nativeEncodePos, pos),
          );
          nativeEncodePos = -1;
        }
        result += escaped;
      } else if (nativeEncodePos == -1) {
        nativeEncodePos = pos;
      }
    }
  }
  if (nativeEncodePos != -1) {
    result =
        (result ?? '') +
        Uri.encodeComponent(uriComponent.substring(nativeEncodePos));
  }
  return result ?? uriComponent;
}

// ---------------------------------------------------------------------------
// `path-browserify@1.0.1` posix subset (`utils.js` in vscode-uri uses
// `require('path').posix`, which the UMD bundle resolves to this polyfill).
// ---------------------------------------------------------------------------

/// `path.posix.normalize`.
String _posixNormalize(String path) {
  if (path.isEmpty) return '.';
  final bool isAbsolute = path.codeUnitAt(0) == 0x2F;
  final bool trailingSeparator = path.codeUnitAt(path.length - 1) == 0x2F;
  var result = _normalizeString(path, !isAbsolute);
  if (result.isEmpty && !isAbsolute) result = '.';
  if (result.isNotEmpty && trailingSeparator) result += '/';
  return isAbsolute ? '/$result' : result;
}

/// `path.posix.join`.
String _posixJoin(List<String> parts) {
  String? joined;
  for (final String part in parts) {
    if (part.isEmpty) continue;
    joined = joined == null ? part : '$joined/$part';
  }
  if (joined == null) return '.';
  return _posixNormalize(joined);
}

/// `path.posix.resolve(base, ref)` (the two-argument form used by
/// `Utils.resolvePath`).
String _posixResolve(String base, String ref) {
  String combined = '';
  bool isAbsolute = false;
  if (ref.isNotEmpty) {
    combined = ref;
    isAbsolute = ref.codeUnitAt(0) == 0x2F;
  }
  if (!isAbsolute && base.isNotEmpty) {
    combined = combined.isEmpty ? base : '$base/$combined';
    isAbsolute = base.codeUnitAt(0) == 0x2F;
  }
  final String normalized = _normalizeString(combined, !isAbsolute);
  if (isAbsolute) {
    return normalized.isNotEmpty ? '/$normalized' : '/';
  }
  return normalized.isNotEmpty ? normalized : '.';
}

/// `path-browserify` `normalizeString(path, allowAboveRoot)` (the exact
/// bundled algorithm from `vscode-uri@3.0.8`'s `lib/umd/index.js`).
String _normalizeString(String path, bool allowAboveRoot) {
  String res = '';
  int lastSegmentLength = 0;
  int lastSlash = -1;
  int dots = 0;
  int code = 0;
  for (int i = 0; i <= path.length; ++i) {
    if (i < path.length) {
      code = path.codeUnitAt(i);
    } else {
      if (code == 0x2F) break;
      code = 0x2F;
    }
    if (code == 0x2F) {
      if (lastSlash == i - 1 || dots == 1) {
        // noop
      } else if (lastSlash != i - 1 && dots == 2) {
        if (res.length < 2 ||
            lastSegmentLength != 2 ||
            res.codeUnitAt(res.length - 1) != 0x2E ||
            res.codeUnitAt(res.length - 2) != 0x2E) {
          if (res.length > 2) {
            final int lastSlashIndex = res.lastIndexOf('/');
            if (lastSlashIndex != res.length - 1) {
              if (lastSlashIndex == -1) {
                res = '';
                lastSegmentLength = 0;
              } else {
                res = res.substring(0, lastSlashIndex);
                lastSegmentLength = res.length - 1 - res.lastIndexOf('/');
              }
              lastSlash = i;
              dots = 0;
              continue;
            }
          } else if (res.length == 2 || res.length == 1) {
            res = '';
            lastSegmentLength = 0;
            lastSlash = i;
            dots = 0;
            continue;
          }
          if (allowAboveRoot) {
            if (res.isNotEmpty) {
              res += '/..';
            } else {
              res = '..';
            }
            lastSegmentLength = 2;
          }
        }
      } else {
        if (res.isNotEmpty) {
          res += '/${path.substring(lastSlash + 1, i)}';
        } else {
          res = path.substring(lastSlash + 1, i);
        }
        lastSegmentLength = i - lastSlash - 1;
      }
      lastSlash = i;
      dots = 0;
    } else if (code == 0x2E && dots != -1) {
      ++dots;
    } else {
      dots = -1;
    }
  }
  return res;
}

/// `path.posix.dirname` (path-browserify).
String _posixDirname(String path) {
  if (path.isEmpty) return '.';
  final int first = path.codeUnitAt(0);
  final bool isAbsolute = first == 0x2F;
  int index = -1;
  bool matchedSlash = true;
  for (int i = path.length - 1; i >= 1; --i) {
    if (path.codeUnitAt(i) == 0x2F) {
      if (!matchedSlash) {
        index = i;
        break;
      }
    } else {
      matchedSlash = false;
    }
  }
  if (index == -1) return isAbsolute ? '/' : '.';
  if (isAbsolute && index == 1) return '//';
  return path.substring(0, index);
}

/// `path.posix.basename` (path-browserify, no extension argument).
String _posixBasename(String path) {
  int start = 0;
  int end = -1;
  bool matchedSlash = true;
  for (int i = path.length - 1; i >= 0; --i) {
    if (path.codeUnitAt(i) == 0x2F) {
      if (!matchedSlash) {
        start = i + 1;
        break;
      }
    } else if (end == -1) {
      matchedSlash = false;
      end = i + 1;
    }
  }
  if (end == -1) return '';
  return path.substring(start, end);
}
