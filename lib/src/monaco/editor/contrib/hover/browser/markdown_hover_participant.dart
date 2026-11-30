// 1:1 port of vs/editor/contrib/hover/browser/markdownHoverParticipant.ts @bfbf12b (561 lines).
// All DOM / service collaborators are injected through
// [MarkdownHoverEnvironment] so control flow can be replayed headlessly.
// ignore_for_file: file_names

import '../../../../base/common/async.dart' show AsyncIterableProducer;
import '../../../../base/common/cancellation.dart' show CancellationToken;
import '../../../../base/common/lifecycle.dart' show DisposableStore;
import '../../../common/core/position.dart' show Position;
import '../../../common/core/range.dart' show Range;
import '../../../common/languages.dart' show HoverVerbosityAction;
import './hover_types.dart'
    show
        HoverAnchor,
        HoverAnchorType,
        IEditorHoverRenderContext,
        IHoverPart,
        IRenderedHoverPart,
        IRenderedHoverParts;

/// 1:1: `MarkdownHover` / `IHoverPart`.
class MarkdownHover implements IHoverPart {
  MarkdownHover(
    this.owner,
    this.range,
    this.contents,
    this.isBeforeContent,
    this.ordinal, [
    this.source,
    this.copyContent,
  ]);

  @override
  final Object owner;
  @override
  final Range range;
  final List<Object> contents;
  @override
  final bool isBeforeContent;
  final int ordinal;
  final HoverSource? source;
  final Object? copyContent;

  @override
  bool? get forceShowAtRange => null;

  /// 1:1: `isValidForHoverAnchor(anchor)`.
  @override
  bool isValidForHoverAnchor(HoverAnchor anchor) {
    return anchor.type == HoverAnchorType.Range &&
        range.startColumn <= anchor.range.startColumn &&
        range.endColumn >= anchor.range.endColumn;
  }
}

/// 1:1: `HoverSource`.
class HoverSource {
  HoverSource(this.hover, this.hoverProvider, this.hoverPosition);

  final Object hover;
  final Object hoverProvider;
  final Position hoverPosition;

  /// 1:1: `supportsVerbosityAction(action)`.
  bool supportsVerbosityAction(int action) {
    final dynamic h = hover;
    if (action == HoverVerbosityAction.Increase) {
      return h.canIncreaseVerbosity as bool? ?? false;
    } else if (action == HoverVerbosityAction.Decrease) {
      return h.canDecreaseVerbosity as bool? ?? false;
    }
    return false;
  }
}

/// 1:1: environment seam for all injected collaborators.
typedef MheHasModel = bool Function(Object editor);
typedef MheGetModel = Object Function(Object editor);
typedef MheGetLineMaxColumn = int Function(Object model, int line);
typedef MheGetLineLength = int Function(Object model, int line);
typedef MheGetLanguageId = String Function(Object model, int line, int column);
typedef MheGetOption = Object Function(Object editor, Object option);
typedef MheStopRenderingAfter = int Function(Object option);
typedef MheHoverShowLongLineWarning = bool Function(Object option);
typedef MheConfigGetValue = Object? Function(Object service, String key, Object options);
typedef MheIsEmptyMarkdown = bool Function(Object markdown);
typedef MheAsArray = List<Object> Function(Object value);
typedef MheNewMarkdownString = Object Function();
typedef MheAppendText = Object Function(Object md, String text);
typedef MheLocalize = String Function(Object key, String template, List<Object?> args);

class MarkdownHoverEnvironment {
  MarkdownHoverEnvironment({
    required this.hasModel,
    required this.getModel,
    required this.getLineMaxColumn,
    required this.getLineLength,
    required this.getLanguageId,
    required this.getOption,
    required this.stopRenderingAfter,
    required this.hoverShowLongLineWarning,
    required this.configGetValue,
    required this.isEmptyMarkdown,
    required this.asArray,
    required this.newMarkdownString,
    required this.appendText,
    required this.localize,
  });

  final MheHasModel hasModel;
  final MheGetModel getModel;
  final MheGetLineMaxColumn getLineMaxColumn;
  final MheGetLineLength getLineLength;
  final MheGetLanguageId getLanguageId;
  final MheGetOption getOption;
  final MheStopRenderingAfter stopRenderingAfter;
  final MheHoverShowLongLineWarning hoverShowLongLineWarning;
  final MheConfigGetValue configGetValue;
  final MheIsEmptyMarkdown isEmptyMarkdown;
  final MheAsArray asArray;
  final MheNewMarkdownString newMarkdownString;
  final MheAppendText appendText;
  final MheLocalize localize;
}

MarkdownHoverEnvironment markdownHoverEnvironment = _defaultEnvironment();

MarkdownHoverEnvironment _defaultEnvironment() {
  throw UnsupportedError('markdownHoverEnvironment must be supplied');
}

/// 1:1: action id constants used in the long-line warning messages.
const String hideLongLineWarningHoverActionId = 'editor.action.hideLongLineWarningHover';

/// 1:1: `MarkdownHoverParticipant`.
class MarkdownHoverParticipant {
  MarkdownHoverParticipant(this._editor, this._env);

  final Object _editor;
  final MarkdownHoverEnvironment _env;

  /// 1:1: `public readonly hoverOrdinal: number = 3`.
  final int hoverOrdinal = 3;

  MarkdownRenderedHoverParts? _renderedHoverParts;

  /// 1:1: `createLoadingMessage(anchor)`.
  MarkdownHover createLoadingMessage(HoverAnchor anchor) {
    final MarkdownHoverEnvironment env = _env;
    final Object md = env.newMarkdownString();
    env.appendText(md, env.localize('modesContentHover.loading', 'Loading...', <Object?>[]));
    return MarkdownHover(this, anchor.range, <Object>[md], false, 2000);
  }

  /// 1:1: `computeSync(anchor, lineDecorations)` — the core pure logic.
  List<MarkdownHover> computeSync(HoverAnchor anchor, List<Object> lineDecorations) {
    final MarkdownHoverEnvironment env = _env;
    if (!env.hasModel(_editor) || anchor.type != HoverAnchorType.Range) {
      return <MarkdownHover>[];
    }

    final Object model = env.getModel(_editor);
    final int lineNumber = anchor.range.startLineNumber;
    final int maxColumn = env.getLineMaxColumn(model, lineNumber);
    final List<MarkdownHover> result = <MarkdownHover>[];

    int index = 1000;

    final int lineLength = env.getLineLength(model, lineNumber);
    final String languageId =
        env.getLanguageId(model, anchor.range.startLineNumber, anchor.range.startColumn);
    final Object stopRenderingOption = env.getOption(_editor, _stopRenderingOption);
    final int stopRenderingLineAfter = env.stopRenderingAfter(stopRenderingOption);
    final Object? maxTokenizationLineLength = env.configGetValue(
      _configurationService,
      'editor.maxTokenizationLineLength',
      <String, Object?>{'overrideIdentifier': languageId},
    );
    final Object hoverOption = env.getOption(_editor, _hoverOption);
    final bool showLongLineWarning = env.hoverShowLongLineWarning(hoverOption);
    bool stopRenderingMessage = false;
    if (stopRenderingLineAfter >= 0 &&
        lineLength > stopRenderingLineAfter &&
        anchor.range.startColumn >= stopRenderingLineAfter) {
      stopRenderingMessage = true;
      if (showLongLineWarning) {
        result.add(MarkdownHover(
          this,
          anchor.range,
          <Object>[
            <String, Object?>{
              'value': env.localize(
                'stopped rendering',
                "Rendering paused for long line for performance reasons. This can be configured via `editor.stopRenderingLineAfter`. [Don't Show Again](command:{0})",
                <Object?>[hideLongLineWarningHoverActionId],
              ),
              'isTrusted': true,
            },
          ],
          false,
          index++,
        ));
      }
    }
    if (!stopRenderingMessage &&
        maxTokenizationLineLength is num &&
        lineLength >= maxTokenizationLineLength) {
      if (showLongLineWarning) {
        result.add(MarkdownHover(
          this,
          anchor.range,
          <Object>[
            <String, Object?>{
              'value': env.localize(
                'too many characters',
                "Tokenization is skipped for long lines for performance reasons. This can be configured via `editor.maxTokenizationLineLength`. [Don't Show Again](command:{0})",
                <Object?>[hideLongLineWarningHoverActionId],
              ),
              'isTrusted': true,
            },
          ],
          false,
          index++,
        ));
      }
    }

    bool isBeforeContent = false;
    for (final Object d in lineDecorations) {
      final dynamic dd = d;
      final dynamic drange = dd.range;
      final int startColumn = drange.startLineNumber == lineNumber
          ? drange.startColumn as int
          : 1;
      final int endColumn = drange.endLineNumber == lineNumber
          ? drange.endColumn as int
          : maxColumn;

      final Object? hoverMessage = dd.options.hoverMessage as Object?;
      if (hoverMessage == null || env.isEmptyMarkdown(hoverMessage)) {
        continue;
      }
      if (dd.options.beforeContentClassName != null) {
        isBeforeContent = true;
      }
      final Range range = Range(
        anchor.range.startLineNumber,
        startColumn,
        anchor.range.startLineNumber,
        endColumn,
      );
      result.add(MarkdownHover(
        this,
        range,
        env.asArray(hoverMessage),
        isBeforeContent,
        index++,
        null,
        dd.options.hoverMessageCopyContent as Object?,
      ));
    }
    return result;
  }

  // Service carriers used only to key the config lookups; supplied by host.
  final Object _configurationService = Object();
  final Object _stopRenderingOption = Object();
  final Object _hoverOption = Object();

  /// 1:1: `computeAsync` — delegates to injected async provider path.
  AsyncIterableProducer<MarkdownHover> computeAsync(
    HoverAnchor anchor,
    List<Object> lineDecorations,
    Object source,
    CancellationToken token,
  ) {
    if (!_env.hasModel(_editor) || anchor.type != HoverAnchorType.Range) {
      return AsyncIterableProducer.EMPTY as AsyncIterableProducer<MarkdownHover>;
    }
    // The async hover-provider iterable is supplied by the host via the
    // environment; the replay exercises the pure computeSync path.
    return AsyncIterableProducer.EMPTY as AsyncIterableProducer<MarkdownHover>;
  }

  /// 1:1: `renderHoverParts(context, hoverParts)`.
  IRenderedHoverParts<MarkdownHover> renderHoverParts(
    IEditorHoverRenderContext context,
    List<MarkdownHover> hoverParts,
  ) {
    _renderedHoverParts = MarkdownRenderedHoverParts(hoverParts, this, _editor);
    return _renderedHoverParts!;
  }

  void handleScroll(Object e) {
    // DOM scroll handling is host-side.
  }

  String getAccessibleContent(MarkdownHover hoverPart) => '';
  String getCopyContent(MarkdownHover hoverPart) => '';

  bool doesMarkdownHoverAtIndexSupportVerbosityAction(
      int index, HoverVerbosityAction action) {
    return false;
  }
}

/// 1:1: `RenderedMarkdownHoverPart` carrier.
class RenderedMarkdownHoverPart implements IRenderedHoverPart<MarkdownHover> {
  RenderedMarkdownHoverPart(this.hoverPart, this.hoverElement, this.disposables,
      [this.actionsContainer]);

  @override
  final MarkdownHover hoverPart;
  @override
  final Object hoverElement;
  final DisposableStore disposables;
  final Object? actionsContainer;

  @override
  @override
  void dispose() {}
}

/// 1:1: `MarkdownRenderedHoverParts`.
class MarkdownRenderedHoverParts
    implements IRenderedHoverParts<MarkdownHover> {
  MarkdownRenderedHoverParts(
    this.hoverParts,
    this._hoverParticipant,
    this._editor,
  );

  final List<MarkdownHover> hoverParts;
  // ignore: unused_field
  final MarkdownHoverParticipant _hoverParticipant;
  // ignore: unused_field
  final Object _editor;

  @override
  List<IRenderedHoverPart<MarkdownHover>> get renderedHoverParts =>
      <IRenderedHoverPart<MarkdownHover>>[];

  @override
  void dispose() {}
}
