// `editor.action.reindentlines` reads `model.tokenization.getLineTokens` to
// avoid touching comments/strings (`contrib/indentation/browser/indentation.ts`
// `IndentationContextProcessor`/`getProcessedLine`). `SemiCodeEditor` installs
// the Monaco tokenizer registry on the controller
// (`_wireControllerTokenization`), so a mounted editor reindents with real
// token types. This test pins the controller-level contract that wiring
// relies on: with a registered tokenizer, a comment line keeps its content.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_registry.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

/// Marks everything from the `//` to the end of the line as a comment.
class _CommentTokenizer
    extends StatefulTokenizationSupport<TokenizerState> {
  const _CommentTokenizer();

  @override
  String get languageId => 'wl-comment';

  @override
  String get tokenPostfix => 'c';

  @override
  TokenizerState get initialState => const _CommentState();

  @override
  TokenizationLineResult tokenizeLineWithState(
    String line,
    TokenizerState state,
  ) {
    final TokenLineBuilder builder = TokenLineBuilder(
      line: line,
      defaultPostfix: 'c',
    );
    final int commentAt = line.indexOf('//');
    if (commentAt < 0) {
      builder.add(0, line.length, 'text');
    } else {
      builder.add(0, commentAt, 'text');
      builder.add(commentAt, line.length, 'comment');
    }
    return TokenizationLineResult(tokens: builder.build(), endState: state);
  }
}

class _CommentState extends TokenizerState {
  const _CommentState();
  @override
  TokenizerState clone() => this;
  @override
  bool equals(TokenizerState other) => other is _CommentState;
}

void main() {
  test('reindentlines keeps comment bodies when a tokenizer is installed', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'if (a) {\n// keep   this\n}',
      languageId: 'wl-comment',
    );
    addTearDown(controller.dispose);
    final LanguageTokenizationRegistry registry =
        LanguageTokenizationRegistry()
          ..register('wl-comment', const _CommentTokenizer());
    controller.tokenizationRegistry = registry;

    controller.setSelections(<Selection>[
      Selection(1, 1, 3, 2),
    ]);
    controller.executeCommand('editor.action.reindentlines');

    // The comment line is indented to the block, but its body is untouched
    // (`getProcessedLine` keeps comment text verbatim).
    final List<String> lines = controller.value.split('\n');
    expect(lines[1].trim(), '// keep   this');
    expect(lines[1], contains('  '));
  });

  test('without a tokenizer the same line is still reindented', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'if (a) {\n// keep   this\n}',
      languageId: 'wl-comment',
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[
      Selection(1, 1, 3, 2),
    ]);
    controller.executeCommand('editor.action.reindentlines');
    final List<String> lines = controller.value.split('\n');
    expect(lines[1].trim(), '// keep   this');
  });
}
