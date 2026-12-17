// `DocumentContext` implementations for HTML document links.
//
// Port of VS Code `extensions/html-language-features/server/src/utils/
// documentContext.ts` (`getDocumentContext(documentUri, workspaceFolders)`),
// the resolver VS Code's HTML language server passes to
// `vscode-html-languageservice`'s `findDocumentLinks`.
//
// Upstream contract (`DocumentContext.resolveReference(ref, base?)`):
//   * a reference with a scheme is returned unchanged;
//   * a `/`-rooted reference resolves against the workspace folder that
//     contains the document (or falls through when no folder contains it);
//   * otherwise the reference resolves against `base` (default: the document
//     URI) when the base scheme is hierarchical (`http`, `https`, `file` or
//     the document's own scheme); non-hierarchical bases (e.g. a `<base
//     href="command:...">`) resolve to `undefined`.
//
// Documented differences from upstream (vscode-uri vs Dart `Uri`):
//   * upstream `Utils.resolvePath` drops a trailing slash of a `<base
//     href="sub/">` resolution (so a later relative link resolves against the
//     *parent* directory, captured as `links[base_tag].withContext`);
//     [HtmlWorkspaceDocumentContext] keeps it (RFC 3986 behavior), so
//     `sub/`-based targets differ — recorded in the reference and asserted
//     explicitly by the link tests;
//   * Dart `Uri` percent-encodes non-ASCII path segments in `toString()`;
//     [HtmlWorkspaceDocumentContext] rebuilds the string from
//     `Uri.pathSegments`/`Uri.path` so e.g. `😀.html` stays unencoded like
//     upstream `toString(skipEncoding: true)`.
//
// Pure Dart: `dart:core` `Uri` only; no Flutter, no controller, no `Document`.

import 'html_uri.dart';

/// Upstream `DocumentContext` (only the member the HTML link service uses).
abstract class HtmlDocumentContext {
  /// Resolves [reference] against [base]; `null` mirrors upstream `undefined`.
  String? resolveReference(String reference, String base);
}

/// Mirrors VS Code's `getDocumentContext`: document URI plus workspace
/// folders.
class HtmlWorkspaceDocumentContext implements HtmlDocumentContext {
  HtmlWorkspaceDocumentContext({
    required this.documentUri,
    List<String>? workspaceFolders,
  }) : workspaceFolders = workspaceFolders ?? const <String>[];

  /// URI of the document being linked from.
  final String documentUri;

  /// Workspace folder URIs (`file:///...`), checked for `/`-rooted references.
  final List<String> workspaceFolders;

  static final RegExp _schemePrefix = RegExp(r'^\w[\w\d+.-]*:');
  static const Set<String> _hierarchicalSchemes = <String>{
    'http',
    'https',
    'file',
  };

  String? _rootFolder() {
    for (final String folder in workspaceFolders) {
      final String folderUri =
          folder.endsWith('/') ? folder : '$folder/';
      if (documentUri.startsWith(folderUri)) return folderUri;
    }
    return null;
  }

  @override
  String? resolveReference(String reference, String base) {
    if (_schemePrefix.hasMatch(reference)) return reference;
    if (reference.startsWith('/')) {
      final String? folderUri = _rootFolder();
      if (folderUri != null) return folderUri + reference.substring(1);
    }
    final Uri parsedBase = Uri.parse(base);
    final String baseScheme = parsedBase.scheme.toLowerCase();
    final String documentScheme = Uri.parse(documentUri).scheme.toLowerCase();
    if (!_hierarchicalSchemes.contains(baseScheme) &&
        baseScheme != documentScheme) {
      return null;
    }
    final String basePath = parsedBase.path;
    final String baseDir = basePath.endsWith('/')
        ? basePath
        : _dirname(basePath);
    final Uri baseDirUri = parsedBase.replace(path: baseDir);
    final Uri resolved = baseDirUri.resolve(reference);
    return _skipEncodingString(resolved);
  }

  /// `vscode-uri` `Utils.dirname`: the path up to the last `/` (or `null`
  /// behaviour replaced by an empty string).
  static String _dirname(String path) {
    final int index = path.lastIndexOf('/');
    if (index < 0) return path;
    return path.substring(0, index + 1);
  }

  /// Rebuilds the URI string the way `toString(skipEncoding: true)` does for
  /// hierarchical file/http URIs: no percent-encoding of non-ASCII and only
  /// `#`/`?` escaped in path/query components.
  static String _skipEncodingString(Uri uri) {
    final StringBuffer buffer = StringBuffer();
    if (uri.scheme.isNotEmpty) {
      buffer
        ..write(uri.scheme)
        ..write(':');
    }
    if (uri.hasAuthority) {
      buffer
        ..write('//')
        ..write(uri.authority.toLowerCase());
    } else if (uri.scheme == 'file') {
      buffer.write('//');
    }
    if (uri.path.isNotEmpty) {
      buffer.write(_encodeMinimal(uri.path));
    }
    if (uri.hasQuery) {
      buffer
        ..write('?')
        ..write(_encodeMinimal(uri.query));
    }
    if (uri.hasFragment) {
      buffer
        ..write('#')
        ..write(uri.fragment);
    }
    return buffer.toString();
  }

  static String _encodeMinimal(String value) {
    final StringBuffer buffer = StringBuffer();
    for (int i = 0; i < value.length; i++) {
      final int code = value.codeUnitAt(i);
      if (code == 0x23) {
        buffer.write('%23');
      } else if (code == 0x3F) {
        buffer.write('%3F');
      } else {
        buffer.write(value[i]);
      }
    }
    return buffer.toString();
  }
}

/// Reference helper mirroring upstream `URI.parse(value)` validation for callers
/// that need to know whether a target string parses (used by link tests).
bool htmlUriParses(String value) {
  try {
    HtmlUri.parse(value);
    return true;
  } catch (_) {
    return false;
  }
}
