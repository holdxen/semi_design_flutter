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
// Fidelity notes (all captured in the reference `links[].withContext`):
//   * `Utils.resolvePath` is ported with node-`path`-posix semantics: `.`/`..`
//     segments are resolved, repeated separators collapse and **trailing
//     separators are removed** — so a `<base href="sub/">` resolves to
//     `file:///project/sub` and a following relative link resolves against
//     `/project` (upstream behavior, reproduced here);
//   * `Utils.dirname` keeps a base that already ends with `/` as-is
//     (`https://example.com/dir/` stays a directory);
//   * the URI string is built like `toString(skipEncoding: true)`: components
//     are percent-decoded and only `#`/`?` are re-encoded, so non-ASCII paths
//     (`😀.html`) and `a.html?v=1#top` keep upstream's exact targets.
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
    final String basePath = _decodePath(parsedBase.path);
    // Upstream: `baseUri.path.endsWith('/') ? baseUri : Utils.dirname(baseUri)`.
    final String baseDir = basePath.endsWith('/') ? basePath : _dirname(basePath);
    final String resolvedPath = _posixResolve(baseDir, reference);
    final StringBuffer buffer = StringBuffer();
    buffer
      ..write(parsedBase.scheme)
      ..write(':');
    if (parsedBase.hasAuthority) {
      buffer
        ..write('//')
        ..write(parsedBase.authority.toLowerCase());
    } else {
      buffer.write('//');
    }
    buffer.write(_encodeMinimal(resolvedPath));
    return buffer.toString();
  }

  /// `vscode-uri` `Utils.dirname` (posix `path.dirname`): the parent directory
  /// path, `'/'` for a top-level segment, unchanged for `/`.
  static String _dirname(String path) {
    if (path.isEmpty || path == '/') return path;
    final String trimmed =
        path.length > 1 && path.endsWith('/')
        ? path.substring(0, path.length - 1)
        : path;
    final int index = trimmed.lastIndexOf('/');
    if (index < 0) return '.';
    if (index == 0) return '/';
    return trimmed.substring(0, index);
  }

  /// `vscode-uri` `Utils.resolvePath` (node posix `path.resolve`): joins
  /// [reference] onto the absolute [baseDir], resolves `.`/`..` segments,
  /// collapses repeated separators and removes trailing separators.
  static String _posixResolve(String baseDir, String reference) {
    final String base = baseDir.isEmpty
        ? '/'
        : (baseDir.startsWith('/') ? baseDir : '/$baseDir');
    final String combined = reference.startsWith('/')
        ? reference
        : (base.endsWith('/') ? '$base$reference' : '$base/$reference');
    final List<String> segments = <String>[];
    for (final String segment in combined.split('/')) {
      if (segment.isEmpty || segment == '.') continue;
      if (segment == '..') {
        if (segments.isNotEmpty) segments.removeLast();
        continue;
      }
      segments.add(segment);
    }
    return '/${segments.join('/')}';
  }

  static String _decodePath(String path) {
    if (!path.contains('%')) return path;
    try {
      return Uri.decodeComponent(path);
    } catch (_) {
      return path;
    }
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
