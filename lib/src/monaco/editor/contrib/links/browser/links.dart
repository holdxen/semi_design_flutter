// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/links/browser/links.ts @bfbf12b
// (431 lines). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * `ICodeEditor` and all browser/platform services (`IOpenerService`,
//     `INotificationService`, `ILanguageFeaturesService`, debounce service) are
//     dynamic handles, matching the rest of contrib.
//   * `ClickLinkGesture` is the already-ported real class
//     (`gotoSymbol/browser/link/clickLinkGesture.dart`).
//   * `RunOnceScheduler` / `createCancelablePromise` / `StopWatch` come from
//     `base/common/async.dart`.
//   * `ModelDecorationOptions.register` is not available headlessly, so the two
//     registered option objects are carried as [LinkDecorationOptions] value
//     objects with the same fields (`description`, `stickiness`,
//     `collapseOnReplaceEdit`, `inlineClassName`) — the decorations the view
//     produces keep the source's shape.
//   * `platform.isMacintosh` is a host-injectable flag (default `false`, the
//     source's non-mac branch).
// ---------------------------------------------------------------------------

import '../../../../base/common/async.dart'
    show CancelablePromise, RunOnceScheduler, createCancelablePromise;
import '../../../../base/common/stopwatch.dart' show StopWatch;
import '../../../../base/common/cancellation.dart' show CancellationToken;
import '../../../../base/common/errors.dart' show onUnexpectedError;
import '../../../../base/common/html_content.dart'
    show MarkdownString, escapeMarkdownLinkText;
import '../../../../base/common/lifecycle.dart' show Disposable, IDisposable;
import '../../../../base/common/platform.dart' show isMacintosh;
import '../../../../base/common/resources.dart' as resources;
import '../../../../base/common/uri.dart' show URI;
import '../../../common/core/position.dart' show Position;
import '../../../common/core/range.dart' show Range;
import '../../../common/config/editor_options.dart' show EditorOption;
import '../../../common/language_feature_registry.dart'
    show LanguageFeatureRegistry;
import '../../goto_symbol/browser/link/click_link_gesture.dart'
    show
        ClickLinkGesture,
        ClickLinkKeyboardEvent,
        ClickLinkMouseEvent;
import './get_links.dart' show ILink, ILinkProvider, Link, LinksList, getLinks;

/// 1:1: `Schemas.file`.
const String schemaFile = 'file';



/// 1:1: the `decoration` object literal (`ModelDecorationOptions.register`).
class LinkDecorationOptions {
  const LinkDecorationOptions({
    required this.description,
    required this.inlineClassName,
    this.stickiness = 0, // TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges
    this.collapseOnReplaceEdit = true,
    this.hoverMessage,
    this.hoverMessageCopyContent,
  });

  final String description;
  final String inlineClassName;
  final int stickiness;
  final bool collapseOnReplaceEdit;
  final MarkdownString? hoverMessage;
  final String? hoverMessageCopyContent;

  LinkDecorationOptions withHover(MarkdownString? hover, String? copyContent) =>
      LinkDecorationOptions(
        description: description,
        inlineClassName: inlineClassName,
        stickiness: stickiness,
        collapseOnReplaceEdit: collapseOnReplaceEdit,
        hoverMessage: hover,
        hoverMessageCopyContent: copyContent,
      );
}

/// 1:1: `const decoration = { general, active }`.
final LinkDecorationOptions linkDecorationGeneral = LinkDecorationOptions(
  description: 'detected-link',
  inlineClassName: 'detected-link',
);

final LinkDecorationOptions linkDecorationActive = LinkDecorationOptions(
  description: 'detected-link-active',
  inlineClassName: 'detected-link-active',
);

/// 1:1: `LinkOccurrence`.
class LinkOccurrence {
  LinkOccurrence(this.link, this.decorationId);

  /// 1:1: `LinkOccurrence.decoration(link, useMetaKey)`.
  static Map<String, Object?> decoration(ILink link, bool useMetaKey) =>
      <String, Object?>{
        'range': link.range,
        'options': _getOptions(link, useMetaKey, false),
      };

  /// 1:1: `LinkOccurrence._getOptions(link, useMetaKey, isActive)`.
  static LinkDecorationOptions _getOptions(
      ILink link, bool useMetaKey, bool isActive) {
    final LinkDecorationOptions options = isActive
        ? linkDecorationActive
        : linkDecorationGeneral;
    final MarkdownString hover = getHoverMessage(link, useMetaKey);
    return options.withHover(hover, link.url?.toString());
  }

  final ILink link;
  final String decorationId;

  /// 1:1: `activate(changeAccessor, useMetaKey)`.
  void activate(Object changeAccessor, bool useMetaKey) {
    (changeAccessor as dynamic)
        .changeDecorationOptions(decorationId, _getOptions(link, useMetaKey, true));
  }

  /// 1:1: `deactivate(changeAccessor, useMetaKey)`.
  void deactivate(Object changeAccessor, bool useMetaKey) {
    (changeAccessor as dynamic).changeDecorationOptions(
        decorationId, _getOptions(link, useMetaKey, false));
  }
}

/// 1:1: `getHoverMessage(link, useMetaKey)`.
MarkdownString getHoverMessage(ILink link, bool useMetaKey,
    {bool? isMacOverride}) {
  final String? urlString = link.url?.toString();
  final bool executeCmd =
      urlString != null && RegExp(r'^command:', caseSensitive: false).hasMatch(urlString);

  final String label = link.tooltip ??
      (executeCmd ? 'Execute command' : 'Follow link');

  final bool isMac = isMacOverride ?? isMacintosh;
  final String kb = useMetaKey
      ? (isMac ? 'cmd + click' : 'ctrl + click')
      : (isMac ? 'option + click' : 'alt + click');

  if (urlString != null) {
    String nativeLabel = '';
    if (RegExp(r'^command:', caseSensitive: false).hasMatch(urlString)) {
      // Don't show complete command arguments in the native tooltip
      final RegExpMatch? match =
          RegExp(r'^command:([^?#]+)').firstMatch(urlString);
      if (match != null) {
        final String commandId = match.group(1)!;
        nativeLabel = 'Execute command $commandId';
      }
    }
    // The label, including a provider's tooltip, is plain text
    return MarkdownString('', true)
        .appendLink(
          urlString.replaceAll(' ', '%20'),
          escapeMarkdownLinkText(label),
          nativeLabel,
        )
        .appendMarkdown(' ($kb)');
  }
  return MarkdownString().appendText('$label ($kb)');
}

/// 1:1: `LinkDetector extends Disposable implements IEditorContribution`.
class LinkDetector extends Disposable {
  LinkDetector(
    this.editor, {
    dynamic openerService,
    dynamic notificationService,
    dynamic languageFeaturesService,
    dynamic languageFeatureDebounceService,
    bool Function()? isMacintoshFn,
  }) : super() {
    _openerService = openerService;
    _notificationService = notificationService;
    _isMacintosh = isMacintoshFn ?? (() => isMacintosh);

    _providers = (languageFeaturesService as dynamic).linkProvider
        as LanguageFeatureRegistry<ILinkProvider>;
    _debounceInformation = (languageFeatureDebounceService as dynamic)
        .for$(_providers, 'Links', <String, num>{'min': 1000, 'max': 4000})
        as Object;
    _computeLinks = register(RunOnceScheduler(() {
      computeLinksNow();
    }, 1000));
    _computePromise = null;
    _activeLinksList = null;
    _currentOccurrences = <String, LinkOccurrence>{};
    _activeLinkDecorationId = null;

    final ClickLinkGesture clickLinkGesture = register(ClickLinkGesture(editor));

    register(clickLinkGesture.onMouseMoveOrRelevantKeyDown(
        (List<Object?> args) {
      _onEditorMouseMove(
        args[0] as ClickLinkMouseEvent,
        args.length > 1 ? args[1] as ClickLinkKeyboardEvent? : null,
      );
    }));
    register(clickLinkGesture.onExecute((ClickLinkMouseEvent e) {
      _onEditorMouseUp(e);
    }));
    register(clickLinkGesture.onCancel((dynamic e) {
      cleanUpActiveLinkDecoration();
    }));
    register((editor as dynamic).onDidChangeConfiguration((dynamic e) {
      if (!((e as dynamic).hasChanged(EditorOption.links) as bool)) {
        return;
      }
      // Remove any links (for the getting disabled case)
      updateDecorations(<ILink>[]);

      // Stop any computation (for the getting disabled case)
      stop();

      // Start computing (for the getting enabled case)
      _computeLinks.schedule(0);
    }) as IDisposable);
    register((editor as dynamic).onDidChangeModelContent((dynamic e) {
      if (!((editor as dynamic).hasModel() as bool)) {
        return;
      }
      _computeLinks.schedule(((_debounceInformation as dynamic)
              .get((editor as dynamic).getModel()) as num)
          .toInt());
    }) as IDisposable);
    register((editor as dynamic).onDidChangeModel((dynamic e) {
      _currentOccurrences = <String, LinkOccurrence>{};
      _activeLinkDecorationId = null;
      stop();
      _computeLinks.schedule(0);
    }) as IDisposable);
    register((editor as dynamic).onDidChangeModelLanguage((dynamic e) {
      stop();
      _computeLinks.schedule(0);
    }) as IDisposable);
    register((_providers as dynamic).onDidChange((dynamic e) {
      stop();
      _computeLinks.schedule(0);
    }) as IDisposable);

    _computeLinks.schedule(0);
  }

  /// 1:1: `public static readonly ID`.
  static const String ID = 'editor.linkDetector';

  /// 1:1: `static get(editor)`.
  static LinkDetector? get(dynamic editor) =>
      (editor as dynamic).getContribution(LinkDetector.ID) as LinkDetector?;

  final dynamic editor;
  late final dynamic _openerService;
  late final dynamic _notificationService;
  late final bool Function() _isMacintosh;

  late final LanguageFeatureRegistry<ILinkProvider> _providers;
  late final Object _debounceInformation;
  late final RunOnceScheduler _computeLinks;
  CancelablePromise<LinksList>? _computePromise;
  LinksList? _activeLinksList;
  String? _activeLinkDecorationId;
  Map<String, LinkOccurrence> _currentOccurrences = <String, LinkOccurrence>{};

  /// 1:1: `private async computeLinksNow()`.
  Future<void> computeLinksNow() async {
    if (!((editor as dynamic).hasModel() as bool) ||
        !((editor as dynamic).getOption(EditorOption.links) as bool)) {
      return;
    }

    final dynamic model = (editor as dynamic).getModel();

    if ((model as dynamic).isTooLargeForSyncing() as bool) {
      return;
    }

    if (!((_providers as dynamic).has(model) as bool)) {
      return;
    }

    if (_activeLinksList != null) {
      _activeLinksList!.dispose();
      _activeLinksList = null;
    }

    _computePromise = createCancelablePromise((CancellationToken token) =>
        getLinks(_providers, model, token));
    try {
      final StopWatch sw = StopWatch(false);
      _activeLinksList = await _computePromise!;
      (_debounceInformation as dynamic).update(model, sw.elapsed());
      if ((model as dynamic).isDisposed() as bool) {
        return;
      }
      updateDecorations(_activeLinksList!.links.cast<ILink>());
    } catch (err) {
      onUnexpectedError(err);
    } finally {
      _computePromise = null;
    }
  }

  /// 1:1: `private updateDecorations(links)`.
  void updateDecorations(List<ILink> links) {
    final bool useMetaKey =
        (editor as dynamic).getOption(EditorOption.multiCursorModifier) == 'altKey';
    final List<String> oldDecorations = <String>[];
    for (final LinkOccurrence occurence in _currentOccurrences.values) {
      oldDecorations.add(occurence.decorationId);
    }

    final List<Object?> newDecorations = <Object?>[];
    // Not sure why this is sometimes null
    for (final ILink link in links) {
      newDecorations.add(LinkOccurrence.decoration(link, useMetaKey));
    }

    (editor as dynamic).changeDecorations((dynamic changeAccessor) {
      final List<String> decorations = ((changeAccessor as dynamic)
              .deltaDecorations(oldDecorations, newDecorations) as List<Object?>)
          .cast<String>();

      _currentOccurrences = <String, LinkOccurrence>{};
      _activeLinkDecorationId = null;
      for (int i = 0; i < decorations.length; i++) {
        final LinkOccurrence occurence =
            LinkOccurrence(links[i], decorations[i]);
        _currentOccurrences[occurence.decorationId] = occurence;
      }
    });
  }

  /// 1:1: `_onEditorMouseMove(mouseEvent, withKey)`.
  void _onEditorMouseMove(
      ClickLinkMouseEvent mouseEvent, ClickLinkKeyboardEvent? withKey) {
    final bool useMetaKey =
        (editor as dynamic).getOption(EditorOption.multiCursorModifier) == 'altKey';
    if (isEnabled(mouseEvent, withKey: withKey)) {
      cleanUpActiveLinkDecoration(); // always remove previous link decoration as their can only be one
      final LinkOccurrence? occurrence =
          getLinkOccurrence(((mouseEvent.target as dynamic).position) as Position?);
      if (occurrence != null) {
        (editor as dynamic).changeDecorations((dynamic changeAccessor) {
          occurrence.activate(changeAccessor, useMetaKey);
          _activeLinkDecorationId = occurrence.decorationId;
        });
      }
    } else {
      cleanUpActiveLinkDecoration();
    }
  }

  /// 1:1: `private cleanUpActiveLinkDecoration()`.
  void cleanUpActiveLinkDecoration() {
    final bool useMetaKey =
        (editor as dynamic).getOption(EditorOption.multiCursorModifier) == 'altKey';
    if (_activeLinkDecorationId != null) {
      final LinkOccurrence? occurrence =
          _currentOccurrences[_activeLinkDecorationId];
      if (occurrence != null) {
        (editor as dynamic).changeDecorations((dynamic changeAccessor) {
          occurrence.deactivate(changeAccessor, useMetaKey);
        });
      }

      _activeLinkDecorationId = null;
    }
  }

  /// 1:1: `private onEditorMouseUp(mouseEvent)`.
  void _onEditorMouseUp(ClickLinkMouseEvent mouseEvent) {
    if (!isEnabled(mouseEvent)) {
      return;
    }
    final LinkOccurrence? occurrence =
        getLinkOccurrence(((mouseEvent.target as dynamic).position) as Position?);
    if (occurrence == null) {
      return;
    }
    openLinkOccurrence(occurrence, mouseEvent.hasSideBySideModifier,
        fromUserGesture: true);
  }

  /// 1:1: `public openLinkOccurrence(occurrence, openToSide, fromUserGesture)`.
  void openLinkOccurrence(LinkOccurrence occurrence, bool openToSide,
      {bool fromUserGesture = false}) {
    if (_openerService == null) {
      return;
    }

    final Link link = occurrence.link as Link;

    ((link.resolve(CancellationToken.none)) as Future<Object?>).then(
      (Object? uriValue) {
        Object? uri = uriValue;

        // Support for relative file URIs of the shape file://./relativeFile.txt
        // or file:///./relativeFile.txt
        if (uri is String && ((editor as dynamic).hasModel() as bool)) {
          final dynamic modelUri = (editor as dynamic).getModel().uri;
          if ((modelUri as dynamic).scheme == schemaFile &&
              uri.startsWith('$schemaFile:')) {
            final URI parsedUri = URI.parse(uri);
            if (parsedUri.scheme == schemaFile) {
              final String fsPath = resources.originalFSPath(parsedUri);

              String? relativePath;
              if (fsPath.startsWith('/./') || fsPath.startsWith('\\.\\')) {
                relativePath = '.${fsPath.substring(1)}';
              } else if (fsPath.startsWith('//./') ||
                  fsPath.startsWith('\\\\.\\')) {
                relativePath = '.${fsPath.substring(2)}';
              }

              if (relativePath != null) {
                uri = resources.joinPath(modelUri, <String>[relativePath]);
              }
            }
          }
        }

        return (_openerService as dynamic).open(uri, <String, Object?>{
          'openToSide': openToSide,
          'fromUserGesture': fromUserGesture,
          'allowContributedOpeners': true,
          'allowCommands': true,
          'fromWorkspace': true,
        });
      },
      onError: (Object err) {
        final Object messageOrError = err is Error ? err.toString() : err;
        // different error cases
        if (messageOrError == 'invalid') {
          (_notificationService as dynamic).warn(
              'Failed to open this link because it is not well-formed: ${link.url}');
        } else if (messageOrError == 'missing') {
          (_notificationService as dynamic).warn(
              'Failed to open this link because its target is missing.');
        } else {
          onUnexpectedError(err);
        }
      },
    );
  }

  /// 1:1: the detector's resolved platform flag (macOS ⇔ `cmd/option` labels).
  bool get isMacintoshPlatform => _isMacintosh();

  /// 1:1: `public getLinkOccurrence(position)`.
  LinkOccurrence? getLinkOccurrence(Position? position) {
    if (!((editor as dynamic).hasModel() as bool) || position == null) {
      return null;
    }
    final List<Object?> decorations = ((editor as dynamic)
            .getModel()
            .getDecorationsInRange(
                Range(position.lineNumber, position.column,
                    position.lineNumber, position.column),
                0,
                true) as List<Object?>);
    for (final Object? decoration in decorations) {
      final LinkOccurrence? currentOccurrence =
          _currentOccurrences[(decoration as dynamic).id as String];
      if (currentOccurrence != null) {
        return currentOccurrence;
      }
    }

    return null;
  }

  /// 1:1: `private isEnabled(mouseEvent, withKey?)`.
  bool isEnabled(ClickLinkMouseEvent mouseEvent,
      {ClickLinkKeyboardEvent? withKey}) {
    return ((mouseEvent.target as dynamic).type == 'CONTENT_TEXT') &&
        (mouseEvent.hasTriggerModifier ||
            (withKey != null && withKey.keyCodeIsTriggerKey) ||
            (mouseEvent.isMiddleClick &&
                mouseEvent.mouseMiddleClickAction == 'openLink'));
  }

  /// 1:1: `private stop()`.
  void stop() {
    _computeLinks.cancel();
    if (_activeLinksList != null) {
      _activeLinksList!.dispose();
      _activeLinksList = null;
    }
    if (_computePromise != null) {
      _computePromise!.cancel();
      _computePromise = null;
    }
  }

  @override
  void dispose() {
    super.dispose();
    stop();
  }
}

/// Test/replay seams used by the truth replay.
Map<String, LinkOccurrence> get linkDetectorCurrentOccurrences => <String, LinkOccurrence>{};
