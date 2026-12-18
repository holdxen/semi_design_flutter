// Upstream-derived tests for the inlay-hint hover and location/command layer.
//
// Reference: `src/vs/editor/contrib/inlayHints/browser/inlayHintsHover.ts`
// (`computeAsync`, the ordinal constants, the "Double-click to insert" and
// link-hint texts) and `inlayHintsLocations.ts`
// (`goToDefinitionWithLocation`, `showGoToContextMenu`) plus
// `inlayHintsController._installLinkGesture().onExecute`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart'
    show MonacoMultiCursorModifier;
import 'package:semi_design_flutter/src/monaco/language/code_lens.dart'
    show MonacoCommand;
import 'package:semi_design_flutter/src/monaco/language/formatting.dart'
    show MonacoTextEdit;
import 'package:semi_design_flutter/src/monaco/language/hover.dart'
    show MonacoHoverPart;
import 'package:semi_design_flutter/src/monaco/language/inlay_hint.dart';
import 'package:semi_design_flutter/src/monaco/language/inlay_hint_hover.dart';
import 'package:semi_design_flutter/src/monaco/language/inlay_hint_locations.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart'
    show CancellationToken;
import 'package:semi_design_flutter/src/monaco/language/navigation.dart'
    show MonacoLocation;
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

MonacoInlayHint _hint({
  String label = ': int',
  List<InlayHintLabelPart>? parts,
  String? tooltip,
  List<MonacoTextEdit> textEdits = const <MonacoTextEdit>[],
}) =>
    MonacoInlayHint(
      position: const Position(1, 4),
      label: label,
      labelParts: parts,
      tooltip: tooltip,
      textEdits: textEdits,
    );

InlayHintItem _item(MonacoInlayHint hint) => InlayHintItem(
      hint,
      InlayHintAnchor(Range(1, 1, 1, 4), InlayHintAnchorDirection.after),
      _NullProvider(),
    );

class _NullProvider implements InlayHintProvider {
  @override
  Future<List<MonacoInlayHint>?> provideInlayHints(
    Document model,
    Range range,
    CancellationToken token,
  ) async => const <MonacoInlayHint>[];
}

void main() {
  group('InlayHintsHover.computeParts', () {
    test('emits item tooltip, part tooltip and the link hint with ordinals', () {
      final InlayHintItem item = _item(_hint(
        label: 'value-of: int',
        tooltip: 'hint tooltip',
        parts: <InlayHintLabelPart>[
          const InlayHintLabelPart(
            label: 'value-of',
            tooltip: 'part tooltip',
            command: MonacoCommand(id: 'a.b', title: 'AB'),
          ),
          const InlayHintLabelPart(label: ': int'),
        ],
      ));
      final List<MonacoHoverPart> parts = InlayHintsHover.computeParts(
        part: RenderedInlayHintLabelPart(item, 0),
        multiCursorModifier: MonacoMultiCursorModifier.altKey,
        isMacintosh: true,
      );
      expect(parts, hasLength(3));
      expect(parts[0].contents, 'hint tooltip');
      expect(parts[0].ordinal, InlayHintsHover.itemTooltipOrdinal);
      expect(parts[1].contents, 'part tooltip');
      expect(parts[1].ordinal, InlayHintsHover.partTooltipOrdinal);
      // `useMetaKey` on macOS -> "cmd + click".
      expect(parts[2].contents,
          '[Execute Command](command:a.b "AB") (cmd + click)');
      expect(parts[2].ordinal, InlayHintsHover.linkHintOrdinal);
      for (final MonacoHoverPart part in parts) {
        expect(part.range, item.anchor.range);
      }
    });

    test('adds "Double-click to insert" for a hint with textEdits', () {
      final InlayHintItem item = _item(_hint(
        textEdits: <MonacoTextEdit>[
          MonacoTextEdit(range: Range(1, 4, 1, 4), newText: ': int'),
        ],
      ));
      final List<MonacoHoverPart> parts = InlayHintsHover.computeParts(
        part: RenderedInlayHintLabelPart(item, 0),
        multiCursorModifier: MonacoMultiCursorModifier.ctrlCmd,
        isMacintosh: false,
      );
      expect(parts.single.contents, InlayHintsHover.doubleClickHintText);
      expect(parts.single.ordinal, InlayHintsHover.doubleClickHintOrdinal);
    });

    test('location + command asks for the context menu', () {
      final InlayHintItem item = _item(_hint(
        parts: <InlayHintLabelPart>[
          InlayHintLabelPart(
            label: 'x',
            location: MonacoLocation(range: Range(1, 1, 1, 2), uri: 'file:///a'),
            command: const MonacoCommand(id: 'a.b', title: 'AB'),
          ),
        ],
      ));
      final List<MonacoHoverPart> parts = InlayHintsHover.computeParts(
        part: RenderedInlayHintLabelPart(item, 0),
        multiCursorModifier: MonacoMultiCursorModifier.ctrlCmd,
        isMacintosh: true,
      );
      expect(parts.single.contents, 'Go to Definition (option + click), '
          'right click for more');
      expect(parts.single.ordinal, InlayHintsHover.linkHintOrdinal);
    });

    test('location-only and command-only link hints', () {
      final MonacoInlayHint locationOnly = _hint(
        parts: <InlayHintLabelPart>[
          InlayHintLabelPart(
            label: 'x',
            location: MonacoLocation(range: Range(1, 1, 1, 2), uri: 'file:///a'),
          ),
        ],
      );
      expect(
        InlayHintsHover.linkHintText(
          locationOnly.parts.single,
          multiCursorModifier: MonacoMultiCursorModifier.altKey,
          isMacintosh: true,
        ),
        'Go to Definition (cmd + click)',
      );
      final MonacoInlayHint plain = _hint();
      expect(
        InlayHintsHover.linkHintText(
          plain.parts.single,
          multiCursorModifier: MonacoMultiCursorModifier.altKey,
          isMacintosh: true,
        ),
        isNull,
      );
    });

    test('keybinding label follows multiCursorModifier and platform', () {
      expect(
        InlayHintsHover.linkKeybindingLabel(
          multiCursorModifier: MonacoMultiCursorModifier.altKey,
          isMacintosh: false,
        ),
        'ctrl + click',
      );
      expect(
        InlayHintsHover.linkKeybindingLabel(
          multiCursorModifier: MonacoMultiCursorModifier.ctrlCmd,
          isMacintosh: false,
        ),
        'alt + click',
      );
      expect(
        InlayHintsHover.linkKeybindingLabel(
          multiCursorModifier: MonacoMultiCursorModifier.ctrlCmd,
          isMacintosh: true,
        ),
        'option + click',
      );
    });

    test('label part location hovers get ordinals 2 + index', () {
      final InlayHintItem item = _item(_hint());
      final List<MonacoHoverPart> parts = InlayHintsHover.computeParts(
        part: RenderedInlayHintLabelPart(item, 0),
        multiCursorModifier: MonacoMultiCursorModifier.altKey,
        isMacintosh: true,
        labelLocationHovers: <String>['doc one', 'doc two'],
      );
      expect(parts, hasLength(2));
      expect(parts[0].contents, 'doc one');
      expect(parts[0].ordinal, InlayHintsHover.labelLocationHoverBaseOrdinal);
      expect(parts[1].ordinal, InlayHintsHover.labelLocationHoverBaseOrdinal + 1);
    });
  });

  group('InlayHintPartAction', () {
    test('a location wins over a command', () {
      final InlayHintLabelPart part = InlayHintLabelPart(
        label: 'x',
        location: MonacoLocation(range: Range(1, 1, 1, 2), uri: 'file:///a'),
        command: const MonacoCommand(id: 'a.b', title: 'AB'),
      );
      final InlayHintPartAction action = InlayHintPartAction.forPart(part);
      expect(action.activation, InlayHintPartActivation.goToDefinition);
      expect(action.location, part.location);
      expect(action.command, isNull);
    });

    test('a command runs when there is no location', () {
      final InlayHintPartAction action = InlayHintPartAction.forPart(
        const InlayHintLabelPart(
          label: 'x',
          command: MonacoCommand(id: 'a.b', title: 'AB'),
        ),
      );
      expect(action.activation, InlayHintPartActivation.executeCommand);
      expect(action.command!.id, 'a.b');
    });

    test('a plain part does nothing', () {
      expect(
        InlayHintPartAction.forPart(const InlayHintLabelPart(label: 'x'))
            .activation,
        InlayHintPartActivation.none,
      );
    });
  });

  group('inlayHintDefinitionRequest', () {
    test('honours side-by-side and the peek option', () {
      final InlayHintLabelPart part = InlayHintLabelPart(
        label: 'x',
        location: MonacoLocation(range: Range(2, 2, 2, 3), uri: 'file:///a'),
      );
      expect(
        inlayHintDefinitionRequest(
          part: part,
          hasSideBySideModifier: false,
          definitionLinkOpensInPeek: true,
          isInPeek: false,
        )!
            .openInPeek,
        isTrue,
      );
      expect(
        inlayHintDefinitionRequest(
          part: part,
          hasSideBySideModifier: true,
          definitionLinkOpensInPeek: true,
          isInPeek: false,
        )!
            .openToSide,
        isTrue,
      );
      expect(
        inlayHintDefinitionRequest(
          part: part,
          hasSideBySideModifier: false,
          definitionLinkOpensInPeek: true,
          isInPeek: true,
        )!
            .openInPeek,
        isFalse,
      );
      expect(
        inlayHintDefinitionRequest(
          part: const InlayHintLabelPart(label: 'x'),
          hasSideBySideModifier: false,
          definitionLinkOpensInPeek: true,
          isInPeek: false,
        ),
        isNull,
      );
    });
  });

  group('inlayHintContextMenuEntries', () {
    test('filters navigation actions to the editor-context menu, then the command', () {
      final InlayHintLabelPart part = InlayHintLabelPart(
        label: 'x',
        location: MonacoLocation(range: Range(1, 1, 1, 2), uri: 'file:///a'),
        command: const MonacoCommand(id: 'a.b', title: 'AB'),
      );
      final List<InlayHintContextMenuEntry> entries =
          inlayHintContextMenuEntries(
        part: part,
        symbolNavigationActions: const <({String id, String title})>[
          (id: 'editor.action.revealDefinition', title: 'Go to Definition'),
          (id: 'editor.action.peekDefinition', title: 'Peek Definition'),
          (id: 'editor.action.goToTypeDefinition', title: 'Go to Type'),
        ],
        editorContextMenuIds: const <String>{
          'editor.action.revealDefinition',
          'editor.action.goToTypeDefinition',
        },
      );
      expect(entries.map((InlayHintContextMenuEntry e) => e.kind).toList(), <
          InlayHintContextMenuEntryKind>[
        InlayHintContextMenuEntryKind.symbolNavigation,
        InlayHintContextMenuEntryKind.symbolNavigation,
        InlayHintContextMenuEntryKind.separator,
        InlayHintContextMenuEntryKind.command,
      ]);
      expect(entries[0].id, 'editor.action.revealDefinition');
      expect(entries[1].id, 'editor.action.goToTypeDefinition');
      for (final InlayHintContextMenuEntry entry in entries) {
        if (entry.kind == InlayHintContextMenuEntryKind.symbolNavigation) {
          expect(entry.location, part.location);
        }
      }
      expect(entries[3].id, 'a.b');
      expect(entries[3].command, part.command);
    });

    test('returns nothing when the part has no location', () {
      expect(
        inlayHintContextMenuEntries(
          part: const InlayHintLabelPart(label: 'x'),
          editorContextMenuIds: const <String>{'a'},
        ),
        isEmpty,
      );
    });
  });
}
