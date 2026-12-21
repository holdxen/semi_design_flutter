// Upstream-derived tests for the snippet parser.
//
// Every expectation in this file comes from VS Code's snippet tests or source
// (`src/vs/editor/contrib/snippet/browser/snippetParser.ts` +
// `test/browser/snippetParser.test.ts`, checkout `bfbf12b35b9`, 1.148.0). The
// string pairs below were extracted from the upstream assertions
// (`assertText` / `assertTextAndMarker` / `assertEscaped` /
// `assertTextsnippetString`) after decoding their JS string literals, so they
// test upstream behavior rather than the current Dart implementation.
//
// Optimization: not every upstream test is ported; the gaps are listed in the
// implementation header (`lib/src/monaco/language/snippet.dart`).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/snippet.dart';

void main() {
  test('escape matches upstream SnippetParser.escape', () {
    // upstream: "Parser, escaped"
    const List<(String, String)> cases = <(String, String)>[
      (r'foo$0', r'foo\$0'),
      (r'foo\$0', r'foo\\\$0'),
      (r'f$1oo$0', r'f\$1oo\$0'),
      (r'${1:foo}$0', r'\${1:foo\}\$0'),
      (r'$', r'\$'),
    ];
    for (final (String input, String expected) in cases) {
      expect(
        SnippetParser.escape(input),
        expected,
        reason: 'SnippetParser.escape(${_show(input)})',
      );
    }
  });

  test('expanded text matches upstream asInsertText', () {
    // upstream: "Parser, text", "Parser, TM text", "Parser, placeholder",
    // "Parser, literal code", "Parser, variables/tabstop",
    // "Parser, variables/placeholder with defaults", "Parser, variable
    // transforms", "Parser, placeholder transforms", "Parser, placeholder with
    // choice", "Repeated snippet placeholder should always inherit, #31040",
    // "Snippets: make parser ignore `${0|choice|}`", "Snippet choices are
    // incorrectly escaped/applied #180132", "snippets variable not resolved in
    // JSON proposal #52931".
    const List<(String, String)> cases = <(String, String)>[
      (r'$', r'$'),
      (r'\\$', r'\$'),
      (r'{', r'{'),
      (r'\}', r'}'),
      (r'\abc', r'\abc'),
      (r'foo${f:\}}bar', r'foo}bar'),
      (r'\{', r'\{'),
      (r'I need \\\$', r'I need \$'),
      ('\\', '\\'),
      (r'\{{', r'\{{'),
      (r'{{', r'{{'),
      (r'{{dd', r'{{dd'),
      (r'}}', r'}}'),
      (r'ff}}', r'ff}}'),
      (r'farboo', r'farboo'),
      (r'far{{}}boo', r'far{{}}boo'),
      (r'far{{123}}boo', r'far{{123}}boo'),
      (r'far\{{123}}boo', r'far\{{123}}boo'),
      (r'far{{id:bern}}boo', r'far{{id:bern}}boo'),
      (r'far{{id:bern {{basel}}}}boo', r'far{{id:bern {{basel}}}}boo'),
      (r'far{{id:bern {{id:basel}}}}boo', r'far{{id:bern {{id:basel}}}}boo'),
      (r'far{{id:bern {{id2:basel}}}}boo', r'far{{id:bern {{id2:basel}}}}boo'),
      (r'${1|one,two,three|}', r'one'),
      (r'\${1|one,two,three|}', r'${1|one,two,three|}'),
      (r'${1\|one,two,three|}', r'${1\|one,two,three|}'),
      (r'${1||}', r'${1||}'),
      (r'${1:foo}-abc-$1', r'foo-abc-foo'),
      (r'${1:foo}-abc-${1}', r'foo-abc-foo'),
      (r'${1:foo}-abc-${1:bar}', r'foo-abc-foo'),
      (r'${1}-abc-${1:foo}', r'foo-abc-foo'),
      (r'foo${1:bar}}', r'foobar}'),
      (r'foo${1:bar}${2:foo}}', r'foobarfoo}'),
      (r'foo${1:bar\}${2:foo}}', r'foobar}foo'),
      (r'farboo', r'farboo'),
      (r'far{{}}boo', r'far{{}}boo'),
      (r'far{{123}}boo', r'far{{123}}boo'),
      (r'far\{{123}}boo', r'far\{{123}}boo'),
      (r'far`123`boo', r'far`123`boo'),
      (r'far\`123\`boo', r'far\`123\`boo'),
      (r'$far-boo', r'-boo'),
      (r'\$far-boo', r'$far-boo'),
      (r'far$farboo', r'far'),
      (r'far${farboo}', r'far'),
      (r'$123', ''),
      (r'$farboo', ''),
      (r'$far12boo', ''),
      (r'000_${far}_000', r'000__000'),
      (r'FFF_${TM_SELECTED_TEXT}_FFF$0', r'FFF__FFF'),
      (r'${name:value}', r'value'),
      (r'${1:value}', r'value'),
      (r'${1:bar${2:foo}bar}', r'barfoobar'),
      (r'${name:value', r'${name:value'),
      (r'${1:bar${2:foobar}', r'${1:barfoobar'),
      (r'${foo///}', ''),
      (r'${foo/regex/format/gmi}', ''),
      (r'${foo/([A-Z][a-z])/format/}', ''),
      (r'${foo/([A-Z][a-z])/format/GMI}', r'${foo/([A-Z][a-z])/format/GMI}'),
      (r'${foo/([A-Z][a-z])/format/funky}', r'${foo/([A-Z][a-z])/format/funky}'),
      (r'${foo/([A-Z][a-z]/format/}', r'${foo/([A-Z][a-z]/format/}'),
      (r'${foo/m\/atch/$1/i}', ''),
      (r'${foo///', r'${foo///'),
      (r'${foo/regex/format/options', r'${foo/regex/format/options'),
      (r'${1///}', ''),
      (r'${1/regex/format/gmi}', ''),
      (r'${1/([A-Z][a-z])/format/}', ''),
      (r'${1/m\/atch/$1/i}', ''),
      (r'${1///', r'${1///'),
      (r'${1/regex/format/options', r'${1/regex/format/options'),
      (r'${1|one,two,three|}', r'one'),
      (r'${1|one|}', r'one'),
      (r'${1|one1,two2|}', r'one1'),
      (r'${1|one1\,two2|}', r'one1,two2'),
      (r'${1|one1\|two2|}', r'one1|two2'),
      (r'${1|one1\atwo2|}', r'one1\atwo2'),
      (r'${1|one,two,three,|}', r'${1|one,two,three,|}'),
      (r'${1|one,', r'${1|one,'),
      (r'console.log(${1|not\, not, five, 5, 1   23|});', r'console.log(not, not);'),
      (r'${1:}', ''),
      (r'${0|foo,bar|}', r'${0|foo,bar|}'),
      (r'${1|foo,bar|}', r'foo'),
      (r'FOO${1:/bin/bash}', r'FOO/bin/bash'),
      (r'${1|aaa$aaa|}bbb\$bbb', r'aaa$aaabbb$bbb'),
    ];
    for (final (String source, String expected) in cases) {
      expect(
        SnippetParser.asInsertText(source),
        expected,
        reason: 'SnippetParser.asInsertText(${_show(source)})',
      );
    }
  });

  test('toTextmateString reserializes like upstream', () {
    // upstream: "Marker, toTextmateString()"
    const List<(String, String)> cases = <(String, String)>[
      (r'$1', r'$1'),
      (r'\$1', r'\$1'),
      (r'console.log(${1|not\, not, five, 5, 1   23|});', r'console.log(${1|not\, not, five, 5, 1   23|});'),
      (r'console.log(${1|not\, not, \| five, 5, 1   23|});', r'console.log(${1|not\, not, \| five, 5, 1   23|});'),
      (r'${1|cho\,ices,wi\|th,esc\\aping,chall\\\,enges|}', r'${1|cho\,ices,wi\|th,esc\\aping,chall\\\,enges|}'),
      (r'this is text', r'this is text'),
      (r'this ${1:is ${2:nested with $var}}', r'this ${1:is ${2:nested with ${var}}}'),
      (r'this ${1:is ${2:nested with $var}}}', r'this ${1:is ${2:nested with ${var}}}\}'),
    ];
    for (final (String source, String expected) in cases) {
      expect(
        SnippetParser.parse(source).toTextmateString(),
        expected,
        reason: 'toTextmateString(${_show(source)})',
      );
    }
  });


  test('tab stops carry the placeholder text range and default', () {
    // Derived from upstream "TextmateSnippet#offset" (`te$1xt`) and
    // "Parser, real world" (`console.warn(${1: $TM_SELECTED_TEXT })`).
    final Snippet snippet = SnippetParser.parse(r'te$1xt');
    expect(snippet.text, 'text');
    expect(_ranges(snippet), <(int, int, int)>[(1, 2, 2)]);

    final Snippet realWorld = SnippetParser.parse(
      r'console.warn(${1: $TM_SELECTED_TEXT })',
    );
    expect(realWorld.text, 'console.warn(  )');
    expect(_ranges(realWorld), <(int, int, int)>[(1, 13, 15)]);
  });

  test('nested placeholders keep recursive stops', () {
    // upstream "Parser, variables/placeholder with defaults"
    // (`${1:bar${2:foo}bar}`) and "parser, parent node"
    // (`This ${1:is ${2:nested}}$0`).
    final Snippet snippet = SnippetParser.parse(r'${1:a ${2:b} c}');
    expect(snippet.text, 'a b c');
    expect(snippet.stopAt(1)!.start, 0);
    expect(snippet.stopAt(1)!.end, 5);
    expect(snippet.stopAt(2)!.start, 2);
    expect(snippet.stopAt(2)!.end, 3);
  });

  test('mirrors use the first nonempty default, even before it appears', () {
    // upstream "Repeated snippet placeholder should always inherit, #31040"
    // (text) plus the placeholder ranges from "TextmateSnippet#placeholder".
    final Snippet snippet = SnippetParser.parse(r'$1 ${1:prog} ${1:other} ${1}');
    expect(snippet.text, 'prog prog prog prog');
    expect(_ranges(snippet), <(int, int, int)>[
      (1, 0, 4),
      (1, 5, 9),
      (1, 10, 14),
      (1, 15, 19),
    ]);
  });

  test('mirroring a nested placeholder repeats all its ranges', () {
    // upstream "Mirroring sequence of nested placeholders not selected properly
    // on backjumping #58736" (`${3:nest1 ${1:nest2 ${2:nest3}}} $3`).
    final Snippet snippet = SnippetParser.parse(
      r'${3:nest1 ${1:nest2 ${2:nest3}}} $3',
    );
    expect(snippet.text, 'nest1 nest2 nest3 nest1 nest2 nest3');
    expect(_ranges(snippet), <(int, int, int)>[
      (3, 0, 17),
      (1, 6, 17),
      (2, 12, 17),
      (3, 18, 35),
      (1, 24, 35),
      (2, 30, 35),
    ]);
  });

  test('cyclic placeholder references expand like upstream #152553', () {
    // upstream "Snippet placeholder empty right after expansion #152553"
    expect(
      SnippetParser.parse(r'${1:prog}: ${2:$1.cc} - $2').text,
      'prog: prog.cc - prog.cc',
    );
    expect(
      SnippetParser.parse(r'${1:prog}: ${3:${2:$1.cc}.33} - $2 $3').text,
      'prog: prog.cc.33 - prog.cc prog.cc.33',
    );
    expect(
      SnippetParser.parse(r'${1:$2.one} <> ${2:$1.two}').text,
      '.two.one.two.one <> .one.two.one.two',
    );
  });

  test('choices insert the first option and keep every option', () {
    // upstream "Parser, choise marker" + "Snippet choices: unable to escape
    // comma and pipe, #31521".
    final Snippet snippet = SnippetParser.parse(r'${1|one,two,three|}');
    expect(snippet.text, 'one');
    final SnippetTabStop stop = snippet.tabStops.single;
    expect(stop.index, 1);
    expect(stop.start, 0);
    expect(stop.end, 3);
    expect(stop.choices, <String>['one', 'two', 'three']);

    final Snippet long = SnippetParser.parse(
      r'console.log(${1|not\, not, five, 5, 1   23|});',
    );
    expect(long.text, r'console.log(not, not);');
    expect(_ranges(long), <(int, int, int)>[(1, 12, 20)]);
    // Choice elements keep their literal text, including the spaces after the
    // separating commas (upstream `_parseChoiceElement` appends raw scanner
    // text).
    expect(long.tabStops.single.choices, <String>[
      'not, not',
      ' five',
      ' 5',
      ' 1   23',
    ]);

    // upstream "Snippet choices are incorrectly escaped/applied #180132"
    final Snippet escaped = SnippetParser.parse(r'${1|aaa$aaa|}bbb\$bbb');
    expect(escaped.text, r'aaa$aaabbb$bbb');
    expect(_ranges(escaped), <(int, int, int)>[(1, 0, 7)]);
    expect(escaped.tabStops.single.choices, <String>[r'aaa$aaa']);
  });

  test('a mirrored choice keeps the options on every occurrence', () {
    // Derived from upstream `parseFragment`: the first occurrence with children
    // defines the default and later occurrences are filled with a clone of it
    // (including its `Choice` marker).
    final Snippet snippet = SnippetParser.parse(r'$1 ${1|one,two|}');
    expect(snippet.text, 'one one');
    expect(_ranges(snippet), <(int, int, int)>[(1, 0, 3), (1, 4, 7)]);
    for (final SnippetTabStop stop in snippet.tabStops) {
      expect(stop.choices, <String>['one', 'two']);
    }
  });

  test('placeholder transforms are parsed and left for the session', () {
    // upstream "Parser, placeholder transforms" (marker kinds) and
    // "Parser, transform example".
    final Snippet snippet = SnippetParser.parse(r'${1/foo/bar/}$0');
    expect(snippet.text, '');
    expect(_ranges(snippet), <(int, int, int)>[(1, 0, 0), (0, 0, 0)]);
    final SnippetTransform transform = snippet.stopAt(1)!.transform!;
    expect(transform.resolve('foo'), 'bar');
    expect(transform.resolve('nope'), 'nope');
    expect(transform.toTextmateString(), '/foo/bar/');

    final Snippet example = SnippetParser.parse(
      r'${1:name} : ${2:type}${3/\s:=(.*)/${1:+ :=}${1}/};' '\n' r'$0',
    );
    expect(example.text, 'name : type;\n');
    final SnippetTabStop third = example.tabStops.firstWhere(
      (SnippetTabStop stop) => stop.index == 3,
    );
    expect(third.start, 11);
    expect(third.end, 11);
    expect(third.transform, isNotNull);
    // The format string turns a matched `(.*)` group into ` :=value`; an
    // unmatched value is returned unchanged (no else branch).
    expect(third.transform!.resolve(' :=1'), ' :=1');
    expect(third.transform!.resolve(r" := '1'"), r" := '1'");
    expect(third.transform!.resolve('nope'), 'nope');
  });

  test('transform regexp flags follow JS replace semantics', () {
    // upstream `Transform.resolve` uses `String.replace(regexp, fn)`: without
    // `g` only the first match is replaced.
    final Snippet single = SnippetParser.parse(r'${1/(.)/x/}');
    expect(single.stopAt(1)!.transform!.resolve('ab'), 'xb');
    final Snippet global = SnippetParser.parse(r'${1/(.)/x/g}');
    expect(global.stopAt(1)!.transform!.resolve('ab'), 'xx');
    final Snippet upcase = SnippetParser.parse(r'${1/(.*)/${1:/upcase}/}');
    expect(upcase.stopAt(1)!.transform!.resolve('abc'), 'ABC');
    final Snippet groups = SnippetParser.parse(r'${1/(a)(b)/${2}${1}/}');
    expect(groups.stopAt(1)!.transform!.resolve('ab'), 'ba');
  });

  test('transform serialization keeps upstream flags order', () {
    // upstream `Transform.toTextmateString` only writes `i` and `g`.
    expect(
      SnippetParser.parse(r'${1/regex/format/gmi}').toTextmateString(),
      r'${1/regex/format/ig}',
    );
    expect(
      SnippetParser.parse(r'${1/(.*)/${1:/upcase}/i}').toTextmateString(),
      r'${1/(.*)/${1:/upcase}/i}',
    );
  });

  test('format string resolution matches upstream FormatString#resolve', () {
    // upstream "Transform -> FormatString#resolve"
    expect(const SnippetFormatString(1, shorthandName: 'upcase').resolve('foo'), 'FOO');
    expect(
      const SnippetFormatString(1, shorthandName: 'downcase').resolve('FOO'),
      'foo',
    );
    expect(
      const SnippetFormatString(1, shorthandName: 'capitalize').resolve('bar'),
      'Bar',
    );
    expect(
      const SnippetFormatString(
        1,
        shorthandName: 'capitalize',
      ).resolve('bar no repeat'),
      'Bar no repeat',
    );
    expect(
      const SnippetFormatString(1, shorthandName: 'pascalcase').resolve('bar-foo'),
      'BarFoo',
    );
    expect(
      const SnippetFormatString(
        1,
        shorthandName: 'pascalcase',
      ).resolve('bar-42-foo'),
      'Bar42Foo',
    );
    expect(
      const SnippetFormatString(
        1,
        shorthandName: 'pascalcase',
      ).resolve('snake_AndPascalCase'),
      'SnakeAndPascalCase',
    );
    expect(
      const SnippetFormatString(
        1,
        shorthandName: 'pascalcase',
      ).resolve('kebab-AndPascalCase'),
      'KebabAndPascalCase',
    );
    expect(
      const SnippetFormatString(
        1,
        shorthandName: 'pascalcase',
      ).resolve('_justPascalCase'),
      'JustPascalCase',
    );
    expect(
      const SnippetFormatString(1, shorthandName: 'camelcase').resolve('bar-foo'),
      'barFoo',
    );
    expect(
      const SnippetFormatString(
        1,
        shorthandName: 'camelcase',
      ).resolve('bar-42-foo'),
      'bar42Foo',
    );
    expect(
      const SnippetFormatString(
        1,
        shorthandName: 'camelcase',
      ).resolve('snake_AndCamelCase'),
      'snakeAndCamelCase',
    );
    expect(
      const SnippetFormatString(
        1,
        shorthandName: 'camelcase',
      ).resolve('kebab-AndCamelCase'),
      'kebabAndCamelCase',
    );
    expect(
      const SnippetFormatString(
        1,
        shorthandName: 'camelcase',
      ).resolve('_JustCamelCase'),
      'justCamelCase',
    );
    expect(
      const SnippetFormatString(1, shorthandName: 'kebabcase').resolve('barFoo'),
      'bar-foo',
    );
    expect(
      const SnippetFormatString(1, shorthandName: 'kebabcase').resolve('BarFoo'),
      'bar-foo',
    );
    expect(
      const SnippetFormatString(1, shorthandName: 'kebabcase').resolve('ABarFoo'),
      'a-bar-foo',
    );
    expect(
      const SnippetFormatString(
        1,
        shorthandName: 'kebabcase',
      ).resolve('bar42Foo'),
      'bar42-foo',
    );
    expect(
      const SnippetFormatString(
        1,
        shorthandName: 'kebabcase',
      ).resolve('snake_AndPascalCase'),
      'snake-and-pascal-case',
    );
    expect(
      const SnippetFormatString(
        1,
        shorthandName: 'kebabcase',
      ).resolve('kebab-AndCamelCase'),
      'kebab-and-camel-case',
    );
    expect(
      const SnippetFormatString(
        1,
        shorthandName: 'kebabcase',
      ).resolve('_justPascalCase'),
      'just-pascal-case',
    );
    expect(
      const SnippetFormatString(
        1,
        shorthandName: 'kebabcase',
      ).resolve('__UPCASE__'),
      'upcase',
    );
    expect(
      const SnippetFormatString(
        1,
        shorthandName: 'kebabcase',
      ).resolve('__BAR_FOO__'),
      'bar-foo',
    );
    expect(
      const SnippetFormatString(1, shorthandName: 'snakecase').resolve('bar-foo'),
      'bar_foo',
    );
    expect(
      const SnippetFormatString(
        1,
        shorthandName: 'snakecase',
      ).resolve('bar-42-foo'),
      'bar_42_foo',
    );
    expect(
      const SnippetFormatString(
        1,
        shorthandName: 'snakecase',
      ).resolve('snake_AndPascalCase'),
      'snake_and_pascal_case',
    );
    expect(
      const SnippetFormatString(
        1,
        shorthandName: 'snakecase',
      ).resolve('kebab-AndPascalCase'),
      'kebab_and_pascal_case',
    );
    expect(
      const SnippetFormatString(
        1,
        shorthandName: 'snakecase',
      ).resolve('_justPascalCase'),
      '_just_pascal_case',
    );
    expect(
      const SnippetFormatString(1, shorthandName: 'notKnown').resolve('input'),
      'input',
    );

    // if
    expect(
      const SnippetFormatString(1, ifValue: 'foo').resolve(null),
      '',
    );
    expect(const SnippetFormatString(1, ifValue: 'foo').resolve(''), '');
    expect(const SnippetFormatString(1, ifValue: 'foo').resolve('bar'), 'foo');

    // else
    expect(
      const SnippetFormatString(1, elseValue: 'foo').resolve(null),
      'foo',
    );
    expect(const SnippetFormatString(1, elseValue: 'foo').resolve(''), 'foo');
    expect(const SnippetFormatString(1, elseValue: 'foo').resolve('bar'), 'bar');

    // if-else
    expect(
      const SnippetFormatString(
        1,
        ifValue: 'bar',
        elseValue: 'foo',
      ).resolve(null),
      'foo',
    );
    expect(
      const SnippetFormatString(
        1,
        ifValue: 'bar',
        elseValue: 'foo',
      ).resolve(''),
      'foo',
    );
    expect(
      const SnippetFormatString(
        1,
        ifValue: 'bar',
        elseValue: 'foo',
      ).resolve('baz'),
      'bar',
    );
  });

  test('variable transforms apply to the resolved value', () {
    // upstream "Parser, variable transforms" + `Variable.resolve`.
    const Map<String, String> variables = <String, String>{
      'VAR': 'abc',
      'FILE': 'a.dart',
    };
    expect(
      SnippetParser.parse(
        r'${VAR/(.*)/${1:/upcase}/}',
        variables: variables,
      ).text,
      'ABC',
    );
    expect(
      SnippetParser.parse(
        r'${FILE/(.*)\..+$/${1}/}',
        variables: variables,
      ).text,
      'a',
    );
    // Only the first match is replaced; the group did not participate, so the
    // else branch runs for that replacement.
    expect(
      SnippetParser.parse(r'${VAR/a/${1:-zzz}/}', variables: variables).text,
      'zzzbc',
    );
    expect(
      SnippetParser.parse(r'${VAR/(.*)/x/}', variables: variables).text,
      'x',
    );
    // An unresolvable variable still evaluates its transform on ''.
    expect(
      SnippetParser.parse(r'${UNKNOWN/a/x/}').text,
      '',
    );
    // A transform is evaluated for an unresolvable variable too (upstream
    // `Variable.resolve` uses `transform.resolve(value || '')`).
    expect(
      SnippetParser.parse(r'${UNKNOWN/(.*)/${1:-fallback}/}').text,
      'fallback',
    );
  });

  test('unicode variable transformations match upstream', () {
    // upstream "Unicode Variable Transformations"
    const Map<String, String> variables = <String, String>{
      'RUSSIAN': 'одинДва',
      'GREEK': 'έναςΔύο',
      'TURKISH': 'istanbulLı',
      'JAPANESE': 'こんにちは',
    };
    void expectTransform(String name, String variable, String expected) {
      expect(
        SnippetParser.parse(
          '\${$variable/(.*)/\${1:/$name}/}',
          variables: variables,
        ).text,
        expected,
        reason: '$name failed for $variable',
      );
    }

    expectTransform('kebabcase', 'RUSSIAN', 'один-два');
    expectTransform('kebabcase', 'GREEK', 'ένας-δύο');
    expectTransform('snakecase', 'RUSSIAN', 'один_два');
    expectTransform('snakecase', 'GREEK', 'ένας_δύο');
    expectTransform('camelcase', 'RUSSIAN', 'одинДва');
    expectTransform('camelcase', 'GREEK', 'έναςΔύο');
    expectTransform('pascalcase', 'RUSSIAN', 'ОдинДва');
    expectTransform('pascalcase', 'GREEK', 'ΈναςΔύο');
    expectTransform('upcase', 'RUSSIAN', 'ОДИНДВА');
    expectTransform('downcase', 'RUSSIAN', 'одиндва');
    expectTransform('kebabcase', 'TURKISH', 'istanbul-lı');
    expectTransform('pascalcase', 'TURKISH', 'IstanbulLı');
    expectTransform('upcase', 'JAPANESE', 'こんにちは');
    expectTransform('kebabcase', 'JAPANESE', 'こんにちは');
  });

  test('variables use verbatim values and keep their defaults', () {
    // Derived from upstream `Variable.resolve` ("Parser, real world") and
    // `parseFragment`: a resolvable value is used verbatim as text (it is not
    // re-parsed as snippet syntax), an unresolvable variable keeps its default
    // children, and an unresolvable variable without a default renders empty.
    const Map<String, String> variables = <String, String>{
      'TM_FILENAME': r'$7}',
      'EMPTY': '',
    };
    expect(
      SnippetParser.parse(r'${TM_FILENAME} $TM_FILENAME', variables: variables)
          .text,
      r'$7} $7}',
    );
    // An empty value resolves (it is not "undefined") and replaces the default.
    expect(
      SnippetParser.parse(r'${EMPTY:fallback}', variables: variables).text,
      '',
    );
    // `${MISSING:<children>}` keeps the children; the mirrored `$2` inherits
    // the default of the first placeholder with that index.
    expect(
      SnippetParser.parse(r'${MISSING:${2:fallback}} $2').text,
      'fallback fallback',
    );
    expect(SnippetParser.parse(r'$UNKNOWN ${UNKNOWN}').text, ' ');
    // Placeholder ranges use `fullLen`, which counts the resolved variable text.
    final Snippet ranged = SnippetParser.parse(
      r'${1:$TM_FILENAME}x',
      variables: const <String, String>{'TM_FILENAME': 'ab'},
    );
    expect(ranged.text, 'abx');
    expect(_ranges(ranged), <(int, int, int)>[(1, 0, 2)]);
  });

  test('final tab stops are inserted like upstream parse(template, true)', () {
    // upstream `SnippetParser.ensureFinalTabstop` + "TextmateSnippet#placeholder"
    // which parses `src="$1"` with `insertFinalTabstop`.
    final Snippet snippet = SnippetParser.parse(
      r'src="$1"',
      insertFinalTabstop: true,
    );
    expect(snippet.text, 'src=""');
    expect(_ranges(snippet), <(int, int, int)>[(1, 5, 5), (0, 6, 6)]);

    final Snippet explicit = SnippetParser.parse(
      r'te$1xt$0',
      insertFinalTabstop: true,
    );
    // Offsets are offsets in the expanded text (`text$0` -> offset 4).
    expect(_ranges(explicit), <(int, int, int)>[(1, 2, 2), (0, 4, 4)]);

    final Snippet noPlaceholders = SnippetParser.parse(
      'foobar',
      insertFinalTabstop: true,
    );
    expect(noPlaceholders.tabStops, isEmpty);

    final Snippet enforced = SnippetParser.parse(
      'foobar',
      enforceFinalTabstop: true,
    );
    expect(_ranges(enforced), <(int, int, int)>[(0, 6, 6)]);
  });

  test('pathological snippets terminate like upstream #28983/#30407/#53144', () {
    // upstream "Maximum call stack size exceeded, #28983",
    // "Snippet can freeze the editor, #30407",
    // "Snippet parser freeze #53144".
    expect(SnippetParser.parse(r'${1:${foo:${1}}}').text, '');
    // Upstream only asserts that the walk terminates without visiting a marker
    // twice; the recursive fill fills the inner `$1` with a clone of the outer
    // placeholder's children.
    final Snippet nested = SnippetParser.parse(r'${1:${FOO:abc$1def}}');
    expect(nested.tabStops, isNotEmpty);
    expect(
      nested.tabStops.map((SnippetTabStop stop) => stop.index).toSet(),
      <int>{1},
    );

    final Snippet freeze = SnippetParser.parse(
      '\${1/(void\$)|(.+)/\${1:?-\treturn nil;}/}',
    );
    expect(freeze.tabStops.single.index, 1);
    expect(freeze.tabStops.single.transform, isNotNull);

    // Parses without throwing; the broken `(?2:…` regexp/format degrades to
    // literal format text like upstream.
    final Snippet complex = SnippetParser.parse(
      r'class ${1:${TM_FILENAME/(?:\A|_)([A-Za-z0-9]+)(?:\.rb)?/(?2::\u$1)/g}}'
      r' < ${2:Application}Controller' '\n' r'  $3' '\n' r'end',
    );
    expect(complex.tabStops.map((SnippetTabStop s) => s.index).toList(), <int>[
      1,
      2,
      3,
    ]);
  });

  test('time variables match upstream TimeBasedVariableResolver', () {
    // upstream `snippetVariables.ts` `TimeBasedVariableResolver` with an
    // injected clock; `CURRENT_TIMEZONE_NAME` needs `Intl` and is not provided.
    final Map<String, String> values = snippetTimeVariables(
      DateTime(2023, 3, 5, 7, 9, 11, 42),
    );
    expect(values['CURRENT_YEAR'], '2023');
    expect(values['CURRENT_YEAR_SHORT'], '23');
    expect(values['CURRENT_MONTH'], '03');
    expect(values['CURRENT_DATE'], '05');
    expect(values['CURRENT_HOUR'], '07');
    expect(values['CURRENT_MINUTE'], '09');
    expect(values['CURRENT_SECOND'], '11');
    expect(values['CURRENT_MILLISECOND'], '042');
    expect(values['CURRENT_DAY_NAME'], 'Sunday');
    expect(values['CURRENT_DAY_NAME_SHORT'], 'Sun');
    expect(values['CURRENT_MONTH_NAME'], 'March');
    expect(values['CURRENT_MONTH_NAME_SHORT'], 'Mar');
    expect(values.containsKey('CURRENT_TIMEZONE_NAME'), isFalse);

    expect(
      SnippetParser.parse(
        r'${CURRENT_YEAR}-${CURRENT_MONTH}-${CURRENT_DATE}',
        variables: values,
      ).text,
      '2023-03-05',
    );
    expect(
      SnippetParser.parse(r'$CURRENT_YEAR', variables: values).text,
      '2023',
    );
  });

  test('known variable names match upstream KnownSnippetVariableNames', () {
    // upstream `snippetVariables.ts`
    expect(knownSnippetVariableNames, containsAll(<String>[
      'CURRENT_YEAR',
      'CURRENT_YEAR_SHORT',
      'CURRENT_MONTH',
      'CURRENT_DATE',
      'CURRENT_HOUR',
      'CURRENT_MINUTE',
      'CURRENT_SECOND',
      'CURRENT_MILLISECOND',
      'CURRENT_DAY_NAME',
      'CURRENT_DAY_NAME_SHORT',
      'CURRENT_MONTH_NAME',
      'CURRENT_MONTH_NAME_SHORT',
      'CURRENT_SECONDS_UNIX',
      'CURRENT_MILLISECONDS_UNIX',
      'CURRENT_TIMEZONE_OFFSET',
      'CURRENT_TIMEZONE_NAME',
      'SELECTION',
      'CLIPBOARD',
      'TM_SELECTED_TEXT',
      'TM_CURRENT_LINE',
      'TM_CURRENT_WORD',
      'TM_LINE_INDEX',
      'TM_LINE_NUMBER',
      'TM_FILENAME',
      'TM_FILENAME_BASE',
      'TM_DIRECTORY',
      'TM_DIRECTORY_BASE',
      'TM_FILEPATH',
      'CURSOR_INDEX',
      'CURSOR_NUMBER',
      'RELATIVE_FILEPATH',
      'BLOCK_COMMENT_START',
      'BLOCK_COMMENT_END',
      'LINE_COMMENT',
      'WORKSPACE_NAME',
      'WORKSPACE_FOLDER',
      'RANDOM',
      'RANDOM_HEX',
      'UUID',
    ]));
  });

  test('choice options keep escaped commas, pipes and backslashes (#58494)', () {
    // upstream "Backslash character escape in choice tabstop doesn't work
    // #58494": `${1|\\,,},$,\\|,\\\\\\|}` has exactly one placeholder whose
    // first option is `,` and whose options keep the escaped characters.
    final Snippet snippet = SnippetParser.parse(r'${1|\,,},$,\|,\\|}');
    expect(snippet.tabStops.length, 1);
    expect(snippet.text, ',');
    expect(_ranges(snippet), <(int, int, int)>[(1, 0, 1)]);
    expect(snippet.tabStops.single.choices, <String>[
      ',',
      '}',
      r'$',
      '|',
      '\\',
    ]);
  });

  test('escaped slashes work in transform regexps (#40570, #65412)', () {
    // upstream "problem with snippets regex #40570" and "Backspace can't be
    // escaped in snippet variable transforms #65412" both parse as Variable.
    expect(SnippetParser.parse(r'${TM_DIRECTORY/.*src[\/](.*)/$1/}').text, '');
    expect(
      SnippetParser.parse(
        r'${TM_DIRECTORY/.*src[\/](.*)/$1/}',
        variables: const <String, String>{'TM_DIRECTORY': '/a/src/b'},
      ).text,
      'b',
    );
    expect(
      SnippetParser.parse(
        r'namespace ${TM_DIRECTORY/[\/]/\\/g};',
        variables: const <String, String>{'TM_DIRECTORY': 'a/b'},
      ).text,
      r'namespace a\b;',
    );
  });

  test('escapes inside conditional format values (#78883, #80394)', () {
    // upstream "Snippet cannot escape closing bracket inside conditional
    // insertion variable replacement #78883": the if value is
    // `import { hello } from world`.
    expect(
      SnippetParser.parse(
        r'${TM_DIRECTORY/(.+)/${1:+import { hello \} from world}/}',
        variables: const <String, String>{'TM_DIRECTORY': 'x'},
      ).text,
      'import { hello } from world',
    );
    // upstream "Snippet escape backslashes inside conditional insertion
    // variable replacement #80394": the if value is a single `\`.
    expect(
      SnippetParser.parse(
        r'${CURRENT_YEAR/(.+)/${1:+\\}/}',
        variables: const <String, String>{'CURRENT_YEAR': '2023'},
      ).text,
      '\\',
    );
  });

  test('optional transforms reuse the same variable (#37702)', () {
    // upstream "Snippet optional transforms are not applied correctly when
    // reusing the same variable, #37702": a global regexp with
    // `/^(.)|-(.)/g` and two `upcase` format strings turns `my-file-name`
    // into `MyFileName`.
    expect(
      SnippetParser.parse(
        r'${V/^(.)|-(.)/${1:/upcase}${2:/upcase}/g}',
        variables: const <String, String>{'V': 'my-file-name'},
      ).text,
      'MyFileName',
    );
  });

  test('transform serialization writes literal text before flags (#51769)', () {
    // upstream "Variable transformation doesn't work if undefined variables are
    // used in the same snippet #51769" serializes `/foo/bar/ig`.
    expect(
      SnippetParser.parse(r'${1/foo/bar/gi}').toTextmateString(),
      r'${1/foo/bar/ig}',
    );
  });

  test('adjustSnippetWhitespace runs before variable resolution', () {
    // Upstream `createEditsAndSnippetsFromSelections` order: parse ->
    // `SnippetSession.adjustWhitespace` -> `snippet.resolveVariables`. A
    // resolved variable value that contains line breaks is substituted after
    // the whitespace pass and is therefore inserted verbatim.
    final Snippet resolved = adjustSnippetWhitespace(
      SnippetParser.parse(
        r'$MULTI',
        variables: const <String, String>{'MULTI': 'x\n\ty'},
      ),
      lineLeadingWhitespace: '    ',
      tabSize: 4,
      insertSpaces: true,
      eol: '\n',
    );
    expect(resolved.text, 'x\n\ty');

    // A variable's default children are ordinary snippet text and are
    // normalized during the walk, before the (unresolved) variable keeps them.
    final Snippet defaulted = adjustSnippetWhitespace(
      SnippetParser.parse(r'${MULTI:def' '\n' r'  alt}'),
      lineLeadingWhitespace: '    ',
      tabSize: 4,
      insertSpaces: true,
      eol: '\n',
    );
    expect(defaulted.text, 'def\n      alt');
  });

  test('adjustSnippetWhitespace converts EOL and normalizes only when asked', () {
    // Upstream joins the normalized lines with `model.getEOL()`.
    final Snippet normalized = adjustSnippetWhitespace(
      SnippetParser.parse('a\r\tb\nc'),
      lineLeadingWhitespace: '  ',
      tabSize: 4,
      insertSpaces: true,
      eol: '\r\n',
    );
    expect(normalized.text, 'a\r\n    b\r\n  c');

    // `adjustIndentation: false` mirrors the upstream call used by
    // `createEditsAndSnippetsFromEdits` when `keepWhitespace` is set: only the
    // line endings change, indentation/tabs are kept.
    final Snippet raw = adjustSnippetWhitespace(
      SnippetParser.parse('a\r\tb\nc'),
      lineLeadingWhitespace: '  ',
      tabSize: 4,
      insertSpaces: true,
      eol: '\r\n',
      adjustIndentation: false,
    );
    expect(raw.text, 'a\r\n\tb\r\nc');
  });

  test('adjustSnippetWhitespace leaves its input snippet unchanged', () {
    // The port returns a new snippet (upstream mutates the tree in place);
    // the retained unresolved tree makes the operation repeatable and keeps
    // the original snippet serialization intact.
    final Snippet parsed = SnippetParser.parse('a\n\t\${1:b}\$0');
    final Snippet first = adjustSnippetWhitespace(
      parsed,
      lineLeadingWhitespace: '  ',
      tabSize: 4,
      insertSpaces: true,
    );
    final Snippet second = adjustSnippetWhitespace(
      parsed,
      lineLeadingWhitespace: '  ',
      tabSize: 4,
      insertSpaces: true,
    );
    expect(parsed.text, 'a\n\tb');
    expect(parsed.toTextmateString(), 'a\n\t\${1:b}\$0');
    expect(first.text, 'a\n    b');
    expect(second.text, first.text);
    expect(first.toTextmateString(), 'a\n    \${1:b}\$0');
    // The adjusted placeholder range follows the normalized text.
    expect(
      first.tabStops
          .map((SnippetTabStop stop) => (stop.index, stop.start, stop.end))
          .toList(),
      <(int, int, int)>[(1, 6, 7), (0, 7, 7)],
    );
  });
}

List<(int, int, int)> _ranges(Snippet snippet) => snippet.tabStops
    .map((SnippetTabStop stop) => (stop.index, stop.start, stop.end))
    .toList();

String _show(String value) => value.replaceAll('\n', r'\n');
