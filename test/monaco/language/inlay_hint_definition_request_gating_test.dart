// Upstream-derived gating matrix for `inlayHintDefinitionRequest` — the
// `canPeek` decision of `goToDefinitionWithLocation`.
//
// Reference (`bfbf12b35b9` = VS Code 1.148.0):
//  * `src/vs/editor/contrib/inlayHints/browser/inlayHintsLocations.ts:104-110`
//
//      const openToSide = event.hasSideBySideModifier;
//      const isInPeek = PeekContext.inPeekEditor.getValue(contextKeyService);
//      const canPeek = !openToSide && editor.getOption(EditorOption.definitionLinkOpensInPeek) && !isInPeek;
//      const action = new DefinitionAction({ openToSide, openInPeek: canPeek, muteMessage: true }, ...);
//
//  * `src/vs/editor/contrib/peekView/browser/peekView.ts:60-73` —
//    `PeekContext.inPeekEditor` is true when the editor itself is hosted
//    inside a peek view (the port's host-provided `isInPeek` flag).
//  * `src/vs/editor/common/config/editorOptions.ts:6723-6725` —
//    `definitionLinkOpensInPeek` is an `EditorBooleanOption`, default `false`.
//
// The pure decision layer was already ported (`inlay_hint_locations.dart`);
// wave174 wires it into the click path (see
// `test/monaco/editor_view/inlay_definition_peek_widget_test.dart`, which is
// RED without the delivered `semi_code_editor.dart` hunk). This file pins the
// full 2x2x2 matrix so a wiring regression cannot silently drop a guard.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/inlay_hint.dart';
import 'package:semi_design_flutter/src/monaco/language/inlay_hint_locations.dart';
import 'package:semi_design_flutter/src/monaco/language/navigation.dart'
    show MonacoLocation;
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

void main() {
  final MonacoLocation location = MonacoLocation(
    range: Range(2, 2, 2, 3),
    uri: 'file:///target.dart',
  );
  final InlayHintLabelPart part = InlayHintLabelPart(
    label: 'x',
    location: location,
  );
  const InlayHintLabelPart plain = InlayHintLabelPart(label: 'x');

  group('inlayHintDefinitionRequest gating matrix '
      '(inlayHintsLocations.ts:104-110)', () {
    // (definitionLinkOpensInPeek, hasSideBySideModifier, isInPeek,
    //  expected openInPeek, expected openToSide)
    final List<(bool, bool, bool, bool, bool)> cases =
        <(bool, bool, bool, bool, bool)>[
          (false, false, false, false, false),
          (true, false, false, true, false),
          (false, true, false, false, true),
          (true, true, false, false, true),
          (false, false, true, false, false),
          (true, false, true, false, false),
          (false, true, true, false, true),
          (true, true, true, false, true),
        ];

    for (final (bool option, bool side, bool inPeek, bool peek, bool toSide)
        in cases) {
      test('option: $option, sideBySide: $side, isInPeek: $inPeek '
          '→ openInPeek: $peek, openToSide: $toSide', () {
        final InlayHintDefinitionRequest request = inlayHintDefinitionRequest(
          part: part,
          hasSideBySideModifier: side,
          definitionLinkOpensInPeek: option,
          isInPeek: inPeek,
        )!;
        expect(request.openInPeek, peek);
        expect(request.openToSide, toSide);
        expect(request.location, location);
      });
    }

    test('the side-by-side modifier always suppresses the peek', () {
      // `canPeek = !openToSide && ...` — the first conjunct alone decides.
      expect(
        inlayHintDefinitionRequest(
          part: part,
          hasSideBySideModifier: true,
          definitionLinkOpensInPeek: true,
          isInPeek: false,
        )!.openInPeek,
        isFalse,
      );
    });

    test('isInPeek suppresses a nested peek even with the option on', () {
      // `!isInPeek` — the editor is already hosted inside a peek view.
      expect(
        inlayHintDefinitionRequest(
          part: part,
          hasSideBySideModifier: false,
          definitionLinkOpensInPeek: true,
          isInPeek: true,
        )!.openInPeek,
        isFalse,
      );
    });

    test('a part without a location returns null (upstream early return)', () {
      expect(
        inlayHintDefinitionRequest(
          part: plain,
          hasSideBySideModifier: false,
          definitionLinkOpensInPeek: true,
          isInPeek: false,
        ),
        isNull,
      );
    });
  });
}
