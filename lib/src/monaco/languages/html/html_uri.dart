// Minimal URI component math for HTML document-link targets.
//
// Port of the `vscode-uri@3.0.8` subset that
// `vscode-html-languageservice@5.2.0`'s `services/htmlLinks.js`
// (`validateAndCleanURI`) depends on: non-strict `URI.parse`, `with(query:
// null)` / `with(fragment: null)` and `toString(skipEncoding: true)`.
//
// Upstream behavior this port preserves (all recorded in
// `test/monaco/languages/html/reference/upstream_html_reference.json`):
//   * `URI.parse` is non-strict: a value without a scheme is treated as a
//     `file` URI and its path gets a leading `/` (`_schemeFix` +
//     `_referenceResolution` in vscode-uri). `<a href="a.html?v=1#top">` in a
//     document without a `documentContext` therefore resolves to the target
//     `file:///a.html` after the query/fragment cleaning below.
//   * components are percent-decoded on parse (`percentDecode`, only matching
//     `%XX` runs).
//   * `toString(skipEncoding: true)` uses `encodeURIComponentMinimal`, which
//     only escapes `#` and `?` (so non-ASCII like `😀` stays readable and
//     `a.html?v=1#top` becomes `a.html%3Fv=1%23top`).
//
// Documented differences from vscode-uri:
//   * the Windows drive-letter lower-casing in `_asFormatted` is not ported
//     (the HTML link service targets documents and workspace files, not
//     `C:\` paths);
//   * `UriError` is `HtmlUriException` here and only carries the message.
//
// Pure Dart: no Flutter, no controller, no `Document`.

/// Thrown by [HtmlUri] validation, mirroring vscode-uri `UriError`.
class HtmlUriException implements Exception {
  const HtmlUriException(this.message);

  final String message;

  @override
  String toString() => 'HtmlUriException($message)';
}

final RegExp _uriPattern = RegExp(
  r'^(([^:/?#]+?):)?(\/\/([^/?#]*))?([^?#]*)(\?([^#]*))?(#(.*))?',
);
final RegExp _schemePattern = RegExp(r'^\w[\w\d+.-]*$');
final RegExp _percentEncodedAsHex = RegExp(r'(%[0-9A-Za-z][0-9A-Za-z])+');
final RegExp _singleSlashStart = RegExp(r'^\/');
final RegExp _doubleSlashStart = RegExp(r'^\/\/');

const String _charHash = '#';
const String _charQuestion = '?';

/// Encodes only the characters that cannot appear unencoded in a URI
/// component (`encodeURIComponentMinimal` in vscode-uri).
String _encodeMinimal(String value) {
  final StringBuffer buffer = StringBuffer();
  for (int i = 0; i < value.length; i++) {
    final int code = value.codeUnitAt(i);
    if (code == 35) {
      buffer.write('%23');
    } else if (code == 63) {
      buffer.write('%3F');
    } else {
      buffer.write(value[i]);
    }
  }
  return buffer.toString();
}

String _percentDecode(String value) {
  if (!_percentEncodedAsHex.hasMatch(value)) return value;
  return value.replaceAllMapped(_percentEncodedAsHex, (Match match) {
    final String encoded = match.group(0)!;
    try {
      return Uri.decodeComponent(encoded);
    } catch (_) {
      return encoded;
    }
  });
}

/// URI components (`vscode-uri` `URI`).
class HtmlUri {
  const HtmlUri({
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

  /// `URI.parse` (non-strict): path-only values become `file` URIs.
  factory HtmlUri.parse(String value) {
    final Match? match = _uriPattern.firstMatch(value);
    if (match == null) {
      return const HtmlUri(scheme: 'file', path: '/');
    }
    String scheme = match.group(2) ?? '';
    String path = match.group(5) ?? '';
    // `_schemeFix`: non-strict parsing falls back to the file scheme.
    if (scheme.isEmpty) scheme = 'file';
    // `_referenceResolution`.
    if (scheme == 'https' || scheme == 'http' || scheme == 'file') {
      if (path.isEmpty) {
        path = '/';
      } else if (!path.startsWith('/')) {
        path = '/$path';
      }
    }
    final HtmlUri result = HtmlUri(
      scheme: scheme,
      authority: _percentDecode(match.group(4) ?? ''),
      path: _percentDecode(path),
      query: _percentDecode(match.group(7) ?? ''),
      fragment: _percentDecode(match.group(9) ?? ''),
    );
    _validate(result);
    return result;
  }

  /// `URI.with({ query: null })`.
  HtmlUri withQueryNull() => HtmlUri(
    scheme: scheme,
    authority: authority,
    path: path,
    fragment: fragment,
  );

  /// `URI.with({ fragment: null })`.
  HtmlUri withFragmentNull() => HtmlUri(
    scheme: scheme,
    authority: authority,
    path: path,
    query: query,
  );

  /// `URI.toString(skipEncoding: true)` (`_asFormatted` with the minimal
  /// encoder).
  String toStringSkipEncoding() {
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
      String rest = authority;
      final int atIndex = rest.indexOf('@');
      if (atIndex != -1) {
        final String userinfo = rest.substring(0, atIndex);
        rest = rest.substring(atIndex + 1);
        final int colonIndex = userinfo.lastIndexOf(':');
        if (colonIndex == -1) {
          buffer.write(_encodeMinimal(userinfo));
        } else {
          buffer
            ..write(_encodeMinimal(userinfo.substring(0, colonIndex)))
            ..write(':')
            ..write(_encodeMinimal(userinfo.substring(colonIndex + 1)));
        }
        buffer.write('@');
      }
      rest = rest.toLowerCase();
      final int portIndex = rest.lastIndexOf(':');
      if (portIndex == -1) {
        buffer.write(_encodeMinimal(rest));
      } else {
        buffer
          ..write(_encodeMinimal(rest.substring(0, portIndex)))
          ..write(rest.substring(portIndex));
      }
    }
    if (path.isNotEmpty) {
      buffer.write(_encodeMinimal(path));
    }
    if (query.isNotEmpty) {
      buffer
        ..write(_charQuestion)
        ..write(_encodeMinimal(query));
    }
    if (fragment.isNotEmpty) {
      buffer
        ..write(_charHash)
        ..write(fragment);
    }
    return buffer.toString();
  }

  static void _validate(HtmlUri uri) {
    if (uri.scheme.isNotEmpty && !_schemePattern.hasMatch(uri.scheme)) {
      throw const HtmlUriException('Scheme contains illegal characters.');
    }
    if (uri.path.isNotEmpty) {
      if (uri.authority.isNotEmpty) {
        if (!_singleSlashStart.hasMatch(uri.path)) {
          throw const HtmlUriException(
            'If a URI contains an authority component, then the path '
            'component must either be empty or begin with a slash ("/") '
            'character',
          );
        }
      } else if (_doubleSlashStart.hasMatch(uri.path)) {
        throw const HtmlUriException(
          'If a URI does not contain an authority component, then the path '
          'cannot begin with two slash characters ("//")',
        );
      }
    }
  }

  @override
  bool operator ==(Object other) =>
      other is HtmlUri &&
      other.scheme == scheme &&
      other.authority == authority &&
      other.path == path &&
      other.query == query &&
      other.fragment == fragment;

  @override
  int get hashCode => Object.hash(scheme, authority, path, query, fragment);

  @override
  String toString() => toStringSkipEncoding();
}
