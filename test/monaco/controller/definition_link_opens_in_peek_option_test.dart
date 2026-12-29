// Upstream-derived round-trip tests for the typed
// `MonacoEditorOptions.definitionLinkOpensInPeek` field (wave174).
//
// Reference (`bfbf12b35b9` = VS Code 1.148.0):
//  * `src/vs/editor/common/config/editorOptions.ts:6723-6725` —
//
//      EditorBooleanOption definitionLinkOpensInPeek, 'definitionLinkOpensInPeek', false,
//      nls.localize('definitionLinkOpensInPeek', "Controls whether the Go to Definition mouse gesture always opens the peek widget."),
//
//  * Consumed by `inlayHintsLocations.ts:104-110` (`canPeek`) and — residual —
//    `goToDefinitionAtPosition.ts:306`.
//
// Before wave174 the key was `explicitException` in the registry: it only
// round-tripped through `extraOptions`/`monacoOptionDefaults`. This file pins
// the typed-field promotion (`optionValue` default, `copyWith`, `==`/
// `hashCode`, `extraOptions` precedence) so `options_registry.dart` can flip
// the bucket to `implemented`. The behavioural side lives in
// `test/monaco/editor_view/inlay_definition_peek_widget_test.dart` (which
// depends on the delivered `/tmp/wave174-bc-semi.diff`).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/options_registry.dart'
    show monacoOptionDefaults;

void main() {
  group('MonacoEditorOptions.definitionLinkOpensInPeek', () {
    test('defaults to false (editorOptions.ts:6725)', () {
      final MonacoEditorOptions defaults = MonacoEditorOptions();
      expect(defaults.definitionLinkOpensInPeek, isFalse);
      expect(defaults.optionValue('definitionLinkOpensInPeek'), isFalse);
      expect(
        monacoOptionDefaults['definitionLinkOpensInPeek'],
        isFalse,
        reason: 'the registry default still backs the generic lookup',
      );
    });

    test('copyWith promotes the value and optionValue reads it back', () {
      final MonacoEditorOptions on = MonacoEditorOptions().copyWith(
        definitionLinkOpensInPeek: true,
      );
      expect(on.definitionLinkOpensInPeek, isTrue);
      expect(on.optionValue('definitionLinkOpensInPeek'), isTrue);
      // Untouched copy keeps the default.
      expect(
        MonacoEditorOptions().copyWith(fontSize: 14).definitionLinkOpensInPeek,
        isFalse,
      );
    });

    test('== and hashCode include the field', () {
      final MonacoEditorOptions on = MonacoEditorOptions().copyWith(
        definitionLinkOpensInPeek: true,
      );
      final MonacoEditorOptions onAgain = MonacoEditorOptions().copyWith(
        definitionLinkOpensInPeek: true,
      );
      expect(on, onAgain);
      expect(on.hashCode, onAgain.hashCode);
      expect(on, isNot(MonacoEditorOptions()));
      expect(on.hashCode, isNot(MonacoEditorOptions().hashCode));
    });

    test('extraOptions keeps its stablePeek-style precedence', () {
      // The key was extraOptions-only before wave174; a host that still sets
      // it through the generic map must keep winning.
      final MonacoEditorOptions viaMap = MonacoEditorOptions(
        extraOptions: <String, Object?>{'definitionLinkOpensInPeek': true},
      );
      expect(viaMap.optionValue('definitionLinkOpensInPeek'), isTrue);
      final MonacoEditorOptions typedOn =
          MonacoEditorOptions(definitionLinkOpensInPeek: true).copyWith(
            extraOptions: <String, Object?>{'definitionLinkOpensInPeek': false},
          );
      expect(typedOn.optionValue('definitionLinkOpensInPeek'), isFalse);
    });
  });
}
