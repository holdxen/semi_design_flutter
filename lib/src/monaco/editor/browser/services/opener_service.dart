// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/services/openerService.ts @bfbf12b
// (314 lines). Translated 1:1. Do not refactor.
//
// Adaptations:
//   - Erased `ICodeEditorService` / `ICommandService` are read via `as dynamic`.
//   - `URI.with(...)` is `withChanges(UriChange(...))` in the Dart URI port.
//   - `mainWindow.location` is reached through the opaque `window` carrier.
// ---------------------------------------------------------------------------

import '../../../base/browser/dom.dart' as dom;
import '../../../base/browser/window.dart' show mainWindow;
import '../../../base/common/cancellation.dart' show CancellationToken;
import '../../../base/common/lifecycle.dart' show IDisposable;
import '../../../base/common/linked_list.dart' show LinkedList;
import '../../../base/common/map.dart' show ResourceMap;
import '../../../base/common/marshalling.dart' show parse;
import '../../../base/common/network.dart'
    show Schemas, matchesScheme, matchesSomeScheme;
import '../../../base/common/resources.dart' show normalizePath;
import '../../../base/common/uri.dart' show URI, UriChange;
import '../../../platform/editor/common/editor.dart' show EditorOpenSource;
import '../../../platform/opener/common/opener.dart'
    show
        IExternalOpener,
        IExternalUriResolver,
        IOpener,
        IValidator,
        OpenOptions,
        ResolveExternalUriOptions,
        defaultExternalUriOpenerId,
        extractSelection, ExtractSelectionResult;

/// 1:1: `interface IExternalUriOpenTarget`
class IExternalUriOpenTarget {
  IExternalUriOpenTarget({
    required this.sourceUri,
    required this.sourceHref,
    required this.href,
    required this.validationTarget,
  });

  final URI sourceUri;
  final String sourceHref;
  final String href;
  final Object validationTarget;
}

/// Context passed to contributed external openers (source: object literal).
class _ExternalUriOpenContext {
  _ExternalUriOpenContext({
    required this.sourceUri,
    required this.sourceHref,
    required this.preferredOpenerId,
    required this.viewColumn,
    required this.sourceWindowId,
  });

  final URI sourceUri;
  final String sourceHref;
  final Object? preferredOpenerId;
  final Object? viewColumn;
  final num? sourceWindowId;
}

class CommandOpener implements IOpener {
  CommandOpener(this._commandService);

  final Object _commandService;

  @override
  Future<bool> open(Object target, [Object? options]) async {
    if (!matchesScheme(target, Schemas.command)) {
      return false;
    }

    final OpenOptions? opts = options as OpenOptions?;
    if (opts?.allowCommands == null) {
      // silently ignore commands when command-links are disabled, also
      // suppress other openers by returning TRUE
      return true;
    }

    URI uri = target is URI ? target : URI.parse(target as String);

    final Object? allowCommands = opts!.allowCommands;
    if (allowCommands is List) {
      // Only allow specific commands
      if (!allowCommands.contains(uri.path)) {
        // Suppress other openers by returning TRUE
        return true;
      }
    }

    // execute as command
    List<Object?> args = <Object?>[];
    try {
      args = _asList(parse(decodeURIComponent(uri.query)));
    } catch (_) {
      // ignore and retry
      try {
        args = _asList(parse(uri.query));
      } catch (_) {
        // ignore error
      }
    }
    await (_commandService as dynamic).executeCommand(uri.path, args);
    return true;
  }

  static List<Object?> _asList(Object? value) {
    if (value is List) return value.cast<Object?>();
    return <Object?>[value];
  }
}

class EditorOpener implements IOpener {
  EditorOpener(this._editorService);

  final Object _editorService;

  @override
  Future<bool> open(Object target, [Object? options]) async {
    URI uri = target is URI ? target : URI.parse(target as String);

    final ExtractSelectionResult extracted = extractSelection(uri);
    uri = extracted.uri;

    if (uri.scheme == Schemas.file) {
      uri = normalizePath(uri); // workaround for non-normalized paths
    }

    await (_editorService as dynamic).openCodeEditor(
      <String, Object?>{
        'resource': uri,
        'options': <String, Object?>{
          'selection': extracted.selection,
          'source': (options as OpenOptions?)?.fromUserGesture == true
              ? EditorOpenSource.USER
              : EditorOpenSource.API,
          // spread `options.editorOptions` from the source object literal
          if ((options as OpenOptions?)?.editorOptions != null)
            'editorOptions': options!.editorOptions,
        },
      },
      (_editorService as dynamic).getFocusedCodeEditor(),
      (options as OpenOptions?)?.openToSide,
    );

    return true;
  }
}

bool shouldOpenExternal(Object target, OpenOptions? options) =>
    (options?.openExternal ?? false) ||
    matchesSomeScheme(target, <String>[
      Schemas.mailto,
      Schemas.http,
      Schemas.https,
      Schemas.vsls,
    ]);

bool shouldUseContributedExternalOpeners(Object target, OpenOptions? options) =>
    (options?.allowContributedOpeners != null) &&
    options!.allowContributedOpeners != defaultExternalUriOpenerId &&
    shouldOpenExternal(target, options);

/// 1:1: `export class OpenerService`
class OpenerService implements IDisposable {
  OpenerService(Object editorService, Object commandService) {
    // Default external opener is going through window.open()
    _defaultExternalOpener = _DefaultExternalOpener();

    // Default opener: any external, mailto, http(s), command, and catch-all-editors
    _externalResourceOpener = _ExternalResourceOpener(this);
    _openers.push(_externalResourceOpener);
    _openers.push(CommandOpener(commandService));
    _openers.push(EditorOpener(editorService));
  }

  final LinkedList<IOpener> _openers = LinkedList<IOpener>();
  final LinkedList<IValidator> _validators = LinkedList<IValidator>();
  final LinkedList<IExternalUriResolver> _resolvers =
      LinkedList<IExternalUriResolver>();
  final ResourceMap<URI> _resolvedUriTargets = ResourceMap<URI>(null, (URI uri) =>
      uri
          .withChanges(const UriChange(
              path: null, fragment: null, query: null))
          .toString());

  late IExternalOpener _defaultExternalOpener;
  final LinkedList<IExternalOpener> _externalOpeners =
      LinkedList<IExternalOpener>();
  late final IOpener _externalResourceOpener;

  IDisposable registerOpener(IOpener opener) {
    final void Function() remove = _openers.unshift(opener);
    return _LambdaDisposable(remove);
  }

  IDisposable registerValidator(IValidator validator) {
    final void Function() remove = _validators.push(validator);
    return _LambdaDisposable(remove);
  }

  IDisposable registerExternalUriResolver(IExternalUriResolver resolver) {
    final void Function() remove = _resolvers.push(resolver);
    return _LambdaDisposable(remove);
  }

  void setDefaultExternalOpener(IExternalOpener externalOpener) {
    _defaultExternalOpener = externalOpener;
  }

  IDisposable registerExternalOpener(IExternalOpener opener) {
    final void Function() remove = _externalOpeners.push(opener);
    return _LambdaDisposable(remove);
  }

  Future<bool> open(Object target, [Object? options]) async {
    final URI targetURI =
        target is URI ? target : URI.parse(target as String);

    // Internal schemes are not openable and must instead be handled in event listeners
    if (targetURI.scheme == Schemas.internal) {
      return false;
    }

    final OpenOptions? opts = options as OpenOptions?;
    IExternalUriOpenTarget? externalUriOpenTarget;
    if (shouldUseContributedExternalOpeners(target, opts)) {
      externalUriOpenTarget = await _resolveExternalUriOpenTarget(target, opts);
      if (await _openWithContributedExternalOpeners(externalUriOpenTarget, opts)) {
        return true;
      }
    }

    if (opts?.skipValidation != true) {
      final Object validationTarget = externalUriOpenTarget?.validationTarget ??
          _resolvedUriTargets.get(targetURI) ??
          target;
      if (!(await _validate(validationTarget, opts))) {
        return false;
      }
    }

    // check with contributed openers
    for (final IOpener opener in _openers.iterable) {
      if (externalUriOpenTarget != null &&
          identical(opener, _externalResourceOpener)) {
        return _openDefaultExternal(externalUriOpenTarget);
      }
      final bool handled = await opener.open(target, options);
      if (handled) {
        return true;
      }
    }

    return false;
  }

  Future<IResolvedExternalUriResult> resolveExternalUri(
      URI resource, [Object? options]) async {
    for (final IExternalUriResolver resolver in _resolvers.iterable) {
      try {
        final Object? result =
            await resolver.resolveExternalUri(resource, options);
        if (result != null) {
          final URI resolved = (result as dynamic).resolved as URI;
          if (!_resolvedUriTargets.has(resolved)) {
            _resolvedUriTargets.set(resolved, resource);
          }
          return IResolvedExternalUriResult(result, resolved);
        }
      } catch (_) {
        // noop
      }
    }

    throw StateError('Could not resolve external URI: ${resource.toString()}');
  }

  Future<IExternalUriOpenTarget> _resolveExternalUriOpenTarget(
      Object resource, OpenOptions? options) async {
    final URI uri = resource is URI ? resource : URI.parse(resource as String);
    late final URI externalUri;

    try {
      externalUri = (await resolveExternalUri(uri, options)).resolved;
    } catch (_) {
      externalUri = uri;
    }

    final bool preserveOriginalString =
        resource is String && uri.toString() == externalUri.toString();
    late final String href;
    if (preserveOriginalString) {
      // open the url-string AS IS
      href = resource as String;
    } else {
      // open URI using the toString(noEncode)+encodeURI-trick
      href = Uri.encodeFull(externalUri.toString(true));
    }

    return IExternalUriOpenTarget(
      sourceUri: uri,
      sourceHref: resource is String ? resource : uri.toString(true),
      href: href,
      validationTarget: preserveOriginalString ? resource : externalUri,
    );
  }

  Future<bool> _openWithContributedExternalOpeners(
      IExternalUriOpenTarget target, OpenOptions? options) async {
    final Object? preferredOpenerId =
        options?.allowContributedOpeners is String
            ? options!.allowContributedOpeners
            : null;
    for (final IExternalOpener opener in _externalOpeners.iterable) {
      final bool didOpen = await opener.openExternal(
        target.href,
        _ExternalUriOpenContext(
          sourceUri: target.sourceUri,
          sourceHref: target.sourceHref,
          preferredOpenerId: preferredOpenerId,
          viewColumn: options?.openToSide == true ? 2 : null, // ViewColumn.Beside
          sourceWindowId: options?.sourceWindowId,
        ),
        CancellationToken.none,
      );
      if (didOpen) {
        return true;
      }
    }

    return false;
  }

  Future<bool> _openDefaultExternal(IExternalUriOpenTarget target) =>
      _defaultExternalOpener.openExternal(
        target.href,
        _ExternalUriOpenContext(
          sourceUri: target.sourceUri,
          sourceHref: target.sourceHref,
          preferredOpenerId: null,
          viewColumn: null,
          sourceWindowId: null,
        ),
        CancellationToken.none,
      );

  Future<bool> _doOpenExternal(Object resource, OpenOptions? options) async {
    final IExternalUriOpenTarget target =
        await _resolveExternalUriOpenTarget(resource, options);
    return _openDefaultExternal(target);
  }

  Future<bool> _validate(Object resource, OpenOptions? options) async {
    for (final IValidator validator in _validators.iterable) {
      if (!(await validator.shouldOpen(resource, options))) {
        return false;
      }
    }
    return true;
  }

  @override
  void dispose() {
    _validators.clear();
  }
}

/// 1:1 result carrier of `resolveExternalUri`.
class IResolvedExternalUriResult {
  IResolvedExternalUriResult(this.result, this.resolved);

  final Object result;
  final URI resolved;
}

class _DefaultExternalOpener implements IExternalOpener {
  @override
  Future<bool> openExternal(String href, Object contextWithPreferredOpenerId,
      CancellationToken token) async {
    // ensure to open HTTP/HTTPS links into new windows to not trigger a
    // navigation. Any other link is safe to be set as HREF to prevent a blank
    // window from opening.
    if (matchesSomeScheme(href, <String>[Schemas.http, Schemas.https])) {
      dom.windowOpenNoOpener(href);
    } else {
      (mainWindow.window as dynamic).location.href = href;
    }
    return true;
  }

  @override
  void dispose() {}
}

class _ExternalResourceOpener implements IOpener {
  _ExternalResourceOpener(this._service);

  final OpenerService _service;

  @override
  Future<bool> open(Object target, [Object? options]) async {
    if (shouldOpenExternal(target, options as OpenOptions?)) {
      // open externally
      await _service._doOpenExternal(target, options);
      return true;
    }
    return false;
  }
}

class _LambdaDisposable implements IDisposable {
  _LambdaDisposable(this._dispose);

  final void Function() _dispose;

  @override
  void dispose() => _dispose();
}

/// JS `decodeURIComponent`.
String decodeURIComponent(String value) => Uri.decodeComponent(value);
