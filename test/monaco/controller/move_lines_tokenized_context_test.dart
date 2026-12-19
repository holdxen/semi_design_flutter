// Upstream `MoveLinesCommand` evaluates `getEnterAction` against
// `IndentationContextProcessor` output (`enterAction.ts:24-33`):
// string/comment/regex regions have the language's brackets stripped
// (`indentationLineProcessor.ts:202-227`) before `onEnter` matching. Without
// that, an onEnter rule whose `previousLineText` contains a bracket would
// misfire on commented/quoted code. This test drives the port's wiring
// (`MoveLinesIndentSupport.lineTokens` ← the controller's tokenization
// registry) with a `//`-comment tokenizer.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_registry.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

/// Marks `//` comments (and everything after them) as comment tokens.
class _CommentTokenizerState extends TokenizerState {
  const _CommentTokenizerState();
  @override
  TokenizerState clone() => this;
  @override
  bool equals(TokenizerState other) => other is _CommentTokenizerState;
}

class _CommentTokenizer
    extends StatefulTokenizationSupport<_CommentTokenizerState> {
  const _CommentTokenizer();

  @override
  String get languageId => 'wl-move';

  @override
  String get tokenPostfix => 'c';

  @override
  _CommentTokenizerState get initialState => const _CommentTokenizerState();

  @override
  TokenizationLineResult tokenizeLineWithState(
    String line,
    _CommentTokenizerState state,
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

MonacoEditorController _controller(
  String text, {
  MonacoAutoIndent autoIndent = MonacoAutoIndent.full,
}) {
  final LanguageConfigurationRegistry configurations = LanguageConfigurationRegistry();
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: 'wl-move',
    options: MonacoEditorOptions(autoIndent: autoIndent),
    languageConfigurations: configurations,
  );
  addTearDown(controller.dispose);
  configurations.register(
    'wl-move',
    const LanguageConfiguration(
      brackets: <CharacterPair>[CharacterPair('(', ')')],
      onEnterRules: <OnEnterRule>[
        // Indents the moved line when the previous line ends with `foo(`;
        // the `(` must be *outside* comments/strings for the rule to fire
        // (upstream strips it from those regions).
        OnEnterRule(
          afterPattern: '',
          beforePattern: '',
          previousLineText: r'foo\(',
          action: OnEnterAction.indent,
        ),
      ],
    ),
  );
  controller.tokenizationRegistry = LanguageTokenizationRegistry()
    ..register('wl-move', const _CommentTokenizer());
  return controller;
}

void main() {
  test('moving a line up ignores brackets inside comments', () {
    final MonacoEditorController controller = _controller('// foo(\nbar');
    controller.setSelections(<Selection>[Selection(2, 1, 2, 4)]);
    controller.executeCommand('editor.action.moveLinesUpAction');
    // The previous line's `(` is comment content, so the enter rule does not
    // match: `bar` keeps its own indentation and merely swaps places.
    expect(controller.value.split('\n'), <String>['bar', '// foo(']);
  });

  test('the same rule fires when the bracket is real code', () {
    final MonacoEditorController controller = _controller('foo(\n\tbar');
    controller.setSelections(<Selection>[Selection(2, 1, 2, 5)]);
    controller.executeCommand('editor.action.moveLinesUpAction');
    // `foo(` is outside any comment, so the enter rule indents the moved line
    // (`enterPrefix` is the pure-whitespace `\t`, which every trimmed moving
    // line "contains").
    // The moving line already carries one tab, and the enter rule's prefix is
    // exactly that tab, so the delta is zero — the line keeps its indentation
    // and moves up (contrast with the commented case, where the rule never
    // fires at all).
    expect(controller.value.split('\n'), <String>['\tbar', 'foo(']);
  });

  test('autoIndent off does not evaluate enter rules at all', () {
    final MonacoEditorController controller = _controller(
      '// foo(\nbar',
      autoIndent: MonacoAutoIndent.none,
    );
    controller.setSelections(<Selection>[Selection(2, 1, 2, 4)]);
    controller.executeCommand('editor.action.moveLinesUpAction');
    // `MoveLinesIndentSupport.enabled` requires autoIndent full; without it
    // the enter rules are not evaluated at all (`none` is upstream's
    // `EditorAutoIndentStrategy.None`).
    expect(controller.value.split('\n'), <String>['bar', '// foo(']);
  });
}
