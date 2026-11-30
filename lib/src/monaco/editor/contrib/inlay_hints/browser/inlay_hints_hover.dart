// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/inlayHints/browser/inlayHintsHover.ts
// @bfbf12b (173 lines, **no DOM references**). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * `MarkdownHoverParticipant` base, editor and DI services are dynamic
//     handles / host hooks; the reachable-under-test surface is
//     `suggestHoverAnchor` and the tooltip/link-hint branches of
//     `computeAsync`.
//   * `AsyncIterableProducer` → `Stream` (the port keeps the same emission
//     order and ordinals).
//   * `platform.isMacintosh` is the ported top-level flag.
// ---------------------------------------------------------------------------

import 'dart:async';

import '../../../../base/common/html_content.dart'
    show IMarkdownString, MarkdownString, isEmptyMarkdownString;
import '../../../../base/common/platform.dart' show isMacintosh;
import '../../../common/config/editor_options.dart' show EditorOption;
import '../../../common/core/position.dart' show Position;
import '../../../common/core/range.dart' show Range;
import '../../hover/browser/hover_types.dart' show HoverAnchor, HoverForeignElementAnchor;
import '../../hover/browser/markdown_hover_participant.dart' show MarkdownHover;
import '../../inlayHints/browser/inlay_hints.dart' show CommandLike, asCommandLink;
import '../../inlayHints/browser/inlay_hints_controller.dart' show RenderedInlayHintLabelPart;

/// 1:1: `InlayHintsHoverAnchor extends HoverForeignElementAnchor`.
class InlayHintsHoverAnchor extends HoverForeignElementAnchor {
  InlayHintsHoverAnchor(
    this.part,
    Object owner,
    num? initialMousePosX,
    num? initialMousePosY,
  ) : super(
          10,
          owner,
          part.item.anchor.range,
          initialMousePosX,
          initialMousePosY,
          true,
        );

  final RenderedInlayHintLabelPart part;
}

/// 1:1: the tooltip/link-hint messages `computeAsync` emits before the
/// provider results.
class InlayHintsHoverMessages {
  const InlayHintsHoverMessages(this.messages);

  final List<InlayHintsHoverMessage> messages;
}

/// One emitted hover message with the source's ordinal.
class InlayHintsHoverMessage {
  const InlayHintsHoverMessage(this.contents, this.ordinal);

  final IMarkdownString contents;
  final int ordinal;

  Map<String, Object?> toJson() => <String, Object?>{
        'value': contents.value,
        'isTrusted': contents.isTrusted,
        'ordinal': ordinal,
      };
}

/// 1:1: `localize` messages used by `computeAsync`.
const String inlayHintDblClickMessage = 'Double-click to insert';

/// 1:1: `computeAsync`'s synchronous message assembly.
///
/// Mirrors the source order: (1) inlay tooltip, (1.2) dbl-click hint,
/// (2) label-part tooltip, (2.2) location/command link hint.
List<InlayHintsHoverMessage> computeInlayHintsHoverMessages({
  required RenderedInlayHintLabelPart part,
  required bool useMetaKey,
  required Range anchorRange,
  bool? isMacOverride,
}) {
  final bool isMac = isMacOverride ?? isMacintosh;
  final List<InlayHintsHoverMessage> out = <InlayHintsHoverMessage>[];

  dynamic hint = part.item.hint;
  dynamic hintLabel = hint is Map ? null : hint;

  // (1) Inlay Tooltip
  final Object? hintTooltip = hint is Map ? hint['tooltip'] : hintLabel.tooltip;
  Object? itemTooltip;
  if (hintTooltip is String) {
    itemTooltip = MarkdownString().appendText(hintTooltip);
  } else if (hintTooltip != null) {
    itemTooltip = _asMarkdown(hintTooltip);
  }
  if (itemTooltip != null) {
    out.add(InlayHintsHoverMessage(itemTooltip as IMarkdownString, 0));
  }

  // (1.2) Inlay dbl-click gesture
  final Object? textEdits = hint is Map ? hint['textEdits'] : hintLabel.textEdits;
  if (textEdits is List && textEdits.isNotEmpty) {
    out.add(InlayHintsHoverMessage(
        MarkdownString().appendText(inlayHintDblClickMessage), 10001));
  }

  // (2) Inlay Label Part Tooltip
  final Map<String, Object?> labelPart = part.part;
  final Object? partTooltipRaw = labelPart['tooltip'];
  Object? partTooltip;
  if (partTooltipRaw is String) {
    partTooltip = MarkdownString().appendText(partTooltipRaw);
  } else if (partTooltipRaw != null) {
    partTooltip = _asMarkdown(partTooltipRaw);
  }
  if (partTooltip != null) {
    out.add(InlayHintsHoverMessage(partTooltip as IMarkdownString, 1));
  }

  // (2.2) Inlay Label Part Help Hover
  final Object? location = labelPart['location'];
  final Object? command = labelPart['command'];
  if (location != null || command != null) {
    final String kb = useMetaKey
        ? (isMac ? 'cmd + click' : 'ctrl + click')
        : (isMac ? 'option + click' : 'alt + click');

    MarkdownString? linkHint;
    if (location != null && command != null) {
      linkHint = MarkdownString()
          .appendText('Go to Definition ($kb), right click for more');
    } else if (location != null) {
      linkHint = MarkdownString().appendText('Go to Definition ($kb)');
    } else if (command != null) {
      final CommandLike commandLike = command is CommandLike
          ? command
          : CommandLike(_prop(command, 'id') as String,
              (_prop(command, 'arguments') as List<Object?>?));
      final String commandLink = asCommandLink(commandLike);
      final String title = _prop(command, 'title') as String;
      linkHint = MarkdownString(
        '[$_executeCommandLabel]($commandLink "$title") ($kb)',
        true,
      );
    }
    if (linkHint != null) {
      out.add(InlayHintsHoverMessage(linkHint, 10000));
    }
  }

  return out;
}

/// Converts a markdown-shaped carrier (`IMarkdownString` object or a
/// `{ value, isTrusted }` map used by replays) into the port's type.
IMarkdownString _asMarkdown(Object value) {
  if (value is IMarkdownString) {
    return value;
  }
  if (value is Map) {
    return MarkdownString(value['value'] as String? ?? '',
        value['isTrusted'] as bool? ?? false);
  }
  return MarkdownString('$value');
}

/// 1:1: `localize('hint.cmd', "Execute Command")`.
const String _executeCommandLabel = 'Execute Command';

Object? _prop(Object? target, String name) {
  if (target == null) {
    return null;
  }
  if (target is Map) {
    return target[name];
  }
  try {
    return (target as dynamic).toJson()[name];
  } catch (_) {
    return null;
  }
}

/// 1:1: `InlayHintsHover extends MarkdownHoverParticipant`.
///
/// The participant rendering pipeline is a host concern; the port keeps the
/// anchor suggestion rule and the async hover assembly.
class InlayHintsHover {
  InlayHintsHover({dynamic editor}) {
    _editor = editor;
  }

  late final dynamic _editor;

  /// 1:1: `public override readonly hoverOrdinal = 6`.
  final int hoverOrdinal = 6;

  /// 1:1: `suggestHoverAnchor(mouseEvent)`.
  InlayHintsHoverAnchor? suggestHoverAnchor(dynamic mouseEvent) {
    final dynamic controller = (_editor as dynamic).getInlayHintsController?.call();
    if (controller == null) {
      return null;
    }
    final dynamic target = (mouseEvent as dynamic).target;
    if ((target as dynamic).type != 'CONTENT_TEXT') {
      return null;
    }
    final dynamic options = (target as dynamic).detail?.injectedText?.options;
    if (options == null) {
      return null;
    }
    final dynamic attachedData = (options as dynamic).attachedData;
    if (attachedData is! RenderedInlayHintLabelPart) {
      return null;
    }
    final dynamic event = (mouseEvent as dynamic).event;
    return InlayHintsHoverAnchor(
      attachedData,
      this,
      (event as dynamic).posx as num?,
      (event as dynamic).posy as num?,
    );
  }

  /// 1:1: `computeSync()` — always empty.
  List<MarkdownHover> computeSync() => <MarkdownHover>[];

  /// 1:1: `computeAsync(anchor, lineDecorations, source, token)` — the
  /// synchronous message list followed by the provider results stream.
  Stream<MarkdownHover> computeAsync(
    HoverAnchor anchor,
    List<Object?> lineDecorations,
    Object source,
    Object? token,
  ) {
    if (anchor is! InlayHintsHoverAnchor) {
      return const Stream<MarkdownHover>.empty();
    }

    final bool useMetaKey =
        ((_editor as dynamic).getOption(EditorOption.multiCursorModifier)
            as Object?) ==
        'altKey';

    final List<InlayHintsHoverMessage> messages = computeInlayHintsHoverMessages(
      part: anchor.part,
      useMetaKey: useMetaKey,
      anchorRange: anchor.range,
    );

    return Stream<MarkdownHover>.fromIterable(<MarkdownHover>[
      for (final InlayHintsHoverMessage m in messages)
        MarkdownHover(this, anchor.range, <Object>[m.contents], false, m.ordinal),
    ]);
  }
}

/// 1:1: `isEmptyMarkdownString(contents)` re-export for the provider branch.
bool inlayHintsHoverIsEmptyContents(Object contents) =>
    isEmptyMarkdownString(contents);

/// 1:1: the provider-result ordinal (`2 + item.ordinal`).
int inlayHintsProviderHoverOrdinal(int itemOrdinal) => 2 + itemOrdinal;

/// 1:1: the position handed to the provider.
Position inlayHintsProviderPosition(Range range) =>
    Position(range.startLineNumber, range.startColumn);
