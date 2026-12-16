import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';

void main() {
  test('public barrel exports editor, diff, standalone and language APIs', () {
    final Monaco monaco = Monaco();
    final MonacoModel model =
        monaco.createModel(id: 'a.dart', text: 'void main() {}', languageId: 'dart');
    expect(monaco.models.getModel('a.dart'), same(model));
    final MonacoEditorController controller =
        monaco.createEditor(model: model.document, languageId: 'dart');
    expect(controller.value, 'void main() {}');
    controller.dispose();

    const KeybindingRule rule = KeybindingRule(
      EditorKeyChord(EditorKey.keyK, ctrl: true),
      'custom.command',
    );
    expect(rule.commandId, 'custom.command');

    expect(CompletionService(), isA<CompletionService>());
    expect(HoverService(), isA<HoverService>());
    expect(SignatureHelpService(), isA<SignatureHelpService>());
    expect(DefinitionService(), isA<DefinitionService>());
    expect(ReferenceService(), isA<ReferenceService>());
    expect(DocumentFormattingService(), isA<DocumentFormattingService>());
    expect(DocumentRangeFormattingService(), isA<DocumentRangeFormattingService>());
    expect(CodeActionService(), isA<CodeActionService>());
    expect(RenameService(), isA<RenameService>());
    expect(DocumentSymbolService(), isA<DocumentSymbolService>());
    expect(WorkspaceSymbolService(), isA<WorkspaceSymbolService>());
    expect(SemanticTokensService(), isA<SemanticTokensService>());
    expect(InlayHintService(), isA<InlayHintService>());
    expect(CodeLensService(), isA<CodeLensService>());
    expect(DocumentLinkService(), isA<DocumentLinkService>());
    expect(DocumentColorService(), isA<DocumentColorService>());
    expect(InlineCompletionService(), isA<InlineCompletionService>());
    expect(DocumentFormattingService(), isA<DocumentFormattingService>());
    final EditorDecoration decoration = EditorDecoration.line(
      range: Range(1, 1, 1, 1),
      color: const Color(0x33FF0000),
    );
    expect(decoration.kind, EditorDecorationKind.line);
    expect(EditorScrollState(), isA<EditorScrollState>());
    expect(
      const FoldingRegion(startLine: 1, endLine: 2, isCollapsed: true),
      isA<FoldingRegion>(),
    );
    expect(SyntaxHighlighter, isNotNull);
    expect(EditableDiffEditor, isNotNull);
    expect(SemiDiffEditor, isNotNull);
  });
}
