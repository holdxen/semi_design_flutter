// CSS / SCSS / LESS document links and file-import resolution.
//
// Port of `vscode-css-languageservice@6.2.14`'s document-link surface used by
// Monaco's CSS feature and VS Code's CSS language server:
//
//   services/cssNavigation.js
//     CSSNavigation.findDocumentLinks      -> CssDocumentLinks.findDocumentLinks
//     CSSNavigation.findDocumentLinks2     -> CssDocumentLinks.findDocumentLinks2
//     CSSNavigation.findUnresolvedLinks    -> CssDocumentLinks.findUnresolvedLinks
//     CSSNavigation.resolveReference       -> CssDocumentLinks.resolveReference
//     CSSNavigation.resolveModuleReference -> CssDocumentLinks.resolveModuleReference
//     CSSNavigation.resolvePathToModule    -> CssDocumentLinks.resolvePathToModule
//     CSSNavigation.mapReference           -> CssDocumentLinks.mapReference
//     CSSNavigation.fileExists             -> CssDocumentLinks.fileExists
//   services/scssNavigation.js
//     SCSSNavigation.isRawStringDocumentLinkNode (`@import` + `@use` + `@forward`)
//     SCSSNavigation.mapReference (`toPathVariations` probing)
//     SCSSNavigation.resolveReference (`sass:` short-circuit)
//     toPathVariations                     -> cssToPathVariations
//   utils/resources.js (dirname / joinPath) -> css_uri.dart
//   VS Code css-language-features/server `getDocumentContext`
//                                          -> CssWorkspaceDocumentContext
//
// What the upstream algorithms do (all pinned by
// `test/monaco/languages/css/reference/upstream_css_document_links_reference.json`,
// 19 sync + 20 async fixtures and 22 `toPathVariations` cases):
//   * `findUnresolvedLinks` walks the stylesheet AST. An upstream `URILiteral`
//     node contributes its first child (the quoted string or the unquoted URL
//     argument); a quoted string literal whose parent is `Import` / `Use` /
//     `Forward` is a "raw" link. Ranges are the upstream node ranges: quoted
//     `@import` strings and quoted `url(...)` arguments include the quotes,
//     unquoted `url(...)` ranges cover only the unquoted argument (which stops
//     at whitespace / quote / paren).
//   * `findDocumentLinks` (sync) resolves each non-`data:` / non-scheme target
//     only through the caller's `DocumentContext` (`resolveReference(ref,
//     documentUri)`); it never touches a file system, never applies SCSS path
//     variations and never drops `sass:` targets.
//   * `findDocumentLinks2` (async, the VS Code server / LSP path) resolves
//     through `resolveReference` and drops a link when that returns
//     `undefined` (`sass:` targets, `~module` specifiers without a resolvable
//     `package.json`).
//   * SCSS (`languageId: 'scss'`): raw links probe `toPathVariations`
//     (`foo` -> `foo.scss` / `_foo.scss` / `foo/index.scss` /
//     `foo/_index.scss` / `foo.css`; `dir/` -> `dir/index.scss` /
//     `dir/_index.scss`; `_x` -> `_x.scss`; `.css` unchanged; `.scss` stripped
//     before variation; `.sass` not treated as an extension). `sass:*` targets
//     resolve to `undefined`.
//   * SCSS / LESS (`resolveModuleReferences = true`): after a failed direct
//     resolution, a `~pkg/...` (or bare module) specifier resolves through
//     `node_modules/<module>/package.json` walking up from the document folder
//     to the workspace root (`cssGetModuleNameFromPath` handles `@scope/pkg`).
//     LESS uses the base CSS navigation (no path variations); CSS is
//     `resolveModuleReferences = false`.
//   * `importAliases` settings: when the direct reference does not exist,
//     exact-target aliases win over `prefix/` aliases (the prefix alias value
//     has its last character sliced off, mirroring upstream `slice(0, -1)`).
//   * The exact `stat` probe order (including duplicate probes: SCSS
//     `mapReference` then `fileExists`, and the alias check re-probing) is part
//     of the oracle; `CssFileSystemProvider.stat` is called in the same order.
//
// Documented integration gaps / deviations:
//   * the pure core has no `TextDocument` URI; callers pass `documentUri`
//     (`CssLanguageService.findDocumentLinks` / `findDocumentLinks2`).
//   * filesystem existence is injected via [CssFileSystemProvider] (upstream
//     `fileSystemProvider` option). `findDocumentLinks2` without a provider
//     behaves like upstream with `fileSystemProvider: undefined` (all
//     `fileExists` probes are false).
//   * the upstream `DocumentContext` is supplied either as a
//     [CssDocumentContext] or built from `documentUri` + `workspaceFolders`
//     by [CssWorkspaceDocumentContext] (literal port of VS Code
//     `getDocumentContext`).
//   * link `tooltip` is never populated (upstream CSS links carry none);
//     `resolveLink` lazy resolution is not part of this slice.
//   * the existing `language/` `DocumentLinkProvider` interface receives no
//     URI; `CssDocumentLinkProvider` in `css_provider_bindings.dart` takes a
//     `documentUri` (or a per-model `uriOf` resolver) and workspace folders.
//     `MonacoLanguageRuntime` registers css/scss/less `CssDocumentLinkProvider`s
//     through `CssDocumentLinksRuntimeBinding` with
//     `uriOf: runtime.uriForModel` and workspace folders from the runtime
//     (`cssWorkspaceFolders` / `workspaceRoot`); models without any URI
//     fall back to `file:///untitled.<languageId>`.
//   * `importAliases` and `fileSystemProvider` are construction-time settings
//     of `CssLanguageService` (the pure core has no configure mutator);
//     `MonacoLanguageRuntime.configureCssDocumentLinks` (or
//     `CssDocumentLinksRuntimeBinding.configure`) rebuilds and re-registers the
//     link providers to apply new aliases / file system provider / workspace
//     folders, mirroring upstream `LanguageService.configure` +
//     `fileSystemProvider` options.
//   * URI math is the `vscode-uri@3.0.8` subset in `css_uri.dart` (no Windows
//     drive / UNC `fsPath` handling, no `UriError` throwing on `with()`).
//
// Pure Dart: `CssParseResult`, `Position`/`Range`, `dart:async`; no Flutter,
// controller or `Document`.

import '../../textbuffer/position.dart';
import '../../textbuffer/range.dart';
import 'css_language_mode.dart';
import 'css_navigation_ast.dart';
import 'css_parser.dart';
import 'css_text_document.dart';
import 'css_uri.dart';

/// One document link (upstream LSP `DocumentLink`).
class CssDocumentLink {
  const CssDocumentLink({required this.range, this.target, this.tooltip});

  /// The linked range (1-based, includes quotes for quoted targets).
  final Range range;

  /// Resolved target URI. `findDocumentLinks` / `findDocumentLinks2` only
  /// return links with a target; the field is nullable to mirror
  /// `DocumentLink.target` (and lazy-target providers).
  final String? target;

  /// Never set by the CSS link service (upstream CSS links have no tooltip).
  final String? tooltip;

  @override
  String toString() =>
      'CssDocumentLink(${range.startLineNumber}:${range.startColumn}-'
      '${range.endLineNumber}:${range.endColumn} -> $target)';
}

/// Upstream `DocumentContext`: resolves a reference against a base URI.
///
/// VS Code's CSS server constructs one with `getDocumentContext(documentUri,
/// workspaceFolders)`; [CssWorkspaceDocumentContext] is that literal port.
abstract interface class CssDocumentContext {
  /// Resolves [reference] against [base]; `null` mirrors upstream `undefined`.
  String? resolveReference(String reference, String base);
}

/// Port of VS Code `extensions/css-language-features/server/src/utils/
/// documentContext.ts` `getDocumentContext(documentUri, workspaceFolders)`:
///
///   * a `/`-rooted reference resolves against the workspace folder that
///     contains the document (`folderUri + ref.substring(1)`), including the
///     upstream double-slash quirk for `//host/...`; when no workspace folder
///     contains the document it falls through to relative resolution;
///   * every other reference resolves against the base URI's directory via
///     `Utils.resolvePath(baseUriDir, ref).toString(true)` (or against the
///     base itself when its path already ends with `/`);
///   * there is no scheme special-casing: `untitled:`, `https:` and
///     `http:` bases all go through `CssUri.parse` / `resolvePath`.
class CssWorkspaceDocumentContext implements CssDocumentContext {
  CssWorkspaceDocumentContext({
    required this.documentUri,
    List<String>? workspaceFolders,
  }) : workspaceFolders = workspaceFolders ?? const <String>[];

  /// URI of the document being linked from (closure of the upstream factory).
  final String documentUri;

  /// Workspace folder URIs, checked in order for `/`-rooted references.
  final List<String> workspaceFolders;

  String? _rootFolder() {
    for (final String folder in workspaceFolders) {
      final String folderUri = folder.endsWith('/') ? folder : '$folder/';
      if (documentUri.startsWith(folderUri)) return folderUri;
    }
    return null;
  }

  @override
  String? resolveReference(String reference, String base) {
    if (reference.isNotEmpty && reference[0] == '/') {
      final String? folderUri = _rootFolder();
      if (folderUri != null) return folderUri + reference.substring(1);
    }
    final CssUri baseUri = CssUri.parse(base);
    final CssUri baseUriDir = baseUri.path.endsWith('/')
        ? baseUri
        : CssUriUtils.dirname(baseUri);
    return CssUriUtils.resolvePath(
      baseUriDir,
      reference,
    ).toString(skipEncoding: true);
  }
}

/// Upstream `cssLanguageTypes.FileType` values.
abstract final class CssFileType {
  static const int unknown = 0;
  static const int file = 1;
  static const int directory = 2;
  static const int symbolicLink = 64;
}

/// Upstream `FileStat` subset read by `CSSNavigation.fileExists`:
/// `{ type, size }`. A `type == unknown && size == -1` result (or a thrown
/// error) means "does not exist".
class CssFileStat {
  const CssFileStat({this.type = CssFileType.unknown, this.size = -1});

  final int type;
  final int size;
}

/// Upstream `fileSystemProvider` option: only `stat(uri)` is used.
///
/// Implementations may throw to signal a missing file (upstream `fileExists`
/// catches every error and returns false). `stat` receives the exact URI
/// strings the algorithm probes, in the oracle's order.
abstract interface class CssFileSystemProvider {
  Future<CssFileStat> stat(String uri);
}

final RegExp _startsWithScheme = RegExp(r'^\w+://');
final RegExp _startsWithData = RegExp(r'^data:');
final RegExp _scssExtension = RegExp(r'\.scss$');

/// Upstream `toPathVariations(target)` from `services/scssNavigation.js`
/// (verbatim, including its `URI.parse` / `Utils.joinPath` quirks: relative
/// targets become `file:///...` variations while the `target + '/index.scss'`
/// forms keep the raw target prefix).
List<String> cssToPathVariations(String target) {
  if (target.endsWith('.css')) return <String>[target];
  if (target.endsWith('/')) {
    return <String>['${target}index.scss', '${target}_index.scss'];
  }
  final CssUri targetUri = CssUri.parse(target.replaceAll(_scssExtension, ''));
  final String basename = CssUriUtils.basename(targetUri);
  final CssUri dirname = CssUriUtils.dirname(targetUri);
  if (basename.startsWith('_')) {
    return <String>[
      CssUriUtils.joinPath(dirname, <String>[
        '$basename.scss',
      ]).toString(skipEncoding: true),
    ];
  }
  return <String>[
    CssUriUtils.joinPath(dirname, <String>[
      '$basename.scss',
    ]).toString(skipEncoding: true),
    CssUriUtils.joinPath(dirname, <String>[
      '_$basename.scss',
    ]).toString(skipEncoding: true),
    '$target/index.scss',
    '$target/_index.scss',
    CssUriUtils.joinPath(dirname, <String>[
      '$basename.css',
    ]).toString(skipEncoding: true),
  ];
}

/// Upstream `getModuleNameFromPath(path)`: a bare module name (`foo` from
/// `foo/x`), or `@scope/pkg` for scoped modules; `''` when there is no `/`.
String cssGetModuleNameFromPath(String path) {
  final int firstSlash = path.indexOf('/');
  if (firstSlash == -1) return '';
  if (path.isNotEmpty && path[0] == '@') {
    final int secondSlash = path.indexOf('/', firstSlash + 1);
    if (secondSlash == -1) return path;
    return path.substring(0, secondSlash);
  }
  return path.substring(0, firstSlash);
}

/// The CSS / SCSS / LESS document-link and import-resolution algorithm over a
/// parsed stylesheet.
class CssDocumentLinks {
  CssDocumentLinks(
    this.parseResult, {
    this.fileSystemProvider,
    Map<String, String>? importAliases,
  }) : importAliases = importAliases ?? const <String, String>{},
       ast = CssNavigationAst.fromParseResult(parseResult);

  final CssParseResult parseResult;
  final CssNavigationAst ast;

  /// Upstream `fileSystemProvider` option (only `stat` is used).
  final CssFileSystemProvider? fileSystemProvider;

  /// Upstream `configure({ importAliases })` settings.
  final Map<String, String> importAliases;

  bool get _isScss => parseResult.language == CssLanguage.scss;

  /// Upstream `resolveModuleReferences`: `false` for CSS, `true` for SCSS and
  /// LESS (`getCSSLanguageService` / `getSCSSLanguageService` /
  /// `getLESSLanguageService` wiring).
  bool get _resolveModuleReferences => parseResult.language != CssLanguage.css;

  /// Upstream `CSSNavigation.findDocumentLinks` (sync, context only).
  ///
  /// [documentUri] is `document.uri`; [documentContext] defaults to the
  /// VS Code `getDocumentContext` port built from [documentUri] and
  /// [workspaceFolders].
  List<CssDocumentLink> findDocumentLinks({
    required String documentUri,
    CssDocumentContext? documentContext,
    List<String> workspaceFolders = const <String>[],
  }) {
    final CssDocumentContext context =
        documentContext ??
        CssWorkspaceDocumentContext(
          documentUri: documentUri,
          workspaceFolders: workspaceFolders,
        );
    final List<CssDocumentLink> resolvedLinks = <CssDocumentLink>[];
    for (final _UnresolvedLink data in _unresolvedLinks()) {
      final String target = data.target;
      if (target.isEmpty || _startsWithData.hasMatch(target)) {
        // no links for data: targets
        continue;
      }
      if (_startsWithScheme.hasMatch(target)) {
        resolvedLinks.add(CssDocumentLink(range: data.range, target: target));
        continue;
      }
      final String? resolved = context.resolveReference(target, documentUri);
      resolvedLinks.add(
        CssDocumentLink(
          range: data.range,
          target: resolved != null && resolved.isNotEmpty ? resolved : target,
        ),
      );
    }
    return resolvedLinks;
  }

  /// Upstream `CSSNavigation.findDocumentLinks2` (async, file system +
  /// SCSS path variations + module resolution + import aliases).
  ///
  /// A target whose `resolveReference` returns `null` (upstream
  /// `undefined`) is dropped: SCSS `sass:*`, `~module` specifiers without a
  /// resolvable package.
  Future<List<CssDocumentLink>> findDocumentLinks2({
    required String documentUri,
    CssDocumentContext? documentContext,
    List<String> workspaceFolders = const <String>[],
  }) async {
    final CssDocumentContext context =
        documentContext ??
        CssWorkspaceDocumentContext(
          documentUri: documentUri,
          workspaceFolders: workspaceFolders,
        );
    final List<CssDocumentLink> resolvedLinks = <CssDocumentLink>[];
    for (final _UnresolvedLink data in _unresolvedLinks()) {
      final String target = data.target;
      if (target.isEmpty || _startsWithData.hasMatch(target)) {
        continue;
      }
      if (_startsWithScheme.hasMatch(target)) {
        resolvedLinks.add(CssDocumentLink(range: data.range, target: target));
        continue;
      }
      final String? resolvedTarget = await resolveReference(
        target,
        documentUri,
        context,
        isRawLink: data.isRawLink,
      );
      if (resolvedTarget != null) {
        resolvedLinks.add(
          CssDocumentLink(range: data.range, target: resolvedTarget),
        );
      }
    }
    return resolvedLinks;
  }

  /// Upstream `CSSNavigation.findUnresolvedLinks`: the link candidates in
  /// stylesheet pre-order with their raw target text (quotes stripped).
  ///
  /// `@import` / `@use` / `@forward` string literals are raw links; `url(...)`
  /// arguments (including inside an `@import`) are not (their parent in
  /// upstream is the `URILiteral`, so `isRawLink` is false and SCSS path
  /// variations do not apply).
  List<CssDocumentLink> findUnresolvedLinks() {
    // The raw-target/isRawLink data is kept internal; this public view returns
    // just the unresolved link model (target = raw text, range = upstream
    // range). See `_unresolvedLinks()` for the resolution metadata.
    return <CssDocumentLink>[
      for (final _UnresolvedLink link in _unresolvedLinks())
        CssDocumentLink(range: link.range, target: link.target),
    ];
  }

  List<_UnresolvedLink> _unresolvedLinks() {
    final List<_UnresolvedLink> result = <_UnresolvedLink>[];
    final CssTextDocument document = parseResult.document;

    void collect(int start, int end, {required bool isRawLink}) {
      final Position startPosition = document.positionAt(start);
      final Position endPosition = document.positionAt(end);
      final Range range = Range(
        startPosition.lineNumber,
        startPosition.column,
        endPosition.lineNumber,
        endPosition.column,
      );
      if (range.startLineNumber == range.endLineNumber &&
          range.startColumn == range.endColumn) {
        return;
      }
      String rawUri = ast.slice(start, end);
      if (rawUri.startsWith("'") || rawUri.startsWith('"')) {
        rawUri = rawUri.length >= 2
            ? rawUri.substring(1, rawUri.length - 1)
            : '';
      }
      result.add(
        _UnresolvedLink(target: rawUri, range: range, isRawLink: isRawLink),
      );
    }

    ast.stylesheet.walkPruned((CssNavNode candidate) {
      if (candidate.type == CssNavType.uriLiteral) {
        final _UrlArgument? argument = _urlArgumentIn(
          candidate.start,
          candidate.end,
        );
        if (argument != null) {
          // Upstream: `collect(first)` where `first` is the URL argument child
          // of the URILiteral -> its parent is the URILiteral, so `isRawLink`
          // is false even for `@import url(...)`.
          collect(argument.start, argument.end, isRawLink: false);
        }
        return false;
      }
      final CssNavNode? parent = candidate.parent;
      if (parent != null && _isRawStringDocumentLinkNode(parent)) {
        final String rawText = ast.slice(candidate.start, candidate.end);
        if (rawText.startsWith("'") || rawText.startsWith('"')) {
          collect(candidate.start, candidate.end, isRawLink: true);
        } else {
          // SCSS/LESS parser shape: `@import url(...)` is a single
          // `CssStringLiteral` spanning the whole `url(...)` (upstream has a
          // `URILiteral` node whose argument is a non-raw link).
          final String lower = rawText.toLowerCase();
          if (lower.startsWith('url(') || lower.startsWith('url-prefix(')) {
            final _UrlArgument? argument = _urlArgumentIn(
              candidate.start,
              candidate.end,
            );
            if (argument != null) {
              collect(argument.start, argument.end, isRawLink: false);
            }
          }
        }
        return false;
      }
      return true;
    });
    return result;
  }

  bool _isRawStringDocumentLinkNode(CssNavNode node) {
    // CSSNavigation: Import. SCSSNavigation: Import, Use, Forward.
    return node.type == CssNavType.importRule ||
        (_isScss &&
            (node.type == CssNavType.use || node.type == CssNavType.forward));
  }

  /// Upstream `SCSSNavigation.isRawStringDocumentLinkNode` (the subclass also
  /// treats `Use` / `Forward` as raw link parents).
  bool isRawStringDocumentLinkNode(CssNavNode node) =>
      _isRawStringDocumentLinkNode(node);

  /// Upstream `CSSNavigation.resolveReference`.
  Future<String?> resolveReference(
    String target,
    String documentUri,
    CssDocumentContext documentContext, {
    bool isRawLink = false,
    Map<String, String>? settings,
  }) async {
    // SCSS `sass:` library targets do not resolve to a file.
    if (_isScss && target.startsWith('sass:')) return null;

    final Map<String, String> effectiveSettings = settings ?? importAliases;
    String current = target;
    // `~/...` refers to the home directory, not a node module; only a
    // non-`~/` leading `~` enters module resolution.
    if (current.isNotEmpty &&
        current[0] == '~' &&
        (current.length < 2 || current[1] != '/') &&
        fileSystemProvider != null) {
      current = current.substring(1);
      return mapReference(
        await resolveModuleReference(current, documentUri, documentContext),
        isRawLink,
      );
    }

    final String? ref = await mapReference(
      documentContext.resolveReference(current, documentUri),
      isRawLink,
    );

    if (_resolveModuleReferences) {
      if (ref != null && ref.isNotEmpty && await fileExists(ref)) {
        return ref;
      }
      final String? moduleReference = await mapReference(
        await resolveModuleReference(current, documentUri, documentContext),
        isRawLink,
      );
      if (moduleReference != null && moduleReference.isNotEmpty) {
        return moduleReference;
      }
    }

    // Try resolving the reference from the language configuration alias
    // settings (only when the direct reference does not exist).
    if (ref != null && ref.isNotEmpty && !(await fileExists(ref))) {
      final String? rootFolderUri = documentContext.resolveReference(
        '/',
        documentUri,
      );
      if (effectiveSettings.isNotEmpty && rootFolderUri != null) {
        if (effectiveSettings.containsKey(current)) {
          return mapReference(
            CssUriUtils.joinPath(CssUri.parse(rootFolderUri), <String>[
              effectiveSettings[current]!,
            ]).toString(skipEncoding: true),
            isRawLink,
          );
        }
        // Reference folder alias: `prefix/` (JS `substring(0, firstSlash)` is
        // '' when the target has no slash, so the prefix is '/').
        final int firstSlash = current.indexOf('/');
        final String prefix =
            '${firstSlash == -1 ? '' : current.substring(0, firstSlash)}/';
        if (effectiveSettings.containsKey(prefix)) {
          final String configured = effectiveSettings[prefix]!;
          final String aliasPath = configured.isEmpty
              ? ''
              : configured.substring(0, configured.length - 1);
          final String newPath = CssUriUtils.joinPath(
            CssUriUtils.joinPath(CssUri.parse(rootFolderUri), <String>[
              aliasPath,
            ]),
            <String>[current.substring(prefix.length - 1)],
          ).toString(skipEncoding: true);
          return mapReference(newPath, isRawLink);
        }
      }
    }
    return ref;
  }

  /// Upstream `CSSNavigation.resolveModuleReference`.
  Future<String?> resolveModuleReference(
    String ref,
    String documentUri,
    CssDocumentContext documentContext,
  ) async {
    if (documentUri.startsWith('file://')) {
      final String moduleName = cssGetModuleNameFromPath(ref);
      if (moduleName.isNotEmpty && moduleName != '.' && moduleName != '..') {
        final String? rootFolderUri = documentContext.resolveReference(
          '/',
          documentUri,
        );
        final String documentFolderUri = CssUriUtils.dirname(
          CssUri.parse(documentUri),
        ).toString(skipEncoding: true);
        final String? modulePath = await resolvePathToModule(
          moduleName,
          documentFolderUri,
          rootFolderUri,
        );
        if (modulePath != null) {
          final String pathWithinModule = ref.length <= moduleName.length
              ? ''
              : ref.substring(moduleName.length + 1);
          return CssUriUtils.joinPath(CssUri.parse(modulePath), <String>[
            pathWithinModule,
          ]).toString(skipEncoding: true);
        }
      }
    }
    return null;
  }

  /// Upstream `CSSNavigation.resolvePathToModule`: walks up from the document
  /// folder to the workspace root looking for
  /// `<folder>/node_modules/<module>/package.json`; the module path is the
  /// package directory (the parent of `package.json`).
  Future<String?> resolvePathToModule(
    String moduleName,
    String documentFolderUri,
    String? rootFolderUri,
  ) async {
    final CssUri folder = CssUri.parse(documentFolderUri);
    final String packPath = CssUriUtils.joinPath(folder, <String>[
      'node_modules',
      moduleName,
      'package.json',
    ]).toString(skipEncoding: true);
    if (await fileExists(packPath)) {
      return CssUriUtils.dirname(CssUri.parse(packPath))
          .toString(skipEncoding: true);
    } else if (rootFolderUri != null &&
        documentFolderUri.startsWith(rootFolderUri) &&
        documentFolderUri.length != rootFolderUri.length) {
      return resolvePathToModule(
        moduleName,
        CssUriUtils.dirname(folder).toString(skipEncoding: true),
        rootFolderUri,
      );
    }
    return null;
  }

  /// Upstream `CSSNavigation.mapReference` + `SCSSNavigation.mapReference`.
  ///
  /// SCSS raw links probe `cssToPathVariations(target)` in order and return
  /// the first existing variation; everything else returns [target] as-is.
  Future<String?> mapReference(String? target, bool isRawLink) async {
    if (_isScss &&
        fileSystemProvider != null &&
        target != null &&
        target.isNotEmpty &&
        isRawLink) {
      for (final String variation in cssToPathVariations(target)) {
        if (await fileExists(variation)) return variation;
      }
    }
    return target;
  }

  /// Upstream `CSSNavigation.fileExists`: `stat` succeeds and is not
  /// `Unknown` with `size == -1`; any thrown error means "does not exist".
  Future<bool> fileExists(String? uri) async {
    final CssFileSystemProvider? provider = fileSystemProvider;
    if (provider == null) return false;
    if (uri == null) return false;
    try {
      final CssFileStat stat = await provider.stat(uri);
      if (stat.type == CssFileType.unknown && stat.size == -1) {
        return false;
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Upstream URL argument extraction for a `URILiteral` node:
  /// `url("...")` -> the quoted string token (quotes included);
  /// `url(unquoted)` -> the unquoted run (stops at whitespace, quote, paren,
  /// backslash; stops at the closing `)`). Returns offsets relative to the
  /// document text.
  _UrlArgument? _urlArgumentIn(int nodeStart, int nodeEnd) {
    final String text = ast.slice(nodeStart, nodeEnd);
    final int open = text.indexOf('(');
    if (open < 0) return null;
    int i = open + 1;
    final int end = text.length;
    while (i < end && _isWhitespace(text.codeUnitAt(i))) {
      i++;
    }
    if (i >= end) return null;
    final int argStart = i;
    final int quote = text.codeUnitAt(i);
    if (quote == 0x27 || quote == 0x22) {
      // Quoted URL argument: the token spans the quotes (a bad string ends at
      // a newline; escapes consume the next character).
      i++;
      while (i < end) {
        final int c = text.codeUnitAt(i);
        if (c == 0x5C) {
          i += 2;
          continue;
        }
        if (c == quote) {
          i++;
          break;
        }
        if (c == 0x0A || c == 0x0D || c == 0x0C) break;
        i++;
      }
    } else {
      // Unquoted URL argument: `_unquotedChar` / `_escape` in the scanner.
      while (i < end) {
        final int c = text.codeUnitAt(i);
        if (c == 0x20 ||
            c == 0x09 ||
            c == 0x0A ||
            c == 0x0D ||
            c == 0x0C ||
            c == 0x27 ||
            c == 0x22 ||
            c == 0x28 ||
            c == 0x29) {
          break;
        }
        if (c == 0x5C) {
          i += 2;
          continue;
        }
        i++;
      }
    }
    if (i > end) i = end;
    if (i <= argStart) return null;
    return _UrlArgument(nodeStart + argStart, nodeStart + i);
  }

  static bool _isWhitespace(int code) =>
      code == 0x20 ||
      code == 0x09 ||
      code == 0x0A ||
      code == 0x0D ||
      code == 0x0C;
}

class _UnresolvedLink {
  const _UnresolvedLink({
    required this.target,
    required this.range,
    required this.isRawLink,
  });

  final String target;
  final Range range;
  final bool isRawLink;
}

class _UrlArgument {
  const _UrlArgument(this.start, this.end);

  final int start;
  final int end;
}
