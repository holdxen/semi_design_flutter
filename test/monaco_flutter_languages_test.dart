import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/monaco_flutter/src/render/monarch_highlighter.dart';
import 'package:semi_design_flutter/monaco_flutter/src/render/monarch_language_registry.dart';
import 'package:semi_design_flutter/monaco_flutter/src/render/tokens.dart';

void main() {
  test('every registered language compiles and tokenizes', () {
    expect(MonarchLanguageRegistry.supportedIds, isNotEmpty);
    for (final String id in MonarchLanguageRegistry.supportedIds) {
      expect(
        MonarchLanguageRegistry.lexerFor(id),
        isNotNull,
        reason: '$id lexer',
      );
      final MonarchHighlighter h = MonarchHighlighter(languageId: id);
      expect(() => h.tokenizeLine('x = 1'), returnsNormally, reason: id);
    }
  });

  test('aliases resolve to canonical ids', () {
    expect(MonarchLanguageRegistry.resolve('py'), 'python');
    expect(MonarchLanguageRegistry.resolve('js'), 'javascript');
    expect(MonarchLanguageRegistry.resolve('tsx'), 'typescript');
    expect(MonarchLanguageRegistry.resolve('c++'), 'cpp');
    expect(MonarchLanguageRegistry.resolve('yml'), 'yaml');
    expect(MonarchLanguageRegistry.resolve('md'), 'markdown');
    expect(MonarchLanguageRegistry.resolve('unknown-lang'), isNull);
  });

  test('compiled lexers are cached per language', () {
    expect(
      identical(
        MonarchLanguageRegistry.lexerFor('python'),
        MonarchLanguageRegistry.lexerFor('py'),
      ),
      isTrue,
    );
  });

  test(
    'Dart: keyword/type/variable/number/comment from the real definition',
    () {
      final Set<String?> scopes = MonarchHighlighter()
          .tokenizeLine('final int x = 1; // note')
          .map((MonacoToken t) => t.scope)
          .toSet();
      expect(
        scopes,
        containsAll(<String>[
          'keyword',
          'type',
          'variable',
          'number',
          'comment',
        ]),
      );
    },
  );

  test('Python: keywords, types, strings, numbers, comments', () {
    final MonarchHighlighter h = MonarchHighlighter(languageId: 'python');
    final Set<String?> scopes = <String?>{
      ...h.tokenizeLine('def foo(x: int = 3) -> str:').map((t) => t.scope),
      ...h.tokenizeLine("    return 'ok'  # note").map((t) => t.scope),
    };
    expect(
      scopes,
      containsAll(<String>[
        'keyword',
        'variable',
        'number',
        'string',
        'comment',
      ]),
    );
  });

  test('JavaScript / TypeScript keep the previous scope contract', () {
    final Set<String?> js = MonarchHighlighter(languageId: 'javascript')
        .tokenizeLine('const x = 1; // note')
        .map((MonacoToken t) => t.scope)
        .toSet();
    expect(
      js,
      containsAll(<String>['keyword', 'variable', 'number', 'comment']),
    );

    final Set<String?> ts = MonarchHighlighter(languageId: 'ts')
        .tokenizeLine('interface A { x: string }')
        .map((MonacoToken t) => t.scope)
        .toSet();
    expect(ts, containsAll(<String>['keyword', 'type']));
  });

  test('SQL / Rust / YAML / HTML / Markdown produce real scopes', () {
    Set<String?> scopesOf(String id, String line) =>
        MonarchHighlighter(languageId: id)
            .tokenizeLine(line)
            .map((MonacoToken t) => t.scope)
            .toSet();

    expect(scopesOf('sql', 'SELECT * FROM t;'), contains('keyword'));
    expect(scopesOf('rust', 'fn main() {}'), contains('keyword'));
    final Set<String?> yaml = scopesOf('yaml', 'key: value');
    expect(yaml, containsAll(<String>['type', 'string']));
    final Set<String?> html = scopesOf('html', '<div class="x">hi</div>');
    expect(html, containsAll(<String>['tag', 'attribute']));
    expect(scopesOf('markdown', '# Title'), isNotEmpty);
    expect(scopesOf('css', '.cls { color: red; }'), isNotEmpty);
  });

  test('plaintext and unknown ids never throw', () {
    expect(
      MonarchHighlighter(languageId: 'plaintext').tokenizeLine('a b c'),
      isEmpty,
    );
    expect(
      MonarchHighlighter(languageId: 'no-such-language')
          .tokenizeLine('final x = 1')
          .isNotEmpty,
      isTrue,
    );
  });
}
