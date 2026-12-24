// Upstream-derived tests for MON-F-54's comment-variable language residual
// (wave138): `$LINE_COMMENT` / `$BLOCK_COMMENT_START` / `$BLOCK_COMMENT_END`
// must resolve from the language at the selection's anchor position, not from
// one controller-wide language id.
//
// Reference: VS Code `src/vs/editor` (checkout bfbf12b35b9 = 1.148.0):
//
//   * `contrib/snippet/browser/snippetVariables.ts:245-269`
//     `CommentBasedVariableResolver`:
//       const langId = this._model.getLanguageIdAtPosition(
//           this._selection.selectionStartLineNumber,
//           this._selection.selectionStartColumn);
//       const config = this._languageConfigurationService
//           .getLanguageConfiguration(langId).comments;
//       LINE_COMMENT -> config.lineCommentToken || undefined
//       BLOCK_COMMENT_START -> config.blockCommentStartToken || undefined
//       BLOCK_COMMENT_END -> config.blockCommentEndToken || undefined
//     (`selectionStart*` is the selection anchor; the active end is `position*`).
//   * `common/model/textModel.ts:2104-2106` →
//     `common/model/tokens/tokenizationTextModelPart.ts:362-366`:
//     `getLanguageIdAtPosition(lineNumber, column)` = the language slot of the
//     token covering the position (`lineTokens.getLanguageId(findTokenIndexAtOffset(column - 1))`);
//     `ContiguousTokensStore` fills the top-level language id when the token
//     metadata has no embedded language (`tokens/contiguousTokensStore.ts:51,118`),
//     so unscoped/text tokens report the model's own language.
//   * `common/model/textModelTokens.ts:426-443` (`safeTokenize`): a tokenizer
//     failure or an over-long line falls back to `nullTokenize(languageId)`,
//     whose token carries the top-level language slot.
//
// Port mapping: the port's model token stream records the tokenizer's postfix
// (`TokenizedToken.language`, e.g. `css` for HTML `<style>` tokens and `js`
// for `<script>` tokens produced by `languages/html_tokenizer.dart`) instead of
// the encoded language id. `MonacoEditorController.getLanguageIdAtPosition`
// reads the token covering the clamped position (bound `TextModel` store when
// a view is attached, else the registry's safe line walk), maps the postfix
// back to a registered language id, and otherwise returns `languageId`. The
// resolver then reads the language-configuration service directly for that id,
// so an embedded language with no registered comments yields `undefined` (no
// fallback to the host language's tokens).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_model.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/language/snippet_session.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/null_tokenize.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_registry.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_types.dart';
import 'package:semi_design_flutter/src/monaco/languages/builtin_tokenizers.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const String _htmlDocument =
    '<div>\n'
    '<style>\n'
    '.a { color: red; }\n'
    '</style>\n'
    '<script>\n'
    'let x = 1;\n'
    '</script>';

const LanguageConfiguration _htmlComments = LanguageConfiguration(
  comments: CommentRule(
    blockComment: BlockCommentConfig(start: '<!--', end: '-->'),
  ),
);
const LanguageConfiguration _cssComments = LanguageConfiguration(
  comments: CommentRule(
    blockComment: BlockCommentConfig(start: '/*', end: '*/'),
  ),
);
const LanguageConfiguration _javascriptComments = LanguageConfiguration(
  comments: CommentRule(
    lineComment: '//',
    blockComment: BlockCommentConfig(start: '/*', end: '*/'),
  ),
);

LanguageConfigurationRegistry _commentConfigs({
  bool css = true,
  bool javascript = true,
}) {
  final LanguageConfigurationRegistry registry = LanguageConfigurationRegistry()
    ..register('html', _htmlComments);
  if (css) registry.register('css', _cssComments);
  if (javascript) registry.register('javascript', _javascriptComments);
  return registry;
}

LanguageTokenizationRegistry _builtinTokenizers() {
  return LanguageTokenizationRegistry()
    ..register('html', const HtmlTokenizer())
    ..register('css', const CssTokenizer())
    ..register('javascript', const JavaScriptTokenizer());
}

MonacoEditorController _htmlController({
  String text = _htmlDocument,
  String languageId = 'html',
  LanguageConfigurationRegistry? configs,
  LanguageTokenizationRegistry? tokenizers,
  bool bindViewModel = false,
}) {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: languageId,
    languageConfigurations: configs ?? _commentConfigs(),
  );
  addTearDown(controller.dispose);
  if (tokenizers != null) {
    controller.tokenizationRegistry = tokenizers;
    if (bindViewModel) {
      final TextModel model = TextModel.wrap(controller.model);
      final ViewModel viewModel = ViewModel(model);
      addTearDown(viewModel.dispose);
      model.tokenization.bindTokenizationRegistry(tokenizers);
      controller.attachViewModel(viewModel);
    }
  }
  return controller;
}

SnippetVariableResolver _resolverFor(
  MonacoEditorController controller,
  Selection selection,
) {
  return snippetVariableResolverForContext(
    SnippetVariableContext(
      controller: controller,
      index: 0,
      count: 1,
      template: '',
      selection: selection,
    ),
  );
}

SnippetVariableResolver _resolverAt(
  MonacoEditorController controller,
  int line,
  int column,
) {
  return _resolverFor(controller, Selection.collapsed(Position(line, column)));
}

/// A tokenizer whose `tokenizeLine` always throws: upstream `safeTokenize`
/// catches it and falls back to `nullTokenize(languageId, state)`, so the
/// position reports the model's own language.
class _ThrowingTokenizer extends TokenizationSupport {
  const _ThrowingTokenizer();

  @override
  String get languageId => 'boom';

  @override
  String get tokenPostfix => 'boom';

  @override
  TokenizerState get initialState => const NullTokenizeState();

  @override
  TokenizationLineResult tokenizeLine(String line, TokenizerState state) {
    throw StateError('boom');
  }
}

void main() {
  group('getLanguageIdAtPosition (ITextModel.getLanguageIdAtPosition)', () {
    test('embedded HTML tokens report the embedded language; host tokens and '
        'unscoped tokens report controller.languageId', () {
      final LanguageTokenizationRegistry tokens = _builtinTokenizers();
      final MonacoEditorController controller = _htmlController(
        tokenizers: tokens,
      );

      // Host markup tokens are tokenized with the `html` postfix.
      expect(controller.getLanguageIdAtPosition(1, 2), 'html');
      expect(controller.getLanguageIdAtPosition(2, 2), 'html');
      expect(controller.getLanguageIdAtPosition(4, 2), 'html');
      // `<style>` content: the CSS tokenizer's `css` postfix -> language `css`.
      expect(controller.getLanguageIdAtPosition(3, 2), 'css'); // `.a`
      expect(controller.getLanguageIdAtPosition(3, 6), 'css'); // `color`
      // Between CSS tokens the HTML tokenizer emits an unscoped `text` token;
      // upstream's metadata has no embedded language slot there, so the
      // top-level (controller) language is reported.
      expect(controller.getLanguageIdAtPosition(3, 3), 'html');
      // `<script>` content: postfix `js` maps back to the registered
      // `javascript` language id (not the postfix as an id).
      expect(controller.getLanguageIdAtPosition(6, 2), 'javascript'); // `let`
      expect(controller.getLanguageIdAtPosition(6, 9), 'javascript'); // `1`
      // The line-end column (line length + 1, offset == line length) resolves
      // to the last token, like `LineTokens.findIndexInTokensArray`: the last
      // token of `let x = 1;` is the JS delimiter.
      expect(controller.getLanguageIdAtPosition(6, 11), 'javascript');
      // Out-of-range coordinates are clamped to the model.
      expect(controller.getLanguageIdAtPosition(0, 0), 'html');
      expect(controller.getLanguageIdAtPosition(99, 99), 'html');
    });

    test('bound TextModel token store and the headless registry walk give the '
        'same language at position', () {
      final LanguageTokenizationRegistry tokens = _builtinTokenizers();
      final MonacoEditorController headless = _htmlController(
        tokenizers: _builtinTokenizers(),
      );
      final MonacoEditorController bound = _htmlController(
        tokenizers: tokens,
        bindViewModel: true,
      );
      for (final (int line, int column) in <(int, int)>[
        (1, 2),
        (3, 2),
        (3, 3),
        (3, 6),
        (6, 2),
        (6, 9),
      ]) {
        expect(
          bound.getLanguageIdAtPosition(line, column),
          headless.getLanguageIdAtPosition(line, column),
          reason: 'position $line:$column',
        );
      }
      expect(bound.getLanguageIdAtPosition(3, 6), 'css');
      expect(bound.getLanguageIdAtPosition(6, 2), 'javascript');
    });

    test('without a tokenization registry, or for an unregistered language, '
        'the controller language is returned', () {
      final MonacoEditorController noRegistry = _htmlController();
      expect(noRegistry.getLanguageIdAtPosition(3, 6), 'html');

      final MonacoEditorController unregistered = _htmlController(
        tokenizers: _builtinTokenizers(),
        languageId: 'mylang',
        configs: LanguageConfigurationRegistry()
          ..register(
            'mylang',
            const LanguageConfiguration(
              comments: CommentRule(lineComment: '##'),
            ),
          ),
      );
      expect(unregistered.getLanguageIdAtPosition(3, 6), 'mylang');
    });

    test('a throwing tokenizer falls back to the model language '
        '(safeTokenize nullTokenize fallback)', () {
      final LanguageTokenizationRegistry tokens = LanguageTokenizationRegistry()
        ..register('boom', const _ThrowingTokenizer());
      final MonacoEditorController controller = _htmlController(
        text: 'anything',
        languageId: 'boom',
        tokenizers: tokens,
        configs: LanguageConfigurationRegistry()
          ..register(
            'boom',
            const LanguageConfiguration(
              comments: CommentRule(lineComment: '##'),
            ),
          ),
      );
      expect(controller.getLanguageIdAtPosition(1, 2), 'boom');
      expect(_resolverAt(controller, 1, 2).resolve('LINE_COMMENT'), '##');
    });
  });

  group('CommentBasedVariableResolver language at position', () {
    test('HTML host tokens use the HTML comment rule', () {
      final MonacoEditorController controller = _htmlController(
        tokenizers: _builtinTokenizers(),
      );
      final SnippetVariableResolver resolver = _resolverAt(controller, 1, 2);
      // HTML has no line comment; block comment is `<!--` / `-->`.
      expect(resolver.resolve('LINE_COMMENT'), isNull);
      expect(resolver.resolve('BLOCK_COMMENT_START'), '<!--');
      expect(resolver.resolve('BLOCK_COMMENT_END'), '-->');
    });

    test('CSS tokens inside <style> use the CSS comment rule, not HTML', () {
      final MonacoEditorController controller = _htmlController(
        tokenizers: _builtinTokenizers(),
      );
      // `.a` at 3:2 and `color` at 3:6 are CSS tokens; controller.languageId
      // is still `html`.
      for (final int column in <int>[2, 6]) {
        final SnippetVariableResolver resolver = _resolverAt(
          controller,
          3,
          column,
        );
        // CSS has no line comment registered; HTML's `<!--` must not leak in.
        expect(resolver.resolve('LINE_COMMENT'), isNull);
        expect(resolver.resolve('BLOCK_COMMENT_START'), '/*');
        expect(resolver.resolve('BLOCK_COMMENT_END'), '*/');
      }
    });

    test('JavaScript tokens inside <script> use the JavaScript comment rule, '
        'including LINE_COMMENT', () {
      final MonacoEditorController controller = _htmlController(
        tokenizers: _builtinTokenizers(),
      );
      final SnippetVariableResolver resolver = _resolverAt(controller, 6, 2);
      expect(resolver.resolve('LINE_COMMENT'), '//');
      expect(resolver.resolve('BLOCK_COMMENT_START'), '/*');
      expect(resolver.resolve('BLOCK_COMMENT_END'), '*/');
    });

    test('insertSnippet resolves comment tokens per position through the real '
        'insertion path', () {
      final MonacoEditorController controller = _htmlController(
        tokenizers: _builtinTokenizers(),
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(3, 6)),
      ]);
      controller.insertSnippet(
        r'[$LINE_COMMENT|$BLOCK_COMMENT_START|$BLOCK_COMMENT_END]',
      );
      // In the CSS `<style>` block at `color`: unresolved LINE_COMMENT, CSS
      // block comment tokens, inserted before `color`.
      expect(
        controller.value,
        '<div>\n<style>\n.a { [|/*|*/]color: red; }\n</style>\n'
        '<script>\nlet x = 1;\n</script>',
      );

      final MonacoEditorController script = _htmlController(
        tokenizers: _builtinTokenizers(),
      );
      script.setSelections(<Selection>[
        Selection.collapsed(const Position(6, 1)),
      ]);
      script.insertSnippet(
        r'$LINE_COMMENT|$BLOCK_COMMENT_START|$BLOCK_COMMENT_END ',
      );
      expect(
        script.value,
        '<div>\n<style>\n.a { color: red; }\n</style>\n'
        '<script>\n//|/*|*/ let x = 1;\n</script>',
      );
    });

    test(
      'fresh multi-cursor insertSnippet resolves comment tokens per selection '
      'anchor',
      () {
        // Upstream `createEditsAndSnippetsFromSelections` builds one
        // `CommentBasedVariableResolver(model, selection, ...)` per selection
        // (`snippetSession.ts:571`): the language at each selection's
        // anchor decides the tokens. The primary cursor is in HTML markup at
        // (1,2); the secondary cursor is at CSS `color` in `<style>` (3,6).
        final MonacoEditorController controller = _htmlController(
          tokenizers: _builtinTokenizers(),
        );
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 2)),
          Selection.collapsed(const Position(3, 6)),
        ]);
        controller.insertSnippet(
          r'$BLOCK_COMMENT_START|$BLOCK_COMMENT_END/$CURSOR_NUMBER',
        );
        expect(
          controller.value,
          '<<!--|-->/1div>\n<style>\n.a { /*|*//2color: red; }\n</style>\n'
          '<script>\nlet x = 1;\n</script>',
        );
      },
    );

    test('the lookup uses the selection anchor (selectionStart*), not the '
        'normalized range start or active end', () {
      final MonacoEditorController controller = _htmlController(
        tokenizers: _builtinTokenizers(),
      );
      // Anchor (3,6) is a CSS token; active end (1,2) is HTML markup. The
      // normalized range start is (1,2) (HTML); upstream selects by anchor.
      final Selection reversed = Selection(3, 6, 1, 2);
      final SnippetVariableResolver resolver = _resolverFor(
        controller,
        reversed,
      );
      expect(resolver.resolve('BLOCK_COMMENT_START'), '/*');
      expect(resolver.resolve('BLOCK_COMMENT_END'), '*/');
      expect(resolver.resolve('LINE_COMMENT'), isNull);
      // Sanity: the same resolver's position-based TM_* variables use the
      // active end, showing the reversed selection is live.
      expect(resolver.resolve('TM_LINE_NUMBER'), '1');
    });

    test('an embedded language without a registered comment configuration '
        'leaves the variables unresolved (no host-language fallback)', () {
      final LanguageConfigurationRegistry configs = _commentConfigs(
        css: false,
        javascript: false,
      );
      final MonacoEditorController controller = _htmlController(
        tokenizers: _builtinTokenizers(),
        configs: configs,
      );
      expect(controller.getLanguageIdAtPosition(3, 6), 'css');
      final SnippetVariableResolver resolver = _resolverAt(controller, 3, 6);
      expect(resolver.resolve('LINE_COMMENT'), isNull);
      expect(resolver.resolve('BLOCK_COMMENT_START'), isNull);
      expect(resolver.resolve('BLOCK_COMMENT_END'), isNull);

      // A configuration registered after the resolver was built reaches the
      // embedded position: the resolver reads the service per resolve, like
      // upstream's `getLanguageConfiguration(langId)`.
      configs.register('css', _cssComments);
      expect(resolver.resolve('BLOCK_COMMENT_START'), '/*');
      expect(resolver.resolve('BLOCK_COMMENT_END'), '*/');
    });

    test('an HTML position still uses HTML when the embedded language has no '
        'configuration', () {
      final MonacoEditorController controller = _htmlController(
        tokenizers: _builtinTokenizers(),
        configs: _commentConfigs(css: false, javascript: false),
      );
      final SnippetVariableResolver resolver = _resolverAt(controller, 1, 2);
      expect(resolver.resolve('BLOCK_COMMENT_START'), '<!--');
      expect(resolver.resolve('BLOCK_COMMENT_END'), '-->');
    });

    test(
      'fallback: no tokenization registry keeps the single-language lookup',
      () {
        final MonacoEditorController controller = _htmlController();
        final SnippetVariableResolver resolver = _resolverAt(controller, 3, 6);
        // Without tokens the position cannot name CSS, so the controller's HTML
        // configuration applies (pre-wave138 behaviour).
        expect(resolver.resolve('LINE_COMMENT'), isNull);
        expect(resolver.resolve('BLOCK_COMMENT_START'), '<!--');
        expect(resolver.resolve('BLOCK_COMMENT_END'), '-->');
      },
    );
  });
}
